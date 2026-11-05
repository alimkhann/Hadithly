# Ink Reveal verification

The [prototype comparison](#prototype) favored the overlapping stagger. The
first phrases are legible while the rest settle, and a long result finishes
within 720 ms of animation time. The completed translation is laid out once
when the response arrives. Opacity, blur, and the 4 pt or dp lift change only
how the glyphs are drawn. The translation has no visible label or divider.

A mounted row reveals a fresh result after it has shown the waiting state.
Cached and revisited translations display directly. Reduce Motion displays
the full text immediately. iOS 17 uses a whole-text reveal because SwiftUI
phrase rendering requires iOS 18. Android below API 31 uses the same stagger,
fade, and lift without GPU blur.

## Reading and feedback replays

The local artifacts are in
`/Users/alim/Developer/Artifacts/Hadithly/ink-reveal-20261105`.

| Platform | Reading pages | Feedback and actions |
| --- | --- | --- |
| iPhone 18 Pro simulator, iOS 27 | `ios-ink-reading.mp4` | `ios-ink-feedback.mp4` |
| emulator-5554, Android 16 | `android-ink-reading.mp4` | `android-ink-feedback.mp4` |

Both replays tap **Translate** on the production reader for Bukhari 1 with
Arabic visible and Bukhari 3 with Arabic hidden. The fixtures inject
representative English on iOS and Russian on Android. The long result is
scrolled after completion. iOS compares the Arabic and hadith header positions
before and after completion. Android compares the translation bounds and
rendered pixels between the first and settled frames. The Android reading clip
steps the test clock frame by frame, so playback can run slower than app timing.

The feedback fixtures cover waiting, completion, a retryable failure, a dated
cooldown, and the free allowance limit. They retry after the cooldown expires
and open and close **See plans**. The model receives fixture results locally
without paid translation requests.

Native checks use the iOS Reduce Motion setting and Android animator scale
zero. The iOS motion assertions passed. The Settings restore tap timed out
during teardown, and the original value was restored and read back through
simctl. The accessible translation and status labels are present. Android's
polite completion live region is asserted on the real reader. Listening to
VoiceOver and TalkBack remains a device check.

## Prototype

The throwaway `prototype.html` and comparison still are in the artifact
directory. The local branch `prototype/ink-reveal-20261105` retains the HTML
at `c0f7690`.
