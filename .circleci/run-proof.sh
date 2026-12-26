#!/usr/bin/env bash
set -euo pipefail
export GIT_TERMINAL_PROMPT=0
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
unset GH_TOKEN GITHUB_TOKEN GH_ENTERPRISE_TOKEN GITHUB_ENTERPRISE_TOKEN CIRCLE_TOKEN
mode="$PILOT_MODE"
case "$mode" in smoke|ios|full) ;; *) printf 'Invalid mode\n'; exit 2;; esac
if [[ "$mode" == full && "${PILOT_ANDROID_SDK_LICENSES:-not-approved}" != owner-approved ]]; then
  printf 'Full evidence requires explicit owner approval of Android SDK licenses. Use smoke or ios otherwise.
'
  exit 2
fi
xcodebuild -version | tee /tmp/hadithly-pilot-xcode-version
grep -Fxq "Build version 27B52" /tmp/hadithly-pilot-xcode-version
df -h "$HOME"
sysctl -n hw.memsize hw.ncpu
sim="$(xcrun simctl list devices available --json | python3 -c '
import json, re, sys
devices = json.load(sys.stdin)["devices"]
matches = [d["udid"] for key, rows in devices.items()
           if re.search(r"\.iOS-27-2(?:$|[-.])", key)
           for d in rows if d["name"] == "iPhone 18 Pro"
           and d.get("isAvailable", True)]
if len(matches) != 1:
    raise SystemExit("Expected exactly one available iPhone 18 Pro on iOS 27.2")
print(matches[0])')"
printf 'simulator=%s\n' "$sim"
python3 - "$sim" <<'PY'
import subprocess, sys
subprocess.run(["xcrun", "simctl", "bootstatus", sys.argv[1], "-b"],
               check=True, timeout=240)
PY
if [[ "$mode" == smoke ]]; then
  printf 'RESULT smoke pass (no candidate checked, no protected status)\n'
  exit 0
fi

# Run ios/full only after reviewing the smoke receipt and the exact
# candidate commits. Free macOS jobs have a 60m hard wall clock.
pr="$PILOT_PR"
head="$PILOT_HEAD"
base="$PILOT_BASE"
[[ "$pr" =~ ^[1-9][0-9]*$ && "$head" =~ ^[0-9a-f]{40}$ && "$base" =~ ^[0-9a-f]{40}$ ]]
pilot_root="$(mktemp -d /tmp/hadithly-pilot.XXXXXX)"
proof_home="$pilot_root/home"
repo="$pilot_root/source"
mkdir -p "$proof_home" "$pilot_root/tmp" "$pilot_root/logs" "$repo"
# All software is installed only into the disposable runner.
# No production credentials are needed or sourced.
export HOMEBREW_NO_AUTO_UPDATE=1
brew install git node@22 jq ripgrep
brew_prefix="$(brew --prefix)"
export PATH="$brew_prefix/opt/node@22/bin:$brew_prefix/bin:$PATH"
python3 -m venv "$pilot_root/uv-bin"
"$pilot_root/uv-bin/bin/python" -m pip --isolated install --index-url https://pypi.org/simple 'uv==0.7.21'
export PATH="$pilot_root/uv-bin/bin:$PATH"
export UV_PYTHON_INSTALL_DIR="$pilot_root/python" UV_CACHE_DIR="$pilot_root/uv-cache"
uv python install 3.12
python_bin="$(dirname "$(uv python find --managed-python 3.12)")"
export PATH="$python_bin:$PATH"
python3 -c 'import sys; sys.exit(1) if sys.version_info[:2] != (3, 12) else print(sys.version.split()[0])'
uv --version
node --version | grep -E '^v22\.'
git --version
# JDK and full Android SDK are needed only for full, not focused iOS.
export JAVA_HOME="" ANDROID_HOME="" ANDROID_SDK_ROOT=""
if [[ "$mode" == full ]]; then
  brew install --cask temurin@21 android-commandlinetools
  JAVA_HOME="$(/usr/libexec/java_home -v 21)"
  export JAVA_HOME
  "$JAVA_HOME/bin/javac" -version | grep -E '^javac 21([.]|$)'
  export ANDROID_HOME="$pilot_root/android-sdk" ANDROID_SDK_ROOT="$pilot_root/android-sdk"
  mkdir -p "$ANDROID_HOME"
  # This branch is reachable only after the explicit owner-approved
  # SDK license flag was checked above. Smoke/ios never accept licenses.
  sdkmanager --sdk_root="$ANDROID_HOME" --licenses < <(yes)
  sdkmanager --sdk_root="$ANDROID_HOME" --install 'platforms;android-36' 'build-tools;36.0.0' 'platform-tools'
  test -f "$ANDROID_HOME/platforms/android-36/android.jar"
  test -d "$ANDROID_HOME/build-tools/36.0.0"
  printf 'Android API 36 / build-tools 36.0.0 ready; emulator not required\n'
