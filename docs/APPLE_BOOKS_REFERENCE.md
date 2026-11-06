# Apple Books reference pass

November 6, 2026. This is a partial reference, not a completed motion spec.
It records direct observations and separates them from proposed Hadithly work.

## Conditions and evidence

The reference was Apple Books on the owner's iPhone 16 Pro, iOS 27.0.1
(build 24A446), viewed through iPhone Mirroring. Books was in dark appearance
and English. The sample was the English text of *Crime and Punishment*.
The reference is one configuration, not a claim about every iOS version,
content format, theme, text size, or accessibility setting.

The mirrored UI was visible during the pass. Native `devicectl` screenshots
were black while mirroring, and `screen-record` reported that the device did
not support that capability. No usable screenshot or recording was retained.
The observations below are live visual notes, not frame-by-frame measurements.
Use a direct phone recording or another verified capture path before claiming
motion parity. Do not capture personal library history in shared artifacts.

## Main tabs and header

- At the top of Home, the large serif title sits at the leading edge. A round
  reading-goal indicator and round account button sit together at the trailing
  edge. The floating bottom bar has separate Home, Library, Book Store, and
  Search items, with a dark selected capsule.
- On Home after scrolling, the large title disappeared while the two trailing
  buttons remained at the top. The content moved under the top region. This
  pass did not establish the exact fade curve, threshold, or return behavior.
- At the top of Library, the large title shares its row with two round trailing
  controls for sorting and more options. The reference uses a cover grid.
  Library's scrolled and return states were not reliably captured.
- The reading-goal button moved Home to its Reading Goals section. The section
  displayed today's elapsed time against a daily target in a semicircular
  progress gauge and offered Keep Reading. Its detail view had a larger gauge,
  remaining-time copy, Share, and Adjust Goal. No sharing or goal adjustment
  was performed. These observations do not approve goals or streaks in Hadithly.

### Hadithly Library baseline

The current iOS and Android Library code presents seven collections in a fixed
reading order. Both platforms offer grid and list layouts, show collection
progress states, and resume a saved position when available. See
[the iOS Library](../ios/Hadithly/Features/Reader/LibraryView.swift) and
[the Android Library](../android/app/src/main/kotlin/com/hadithly/app/features/library/LibraryScreen.kt).
This is a source inspection, not a new device verification.

The small fixed catalog changes the design question. A layout toggle and
clear progress or download status may help readers; a large-library sorting,
filtering, or personal shelving system needs evidence of a real use case.
Inspect Books' controls before deciding whether any belong in Hadithly. Do not
add a second organization system merely because Books has one.

### Header handoff for session 4

Use the disappearing large title and persistent trailing controls as the
working direction for iOS Today, Library, Saved, and Settings. Capture top,
intermediate, scrolled, and return states before choosing the scroll threshold
or animation. Verify safe areas, each tab's actual actions, preserved scroll
position, large text, RTL, and Reduce Motion. Check Android for equivalent
meaning and actions using Android conventions, not a forced copy of iOS.
Do not assume every Books tab uses the same header behavior.

## Reader menu and settings

- The reader has a round menu button at the lower trailing edge. Opening it
  reveals three wide rounded rows above four round actions. The rows are
  Contents with a progress percentage, Search Book, and Themes & Settings.
  The round actions show share, orientation lock, a page-layout icon, and a
  bookmark. The reader remains visible behind the menu.
- Themes & Settings opens a rounded bottom sheet over a dimmed reader. Its
  header has a circular Close button and a title. The first row pairs smaller
  and larger text buttons with page-turn and appearance controls. A brightness
  slider follows, with small and large sun icons at its ends.
- Six theme tiles appear in a three-column, two-row grid. Each previews an
  "Aa" and a name. A bright rounded outline marks the selected tile. A wide
  Customize button sits below the grid. This is an observed Books layout,
  not an instruction to copy its theme names or colors.
- The page-turn control opens a rounded popover with icons and a checkmark on
  the selected mode. It lists Slide, Curl, Fast Fade, and Scroll. Fast Fade is
  an actual Books option on this device. Its animation was not examined.
- Customize opens a taller sheet with Cancel at the leading edge, a centered
  title, and a prominent checkmark at the trailing edge. A large type sample
  occupies the top portion and stays visible while the options below scroll.
  The sample displayed current book text on a later visit and a generic sample
  on the first visit. The rule choosing the sample was not established.
- The Text group contains Font and Bold Text. Font expands inline into a list;
  each visible font name uses its own face and a checkmark marks the selection.
  The visible list included Original, Athelas, Avenir Next, Canela, Charter,
  Georgia, and Iowan. These names are reference observations, not a license to
  bundle them in Hadithly.
- Accessibility & Layout Options has a Customize switch, then sliders for
  line spacing, character spacing, word spacing, and margins. Each slider has
  an icon, track, thumb, and numeric value. The observed values were 1.55 and
  0% for the other three. A separate group below has Columns and Justify Text.
  The behavior when Customize is switched off and the available ranges were
  not tested. Do not infer defaults from the owner's existing configuration.

### Settings and type handoff for session 6

Ship layout before adding new preferences. Preserve the current sheet detent,
reader position, and existing settings. Adapt the quick-controls plus deeper
customization hierarchy to Hadithly's content and each platform's conventions.
Consider a persistent live text preview, an inline font list with selected
state, numeric slider feedback, and a clear reset. The exact supported controls,
commit and cancel behavior, defaults, and ranges require a product decision and
native checks. Do not copy Books' configured values as defaults. Check font
redistribution rights and script fallback before bundling anything. Verify long
Latin, Cyrillic, and RTL text, Saved previews, large text, screen readers, and
navigation back to the reader.

## Page turns and opening

A tap near the right edge advanced the sample from its title page to the next
page in Slide mode. A transient frame showed the next page entering with an
edge of the preceding page visible. The live view also showed the reader's
chapter information and page count changing around the turn. This single tap
is not enough to describe timing, tracking, direction, or settle physics.
The collection-to-reader opening already has its own Hadithly verification;
this pass did not measure or reassess its animation.

### Motion handoff for session 7

Before implementation, record Slide, Curl, and Fast Fade separately on a
nonprivate sample. Capture slow forward and reverse drags, short canceled
drags, fast flicks, edge taps, and the final resting page. Record whether the
incoming page tracks the finger, what moves behind it, and how each mode
settles. Include a chapter boundary and Reduce Motion. A mirroring scroll
command is not a substitute for a controlled finger drag. Do not infer gesture
thresholds or claim parity from the single observed tap. Scroll is an additional
Books mode; it is not an approved new Hadithly session or a reason to replace
existing vertical reading behavior.

## Remaining capture work

1. Establish a screenshot and video path that produces visible, nonprivate
   output on this phone. Inspect every saved artifact before linking it.
2. Capture Home and Library at top, during scroll, fully scrolled, and on
   return. Observe other available Books tabs independently.
3. Capture the Settings sheet, expanded Font list, lower layout controls,
   mode picker, and their interaction states. Check Customize off, cancel,
   confirm, reset, and preview updates without overwriting the owner's choices.
4. Capture all three page-turn modes and the gesture matrix above. Record
   timing only if the video supports measurement.
5. Finish the header, typography, and motion specs from that evidence. Keep
   any reading-goal decision separate from the no-streak rule.
