# Reader Settings quick themes

November 11, 2026. The reader Settings sheet shows the existing System, Light,
Paper, and Dark themes as selectable previews. Selecting a preview uses the
existing separate-reader-theme preference. Arabic type, translation, text
visibility, and automatic translation remain available. App-wide Reading &
Type retains its existing appearance screen. No new preferences or fonts were
added.

The iPhone 18 Pro simulator on iOS 27 ran the `ReaderSettingsUITests` suite.
Five cases passed on the first run. The Paper pixel assertion sampled outside
the rounded sheet and failed; after moving the sample inside the sheet, that
case passed on rerun. The real-reader
`ReaderR5UITests/testReaderChromeIdleAndSettingsDetent` also passed for compact
and expanded heights and detail navigation. The suite includes English,
Arabic, and Urdu theme fixtures and an app-wide large-text check. Screenshots
are in `/Users/alim/Developer/Artifacts/Hadithly/reader-settings-20261111/`.

On Android 16, the guarded runner passed all three
`ReaderPreferenceContentTest` cases and
`ContentsNavigationTest#idleFocusAndSettingsKeepReaderPosition` on
`emulator-5554`. These cover theme selection, the app-wide entry, and the
reader sheet and position fixture.

This is one layout slice. The full Books-inspired Settings hierarchy, reader
large-text and RTL interaction, live spoken VoiceOver and TalkBack, physical
devices, native-language review, and typography controls remain open. The
Books reference does not establish all Settings commit and reset behaviors.

## Live type preview

The reader's Arabic type and translation detail screens keep the sample above
the scrolling choices at standard text sizes. The sample updates with the
existing font, size, and language preferences. The translation sample follows
the selected language's reading direction. At accessibility text sizes the
sample joins the scrollable content so the controls have room. App-wide
Reading & Type keeps its existing layout.

On the iPhone 18 Pro simulator, the reader detent journey and the settings
entry and language-selection test passed. A separate accessibility-size test
passed after scrolling to the relevant control. On Android 16, the reader
settings suite, an Arabic RTL preview check, and the detent and position
journey passed on `emulator-5554`. Screenshots are in
`/Users/alim/Developer/Artifacts/Hadithly/reader-preview-20261111/`. These
fixture and simulator checks do not replace physical-device or spoken
VoiceOver and TalkBack verification.

## Quick text size and font choices

The reader Settings root now has smaller and larger text controls. Each press
updates the visible Arabic and translation layers together, using their existing
steps and limits. Hidden layers retain their size. The controls use the existing
preference store and do not add a new setting. Translation font names render in
their respective faces in the font list.

On Android 16, the Settings fixture verified one preference update for both
visible layers, retained the hidden layer's size, and disabled the larger button
at the remaining visible layer's limit. The existing reader Settings selection
journey passed. The rendered root screenshot is
`/Users/alim/Developer/Artifacts/Hadithly/reader-quick-size-20261112/android-root.png`.
On the iPhone 18 Pro simulator, the existing
reader and app-wide Settings navigation journey passed. The quick-size interaction
was tested separately.

The real-reader fixtures also checked a scrolled, long bilingual passage after
using the quick larger control. Android retained the same semantic position.
On iOS, an initial run exposed a stale raw offset after the row grew. The reader
now holds its last stable anchor while Settings is open and restores it after a
layout change when the sheet closes. The targeted simulator check retained the
same hadith and normalized position within 0.005 after the row grew from 3,579
to 4,939 points. These are fixture checks, not physical-device evidence.

Physical-device, spoken accessibility, and native-language checks remain open.
The advanced layout controls and complete Settings redesign are still outstanding.

## Compact page-turn control

The reader sheet groups page-turn selection with the quick text-size buttons.
The native menu offers the existing Slide and Fast Fade modes and shows the
selected choice. It keeps the existing device-local preference.

On the iPhone 18 Pro simulator, selection survived relaunch. An Arabic
accessibility-size test opened the menu and selected Fast Fade. On Android 16,
English and large-text Settings journeys and an Arabic RTL menu selection
passed. Captures are in
`/Users/alim/Developer/Artifacts/Hadithly/page-turn-menu-20261112/`.
Spoken VoiceOver and TalkBack, physical devices, and native-language review
remain open.

## Reader Settings hierarchy

