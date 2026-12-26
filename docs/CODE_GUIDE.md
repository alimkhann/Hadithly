# Hadithly code guide

## Design around the journey

- Name files and symbols for behavior. Use names such as `ReaderPageLanding`
  for code the next maintainer will need to find. Keep production code and
  automation fixtures in clearly named files when splitting a feature.
- Screens render state and send actions. Reader models own reading state and
  rules. Keep presentation and lifecycle in the native entry module. Supply
  concrete dependencies at app startup or at an existing fixture seam.
- Give a decision one owner. Extract a helper when its name explains a rule,
  when several callers use that rule, or when it gives a complex step a clear
  result. Keep orchestration readable in one place. Add an interface when a
  concrete alternative adapter needs it.
- Express intent in names and types. Use comments for required directives,
  licenses, and external constraints the code cannot express. Delete comments
  that repeat the next statement or describe an old implementation.
- Keep query bounds and continuation explicit. Check the path that runs in the
  app before changing a subscription or deleting a caller. Measure requests,
  rows, bytes, or frame work when proposing a performance change.
- Keep tests that verify different behavior, including privacy, recovery, and
  data integrity. Prefer testing through the interface callers use. Check
  selectors, launch flags, resource references, and build targets before
  removing apparent dead code.

## Keep a development checkout small

For a new checkout, leave historical verification files in Git until you
need them. From the parent directory, run

```sh
git clone --no-checkout --filter=blob:none https://github.com/alimkhann/Hadithly.git
cd Hadithly
git sparse-checkout set --no-cone '/*' '!/docs/verification/'
git checkout main
```

This keeps both apps, the backend and the shared checks available. Run
`git sparse-checkout disable` before replaying historical evidence or
editing that directory. Git may fetch the missing files on demand.

## Choose the verification host

Use Linux for backend, corpus, shared and Android work. Run iOS checks on
the Mac. From Linux use `ssh mac`, and from the Mac use `ssh omarchy`.
Use the local shell when already on the selected host. Keep one writer.
For a remote check, fetch the pushed issue branch in the other clone and
create a clean detached worktree at the exact commit. Verify `git rev-parse HEAD`
on both sides. Keep credentials, fixture configuration and caches local.

Run independent Android and iOS checks concurrently when both are needed.
Reserve the simulator or emulator only for device tests. If a host is busy,
continue independent work on the other one. For the required PR status,
run the publisher once on Linux for Android-only or non-native scopes and
on the Mac for iOS or full scope. The full publisher still runs every group
on one host. Avoid repeating groups just to warm caches.

### Group remote checks

Collect related read-only checks in one command on the target host.
Use the matching direction below before choosing a worktree. Both commands
report the fetched main commit first and the current checkout second.
The checkout can be on another branch.

From Linux to the Mac

```sh
ssh -o BatchMode=yes mac 'cd ~/Developer/Projects/Apps/Hadithly &&
  git rev-parse origin/main HEAD &&
  git status --short &&
  git worktree list'
```

From the Mac to Linux

```sh
ssh -o BatchMode=yes omarchy 'cd ~/Projects/apps/Hadithly &&
  git rev-parse origin/main HEAD &&
  git status --short &&
  git worktree list'
```

