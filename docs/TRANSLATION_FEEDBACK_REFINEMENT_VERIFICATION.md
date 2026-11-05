# Centered translation feedback verification

Both readers show centered copy and state icons while a translation is
unavailable. “Translating” stays in place while a highlight travels across its
letters. The status fades out as Ink Reveal begins. Translate, Retry,
sign-in guidance, allowance changes, and cooldown expiry use the same fade.
Reduce Motion displays static feedback and skips the fade.

The local fixture recordings are in
`/Users/alim/Developer/Artifacts/Hadithly/translation-feedback-refinement-20261105`.

- `ios-translation-feedback.mp4` runs on the iPhone 18 Pro simulator with iOS 27.
- `android-translation-feedback.mp4` runs on emulator-5554 with Android 16.

The fixtures use the production reader and local translation results. They
tap Translate, reveal the result, retry a failure, wait for a dated cooldown
to expire, and open and close the plans sheet after an allowance rejection.

Both interaction replays passed. The iOS test compared pixels with Reduce
Motion on and off and restored the simulator setting. Android checked static
feedback at animator scale zero. The quota, cache, and retry regressions passed.
Spoken VoiceOver and TalkBack checks remain open.