The reader sheet now groups quick type-size buttons and the page-turn menu in
pills, shows the four existing themes as a 2×2 preview grid, and opens a
full-width Reader settings entry into a customization panel. The panel keeps a
live bilingual sample and the existing Arabic type, translation, visibility,
and automatic-translation controls. App-wide Reading & Type is unchanged.
This adapts the recorded Books hierarchy to Hadithly's existing settings.
Brightness and the remaining advanced typography controls are not yet present.

The Android 16 reader Settings, large-text, and sheet-position fixtures passed.
On the iPhone 18 Pro simulator, the reader sheet detent, settings navigation,
and Arabic accessibility-size page-turn menu journeys passed. The first new
preview assertion used the wrong accessibility element type; the corrected
visible-text assertion passed on rerun. Root captures are in
`/Users/alim/Developer/Artifacts/Hadithly/settings-redesign-20261120/`.
Physical-device, spoken accessibility, and native-language checks remain open.

## Reader sheet hierarchy follow-up, November 21

Arabic type, Translation, visibility and automatic translation now appear below
the theme cards on both native apps. Their former intermediate Reader settings
page was removed. The existing type editors and app-wide Reading & Type remain.
Customize controls and expanded editors are still outstanding.

On the iPhone 18 Pro simulator, the focused reader detent/position and both-entry
settings navigation tests passed, including visibility, font, language and
theme selection. Nine focused Android emulator checks passed, including reader
detent and navigation. An earlier iOS run failed when persisted fixture
visibility hid Arabic and when a newly lower switch was not scrolled into view;
the corrected settings test and focused rerun passed. These checks do not prove
physical-device appearance, spoken accessibility or the remaining editor work.

## Type customization draft, November 21

Both reader type pages now open a Customize editor with a live sample, a
pinned divider and fade at ordinary text sizes, font and size controls, a
layer-specific reset, and Cancel and Done. Edits stay in a draft until Done;
font and size then persist together in one preference update. At accessibility
sizes the sample scrolls with the controls. The existing app-wide type screens
keep their behavior. Additional spacing, bold and layout controls are still
outstanding, as are translations for newly introduced labels.

On the iPhone 18 Pro simulator, the atomic preference test and the reader
editor test passed for preview, cancel, apply and reset of both layers. The
first UI run exposed an identifier collision in the font disclosure; the
corrected control passed on rerun. Android emulator checks passed for the same
flow, persistence, RTL and 2x text. An iOS sample capture is in
`/Users/alim/Developer/Artifacts/Hadithly/reader-followup-20261121/`. Physical
devices, spoken accessibility and the remaining layout controls are unverified.

## Bold and line spacing, November 21

The Customize editor now offers bold text and line-spacing adjustments for each
layer. The preview, reader text and expanded Saved previews use the same values.
Settings are device-local, survive newer account preference adoption and an older
client rewriting the synced preference, and do not trigger a Convex preference
write when only typography changes. Defaults preserve the previous rendering and
reading-position signature; nondefault settings update the layout signature and
semantic reanchor. Reset affects only the edited layer. Bold faces can be
synthesized by the platform where the bundled font has no bold face.

The retained iPhone 18 Pro simulator passed 37 preference, position and layout
unit tests, the existing customization UI test, and the new editor flow after
correcting the UI test to tap the switch control instead of its row center. The
Android 16 emulator passed five focused editor, persistence and Saved-rendering
checks plus nine reading-position unit tests. The emulator animator scale was
restored to 0. New labels still need localization. Physical-device typography,
spoken accessibility, native-language acceptance and the remaining requested
layout controls are not covered by these checks.

## Adaptive reader appearance, November 26

Six reader presets now pair light and dark palettes with Arabic and translation
font choices. Light, Dark and Match Device are separate from the preset. Paper
can therefore remain Paper in either appearance. Existing readers retain their
legacy theme and fonts until they select a preset or appearance. The richer
appearance choice is device-local; supported legacy theme and font selections
continue through the existing preference contract. A newer server theme that
conflicts with the local projection clears the override.

Android Match Surroundings uses the device light sensor when available, with
hysteresis and a device-appearance fallback; the listener is active only in a
visible reader or expanded Saved preview. iOS shows Match Surroundings as
unavailable. Apple restricts its documented ambient-light SensorKit access to
approved research apps, and screen brightness is not an ambient measurement.
No camera access was added.

