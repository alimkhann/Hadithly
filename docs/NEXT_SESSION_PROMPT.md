# Next session

Read [PLAN.md](PLAN.md), this prompt, and the relevant reader section of
[SESSION_PROMPTS.md](SESSION_PROMPTS.md). The owner's latest phone feedback
supersedes older next-session ordering. Use `$poteto-mode` and the relevant
Hadithly native UI skills; follow the repository's one-primary-agent and
verification rules. Keep the work practical, clean, and focused on the reader.

## November 28 checkpoint

Start with the [phone feedback verification](READER_PHONE_POLISH_VERIFICATION.md).
The spacing, settings, typography, Contents, and Android Curl lighting changes
are committed. The checklist below preserves the original request.

- Settings and Contents now have the new localized labels, and the Arabic
  pickers and volume disclosures passed the targeted checks. The verification
  record includes VoiceOver and TalkBack picker evidence from the test
  targets. Native-language review of the new copy is pending for release.
- Monospace and Urdu survive reopening Settings, a full app restart, and
  an Arabic-to-English interface switch on both test targets. iOS keeps Arabic
  and Urdu letter joining when Monospace is selected.
- The owner accepted Curl for this pass and reported that rotation lock
  seemed to work. The owner asked to skip further physical checks. The
  verification record includes the prototype and phone evidence. Offline work
  remains deferred.

## Goal: polish the reader from phone feedback

Reproduce the reported issues, implement and verify the following on both native
apps where applicable, and prioritize a coherent, usable experience. Work in
small verifiable units; if the full list does not fit, checkpoint finished work
and retain a precise list of unfinished items. Offline work stays deferred.

- Curl on dark themes has pale, inverted-looking shadows. Keep shadows dark and
  natural; inspect actual rendered motion before changing the lighting. The
  Android fold is still approximate, and physical-device smoothness is unproven.
- Reader content has too much space at the top compared with before; restore a
  comfortable position while respecting system insets. On Android, position the
  progress bar safely around display cutouts and status areas across devices,
  using system insets rather than model-specific offsets.
- Remove the Match Surroundings note; add Light, Dark, and Match Device icons in
  the appearance picker. Preserve the actual availability of each setting.
  Correct the dark Paper theme's colors in settings.
- Remove Arabic bold, which the owner reports does not work. Fix selected radio
  colors to match the app's established selection color.
- Make both A size labels bold. Use one stable size-change dot indicator rather
  than separate indicators that jump during rapid adjustments. Improve Reset's
  styling.
- Add a divider and subtle edge shadow to Arabic and translation previews, like
  Customize. Make preview height respond to text and font size instead of using
  a fixed height; keep text readable and avoid clipping.
- Fix orientation lock, which the owner reports no longer works; reproduce and
  verify the actual rotation behavior.
- Improve Contents styling and make the whole volume row easy to tap to expand,
  not just the chevron. Redesign Go to Hadith with a glass treatment and a
  familiar search-style text field.
- Ensure font-size changes reach chapter names, volume names, narration lines,
  and the top-left volume indicator as well as body text.
- Add more distinct translation fonts. Outside Customize, make the font picker
  an expandable list with one row when collapsed; call the translation picker
  “Translation Font” and remove its right-side translation font preview next to
  the checkmark. Rename Language to “Translation Language” and make it an
  expandable list too.

Check persistence, accessibility, RTL and large text where affected, and capture
screenshots or recordings of the finished UI for the owner. Reuse the existing
iPhone 18 Pro simulator and explicitly select `emulator-5554` for Android.
Record simulator versus physical-device evidence separately; do not claim phone
smoothness or visual parity without phone evidence. Update the verification and
remaining-work records, commit the finished unit, and do not push.

## Context from the previous session

Curl is selectable on both platforms for owner testing. iOS uses the native
page-curl controller; Android uses a finger-driven mesh. Page-turn options now
have icons, and font choices show samples. Selected Curl, navigation, loading,
reduced-motion and persistence received simulator/emulator checks. The iOS
appearance-switch crash was reproduced and fixed by keeping the selected Curl
controller consistently double-sided. See [Curl verification](READER_CURL_PROTOTYPE.md),
[reader settings verification](READER_SETTINGS_QUICK_THEMES_VERIFICATION.md),
and [Apple Books reference](APPLE_BOOKS_REFERENCE.md). Earlier Curl entries
saying it is hidden are historical. The existing UI gallery is at
`/Users/alim/Developer/Artifacts/Hadithly/reader-ui-final-20261128/index.html`;
older recordings are labeled as such.

Physical-device Curl appearance and smoothness, spoken accessibility, Android
fold quality, and native-language review remain open. iOS Match Surroundings is
unavailable without a supported signal. Preserve reader position, preferences,
sheet state, and unrelated work. At this handoff `ios/Hadithly/Localizable.xcstrings`
and `scripts/__pycache__/` contain unrelated user work; do not overwrite or
include them without first understanding their ownership.
