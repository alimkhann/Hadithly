# Fast Fade prototype

November 11, 2026. Fast Fade is not exposed in either app. The iOS reader has
an internal `PAGING_FAST_FADE=1` fixture for continued development. It keeps
the outgoing prepared page stationary through a drag and fades the prepared
destination after a committed turn. The mode is not persisted or selectable.

The Android candidate passed settled-position tests but failed visual review.
In `android-fast-fade-final.mp4`, a full blank reader frame is visible around
11.65 seconds during a page handoff. A subsequent retained graphics-layer
candidate in `android-stable.mp4` still shows side-by-side motion during a
short drag around 12 to 13 seconds. Its recorded layer did not freeze the
moving pager content. Both candidates were removed from the app. Do not use
passing settled-state tests as proof that the animation is correct.

The iOS experiment was tested on the retained iPhone 18 Pro simulator with
iOS 27. Its initial UI test covered a short canceled drag, forward and reverse
cross-volume turns, and a footer turn. The recording `ios-fast-fade.mp4`
shows the fixture; its Settings selector was subsequently removed. The
internal-only fixture test is `ReaderR5UITests/testFastFadeKeepsPageOnCancelAndTurnsAcrossVolumes`.

Artifacts are in
`/Users/alim/Developer/Artifacts/Hadithly/fast-fade-20261111/`. Android was
tested on `emulator-5554` with animator duration scale 1 for capture. Its
original value of 0 was restored and read back. A paired implementation still
needs Android stationary-drag and post-commit fade behavior, rapid reversal,
recent-position preservation, missing-page handling, RTL, Reduce Motion,
accessibility actions, and physical-device performance checks.
