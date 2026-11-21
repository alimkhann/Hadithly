# Apple Books reference pass

November 6, 2026. This reference combines a live inspection with native iPhone recordings. It separates observed behavior from Hadithly proposals. Some capture cases remain open below.

## Conditions and evidence

The reference was Apple Books on the owner's iPhone 16 Pro, iOS 27.0.1
(build 24A446), initially viewed through iPhone Mirroring and later recorded with QuickTime. Books was in dark appearance
and English. The sample was the English text of *Crime and Punishment*.
The reference is one configuration, not a claim about every iOS version,
content format, theme, text size, or accessibility setting.

The initial `devicectl` capture was black while iPhone Mirroring was active.
The follow-up used QuickTime's connected-iPhone screen source and a standalone
XCTest driver based on the prior Sajda probe. The source videos are 1206 × 2622.
The four main clips below were inspected on disk. The mode-selection taps were
automated, but the selected checkmark was not recorded for every clip. Their time labels are elapsed
seconds within each recording, not gesture latency or frame-time measurements.
The driver used 120-point-per-second slow drags and 1400-point-per-second fast
drags. The recording cadence is not an application frame-rate measurement.

The local capture folder is
`/Users/alim/Developer/Artifacts/Hadithly/apple-books-20261106/`. Media stays
outside git. The frame sheets retain only the public-domain sample. Temporary
Library images and raw Library video were removed because they showed personal
history. The test runner changed the selected theme and turn mode for capture;
Paper and Slide were later restored and their checkmarks verified. Brightness
has not been verified after the capture. The original Grid layout was subsequently
verified in Library.

| Evidence | Useful intervals and limits |
| --- | --- |
| [Menu video](/Users/alim/Developer/Artifacts/Hadithly/apple-books-20261106/menu-settings.mov), [menu frames](/Users/alim/Developer/Artifacts/Hadithly/apple-books-20261106/menu-detail.jpg) | Chrome visible at 14.90 s; menu expands by 15.10–15.40 s; Settings appears around 17 s and Customize around 19 s. |
| [Slide video](/Users/alim/Developer/Artifacts/Hadithly/apple-books-20261106/slide-readable.mov), [Slide frames](/Users/alim/Developer/Artifacts/Hadithly/apple-books-20261106/slide-detail.jpg) | Slow forward motion is visible at 16.20–17.80 s; reverse and fast gestures follow in the video. |
| [Curl video](/Users/alim/Developer/Artifacts/Hadithly/apple-books-20261106/curl.mov), [Curl frames](/Users/alim/Developer/Artifacts/Hadithly/apple-books-20261106/curl-detail.jpg) | Slow forward motion appears at 13.80–15.80 s. This dark-theme sample makes the fold and shadow subtle. |
| [Fast Fade video](/Users/alim/Developer/Artifacts/Hadithly/apple-books-20261106/fast-fade.mov), [Fast Fade frames](/Users/alim/Developer/Artifacts/Hadithly/apple-books-20261106/fade-detail.jpg) | Slow forward turn changes from the old to new page around 19.00–19.30 s. One-second overview frames cannot resolve its exact duration. |
| [Library opening video](/Users/alim/Developer/Artifacts/Hadithly/apple-books-20261106/library-opening-redacted.mp4), [timestamped frames](/Users/alim/Developer/Artifacts/Hadithly/apple-books-20261106/library-opening-frames.jpg) | Native recording begins with the public sample in its Library grid cell. Other Library items are blacked out for the first 0.70 s, obscuring part of the expansion; the unredacted source was deleted. At 0.70–1.00 s the expanded reader shows a spinner, and text is visible by 1.35 s. Times are clip positions, not launch latency. |
| [Opening excerpt](/Users/alim/Developer/Artifacts/Hadithly/apple-books-20261106/opening-sample.mp4), [opening frames](/Users/alim/Developer/Artifacts/Hadithly/apple-books-20261106/opening-sample-contact.jpg) | A Keep Reading entry, not a Library card entry. The excerpt starts after the cover has expanded, to exclude personal Home history. It does not prove the origin of the expansion. |
| [Font preview and cancel video](/Users/alim/Developer/Artifacts/Hadithly/apple-books-20261106/settings-preview-cancel.mov), [frames](/Users/alim/Developer/Artifacts/Hadithly/apple-books-20261106/settings-preview-frames.jpg) | The font is changed to Avenir Next around 18.5 s; the preview changes immediately. Cancel returns to Settings, and reopening at 23–25 s shows Charter again. |
| [Slide cancellation video](/Users/alim/Developer/Artifacts/Hadithly/apple-books-20261106/slide-cancel-native.mov), [frames](/Users/alim/Developer/Artifacts/Hadithly/apple-books-20261106/slide-cancel-frames.jpg) | Short left and right drags around 23.2–23.8 s and 26.2–26.6 s expose an adjacent edge and return to page 2. Times are video positions, not gesture duration. |
| [Lower layout controls](/Users/alim/Developer/Artifacts/Hadithly/apple-books-20261106/lower-final/9519ED97-B82D-449B-9372-28F7ED9BB9A1.png) | The preview remains fixed above the scrolled controls; word and character spacing, margins, Columns, Justify Text and Reset Theme are visible. Reset was disabled in this observed state even with Customize enabled. |
| [Customize controls](/Users/alim/Developer/Artifacts/Hadithly/apple-books-20261106/settings-observe/2F6419BB-0DAC-44E7-9D74-94B3C5CE4DCC.png), [expanded font list](/Users/alim/Developer/Artifacts/Hadithly/apple-books-20261106/font-observe/83245096-2BF0-4BAB-AFB3-1D89B64BD309.png) | Static XCTest screenshots show Customize enabled, preview, spacing controls, inline font expansion and selected font. They do not establish slider or cancel behavior. |
| [Slide cancel start](/Users/alim/Developer/Artifacts/Hadithly/apple-books-20261106/cancel-slide/BED7755D-E1E5-4CD8-A65F-1CE56D678174.png), [after left drag](/Users/alim/Developer/Artifacts/Hadithly/apple-books-20261106/cancel-slide/834D5DAF-B5DB-4AE7-BF72-7DFBD121D7F9.png), [after right drag](/Users/alim/Developer/Artifacts/Hadithly/apple-books-20261106/cancel-slide/3471F1C0-6EBA-48C5-BA45-BF9957B26E94.png) | In verified Slide mode, 8%-screen-width drags in both directions returned to the same page 2. These stills do not capture the motion or establish a threshold. |
| [Library top](/Users/alim/Developer/Artifacts/Hadithly/apple-books-20261106/library-header-top.png), [return](/Users/alim/Developer/Artifacts/Hadithly/apple-books-20261106/library-header-return.png) | Cropped header frames at 14 and 20 seconds of a temporary scroll recording. The unredacted recording was removed. |

