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

## Remaining device checks

- iOS Curl lighting still needs a renderer that can control the fold
  lighting. The Android fold shape remains approximate. Smoothness and
  appearance on physical phones are open on both platforms.
- Slide and Curl passed the rotation journey on both targets. The
  reported phone failure remains open. Record the phone OS, page turn
  style, and lock state when reproducing it.
- Spoken VoiceOver and TalkBack, the new English fallback labels in other
  UI languages, and native-language review remain open. Offline work is
  deferred.
