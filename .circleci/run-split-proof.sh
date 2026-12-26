#!/usr/bin/env bash
# Three independent exact-head quality evidence jobs; no status publication.
set -euo pipefail
unset GH_TOKEN GITHUB_TOKEN GH_ENTERPRISE_TOKEN GITHUB_ENTERPRISE_TOKEN CIRCLE_TOKEN
export GIT_TERMINAL_PROMPT=0 GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
test "$PILOT_MODE" = split
test "${PILOT_ANDROID_SDK_LICENSES:-not-approved}" = owner-approved
group="$PILOT_GROUP"
case "$group" in shared|android|ios) ;; *) exit 2;; esac
pr="$PILOT_PR"
head="$PILOT_HEAD"
base="$PILOT_BASE"
[[ "$pr" =~ ^[1-9][0-9]*$ && "$head" =~ ^[0-9a-f]{40}$ && "$base" =~ ^[0-9a-f]{40}$ ]]
pilot_root="$(mktemp -d /tmp/hadithly-split-proof.XXXXXX)"
proof_home="$pilot_root/home"
repo="$pilot_root/source"
mkdir -p "$proof_home" "$pilot_root/tmp" "$pilot_root/logs" "$repo"
df -h "$pilot_root"
python_preflight="$(command -v python3)"
public_url=https://github.com/alimkhann/Hadithly.git
public_env=(env -i "HOME=$proof_home" "PATH=$PATH")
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
    "$python_preflight" -I -B -c '
import json,sys
data=json.load(sys.stdin)
head,base=sys.argv[1:]
if not (data["state"]=="open" and data["base"]["ref"]=="main" and
        data["head"]["repo"]["full_name"]=="alimkhann/Hadithly" and
        data["head"]["sha"]==head and data["base"]["sha"]==base):
    raise SystemExit("Candidate metadata mismatch")
' "$head" "$base"
}
remote_candidate
printf 'Reviewed exact PR head/base before dependency downloads\n'

sim=""
if [[ "$group" == ios ]]; then
  test "$(uname -s)" = Darwin
  test "$(uname -m)" = arm64
  xcodebuild -version | tee "$pilot_root/xcode-version"
  grep -Fxq "Build version 27B52" "$pilot_root/xcode-version"
  sysctl -n hw.memsize hw.ncpu
  sim="$(xcrun simctl list devices available --json | "$python_preflight" -I -B -c '
import json,re,sys
devices=json.load(sys.stdin)["devices"]
matches=[d["udid"] for key,rows in devices.items() if re.search(r"\.iOS-27-2(?:$|[-.])", key)
         for d in rows if d["name"]=="iPhone 18 Pro" and d.get("isAvailable",True)]
if len(matches)!=1: raise SystemExit("Expected one available iPhone 18 Pro on iOS 27.2")
print(matches[0])')"
  printf 'simulator=%s\n' "$sim"
  "$python_preflight" -I -B -c 'import subprocess,sys; subprocess.run(["xcrun","simctl","bootstatus",sys.argv[1],"-b"],check=True,timeout=240)' "$sim"
  export HOMEBREW_NO_AUTO_UPDATE=1
  brew install git jq ripgrep
  brew_prefix="$(brew --prefix)"
  export PATH="$brew_prefix/bin:$PATH"
  node_platform=darwin-arm64
  node_sha=f8655beb4b86ff6588ed7e02c37f8574b58557bd3e880012814b1a4956fd9d88
  uv_platform=aarch64-apple-darwin
  uv_sha=c73af7a4e0bcea9b5b593a0c7e5c025ee78d8be3f7cd60bfeadc8614a16c92ef
  sha256=(shasum -a 256)
  proof_locale=en_US.UTF-8
else
  test "$(uname -s)" = Linux
  test "$(uname -m)" = x86_64
  free -h
  printf 'cpu=%s\n' "$(nproc)"
  if ! command -v rg >/dev/null; then
    sudo apt-get update -qq
    sudo apt-get install -y ripgrep
  fi
  node_platform=linux-x64
  node_sha=88fd1ce767091fd8d4a99fdb2356e98c819f93f3b1f8663853a2dee9b438068a
  uv_platform=x86_64-unknown-linux-gnu
  uv_sha=ca3e8898adfce5fcc891d393a079013fa4bd0d9636cef11aded8a7485bcba312
  sha256=(sha256sum)
  proof_locale=C.UTF-8
fi

