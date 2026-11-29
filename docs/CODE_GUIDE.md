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

## Run the quality checks

Use Python 3.12, uv 0.7.21, Node 22, JDK 21, Android SDK 36, Xcode 27.0
(build 27A266a), `jq`, and `rg`. Run `npm ci --prefix backend` to install the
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
style comparison. The launch site's source check validates the Android link
template while the Play signing fingerprint is pending. Run
`bash scripts/check-launch-site.sh` to require the release association file.

See the [architecture map](ARCHITECTURE.md) for the current owners.

## Run local CI for a pull request

Run the local publisher from a clean worktree at the pushed PR head. Use a
trusted Hadithly branch and authenticate `gh` with write access.

```sh
python3 scripts/local-ci.py --pr <number>
```

The runner selects checks from the committed diff against current main:

- Markdown-only changes to repository guides and skills get the diff and
  whitespace check. Review changed links and examples in the PR.
- Changes isolated to Android or iOS get that app's build, tests and lint,
  plus the localization audit and consumer source guard.
- Backend, shared contracts, tooling, mixed-platform and unknown changes get
  the full suite. Use `--full` when a change needs broader verification.
  Require a successful full-scope status for the reviewed head in that case.

Use Node 22 for code checks and pass `--ios-simulator <udid>` for iOS.
Native checks use placeholder configuration and a per-Mac-user device lock.
`--ios-derived-data` reuses the local Xcode cache. The `Hadithly local quality`
status names the checks that ran. It applies to the exact PR head and current
main. Repeat it after a head or base change, and record any focused device or
release acceptance separately.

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
