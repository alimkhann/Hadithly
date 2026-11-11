# Reader Slide motion

November 11, 2026. The Slide gesture draws the incoming page underneath the
outgoing page on a forward turn. On a reverse turn, the previous page moves
over the current page. The moving sheet has rounded edges and a shadow. Both
apps retain their existing prepared page contexts, gesture decisions, and
commit and landing paths. Android keeps the existing drawing path when motion
is reduced; iOS also uses the original drawing path for Reduce Motion.

On the iPhone 18 Pro simulator with iOS 27, the Slide geometry unit check and
the reader's forward, reverse, cross-volume, and absolute-boundary journey
passed. The RTL large-text cancellation and reversal journey initially failed
with Reduce Motion enabled. It passed after the original reduced-motion drawing
path was restored. The normal-motion edge journey passed again after that fix.

On Android 16, the guarded `ReaderPendingTurnTest` three-volume LTR gesture
matrix passed with animation enabled. The short slow swipe, RTL large-text
accessibility, and reduced-motion cases also passed. The emulator's original
animator duration scale of 0 was restored and read back after recording.

Native simulator and emulator recordings are in
`/Users/alim/Developer/Artifacts/Hadithly/slide-motion-20261111/`. The
`ios-slide-checked.mp4` and `android-after.mp4` clips show the tested fixture
journeys. Captured frames show the page transition, but do not measure native
frame rate or prove the absence of hitches. The reference's exact thresholds
and easing remain unknown. Physical-device motion and performance comparisons,
spoken accessibility, RTL normal-motion gestures on both platforms, and
delayed-loading visual checks remain open. Fast Fade and Curl are separate
unfinished modes.
