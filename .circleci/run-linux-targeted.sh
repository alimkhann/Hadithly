#!/usr/bin/env bash
# Targeted backend evidence, not the protected full gate.
set -euo pipefail
unset GH_TOKEN GITHUB_TOKEN GH_ENTERPRISE_TOKEN GITHUB_ENTERPRISE_TOKEN CIRCLE_TOKEN
export GIT_TERMINAL_PROMPT=0 GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
test "$PILOT_MODE" = linux-targeted
test "$(uname -s)" = Linux
test "$(uname -m)" = x86_64
pr="$PILOT_PR"
head="$PILOT_HEAD"
base="$PILOT_BASE"
[[ "$head" =~ ^[0-9a-f]{40}$ && "$base" =~ ^[0-9a-f]{40}$ ]]
case "$pr" in
  302)
    files=(backend/convex/evidenceProcessing.test.ts backend/convex/evidenceProcessing.ts)
    regression=convex/evidenceProcessing.test.ts
    ;;
  303)
    files=(backend/convex/evidenceReview.test.ts backend/convex/evidenceReview.ts)
    regression=convex/evidenceReview.test.ts
    ;;
  *) printf 'Linux targeted pilot supports reviewed PRs 302 and 303 only\n'; exit 2 ;;
esac

pilot_root="$(mktemp -d /tmp/hadithly-linux-proof.XXXXXX)"
proof_home="$pilot_root/home"
repo="$pilot_root/source"
mkdir -p "$proof_home" "$pilot_root/tmp" "$pilot_root/logs" "$repo"
df -h "$pilot_root"
free -h
printf 'cpu=%s\n' "$(nproc)"
python_bin=/usr/bin/python3.12
if [[ ! -x "$python_bin" ]]; then python_bin="$(command -v python3.12)"; fi
test -x "$python_bin"
"$python_bin" -I -B -c 'import sys; sys.exit(1) if sys.version_info[:2] != (3, 12) else print(sys.version.split()[0])'
git --version

# Check the manually reviewed exact SHA pair before downloading Node or source.
# Since main can move, any later invocation must be reviewed with fresh inputs.
public_url="https://github.com/alimkhann/Hadithly.git"
git_public=(env -i "HOME=$proof_home" "PATH=$PATH" "GIT_TERMINAL_PROMPT=0"
  "GIT_CONFIG_GLOBAL=/dev/null" "GIT_CONFIG_SYSTEM=/dev/null" git -c credential.helper=)
remote_candidate() {
  local refs remote_head remote_base
  refs="$("${git_public[@]}" ls-remote "$public_url" "refs/pull/$pr/head" refs/heads/main)"
  remote_head="$(printf '%s\n' "$refs" | awk -v ref="refs/pull/$pr/head" '$2==ref {print $1}')"
  remote_base="$(printf '%s\n' "$refs" | awk '$2=="refs/heads/main" {print $1}')"
  test "$remote_head" = "$head"
  test "$remote_base" = "$base"
  env -i "HOME=$proof_home" "PATH=$PATH" curl -q --fail --silent --show-error --retry 2 \
    --connect-timeout 10 --max-time 30 \
    -H 'Accept: application/vnd.github+json' -H 'Cache-Control: no-cache' \
    "https://api.github.com/repos/alimkhann/Hadithly/pulls/$pr" |
    jq -e --arg head "$head" --arg base "$base" '
      .state == "open" and .base.ref == "main"
      and .head.repo.full_name == "alimkhann/Hadithly"
      and .head.sha == $head and .base.sha == $base' >/dev/null
}
remote_candidate
printf 'Reviewed PR head/base rechecked before dependency downloads\n'

node_version=22.22.2
node_sha=88fd1ce767091fd8d4a99fdb2356e98c819f93f3b1f8663853a2dee9b438068a
node_archive="$pilot_root/node.tar.xz"
public_env=(env -i "HOME=$proof_home" "PATH=$PATH")
"${public_env[@]}" curl -q --fail --silent --show-error --retry 2 --connect-timeout 10 --max-time 180 \
  "https://nodejs.org/dist/v$node_version/node-v$node_version-linux-x64.tar.xz" -o "$node_archive"
printf '%s  %s\n' "$node_sha" "$node_archive" | sha256sum -c -
mkdir -p "$pilot_root/node"
tar -xJf "$node_archive" --strip-components=1 -C "$pilot_root/node"
export PATH="$pilot_root/node/bin:$PATH"
test "$(node --version)" = "v$node_version"
node --version
npm --version

cd "$repo"
git init --quiet
git cat-file -Z --batch-check </dev/null
git remote add origin "$public_url"
"${git_public[@]}" fetch --quiet --no-tags origin \
  +refs/heads/main:refs/remotes/origin/main \
  "+refs/pull/$pr/head:refs/pilot/head"
