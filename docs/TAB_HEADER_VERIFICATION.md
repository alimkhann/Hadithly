# iOS tab header verification

November 6, 2026. The owner prioritized Apple Books-inspired UI ahead of the
remaining offline sessions. The observed Books Library title disappears on
scroll while its trailing controls remain. Its exact fade threshold was not
captured.

Today, Library, Saved, and Settings retain native large navigation titles.
At the root of each tab, the small centered title no longer replaces the
large title after scrolling. Existing toolbar actions remain. This uses the
native large-title collapse rather than a new scroll threshold.

On the iPhone 18 Pro simulator, iOS 27, the signed `LA2Verification` UI
tests `VisualPolishUITests/testTabHeaderScrollStates` and
`VisualPolishUITests/testTabHeaderArabicLargeText` passed. The English fixture
captures show top, scrolled, and return states for Today, Library, and Settings.
The Library layout action worked while scrolled. The Settings Appearance
destination retained its title and Back button. Saved was empty and could not
be scrolled. Arabic Library at accessibility XXXL kept the title and layout
action in the expected RTL positions; the action remained usable on scroll.

Before and after screenshots and their manifests are under
`/Users/alim/Developer/Artifacts/Hadithly/tab-headers-20261106/`. The test
fixture does not establish physical-device or spoken screen-reader behavior.
Populated Saved scrolling and Reduce Motion remain unverified. The Library
action stayed in the native toolbar above the large title, rather than on the
same row as the Books reference. Existing Library grid titles truncate heavily
at accessibility XXXL and need separate layout work. Android source inspection
found its existing Library and Saved titles and actions; no Android UI was
changed or newly device-tested.

## Library header alignment

At standard text sizes, the Library layout action now sits beside the large
title and stays in place as the title scrolls away. At accessibility text
sizes, Library retains the native large-title and toolbar layout. An initial
custom header failed the Arabic scroll-and-hit test at that size. The action's
symbol stays fixed in size within a 44-point touch target.

On the iPhone 18 Pro simulator, the top, scrolled, and return states passed
with the action in place. The Arabic accessibility-size fallback passed the
scroll-and-toggle check. Android's existing Library header places the same
action beside its title; this was a source parity check only. Spoken VoiceOver,
physical-device behavior, populated Saved scrolling, and Reduce Motion remain
open. Screenshots are in
`/Users/alim/Developer/Artifacts/Hadithly/library-header-20261112/`.
The accessibility-size grid title truncation above was addressed in the
follow-up below.

## Phone-reported chrome fixes

November 21: the reader Settings close button uses its toolbar's glass without
an extra circular fill. The Library layout action uses the reader's glass
surface. Saved's standard-size title and folder action share a row, while
accessibility text sizes keep the native toolbar. App Settings uses a scrolling
title without the empty collapsed navigation area. The iPhone 18 Pro simulator
passed the targeted reader Settings, tab scroll and return, Arabic large-text,
and Settings destination checks. Screenshots are in
`/Users/alim/Developer/Artifacts/Hadithly/phone-chrome-20261121/`.
The Saved fixture was empty. Populated Saved scrolling, spoken VoiceOver, and
the glass appearance on the owner's physical iPhone remain unverified.

## Library titles at large text sizes

At accessibility text sizes, the Library grid uses one wider column and
bounded covers. Collection names wrap without the normal two-line limit.
The user's grid or list selection and collection-opening target are unchanged.
Standard text sizes retain the two-column grid and two-line titles.

On the iPhone 18 Pro simulator, the English and Arabic accessibility-size
grid and list fixture and collection-opening checks passed. On Android 16,
the Library content fixture passed LTR and RTL title-layout, grid/list, and
collection-selection checks. Captures are in
`/Users/alim/Developer/Artifacts/Hadithly/library-type-20261112/`. Spoken
screen-reader, physical-device, and native-language checks remain open.

## Settings title and Back navigation (HAD-23)

November 28, 2026. Settings uses a single visible heading in the list. It
scrolls away like Library's heading, leaving the space available for content.
The list clips at its bounds. The hidden root navigation bar uses inline
layout, and child screens keep native Back navigation.

