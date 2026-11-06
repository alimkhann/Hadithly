# Suggest a translation UI verification

## Scope

The iOS and Android sheets show the hadith reference and selected language, label the proposed text, and group source links and files under Evidence. The existing draft, evidence limits, upload, review, and rights rules remain in place. No backend, schema, deployment, or account changes were made.

The iOS screenshot uses synthetic fixture data: [editable form](verification/suggestion/ios-form.png).

## Checks

- iOS: the signed simulator build passed. `EvidenceProcessingUITests/testEditableEvidenceFormAndSubmissionStates` exercised the on-screen keyboard, an invalid link, a valid link, upload progress, synthetic success, and synthetic failure. `testEditableEvidenceFormAtAccessibilityTextSize` exercised the editor and link field at accessibility size 5. Both passed on iPhone 18 Pro, iOS 27.
- Android: the guarded `TranslationSubmissionFieldsTest` passed all three cases on `emulator-5554`, Android 16. It exercised the actual signed-out sheet and dismissal; editable fields at 1.6x font scale, invalid and valid links, removal, and the file control; actual IME visibility; and shared submit and feedback controls through synthetic upload, failure, retry, and receipt. `EvidenceProcessingStatusTest` passed five status cases.
- iOS: the real guest journey `Phase4TranslationFlowTests/testEvidenceSuggestionRequiresSignInAndAdminQueueStaysHidden` passed on the retained iPhone 18 Pro simulator. It opened Bukhari, invoked the suggestion action, showed the sign-in notice, and dismissed the sheet.
- The production-reader long-hadith fixture initially reproduced a menu selection failure. Touch-observer state updates invalidated the reader while the native menu handled the tap. With touch activity held outside observable view state, both `ReaderR6AUITests/testGuestCanOpenTranslationSuggestionFromLongHadith` and `testGuestCanOpenTranslationSuggestionFromMenu` passed. `ReaderPagingTests/testIdleTouchActivityWaitsForReleaseAndEightQuietSeconds`, `ReaderR5UITests/testReaderChromeIdleAndSettingsDetent`, and `testReaderIdleTimerWaitsForTouchRelease` passed. The latter held for nine seconds, checked controls after release, and observed idle collapse. `ReaderR5UITests/testVerifiedOfflineReaderTurnsForwardAndBackWithoutLiveReads` also passed after the repair.

Run the Android checks with `JAVA_HOME` set to JDK 21 and `python3 scripts/run-android-ui-tests.py --serial emulator-5554 --class com.hadithly.app.features.reader.TranslationSubmissionFieldsTest`. The iOS checks use the `LA2Verification` or `Phase4Live` scheme with the explicitly selected iPhone 18 Pro simulator and simulator signing enabled.

The editable fixtures do not send a submission or prove the live service, file picker, or draft restoration. The Android keyboard check uses a hosted form fixture rather than the complete sheet. VoiceOver, TalkBack, physical devices, native-language review, and prior release gates remain open. The iOS fixture simulates submission outcomes only in Debug automation; it bypasses remote submission and draft persistence.
