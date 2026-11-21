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
