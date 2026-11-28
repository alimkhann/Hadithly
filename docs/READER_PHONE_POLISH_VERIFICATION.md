# Reader phone feedback verification

November 28, 2026. The iOS checks use the existing iPhone 18 Pro simulator
on iOS 27. The Android checks use the Android 16 emulator at
`emulator-5554`. Both use prepared content and local preferences.

## Changes

- The reader starts closer to its progress controls. The page keeps the
  same top clearance when the controls fade. Android uses the greater of
  the status bar and display cutout insets for both progress displays.
- The Appearance menu shows icons. Android keeps the sensor-based option
  and its device-appearance fallback. iOS offers Light, Dark, and Match
  Device.
- Reader Settings uses the current palette for separators and selection
  controls. The two bold size buttons share one centered indicator.
  Type previews grow with their content and have an edge divider.
  Larger samples can scroll with the controls. Customize keeps translation
  bold, removes Arabic bold, and gives Reset a labeled reset icon.
- Arabic font, Translation Font, and Translation Language open from
  one row. Translation Font shows each name in its face and keeps the
  selection mark clear. System Serif and Monospace work with the OS font
  fallback for each script. These two choices persist on the device and
  stay outside the existing account sync contract.
- Reader text size also scales volume and chapter names, the volume corner
  label, and narration lines. The heading uses the translation size while
  translation is visible. Arabic-only headings and Arabic subtitles use the
  Arabic size.
- A volume row with chapters toggles the whole group. The expanded group
  retains a **Start of volume** action. Go to Hadith uses a search icon,
  the existing validation, and a palette-aware field.
- Android Curl uses the page background for the back of the fold. The
  contact and fold gradients darken that background. The Android mesh
  geometry is unchanged.

## Rendered evidence

Artifacts and test results are in
`/Users/alim/Developer/Artifacts/Hadithly/reader-phone-polish-20261128/`.

- `android-before-top.png` and `android-after-top.png` show the same held
  corner fixture. The tint mixed white into the back of the dark page.
  Removing the tint leaves a dark fold with faint mirrored print.
- `ios-before-curl-sheet.png` shows the pale band during the native turn.
  `ios-candidate-curl-sheet.png` shows the discarded black-backside and
  forced-dark-appearance experiment. UIKit continued to render the pale
  band. The iOS renderer retains its prior behavior. Short motion clips
  are in `ios-dark-curl-baseline.mp4` and `ios-dark-curl-candidate.mp4`.
- The Android Settings run includes the collapsed pickers, expanded
  translation choices, and the Arabic translation preview. Compare
  `android-reader-arabic-translation.png` and
  `ios-translation-fonts-expanded.png`. The Dark Paper and Contents
  captures use `reader-paper-dark.png` and `contents-expanded.png` with
  platform prefixes.

### Dark Curl prototype

The iPhone 18 Pro simulator ran three lighting approaches. The existing
UIKit Curl kept the pale band with a black backside and forced dark
appearance. Core Image's shadowed curl also kept a pale rim. A custom
shading image removed that rim but left a flat gray fold. The Metal
prototype maps the outgoing page to a cylinder using the drag direction
and shades the front and back separately. The live-reader recordings show
the fold staying dark in both reading directions.

The prototype runs with `PAGING_CYLINDRICAL_CURL=1` in a Debug build on
`codex/ios-cylindrical-curl-probe` at `b834282`. Recordings, contact
sheets, and focused test logs are in
`/Users/alim/Developer/Artifacts/Hadithly/ios-curl-lighting-20261128/`.
Start with `integrated-cylindrical-ltr.mp4` and
`integrated-cylindrical-rtl.mp4`. The recorded build verified short-drag
cancellation, diagonal turns across a volume boundary, and return to
the scrolled page. Capturing the displayed frame first cut the measured
simulator texture capture range from roughly 65–151 ms to 53–85 ms across
six turns. Before enabling the renderer, measure capture and frame pacing
on a phone, check theme changes and child-sheet return, and inspect both
directions in motion.
The final simulator tests also check that a short drag at the page edge
cancels and a genuine edge tap can request an unprepared page.

The Android dark Curl corner cases passed again in LTR and RTL. The mesh
shape and phone frame pacing are still open.

## Fixture checks

- Android ran 29 Settings, Contents, and Saved cases, followed by a
  targeted rerun with the tall cutout overlay. With the status bar hidden,
  the focused progress bar cleared the reported top inset. The targeted
  run also checked narrator sizing and font storage after server adoption.
  The emulator's original cutout overlay and animator scale were restored.
