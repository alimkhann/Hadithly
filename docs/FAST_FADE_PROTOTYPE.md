# Fast Fade prototype

November 11, 2026. Fast Fade is selectable in Reader Settings on both apps;
Slide remains the default. The selection is stored on the device and takes
effect in the open reader. Reduce Motion uses the existing pager.

The iOS reader keeps the outgoing prepared page stationary through a drag and
fades the prepared destination after a committed turn.

The Android candidate passed settled-position tests but failed visual review.
In `android-fast-fade-final.mp4`, a full blank reader frame is visible around
11.65 seconds during a page handoff. A subsequent retained graphics-layer
candidate in `android-stable.mp4` still shows side-by-side motion during a
short drag around 12 to 13 seconds. Its recorded layer did not freeze the
moving pager content. Both candidates were removed from the app. Do not use
passing settled-state tests as proof that the animation is correct.

## Android inactive-page implementation

The Android implementation keeps an inactive copy of the current
reader page behind the pager. It synchronizes the copy's list position while
idle, holds that page during a turn, and fades in the committed destination
after the pager returns to center. The pager remains the input owner. The copy
does not expose page-viewport semantics and its reader effects are inactive.
The copy is composed only while Fast Fade is selected and motion is enabled.

The first version composed the copy on drag start. `android-clone.mp4` shows
a blank reader page around 24.05 seconds. Keeping the copy drawn before the
drag removed that blank from the later sampled recording `android-drawn.mp4`.
Frames were inspected at four per second; this does not cover every rendered
frame. Recordings and scrolled-page images are in
`/Users/alim/Developer/Artifacts/Hadithly/fast-fade-clone-20261111/`.

The guarded Android 16 emulator tests covered a scrolled long row, short
cancellation, repeated forward and reverse cross-volume turns, an unavailable
destination with success and cancellation, RTL large text with accessibility
page actions, and reduced motion. The scrolled-page images before and during
the held drag are byte-identical. The isolated guest fixture observed no extra
translation-default reads or progress writes while the copy was held. It does
not verify signed-in generation or spoken TalkBack.

One same-fixture `gfxinfo` comparison included idle, vertical scroll,
canceled drags, and repeated turns. Slide reported 103 frames, 87 janky,
median 34 ms and p95 117 ms. Fast Fade reported 104 frames, 83 janky,
median 32 ms and p95 101 ms. Raw outputs are `slide-gfx.txt` and
`fade-gfx.txt` beside the recordings. This heavily loaded emulator sample
does not establish smoothness, a causal improvement, or physical-device cost.
The copy adds a second composed page while Fast Fade is enabled; memory
and performance remain open. The original animator duration scale of 0 was
restored and read back.

The iOS experiment was tested on the retained iPhone 18 Pro simulator with
iOS 27. Its initial UI test covered a short canceled drag, forward and reverse
cross-volume turns, and a footer turn. The recording `ios-fast-fade.mp4`
shows the fixture before the persisted Settings selector was added. The
fixture test is `ReaderR5UITests/testFastFadeKeepsPageOnCancelAndTurnsAcrossVolumes`.

Artifacts are in
`/Users/alim/Developer/Artifacts/Hadithly/fast-fade-20261111/`. Android was
tested on `emulator-5554` with animator duration scale 1 for capture. Its
original value of 0 was restored and read back.

## Integrated mode checks

Android Settings selection and local persistence passed. The integrated
gesture matrix, canceled and delayed loading cases, RTL accessibility actions,
and the Reduce Motion case passed on the Android 16 emulator. A recording of
the integrated gesture matrix is `android-integrated.mp4` in the
`fast-fade-clone-20261111` artifact directory. Sampled frames show no blank
handoff in that run, but do not establish that every frame is free of defects.

On the iPhone 18 Pro simulator, the Fast Fade cancel and cross-volume tests,
including an RTL run, passed. Reader Settings navigation and mode persistence
across relaunch passed. The Settings test needed to scroll to the visibility
controls after the new page-turn row was added. The new labels cover 15 locales;
native-language review remains open.

Signed-in generation, spoken VoiceOver and TalkBack, more complete frame-level
handoff checks, and physical-device memory and performance remain open. The
emulator comparison above does not establish smoothness or absence of lag.
