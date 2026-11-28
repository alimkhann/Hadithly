# Reader Curl prototype

Curl is a debug-only experiment on both platforms. It is not selectable in
Settings. The prototype keeps the existing page-turn owner and renders a
prepared page beneath a moving, shaded fold. The iOS fold also uses a
noninteractive reflected page copy. It does not yet match the recorded Apple
Books fold closely enough to ship.

On the Android 16 emulator, targeted fixture checks passed for forward and
reverse turns, canceled and delayed turns, scrolled pages, RTL gestures and
accessibility actions, and reduced motion. The isolated guest fixture found no
additional translation-default reads or progress writes during the held turn.
The sampled recording showed both page identities during the handoff. This is
not evidence for signed-in behavior or spoken TalkBack.

On the iPhone 18 Pro simulator, the cross-volume test covered canceled,
forward and reverse turns in LTR and RTL, including a scrolled cancellation.
The reflected page uses a viewport snapshot and cannot apply the committed
page's landing request. The captured fold remains visually crude, and the
recording predates that last isolation fix. Spoken VoiceOver and signed-in
behavior remain unchecked.

One coarse, matched Android emulator sample included startup and test polling:
Slide had 114 frames, median 32 ms and p90 77 ms; Curl had 113 frames,
median 42 ms and p90 101 ms. This sample does not establish smoothness or
physical-device performance. The emulator animation scales were restored to
their original value of 0. Recordings are in
`/Users/alim/Developer/Artifacts/Hadithly/curl-prototype-20261112/`.

Before exposing Curl, improve the fold and reflected text, capture the final
build through slow drags in both directions, and measure matched motion and
memory on physical devices. Verify signed-in generation and spoken screen
readers. Keep Reduce Motion and the existing landing rules intact.

## Native iOS experiment

November 20: a debug-only `UIPageViewController` experiment now hosts the
reader's prepared pages and follows an edge or corner drag. Completed turns
commit through the reader model; canceled turns leave the current page in
place. The fixture notifies the reader after directly warming its page store.
An initial native recording showed both pages' text overlapping because the
hosted pages were transparent. Giving each page its reader background removed
that overlap in the sampled recording at
`/Users/alim/Developer/Artifacts/Hadithly/native-curl-20261120/ios-cross-volume.mp4`.

The retained iPhone 18 Pro simulator passed cross-volume turns, horizontal
cancellation and return to a scrolled page in LTR and RTL. A separate test
passed cancellation and a committed swipe to an unprepared neighbor, which
uses the existing reader loading path. The recording predates that fallback.
The native fold's pale backside is still visually different from the dark
Books capture. Signed-in generation, edge taps, interruption during loading,
spoken VoiceOver, and physical-device smoothness and memory are not verified.
The mode remains unavailable in Settings.

## Follow-up corner checks, November 21

A double-sided dark iOS experiment passed straight forward and reverse turns
across volumes in both reading directions. A diagonal corner drag then failed
to commit the turn, so that experiment remains debug-only. On Android the held
corner capture shows an oversized triangular backside and outgoing text where
the adjacent page should be. Front and back clipping need correction before
another visual comparison. The capture test now detects animator scale 0,
which otherwise silently exercises the reduced-motion fallback. Android's
animator scale was restored to 0. Neither experiment is selectable.

## Corner follow-up, November 26

The Android mesh clips the front and reveals the prepared neighboring page;
the held-corner capture now shows distinct next-page text beneath the fold.
The top and bottom corner gestures and the gesture matrix passed on the
emulator with animations enabled, as did the mesh geometry unit tests. The
backside still looks like a large triangle rather than a curved sheet. The
emulator's animator scale was restored to 0.

On iOS, a double-sided native page with a right-hand spine passed an isolated
probe, but diagonal turns in the real RTL reader remain unreliable. Giving the
page gesture priority made those turns pass but prevented vertical scrolling,
so that change was removed. The cancellation and return test passed with
vertical scrolling restored. Both implementations remain debug-only; resolve
the fold shape and gesture conflict before exposing Curl.

