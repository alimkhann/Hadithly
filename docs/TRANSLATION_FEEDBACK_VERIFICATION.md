# Reader translation feedback verification

The local [prototype branch](#prototype) compared a moving margin accent with
a small page fold. The margin leaves the original text in the reading flow and
becomes a short divider when the complete translation arrives. The page fold
adds a box around the status and introduces a second border at completion.

## Native replay

The recordings use Debug fixtures in the production hadith row and translation
slot. The app UI is English, the selected translation locale is Russian, and
the fixture uses English result text so reviewers can read it. Both runs use
the Paper reader theme and default reading sizes. The fixtures supply state,
text, and retry dates locally.

| State | Visible result |
| --- | --- |
| Waiting | The original text stays visible above “Preparing translation…” and a moving margin mark. |
| Complete | The full fixture translation appears immediately and the mark settles into a divider. |
| Retryable error | The resting mark appears beside “Translation couldn’t finish” and an enabled **Try again**. |
| Temporary rate limit | The status shows the retry date and time and disables **Try again** until the deadline. |
| Free allowance used | The status shows the balance, reset time, and **See plans**. |

The recordings are local to
`/Users/alim/Developer/Artifacts/Hadithly/translation-feedback-20261105`.

- `ios-translation-feedback.mp4` runs on the iPhone 18 Pro simulator with iOS 27.
- `android-translation-feedback.mp4` runs on emulator-5554 with Android 16.

## Motion and accessibility

The native tests compare rendered pixels while waiting with motion on and off.
The iOS test uses the system Reduce Motion switch. The Android tests use
animator scales 1 and 0 and restore the original setting. The Android tests
assert the polite live region and its completion label in the production row.
The iOS reader posts low-priority VoiceOver announcements for status changes.
The iOS tests check the accessible status labels and controls. Spoken output
from VoiceOver and TalkBack still needs a listening pass. Apple requires a
physical device for [VoiceOver testing](https://developer.apple.com/documentation/accessibility/performing-accessibility-testing-for-your-app).

Eleven iOS UI tests passed across the focused runs. Nine Android instrumented
tests passed across the recording and regression runs. They cover cached guest
reading, sign-in guidance, cooldown retry gating, allowance reset, and free and
Pro quota actions. The completion announcement translations are drafts pending
native-language review.

## Prototype

The throwaway HTML is on the local `prototype/translation-feedback-20261105`
branch at `b7a6b24`. The artifact directory contains the same HTML and both
comparison screenshots.
