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
action stays in the native toolbar above the large title, rather than on the
same row as the Books reference. Existing Library grid titles truncate heavily
at accessibility XXXL and need separate layout work. Android source inspection
found its existing Library and Saved titles and actions; no Android UI was
changed or newly device-tested.