Android emulator checks passed for preset selection, settings navigation,
large text and Saved rendering; sensor hysteresis unit checks passed. The
retained iPhone simulator passed preference migration, Paper light/dark and
font-pair checks, and a deterministic Saved preview test. A live simulator
check changed the system appearance while the app was forced light; Match
Device tracked the change. The simulator appearance and Android animation
scale were restored. Sensor behavior on physical devices, spoken accessibility,
translations of new labels and backend sync of richer presets remain open.

### Theme reselection, November 27

Tapping the already selected theme no longer replaces customized fonts. When
the reader already has its own theme, it also avoids a redundant write. Choosing a different theme still applies
its font pair. A theme inferred from a legacy appearance is treated as
unselected until the reader explicitly chooses it, so its first selection
still applies the preset fonts. Older appearance records without this marker
preserve existing customizations when reselected.

The Android 16 emulator and iPhone 18 Pro simulator passed the card journey,
first selection after a legacy appearance change, older-record compatibility,
and the separate-reader-theme case. The existing per-layer reset checks also
passed. Physical-device and spoken accessibility checks remain open.

## Size-step feedback, November 26

The quick size controls show temporary dots beneath the tapped control, without
moving the theme cards. They reflect the Arabic size ladder when Arabic is
visible, otherwise the translation ladder. The controls expose the selected
size as an accessibility value. The existing single update for visible layers
is unchanged. The iPhone simulator test passed and its captured sheet shows the
dots beneath the larger control. Android's focused test passed for appearance,
expiry and both size updates. Spoken accessibility and physical-device timing
remain unverified. The iOS capture is at
`/Users/alim/Developer/Artifacts/Hadithly/reader-followup-20261121/ios-size-dots.png`.

### Quick size accessibility value, November 27

When both text layers are visible, the quick size buttons now expose both
localized layer names and sizes. With one layer visible, the value contains
only that size. This matches the existing action, which changes every visible
layer in one update; the dots continue to show the Arabic ladder when both
layers are visible.

The Android 16 emulator and iPhone 18 Pro simulator passed the two-layer,
translation-only and Arabic-label semantic checks. The pre-change fixtures
reported only the Arabic size. Spoken VoiceOver and TalkBack, other languages
and physical-device checks remain open.

## Reader brightness, November 26

A brightness slider now follows the quick controls on both apps. Android uses a
reader-window override, including its settings dialog, and restores an override
only while the reader owns it. iOS tracks the prior screen brightness, restores
it on reader exit or background, and preserves an intervening system adjustment.
The value is scoped to the reading session and is not persisted or synced.

Three injected iOS lifecycle tests and the simulator slider check passed. Four
Android window-session tests and two emulator checks, including accessibility-size
settings, passed. The iOS rendered slider is in
`/Users/alim/Developer/Artifacts/Hadithly/reader-followup-20261121/ios-brightness.png`.
Physical-device brightness behavior, Control Center/quick-settings interaction,
spoken accessibility and localization of the new label remain open.

## Translation margins, November 26

The translation Customize editor now offers margins from 0 to 24 points on
iOS and density-independent pixels on Android, in steps of four. The default
is zero. The draft preview updates immediately; Cancel discards the change,
Done applies it, and Reset clears it without changing Arabic settings. Reader
and Saved translation text use the same setting. The setting stays on the
device in a separate key, so an older client rewriting its typography payload
does not erase it. Layout signatures include nonzero margins for semantic
position restoration.

The iPhone 18 Pro simulator passed the editor preview, cancel, apply and reset
check, preference migration checks, and a scrolled-reader return after a
margin change. The Android 16 emulator passed the editor and persistence
checks, including large-text RTL, and a translation-visible scrolled-reader
return after changing margins. Android and iOS layout and reading-position unit
checks passed. Captures are in
`/Users/alim/Developer/Artifacts/Hadithly/reader-margins-20261126/`.
The new label still needs localization. Physical-device, spoken accessibility,
Saved preview, and native-language checks remain open.

## Arabic margins, November 26

Arabic Customize now has its own 0–24 margin control. Its preview uses a
longer Arabic sample so a margin change visibly reflows the text. The Arabic
and translation values are stored separately, and resetting either editor
leaves the other value intact. The Arabic margin also participates in the
shared reading-layout signature; the previous zero-margin signature is
unchanged.

On the iPhone 18 Pro simulator and Android 16 emulator, editor fixtures passed
preview, cancel, apply, reset and large-text RTL checks, and scrolled-reader fixtures returned
to the saved position after an Arabic margin change. Saved preview checks
confirmed the Arabic margin on both platforms; Android also checked translation
margins independently. Both platforms passed the shared signature vector and
local preference compatibility checks. Captures are in
`/Users/alim/Developer/Artifacts/Hadithly/arabic-margins-20261126/`.
The label still needs localization. Native-language review of the sample,
iOS translation Saved-preview verification, physical devices and spoken
accessibility remain open.