fi

cd "$repo"
git init --quiet
git cat-file -Z --batch-check </dev/null
git remote add origin https://github.com/alimkhann/Hadithly.git
git_public=(env -i "HOME=$proof_home" "PATH=$PATH" "GIT_TERMINAL_PROMPT=0"
  "GIT_CONFIG_GLOBAL=/dev/null" "GIT_CONFIG_SYSTEM=/dev/null" git -c credential.helper=)
"${git_public[@]}" fetch --quiet --no-tags origin \
  +refs/heads/main:refs/remotes/origin/main \
  "+refs/pull/$pr/head:refs/pilot/head"
test "$(git rev-parse refs/pilot/head)" = "$head"
test "$(git rev-parse refs/remotes/origin/main)" = "$base"
git merge-base --is-ancestor "$base" "$head"
git checkout --quiet --detach "$head"
tree="$(git rev-parse 'HEAD^{tree}')"
printf 'repo=alimkhann/Hadithly pr=%s head=%s base=%s tree=%s mode=%s xcode=27B52\n' "$pr" "$head" "$base" "$tree" "$mode"

current_candidate() {
  local remote_head remote_base
  test "$(git rev-parse HEAD)" = "$head"
  test "$(git rev-parse 'HEAD^{tree}')" = "$tree"
  test -z "$(git status --porcelain)"
  remote_head="$("${git_public[@]}" ls-remote origin "refs/pull/$pr/head" | awk '{print $1}')"
  remote_base="$("${git_public[@]}" ls-remote origin refs/heads/main | awk '{print $1}')"
  test "$remote_head" = "$head"
  test "$remote_base" = "$base"
  env -i "HOME=$proof_home" "PATH=$PATH" curl -q --fail --silent --show-error --retry 2 \
    -H 'Accept: application/vnd.github+json' -H 'Cache-Control: no-cache' \
    "https://api.github.com/repos/alimkhann/Hadithly/pulls/$pr" |
    jq -e --arg head "$head" --arg base "$base" '
      .state == "open" and .base.ref == "main"
      and .head.repo.full_name == "alimkhann/Hadithly"
      and .head.sha == $head and .base.sha == $base' >/dev/null
  printf 'Candidate rechecked (exact PR head and current main)\n'
}
current_candidate
# Limit the initial pilot to ordinary app/backend PRs that keep the
# verifier itself untouched. Review CI changes separately.
git diff --quiet "$base" "$head" -- scripts/local-ci.py scripts/test_local_ci.py scripts/quality.py .circleci

