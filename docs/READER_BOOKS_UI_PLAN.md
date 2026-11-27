# Reader UI follow-up

November 21, 2026. The owner asked for the remaining Apple Books-inspired
reader work and reported issues on an installed iPhone build. This plan keeps
that request ahead of offline work. The [recordings and observations](APPLE_BOOKS_REFERENCE.md)
are the visual reference. Use Hadithly's existing settings and content; do not
introduce nonfunctional controls or Apple font assets.

## Current state

- The reader sheet has size controls, a page-turn menu, four theme tiles, and
  Arabic type, Translation, visibility and automatic translation directly
  below the tiles on both platforms. Each type page has a draft Customize
  editor for font, size, bold, line spacing and independently adjustable
  margins; additional layout controls remain.
- Existing legacy `ReaderTheme` values remain compatible. Six device-local
  reader presets now combine paired palettes and font choices with a separate
  appearance mode. Arabic and translation fonts remain editable separately. The existing System, Literata and Noto Sans
  translation fonts and bundled Arabic fonts have recorded licenses in
  [Font licenses](FONT_LICENSES.md).
- Slide and Fast Fade are selectable. Curl is not in the menu. The iOS native
  corner-curl and Android mesh remain experiments with the limits in
  [Curl verification](READER_CURL_PROTOTYPE.md). Do not treat their fixture
  results as proof of smoothness on a physical device.
- `ReaderPreferences` uses existing local and account preference ownership.
  Translation-font sync has a compatibility handshake, but its backend
  contract is not deployed. Keep unknown or newer settings from being erased
  by an older client or server. Cloud deployment remains a separate approval.

## Ordered units

1. **Repair the reported iOS chrome.** Use one glass surface for the reader
   Settings close control. Make the Library layout control glass. Align Saved's
   title and trailing control like Library. Remove the empty collapsed-title
   space in app Settings so its scroll behavior follows Today and Library.
   Check top, intermediate, scrolled and returned states, each action, RTL,
   large text and Reduce Motion. Check Android for equivalent meaning and
   actions using native conventions. Record the installed-device report and
   simulator results separately.

2. **Restore the requested reader-sheet hierarchy.** Keep the quick controls
   and theme cards. Put Arabic type, Translation, Show on page and Automatic
   translation directly below the cards; remove their extra Reader settings
   destination. Add a Customize control inside each type destination. Keep
   the sheet detent, reader position, selected preferences and app-wide
   Reading & Type behavior. Verify navigation, visibility's at-least-one-layer
   rule, language selection, RTL, large text and position after reflow on both
   apps.

3. **Make each type editor useful.** Put a live sample above a scrollable
   options area, with a divider and subtle bottom fade at the boundary. Use
   the current language and selected font, size and relevant layout settings.
   At accessibility sizes let the sample scroll if pinning it would crowd
   controls. Add the observed text and layout controls where supported,
   including numeric feedback, a clear reset and licensed font previews.
   Specify default values, supported ranges, script fallback and whether edits
   apply live or are canceled before wiring persistence. Reset only the
   current editor's settings and preserve the other text layer. Verify reset,
   cancel and reopen, long Latin, Cyrillic and RTL samples, Saved previews and
   semantic reader-position restoration on both platforms.

4. **Separate appearance from theme presets.** Add the appearance control
   beside page turn with Light, Dark, Match Device and Match Surroundings.
   Theme cards remain visible. A preset such as Paper must have related light
   and dark palettes, and each preset must define both Arabic and translation
   font choices that its card actually previews. Preserve existing readers'
   current colors, fonts and sizes during local migration; selecting a preset
   applies its defined fonts and palette, and later customizations must have
   explicit, consistent override and reset behavior. Keep app appearance
   separate from the reader's appearance.

   Implement Match Surroundings only after confirming a supported, private
   platform signal and its behavior on both operating systems. Do not label
   Match Device as Match Surroundings or silently request camera access.
   Android exposes illuminance through [`TYPE_LIGHT`](https://developer.android.com/develop/sensors-and-location/sensors/sensors_environment);
   availability varies. Apple documents [`UIScreen.brightness`](https://developer.apple.com/documentation/uikit/uiscreen/brightness) as screen
   brightness, not ambient illuminance. A supported private iOS surroundings
   signal is still unconfirmed. Define behavior for unavailable sensors,
   permission denial and lifecycle changes. Test every appearance/preset combination, theme cards, contrast,
   live switching, RTL, Saved previews and restoration after relaunch. Use
   local compatibility first; separately approve and verify any backend schema,
   account sync or deployment change.

5. **Show size-step feedback.** After a smaller or larger tap, show temporary
   dots below that button representing the current size step, including limits.
   Existing quick sizing changes only visible layers and commits both sizes in
   one preference update. Preserve that behavior unless the owner changes it.
   Announce the changed value accessibly, respect Reduce Motion and avoid a
   layout jump. Verify both layers, hidden layers, bounds, RTL and relaunch.

6. **Add working brightness.** Match the recorded slider and sun icons, with
   accessible value and sensible bounds. Android can use a window-scoped
   override. iOS screen brightness can outlast an app unless managed. Preserve
   the user's prior value, restore only a value the reader still owns, and
   avoid overwriting a change made in system controls. Test sheet dismissal,
   reader exit, background/foreground, external brightness changes and app
   lifecycle on real devices as well as fixtures. Do not add a decorative
   slider before its behavior works.

7. **Finish and expose real Curl.** Continue the iOS native corner-following
   pager and Android finger-driven mesh; do not ship a uniform shaded wipe as
   Curl. Match the recorded visual shape, backside, shadows and theme. Keep one
   owner for gesture, commit and landing. Verify taps and drags at edges and
   corners, cancellation, forward/reverse, RTL, scrolled return, unloaded and
   delayed pages, cross-volume transitions, interruption, Reduce Motion and
   accessibility actions. Compare matched physical-device frame and memory
   behavior, including long bilingual text, while Curl is available in the shared Settings menu for owner testing. Verify
   its local persistence. The iOS and Android
   prototypes and their missing evidence stay visible in the curl record.

## Verification and continuation

Finish each unit with targeted tests and rendered evidence on both native
apps, or an explicit no-change parity check for an iOS-only chrome repair.
Record device, OS, locale, text size, theme, actions and remaining limits.
Simulator and fixture results do not replace physical-device, spoken
VoiceOver/TalkBack, native-language or live-service acceptance. Keep the
unrelated localization worktree changes intact. Commit completed units without
pushing, and preserve unfinished work and the next exact task.

Next unit: complete the remaining text layout options and localize the new
controls. Continue Curl and physical-device brightness verification; Curl is selectable for owner testing; its unfinished geometry and device gates remain open.