### Android expandable font row, November 26

The Arabic and translation Customize panels now show the selected font in a
collapsed row; opening it reveals the existing font choices and previews. This
matches the expandable control already present on iOS. Closing and reopening
the list does not discard the draft. Cancel, reset and Done retain their existing
per-layer behavior.

The Android 16 emulator passed all 16 `ReaderPreferenceContentTest` cases,
including the large-text RTL and draft/reset fixtures. A focused rerun also
checked collapsing and reopening the list. Fixture captures are in
`/Users/alim/Developer/Artifacts/Hadithly/font-expansion-20261126/`. The new
Font, Expanded and Collapsed strings still need localization; spoken TalkBack,
physical-device checks and the remaining typography controls stay open.

### Translation character spacing, November 26

Both Customize panels for translation offer extra character spacing from 0 to 1 in
0.1-point steps on iOS and 0.1 sp steps on Android, with 0 as the default. The preview, reader translations and
Saved translation text use the same value. Done applies it locally; Cancel and
Reset retain their existing draft and per-layer behavior. The value uses its
own device-local key so an older client rewriting typography cannot erase it.
It participates in the layout signature so returning to a scrolled page uses
semantic reanchoring after a change. Arabic source text is unchanged.

The iPhone 18 Pro simulator ran the reader settings draft/cancel/reset journey,
preference migration and reading-layout tests, plus the scrolled-page return
fixture after a tracking change. Android 16 ran the corresponding settings,
large-text RTL, local persistence and scrolled-page return fixtures, and the
reading-layout unit tests. The Android large RTL capture is at
`/Users/alim/Developer/Artifacts/Hadithly/translation-tracking-20261126/android-rtl-large.png`.
These are fixture checks, not native-language, spoken accessibility or physical-
device acceptance. The new Character spacing label needs localization. Word
spacing was added in the follow-up below; the remaining reader UI work stays open.

### Translation word spacing, November 26

Both translation Customize panels offer extra word spacing from 0 to 4, in
0.4-point steps on iOS and 0.4 sp steps on Android. The default is 0. The
preview, reader translation, animated translation reveal and Saved translation
render the same setting; the original text is unchanged. Ordinary, nonbreaking
and narrow nonbreaking spaces receive spacing. Newlines and tabs remain intact.
Done applies the local setting; Cancel and Reset retain their per-layer draft
behavior. Its separate local key survives an older typography payload, and the
layout signature includes it for semantic reanchoring.

The Android 16 emulator passed preview, draft/cancel/reset, old-client local
persistence, large RTL, animated reveal with word spacing, and scrolled-page return fixtures. Unit tests check the
unchanged text and space ranges. The RTL capture is at
`/Users/alim/Developer/Artifacts/Hadithly/translation-word-spacing-20261126/android-rtl-large.png`.
The iPhone 18 Pro simulator passed preference and reading-layout tests plus
settings and scrolled-page fixtures. The new Word spacing label still needs
localization; native-language, spoken accessibility and physical-device checks
remain open. Arabic source customization and selectable Curl remain unfinished.

### Spacing slider values, November 26

Character and word spacing sliders now expose their displayed decimal values
as accessibility values, rather than the default percentage. The iPhone 18 Pro
simulator UI fixture verified the values and that adjustment, preview, cancel
and reset still work. Android 16 semantic checks verified the values and
SetProgress actions; the large-text RTL fixture also passed. Spoken VoiceOver
and TalkBack checks and localization of these labels remain open.

### Arabic preview alignment, November 27

The Arabic type and Customize previews now align their text to the right,
matching the Arabic reader text. Previously the sample was centered, so its
line endings did not reflect the page. The direction is explicit even when the
app interface is left-to-right.

The Android 16 emulator passed draft, cancel, reset and large-text RTL
customization checks. The iPhone 18 Pro simulator passed the accessibility-size
Arabic margin check and the standard-size cancel, apply and reset journey.
The latter fixture now scrolls to controls that are below the visible sheet.
Captures are in
`/Users/alim/Developer/Artifacts/Hadithly/arabic-preview-alignment-20261127/`.
These fixture checks do not replace physical-device, spoken accessibility or
native-language review.