# Pinned tool binaries from their official releases. No package or provider
# credentials; verify each archive before extracting it.
node_version=22.22.2
node_archive="$pilot_root/node.tar.xz"
uv_archive="$pilot_root/uv.tar.gz"
"${public_env[@]}" curl -q --fail --silent --show-error --retry 2 --connect-timeout 10 --max-time 180 \
  "https://nodejs.org/dist/v$node_version/node-v$node_version-$node_platform.tar.xz" -o "$node_archive"
printf '%s  %s\n' "$node_sha" "$node_archive" | "${sha256[@]}" -c -
"${public_env[@]}" curl -q --fail --silent --show-error -L --proto '=https' --proto-redir '=https' --retry 2 \
  --connect-timeout 10 --max-time 180 \
  "https://github.com/astral-sh/uv/releases/download/0.7.21/uv-$uv_platform.tar.gz" -o "$uv_archive"
printf '%s  %s\n' "$uv_sha" "$uv_archive" | "${sha256[@]}" -c -
mkdir -p "$pilot_root/node" "$pilot_root/uv"
tar -xJf "$node_archive" --strip-components=1 -C "$pilot_root/node"
tar -xzf "$uv_archive" --strip-components=1 -C "$pilot_root/uv"
export PATH="$pilot_root/node/bin:$pilot_root/uv:$PATH"
test "$(node --version)" = "v$node_version"
test "$(uv --version | awk '{print $2}')" = 0.7.21
node --version
npm --version
uv --version
export UV_PYTHON_INSTALL_DIR="$pilot_root/python" UV_CACHE_DIR="$pilot_root/uv-cache"
if [[ "$group" == ios ]]; then
  uv python install 3.12
  python_bin="$(uv python find --managed-python 3.12)"
else
  python_bin=/usr/bin/python3.12
  if [[ ! -x "$python_bin" ]]; then python_bin="$(command -v python3.12 || true)"; fi
  if [[ -z "$python_bin" ]]; then
    uv python install 3.12
    python_bin="$(uv python find --managed-python 3.12)"
  fi
fi
test -x "$python_bin"
"$python_bin" -I -B -c 'import sys; sys.exit(1) if sys.version_info[:2] != (3,12) else print(sys.version.split()[0])'
python_dir="$(dirname "$python_bin")"
export PATH="$python_dir:$PATH"
git --version
command -v rg
command -v jq
git init --quiet "$repo"
git -C "$repo" cat-file -Z --batch-check </dev/null
git_public=(env -i "HOME=$proof_home" "PATH=$PATH" "GIT_TERMINAL_PROMPT=0"
  "GIT_CONFIG_GLOBAL=/dev/null" "GIT_CONFIG_SYSTEM=/dev/null" git -c credential.helper=)
remote_candidate

# Stock Android gate needs API 36 and JDK 21; no emulator or production
# signing. This workflow and helper require explicit owner license approval.
java_home=""
android_home=""
if [[ "$group" == android ]]; then
  java_home=/usr/lib/jvm/java-21-openjdk-amd64
  if [[ ! -x "$java_home/bin/javac" ]]; then
    sudo apt-get update -qq
    sudo apt-get install -y openjdk-21-jdk-headless
  fi
  "$java_home/bin/javac" -version | grep -E '^javac 21([.]|$)'
  sdkmanager_bin="$(command -v sdkmanager)"
  android_home="$pilot_root/android-sdk"
  mkdir -p "$android_home" "$pilot_root/android-user"
  env -i "HOME=$proof_home" "PATH=$java_home/bin:$PATH" "JAVA_HOME=$java_home" \
    "ANDROID_HOME=$android_home" "ANDROID_SDK_ROOT=$android_home" \
    "ANDROID_USER_HOME=$pilot_root/android-user" \
    "$sdkmanager_bin" --sdk_root="$android_home" --licenses < <(yes)
  env -i "HOME=$proof_home" "PATH=$java_home/bin:$PATH" "JAVA_HOME=$java_home" \
    "ANDROID_HOME=$android_home" "ANDROID_SDK_ROOT=$android_home" \
    "ANDROID_USER_HOME=$pilot_root/android-user" \
    "$sdkmanager_bin" --sdk_root="$android_home" --install 'platforms;android-36' 'build-tools;36.0.0' 'platform-tools'
  test -f "$android_home/platforms/android-36/android.jar"
  test -d "$android_home/build-tools/36.0.0"
fi

# Fetch exact candidate and current main anonymously with preflighted Git.
# No CircleCI source checkout or deploy key.
remote_candidate
cd "$repo"
git remote add origin "$public_url"
"${git_public[@]}" fetch --quiet --no-tags origin \
  +refs/heads/main:refs/remotes/origin/main \
  "+refs/pull/$pr/head:refs/pilot/head"