## Main tabs and header

- At the top of Home, the large serif title sits at the leading edge. A round
  reading-goal indicator and round account button sit together at the trailing
  edge. The floating bottom bar has separate Home, Library, Book Store, and
  Search items, with a dark selected capsule.
- On Home after scrolling, the large title disappeared while the two trailing
  buttons remained at the top. The content moved under the top region. This
  pass did not establish the exact fade curve, threshold, or return behavior.
- At the top of Library, the large title shares its row with two round trailing
  controls for Collections and More. The More popover has Select, Grid, List,
  Recent, Title, Author, Manual, and Remove Downloads. The selected layout and
  sort each have a checkmark. The first control opens grouped built-in and
  user-created collections. Do not copy the owner's personal groups.
- The reading-goal button moved Home to its Reading Goals section. The section
  displayed today's elapsed time against a daily target in a semicircular
  progress gauge and offered Keep Reading. Its detail view had a larger gauge,
  remaining-time copy, Share, and Adjust Goal. No sharing or goal adjustment
  was performed. These observations do not approve goals or streaks in Hadithly.

- The Library list uses a small cover on the leading side, title and author
  beside it, progress or a New indicator below, and cloud and more actions on
  the trailing side. Thin dividers separate rows. A long title wraps rather
  than forcing all entries to one line. Grid places the status below the cover.
- In the scroll recording, the large Library title leaves the top area while
  the trailing controls remain. Content passes behind that region. Returning
  to the top restores the large title. The retained stills omit the scrolled
  content for privacy, so they do not establish a precise fade curve.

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
Use Books' observed controls to decide whether any belong in Hadithly. Do not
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
  an actual Books option on this device. See the recorded turn below.
- Customize opens a taller sheet with Cancel at the leading edge, a centered
  title, and a prominent checkmark at the trailing edge. A large type sample
  occupies the top portion and stays visible while the options below scroll.
  The sample displayed current book text on a later visit and a generic sample
  on the first visit. The rule choosing the sample was not established.
- Selecting a different font changes the sample immediately. The X cancels
  the tested font change: reopening the editor restores the prior selection.
  This establishes that one cancel case, not every control or confirmation.
- The Text group contains Font and Bold Text. Font expands inline into a list;
  each visible font name uses its own face and a checkmark marks the selection.
  The visible list included Original, Athelas, Avenir Next, Canela, Charter,
  Georgia, and Iowan. These names are reference observations, not a license to
  bundle them in Hadithly.
- Accessibility & Layout Options has a Customize switch, then sliders for
  line spacing, character spacing, word spacing, and margins. Each slider has
  an icon, track, thumb, and numeric value. The observed values were 1.55 and
  0% for the other three. A separate group below has Columns and Justify Text.
  With Customize off, the sliders disappear and Reset Theme is disabled.
  Reset was also disabled in the captured Customize-on state, so the switch
  alone does not establish when reset becomes available.
  The available ranges were not tested. Do not infer defaults from the owner's existing configuration.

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