### Translation justification, November 27

Translation Customize now offers Justify text, off by default. Its draft
updates the preview immediately; Cancel discards the change and Reset turns it
off without changing Arabic settings. The local preference survives reloads
and older preference payloads. Reader and Saved translations use it, and it is
included in the shared layout signature for semantic reanchoring. The setting
does not change Arabic source preferences.

Android uses Compose text justification. On iOS, justified text uses a native
label because SwiftUI Text does not expose justified alignment; its short
new-translation reveal is a whole-text fade instead of the existing phrase
reveal. Reduce Motion and cached text appear immediately. The isolated native
rendering probe is on `codex/justify-text-probe` at `a5fc0fa`.

The Android 16 emulator and iPhone 18 Pro simulator passed preview, cancel,
apply, reset, local persistence and scrolled-return checks. Saved preview
checks passed on both; Android also passed a large-text RTL editor check and
the justified translation reveal fixture. A matching signature vector passed
on both platforms. Captures are in
`/Users/alim/Developer/Artifacts/Hadithly/translation-justification-20261127/`.
The new label needs localization. Physical-device rendering and performance,
spoken accessibility and native-language review remain open.

### Arabic justification, November 27

Arabic Customize now offers its own Justify text switch, off by default.
Preview, Cancel, Done and Reset use an independent local preference; resetting
Arabic leaves translation justification untouched. Reader and Saved Arabic text
use the selection, and the shared layout signature changes so the reader can
re-anchor after reflow.

On iOS, native justified RTL text initially placed the last line on the left.
The renderer now positions the final line of each RTL paragraph at the right
edge. The simulator capture and a pixel check verify the short final line;
Android's large-text RTL capture also shows the final line at the right.
The iPhone 18 Pro simulator and Android 16 emulator passed draft, reset,
persistence, Saved and scrolled-return fixtures. The iOS translation editor
regression and the cross-platform signature vector also passed. Captures are in
`/Users/alim/Developer/Artifacts/Hadithly/arabic-justification-20261127/`.
The label still needs localization. Physical-device performance, spoken
accessibility and native-language review remain open.

### Reset follows the selected preset, November 27

Reset in each type editor now restores that layer's font from the selected
reader preset. Size and layout controls return to their existing defaults, and
the other text layer is preserved. With no stored preset, reset retains the
original System-font default. The reset control is disabled when the edited
layer already matches those defaults.

Both native fixtures reproduced the previous Paper-theme mismatch before the
change. On the Android 16 emulator and iPhone 18 Pro simulator, the new checks
restored Amiri for Arabic and Literata for translation. The existing draft,
cancel and reset journey also passed on both, along with Android's large-text
RTL case. Physical-device and spoken accessibility checks remain open.

### Arabic word spacing, November 27

Arabic Customize now has its own word-spacing control, from 0 to 4 in 0.4
steps. It changes whitespace only, preserves the translation setting, and
applies to the preview, reader and Saved, including justified text. Cancel
discards the draft and Reset restores zero. The value is local, survives an
older client rewriting preferences, and participates in the reading-layout
signature so the reader can re-anchor after reflow.

The iPhone 18 Pro simulator passed the preview, cancel, apply, reset and local
persistence checks; the captured preview is in
`/Users/alim/Developer/Artifacts/Hadithly/arabic-word-spacing-20261127/`.
The Android 16 emulator passed the equivalent draft and persistence checks,
reader and Saved rendering with justification, and scrolled-position
re-anchoring. The cross-platform signature vector and Android whitespace-span
test passed. Physical-device, spoken accessibility, native-language and
localization checks remain open; the simulator preview is not native-language
approval.

### Font samples and page-turn icons, November 28

Arabic font rows now show the same Arabic word in each face, and translation
font rows show a larger Latin sample. This applies in both the type screen and
Customize on iOS and Android. Samples are decorative for accessibility; the
font name and selection remain the row's accessible content. Slide, Curl and
Fast Fade now have distinct icons in each platform's page-turn menu.

The iPhone 18 Pro simulator passed the Curl menu persistence, Arabic
accessibility-size menu, and Customize cancel/apply/reset journeys. The Android
16 emulator passed the settings journey, Customize cancel/apply/reset, and
large-text settings journey. Captures and earlier motion recordings are in the
[local gallery](/Users/alim/Developer/Artifacts/Hadithly/reader-ui-final-20261128/index.html).
Physical-device, spoken accessibility and native-language checks remain open.
