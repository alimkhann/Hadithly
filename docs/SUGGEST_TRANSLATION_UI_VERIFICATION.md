# Suggest a translation UI verification

## Scope

The iOS and Android sheets show the hadith reference and selected language, label the proposed text, and group source links and files under Evidence. The existing draft, evidence limits, upload, review, and rights rules remain in place. No backend, schema, deployment, or account changes were made.

The iOS screenshot uses synthetic fixture data: [editable form](verification/suggestion/ios-form.png).

## Checks

- iOS: the signed simulator build passed. `EvidenceProcessingUITests/testEditableEvidenceFormAndSubmissionStates` exercised an invalid link, a valid link, upload progress, synthetic success, and synthetic failure. `testEditableEvidenceFormAtAccessibilityTextSize` exercised the editor and link field at accessibility size 5. Both passed on iPhone 18 Pro, iOS 27.
- Android: the guarded `TranslationSubmissionFieldsTest` passed on `emulator-5554`, Android 16. It exercised the actual signed-out sheet and dismissal, plus editable fields at 1.6x font scale, invalid and valid links, removal, and the file control. `EvidenceProcessingStatusTest` passed five status cases.
- The iOS guest test first failed at stale onboarding setup. A local retry followed current guest onboarding and opened the reader, but the reader context menu clipped the suggestion action. A second attempt to scroll the menu did not open the sheet. The real iOS guest entry remains unverified. The test setup experiment was not retained.

The editable fixtures do not send a submission or prove the live service, file picker, draft restoration, or actual software-keyboard visibility on Android. VoiceOver, TalkBack, physical devices, native-language review, and prior release gates remain open. The iOS fixture simulates submission outcomes only in Debug automation; it bypasses remote submission and draft persistence.