# The check subprocesses inherit an empty environment except for
# the explicit tool paths, scratch HOME and synthetic settings.
# No provider context, CI write token or personal HOME is passed.
safe_env=(env -i "HOME=$proof_home" "PATH=$PATH" "TMPDIR=$pilot_root/tmp"
  "USER=$(id -un)" "LANG=en_US.UTF-8" "LC_ALL=en_US.UTF-8" "CI=true"
  "DEVELOPER_DIR=$DEVELOPER_DIR" "GIT_TERMINAL_PROMPT=0"
  "GIT_CONFIG_GLOBAL=/dev/null" "GIT_CONFIG_SYSTEM=/dev/null"
  "PYTHONDONTWRITEBYTECODE=1" "UV_PYTHON_INSTALL_DIR=$UV_PYTHON_INSTALL_DIR"
  "UV_CACHE_DIR=$UV_CACHE_DIR" "VITEST_MAX_WORKERS=4")
if [[ "$mode" == full ]]; then
  safe_env+=("JAVA_HOME=$JAVA_HOME" "ANDROID_HOME=$ANDROID_HOME"
    "ANDROID_SDK_ROOT=$ANDROID_SDK_ROOT" "ANDROID_USER_HOME=$pilot_root/android-user"
    "GRADLE_USER_HOME=$pilot_root/gradle")
fi
# Public OSS logs: record only fixed metadata, durations and exit
# codes. Raw suite logs remain on this temporary VM; no artifacts,
# screenshots, private fixtures, signing files or caches uploaded.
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
  if wait "$pid"; then
    rc=0
  else
    rc=$?
  fi
  printf 'RESULT %s exit=%s duration_seconds=%s\n' "$name" "$rc" "$((SECONDS-start))"
  return "$rc"
}
mkdir -p "$pilot_root/android-user"
run_private simulator-under-fixture-env python3 -c '
import json, subprocess, sys
devices = json.loads(subprocess.check_output(
    ["xcrun", "simctl", "list", "devices", "available", "--json"]))["devices"]
if not any(d["udid"] == sys.argv[1] and d.get("isAvailable", True)
           for key, rows in devices.items() if ".iOS-27-2" in key for d in rows):
    raise SystemExit("Fixture environment cannot see the selected simulator")
' "$sim"
run_private identity-diff-lock-fixtures python3 -B -c '
import runpy, sys
from pathlib import Path
sys.path.insert(0, str(Path("scripts").resolve()))
runner = runpy.run_path("scripts/local-ci.py")
base, head, mode = sys.argv[1:]
scope = runner["check_scope"](base, head)
if scope == "corpus-audit":
    raise SystemExit("Corpus audit needs its dedicated gate; do not use this pilot")
runner["check_commit_identity"](base, head)
runner["run"]("git", "diff", "--check", base, head)
runner["check_document_links"](base, head)
runner["check_backend_lock"](base, head)
runner["configure_fixtures"]("all" if mode == "full" else "ios")
' "$base" "$head" "$mode"
current_candidate
run_private dependencies npm ci --prefix backend
if [[ "$mode" == full ]]; then
  run_private local-ci-tests python3 -B scripts/test_local_ci.py
  run_private local-ci-lint uvx --from ruff==0.14.14 ruff check --select E4,E7,E9,F,I scripts/local-ci.py scripts/test_local_ci.py
  # Branch protection policy requires an administrative read token;
  # intentionally not queried here. Never report this as the gate.
  current_candidate
  run_private shared uv run --python 3.12 --script scripts/quality.py shared --base "$base"
  current_candidate
  run_private android uv run --python 3.12 --script scripts/quality.py android --base "$base"
else
  # Match stock iOS-only setup and privacy check before iOS group.
  run_private localization python3 scripts/localization_audit.py --allow-drafts
  run_private convex-fixture node scripts/generate-convex-api-local.mjs --bootstrap
  run_private consumer-privacy npm --prefix backend test -- convex/evidenceCases.test.ts -t 'consumer source contains no operator endpoint or route'
fi
current_candidate
run_private ios uv run --python 3.12 --script scripts/quality.py ios --base "$base" --ios-simulator "$sim" --ios-derived-data "$pilot_root/DerivedData"
current_candidate
printf 'RESULT %s evidence complete; no protected status published, do not merge based on this run alone\n' "$mode"