For a noninteractive Mac shell, add `/opt/homebrew/bin` to the remote
`PATH` before running `gh`. For Linux Android checks, source the
[Linux environment](#linux-android-setup) in the remote shell.

Use the issue worktree for subsequent commands. When checks depend on
earlier results, use a short-lived SSH control socket for that host in
the same shell. Open it inside a private temporary directory, close it
at exit and leave the user's SSH configuration alone.

```sh
(
  set -eu
  dir=$(mktemp -d)
  socket="$dir/control"
  trap 'ssh -S "$socket" -O exit mac 2>/dev/null || true; rmdir "$dir"' EXIT
  ssh -o BatchMode=yes -o ControlPersist=60 -S "$socket" -MNf mac
  ssh -S "$socket" mac 'xcodebuild -version'
  ssh -S "$socket" mac 'xcrun simctl list devices available'
)
```

Keep user decisions and writes separate from inspection. Reads of local
Git refs describe the last fetch. Refresh them before integration.

### Linux Android setup

On the configured Linux host, run `source ~/.config/hadithly/android.sh`
in the shell that will run the checks. This selects JDK 21, Node 22 and
`$HOME/Android/Sdk`. Use the fixture configuration described below.
For a focused UI run from the repo root, pass one or more method selectors
to the host's launcher, for example

```sh
hadithly-android-test com.hadithly.app.FirstReadingContentTest#dailyOriginIsVisible
```

The launcher takes the local CI device lock, starts `Hadithly_API_36`
on `emulator-5554`, waits for Android to boot, invokes the guarded runner
and shuts down its own emulator. It declines a busy lock or an attached
target. Leave other sessions running. Batch related methods in one call.
The default endpoint is a loopback fixture. For live tests, configure
the authorized development target separately.

For another Linux host, use JDK 21, Node 22, SDK platform and build tools
36, platform tools, the Android Emulator and KVM. The retained AVD uses
a Pixel 5 profile, Google APIs 36 x86_64, two cores and 2560 MiB of RAM.
With an explicitly reserved emulator, use the guarded runner directly
as described in the [native review skill](../.agents/skills/hadithly-native-review/SKILL.md).

## Compile Android changes in a fresh worktree

For a quick Kotlin check across trusted worktrees, reuse the local Gradle
build cache. Use JDK 21, Android SDK 36 and a fixture checkout with
`android/secrets.properties` copied from its example. From the repository
root, run

```sh
(cd android && CONVEX_URL=http://127.0.0.1:3210 ./gradlew --build-cache --max-workers=2 :app:compileDebugKotlin)
```

A matching compile prints `FROM-CACHE`. Changes to Kotlin sources or
compiler inputs can require a rebuild. Use `--no-build-cache` instead to
investigate a suspected stale output. This probe needs no emulator. Run
the selected tests and the PR gate separately.

## Run the quality checks

Use Python 3.12, uv 0.7.21, Node 22, JDK 21, Android SDK 36, Xcode 27.2
(build 27B52), `jq`, and `rg`. Run `npm ci --prefix backend` to install the
versions in the lockfile. Use the checked-in Xcode project. Regenerate it with
XcodeGen when sources or `ios/project.yml` change.

From the repository root, choose the retained iPhone 18 Pro ID with
`xcrun simctl list devices available` and pass that ID to the quality command.

```sh
uv run --script scripts/quality.py --ios-simulator <simulator-udid>
```

Use `shared`, `android`, or `ios` after the script path to run one group of
checks. Run the relevant checks locally before pushing. GitHub Actions stays
disabled under the [integration workflow](agents/issue-tracker.md#integrate-through-main).
Use `--ios-derived-data` to reuse a local Xcode cache. The iOS tests use synthetic
configuration and ad hoc signing for the simulator. Run Android
instrumentation through the guarded runner and select `emulator-5554` explicitly.

Builds, unit tests, resource checks, workflow errors and the configured
correctness rules fail anywhere in checked sources. Style findings block on
added or edited lines. The command lists counts and saves the full findings
under `.quality-reports/`. Once a file is clean,
add it to `FULL_STYLE` in [quality.py](../scripts/quality.py) so every line
stays enforced. When fixing a rule, use the diagnostic and its path. Keep
generated code, vendored assets, and historical evidence out of lint scope.

The style comparison defaults to the merge base with `origin/main`. Use
`--base HEAD` for just local changes or pass the branch's review base. Older
ancestors of the first cleanup checkpoint use that checkpoint as the earliest
style comparison.

The launch site's source check validates the Android link
template while the Play signing fingerprint is pending. Run
`bash scripts/check-launch-site.sh` to require the release association file.

Run the dependency-free design checks before a UI review:

```sh
python3 scripts/check-design-tokens.py --base origin/main
python3 scripts/check-native-palette.py
```

The token lint rejects new inline web styles, new literal values in monitored
CSS properties, and new hard-coded native colors outside the shared theme
owners. Existing occurrences can be removed without resolving unrelated
legacy values. The native palette check compares all twelve appearances and
measures text contrast against each preset's three surfaces. These checks run
in every quality group. They catch repeatable mistakes, not whether a layout
reads well. Record rendered light, dark, large-text and RTL checks as relevant
on the issue before merging a visual change.

See the [architecture map](ARCHITECTURE.md) for the current owners.

## Run local CI for a pull request

Run the local publisher from a clean worktree at the pushed PR head. Use a
trusted Hadithly branch and authenticate `gh` with write access.

```sh
python3 scripts/local-ci.py --pr <number>
```

The runner selects checks from the committed diff against current main.
Let it validate new Markdown links in batches. Use Git with
`cat-file -Z` support on both hosts. Avoid repeating per-link Git calls.

- Documentation and instruction changes get whitespace and new repository
  link checks. They skip app builds, unit tests and simulator tests.
- Existing plain text edits to allowlisted display labels in native catalogs use the copy
  scope. It compares committed catalog structure and runs the localization
  audit without starting Gradle, Xcode, or a simulator. New keys, format
  changes, mixed code and sensitive copy do not qualify. The same exact-head
  status is required, and `--full` still forces all suites.
- Local CI publisher changes get those consistency checks, runner tests,
  Ruff and a live read of the required GitHub status policy.
- The allowlisted HAD-57 corpus audit gets workflow checks, audit fixtures, and
  matrix consistency checks. Replay the pinned datasets separately using the
  [corpus audit instructions](evidence/HAD-57/REPRODUCE.md).
- A diff limited to ordinary backend test files runs those tests and backend
  type checking. A one-app diff gets that app's build, tests and lint plus
  the localization audit and consumer privacy guard.
- Shared behavior, generated contracts, security-sensitive paths, runtime
  backend changes, mixed code scopes and uncertain changes get the full
  suite. Use `--full` for release candidates or whenever review calls for
  broader verification. Require a successful full-scope status in that case.

Full local CI caps Vitest at four workers while TypeScript runs alongside
the backend tests. To use the same cap for a standalone shared check on
a machine with at least five logical CPUs, run
`VITEST_MAX_WORKERS=4 uv run --script scripts/quality.py shared`.

Use Node 22 for backend and app checks. Pass `--ios-simulator <udid>` when the
scope includes iOS. Native checks use placeholder configuration and a device
lock. For trusted PR runs on the same Mac, the publisher defaults to
`$HOME/Library/Caches/Hadithly/DerivedData-27B52` under that lock.
Use `--ios-derived-data <path>` for a separate cache or `--ios-worktree-cache`
for Xcode's default location. Sharing the cache avoids one package checkout
per worktree. Keep concurrent builds in separate directories and save required
`.xcresult` bundles outside the cache. Each head still runs the selected tests.

Android-only PRs can run on Linux. Set `JAVA_HOME` to JDK 21 and
`ANDROID_HOME` to the Android SDK with platform 36 installed. The publisher
creates the placeholder configuration in a clean issue worktree. Full checks
still need macOS. The publisher rechecks the PR head and main after shared
checks and after Android, before it starts the next build. If either commit
changes, synchronize the branch and rerun the gate.

When the Mac preflight reports low disk space, take the verification lock and
reclaim inactive build intermediates and verified duplicate package caches.
Preserve source checkouts, the package cache the run needs, simulator data,
release archives, and verification receipts. Recheck free space with the same
preflight before retrying.

One required `Hadithly local quality` status reports the checks that ran and
why other suites were skipped. It applies to the exact pushed head and current
main. Repeat it after a head or base change. For behavior changes, run the
focused regression at the affected entry point and record the result in Linear.

## Review without PR comments

The required local quality check is the default review signal. It rejects changed
backend npm lockfiles that add non-registry sources or lack SHA-512 integrity
before any dependency is installed. This is an offline provenance check, not
an advisory database. For a separate advisory lookup, run
`npm audit --prefix backend --omit=dev`; this queries the configured npm registry
and publishes nothing to GitHub.

CodeRabbit is manual-only. When a real review is worth an inline discussion
and the existing free eligibility allows it, request `@coderabbitai full review`
on that PR. Do not automate that command or turn on a paid plan. Keep routine
findings in the local quality result rather than starting a second review bot.

## Integration pitfalls

- Supply `Double` for Convex `v.number()` arguments in Swift and Kotlin.
  Android wire numbers decode as `Double`. Name reified return types and run
  Convex calls and subscription collection on `Dispatchers.IO`.
- Reopen private subscriptions on authentication transitions. Match Clerk's
  verified Convex audience and frontend issuer. Put `"use node"` in each
  Convex file that depends on the Node runtime.
- Use the same pagination boundaries for Reader target lookup and page
  serving. Preserve exact targets when Android supplies a synthetic initial
  pager page. Verify native gesture ownership when changing page turns.
- Inspect development devices with the
  [guarded native review procedure](../.agents/skills/hadithly-native-review/SKILL.md).
  See the [Android targeting incident](ANDROID_UI_TARGET_INCIDENT.md).
- Install and verify a credential replacement before revocation. Use stdin
  for secret values and keep secret output away from logs. Listing Convex
  environment variables and cutting on `=` can leak multiline values.
