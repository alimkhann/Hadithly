# Reader exit verification

November 5, 2026. The reader now stays open on an iOS zoom dismissal drag and
on Android system Back. Its Close control still exits. These checks used the
retained iPhone 18 Pro simulator on iOS 27 and `emulator-5554` on Android 16.
They do not replace physical-device or screen-reader acceptance.

## iOS

The Library collection entry reproduced the defect before the fix. After a
fast downward drag, neither the opening identity nor reader text remained.
With `interactiveDismissDisabled()` on the reader presentation, the same test
found the reader still present and closed it with its accessible Close button.
The opening and closing zooms are visible in the sampled frames for
[opening](verification/reader-exit/ios-opening-zoom.png) and
[closing](verification/reader-exit/ios-closing-zoom.png). The frames show a
loading collection and do not establish loaded-reader timing.

`ReaderR5UITests.testReaderChildSheetDismissAndFocusedExit` used a fixture
with the same dismissal restriction. It kept a loaded reader open after a
downward drag, dragged Settings closed, entered focus, revealed the controls,
and closed the reader. The failed-page opening fixture
closed and retried. The Continue fixture saved and restored the same hadith
anchor and partial-row fraction for short and tall rows. The offline paging
fixture turned forward and back inside a presentation with the same dismissal
restriction.

```sh
cd ios
xcodebuild -project Hadithly.xcodeproj -scheme LA2Verification \
  -destination 'platform=iOS Simulator,id=40FDE642-C9F1-46C4-83E3-4D2469BDE3A6' \
  -only-testing:HadithlyUITests/ReaderR5UITests/testCollectionZoomReaderIgnoresDismissalDrag \
  -only-testing:HadithlyUITests/ReaderR5UITests/testReaderChildSheetDismissAndFocusedExit \
  -only-testing:HadithlyUITests/ReaderR5UITests/testOpeningPageFailureCanRetryAndClose \
  -only-testing:HadithlyUITests/ReaderR5UITests/testContinueRestoresPersistedSemanticPositionForShortAndTallRows \
  -only-testing:HadithlyUITests/ReaderR5UITests/testVerifiedOfflineReaderTurnsForwardAndBackWithoutLiveReads test
```

The tests passed in separate runs. Initial iOS experiments incorrectly used the
Library button's accessibility existence as a dismissal signal. That button
remained in the accessibility tree behind the reader. The committed regression
checks reader content directly. No UIKit transition probe remains.

## Android

Before the fix, the system Back test failed with `expected:<0> but was:<1>`
for reader close callbacks. The same test now passes. It closes Contents with
Back and with a downward drag, checks that root Back leaves the reader open,
then enters and leaves focused reading and invokes the accessible close action.
The failed-open Close, focused Settings, rendered page swipe, and semantic
Continue anchor and fraction checks also passed on the guarded emulator.

```sh
JAVA_HOME=/Users/alim/Library/Java/JavaVirtualMachines/openjdk-21.0.1/Contents/Home \
  python3 scripts/run-android-ui-tests.py --serial emulator-5554 \
  --class 'com.hadithly.app.features.reader.ContentsNavigationTest#systemBackKeepsReaderOpenUntilExplicitClose' \
  --class 'com.hadithly.app.features.reader.ContentsNavigationTest#openingPageFailureCanRetryAndClose' \
  --class 'com.hadithly.app.features.reader.ContentsNavigationTest#idleFocusAndSettingsKeepReaderPosition' \
  --class 'com.hadithly.app.features.reader.ReaderRecentPositionTest#renderedContinueReadingRestoresSemanticAnchorAndFraction' \
  --class 'com.hadithly.app.features.reader.ReaderPendingTurnTest#renderedVerifiedOfflinePageSwipeAndReturn'
```

The checks ran in two invocations. Android's `ReaderEntry` and its explicit
close callback are unchanged from the [collection-opening session](READER_OPENING_VERIFICATION.md),
which recorded the entry motion. This session did not capture a new Android
motion recording. The change adds no strings, backend, schema, API, migration,
credential, or external-service changes. Existing language,
accessibility, physical-device, offline, and release gates remain open.