test "$(git rev-parse refs/pilot/head)" = "$head"
test "$(git rev-parse refs/remotes/origin/main)" = "$base"
git merge-base --is-ancestor "$base" "$head"
git checkout --quiet --detach "$head"
tree="$(git rev-parse 'HEAD^{tree}')"
printf 'repo=alimkhann/Hadithly pr=%s head=%s base=%s tree=%s mode=split group=%s\n' "$pr" "$head" "$base" "$tree" "$group"
current_candidate() {
  test "$(git rev-parse HEAD)" = "$head"
  test "$(git rev-parse 'HEAD^{tree}')" = "$tree"
  test -z "$(git status --porcelain)"
  remote_candidate
  printf 'Candidate rechecked (exact PR head and current main)\n'
}
current_candidate
# Gate implementation changes need their own stock local workflow review,
# never this alternate evidence path.
git diff --quiet "$base" "$head" -- scripts/local-ci.py scripts/test_local_ci.py scripts/quality.py .circleci

workers="$("$python_bin" -I -B -c 'import os; print(max(1,min(4,(os.cpu_count() or 2)-1)))')"
safe_env=(env -i "HOME=$proof_home" "PATH=$PATH" "TMPDIR=$pilot_root/tmp"
  "USER=$(id -un)" "LANG=$proof_locale" "LC_ALL=$proof_locale" "CI=true"
  "GIT_TERMINAL_PROMPT=0" "GIT_CONFIG_GLOBAL=/dev/null" "GIT_CONFIG_SYSTEM=/dev/null"
  "PYTHONDONTWRITEBYTECODE=1" "UV_PYTHON_INSTALL_DIR=$UV_PYTHON_INSTALL_DIR"
  "UV_CACHE_DIR=$UV_CACHE_DIR" "VITEST_MAX_WORKERS=$workers")
if [[ "$group" == ios ]]; then
  safe_env+=("DEVELOPER_DIR=$DEVELOPER_DIR")
elif [[ "$group" == android ]]; then
  safe_env+=("JAVA_HOME=$java_home" "ANDROID_HOME=$android_home" "ANDROID_SDK_ROOT=$android_home"
    "ANDROID_USER_HOME=$pilot_root/android-user" "GRADLE_USER_HOME=$pilot_root/gradle")
fi
# No raw suite output in public logs; no receipt artifact upload, cache,
# production credentials or status write. Provider job exit is fail-closed.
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
run_private identity-diff-lock-fixtures "$python_bin" -B -c '
import runpy,sys
from pathlib import Path
sys.path.insert(0,str(Path("scripts").resolve()))
runner=runpy.run_path("scripts/local-ci.py")
base,head=sys.argv[1:]
if runner["check_scope"](base,head)=="corpus-audit":
    raise SystemExit("Corpus audit needs its dedicated stock gate")
runner["check_commit_identity"](base,head)
runner["run"]("git","diff","--check",base,head)
runner["check_document_links"](base,head)
runner["check_backend_lock"](base,head)
runner["configure_fixtures"]("all")
' "$base" "$head"
current_candidate
run_private dependencies npm ci --prefix backend
if [[ "$group" == shared ]]; then
  run_private local-ci-tests "$python_bin" -B scripts/test_local_ci.py
  run_private local-ci-lint uvx --from ruff==0.14.14 ruff check --select E4,E7,E9,F,I scripts/local-ci.py scripts/test_local_ci.py
  # The trusted local controller separately verifies live GitHub protection.
  current_candidate
  run_private shared uv run --python "$python_bin" --script scripts/quality.py shared --base "$base"
else
  # These fresh jobs cannot inherit generated local fixtures from shared.
  run_private convex-local-fixture node scripts/generate-convex-api-local.mjs --bootstrap
  current_candidate
  if [[ "$group" == android ]]; then
    run_private android uv run --python "$python_bin" --script scripts/quality.py android --base "$base"
  else
    run_private simulator-under-fixture-env "$python_bin" -I -B -c '
import json,subprocess,sys
devices=json.loads(subprocess.check_output(["xcrun","simctl","list","devices","available","--json"]))["devices"]
if not any(d["udid"]==sys.argv[1] and d.get("isAvailable",True)
           for key,rows in devices.items() if ".iOS-27-2" in key for d in rows):
    raise SystemExit("Fixture environment cannot see selected simulator")
' "$sim"
    run_private ios uv run --python "$python_bin" --script scripts/quality.py ios --base "$base" \
      --ios-simulator "$sim" --ios-derived-data "$pilot_root/DerivedData"
  fi
fi
current_candidate
printf 'RESULT split group=%s evidence complete; no protected status published\n' "$group"