- The Android unit suite reported three existing localization failures.
  The baseline English `strings.xml` has 113 entries. Arabic and Urdu
  have 108 each and lack `reader_opening_unreachable` at the prior commit.
- The iOS results check Contents expansion, opening a volume,
  malformed and valid jumps, mixed Arabic labels, rotation and reading
  position, Curl appearance changes, Dark Paper, quick size, and the
  translation-language preview at an accessibility size. The final
  acceptance run also confirms that quick size keeps a scrolled reading
  position and that Customize can cancel, apply, and reset either layer.

## Settings and Contents localization

- Both apps have draft UI translations for the new picker names, font
  choices, Customize and Reset, appearance options, and Contents volume
  states across the 15 supported locales. Sensor-based Match Surroundings
  remains available on Android with its existing fallback.
- The Arabic Settings checks cover both picker names and disclosure states,
  the Monospace choice, and the Customize action at accessibility text sizes.
  The iOS Settings detail follows the UI language direction. Its RTL font
  rows use the system text face for the labels while the preview uses the
  selected translation font. The Android pickers expose the label,
  selected value, state, and action together as one button.
- The Contents checks cover Arabic disclosure states and Start of volume.
  The whole volume row opens and closes its chapters. The iOS large-text
  Go to Hadith journey also passed in RTL and in the long-label locales.
- VoiceOver on the iPhone simulator announced each Arabic picker name,
  current choice, and collapsed state. On the Android emulator, TalkBack's
  speech display showed the two English picker names and selections,
  announced Collapsed for each, and announced Expanded after opening the
  font list. These checks cover the Settings pickers on test targets.
- The Arabic picker screenshots and Contents screenshot are in the main
  artifact directory above. See `ios-translation-disclosures-arabic-final.png`,
  `android-translation-disclosures-arabic.png`, and
  `ios-contents-disclosure-arabic.png`. The Android TalkBack recording is
  `android-talkback-disclosures.mp4`. The VoiceOver transcript is in
  `ios-disclosures-final.log`.

### Settings after a full app restart

- In the normal Settings navigation on both apps, select Monospace and Urdu,
  switch the app language to Arabic, and reopen the translation panel. The
  Arabic picker names show the retained choices. After terminating and
  restarting the app, the choices and Arabic interface are still in effect.
  Switching the app language back to English leaves the Urdu preview and
  Monospace selection in place.
- The iPhone 18 Pro simulator UI test also checks the selected marks in the
  reopened lists and verifies that the font disclosure starts collapsed. It
  uses the app's isolated test preferences and the normal Settings route.
  The Android 16 emulator check uses a guest install and verifies a new PID
  after force-stop. The Android fixtures also check the localized Show on
  page heading, storage after server preference adoption, and Contents input.
- iOS uses the system face for Arabic-script text when Monospace is selected.
  This keeps the letters joined in the reader, Saved previews, and Settings
  previews. The stored font choice remains Monospace, and it renders as
  Monospace on Latin text. The equivalent Android sample already joins correctly.
- The Android Go to Hadith field retains its localized accessibility name
  after typing. The fixture verifies that malformed input keeps Contents
  open and valid input dismisses it.
- The restart screenshots and test logs are in
  `/Users/alim/Developer/Artifacts/Hadithly/reader-preference-relaunch-20261128/`.
  See `ios-relaunch-arabic-final.png` and `ios-restored-english-final.png`
  for iOS, and `android-relaunch-arabic.png` and `android-restored-english.png`
  for Android. The iOS run also passed the reader position check after a font
  change.

## Physical iPhone orientation

On an iPhone 16 Pro on iOS 27.2, the landscape lock held while XCTest
requested portrait. The menu unlocked rotation, and the reading anchor
survived in Slide and Curl. The first Close check timed out waiting for
portrait. The device recording showed the reader still on screen while
XCTest matched the return button behind it. That run did not verify the
orientation after exit. The revised test waits for the reader to disappear
and checks that Continue can receive a tap. Slide and Curl passed the
revised journey on the iPhone 18 Pro simulator. The physical fixture isolates
preferences, local reading data, and sign-in from the installed app's
normal data. The owner reported that rotation lock seemed to work and
asked to move on. The revised physical run was stopped at that checkpoint.

## Session closeout

- The owner accepted Curl as good enough for this pass. The native iOS
  lighting and Android fold observations remain available above for
  future work. Physical Curl smoothness remains unmeasured.
- The owner asked to skip further physical checks. Slide and Curl rotation
  passed in the Android emulator. The VoiceOver and TalkBack evidence above
  comes from the simulator and emulator.
- The localized copy remains pending native-language review for release.
  Offline work is deferred.
