---
name: hadithly-native-review
description: Load this when changing, building, or verifying a Hadithly native app.
---

Choose one journey and record device/OS, build, locale, theme and text size.
Inspect the rendered app and interactions before proposing changes.

- Regenerate the Xcode project with XcodeGen after adding sources or changing
  the project configuration. Treat that configuration as the source of truth.
  Select the retained iPhone 18 Pro simulator explicitly and reuse its runtime.
- Default to the [Linux Android launcher](../../../docs/CODE_GUIDE.md#linux-android-setup)
  for fixture UI tests. Use the Mac for iOS. With a reserved Android
  emulator already running, run connected checks from the repo root through
  `python3 scripts/run-android-ui-tests.py --serial emulator-5554 --class package.Class#method`.
  For physical checks, follow the session's device gate and select one device
  explicitly. Avoid implicit all-device runs.
- When theme tokens change, keep their meaning and behavior aligned in both apps.

Review each platform against its own conventions. Consult installed Apple HIG
for iOS and one Material/Android guideline skill for Android. Parity means the
same capability, meaning, privacy and state transitions; layout and interaction
may differ. An iOS screenshot alone cannot establish Android's correct design.

Inspect hierarchy, navigation/back behavior, loading/empty/error states, touch
targets, focus, scrolling, wrapping and reduced motion where the journey uses it.
For language changes, check Arabic to English in the same process and revisit
Settings, including back-navigation and restarted state. Use representative long
copy and large text. Keep language-review approval distinct from layout evidence.

Return a ranked short list with reproduction, screenshot/trace path, user impact
and the smallest proposed repair. If asked to implement, fix only the selected
unit, rerun its original journey and verify the other native app's contract.
Keep fixtures and authenticated/device evidence labeled separately.
For corpus journeys, verify reading, installation, offline restart, update,
withdrawal, and rollback with real editions on the targets in the
[corpus development policy](../../../docs/evidence/HAD-57/README.md#development-and-release).
Check that eligible corpus reading and downloads work without a subscription.

Verify both apps for shared behavior. For changes isolated to one app, verify
that app. Record the device, build and results in the issue. Keep live device
and language acceptance visible after the local PR checks pass.