An additional simulator comparison found the diagonal problem in the
single-sided native pager too: a left-to-right return stayed on the same
page. In the double-sided run, the equivalent RTL forward drag also stayed
put. Moving the start from 8% to 16% of the screen width did not fix the
single-sided return. A direction-aware gesture experiment preserved vertical
scrolling, but its double-sided LTR diagonal turn failed, so it was removed.
The double-sided LTR turn also failed in a separate unchanged-pager run, after
passing in the earlier comparison. These inconsistent results do not isolate
the cause to the edge, page color, or scroll arbitration. Keep the original
edge tests and instrument gesture recognition and page-controller callbacks
for both directions before attempting another arbitration change.
The new dark double-sided cancellation and return fixture passed in both
reading directions on the iPhone 18 Pro simulator, including vertical scroll
before the canceled and committed straight turns. It does not cover the
failing diagonal gesture or physical-device motion.

The subsequent gesture trace showed the scroll pan winning a failed diagonal
return even though the native pager had a prepared neighbor. The debug pager
now gives its pan priority and releases it when the initial movement is
vertical. On the iPhone 18 Pro simulator, the cleaned implementation passed
the diagonal round trip, dark cross-volume turns in both directions, dark
scroll/cancel/return, and mostly vertical diagonal scrolling in both
directions. This remains a prototype; physical touch, motion, accessibility,
and broader interruption behavior are not yet verified. Android's fold still
needs work before Curl can be offered.