## Reader navigation reference

The [Contents screen](/Users/alim/Developer/Artifacts/Hadithly/apple-books-20261106/contents-explore/39ED749D-8D64-4FD7-BAA3-B9654957D954.png) is a tall rounded sheet. It places the book title and a circular Done control at the top, the current page and total beneath, and a three-part Chapters / Bookmarks / Highlights control below that. Chapters use a flat scrolling outline: bold part titles, indented chapter rows, right-aligned page numbers, and thin dividers. Selecting navigation behavior was not tested in this pass.

The public sample had [no bookmarks](/Users/alim/Developer/Artifacts/Hadithly/apple-books-20261106/bookmarks-explore/F09F8A71-4392-4F0B-81B6-F8F05217779D.png) and [no highlights or notes](/Users/alim/Developer/Artifacts/Hadithly/apple-books-20261106/highlights-explore/C0083385-E2AA-4D56-BEEA-91A8E74CF5D4.png). Each empty state sits in the center and explains the relevant gesture. Books groups notes with highlights; this is reference material, not a decision to add either feature. For future Contents work, compare hierarchy, active location, long chapter names and empty states with Hadithly's existing semantic Contents and Saved targets; retain their behavior and platform accessibility.

## Page turns and opening

A tap near the right edge advanced the sample from its title page to the next
page in Slide mode. A transient frame showed the next page entering with an
edge of the preceding page visible. The live view also showed the reader's
chapter information and page count changing around the turn. This single tap
is not enough to describe timing, tracking, direction, or settle physics.
The collection-to-reader opening already has its own Hadithly verification.
The newer Library capture begins at the actual grid cell, with privacy masks
over other Library entries; the older Keep Reading excerpt shows only a later phase.

The Library opening showed a rounded reader surface expanding over a blurred
Library, a centered loading spinner, then the saved page. The privacy masks
hide part of the spatial path in the retained clip. This is a single reopening,
not a cold-start timing guarantee.

The controlled recordings add these observations:

- In Slide, the outgoing page travels horizontally while the adjacent page is
  already visible beside it. In the dark recording, the moving surface lifts
  gradually from black toward dark gray, with large rounded corners, a fine
  outline, and a restrained edge shadow. Its text stays bright while the
  exposed adjacent text appears dimmer. Both pages retain their own text during
  the drag. These color observations are from the dark theme only.
- In a separate Slide test, short drags in both directions returned to the
  same page. The native recording shows a brief adjacent-page edge before
  settling; it does not establish a cancellation threshold.
- In Curl, a narrow shaded, folded region separates the old and new text as
  the slow gesture progresses. The captured dark theme limits color and shadow
  interpretation. Do not infer paper physics beyond the frames.
- Fast Fade keeps the old page in place through the sampled drag and replaces
  it near completion with a short overlapping fade. It does not show the long
  side-by-side movement visible in Slide. The sampled frames do not establish
  exact thresholds or duration.
- The menu grows upward from the lower trailing control. The three rows and
  four round actions appear over the reading page; the page is not reflowed.
  The sampled frames bound the opening between 14.90 and 15.40 seconds of
  the recording. They do not measure haptics or a precise easing curve.

### Motion handoff for session 7

Use the recorded slow and fast forward and reverse gestures as the starting
reference. Before finalizing gesture thresholds, capture short canceled drags
and edge taps, and inspect the final resting page. Record whether the
incoming page tracks the finger, what moves behind it, and how each mode
settles. Include a chapter boundary and Reduce Motion. A mirroring scroll
command is not a substitute for a controlled finger drag. Do not infer gesture
thresholds or claim parity from these recordings alone. Scroll is an additional
Books mode; it is not an approved new Hadithly session or a reason to replace
existing vertical reading behavior.

## Remaining capture work

1. Capture Home and other relevant tabs during scroll and return without
   retaining personal history. The Library recording was inspected, but only
   its top and return header crops were retained.
2. Verify confirm and reset behavior. The lower layout controls are captured.
   The recorded font change
   shows a live preview and cancellation; other controls remain untested. The captured
   Customize-off state hides its sliders and shows a disabled Reset Theme.
3. Capture Curl and Fast Fade cancellations, edge taps, chapter boundaries,
   and Reduce Motion. Slide short-drag motion and resting states are retained above. Verify the selected mode from its checkmark in each run.
4. The Library opening is captured from the grid with privacy masks. If exact
   expansion geometry is needed, repeat with a fully nonprivate Library so no
   moving portion needs masking.
5. Paper, Slide, and the original Library Grid layout and Manual ordering are
   restored and verified.
   Brightness changed during the pass, but the phone was used in the intervening
   hours, so its current value cannot safely be assumed to be the capture's value.
6. Finalize the implementation specs from the missing evidence. Reading-goal
   observations do not approve a streak or change the no-streak rule.
