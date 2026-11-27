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

## Surface follow-up, November 21

A closer inspection of the dark Books recording showed the moving page lifting
from black toward dark gray, larger rounded corners, a fine outline and dimmer
adjacent text. Both apps now vary the moving sheet's corner, edge and surface
with the turn and dim the underlying page. Reverse turns settle the entering
sheet to the resting style. Reduced Motion retains its original path.

The iPhone 18 Pro simulator passed the forward/reverse, cross-volume and boundary
journey and the RTL large-text cancellation journey. Android's normal-motion
three-volume journey and its separately run reduced-motion accessibility case
passed. One combined Android command initially ran the reduced-motion case with
animator scale 1 and failed its setup assertion; the scale was restored to 0
and the case passed separately. Captures are in
`/Users/alim/Developer/Artifacts/Hadithly/reader-followup-20261121/`.
The iOS dark frame shows the rounded lifted sheet and adjacent page. The
Android recording shows a light-theme fixture, so its dark treatment and both
apps' physical-device smoothness still need direct checks. The light treatment
is palette-derived; the Books capture only establishes the dark appearance.

## Recording detail, November 26

The owner's observation matches the recorded dark Slide at 16.2–17.8 seconds:
the moving page becomes a rounded, outlined gray sheet against the black
reader. Its text remains bright; the adjacent page's text is dimmer. The border
and shadow mark the moving sheet's edge as it crosses the adjacent text. Both
apps already implement these elements in the surface follow-up above. This
comparison does not establish light-theme colors or physical-device smoothness;
Android's dark surface has since been captured below; a motion recording remains open.

Android 16 emulator follow-up: a held forward drag in the dark fixture shows
the moving gray surface with rounded corners and a fine edge over the darker
adjacent page. The capture is at
`/Users/alim/Developer/Artifacts/Hadithly/slide-dark-20261126/android-held.png`.
The instrumented capture checks that both surfaces are visible and that a
canceled drag returns to the original page. It passed alongside the existing
three-volume forward/reverse gesture matrix with animator scale 1; the original
scale 0 was restored. This still does not measure physical-device smoothness,
reverse-turn dark appearance, or the exact Books easing.

November 27: the recorded 16.2–17.8 second sequence was compared again with the
Android held-drag capture. Both show the lifted dark sheet, rounded corners,
edge outline and dimmer adjacent page. The moving page's text stays bright;
the lighter appearance comes mainly from its background. This is a visual
comparison of still frames, not proof of matching easing or light-theme color.

The Android 16 emulator also held a reverse drag on a prepared previous page.
The captured incoming sheet has the rounded, outlined, lighter surface over
the darker current page. Forward and reverse cancel fixtures both returned to
their original page and checked that the lifted surface no longer remained
after settling. The reverse capture is at
`/Users/alim/Developer/Artifacts/Hadithly/slide-dark-reverse-20261127/android-held.png`.
Animator scale was restored to 0. This does not establish reverse-turn motion
on a physical device or measure animation smoothness.