The next Android experiment tapers the bend radius by the starting height and
draws a faint transformed copy of the page on the folded back. This is an
approximation, not a full conical paper model. Microsoft describes blending
[conical and cylindrical deformation](https://devblogs.microsoft.com/cppblog/project-austin-part-2-of-6-page-curling/)
for corner and center turns. Held captures of this experiment are in
`/Users/alim/Developer/Artifacts/Hadithly/curl-prototype-20261126/`; the fold
still looks too triangular. The emulator passed corner captures, LTR and RTL
gestures, and scrolled-page checks with animations enabled. Its animator scale
was restored to 0. The pixel comparison now ignores channel differences of
four or less: the unchanged baseline produced a 4.8% exact-pixel difference,
while all sampled differences were at most four, with the text stationary in
the captured images. This does not prove physical-device smoothness.

Another Android candidate curved the fold boundary and reused it for the front
and back. Held emulator captures showed a rounder flap but visible distortion.
A new geometry test found inverted front-facing triangles in diagonal corner
turns. Computing the projection from the boundary's local direction also
failed that check, so both variants were discarded. The existing mesh passes
the test for top and bottom corners on both sides. Captures of the rejected
candidate are in the `rejected-curve` subdirectory. The next fold must preserve
mesh orientation as well as finger tracking; a curved outline alone is not
sufficient.

The Android prototype now adds a narrow contact shadow clipped to the folded
page. A broader shadow darkened the reverse underlay and failed the scrolled
return check; the clipped version passed held top and bottom corners, reverse
scroll return, and RTL gestures on the Android 16 emulator. Captures are in
the `shadow` subdirectory. This does not resolve the triangular flap or prove
physical-device performance.

For the remaining geometry, [Page Curl for Compose](https://github.com/oleksandrbalan/pagecurl)
draws a reflected flat polygon, so its pager does not satisfy the requested
curved sheet. The MIT-licensed [Compose Lab page-turn example](https://github.com/DimiVlachos/compose-lab)
uses perspective strips and fanned fold lines, but is a two-page book demo.
Its geometry needs a single-page prototype and explicit integration with the
existing reader's gesture, loading and position ownership before adoption.

## Perspective strip experiment, November 26

An Android experiment replaces the existing mesh with projected, hinged strips.
The held-corner instrumentation case passed, but the dark and light captures
show fragmented text and do not produce a convincing fold. This does not meet
the visual bar, so the experiment is not in the app. Its source and upstream
MIT license are retained on branch `codex/curl-perspective-probe`, commit
`8838477`. Captures are in
`/Users/alim/Developer/Artifacts/Hadithly/curl-perspective-20261126/`.
The experiment has not established finger tracking, release behavior or
performance. Selectable Curl and the physical-device checks remain open.

## Interrupted native turns, November 26

The debug iOS native pager now exposes its transition-start event to the reader
fixture. On the iPhone 18 Pro simulator, selecting volume 3 during a slow
backward Curl won over the pending turn in both LTR and RTL; volume 3 and its
text remained visible after settling. On the Android 16 emulator, explicitly
selecting the current volume during a held cached-edge drag also won; the test
confirmed that the debug mesh renderer was active. Animator scale was restored
to its original value of 0. These are fixture results. They do not resolve
Android's fold shape or verify physical-device motion, accessibility or other
interruption types, so Curl remains hidden.

## Android edge projection, November 26

The previous perspective projection scaled the lifted corner around the screen
center, moving it away from the edge position implied by the drag. Front and
back now project around that edge target. Geometry checks cover diagonal drags
from all four corners and confirm the lifted corner stays at the computed edge
target without inverting the tested front mesh. The Android 16 emulator passed
held corner, scrolled return, RTL and interrupted-turn fixtures with animator
scale 1; the original scale 0 was restored. Captures are in
`/Users/alim/Developer/Artifacts/Hadithly/curl-edge-anchor-20261126/`.

The edge target is derived from pager progress; this is not proof of exact
physical finger tracking. The folded backside still looks triangular. A
quadratic radius-profile experiment was discarded after the held capture did
not materially improve it. The experiment is retained on branch
`codex/curl-radius-profile-probe` at `3822124`; captures are in the
`rejected-profile` subdirectory. Selectable Curl, actual touch tracking, physical
device performance and a convincing curved fold remain open.

## Android held-finger displacement, November 26

The held-corner fixture reproduced a gap: a -378 px finger displacement
produced -357 px of mesh movement because pager touch slop was subtracted.
The debug mesh now uses finger displacement while held, then tapers the
correction to zero as the pager settles. Finished touch data is cleared so a
later automatic turn does not reuse an earlier corner. The pure geometry test
checks continuity at release and both settling endpoints, for forward and
reverse turns.

On the Android 16 emulator, held top/bottom corners in LTR and RTL matched the
finger displacement within 2 px. A reverse held turn also matched, and the
scrolled return, RTL gesture and explicit-selection interruption fixtures
passed. The original animator scale 0 was restored. The reverse-page screenshot
comparison now samples the exposed page from 60% of its width: the correctly
positioned fold overlaps the earlier 50% boundary. Before/during inspection
confirmed that this overlap, rather than scrolling, caused the original pixel
assertion to fail. Captures are in
`/Users/alim/Developer/Artifacts/Hadithly/curl-finger-tracking-20261126/`.
This does not establish physical-device smoothness or solve the triangular fold;
Curl remains hidden.

## Android front clipping, November 27

A wider geometry sweep found front mesh cells reversing for a short diagonal
corner drag; the prior committed geometry also failed that case. Keeping a small
nonzero slope in the hidden folded region prevents the tested inversions, but
initially exposed compressed text beside the fold. The prototype now clips the
front surface at its fold boundary before drawing. The held-corner captures no
longer show that strip. The expanded geometry check covers 120 drag combinations
across both edges and five starting heights, including drags beyond the screen.

The Android 16 emulator passed held corners in LTR and RTL, scroll return, RTL
gestures and explicit-selection interruption with animator scale 1; scale 0 was
restored. Captures are in
`/Users/alim/Developer/Artifacts/Hadithly/curl-frontclip-20261127/`. A separate
curved-crease experiment still distorted text and failed the expanded orientation
check; its source is retained at `af81799` on `codex/curl-curved-crease-probe`.
This repair does not make the triangular fold realistic or establish physical-
device performance. Curl remains hidden.

## Android curved boundary experiment, November 27

A further prototype clipped the front and back along the same curved boundary
used by the mesh. It passed the 120-case geometry sweep and held-corner fixture,
but a long bottom-corner drag produced a detached, leaf-shaped fold over the
page. It is not a convincing page turn, so it was not merged. The experiment
is preserved on `codex/curl-curved-boundary-probe` at `38f051d`; captures are in
`/Users/alim/Developer/Artifacts/Hadithly/curl-curved-boundary-20261127/`.
Emulator frame samples were slow for both the prototype and the existing mesh;
they do not establish physical-device performance. The next attempt needs a
continuous page surface through the full drag, followed by device measurement.

## Android dark backside, November 27

The existing dark prototype drew the backside in the same near-black color as
the page, making the fold difficult to see. The backside now uses a small
palette-derived lift for dark backgrounds; light backgrounds retain their
previous color. The existing fold shadow and texture remain in place.

On the Android 16 emulator, held top and bottom corners in dark mode, RTL
corners and the scrolled-page return fixture passed with animator scale 1.
Scale 0 was restored. Before and after captures are in
`/Users/alim/Developer/Artifacts/Hadithly/curl-dark-shading-20261127/`.
The iOS native experiment was not changed. This shading makes the triangular
backside easier to distinguish; it does not fix the shape or establish motion
performance, and Curl remains hidden.

For the next geometry experiment, [PaperStack](https://github.com/lomanf/PaperStack)
provides a permissively licensed conical deformation and touch-tracking example.
It is an alpha renderer, not a drop-in reader integration. Android's
[hardware-accelerated drawing support](https://developer.android.com/develop/ui/views/graphics/hardware-accel)
lists `drawVertices` from API 29, while Hadithly supports API 26. A triangle
renderer therefore needs an explicit older-device path and performance checks.

## Conical surface probe, November 27

A separate prototype projected the front and back from a conical surface and
solved for the crease position that puts the grabbed corner at the finger. It
passed the held dark-corner emulator fixture and the corner anchor check. A
stronger taper was also captured. Both captures still show a triangular flap.
The center-edge diagonal geometry sweep failed because a front mesh triangle
inverted. The prototype is not integrated and cannot be selected. It is
retained on `codex/curl-conical-probe` at `87d6b73`, with captures and logs in
`/Users/alim/Developer/Artifacts/Hadithly/curl-conical-probe-20261127/`.
The next candidate needs a smooth cylinder-to-cone transition and a continuous
front/back surface before motion or physical-device performance can be judged.

## Android reverse diagonal tracking, November 27

The scrolled reverse-turn fixture reproduced vertical overshoot. A held
96-pixel upward finger displacement moved the prototype fold 192 pixels because
reverse turns multiplied vertical displacement by a ratio derived from the
horizontal turn. The fold now uses the finger's vertical displacement while
held. After release, that displacement tapers continuously to zero at either
settling endpoint, using the same progress envelope as the horizontal correction.
The existing pager still owns the gesture and landing.

On the Android 16 emulator, the reverse diagonal fixture passed with the
scrolled underlay preserved. Held forward top and bottom corners were also
checked in LTR and RTL, and the geometry unit tests cover both release paths.
The iPhone 18 Pro simulator passed its unchanged native Curl cancellation and
return fixture. The Android reverse capture is in
`/Users/alim/Developer/Artifacts/Hadithly/curl-reverse-vertical-20261127/`.
Animator duration scale was restored to 0. These checks do not resolve the
triangular fold or prove device smoothness, so Curl remains hidden.

The [Harism page-curl example](https://github.com/harism/android-pagecurl)
uses a cylindrical surface with scan lines concentrated across the bend. Its
OpenGL renderer is a useful reference for a continuous surface, but is not a
reader integration and has not been adopted. The next geometry candidate must
still preserve finger tracking, text continuity and the reader's existing page
ownership across supported Android versions.

## Gentle curved boundary probe, November 27

A new candidate used a smaller curved boundary than the earlier detached-flap
experiment. Its front mesh passed the existing geometry sweep and its held dark
corners and scrolled reverse fixture passed on the Android 16 emulator. A longer
corner drag stayed attached, but the moving text distorted more while the fold
still looked triangular. The extra per-frame path clipping also has no measured
performance benefit. The candidate was discarded; the patch and comparisons are
in `/Users/alim/Developer/Artifacts/Hadithly/curl-gentle-curve-20261127/`.

The retained reader fixture now captures long top and bottom corner drags in
LTR and RTL and checks held finger tracking. Both cases passed against the
existing prototype; these checks do not automatically judge fold realism. The
emulator animator duration scale was restored to 0. The next renderer needs a
continuous curved surface that preserves text and is measured under motion;
Curl remains hidden.

## Edge taps, November 28

The native Curl fixtures previously left the reader on the same page after an
edge tap. The debug prototypes now turn from the outer 12% of the page, within
the central vertical area. A center tap still toggles the reader controls.
Android uses the existing pager and turn path; iOS uses its native page-curl
controller and commits through the existing reader model. An unprepared iOS
neighbor uses the existing page request path. For a two-sided animated native
turn, the controller receives the destination front and previous page's back,
as required by [Apple's page-controller API](https://developer.apple.com/documentation/uikit/uipageviewcontroller/setviewcontrollers%28_%3Adirection%3Aanimated%3Acompletion%3A%29).

On the Android 16 emulator, LTR and RTL edge taps advanced and returned, drew
the mesh, and did not toggle controls. The scrolled-return, corner and RTL
gesture fixtures also passed. On the iPhone 18 Pro simulator, LTR and RTL dark
two-sided turns, light single-sided turns, an unprepared neighbor, center-tap
controls, the ordinary reader chrome fixture, diagonal vertical scrolling, and
canceled turns with scrolled-page return passed. The page turn's normal
focus behavior hides controls after navigation; the test separately checks that
an edge tap does not call the control toggle. Animator duration scale was
restored to 0. These are debug-only fixture checks. The triangular Android fold,
physical-device motion, loading interruption and accessibility gates remain
open, and Curl is not yet selectable.

## GPU surface probe, November 28

A separate Android experiment used a runtime shader to sample the front and
back of a curled page directly, avoiding the fixed mesh grid. It tested a
cylindrical surface and a tapered, curved boundary. Held top and bottom corner
checks, a long RTL drag, edge taps and scrolled reverse return passed on the
Android 16 emulator. The long RTL capture still shows a stretched, leaf-shaped
fold, so the shader was not adopted. [Android's RuntimeShader API](https://developer.android.com/reference/android/graphics/RuntimeShader)
requires API 33; the app supports API 26, so this experiment also lacks an
older-device rendering path. No frame-time or physical-device claim follows from
these fixtures. Animator duration scale was restored to 0.

The candidate and its fixture changes are retained on `codex/curl-shader-probe`
at `04de0288c8738578fd26cd743268aef68cb69d80`. Captures are in
`/Users/alim/Developer/Artifacts/Hadithly/curl-shader-20261128/`. A front-only
lighting experiment was also discarded because its visual effect was negligible.
The next geometry attempt should solve the full cylinder-to-cone deformation
and its page-edge constraints before comparing rendered motion and performance
across supported devices. Curl remains hidden.

## Curl selectable for owner testing, November 28

The owner requested Curl in Page Turn for phone testing despite the remaining
visual and device gates. Both native menus now include it and persist the choice
locally. iOS uses the native page-curl controller; Android uses the existing
finger-driven mesh. Reduce Motion keeps the existing non-curl fallback. The
previously noted Android fold shape, physical-device smoothness and memory,
spoken accessibility and loading-interruption checks remain open. The Android release build and the iOS arm64 simulator release build passed.
Selected-mode Android emulator checks covered the menu, persistence, RTL, edge
taps and scrolled return. iOS simulator checks covered menu persistence and
forward/reverse selected-mode turns in LTR and RTL. Earlier
entries describing Curl as hidden record the state at the time of those checks.

### Selected-mode loading and motion checks, November 28

The iOS simulator passed an unprepared-neighbor turn and an RTL large-text
forward/reverse journey with Reduce Motion while Curl was selected. The Android
emulator passed delayed-page and canceled-turn checks using the stored Curl
choice, plus reduced-motion and RTL accessibility-action fixtures. One combined
Android run used animator scale 0 for the normal-motion case and failed its
setup assertion; the cases passed separately at their required scales, and the
original scale 0 was restored. These fixture checks do not replace physical
phone, spoken accessibility, or fold-quality feedback.

### iOS appearance changes, November 28

With Curl selected, switching the live reader between dark and light could
leave the native page controller's double-sided configuration inconsistent
with the pages supplied to it; the next edge tap crashed. The issue was
reproduced on the iPhone 18 Pro simulator. Selected Curl now keeps a backside in
both appearances, using the appropriate palette color, so the controller does
not change its page configuration during an appearance switch. The targeted
appearance-switch, selected cross-volume, and light edge-tap UI tests passed
on the simulator. Physical-device appearance and performance remain open.