test "$(git rev-parse refs/pilot/head)" = "$head"
test "$(git rev-parse refs/remotes/origin/main)" = "$base"
git merge-base --is-ancestor "$base" "$head"
git checkout --quiet --detach "$head"
tree="$(git rev-parse 'HEAD^{tree}')"
printf 'repo=alimkhann/Hadithly pr=%s head=%s base=%s tree=%s mode=linux-targeted\n' "$pr" "$head" "$base" "$tree"

current_candidate() {
  test "$(git rev-parse HEAD)" = "$head"
  test "$(git rev-parse 'HEAD^{tree}')" = "$tree"
  test -z "$(git status --porcelain)"
  remote_candidate
  printf 'Candidate rechecked (exact PR head and current main)\n'
}
current_candidate

# Candidate files must remain exactly the two already reviewed paths per PR.
# Reject any other difference, deletion, mode change, or nonregular file.
"$python_bin" -I -B -c '
import pathlib, subprocess, sys
base, head, *files = sys.argv[1:]
fields = subprocess.check_output(["git", "diff", "--name-status", "--no-renames", "-z", base, head]).decode().rstrip("\0").split("\0")
pairs = list(zip(fields[::2], fields[1::2], strict=True))
if sorted(pairs) != sorted(("M", path) for path in files):
    raise SystemExit("Candidate file scope changed; do not run this targeted pilot")
for path in files:
    if any(subprocess.check_output(["git", "ls-tree", ref, "--", path], text=True).split()[:2] != ["100644", "blob"] for ref in (base, head)):
        raise SystemExit("Unexpected candidate file mode")
    if not pathlib.Path(path).is_file() or pathlib.Path(path).is_symlink():
        raise SystemExit("Nonregular candidate file")
' "$base" "$head" "${files[@]}"

safe_env=(env -i "HOME=$proof_home" "PATH=$PATH" "TMPDIR=$pilot_root/tmp"
  "USER=$(id -un)" "LANG=C.UTF-8" "LC_ALL=C.UTF-8" "CI=true"
  "GIT_TERMINAL_PROMPT=0" "GIT_CONFIG_GLOBAL=/dev/null" "GIT_CONFIG_SYSTEM=/dev/null"
  "PYTHONDONTWRITEBYTECODE=1" "VITEST_MAX_WORKERS=3")
# Keep raw commands and test logs on the disposable VM. Public output is fixed
# result metadata; no cache, artifacts, credentials, or production calls.
run_private() {
  local name="$1" start last pid rc
  shift
  start=$SECONDS
  last=$start
  printf 'START %s\n' "$name"
  "${safe_env[@]}" "$@" > "$pilot_root/logs/$name.log" 2>&1 &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    sleep 2
    if (( SECONDS-last >= 60 )); then
      printf 'RUNNING %s duration_seconds=%s\n' "$name" "$((SECONDS-start))"
      last=$SECONDS
    fi
  done
  if wait "$pid"; then rc=0; else rc=$?; fi
  printf 'RESULT %s exit=%s duration_seconds=%s\n' "$name" "$rc" "$((SECONDS-start))"
  return "$rc"
}
run_private identity-diff-lock "$python_bin" -B -c '
import runpy, sys
from pathlib import Path
sys.path.insert(0, str(Path("scripts").resolve()))
runner = runpy.run_path("scripts/local-ci.py")
base, head = sys.argv[1:]
runner["check_commit_identity"](base, head)
runner["run"]("git", "diff", "--check", base, head)
runner["check_document_links"](base, head)
runner["check_backend_lock"](base, head)
' "$base" "$head"
current_candidate
run_private dependencies npm ci --prefix backend
run_private convex-local-fixture node scripts/generate-convex-api-local.mjs --bootstrap
current_candidate
# Exact checked-in backend package command, tsc --noEmit, in backend cwd.
run_private backend-typecheck npm --prefix backend run typecheck
current_candidate
# Use the stock ESLint diagnostics/report policy, but narrowly select the
# two independently reviewed changed files. Do not call the full shared gate.
run_private backend-targeted-lint "$python_bin" -B -c '
import sys
from pathlib import Path
sys.path.insert(0, str(Path("scripts").resolve()))
import quality
base, *files = sys.argv[1:]
changes = quality.changed_lines(quality.comparison_commit(base))
if not quality.report("ESLint", quality.eslint_findings(files), changes):
    raise SystemExit(1)
' "$base" "${files[@]}"
current_candidate
run_private backend-regression npm --prefix backend test -- "$regression"
current_candidate
printf 'RESULT linux-targeted evidence complete; only backend checks ran; no shared/native or protected status\n'
