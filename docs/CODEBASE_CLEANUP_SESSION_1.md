# Codebase cleanup session 1 verification

November 28, 2026. The test targets were the retained iPhone 18 Pro on the
iOS 27.0 simulator and Android 16 on `emulator-5554`. Xcode build 27A266a
and JDK 21 were selected explicitly. The native UI checks used local fixtures.

## Reproduced before editing

| Check | Baseline |
| --- | --- |
| Android Lint | 8 errors, 156 warnings and 9 hints. Five Reader opening strings lacked 14 locales. Reader read configuration through `LocalContext`, and both Glance widgets read `StateFlow.value` in composition. |
| Android unit tests | 237 passed and 3 localization resource tests failed. |
| iOS simulator build | Passed with four main-actor diagnostics in Reader brightness and one deprecated interpolation in a Reader fixture. |
| Full iOS tests | A typography test expected removed Arabic bold to affect layout. A warm-cache test supplied an empty page, which the store rejects for caching. The existing worktree catalog had seven entries with no localizations. An unsigned UI test app crashed in Clerk with Keychain OSStatus -34018. |
| Fresh backend checkout | Types and tests depended on ignored generated Convex files. The previous CI command assumed those files existed. |

## Native changes

Android now has 70 draft strings for the five opening failures. Reader's
translation resources update with tracked Compose configuration. Both widgets
resolve the initial fallback locale before composition and observe later
locale changes. Snapshot locale still controls populated widget text.

Swift declares the brightness read and write closures main-actor isolated.
The debug loading label uses verbatim interpolation. The typography test
checks translation bold, and the warm-cache test uses a cacheable page and
waits for the warm operation before opening the page. Simulator UI tests
use synthetic configuration and an ad hoc signature for Keychain entitlements.

The comment review removed 13 Reader lines that repeated the code or described
older behavior. Required dependency metadata and interpreter directives stay.
There are no new inline lint suppressions.

## Quality command and CI

The [code guide](CODE_GUIDE.md) has the local command, pinned tool setup, and
style policy. CI invokes the same script for its shared, Android, and iOS jobs.
The shared check validates the existing localization and generated-wire
contracts, generates Convex files without deployment access, runs backend
typecheck and tests, and checks the launch site's source files. The release
site check still requires the real Android association file.

| Check | Result |
| --- | --- |
| Backend | Clean checkout with `npm ci` and local Convex bootstrap passed typecheck and all 592 tests across 49 files. |
| iOS | Debug and Release simulator builds passed. All 450 enabled unit tests passed, and 9 opt-in tests skipped. The brightness slider and both rotation-lock cases passed. The brightness unit tests check restoration after suspension and external changes. |
| Android | Debug and Release builds passed. All 240 unit tests passed. Android Lint reports 0 errors, 156 warnings and 9 hints. Typical warnings cover outdated dependencies, unused resources, plural quantities and Compose conventions. |
| Android emulator | Passed brightness, Slide and Curl rotation lock, opening outline and page failures with Retry and Close, and the reader corner's translation locale. The actual Glance widget host rendered all 15 locales on rerun after one attempt stalled at Kazakh. |
| Site and resources | Source-site and App Store metadata checks passed. The clean catalog audit reported 0 structural failures on each native app. Generated analytics and library sync checks passed. |
| Style regression | A temporary untracked JavaScript file with one unused variable made the same shared command exit 1 with `no-unused-vars`. The fixture was removed. |

The check found zero blocking style issues. Existing inventory includes
14,685 swift-format, 62,462 ktlint, 304 ESLint, 199 Ruff, 8 HTML Validate, and
84 Stylelint findings. ShellCheck and actionlint passed. Detailed inventories
are in the ignored `.quality-reports/` directory. A lint finding is a
diagnostic, so several can refer to the same line or formatting change.
The Android compiler still reports pre-existing deprecated icons and SDK
properties, redundant null checks, and a data-class copy visibility warning.
The final iPhone simulator builds emitted no Xcode build warnings.

### Rerun after the three cleanup sessions

On November 28, the quality command was rerun in an isolated checkout
of `24a8ff1` with the widget formatting fix. Android passed its Debug and
Release builds and all 240 unit tests. Android Lint reported zero errors.
The changed-line ktlint gate passed after formatting one call in
`ContinueReadingWidget`. The iPhone simulator passed 450 unit tests with
nine opt-in tests skipped. The three brightness and rotation UI tests and
the Release build also passed. The swift-format gate reported zero
blocking findings.

The shared job passed with Node 22 and dependencies installed from the
lockfile. It ran all 599 backend tests, type checking, the existing
site and resource checks, and every shared lint gate. Two tests exceeded
the five-second limit during the earlier run alongside native builds.
Both passed in the isolated shared run.

The latest hosted run was for remote commit `6e2c361`. GitHub reported a
billing-related block before any of its three jobs ran a step. The
workflow uses the documented hosted `xcode-27` image, which includes
Xcode `27A266a` and the iPhone 18 Pro simulator on iOS 27.0. Hosted
execution of the new workflow remains open.
[GitHub runner image specification](https://github.com/actions/runner-images/blob/main/images/macos/xcode-27-arm64-Readme.md#xcode)

## Architecture audit

The [architecture map](ARCHITECTURE.md) records current ownership and code
paths. The private HTML audit compares Reader entry, fixture placement, and
data reads. Chromium rendered all three diagrams on desktop and at 390 px
without horizontal overflow or remote requests.

Reader entry is next. The iOS Today and Library flows duplicate the
fresh-or-resume decision. Android Today still opens its shelf fresh. Preserving
that difference or aligning the two entry points belongs to the next session.
Fixture separation follows Reader entry. Data-read changes require paired
measurements of exact open and paging, including the Saved compatibility
subscription both native apps still use.

## Open gates

- Native-language review of the 70 Android strings remains open.
- The earlier Xcode iPad orientation configuration warning remains an open
  product decision. It did not appear in the iPhone simulator build. The app
  declares portrait and both landscape orientations on an iPad-capable target.
- The owner's unrelated iOS catalog and Python cache remain in the original
  working tree. The catalog's seven missing locale groups make its resource
  check fail there. Native and shared checks used an isolated checkout with
  the committed catalog.
- Hosted CI, physical-device acceptance, and live or offline acceptance are
  open. The release site check awaits the Play App Signing fingerprint.