The iPhone 18 Pro simulator ran iOS 27.0. The English light-mode baseline
showed the heading and list content entering the status-bar area on an upward
drag. The recording also captured button Back from Appearance and interactive
Back from Reading & type. The settled row position returned within 2 points.
A trial with a visible native large title and compact title moved the row by
35 points after Back in English. The owner also asked for the collapsed title
to disappear, as in Library.

The Settings tab passed in English dark mode at standard text size. The
light-mode fixture passed in Arabic at accessibility XXXL and in English with
the system Reduce Motion switch on. The standard English fixture passed on
retry after an XCTest gesture synthesis timeout. The short edge swipe kept
the subpage open. The long swipe restored the row within 2 points and kept
the title scrolled away. The live language test passed the return from Arabic to
English and the relaunch. Some Arabic rows still wrap mid-word at XXXL.

Android 16 on emulator-5554 ran the signed-out Settings journey in English,
light mode, at font scales 1.0 and 2.0 with system animations disabled. The
title scrolled out and the leading-edge gesture returned from Appearance.
The list reset to the top at both sizes. At font scale 1.0, the Appearance
label's top moved from 467 to 790 physical pixels. The guarded language test
passed the Arabic and English switch and activity recreation.

Recordings and test results are under
`/Users/alim/Developer/Artifacts/Hadithly/HAD-23/`. The Android journey is
`android-settings.mp4`. The two light-mode iOS recordings are
`settings-before.mp4` and `settings-after.mp4`. The dark-mode Settings tab
replay with the four-tab changes is `settings-after-all-tabs.mp4`.

## Scroll-away titles on all tabs

Today, Library, Saved, and Settings use large headings in their root content,
including at accessibility text sizes. Each heading scrolls with its content.
Empty Saved keeps its heading visible. Library's layout toggle and Saved's
folder action stay at the top and remain tappable while scrolled. Settings
destinations keep their native title and Back button.

The iPhone 18 Pro simulator passed the four-tab light-mode check and the
Settings Back journey in English and Arabic at accessibility XXXL. Populated
Arabic Saved at XXXL passed scrolling and the New folder action. At that size,
Library gives its layout button space beside the list so the scrolled content
cannot cover the tap target. The Arabic layout action and English and Arabic
collection-title checks passed after that change. Physical gestures remain
open. The signed Debug app is in `iphone-scroll-away/Hadithly.app` under
the recordings directory.

## Root tab spacing

November 29, 2026. The four headings use the spacing in [the spacing guide](SPACING.md).
The shared top inset gives Today, Library, and Saved more room below the status
bar. Settings uses a smaller gap between its heading and account card. The
heading still moves with the list.

The iPhone 18 Pro simulator passed six focused UI tests on iOS 27.0, including
all four root tabs, the Settings edge swipe and repeat with system Reduce Motion,
and the Arabic XXXL Settings, Library, and populated Saved journeys. Android 16
on emulator-5554 passed the Settings language-switch check. Light-mode
before-and-after captures are in `before-after.jpg` under
`/Users/alim/Developer/Artifacts/Hadithly/HAD-23-spacing/`. The signed Debug
build was installed on the paired iPhone 16 Pro running iOS 27.2. Physical
gesture acceptance remains open.

### Title alignment and scroll edges

The Settings root compensates for the inset-grouped list row's extra four
points. In the iPhone 18 Pro light-mode fixtures, the first visible title
pixels start at the same vertical position on all four tabs. The Settings
tab recording shows content passing behind the status bar and system tab
bar during a short scroll. The headings still scroll away, and Settings
returns to the same row after Back.

Five focused iPhone simulator checks passed, including the four roots,
English and Arabic Settings Back, and Arabic XXXL Library and Saved. The
Android 16 Settings language-switch check passed. The signed build installed
on the iPhone 16 Pro. The alignment capture and scroll recording are in
`/Users/alim/Developer/Artifacts/Hadithly/HAD-23-edges/`.
