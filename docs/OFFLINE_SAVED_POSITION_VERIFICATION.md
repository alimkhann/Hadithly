# Offline saved-position verification

November 6, 2026. A downloaded collection opened at a saved hadith could
produce a synthetic page containing only that hadith. That page reported one
page in the volume, so the reader could not continue through the download.
Both readers now locate the downloaded page containing the target and retain
the semantic landing. The offline outline resolves the target's volume from
the downloaded record.

The Android instrumented regression failed before the fix with two expected
pages and one actual page. After the fix it passed on `emulator-5554`, using
a verified downloaded fixture. It checks the saved landing, the next page,
and a switch into the next volume:

```sh
python3 scripts/run-android-ui-tests.py --serial emulator-5554 --class com.hadithly.app.features.reader.ReaderPendingTurnTest#offlineSavedTargetKeepsItsContainingPageAndCanContinue
```

The iOS reader-model test passed on the retained iPhone 18 Pro simulator. It
checks the saved landing, the next page, a target in the second downloaded
page, and a missing target:

```sh
cd ios
xcodebuild -project Hadithly.xcodeproj -scheme Hadithly \
  -destination 'platform=iOS Simulator,id=40FDE642-C9F1-46C4-83E3-4D2469BDE3A6' \
  -only-testing:HadithlyTests/OfflineStoreTests/testPendingReaderTurnsKeepVerifiedOfflineNamespace \
  test CODE_SIGNING_ALLOWED=NO
```

These checks use fixtures and forced reader fetch failures. They do not close
the cold airplane-mode Library and Continue journeys, stalled connection,
missing or corrupt download recovery, iOS cross-volume, physical-device, or
selected-language gates in the [cold-offline Reader issue](https://linear.app/hadithly/issue/HAD-19/restore-cold-offline-reader-opens-from-library-and-continue).
