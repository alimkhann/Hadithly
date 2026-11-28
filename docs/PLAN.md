# Hadithly master plan

This file is the source of truth for sequencing and product decisions. Read it
before any Hadithly session. Then open the matching standalone prompt in
`docs/SESSION_PROMPTS.md`.

## Codebase cleanup checkpoint, November 28

The build and quality-check session is recorded in
[cleanup verification](CODEBASE_CLEANUP_SESSION_1.md). Use the
[code guide](CODE_GUIDE.md) for the local checks and
[architecture map](ARCHITECTURE.md) to trace the current Reader and data flows.
[Reader entry verification](READER_ENTRY_VERIFICATION.md) records the shared
open rules on both platforms and the iOS debug fixture extraction.
[Reader pagination work](READER_PAGE_WORK_VERIFICATION.md) records the measured
layout improvement and the remaining full-volume and Saved compatibility reads.
The follow-up replay confirmed the same eleven rendered pages on both
native clients. Development execution logs identify whole-volume reads
as the largest measured data cost in the sample. The Android SDK probe
found one wire registration for Library and widget progress summaries.
[Warm-link verification](READER_ENTRY_VERIFICATION.md#warm-canonical-links)
records both native routing repairs, the passing iPhone 16 Pro retest, and the
Android Release outline readback. Release App Links still need Play App
Signing and publication.
The shared Reader action now opens from usable cached outlines while a
deduplicated refresh runs in the background.
[Pre-release production readback](READER_ENTRY_VERIFICATION.md#production-readback)
found the canonical resolver was missing. The approved
[Android reproduction](READER_ENTRY_VERIFICATION.md#android-emulator-reproduction)
found that the production Bukhari refresh finished after Android's opening
deadline. Development and the local Android intent-handler checks passed.
A [production dry run](READER_ENTRY_VERIFICATION.md#production-deployment-preview)
found 141 pending indexes across 65 tables. The deployed code matches the
September 4 backend and its exact bundle has been archived privately. A
Reader-only release based on that revision added one index. The approved
[production Bukhari retests](READER_ENTRY_VERIFICATION.md#production-bukhari-retest)
rendered on both native test targets. The approved
[production catalog rollout](READER_ENTRY_VERIFICATION.md#production-first-volume-rollout)
deployed `0100fb9`, passed the Ibn Majah canary, and confirmed the first
open of the other five collections on both native test targets. The release
preserves Daily Hadith's existing one-request sample. [Main's paginated cold-volume path](READER_ENTRY_VERIFICATION.md#cold-volume-fetch-on-main)
also preserves the complete first-volume load. The [public website](READER_ENTRY_VERIFICATION.md#public-website-cutover)
now uses the [production canonical resolver](READER_ENTRY_VERIFICATION.md#live-production-resolver-readback).
The website shows reference and source metadata while
public display rights remain unverified. It keeps the app action when the
resolver fails or the reference has no web preview. This completes the
cleanup goal under the owner's scope. Play-signed Android App Links are a
separate release check.
[November I/O](READER_PAGE_WORK_VERIFICATION.md#november-database-io)
is concentrated on the development deployment. Offline reading remains a
separate product decision.

## Apple Books UI checkpoint, November 6

November 28: the owner's latest phone findings and priorities are in
[Next session](NEXT_SESSION_PROMPT.md). They supersede older reader follow-up
ordering; offline remains deferred.

November 28 phone feedback checkpoint: reader spacing, Android progress
insets and Curl lighting, type controls, and Contents were updated.
[Verification](READER_PHONE_POLISH_VERIFICATION.md) records the paired captures
and remaining work. A separate iOS Curl prototype rendered dark folds in
LTR and RTL on the simulator. The owner accepted Curl for this pass. On
the iPhone 16 Pro, lock, unlock, and reading position worked in Slide and
Curl. The physical exit check was inconclusive. Android passed both
rotation fixtures on the emulator. At the owner's direction, continue with
the remaining Settings and Contents checks. The new labels now have draft
translations for all supported UI locales. The Android pickers expose each
label, choice, and state as one accessible button. Arabic large-text fixtures
and simulator or emulator screen-reader evidence are in the verification
record. The translation font and language also survived switching the app
language and restarting through normal Settings on both test targets.
iOS uses its system face for joined Arabic-script text when Monospace is
selected. Android keeps the localized Go to Hadith field label after entry.
The owner asked to skip further physical checks. Native-language review is
pending for release. Offline remains deferred.

November 21: the owner's new phone findings and requested reader Settings,
theme, type, and Curl work are ordered in [Reader UI follow-up](READER_BOOKS_UI_PLAN.md).
The first iOS chrome fixes remove the nested close surface, use glass for the
Library action, align the Saved title and action, and remove the collapsed
Settings navigation space. Simulator results and remaining device checks are
recorded in [header verification](TAB_HEADER_VERIFICATION.md).
The reader sheet now places type, visibility and automatic translation below
the theme cards on both apps. Focused native checks are recorded in
[reader Settings verification](READER_SETTINGS_QUICK_THEMES_VERIFICATION.md).
Customize editors for font, size, bold, line spacing, translation character spacing, independent Arabic and translation word spacing, justification and text margins, and the reference-based
Slide surface treatment are implemented. Adaptive reader presets and appearance
are implemented locally, with a reader-scoped brightness slider; further type
controls, localization and Curl polish remain unfinished. Curl is selectable for owner testing. See [Slide verification](READER_SLIDE_VERIFICATION.md) and [margin verification](READER_SETTINGS_QUICK_THEMES_VERIFICATION.md#arabic-margins-november-26).
Arabic type previews now align to the same right-to-left edge as the reader.
Type-editor Reset restores the selected preset's font for that layer.
Reselecting a theme preserves later font customizations.
Quick-size accessibility values report both sizes when both layers are visible.
Font choices show script samples, and each page-turn style has an icon.
Physical-device and native-language verification remain open.

The owner prioritized Apple Books-inspired UI work ahead of the remaining
offline sessions. The first iOS header slice hides the small centered title
after the large title scrolls away, while retaining native toolbar actions.
[Verification](TAB_HEADER_VERIFICATION.md) records the simulator checks and
remaining header gaps. Continue the UI work with reader Settings layout and
typography, then page transitions. Keep offline verification for later.

November 12: Library's standard-size iOS header now places its layout action
beside the title and keeps it available on scroll. Accessibility text sizes
retain the native header after a custom layout failed hit testing. See the
updated [verification](TAB_HEADER_VERIFICATION.md#library-header-alignment).
Library grids also give accessibility-size collection names a wider cell and
allow them to wrap. The paired fixture checks are in the same record.

November 11: the reader Settings sheet now presents the four existing themes
as selectable previews on iOS and Android. Arabic type and translation remain
detail screens, and app-wide settings keep their existing appearance page.
[Verification](READER_SETTINGS_QUICK_THEMES_VERIFICATION.md) records the paired
checks and remaining Settings, typography, and accessibility work. This is a
first layout slice, not the complete Settings redesign.

November 12: reader Settings gained quick size controls for visible text and
font names rendered in their own faces. A follow-up fixed iOS reflow restoration
when the sheet closes; paired scrolled-reader fixture checks and the remaining
accessibility gates are in the same verification record.
Page-turn selection now sits beside the quick size controls in a compact menu
on both platforms; its native fixture checks are in that record as well.

November 20: the reader sheet gained a compact Books-inspired root and a
customization panel that retains Hadithly's existing controls. Brightness and
advanced typography remain open. See the same verification record.

The reader's Arabic and translation detail screens now keep their sample text
visible while the choices scroll at standard text sizes. At accessibility text
sizes, the sample scrolls with the controls to leave room for them. The paired
checks and remaining gates are in [verification](READER_SETTINGS_QUICK_THEMES_VERIFICATION.md#live-type-preview).

Translation text now offers System, Literata, and Noto Sans on both apps.
Reader and Saved previews use the selection, and layout restoration accounts
for typeface changes. [Verification](TRANSLATION_FONTS_VERIFICATION.md) records
the native and compatibility checks. Font selection remains device-local
until the tested backend contract is deployed with separate approval.
Advanced text controls and the remaining page-motion work stay open.

The first Slide motion slice layers the stationary page under the moving page
on both native readers. [Verification](READER_SLIDE_VERIFICATION.md) records
the gesture checks, captured frames, and remaining motion and performance
gates. Fast Fade and Curl remain open.

Fast Fade is selectable on both apps with a device-local preference. Earlier
Android candidates produced a blank frame or side-by-side movement. The
replacement and its targeted checks are recorded in [Fast Fade verification](FAST_FADE_PROTOTYPE.md).
Physical-device smoothness, memory, spoken accessibility, and signed-in
generation checks remain open. Curl remains open.

November 28: Curl is selectable on both readers at the owner's request for
phone testing. The Android fold and physical-device performance remain open. [Verification](READER_CURL_PROTOTYPE.md) records the checks and next work.
The native iOS curl follows a corner and passes focused reader fixtures; its
physical-device and accessibility checks remain open. Android's mesh experiment now reveals the prepared neighboring page,
and has a tapered bend, faint printed backside and clipped contact shadow. Reverse
diagonal tracking follows the finger, and both prototypes support edge taps, but the Android fold remains triangular. A curved-boundary experiment was discarded after a geometry check
found inverted mesh cells. The native iOS experiment now gives page
turns priority while releasing vertical drags to scrolling; focused diagonal,
RTL, and cancellation simulator checks pass. See the November 26 follow-up
in the Curl verification for remaining gesture and physical-device gates. A later perspective-strip experiment fragmented text and is retained separately on branch `codex/curl-perspective-probe`; it was not promoted into the app.

## Offline saved-position checkpoint, November 6

A saved offline hadith now opens in its downloaded page on both platforms,
instead of a synthetic one-hadith page that prevented further turns. Focused
native fixture checks cover the semantic landing and next page, plus an
Android switch to the next volume. See [verification](OFFLINE_SAVED_POSITION_VERIFICATION.md).
The full offline base session remains open, including cold airplane-mode
journeys, stalled connectivity, corrupt downloads, and physical devices.
The remaining Apple Books capture and implementation specs also remain open.

## Apple Books reference checkpoint, November 6

The [Apple Books reference](APPLE_BOOKS_REFERENCE.md) now includes native QuickTime recordings and timestamped frames for the reader menu and three turn modes, plus a Library inspection. Canceled turns, some Settings states, private-safe header motion, and exact unmasked cover-opening geometry remain open. A privacy-redacted Library-card opening is now recorded from the grid. Continue session 3 before its dependent implementation sessions. Paper and Slide were subsequently restored and verified; Library Grid and Manual ordering are also verified; brightness remains unverified. Native video now records Slide short drags returning to the same page and a font preview canceled back to its prior selection.

## Suggest a translation UI checkpoint, November 6

The iOS and Android suggestion forms now group the hadith, language, proposed
text, evidence, and submit action. [Verification](SUGGEST_TRANSLATION_UI_VERIFICATION.md)
records the paired fixture checks and screenshot. Both guest sheets passed;
the iOS check entered from the real reader. Both native keyboards and the
synthetic submission states were exercised. An iOS touch-observer repair lets
the long-hadith menu open the sheet while retaining the reader idle timer.
Live submission and draft restoration, spoken accessibility, physical devices,
and native-language review remain open. No backend or rights rules changed.

## Active checkpoint, November 5

The owner considers all five reader polish sessions complete and deferred
follow-up polish. The [reader roadmap](READER_ROADMAP.md) orders the next work.
The [explicit reader exit](READER_EXIT_VERIFICATION.md) session is complete.
The [Suggest a translation sheet](SUGGEST_TRANSLATION_UI_VERIFICATION.md) is complete at the UI and fixture checkpoint.
A [Linear pilot](agents/issue-tracker.md) can start independently when the
target workspace and team are confirmed.

Capture Apple Books on the owner's iPhone for the later header, Settings,
typography, and page-motion specs. Reading streaks remain a product-policy
decision under AGENTS.md. The offline base fix precedes new pager modes, and
selected-language offline coverage retains its rights gate. Original program
acceptance, A7 deferral, release gates, and the final audit retain their scope.

## Reader exit checkpoint, November 5

The reader remains open on an iOS zoom dismissal drag and Android system Back.
The explicit Close control still exits. Child-sheet dismissal, focused exit,
page turns, failed-open Close, and saved-position restoration passed the paired
simulator and emulator checks. [Reader exit verification](READER_EXIT_VERIFICATION.md)
records the test commands and limits. Physical-device and spoken screen-reader
acceptance remain open.

## Collection opening checkpoint, November 5

Reader polish session 5 opens from the tapped card or cover on both native
apps. Source-less entries fade. The cold reader shows the collection cover,
name, and Close. Failed entries keep the identity and offer Retry for the
original target. The bounded page store still shares requests and leaves
empty responses eligible for retry.
Close and Retry use matching compact pills based on the reader's Go button.
Opening errors distinguish a connection failure, a failed request, and
unavailable content.

[Collection opening verification](READER_OPENING_VERIFICATION.md) records
the native warm and cold clips, text timings, reduced motion, and the
offline evidence available for this session.

## Reader Ink Reveal checkpoint, November 5

Fresh translations use a short phrase reveal in the production iOS and Android
reader. The completed text sets the slot height before the animation starts.
Cached text and Reduce Motion display directly. The five feedback states
retain the existing reader actions, and iOS now enables Retry when the cooldown
actually expires.

[Ink Reveal verification](INK_REVEAL_VERIFICATION.md) records both reading
journeys and both feedback replays. Spoken screen-reader output remains open.

Translation feedback is centered again, with a state icon and a shimmer on
“Translating”. Feedback fades between states and into Ink Reveal. See the
[centered feedback verification](TRANSLATION_FEEDBACK_REFINEMENT_VERIFICATION.md).

## Reader translation feedback checkpoint, November 5

Reader polish session 4 uses a moving margin accent in the native translation
slot. The original remains visible when enabled. The full translation appears
when ready as the mark settles into a divider. Retry, sign-in, and allowance
actions keep their existing rules and server-supplied timing.

[Native verification](TRANSLATION_FEEDBACK_VERIFICATION.md) records the
prototype decision, both five-state fixture recordings, and the reduced-motion
checks. Spoken VoiceOver and TalkBack output and native-language review of the
completion announcement remain open.

## Reader Contents, search, and opening recovery checkpoint, November 5

Reader polish session 3 is implemented on iOS and Android. Contents volume
and chapter labels start at the left, with chapter indentation and natural
script direction. English search highlights literal matches using the
query attached to the returned rows. Opening errors offer Retry for the
original target and Close to return to the source.

[Native verification](READER_CONTENTS_SEARCH_VERIFICATION.md) records mixed
labels, theme contrast, exact hadith landing, and both injected opening
failures on the iPhone simulator and Android emulator.

## Reader focus, Settings, and orientation checkpoint, November 5

Reader polish session 2 is implemented on both native apps. Manual and idle
focus use the same fade, with an eight-second idle timer that pauses for
reader sheets and accessibility. Reader Settings keeps its current detent
through subpage navigation. Android starts at the partial detent. Orientation
lock sits next to Bookmark and appears briefly in a corner after rotation.
The reader restores the current hadith after reflow and releases the lock
on exit.

[Native verification](READER_FOCUS_VERIFICATION.md) records the iPhone 18 Pro
simulator and Android 16 emulator checks. Physical devices, iPad windowing,
assistive technology, and native-language review remain open.

## Reader polish planning checkpoint, November 4

The owner requested Saved reading preferences, dark switch contrast, and
changes to reader controls, navigation, translation feedback, and collection
opening. [Completed reader polish](SESSION_PROMPTS.md#completed-reader-polish-sessions)
records the five native results. Session 1 covers Saved and dark switches.
The translation feedback session includes native recordings for review.

Expanded Saved previews now share the reader’s text rendering and exact-locale
default translation lookup. The Saved tab uses the app palette. The reader's
Bookmarks & Notes sheet uses the palette of its parent reader. Native switches
use their local palette with Reading & Type as the reference.

The native regression reopened a guest store containing a reference-only
Bukhari 7 bookmark and read the existing Russian translation from development.
Both platforms covered Russian-only and Arabic-only with a Paper app, Dark
reader, English UI, Amiri 34 and translation size 22. The iPhone 18 Pro
simulator on iOS 27 exercised the Saved tab content, including both languages
together. The Android 16 emulator exercised the production Saved row and
asserted the rendered text styles and Paper canvas. Dark switch coverage
includes on, off, disabled, and the native switch role. The pre-fix iOS test
failed with “Saved should show the stored Russian translation.” The native
checks use Debug builds and isolated guest data. Four iOS UI tests and seven
Android instrumented tests passed.

[POST_GOAL_BACKLOG.md](POST_GOAL_BACKLOG.md#offline-reading-regression) records
the owner's report that offline reading is broken. Reproduce cold airplane-mode
entry with an installed collection on both apps. Prior offline checks cover
different conditions. The owner wants installed collections, the selected
translation language, and recent Continue positions with unread pages ahead.
Verify base downloads first, then verify offline continuation and translation
availability. The O2 rights and original program gates remain open.

## Reader volume/page jump checkpoint, November 4

The owner asked for interactive progress pills on the reader: either revealed
pill opens one sheet with alarm-style Volume and Page wheels and a Liquid
Glass Go button. Decisions recorded in
[POST_GOAL_BACKLOG.md](POST_GOAL_BACKLOG.md): volume-relative page numbers on
pill and wheel, Page wraps within the selected volume, and changing Volume
selects Page 1. Go lands at the top of the chosen page. Go on the open page
dismisses without a turn. Sajda sheet references are in
[PAGE_TRANSITION_BASELINE.md](PAGE_TRANSITION_BASELINE.md).

iOS and Android both implement the sheet and a reader-model
`TurnTarget.Jump` that reuses the existing pending/turn, loading and retry
machinery; exact counts come from the reader's page store and uncached
volumes resolve on demand. The same session also localized the reader's
generic `Volume N` corner title into the chosen translation language
(previously English-only), with pure rules pinned in unit tests on both
platforms and an instrumented corner check `cornerUsesTranslationLanguageWithEnglishAppLanguage`.

The final sheet uses a single selection band, larger centered values, a fixed
loading area, and one sheet height. Android unit tests and six instrumented
checks passed on emulator-5554. See
[READER_JUMP_VERIFICATION.md](READER_JUMP_VERIFICATION.md) for native test
results and remaining physical-device and accessibility checks. The mixed
`Localizable.xcstrings` diff stays separate. Chapter titles and narrator-line
translation remain in the backlog.

## Sentry repair checkpoint, November 4

The physical iPhone's Bukhari 7 Russian translation now succeeds. Its source
license was already verified; the cached hadith lacked `licenseRecordId`.
The owner's permission confirmation is accepted. No email or further proof is
required. `63e0797` restored that link, and computer-use Retry displayed the
Russian text. The matching generation published in 7,341 ms. The earlier 5/5
allowance reflected failure before generation, not a grounding or quota defect.
Existing license terms were preserved.

`aa6f5cf` and `18fbfef` add a bounded, resumable development repair for the same
legacy cache defect. On November 4 it scanned all 11,998 Sunnah.now rows and
repaired six further missing links, with zero conflicting bindings. A full second
pass found zero repairs and zero conflicts. Only missing/dangling links change;
source text, license terms and existing valid bindings are preserved.

Notification retry dates, provider checks, preference registration races and
account transfer are repaired in `c56e86b`, `327ba4d` and `f791606`; portable
preference export is `c6c0c33`. The owner approved copying the existing
`hadithlyapp` FCM settings into development; all three matched, production
readback was unchanged, and no key was created. The merged PR `e31d377` additionally
ignores invented comparison IDs without adding citations, retains duplicate-ID
validation, and reports fixed failure stages to Sentry. The integrated backend
passes 583 tests across 48 files plus repository typecheck. Deployment through
`18fbfef` completed against `festive-cobra-664` on November 4. Production is unchanged.

November 4 physical follow-up: the owner-approved single cached APNs test arrived
on the iPhone in Russian, and tapping it opened Bukhari 7 with the translated text.
`93b4009` fixes a separately reproduced iOS Settings error: the server returns a
numeric update count, while the call selected the SDK's String-decoding overload.
The signed build saved successfully and showed 08:00. The app switch and the
development account and device settings were verified off after the test.

The owner now requests the permission prompt on first Today landing after
onboarding, with Allow enabling a new user's reminder at saved/default 08:00.
Native work is isolated from Reader files. Backend `1f86b5c` and `1c98fd1` add
account fencing and atomic initialization that preserves explicit prior/later
choices, including token-first Android registration. All 590 backend tests and
typecheck pass; the owner approved the optional token-origin/index schema and it
is deployed to development. Native implementation is committed as `6694486`. Android Allow and Deny
were verified over Today with isolated app identities, with no repeat after
activity recreation. The iOS Today tests and both isolated simulator choices
passed. The iOS prompt appeared over Today, and did not repeat on relaunch.

For this repair the owner accepted emulator verification for Android push. An
injected Firebase message posted a real Android notification and its PendingIntent
opened MainActivity with the Bukhari 7 target. This covers app handling and
routing from the emulator notification. The earlier development FCM send record
and this local test are separate evidence.

The older iOS crash still lacks its matching symbols or a reproducing trace.
Fresh Device Hub search has no Hadithly crash report; 78 retained symbol/binary
candidates, including debug dylibs, have no matching UUID. Historical Sentry
issues have not been dismissed as resolved. The reader chat's completed
`3807fe9` and incoming files remain preserved. See
[SENTRY_REPAIR_VERIFICATION.md](SENTRY_REPAIR_VERIFICATION.md). Grounding pricing
and Free/Pro cache tiers remain research only; no Search tool, model or billing
change was made. Preserve all original gates below.

## Paging completion checkpoint, November 3

The owner expanded this chat to all four units in PAGE_TRANSITION_PLAN.md and an
Android scrolling parity audit, then asked to wrap Unit 4. The paging scope is
verified and committed without pushing. Units 1–3 are `8c544b7`, `fe0a74f` and
`8ef463a`; the final Unit 4 implementation and evidence are the current session
commit. Stop after this paging closeout.

Unit 1 retains bounded recent positions and compatible native viewport snapshots,
with semantic restoration when layout changes and explicit entry intent taking
priority. Its physical repair received the owner's "no jerk, it was good"
acceptance. Unit 2 reuses 28 public payloads with bounded renderer pins and four
shared in-flight requests. Two-page lookahead stays disabled. Unit 3 retains
readable committed content while pending targets load, fail, retry or cancel.
See PAGE_TRANSITION_VERIFICATION.md, PAGE_TRANSITION_REUSE_VERIFICATION.md and
PAGE_TRANSITION_PENDING_VERIFICATION.md for their original scopes.

[PAGE_TRANSITION_MOTION_VERIFICATION.md](PAGE_TRANSITION_MOTION_VERIFICATION.md)
and verification/page-transitions/unit4.json close Unit 4. Both apps carry the
actual cached destination volume, content and landing through the swipe. Android's
recorded recenter flash is repaired by changing mapping and center together. iOS
Continue now preserves partial short and tall rows through its existing landing
writer. Native edge/boundary, cancellation, explicit navigation, offline,
recent/restored positions, reflow, translation growth/revocation, controls,
RTL/large/Reduced Motion and accessibility-action checks pass in their recorded
scopes. The final optimized iPhone build is installed and its real Today Continue
replay passes. Android already had debounced saves and IO-backed storage; its
vertical/diagonal native regressions pass without an iOS writer port.

The physical four-edge recording has 87 consecutively inspected handoff frames.
The final horizontal profile is one mixed 75-second pair: CPU and known hitch
count fall, while known total hitch duration rises. No universal smoothness/FPS
or causal saving claim is made. The short vertical recheck reports zero app
hitches across three iterations. This preserves the accepted scrolling decision;
the older strict below-1 target remains unachieved, not reopened or relabeled.

Incoming project, schemes, catalog and Python cache bytes remain preserved.
Preserve all original G01–G41, A1/A3/A4, A7/G38 deferral, E Linear/final audit,
full physical/accessibility/language/release gates, A2 row mode off and completed
Convex/A5/B/C/D work. The separate notification/translation-error investigation
uses a sibling checkout; no backend or sibling-worktree changes belong here.
No cloud, deployment, migration, paid-model, translation-pack or publication action
was performed for paging. Leave the phone free for that separate investigation.

Next separate task, when requested: measure collection/page opening latency using
the shared content path. Sharing, functional pills, offline translation rights,
Free–Pro/reliability and simulator cleanup retain their separate contracts.

## Prior checkpoint: page-transition discovery and plan, November 2

The owner completed the planning interview and authorized live Sajda/Hadithly
inspection on the available iPhone. Matched controlled gestures and native video
reproduce an iOS returning-page preview that then resets to the header, and an
unloaded previous-page turn that lands on a skeleton. Sajda retains the scrolled
position in the matched immediate-neighbor return. See
[PAGE_TRANSITION_BASELINE.md](PAGE_TRANSITION_BASELINE.md) for timestamps, capture
cadence, source evidence and untested cases. These recordings are not app-FPS proof.

[PAGE_TRANSITION_PLAN.md](PAGE_TRANSITION_PLAN.md) records the owner decisions:
follow Sajda closely, restore recently visited pages during the current reader
session, keep configurable/language-based direction, and keep current text visible
with a quiet cue until an unavailable target is ready. Keep loading presentation
easy to change. Reuse fetched content and deduplicate requests before considering
two-page lookahead. Chosen-language offline translation packs need a separate
rights/revocation-aware contract; existing v1 packs remain blocked.

This is a completed planning/discovery unit, not a product repair. Next is Unit 1
only: recent-page restoration and identical preview/committed landing on both
native apps, with one scroll owner and explicit Continue/Saved/Contents targets
preserved. The following plan units cover content reuse, pending-target handling
and surrounding layout/motion. General opening latency, durable translation packs,
sharing, pill navigation and simulator cleanup keep their separate scopes.
The physical capture driver is local outside the checkout; only its test runner
was installed. No Hadithly reinstall/reset, backend/cloud/model/deployment change
or Android runtime verification occurred. Preserve the incoming iOS files and
Python caches, accepted scrolling, recent Convex reductions and all original gates.

## Prior checkpoint: scrolling accepted and feature audit complete, November 2

The owner tried the restored optimized development build and confirmed:
"Yes, scrolling is good enough now." Close this scrolling round under that
revised product decision. The original strict below-1-ms/s-per-run target was
**not achieved**; the retained matched large-type run is 1.34 ms/s with two
12.50 ms hitches. Do not relabel the missing final strict matrix as passing.
The owner prefers useful next work over marginal tuning or speculative rewrites.

[READER_FEATURE_PRESERVATION_AUDIT.md](READER_FEATURE_PRESERVATION_AUDIT.md)
answers what changed, what remains, caching limits and local saving versus cloud
upload. No core reader capability was removed. The latest capture stays in
memory until quiet or an explicit exit/inactive/background save. Two new tests
reopen on-disk stores and prove guest exit and offline-account queued progress
survive those flushes; four fresh lifecycle/account cases pass. Continuous-scroll
crash-safe checkpointing and guaranteed cloud upload before suspension are not
claimed. Existing 171 safety/ten UI and eight unchanged-Android parity checks
retain their recorded scopes. Original release/accessibility gates stay open.

Retained repairs are 7774dcd, b9d8604 and a6c3035. The resumed CPU diagnostics and
rejected early-axis experiment are recorded in cbd1376. That experiment passed
behavior checks but measured 2.68 ms/s and was removed. The restored development
app is installed and launched on the iPhone, binary
17e3b4fda5021ccaf2dbda5b80a63758d79114f42df3c34fe7dc17da657a94df.
Its production source matches the retained measured implementation; only two
audit tests were added afterward. No further renderer rewrite is justified.

Preserve owner checkpoint 2ad8243, tag reader-smooth-owner-20261102 and the exact
signed app/source archive in SMOOTH_READER_CHECKPOINT.md. It remains available
without resetting app data or the worktree.

The next session is page/volume transitions. Use POST_GOAL_BACKLOG.md's November
2 owner sequence: inspect Sajda on the actual iPhone, capture timestamped motion
and derive the case matrix before repair. Later sessions cover fast opening/
fetching with the Convex cost improvements preserved, screenshot-aware sharing,
functional floating progress pills and simulator consolidation. Those requests
are recorded, not implemented now. AGENTS.md now requires reusing the existing
iPhone 18 Pro/runtime; no simulator was downloaded, created or deleted here.

Preserve the original G01–G41 gates, A1/A3/A4 acceptance, A7/G38 deferral, E actual
Linear/final audit, A2 row mode off, completed Convex/A5/B/C/D work and the later
translation-reliability/Free–Pro contract. Preserve incoming iOS project/scheme/
catalog and prior Python cache bytes. Keep large trace exports serial. Commit
completed logical units without pushing; do not start the next session here.

## Prior checkpoint: bounded reader scrolling goal verified, November 1

The owner started scrolling work after priority-2 verification (`85adf64`),
approved physical profiling/installing the latest app, and then requested
agent-driven scrolling to resolve residual microjitters. The first repair
(`ea04f6e`) batches progress saves and restores full-bleed text behind floating
controls on both apps while preserving measured source/target clearance.

The subsequent root-cause repair reuses decoded iOS account data only when the
owner and freshly fetched durable bytes match exactly. The real repeated-read
case falls from 565.53 to 64.68 ms. All 160 focused safety tests pass, including
cross-instance writes, corruption, account fences, rollback and erasure. The
installed iPhone build passes repeated agent-driven slow drags and faster flicks:
mean scroll hitch ratios are 2.10 and 4.72 ms/s against a 5 ms/s target. The
matched slow baseline was 10.47 ms/s; the second repair reduces that measured
ratio by about 80%. Its CPU non-regression budget passes. See
[SCROLLING_VERIFICATION.md](SCROLLING_VERIFICATION.md) for precise scopes,
limitations, rejected loops and portable evidence. This bounded goal is verified;
no universal zero-hitch, full-app FPS or release-performance claim is made.

Stop before the proposed next goal: page-transition/loading/cache measurement.
Priority-4 development Free/Pro testing and translation reliability remain later
separate goals. Preserve incoming iOS catalog/project/scheme bytes and
scripts/__pycache__, completed Convex reductions, A2 wrapped with row mode off,
A5, B/C/D, all G01-G41, A1/A3/A4 acceptance, A7/G38 deferred with retired dates,
E actual Linear and the original final audit. Commit verified work without
pushing. No backend, schema, migration, paid-model or deployment change occurred.

## Convex usage reduction verified, November 1

The owner expanded the Convex diagnostic into usage reduction, prioritizing free
operation while allowing low cost and a finished app experience with release
dependencies deferred. [CONVEX_COST_VERIFICATION.md](CONVEX_COST_VERIFICATION.md)
records the local repair, live baseline, executable proof and remaining work.
This sequencing exception preserves original-program acceptance. The owner
approved deployment of fe8742c to development festive-cobra-664 and passive
readback. A later separate approval covers ed93a19 development deployment,
seven outline conversions and both native readbacks. Production and paid actions
remain outside scope.

The fixed 96-bucket notification fan-out is replaced with one bounded
indexed cursor scan. Real local before/after cases and 546 backend tests pass;
the empty tick uses 1 rather than 96 token queries. This is not a billed-saving
claim. Development rollout succeeded on October 31 at 19:58 UTC after the
owner approval. Deployed metadata shows the new endpoint and no old bucket
endpoint. Two successful scheduled runs at 20:12 and 20:27 UTC each used one new
token-page query and zero old bucket calls. Notification dispatch reduction is
verified on development. Paired native reader/idle I/O measurement subsequently passed.

The paired reader workload now passes on the Android emulator and an isolated
iOS simulator, with automatic generation off. Controlled Android before/after
runs display identical positions and reduce outline actions from nine to one,
with reader-page actions unchanged at 21. Android entry prefetch now matches the
iOS resume-only policy. Thirty focused Android tests pass. Shared cache hits
differ, so no isolated database-byte saving is claimed. See
[CONVEX_READER_COST_VERIFICATION.md](CONVEX_READER_COST_VERIFICATION.md).
Equal-duration Android idle controls include a scheduled notification tick and
no reader traffic. The matched 112-second iOS idle control also contains one
scheduled notification tick and no reader calls.

Lossless outline storage compression is now implemented and verified locally.
A real isolated Convex backend using the seven existing public cached outlines
measured cold reads falling from 936,670 to 249,505 bytes, 73.36% less. Bukhari
fell from 889,575 to 232,323 bytes. Full public payloads, identity, freshness and
rollback matched exactly; warm reads remained zero bytes. The largest local cold
query took 83 ms versus 35 ms, so the I/O reduction has a decoding cost. All 557
backend tests and type checking pass. Independent standards/spec reviews passed
after fixes for malformed compression, expansion bounds and document-size limits.
See [CONVEX_OUTLINE_STORAGE_VERIFICATION.md](CONVEX_OUTLINE_STORAGE_VERIFICATION.md).
The owner separately approved ed93a19 development deployment and the seven-row
conversion. Deployment succeeded around 09:19 UTC November 1; all seven conversions
and exact-response/freshness/idempotence checks passed by 09:20:47 UTC. Live cold
read bytes match the local packed results and warm repeats remain zero. Stored
outline size falls 73.39%. Both native ten-page journeys and live contents jumps
pass with generation off. The iOS contents test reused its existing settled-tap
helper after an initial direct-tap failure; no product change was needed.
[CONVEX_USAGE_REDUCTION_AUDIT.md](CONVEX_USAGE_REDUCTION_AUDIT.md) maps the requested
cost continuation to its evidence. This continuation is verified; no live bill
reduction or free-plan reader capacity is claimed. Do not restart completed
notification, prefetch, local outline or development rollout work.

All G01-G41, A1/A3/A4 acceptance, A7's deferral, E Linear and the final audit remain
open. Preserve A2/A5 and B/C/D local completion and incoming work. The current
`NEXT_SESSION_PROMPT.md` controls continuation; earlier next tasks are historical.
Commit finished scoped work without pushing. The original app program remains
open; this cost continuation does not close its external or acceptance gates.

Last updated: 2026-11-01. Phases 0 through 5 are complete. Phase 6 code is
implemented; its production dashboard gate is open. Sessions D0, G0, M0, D1,
D2, F1, F2, F3, R1, R2, and R4 are complete. R3 passed its
simulator/emulator and unit gates; its physical-device gate is open. R4's
named Terra high review passed. D3A's operational Apple and
RevenueCat work is complete, while its legal, compliance, and iOS sandbox
handoffs remain open. D3G is
explicitly deferred by the owner until a Play Console developer account is
available. Full D3 cannot pass until both release subgates pass, but neither
D3 subgate blocks F1 or most product-work branches.
D2's social sign-in runs through Clerk hosted
auth, and the username contract is now: optional, auto-generated from the
email local part at password sign-up, editable in Settings. The Android FCM
device-push re-test deferred from D1 folds into D4's physical-device matrix.

Current next gate: the still-open R3 physical-device matrix. W1 and W2 code is
implemented, but their full widget device gates remain open. E2 passed its
development security, private cloud, and native processing gates on the independent
F1 evidence branch at the owner's direction. E1's remaining device gate stays
open. R5 is complete;
R6's owner decisions and implementation are recorded below. Its former
proposal wording is historical. E3 passed its development gate on 2026-10-11;
see `docs/E3_VERIFICATION.md`, `docs/E3_REVIEW.md`, and `docs/OPEN_GATES.md`.
E4 passed its development gate on 2026-10-11 under the owner's deployment approval.
See `docs/E4_VERIFICATION.md`.
Q1 implementation, local race/property gate, development deployment/migrations,
live backend quotas and physical Apple attestation/assertion pass on 2026-10-12.
Authenticated Android and physical iPhone Clerk-to-generation checks remain open;
Play Integrity is explicitly deferred with Play Console. See `docs/Q1_VERIFICATION.md`.
E2's deployed security and both authenticated native paths were refreshed and pass.
The owner's iPhone language-switch defect was reproduced and repaired; see
`docs/LANGUAGE_SWITCH_VERIFICATION.md`. Q2 implementation, local lifecycle tests,
approved Apple regional pricing and development rollout are complete. Its full
two-store sandbox gate remains open: Play Console is unavailable and real store
lifecycle receipts are still required. See `docs/Q2_VERIFICATION.md` and
`docs/Q2_PRICING.md`. L1 has not started.
LA1 passed its development acceptance gate on October 13 under the owner's
explicit dependency exception. H3/O2/W2/Q2 and release/device gates remain open.
See `docs/LA1_VERIFICATION.md`. LA2 implementation and approved development provider
proof are recorded in `docs/LA2_VERIFICATION.md`; its remaining device, account,
store and production gates are open. LA3 implementation and approved live support,
authenticated email, published status, isolated recovery and Google budget proof
are recorded in `docs/LA3_VERIFICATION.md`. Production backups/RPO/RTO/deletion
replay, provider invoice/contract readbacks and release rollout remain open.
LA4 received a pre-launch defer record on October 14. Its post-launch
acceptance gate remains open; no reader code or implementation sessions were
authorized. See `docs/LA4_DECISION.md` and `docs/LA4_VERIFICATION.md`.
Stop before L1.
Do not
start D4 until the D3A release handoffs and D3G pass. Keep store, sandbox, and
submission work on the release track while the feature track builds the
product.

## A7 owner deferral, October 31

The owner deferred the reader study because cross-platform participants are not
available during the proposed period. See `A7_STUDY_DEFERRAL.md`. A7-R1's proposed
November/December dates are retired, with no replacement schedule. Do not recruit,
contact, observe, collect or keep requesting study setup choices while deferred.
The packet remains historical local preparation; its pending approval request is
superseded by the owner's deferral. No observation clock started or study record
was created. A7/G38 stays open and deferred, not passed.

All G01-G41, A1/A3/A4 acceptance, E actual Linear and the independent final audit
remain open with their existing evidence scopes. A5, A2 wrapped with row mode off,
B/C/D local completion and incoming work remain intact. No next implementation
unit was selected by this answer. `NEXT_SESSION_PROMPT.md` records the stop and
reopening conditions. Commit this local decision without pushing. Older requests
for study approval or calendar preparation below are historical.

## A7 observation-readiness packet, October 31

The bounded local packet is prepared in `A7_OBSERVATION_READINESS.md`, audited in
`A7_READINESS_AUDIT.md`. It proposes Alim as facilitator, six to eight adult
English readers across both apps, exact invitation/consent drafts, private storage
and a November 9–30 calendar with December 7 note deletion. All dates and roles
are proposals. Qualified consent review, actual contact/withdrawal route,
content/rights, artifact/phone/install approval, storage/deletion feasibility and
current collection-off readbacks remain missing. No contact, consent, observation,
account action, installation, storage setup or analytics activation occurred.

All G01-G41 retain original evidence dates/scopes, receipts, dependencies and
next actions. No gate passed; A7 remains unchecked. A5 fixes and incoming bytes
are preserved, A2 stays wrapped with row mode off, and B/C/D keep local completion.
E's actual Linear hub and the independent final original-program audit remain
pending before `POST_GOAL_BACKLOG.md`. Stop after the verified local commit without
pushing. `NEXT_SESSION_PROMPT.md` now stops at the owner design/choice decision,
then prerequisite preparation and a separate exact action approval before contact
or collection. GPT-only, no Relay. Older next-packet sentences are historical.

## A7 local planning checkpoint, October 31

The bounded A7 local planning unit is complete in `A7_MEASUREMENT_PLAN.md` and
`A7_READER_SESSION_PROTOCOL.md`. Fourteen measures define populations, numerators,
denominators, windows, sources, coverage limits and required real readbacks.
The draft protocol provides consent, facilitator/task/diary/withdrawal/deletion
records, participant requirements, a 21-day observation schedule and day-28 note
removal. No contact, consent, session, observation, account or analytics activation
occurred. A7's original checkbox remains open. Plans and controlled fixtures do
not establish retention, paying customers or conversion.

`A7_GATE_CARRY_FORWARD.md` explicitly retains all G01-G41 with original evidence
dates/scopes, missing receipts, owner dependencies and next actions. Only G38 adds
new local planning evidence, never acceptance. A5 ownership/landing, large-text
viewport, translation-size, Settings direction and reader/Saved/return source
bytes are preserved, as are incoming catalog/project work, opaque data, RTL and
fifteen-locale bindings. A2 remains wrapped with row mode off; B/C/D retain local
completion. See `A7_REQUIREMENT_AUDIT.md` for fresh local preservation checks and
historical artifact readbacks, not newly executed native or external tests.

Next is one A7 consented-observation readiness packet using the exact prompt in
`NEXT_SESSION_PROMPT.md`. Prepare concrete audience/invitation, facilitator,
content/build/device, collection-off verification, private storage, deletion dates
and calendar before requesting action-time approval for contact/observation.
Actual observation, new collection, all external gates, E's actual Linear hub and
the independent final original-program audit remain pending. Keep GPT-only and no
Relay. Follow `PRODUCT_PROGRAM.md` before `POST_GOAL_BACKLOG.md`. Stop after the
verified local planning commit without pushing; no A2 storage, release operations,
E setup or later redesign is authorized. Older next-task sentences are historical.

## A6 local readiness audit, October 31

A6 is complete for its original execute-or-explicitly-retain criterion. The local
inventory in `A6_GATE_MATRIX.md` maps 41 retained-open gate groups to evidence dates,
missing receipts/readbacks, owner dependencies and next exact actions. All 74
baseline program/dashboard/open-gate entries are mapped. No external gate passed.
`A6_REQUIREMENT_AUDIT.md` records scoped checks and the historical-artifact boundary.

A5 engineering and its native source bytes remain intact; A4 keeps finite local
closure with exact-copy/full accessibility acceptance open. Incoming catalog and
four project/scheme files remain byte-identical and unstaged. A2 stays wrapped with
row mode off; B/C/D retain local completion. No account, cloud, credential, model,
deployment, migration, publication, message, physical-device or push action occurred.

The next exact original-program goal in `NEXT_SESSION_PROMPT.md` is a bounded A7
local measurement/consented-session plan. Actual observation and all 41 gates stay
open, including A1/A3 content/semantics, A4 acceptance, authenticated/physical/store/
purchase/disclosure/production/backup/integration, actual annual totals, LA4 and the
Android phone incident. E's actual Linear hub and the final full-objective audit
remain pending before `POST_GOAL_BACKLOG.md`. Stop at this verified local A6 commit
without pushing. Earlier next-task text below is historical and cannot restart A5/A6.

## Owner continuation order, October 31

The owner expanded the bounded A5 follow-up into finishing A5. Its original
engineering criterion is now complete: the confirmed Contents page-ownership race,
large-text reader-control overlap/clipping, ineffective translation type size and
iOS Settings mirroring after RTL → LTR are repaired. Controlled native reading,
Saved/Undo/note/folder/return, direction, state and callback evidence is audited in
`A5_REQUIREMENT_AUDIT.md`, with exact per-case outcomes and rejected attempts.
Native render review caught the mirrored Settings ink that semantic checks missed;
only that hidden List is recreated, keeping its navigation owner stable.

This closes A5's engineering checkbox, not actual live/authenticated/physical,
exact-copy/native accessibility or release acceptance. `NEXT_SESSION_PROMPT.md`
gives the next exact goal: one A6 local readiness/gate audit. Stop after the A5
verified commit without pushing; do not start A6 in this goal.

A4's finite local checklist remains complete in `A4_REQUIREMENT_AUDIT.md`; exact-copy
native-speaker review and full accessibility/authenticated/physical acceptance stay
open. A2 stays wrapped with row mode off; retain B/C/D's local completion and every
existing external gate. Continue `PRODUCT_PROGRAM.md`, including unfinished
A1/A3/A4 acceptance, A6–A7/readiness, E and the final full-objective audit, before
`POST_GOAL_BACKLOG.md`. The font-size and Settings reports overlapped the original
A5 requirement; no A2 storage, later backlog redesign or unrelated pilot was started.

## A4 local closure, October 31

Offline notices, Settings/evidence wrappers, runtime actions, auth interpolation,
folder/clipboard boundaries, root Settings, reader chrome and authenticity templates
have before/after evidence. Both apps pass the changed presentations in all fifteen
UI locales, with focused ar/ur/ru/bn large text and synthetic state/callback checks.
The all-XML/resource, fallback, placeholder, plural and exact incoming-work checks
pass. `A4_REQUIREMENT_AUDIT.md` separates these local results from native-language,
full accessibility and external acceptance. No real account action was invoked.
The original checklist and historical gates below remain intact.

## A4 runtime wrappers, October 31

Historical unit handoff; superseded by the A4 local closure above.

Settings/evidence diagnostic wrappers and fixed conditional labels pass controlled
fifteen-locale matrices and focused large text on both native apps. Known guidance
uses explicit drafts; unknown diagnostics use bounded localized retry copy. See
`A4_RUNTIME_LOCALIZATION.md` and `verification/a4-localization/runtime-notices.json`.
The finite final local paths are auth email-code interpolation, Today/reader actions,
Saved folder fallback and clipboard attribution. Close those, audit A4 and stop before
A5. Exact-copy native review, full accessibility and every previous external gate stay
open. A2 stays wrapped and B/C/D retain local completion.

## A4 offline notices, October 31

Historical unit handoff; superseded by the A4 local closure above.

The bounded offline unit passes controlled rendering of thirty notices/states in all
fifteen UI locales on both native apps, plus ar/ur/ru/bn large text, opaque-name/callback
safeguards and synthetic offline-store checks. See `A4_RUNTIME_LOCALIZATION.md` and
`verification/a4-localization/offline-notices.json`. No real cache, pack or account
operation was invoked. Draft language approval and full A4 acceptance remain open.
Continue the finite `A4_REMAINING_CHECKLIST.md` through Settings/evidence wrappers and
remaining runtime bindings, then audit A4 and stop before A5. A2's wrap-up, B/C/D local
completion and every existing open gate remain intact.

## A4 Settings profile notices, October 31

Both native profile-notice renderers now use the selected UI locale. Five new
fifteen-locale drafts cover name success/failure, username validation/success and
unavailability. Android no longer displays a raw Clerk name-save diagnostic.
Known username conflict codes select unavailability; unknown failures reuse the
localized auth retry draft. Controlled fixtures, focused RTL/large text, synthetic
SDK-code checks and exact incoming-work preservation are recorded in
`A4_RUNTIME_LOCALIZATION.md` and `verification/a4-localization/profile-notices.json`.
Native-speaker review, full A4 and every external gate remain open. A2 stays
wrapped and B/C/D retain local completion. Next is a bounded A4 offline-storage
notice unit, then the remaining original `PRODUCT_PROGRAM.md` before the later
backlog. Stop after committing this profile-notice session without pushing.

## Workflow checkpoint, October 31

The owner explicitly deferred Saved completion and the newly reported product
fixes while settling the agent workflow. The current unit is workflow research,
local configuration cleanup and project procedures. See `AGENT_WORKFLOW.md`,
`AGENT_SETUP_AUDIT.md` and `AGENT_WORKFLOW_VIDEO_RESEARCH.md` for the outcome.
The Saved handoff below remains intact, including its staged/unstaged work and
pending native reruns. No product, device, content, native-review, cloud, store
or release gate is closed. The owner continuation order above supersedes that pause;
retain the complete B/C/D/A4–A7/E program and LA4 deferral.

## A4 Saved completion, October 31

The bounded Saved localization unit passes its final fifteen-locale matrices on
both apps, including both folder-empty keys. Latest evidence is three iOS and six
guarded-emulator cases, plus fifteen script checks. Capture review caught an iOS
partial-visibility assertion; its rerun now requires the entire guidance frame
inside the scroll viewport. The aggregate, preservation report and selected
captures are refreshed in `A4_RUNTIME_LOCALIZATION.md` and
`verification/a4-localization/saved-filters.json`. All seventeen copy keys remain
drafts with native-speaker review pending. Incoming catalog formatting/extraction
and project/scheme work remain separate. A4 and every existing external gate stay
open. Next: A4 Settings profile name/username notices, including Android's raw
provider-error fallback. Use the exact bounded task in `NEXT_SESSION_PROMPT.md`.
Stop after this Saved session; retain the original program before the later backlog.

## A4 Saved handoff, October 31, historical

B's available-source research, C's local native refinements and D's local website
redesign are committed. A4 remains active. The current Saved localization and
large-text repair is uncommitted, with a partial scoped catalog patch staged.
The final two folder-empty keys and fixture branches still need native reruns;
the Saved aggregate and selected large-text captures need refreshing. Read
`NEXT_SESSION_PROMPT.md` and the latest section of `A4_RUNTIME_LOCALIZATION.md`.
This handoff does not close the Saved unit, A4, native-review or content/device/
store/release gates. A5–A7 and the actual E Linear hub remain open.

## A4 evidence-intake checkpoint, October 30

Seven existing English-clone intake entries now have scoped fifteen-locale drafts;
Android evidence suggestion/source aliases reuse indexed translations. Both apps
pass waiting, failed and checks-complete presentation plus local Retry in all
fifteen locales. No withdrawal, evidence upload or publication is performed. See
`A4_RUNTIME_LOCALIZATION.md` and `verification/a4-localization/intake.json`.
Native review remains pending. The structural audit has 126 English-identical
Android candidates, including confirmed active Saved filters, preview retry and
removal text. Repair those and remaining error wrappers next, then A5–A7/E.
Incoming project/catalog work and content/device/store/release gates stay separate.

## A4 auth-error and greeting checkpoint, October 30

Auth failures now select fixed interface messages from installed Clerk error codes
or known client states. Unknown responses use a localized retry message; account /
verification flow branches remain unchanged. Android Today reuses indexed greeting
drafts, preserving the selected display name. Two iOS, two Android unit and one emulator UI case pass, including all fifteen
locales. See `A4_RUNTIME_LOCALIZATION.md` for scope and remaining gates.
No authentication request, environment/configuration or account action is used.
Continue other Settings/evidence error wrappers, confirmed evidence-intake English
clones and remaining runtime review, then
A5–A7/E. Native-review, live auth, physical/store/content/release gates remain open.

## A4 evidence/search checkpoint, October 29

Evidence item states now use fixed localized labels, with an unavailable fallback
for unknown states and verbatim filenames/URLs. Search scope/count labels pass all
fifteen locales while keeping references, snippets and navigation targets intact.
Two indexed English-only evidence drafts are repaired by hash/locale guard; native
review remains pending. Percentage boundaries retain truncation. See
`A4_RUNTIME_LOCALIZATION.md` for exact native evidence and remaining bindings.
An unscoped Android run also included a newly connected phone; its prior local
state is unknown and no device gate passed. Read `ANDROID_UI_TARGET_INCIDENT.md`.
Use the guarded emulator runner. Continue greeting/error and remaining runtime
review, then A5–A7/E. Content, native-review, physical/store/release gates stay open.

## A4 deletion-disclosure checkpoint, October 29

Deletion disclosures and separate App Store / Play Store subscription warnings
now have scoped fifteen-locale drafts. Both native presentations pass all fifteen
locales plus Arabic/Russian/Bengali large-text checks, with cancellation invoking
no deletion callback. Android's actual system font-scale check passes and restores
the emulator setting. Latest evidence: two iOS, one Android unit and three Android
UI cases. See `A4_RUNTIME_LOCALIZATION.md`. English source constants, session guards
and incoming work remain preserved. Native/policy review, authenticated deletion,
physical/device/release and full A4 gates stay open. Continue evidence/search and
other dynamic/error copy, then A5–A7/E. No account was deleted.

## A4 page-control checkpoint, October 29

Native page controls now resolve scoped fifteen-locale drafts, with page numbers
from typed destinations and source volume titles preserved. Android placement and
chevrons follow the reading policy independently of UI language. Both platforms
pass thirty locale/direction combinations; iOS production progress passes all
fifteen locales. Latest evidence is seven iOS and six Android cases, including
fallback, Arabic-only titles, focus and navigation safeguards. See
`A4_RUNTIME_LOCALIZATION.md`. Next repair the confirmed English account-deletion
and separate store-subscription warnings, then evidence/search/dynamic copy and
A5–A7/E. Native review, full accessibility, device and release gates stay open.

## A4 count and backend-notification checkpoint, October 29

Both native count paths now render fifteen-locale drafts, including Arabic and
Russian plural categories. iOS accessibility announces the correct singular.
Three latest iOS and four Android cases pass, including 240 compiled iOS count
comparisons and 32 Android Arabic/Russian boundary comparisons. The audit accepts
only exact recorded Arabic implicit-count forms; with drafts allowed it reports
zero structural failures. Native review and full A4 remain open. Backend
notification review required no code change; 35 local tests pass without delivery.
See `A4_RUNTIME_LOCALIZATION.md`. Next inspect dynamic templates, page-control
labels and error copy, then A5–A7/E. Incoming bytes remain preserved.

## A4 widget and notification checkpoint, October 29

Daily and Continue widget interface copy now has shared fifteen-locale drafts,
including the corrected Kazakh offline label. Source references remain verbatim.
Actual Android RemoteViews checks cover all fifteen locales at a medium size,
including visible excerpts, untruncated status metadata and locale alignment.
A real iOS English gallery install/open also passes: fifteen iOS, eleven Android
unit and two Android instrumentation cases. See `A4_RUNTIME_LOCALIZATION.md`.
Compact/large, locked, physical-device, native-copy review and full widget gates
remain open. Next continue dynamic/count/plural and backend notification copy,
then A5–A7/E. No provider, paid call, deployment or notification delivery was used.

## A4 native timestamp checkpoint, October 28

Saved relative timestamps now use native UI-locale formatting on both apps, with
unchanged stored data and sorting. Fifteen-locale UI and eighteen-sample boundary
matrices pass after correcting iOS relative-week components: 34 iOS and five
Android latest cases. See `A4_RUNTIME_LOCALIZATION.md`.
Next repair widget copy parity, the Kazakh offline wording, gallery metadata and
notification fallback/channel labels; continue dynamic/count/plural review. Full
A4/native review, device/auth/content and remaining A4–A7/E/release gates stay open.
No provider, deployment, account or paid generation action was used.

## A4 auth and Saved copy checkpoint, October 28

All seven auth preview states and the linked sentence now pass fifteen-locale
checks on both apps. Saved private states and actions are localized, and Help
labels render without activating their links. The Arabic/Urdu Share Hadithly
mislabels are repaired through an explicit locale/hash guard. Four iOS and six
Android latest cases pass. See `A4_RUNTIME_LOCALIZATION.md`.
The known lexical missing-key list is clear, not full runtime localization proof.
Next fix English-only Saved relative timestamps, classify dynamic/direct strings,
and inspect widget/notification copy. Native review, full accessibility, real auth,
A1/A3, release and remaining A4–A7/E gates stay open. Other incoming bytes remain
preserved. No auth submit, paid call, deployment or publication was used.

## A4 reader settings checkpoint, October 28

Both native reader-settings captions now acknowledge possible AI errors and show
source details conditionally. Prepared type previews follow the selected language;
theme/type labels and size formatting are localized. Fifteen-locale appearance
and preview/disclosure checks pass on both apps, with four iOS and five Android
latest cases including existing control safeguards. See `A4_RUNTIME_LOCALIZATION.md`.
Native-copy review, full A4 runtime/accessibility coverage, A1/A3 content and all
release gates stay open. Continue auth and Saved/Reader accessibility copy, then
the remaining A4–A7/E work. Incoming project/catalog bytes remain preserved.

## A4 privacy copy checkpoint, October 28

Privacy disclosures and policy links now resolve localized resources on both
apps. All fifteen locales pass with consent states unchanged. Two earlier
incoming analytics/export drafts are committed explicitly by key; other incoming
bytes are preserved. See `A4_RUNTIME_LOCALIZATION.md`. Native-copy review,
authenticated export/deletion, published-policy, device and release gates remain
open. Continue the reader-settings caption on both platforms that still claims
unconditional AI grounding, then appearance/auth/accessibility and the remaining
A4–A7/E work. No telemetry configuration, account, paid call or publication changed.

## A4 Contents and Undo checkpoint, October 28

Contents guidance and inline validation now resolve localized keys on both apps.
iOS Undo notices preserve localized templates and verbatim folder names. Forty-two
missing catalog keys and Android aliases now have scoped fifteen-locale drafts;
five iOS and four Android native cases pass, with all fifteen locales covered in
the changed Contents and iOS Undo paths. See `A4_RUNTIME_LOCALIZATION.md`.
The new classified source inventory retains further auth/accessibility/settings
and dynamic-string gaps. A4, native review, physical devices and A5–A7/E remain
open. The live Contents Go-tap follow-up remains separate from fixture dismissal
checks. Incoming project/catalog bytes remain preserved.

## A4 shared copy checkpoint, October 28

Today-empty and Library-progress runtime checks pass in all fifteen locales on
both apps. Reading progress is localized, Android reuses indexed iOS drafts for
82 shared keys, numeric formatter arguments retain their types, and Indonesian
resources now use the working Android qualifier. See `A4_RUNTIME_LOCALIZATION.md`.
Native review, full runtime coverage and the six Arabic zero/dual formatter
findings remain open. Continue the actual Contents guidance, Saved undo messages,
missing action/folder labels and accessibility copy before A5–A7/E. Preserve the
incoming project/catalog edits; nothing was deployed or published.

## A4 runtime copy checkpoint, October 27

A4 is active after B/C/D local commits. The actual Today empty-state title and
full collection guidance now have fifteen-locale drafts on both apps; Arabic,
Russian, Kazakh and English render checks pass after reproducing the missing-key
failure. Placeholder multiplicity checks now catch dropped/duplicated arguments
and inspect plural units. Six Arabic zero/dual forms remain explicit review
findings, and the old hardcoded scan still needs candidate classification.
See `A4_RUNTIME_LOCALIZATION.md`. Full runtime coverage, native review and A4–A7/E
remain open. Incoming project/catalog work remains preserved.

## D local website checkpoint, October 27

The supplied redesign is implemented across the static website. Actual native
screens replace illustrative concept text; all seven pages pass 28 Chrome
route/viewport checks, keyboard/consent/reduced-motion and 200% text-size checks.
Support/status regression checks pass with external test doubles. Legal bodies,
behavior scripts and routing/configuration remain preserved. See
`D_WEBSITE_REDESIGN.md`. Nothing is published; LA4, content/asset rights, Android
asset links, accounts, stores and other release gates remain open.

This checkpoint wraps D's local implementation. Resume A4–A7.
Retain the live Contents Go-tap attempt as an A5 follow-up; keyboard submission
passed. Preserve the incoming project/scheme and catalog changes.

## C local refinements checkpoint, October 27

C1–C8 now have local native implementation and verification records in
`C_NATIVE_REFINEMENTS.md`. C2 centers states without cards, keeps quota failures
inline and respects reduced motion. C3 retains thin focus progress and text
position. C7 uses native glass page controls with existing fallbacks; native
paging/control checks pass. Continue D's local website redesign next, then A4–A7.
Physical devices, older-OS runtime, full assistive-technology traversal, auth,
content, native-copy approval, annual billing total and store/release gates remain
open. The incoming project/catalog work remains preserved.

## C1 paywall checkpoint, October 27

The native artwork, simplified heading, two plan choices and floating badges now
pass local light/dark and large RTL checks. Quota context and free reading remain
clear. Seven Android quota-message locale mixups are repaired using existing iOS
drafts. See `C_NATIVE_REFINEMENTS.md`. This remains the approved monthly-equivalent
prototype; actual annual total and store receipts stay open. Continue C2/C3/C7,
then D before A4–A7. Incoming project/catalog edits remain preserved.

## C glass and auth checkpoint, October 27

C4's native glass fusion is reproduced and repaired without changing control
sizes. C8 uses the official Google asset and explains the existing browser handoff
in scoped fifteen-locale drafts. Native entry, cancellation, recovery and keyboard
checks pass on both platforms; external OAuth/account acceptance remains separate.
See `C_NATIVE_REFINEMENTS.md`. Only the new hint entry is added to the catalog;
incoming catalog and project edits remain preserved. Continue C1 and C2/C3/C7
verification before D, then A4–A7. No release or external-service gate closes here.

## C Daily and Contents checkpoint, October 27

C5 and C6 now pass their local native checks. Daily appearance is independent of
the reader theme on both apps. Contents uses numbered source names, removes iOS's
extra start row and preserves volume/chapter/jump navigation. Independent review
found source-number and Arabic generic-title cases; both are repaired with native
coverage. See `C_NATIVE_REFINEMENTS.md` for captures, reruns and limits.
Continue C4/C8 and the remaining C checks before D. Existing content, auth,
physical-device, purchase, annual-total prototype and release gates remain open.
The incoming Xcode/catalog edits remain preserved and excluded from this unit.

## B research checkpoint, October 27

B's available-source pass is complete. All 34 named videos have complete available
English caption reviews and inspected selected actual frames, with timestamped
findings and apply/reject decisions. The 26 resource links retain 7 reviewed,
12 partial and 7 blocked statuses. Missing/paywalled material was not counted as
read. See `product-program/research-decisions.md` and the updated manifest.
Raw captions and frames are archived locally outside git. No Pi provider session,
paid inference, tracking, cloud change or publication was used.

The synthesis prioritizes useful reading, clear translation states, native control
continuity and honest website examples. It establishes no retention uplift or
release readiness. Independent GPT-family review found collector rerun issues;
the repairs and final coverage checks are recorded with the research evidence.
Continue C1–C8, then D, before A4–A7. Preserve the incoming Xcode/catalog edits
and the monthly-equivalent-only paywall prototype's annual-total release gate.

## Owner priority and fresh-session handoff, October 26

The owner now requests B research, then C native refinements, then D website
redesign, **before resuming A4–A7 and the remaining readiness work**. This overrides
the older gaps-first order below. A2's agreed normal-use development scope is
complete. A3 backend snapshot `73a520e` is now deployed to development
`festive-cobra-664`; the live inventory has no published comparison candidates.
No A3 model call was made and approved model spend remains $0 of $0.10.
Retain A1/A3 content and release gates without blocking B on them.

Read `docs/NEXT_SESSION_GOAL.md` for the continuation prompt and current worktree
limits. Work quickly on normal reading, saving and return journeys. Keep large
library/storage redesign deferred. The next session starts with B, not A2 or A4.

## A2 scope reset, October 25

October 26 result: A2's agreed normal-use development synchronization gate passed.
The owner approved the rollout and isolated writes. Snapshot `e657024` is deployed
to development, and real native SDK/coordinator readbacks prove both directions,
Undo, progress, sign-out and account isolation. Android's live sign-in exposed and
repaired integral-number preference decoding. See `docs/A2_WRAP_UP.md` for exact
phase evidence and the separate iOS direct-SDK auth limitation. A3 is next.

The owner explicitly asked to finish A2 promptly and stop spending time on
extreme folder/library sizes. This instruction supersedes the cutover work listed
as "next" in the historical checkpoints below and their linked design records.

Keep the existing production sync integration and shared Saved presentation.
Defer the unfinished row-store runtime/UI cutover, point-admission expansion and
501-/2,001-item performance work. Production row mode stays off. Preserve the
completed components without expanding or activating them during this wrap-up.

The focused normal-use checks now pass on both platforms, including bookmarks,
favorites, notes, a folder, Undo, reading position, offline restart, account
switching and native Saved interactions. Normal-use implementation is wrapped;
see `docs/A2_WRAP_UP.md`. The approved authenticated iOS-to-Android and Android-to-iOS
development checks are now executed and pass within the scope recorded there.
Controlled transports are not live cross-device proof. Fix reproduced normal-use
failures only; do not start another storage redesign.

Keep the remaining release/auth acceptance checks separate from A2's completed
development synchronization check.
Large-library scale and injected recoverable iOS disk-save failure are deferred
follow-ups, not new A2 implementation prerequisites. Existing account-deletion,
physical-device, content and release gates remain recorded on their own tracks.
After this bounded wrap-up, prioritize A3 grounding/source quality and the
user-facing reader/localization defects in `docs/PRODUCT_PROGRAM.md`.

## A3 reference integration, October 26

Authorized comparison retrieval is implemented locally for free, Pro and service
generation. Exact language/text/citation context binds publication and new cache
identity; legacy cache identities stay valid. Expiry and attribution reach first
reading and existing native watchers. Guessed cross-provider URLs are removed.
545 backend checks and two expiry/revocation cases per platform pass. See
`docs/A3_GROUNDING_VERIFICATION.md`. The owner approved and the development
rollout is complete. Live inventory found 53 translations, no non-AI defaults and
no published evidence revisions. No model call was justified or made. Provider
and semantic readback remain open pending eligible authorized content.

## A3 translation trust repair, October 25

The code trace confirms ordinary free and Pro generation uses the same provider
path without external search. Android's unconditional grounding claim and inert
source rows are repaired locally to match iOS's disclosure and working links.
Existing iOS copy is reused as fifteen-locale Android drafts, with native review
still pending. A shared exact-text meaning-reversal check now covers ordinary
reader/cache/publication reads and rejects the same bad output before publication
or allowance consumption. First-reading-only suitability exclusions stay scoped.
See `docs/A3_GROUNDING_VERIFICATION.md` for evidence and remaining work.

This is the first bounded A3 repair, not completed grounding. No provider call,
new source permission, backend deployment or live-content change was performed.
A2's approved development sync gate is now passed; its release/auth limits remain
separate. Continue
with exact, authorized reference retrieval and source relevance before making any
claim that ordinary generation is externally grounded.

## A2 coherent publication checkpoint, October 24

Both native stores now atomically publish actual private/view pointers, row mode,
covered queue pruning and retirement references, with final completion/current-cut
guards and coherent published exact/page reads. Restart, stale replies and late
rollback retain the prior pair and accepted originals. Full local suites pass 143
iOS, 134 Android connected and 212 Android units; the independent source review has
no actionable finding. See `docs/LIBRARY_SAVED_PUBLICATION_VERIFICATION.md`.
Only component tests invoke publication. Ordinary point admission, runtime/binding
orchestration and both Saved/Reader UI switches remain next; production still uses
the existing display path. A2 and scale/device/deployment/iOS save-failure/A1 gates
remain open.

## A2 private-source build checkpoint, October 24

Both native stores now compile an actual prepared private generation plus a bound
Saved edit cut into resumable indexed drafts. Appended delete/Undo and point edits
catch up after partial compilation and reopen; stale account revisions and changed
non-prefix inputs reject. A 2,001-item source yields the expected 2,002 final rows
without publishing. Full local checks pass 140 iOS, 129 Android connected and 212
Android unit tests. See `docs/LIBRARY_SAVED_BUILD_VERIFICATION.md`. Final captured
transport completion, atomic private/view/mode/queue publication, runtime scheduling
and both UI switches remain next. Queue replay/bulk latency, device/deployment/
scale/iOS save-failure and A1 gates stay open. Production row mode remains off.

## A2 draft integrity and discard checkpoint, October 24

Both native stores now persist/resume a serial-bound integrity audit of a compiled
Saved snapshot and discard abandoned drafts in bounded transactions. Missing,
extra, misdirected or changed rows/indexes reject; retiring drafts cannot read as
empty. The 2,001-item audit, reopen and rollback cases pass with 137 iOS, 126 Android
connected and 212 Android unit tests. See
`docs/LIBRARY_SAVED_VIEW_INTEGRITY_VERIFICATION.md`. This verifies compiled-input
integrity, not latest private/queue coverage. Persisted source build/catch-up, final
transport check, atomic publication and both UI switches remain next. Row mode is
still off; A2, deployment/device/scale/iOS save-failure and A1 gates remain open.

## A2 indexed draft-view checkpoint, October 24

Both native stores now materialize private Saved draft rows and filter/folder/route
indexes, with exact target reads, serial-bound pages and normalized folder lookup.
The compiler, 2,001-row query/reopen/offscreen/export/erase cases and lifecycle
rollback checks pass with 134 iOS, 123 Android connected and 212 Android unit tests.
See `docs/LIBRARY_SAVED_VIEW_DRAFT_VERIFICATION.md`. Review-discovered normalization,
alias ordering, serial reuse/bounds and Android scalar coercion defects are repaired.
This is a draft component. It does not certify complete views, publish an active
presentation or enable row mode. Complete build/catch-up/retirement, atomic
private/view/mode/queue publication, both native UI switches and independent
hydration remain next. Existing scale, hosted/device/deployment, recoverable iOS
save failure and A1 gates stay open. A2 is not complete.

## A2 Saved observation checkpoint, October 23

All four private Saved consumers now require an explicit owner-bound observation
selected by the native store in the same account transaction/context. Receipt and
pending settlement, both cache paths and existing projection callers are migrated.
Forced row-mode cases reject high old joined revisions when active private data is
absent or lower. Installed Android v5 and the genuine captured older SwiftData
schema retain their data through mode migration. Local suites pass 129 iOS,
118 Android connected and 212 Android unit tests; the independent recheck accepts
this component. See `docs/LIBRARY_SAVED_OBSERVATION_VERIFICATION.md`.
Production mode remains legacy until effective indexed presentation, bounded refresh
publication and both native Saved/Reader UI switches are ready. Those are next;
scale, hosted/device/deployment, recoverable iOS save failure and A1 dependencies
stay open. This does not complete A2 or move the program to A3.

## A2 account transaction checkpoint, October 23

The matching iOS prerequisite now uses one fresh synchronous context/save for
account state, outcome ACK/retention and export clocks. A public test reproduced
missing account-only export invalidation. Both native exporters now recapture a
changed local snapshot at most three times and discard superseded partials.
Local checks pass 126 iOS, 114 Android connected and 212 Android unit tests;
the independent source recheck accepted this unit. See
`docs/LIBRARY_ACCOUNT_TRANSACTIONS_VERIFICATION.md`. Actual recoverable iOS
save failure remains open after a Core Data trigger-abort experiment terminated
the test host. The private observation/effective presentation/production UI cutover,
scale, installed/SDK/cross-device/device and A2 deployment gates remain open.
The owner requested A2 completion as quickly as possible; continue the already
selected cutover directly, without another design competition or later-phase work.

## A2 local-state checkpoint, October 22

Android guest and per-owner account state now share the Saved/outcome SQLite
transaction boundary. Actual cloned-store probes reproduced sixteen accepted writes
retaining only one; both now retain all sixteen. Staged v5 import, exact originals,
claim/ACK rollback, scoped deletion, orphan export and prior v1-v4 data preservation
pass locally. See `docs/LIBRARY_LOCAL_STORE_VERIFICATION.md` and its accepted
independent recheck. Android has 114 store/facade passes and one separate installed
widget fixture skip; iOS has 120 no-change parity passes. Production Saved reads
and all four private observation consumers still use the legacy joined snapshot.
Their coherent cutover, effective presentation indexes, full scale, installed/SDK/
cross-device/device, recoverable iOS save failure and deployment remain open.
No A2 deployment was performed. The full PRODUCT_PROGRAM and A1 dependencies remain.

## Native finishing pass, October 16

Owner-authorized work continues from `4c24b08`, including the October 16 screenshot
revision. Scope: native glass reader controls without changing their size; compact
Material navigation; Contents/Search/Bookmark/Saved sheets; shared bottom Saved
filters; clearer empty states; plain auth forms and theme-specific welcome artwork;
first-launch system theme/language detection and fifteen-locale onboarding parity.
See `docs/NATIVE_FINISHING_PASS.md`. Native verification passes: iOS has 251 unit
and 23 UI passes, eight explicit opt-in skips, plus the two-case Paper follow-up;
Android has 204 unit and 71 unique UI passes. The clean Xcode build has zero
warning/error diagnostics. Verified implementation and native evidence were committed and pushed normally
as `3854778`; the final handoff record accompanies this plan.
Existing device, account, store, native-copy review and release gates stay open.
This repair does not start L1 or certify translated drafts.

## Native reader refinement, October 16

The owner requested a further thirteen-item refinement after reviewing the
finishing pass. All requirements and evidence are tracked in
`docs/NATIVE_READER_REFINEMENT.md`. Theme leakage, native Contents, focus chrome,
status/undo motion, normal RTL, performance, Saved interaction, Settings privacy,
and onboarding/auth/paywall changes are implemented on both native apps, with
native verification and the final evidence audit recorded in that document.
Luna CUA reproduced/rechecked iOS defects; Android CUA was unavailable, so Android
uses native instrumentation and rendered captures. The owner explicitly selected
a monthly-equivalent-only paywall prototype; it is not store-review-ready.
Existing release/device/account/copy and store gates remain open. This does not
start L1 or authorize new deployments.

## Product readiness review, October 17

The owner reported RTL-to-LTR switching defects and incomplete localization,
asked about grounding for both account tiers, and requested a review of the
linked retention case study through the local Pi video tools. Findings and the
ordered reading-and-return milestones are in `docs/PRODUCT_READINESS_REVIEW.md`.
Ordinary generation is ungrounded for both tiers in the current checkout; source
count must not be presented as evidence of retrieval. The existing Settings test
missed native row geometry. The defect is now reproduced and repaired on iOS by
recreating only native language lists when direction changes. Reader missing,
error, cooldown and allowance states are refined on both apps, with selected-locale
count/time copy and no repeated Pro upgrade offer. See
`docs/READER_STATUS_VERIFICATION.md` for eleven distinct iOS and thirteen Android
focused UI passes, native captures, and verification limits. A chosen language's
missing first-reading translation remains a separate product risk.
No release, full-localization, deployment, or physical-device gate closes here.

## Product completion program, October 18

The owner requested the readiness gaps first, then the full research set, further
native refinements, website redesign and Linear setup. `docs/PRODUCT_PROGRAM.md`
preserves that complete scope and order. A2 sync implementation is active while
A1 content dependencies remain open. For A1, the owner
approved the development-only backend deployment and preparation of existing
content references, with no permission changes, production or paid generation.
The cache-only exact-language boundary is deployed to development. English,
Arabic, Russian and Kazakh have current readable results and three prepared
references each. Eleven locales and automatic reference maintenance remain open.
See `docs/FIRST_READING_VERIFICATION.md` for native evidence and limits. A known
Kazakh meaning reversal is blocked by exact text in both first-reading paths; its older
ordinary-reader row still needs the A3 quality repair. This unit closes no
localization, physical-device, store, production, grounding or release gate.

A2 reproduced a sign-in cleanup race on both real native stores. A local sync core
now claims guest data atomically, freezes durable batches, verifies account ownership
and settles exact operation receipts. Older folder deletes preserve newer cloud
placements, and partial folder restores retain recovery details. Android damaged
local storage now reaches the existing Saved error state without overwriting its
file. See `docs/LIBRARY_SYNC_CORE_VERIFICATION.md`. This is an engineering
checkpoint. Production sign-in now uses the durable coordinator, and signed-in
Saved, folder, undo and position writes use its queue on both platforms. Owned
read streams retain local accepted edits until their matching server revision is
observed. Scope-captured dialogs and note-save feedback are connected. See
`docs/LIBRARY_SYNC_INTEGRATION_VERIFICATION.md` for 32 iOS, 18 Android and 388
backend passes and their limits. The prior receipt protocol received an independent
source review; the integration review's folder-undo finding is repaired and locally
proved, with final independent re-review still open. Local pending/recovery export
is implemented on both apps; its local ownership/content checks pass. See
`docs/LIBRARY_SYNC_EXPORT_VERIFICATION.md`. Deletion retry phases and the server
recreation guard are now implemented and locally verified with 391 backend,
43 iOS and 22 Android passes. See `docs/LIBRARY_SYNC_DELETION_VERIFICATION.md`.
Known invalid frozen frames and quarantine continuation now have native and actual
Convex proof; sparse sequence fences preserve original recovery data and valid
intervening work from restored copies. See `docs/LIBRARY_SYNC_RECOVERY_VERIFICATION.md`
for 395 backend, 47 iOS and 26 Android passes plus the corrected independent review.
Expired deletion authorization maintenance is implemented with indexed 100-row
pages and source cron registration; 396 backend tests pass. See
`docs/ACCOUNT_DELETION_MAINTENANCE_VERIFICATION.md`. Actual scheduled cloud readback,
SDK deletion/cross-device propagation, retained-marker privacy/retention treatment,
large folders/vanished anchors, installed schema, final independent review,
account/device delivery and deployment remain open. A2 has no
deployment approval. Large-folder design candidates and the independent cross-judge
are recorded in `docs/product-program/sync-design/scale/decision.md`. The required
501-member support probe is still red; default safety checks pass without partial
unlinking. These designs have no implementation or support gate closure.
The first scale prerequisite now centralizes ordinary membership writes and
preserves independent folder clocks on both apps. Older/tied observations retain
Undo authority; timestamp-less claims cannot overwrite existing cloud membership.
See `docs/LIBRARY_SYNC_MEMBERSHIP_VERIFICATION.md` for 413 backend, 51 iOS and 30
Android passes, reproduced failures and the corrected independent review finding.
The public folder transition and bounded read/export cutovers are still open.
Folder membership epochs and an indexed current maximum now provide the next
manifest scan's change guard. Local 2,001-member and writer-path checks pass, with
421 backend passes overall; see `docs/LIBRARY_FOLDER_SCAN_VERIFICATION.md`.
Both existing delete queries now exclude foreign malformed pointers before their
member reads and writes, with actual red/green cases and independent recheck.
The next manifest preparation worker, recovery and cleanup are now implemented,
with 433 backend passes including actual scheduled 501-/2,001-member cases. See
`docs/LIBRARY_FOLDER_MANIFEST_VERIFICATION.md`. It changes no visible membership
and has no mobile start/read entry point yet. Exact pending/terminal receipts,
logical delete/Undo, bounded read/export and both native migrations remain open;
the 501-member product probe is freshly red. New schema/index/cron changes are
local and require the existing development approval gate before deployment.
The held-frame pending/failure protocol and both native pollers are now implemented
and locally verified with 439 backend, 55 iOS and 34 Android passes. See
`docs/LIBRARY_SYNC_HELD_FRAME_VERIFICATION.md`. A real same-ID/different-intent clone
failure on both native hosts was repaired with an exact cross-native fingerprint.
At that checkpoint, logical delete/Undo success and the read/export/producer cutovers
remained open. The new stream union still needs actual old-schema/client migration evidence
before an approved deployment. The 501-member product support probe remains red.
Internal logical delete/staged Undo now passes full 501-/2,001-member fixtures with
453 backend tests. Source contracts include effective membership clocks, exclusive
Undo reservation, atomic visibility, bounded normalization and retention. Older
facet writers were unified after reproducing ghost membership. See
`docs/LIBRARY_FOLDER_EFFECTS_VERIFICATION.md`. Native receipt guards pass with
56 iOS/35 Android checks; they retain originals until the missing outcome collector
exists. Public producer, paged outcome/read/export and legacy/installed cutover
remain open. This is local code and closes no app-level, deployment or release gate.
The exact-receipt outcome query now serves at most 50 identity facts and 64 KiB per
page, with explicit unavailable details and immutable delete/restore history. Its
full backend suite passes 469 tests; see `docs/LIBRARY_OUTCOME_PAGE_VERIFICATION.md`.
A restored-copy cursor could bypass the earlier native manifest guard; actual
iOS/Android failure cases led to a central pre-adoption guard. The chosen native
row-journal design is recorded, but durable collection, public producer and bounded
Saved read/export remain open. This query has not been deployed.
The native journal core now persists and verifies outcome facts in bounded steps,
with real-store reopen, duplicate/conflict, missing-member and erasure proof. Local
checks pass 65 iOS and 45 Android tests; see
`docs/LIBRARY_OUTCOME_JOURNAL_VERIFICATION.md`. It does not create ACK intent or
change the partition while collecting. Coordinator/settlement, full local export,
Saved revision and pruning integration remain open alongside the public producer.
The full A2 gate and all previously listed deployment/device/release gates stay open.
Both native coordinators now persist matched/historical collection phases and drive
the journal through the registered page transport. Full 501-member interrupted/reopen
fixtures pass with one send and zero ACKs, with 68 iOS/48 Android checks overall.
See `docs/LIBRARY_OUTCOME_COORDINATOR_VERIFICATION.md`. Completed/unavailable journals
still stop behind the settlement/export guard. Final settlement, full local export,
retention, public producer and the existing full A2/deployment gates remain open.

Retained native outcome export now streams bounded journal pages for the captured
subject/deployment, including older-owner orphan evidence, with mutation fencing
and private artifact cleanup. Actual old-store migration, corruption and account/
erasure/cancellation fixtures pass: 74 iOS and 56 Android checks. Android also
exercises real local document URI rollback. See
`docs/LIBRARY_OUTCOME_EXPORT_VERIFICATION.md`. Existing server/partition export scale,
physical/external-provider behavior and the full A2 gate remain open. The no-ACK
settlement guard remains until exact terminal policy, Saved barriers and recovery
are integrated; pruning and public producer cutover are still pending.

Exact native outcome settlement now waits for the owned Saved revision, preserves
partial/unavailable recovery and original source, persists ACK intent, and retries it
after reopen. Full local checks pass 78 iOS and 61 Android tests; see
`docs/LIBRARY_OUTCOME_SETTLEMENT_VERIFICATION.md`. Unavailable proof still blocks ACK.
All journals remain retained. Pruning/retention, manifest Undo, public producer/read
cutover, full-library scale, iOS write-failure and actual hosted/device matrices remain
open. No A2 deployment or full A2 completion is claimed.

Native outcome ACK confirmation and bounded success cleanup now have local proof.
Only exact matched complete success gains ACK metadata; aged cleanup preserves
queued/offline Undo and recovery dependencies, advances fairly past retained headers,
and removes at most 50 facts per transaction. Export fails during partial pruning.
See `docs/LIBRARY_OUTCOME_RETENTION_VERIFICATION.md` for 85 iOS/68 Android checks,
501-row interruption, ACK replay and their limits. Manifest Undo/public cutover,
full-library scale, iOS save failures and hosted/device/deployment gates remain open.

The public manifest producer and compact native account Undo now pass local proof.
Current native bindings explicitly select manifest-v2; legacy capabilities cannot
consume upgraded stream proof. Exact old mixed frames split without business effects
and ACK before isolated replay. Scheduled delete/Undo, authoritative membership,
atomic destination aliases and causal offline projection pass 501-member fixtures.
See `docs/LIBRARY_PUBLIC_FOLDER_VERIFICATION.md` for 484 backend, 89 iOS and 72 Android
passes and the final independent review. The current-binding 501 support probe is
now green locally; the default v1 probe retains its safe size limit. Full Saved/
folder/export and whole-file scale, legacy transaction/age, installed/SDK/device,
iOS save-failure and A2 deployment gates remain open. No A2 deployment occurred.

Paged-read grounding found and repaired a missing Saved revision advance in the
legacy H3 backfill. Each changed owner now advances once per page in the same
transaction; unchanged replay and unrelated owners do not. Three actual-function
red/green regressions and the complete 487-test backend suite pass. See
`docs/LIBRARY_BACKFILL_REVISION_VERIFICATION.md`. Bounded reads/native assembly,
whole-file/export scale and all hosted/device/deployment gates remain open.

The first bounded Saved read component now serves owner/revision-bound private
source facts with signed continuations, explicit incomplete/oversized failure and
no public hadith joins. A review-discovered SplitRequired gap has four actual
adapter red/green regressions. The complete backend suite passes 511 tests; see
`docs/LIBRARY_SAVED_FACTS_VERIFICATION.md`. Production native reads still use the
old whole snapshot. Both native durable row assembly/activation and independent
summary hydration, practical throughput, full export and whole-partition scale,
installed/SDK/device and deployment gates remain open. No A2 rollout occurred.

Native Saved wire and deterministic page/reducer policy now derive actual validators
and match a real backend parity fixture on both platforms. Selected native suites
pass 95 iOS and 78 Android checks; all 511 backend tests pass. See
`docs/LIBRARY_SAVED_POLICY_VERIFICATION.md`. This is a pure policy/codec substep.
Durable raw collection, bounded fold/verification, migration, erasure/export,
activation and production barrier/read cutover remain open. A2 is still active.

The durable native Saved store now retains raw facts and exact replay receipts,
folds and verifies bounded projection rows, and streams retained private evidence
through existing fenced export. Actual old-schema migration, interruption, rollback,
erasure/reopen and indexed query checks pass with 107 iOS and 88 Android tests.
See `docs/LIBRARY_SAVED_STORE_VERIFICATION.md`. A real iOS technical cursor-sort bug
and an Android unrelated-row scan were reproduced and repaired. Prepared data grants
no production revision authority. Final server recheck/atomic activation, the four
observation/barrier consumers, public hydration, practical throughput, whole-file/
export scale and hosted/device/deployment gates remain open. A2 is still active.

Exact final completion recheck and atomic active-generation switching now have
local native proof. Old active data stays readable during refresh; stale handles,
changed/older revisions, late responses and occupied retirement reject safely.
Bounded retired cleanup and prior-Saved schema migration pass, with 114 iOS and
96 Android tests. See `docs/LIBRARY_SAVED_ACTIVATION_VERIFICATION.md`. Production
subscriptions/UI and the four Saved observation consumers still use the old complete
snapshot. Their coordinated cutover, public hydration/cache migration, practical
throughput/full scale and existing hosted/device/deployment gates remain open.

The compact Saved read prerequisite now separates authenticated head invalidation,
exact-ID reference metadata and complete cached passages. Generated native contracts
and captured session/binding/expiry delivery guards pass 524 backend, 120 iOS and
102 Android tests. Unexpected stream closure on both platforms and delayed Swift
subscription expiry were reproduced and repaired. See
`docs/LIBRARY_SAVED_READ_BOUNDARY_VERIFICATION.md`. Two full production integration
designs and independent judgment select indexed materialized presentation rows,
with direct point updates and staged bulk publication. Android account migration
must first solve idempotent cross-store guest transfer. Production reads, all four
private observation consumers, UI/Reader exact-target behavior, cache retirement,
practical scale and existing hosted/device/deployment gates remain open. A2 remains
active; no A2 cloud rollout has been approved.

## Read the plan in layers

- `docs/PLAN.md` holds product rules, current state, session order, contracts,
  dependencies, and gates.
- `docs/LAUNCH_DASHBOARD_CHECKLIST.md` holds external dashboard work and live
  evidence.
- `docs/REFERENCE_AUDIT.md` holds the Sajda screenshot inventory, current code
  audit, and adopt, adapt, or reject decisions.
- `docs/SESSION_PROMPTS.md` holds one standalone execution prompt per session.
- `docs/REPOSITORY_AND_DISK_PLAYBOOK.md` holds the current branch, checkpoint,
  toolchain, and low-space recovery procedure.
- `docs/LAUNCH_STACK_RESEARCH.md` holds cost and launch-service evidence.
- `docs/app-store/` holds store metadata and the privacy worksheet.

Every session ends with the commit workflow in `AGENTS.md`: commit its completed
scope before handing it back, even when accurately documented gates remain open.
Keep prior sessions in separate logical commits.

## Product contract

Hadithly is a quiet native reader for the seven major hadith collections. The
reading experience comes first. AI, accounts, subscriptions, and contribution
tools stay out of the way until the reader asks for them.

These rules are immutable unless the user changes them:

1. Reading works signed out. Accounts add private sync.
2. The product has no votes, leaderboards, public statistics, streaks, ratings,
   reputation, badges, or public collections.
3. AI text is labeled and sourced. Hadithly never presents AI text as
   authoritative.
4. The subscription paywall appears only when the user reaches an AI quota.
5. Convex is the only mobile API and control plane. It calls providers and owns
   secrets. The one allowed data-plane exception is an immutable, checksummed,
   licensed offline artifact fetched from a CDN URL and manifest authorized by
   Convex; clients never query a second application backend.
6. User-scoped backend functions derive identity from the verified Clerk JWT.
7. iOS and Android ship the same behavior through native platform conventions.
8. Relay is not used for this repository.
9. Routine content decisions are automated. AI reviews and deterministic gates
   decide eligible publication, report triage, and rechecks. Operator review is
   optional for exceptional cases; the app must not create a required human
   approval backlog. Unknown rights or unsafe content stay private or are rejected.

## Product direction

Use the Sajda screenshots as behavioral references, not a template. Hadithly
keeps the calm reader, hidden controls, strong Arabic typography, compact
progress, and native sheets. It drops Quran-specific structures and anything
that adds noise without helping a hadith reader.

The design uses System, Light, Paper, and Dark themes. The chrome accent is
neutral white; hierarchy comes from luminance, not hue. Emerald survives
only as a semantic color for the brand mark, authenticity grade dots, and
success states. Bookmark and favorite colors appear only where their
meaning is needed. Arabic uses a licensed naskh-compatible font. UI text uses
the platform system font. Dynamic Type and Android font scaling must work.

Remove or consolidate these current behaviors:

- Replace the permanent action row below every hadith with a native context
  menu that appears on hold of the hadith and a quiet overflow action.
  Thus it makes the reader feel less interrupted in between hadiths on the page.
- Replace the Saved landing cards with one private list, filters, and optional
  folders.
- Remove the duplicate global Continue Reading card from Library. Show progress
  on each collection row instead.
- Keep routine review automated. Any secured operator exception tool is optional
  and stays outside consumer Settings.
- Remove the weekly subscription product.
- Do not add reciters, transcription, mushaf or juz modes, Siri actions, social
  mechanics, a generic AI chat, or a rotating Saved widget.
- Defer search until multilingual and offline indexing can return reliable
  results.

## Completed history and current launch state

| Phase | Result | Verification state |
| --- | --- | --- |
| 0 | Archived the legacy app, chose Convex as the only backend, created the SwiftUI app, and built guest onboarding. | Complete |
| 1 | Added Apple, Google, and email-code Clerk flows, guest storage, user sync, and idempotent guest merge. | Complete in development. D2 extended the contract: password sign-in with email or username, username optional (auto-generated from the email, editable in Settings), social sign-in via hosted auth; production auth verified in D2. |
| 2 | Added collection loading, content-sized pages, hidden reader controls, cache-first provider reads, and labeled AI translation with citations. | Complete on iOS simulator with unit and live tests. |
| 3 | Added Today, Library, Saved, Settings, private progress, bookmarks, favorites, notes, APNs registration, and the daily cron. | Complete in development. Production push remains in D1 and D4. |
| 4 | Added translation proposals, AI review, reports, admin approval, audit rows, and a dedicated live UI test. | Complete. The evidence-based replacement is E1 through E4. |
| 5 | Ported the product to Android Compose, including auth, reader, private data, contributions, FCM wiring, and RevenueCat client parity. | Emulator-verified. Production device delivery remains in D1 and D4. |
| 6 | Added quota-only RevenueCat paywalls, hardened webhooks, release routing, CI, account deletion, push credentials, and App Store drafts. | Code complete. External dashboard gate remains open. |

Development Convex is `festive-cobra-664` in `eu-west-1`. Production Convex is
`giddy-ox-648` in `eu-west-1`.

Known launch facts:

- The Firebase project is `hadithlyapp` (name `hadithly`), created on
  2026-09-03 after the owner directed the product off the legacy `sunnad`
  project naming. The Android app and local `google-services.json` use it.
- The old `sunnad` Firebase Admin keys were revoked on 2026-09-03 after the
  `hadithlyapp` replacement was installed and validated. The Android FCM
  device gate must be re-run against `hadithlyapp` because FCM tokens are
  project-scoped.
- The production APNs key is `MU78HDD896` (Sandbox & Production, Team Scoped).
  The older `48VC` key stays active under the owner's separate
  `adat`/`sunnad` projects by owner decision.
- Production Clerk is incomplete. Production Convex cannot pass its auth gate
  until `CLERK_FRONTEND_API_URL` is correct.
- Production Sunnah.now key rotation is waived by the owner. The Gemini
  replacement is installed and validated in production.
- RevenueCat's current offering contains the real Apple monthly and annual
  packages attached to `pro`; weekly is absent. Apple regional tiers were
  approved in Q2. Play products remain deferred with the developer account.
- `hadithly.app` and its public policy, support, deletion, terms, fallback, and
  Apple association pages are live on Vercel. App Store Connect, Play Console,
  and store agreements remain incomplete.
- Screenshots stay deferred until the redesigned release candidate in L1.

Do not call Phase 6 complete from code, configuration files, or simulator tests.
D4 requires direct production and physical-device evidence.

## Locked experience and data contracts

### Languages and reading direction

LA2 onboarding contains welcome, `Choose your language`, the automatically loaded
real daily hadith and optional account entry. Language is the only preference question. The answer initializes both
`uiLocale` and `translationLocale`. Settings later edits `App language` and
`Hadith translation` separately.

Use BCP 47 identifiers. UI fallback is exact locale, base language, then
English. A hadith translation never changes language silently. The UI labels a
fallback source or a permitted AI translation.

Wave 1 contains 15 fully localized interfaces and store listings:

`en`, `ar`, `ru`, `kk`, `ky`, `uz`, `tr`, `id`, `ur`, `fr`, `es-419`, `pt-BR`,
`sw`, `hi`, and `bn`.

Wave 2 contains:

`de`, `it`, `pl`, `uk`, `fa`, `ms`, `ha`, `so`, `zh-Hans`, `ja`, and `ko`.

Use String Catalogs on iOS and locale resources with ICU plurals on Android.
Arabic, Urdu, and Persian require full RTL layout and mixed-script QA.
Directional icons mirror. Arabic text always lays out RTL.

The reader direction setting has `auto`, `rtl`, and `ltr` values. `auto` uses
RTL for Arabic-only reading, the translation script for translation-only
reading, and the translation language for mixed pages. Arabic blocks remain RTL
inside mixed pages. In an applicable RTL flow, a swipe left moves backward.

### Visibility and position

Arabic and translation have independent visibility controls. The clients reject
any state that disables both.

`ReadingPosition` is versioned and contains:

- the collection slug and provider hadith ID;
- the content version, volume ID, and optional chapter ID;
- a stable page key and a display page index;
- a semantic hadith anchor and normalized intra-anchor offset;
- a layout signature derived from locale, visibility, font, size, width class,
  and pagination version;
- `updatedAt`.

The raw page and offset provide a fast first landing. The semantic anchor and
content version recover after a font, locale, visibility, pagination, or dump
change. Continue Reading and Saved restore the stored offset. Today,
notifications, widgets, and canonical links start at the target hadith unless a
versioned position is present.

### Authenticity and daily selection

Store the source label, normalized grade, claim scope, source name, source URL,
verification method, and license record separately. A manual collection mapping
must never look like a source-provided hadith grade.

Daily Hadith may select only:

- a hadith with a source-verified `sahih` or `hasan` grade; or
- a hadith inside a collection with documented collection-level `sahih` scope.

The UI names the scope. It never invents a grade. Persist the daily selection by
the reader's local date and IANA timezone so cache order cannot change it.

### Saved data

Saved is one private list with bookmark, favorite, and note filters. A saved item
can belong to zero or one user-created folder in the first release. Existing
bookmarks, favorites, and notes keep their meanings. Migration creates Saved
records from current rows and keeps the old tables readable until both clients
have shipped and the backfill has passed.

### Canonical links

The canonical hadith URL is:

`https://hadithly.app/hadith/{collectionSlug}/{providerHadithId}`

The canonical URL stays clean. Optional query parameters may carry a requested
translation locale and a versioned position. The resolver validates them and
falls back to the hadith start.

The web fallback ships before Share UI. It shows only licensed Arabic and
translation content, source identity, authenticity scope, and app-opening or
store actions.

### Offline collections

Convex owns versioned base dumps and separate translation packs. Each manifest
contains the schema version, content version, byte size, SHA-256, minimum app
version, generation time, license record, and compatible translation packs.

Clients download to temporary storage, validate the checksum and schema, and
activate with an atomic swap. They keep the previous version until migration
passes. Canonical provider identity preserves Saved records and positions.
Deleting a download removes files only. Download choices stay on the device.
Convex authorizes and versions the artifact; a low-egress object store/CDN may
serve the immutable bytes so collection downloads do not make Convex egress the
dominant bill.

### Notifications and widgets

A push token stores the platform, UI locale, translation locale, IANA timezone,
delivery time, and last sent local date. A daily notification contains the
selected translation and an exact target. It never silently falls back to
Arabic-only text.

Resolution order is official or approved translation, reusable cached AI, then
one policy-permitted service generation. A service generation is globally
cached and does not consume a user's quota. The message labels AI text.

The first widgets are Daily Hadith and Continue Reading. Both support exact
targets, locked-device redaction, offline fallback, localization, and native
accessibility. No other widget ships in this era.

### Evidence contributions

A submission requires one to three evidence items. Accept an HTTPS URL, JPEG,
PNG, WebP, or PDF. Limit each file to 10 MB and each PDF to 25 pages.

Upload processing validates magic bytes, dimensions, MIME type, redirects, DNS
destinations, private-address resolution, response size, and timeouts. Convex
quarantines uploads until a private commercial-safe malware scanner reports a
clean result. OCR and extracted webpage text are untrusted data.

The review system keeps these records:

- evidence assets and extraction state;
- provenance and citations;
- license assessment and the permitted Hadithly uses;
- independent review passes and confidence;
- publication revisions;
- appeals, abuse events, and deletion state.

The AI has no tools, credentials, or network access during evidence judgment.
Prompts place evidence in a delimited data field and tell the model to ignore
instructions inside it. Deterministic code owns file safety, URL safety,
provenance, licensing, and thresholds.

Auto-publication requires clean evidence, affirmative reuse rights, consistent
citations, no contradiction or abuse flag, and two independent reviews strictly
above `0.95`. The owner's E3 instruction holds the exact threshold boundary.
All other submissions are rejected or held privately. Cached source-policy updates
automatically reassess permission-related holds. No human must approve routine
submissions or clear a queue. E4 automates reports, appeals, rechecks, abuse controls,
revocation, and retention; an optional operator tool handles exceptions and takedowns.
Operator actions cannot waive scan, URL, provenance, or license gates.

Reject private evidence after a 30-day appeal window. Keep published provenance
while the translation is published. After a privacy, licensing, or takedown
deletion, retain only non-sensitive audit facts that the policy permits.

### AI quota and subscription

- Free users receive five new AI translations in a rolling seven-day window.
- Pro users receive 100 new AI translations in a rolling seven-day window.
- Approved and cached translations consume no quota.
- Usage is an immutable event stream. Generation keys and a single-flight lock
  prevent retries or concurrent requests from double charging.
- App Attest and Play Integrity signals, authentication, rate limits, and
  concurrency limits protect generation. The client never sends an arbitrary
  system prompt.
- Pro costs USD 2.99 monthly or USD 24.99 annually before regional storefront
  pricing. There is no weekly product.
- One RevenueCat `pro` entitlement follows one Hadithly account across that
  person's iOS and Android devices. Apple Family Sharing is off.
- Cancellation keeps access until paid expiry. Grace keeps access. Refund,
  revocation, expiry, and account hold remove it. Restore uses the same signed-in
  Hadithly account.

AI generation is an explicit hadith action. Opening or paging the reader may
load official, approved, or already cached translations, but it must not create
paid AI translations for every visible hadith. Q1 removes the former whole-page generation behavior on both clients. Its
new batch cache query requires the recorded development rollout before those
native builds are used for live verification. Grounding is reserved for evidence
review and exceptional verification, not ordinary translation generation.

Ordinary translation uses licensed source material and cache reuse. It does not
run paid web grounding for every request. Current Gemini pricing and grounding
costs must be rechecked before Q1. Current store fees and RevenueCat fees must be
rechecked before Q2.

### Cost and scale guardrails

- Put a monthly hard budget and alert on every paid service. A provider outage
  or exhausted free tier must degrade to cached/offline reading, never retry in
  an unbounded loop.
- Cache by canonical hadith identity, target language, source revision, model,
  and prompt version. Use single-flight generation and idempotency keys.
- The pre-N1 15-minute notification cron collected every enabled push token 96
  times per day. N1 replaced the table scan with indexed delivery buckets,
  bounded batches, retry state, stale-token removal, and provider backpressure
  (physical-device gate still open).
- The current mobile apps keep four personal Convex subscriptions open after
  sign-in. H3 should measure bandwidth and consolidate them into one private
  library snapshot or screen-scoped queries if that lowers cost without making
  sync less reliable.
- A first reader visit currently fetches and stores a full provider volume. O1
  must compare that cache growth with versioned dumps, enforce content and
  translation retention, and keep provider-fetch fan-out bounded.
- Evidence uploads remain quarantined and expire automatically. OCR, malware
  scanning, and AI review have per-submission and per-account spend ceilings.
- Do not add a second database, a second auth system, newsletters, session
  replay, full-text event payloads, or a full web app until measured demand
  justifies its privacy, maintenance, and cost.

## Session order

Run one session per Codex or OpenCode task. Finish its gate before starting a
session that depends on it. A recorded external blocker does not block an
independent branch. Dashboard sessions stay in a local Codex task because they depend
on the signed-in browser and physical devices. GLM sessions are deliberately
substantive: they own bounded implementation outcomes, not just inventories.

| ID | Outcome | Gate | Primary model |
| --- | --- | --- | --- |
| D0 | Restore browser control and inventory every dashboard without changing state. | Chrome documentation and a read-only page inspection succeed. | GPT-5.6 Sol, high |
| G0 | Turn the current branch and mixed worktree into a reviewable checkpoint plan without rewriting history. | Every change is attributed to a proposed commit and no user work is lost. | GLM-5.3-Flash; Luna high fallback |
| M0 | Record the minimum native toolchain and reclaim only approved rebuildable disk space. | Exact deletion targets, restore commands, and before/after free space are recorded. | GLM-5.3-Flash; Luna medium fallback |
| D1 | Rotate Firebase, Sunnah.now, and Gemini credentials; verify APNs and FCM. | Both physical-device pushes and provider smoke tests pass before old keys are revoked. | GPT-5.6 Sol, high |
| D2 | Configure production Clerk (email + password, optional generated username, email code, Apple, Google via hosted auth) and deploy Convex production. | Password sign-up and sign-in, Apple, Google, email code, restore, sign-out, sync, and deletion pass on production builds. Verified 2026-09-03 on release builds (emulator + simulator); Apple full round-trip and physical devices remain for D4. | GPT-5.6 Sol, xhigh |
| D3A | Finish the available domain, policy, App Store Connect, iOS product, RevenueCat, and iOS sandbox work. | Operational Apple wiring is verified. Legal, compliance, sandbox, screenshots, and submission handoffs are recorded separately. | GPT-5.6 Sol, high |
| D3G | Finish Play Console, Android products, Android App Links, and Android store sandbox work. Deferred until the owner has a Play Console developer account. | The Google Play release gate remains open until the account, products, signing fingerprint, and sandbox evidence exist. | GPT-5.6 Sol, high |
| D4 | Run the production launch-system matrix on physical iPhone and Android devices. | The signed evidence matrix passes. Phase 6 becomes complete. | GPT-5.6 Sol, xhigh |
| F1 | Add canonical content identity, authenticity scope, license records, and eligible daily selection. | Migration fixtures prove that no grade or scope is invented. | GPT-5.6 Sol, xhigh |
| F2 | Add UI locale, translation locale, direction, theme, and visibility preference contracts. | Both clients decode, persist, sync, and reject an all-hidden state. Complete 2026-09-07 (emulator + simulator); physical-device confirmation stays in D4. | GLM-5.3-Flash; Terra high review |
| F3 | Ship `hadithly.app` landing, fallback pages, and native link resolution. | Installed, uninstalled, malformed, stale, and signed-out links pass. | GLM-5.3-Flash; Terra high review |
| R1 | Add semantic reading positions and a compatibility migration. | Old progress migrates and new positions survive a pagination-version change. | GPT-5.6 Sol, xhigh |
| R2 | Restore exact position from Continue Reading, Saved, Today, links, notifications, and widgets. | Every entry point lands on the expected anchor and offset on both apps. | GPT-5.6 Terra, high |
| R3 | Correct paging direction, long-content scrolling, and page boundaries. | LTR, RTL, mixed-script, short, and very long fixtures pass on both apps. | GPT-5.6 Sol, xhigh |
| R4 | Add visibility, fonts, sizes, themes, hidden controls, and progress UI. | Screenshot and accessibility matrices pass on both apps. | GLM-5.3-Flash; Terra high review |
| R5 | Add contents navigation and native context actions; enable sharing through F3. | Actions remain reachable with controls hidden and never obscure reading. | GLM-5.3-Flash; Terra high review |
| R6 | Restyle reader chrome, density, and paging from the Sajda references (slices A through G, owner tests each slice). | Focused reading shows only a thin page bar; every control stays reachable; no invented chapters; source stays one tap away. | Muse Spark; Terra high review |
| H1 | Complete Today with eligible translated content, actions, and long-card behavior. | Empty, loading, long, offline, cached-AI, and exact-open cases pass. | GLM-5.3-Flash; Terra high review |
| H2 | Add per-collection Library progress and remove duplicate Continue Reading. | Unopened, partial, complete, offline, and migrated collections render correctly. | GLM-5.3-Flash; Terra high review |
| H3 | Replace Saved landing cards with the unified list, filters, folders, and migration. | No current bookmark, favorite, or note is lost or duplicated. | GPT-5.6 Terra, high |
| S1 | Complete Settings and profile, including export, privacy, legal, storage, and deletion. | Every row performs a real action and passes accessibility and localization checks. | GLM-5.3-Flash; Terra high review |
| O1 | Generate, license, publish, and validate offline dump manifests and translation packs. | Reproducible dump fixtures pass schema, checksum, and license checks. | GPT-5.6 Sol, xhigh |
| O2 | Add client download, update, rollback, corruption, stale, storage, and deletion flows. | Interrupted and corrupt updates preserve usable data, Saved, and positions. | GPT-5.6 Terra, high |
| N1 | Send the selected translation and route notifications to exact targets. | Locale, DST, denial, retry, stale target, and AI-label cases pass on devices. | GPT-5.6 Sol, xhigh |
| W1 | Add the native Daily Hadith widgets. | Both platforms pass locked, offline, stale, localized, and exact-open cases. | GLM-5.3-Flash; Terra high review |
| W2 | Add the native Continue Reading widgets. | Both platforms pass privacy, no-progress, stale-position, and exact-restore cases. | GLM-5.3-Flash; Terra high review |
| E1 | Add evidence schema, limits, quarantine storage, and upload clients. | Invalid, oversized, duplicate, private, and interrupted uploads fail safely. | GPT-5.6 Terra, high |
| E2 | Add malware scanning, safe URL fetching, OCR, and extraction. | Malware and SSRF suites pass; untrusted content cannot control tools or prompts. | GPT-5.6 Sol, xhigh |
| E3 | Add provenance, licensing, comparison, independent review, and auto-publication. | Development passed 2026-10-11; only licensed, consistent submissions strictly over 0.95 publish automatically. | GPT-6.1 Sol, high |
| E4 | Automate exceptions, reports, appeals, abuse, revocation, and deletion; add optional operator controls. | Development passed 2026-10-11: automated resolution and retention without a required approval queue. | GPT-6.1 Sol, high |
| Q1 | Replace monthly counters with rolling usage events, cache reuse, integrity signals, and abuse controls. | Window, race, retry, cache, and tamper tests pass. | GPT-5.6 Sol, xhigh |
| Q2 | Ship monthly and annual entitlement semantics, regional pricing, restore, grace, and quota copy. | Store sandbox lifecycle and cross-platform account tests pass. | GPT-5.6 Sol, high |
| LA1 | Add low-cost crash reporting, structured logs, uptime checks, and privacy-safe alerting. | Development passed; release/device limitations remain in `LA1_VERIFICATION.md`. | GPT-6.1 Sol, high, owner override |
| LA2 | Add minimal privacy-preserving product analytics and a deletion/retention contract. | A tiny event taxonomy answers launch questions without capturing reading content. | GPT-6.1 Sol High; separate privacy/deletion review |
| LA3 | Add support email, transactional email, status/incident copy, backups, and cost budgets. | Approved live support/mail/status, isolated restore and Google alarm pass; production/provider-contract gates retained. | GPT-6.1 Sol High, owner override; separate delivery-security/cost review |
| LA4 | Decide whether to expand the fallback into a read-only web reader after native launch. | Pre-launch defer recorded October 14; actual post-launch demand, rights, commercial hosting and cost proof remain open. No reader implementation authorized. | Luna high fallback after GLM Go access failure; Terra medium review |
| L1 | Finish Wave 1 localization, native-speaker QA, metadata, screenshots, and the release candidate. | No critical untranslated UI, broken RTL, policy gap, cost alarm, or dashboard blocker remains. | GLM-5.3-Flash; Terra high review; Sol high final gate |

### F1 session record (2026-09-07)

- Outcome: complete. Hadiths now expose a canonical provider identity and a discriminated authenticity claim. License terms live in separate records. Daily Hadith persists one eligible choice for each local date and IANA timezone.
- Design: an embedded authenticity claim won over a separate claims table because reader and daily lookups need one self-contained record. The license remains separate because content identity, authenticity, and reuse permission change independently.
- Backend and migration: `contentPolicy.ts` owns canonical IDs, the two cited manual collection mappings, and the legacy conversion. `migrations:migrateF1Hadiths` backfills bounded pages, removes legacy claim fields, records Sunnah.now licensing as unverified, and preserves any later verified license. New schema fields remain optional until deployed rows complete the backfill.
- Daily policy: only source-provided `sahih` or `hasan` hadith grades and documented collection-level `sahih` claims qualify. Selection sorts by canonical ID before choosing and persists the result. The public action requires no user identity.
- iOS and Android: both clients send the current IANA timezone, decode `provider`, `canonicalId`, and the authenticity claim, and show a quiet source-and-scope line in Today and Reader. The new text has accessibility identifiers. Broader authenticity presentation remains in R4.
- Security: the Sunnah.now adapter parses unknown JSON before normalization, ignores grade-like provider prose, and serializes provider fields into a marked untrusted-data block before AI translation.
- Evidence: backend typecheck passed; all 32 backend tests passed; all 25 iOS unit tests passed on the Hadithly D2 iPhone 17 Pro simulator; all 16 Android debug unit tests passed with JDK 21. Migration, idempotency, local-date, IANA-timezone, collection rotation, cache-order, eligibility, public-read, license-preservation, and prompt-boundary fixtures passed. A live public development request returned canonical `sunnah_now:bukhari:57` with collection scope and `manual_collection_mapping`. The iOS Today screen then rendered Hadith 57 with `Sahih collection scope · Sunnah.com`.
- External state: F1 functions and schema were pushed to development Convex `festive-cobra-664`; the live request persisted its Asia/Almaty daily selection. No production, credential, dashboard, or store state changed, and the production data backfill did not run.
- Next allowed session: F2. This task stopped before F2.

### F2 session record (2026-09-07)

- Outcome: complete. Both clients decode, persist, sync, and reject the
  all-hidden visibility state; the preference contract lives in one versioned
  object on the `users` row shared by iOS and Android.
- Design: a flat, versioned `readerPreferences` object (schemaVersion 1)
  embedded on the user row won over a separate table because preferences are
  always read and written as one unit. Validation is shared domain logic in
  `convex/lib/preferences.ts` (BCP 47 tag pattern, direction and theme
  literals, Arabic font size 18–40, font-id shape, `VISIBILITY_ALL_HIDDEN`
  rejection). Writes are last-write-wins by `updatedAt`; the first signed-in
  call migrates legacy `preferredLanguage` into full preferences behind a
  `localesMigrated` flag. Unknown server-side font ids degrade to the client
  default, so newer clients can add licensed fonts without breaking older ones.
- Backend: `users.readerPreferences` optional field in `schema.ts`;
  `updateReaderPreferences` and `getCurrentUserPreferences` in `users.ts`
  (both `requireIdentity`); `ensureCurrentUser` seeds/migrates preferences.
  Pushed to development Convex `festive-cobra-664` (verified in function-spec).
  Production was not touched.
- iOS and Android: onboarding writes `uiLocale` and `translationLocale`
  together from one choice; Settings shows the Reading card (app language,
  hadith translation, reading direction, Arabic/translation visibility,
  Arabic type size) and the reader sheet reuses the same store. Both clients
  reject hiding the last visible text layer locally and the server rejects it
  again. Accessibility identifiers (`settings.visibility.arabic`,
  `settings.readingDirection.auto`, …) exist on both platforms.
- Localization evidence: F2-scoped strings only (onboarding, Reading card,
  direction labels, plural footer) in `Localizable.xcstrings` and Android
  `values-ar`/`values-ur`; whole-app localization stays in L1. Live checks:
  Arabic and Urdu render RTL with mirrored bars and pickers on both platforms;
  the Arabic plural footer resolves the `few` category ("8 لغات متاحة") and
  Urdu the `other` category ("8 زبانیں دستیاب ہیں"). Android used per-app
  locales (`cmd locale set-app-locales`), the real user-facing mechanism.
- Tests: backend typecheck clean and 47/47 tests passed; iOS 51/51 unit tests
  on the Hadithly D2 simulator (new LocaleFallback, LocalizationCatalog,
  PreferencesMigration, ReaderPreferences suites); Android 39/39 debug unit
  tests with JDK 21 (same new suites plus reader wiring). Live device checks
  ran on an Android 16 emulator and the iOS simulator — physical-device
  confirmation stays in D4.
- Review repair (2026-09-08): a fresh client default can no longer overwrite
  an existing server row's legacy language during the one-time migration;
  explicit local choices still win. Android reader size now uses the synced
  `PreferencesStore` rather than the retired `AppSettings` duplicate. Both
  app roots apply `uiLocale` to localized resources and layout direction.
  The new backend legacy-row fixture passes; backend typecheck and 48 tests,
  iOS 51 tests, and Android debug tests pass. The corrected functions were
  pushed to development Convex `festive-cobra-664`; production was untouched.
  On the Android 16 emulator,
  selecting Arabic and Urdu from the app's own temporary control immediately
  localized F2 controls and mirrored the layout; switching back to English
  restored LTR. Physical-device confirmation remains D4.
- Security: no new untrusted-data surface; every preference mutation derives
  identity from the Clerk JWT. No dashboard, credential, or store state
  changed.
- Handoff: the worktree holds the F2 changes uncommitted (backend, both
  clients, docs/FONT_LICENSES.md, four new suites per client). The named
  Terra high review of this patch has not run yet; schedule it before or with
  F3.
- Next allowed session: F3. This task stopped before F3.

### F3 session record (2026-09-08)

- Outcome: complete. `https://hadithly.app/hadith/{collectionSlug}/{providerHadithId}`
  now resolves on the backend, renders through a licensed web fallback on
  Vercel, and routes into both native apps via Universal Links / App Links.
  Share UI remains R5; nothing here generates AI or exposes private positions.
- Design: one public, identity-free Convex query
  (`hadiths:resolveCanonicalLink`) owns resolution and trust decisions;
  each surface parses at its own boundary against a pure shared contract in
  `backend/convex/lib/canonicalLinks.ts` (slug `^[a-z][a-z0-9-]{1,31}$`,
  hadith id `^[1-9][0-9]{0,11}(\.[0-9]{1,12})*$`, `locale` via the shared F2
  tag canonicalizer, `pos` version tag `^v[0-9]{1,12}$`). Malformed, foreign,
  stale, and unsupported-locale links degrade to safe fallbacks — the reader
  start, the labeled provider English, or a quiet web message — never errors.
- License gate (compliance-first): the backend returns text only when the
  hadith's license record is `verified` with `permitsDisplay`. Every current
  cached row records Sunnah.now as `unverified`, so today the web fallback
  shows reference, source, authenticity scope, and app actions only; text
  appears the moment a license record verifies. No AI generation exists on
  the page-load path; only already-live cached translations are read, with
  the exact → base language → provider English chain labeled by
  `translationFallback`.
- Backend: `lib/canonicalLinks.ts`, public `hadiths:resolveCanonicalLink`
  plus `canonicalLinkResultValidator` in `hadiths.ts`. No schema change. The
  `contentVersion` marker is `sourceUpdatedAt` until O1 defines versioned
  dumps. Functions pushed to development Convex `festive-cobra-664` and
  proven live via `POST /api/query` (the region-qualified deployment host
  serves the HTTP API; the bare apex 404s, so `site/convex-config.js` uses
  `https://festive-cobra-664.eu-west-1.convex.cloud`). Production untouched.
- Web: `site/hadith/index.html` rewritten with loading / resolved /
  invalid / not-available states and app actions; `site/canonical.js` parses
  the path at the page boundary (page origin is its own trust boundary) and
  fills the page from the one public query; `site/styles.css` gained the
  RTL Arabic block, translation, scope pill, and fallback-note styles.
  Vercel rewrites already mapped `/hadith/*`; the AASA was already live from
  D3A-domain. Deploying the new files to Vercel is an owner action.
- iOS: entitlements add `applinks:hadithly.app`; `App/LinkRouter.swift`
  mirrors the parse contract and queues at most one link, silently ignoring
  foreign/malformed URLs; `RootView` registers `.onOpenURL`; MainTabs
  presents the reader over the tabs in a full-screen cover, signed-out
  access unchanged. A real routing bug was found and fixed during simulator
  verification: consuming the pending link cleared the queue and re-fired
  `.onChange`, instantly closing the cover; the nil transition no longer
  triggers a consume. Because canonical routes carry no volume, the reader
  now locates the volume holding the target hadith from the
  source-provided outline counts (`ReaderModel.volumeId(forHadithNumber:)`
  over cumulative counts; sub-references use the integer part; unknown or
  stale numbers keep the first volume at page 1).
- Android: manifest gains the `autoVerify` VIEW intent-filter for
  `https://hadithly.app/hadith/`; `core/links/CanonicalHadithLink.kt` is a
  framework-free parser (`parse(scheme, host, path)`); MainActivity threads
  the link through `LocalizedRootApp` → `RootApp` → MainTabs, which opens
  the reader exactly once after onboarding completes;
  `ReaderViewModel` carries the mirrored volume locator as a companion
  function. Domain verification stays unverified (state 1024) until D3G
  supplies the Play signing fingerprint for `assetlinks.json`; the
  emulator matrix used the real user-selection path
  (`pm set-app-links-user-selection`) for the installed cases.
- Evidence: backend typecheck clean, 62/62 tests (14 new); Playwright
  8/8 scenarios (licensed text + RTL translation, labeled provider English,
  unsupported-locale degradation, unverified-license text suppression, AI
  label, malformed, stale, resolver outage) via
  `scripts/test-canonical-fallback.py`; iOS 63/63 unit tests on the
  Hadithly D2 simulator (12 new: parser matrix, router queue-once,
  volume locator) plus simulator proof — valid link opened the reader at
  Volume 2, the page containing Bukhari 57; malformed landed on Today with
  no reader; stale 9999 landed at Volume 1 start; Android 49/49 unit tests
  with JDK 21 (10 new) plus the same matrix on the hadithly emulator:
  installed + signed-out + `?locale=zz&pos=v99` routed into the reader,
  malformed opened Today without a reader, stale fell back to Volume 1,
  uninstalling sent the link to the browser fallback, and the debug
  fingerprint is recorded unverified pending D3G. Live dev proof:
  `POST /api/query` returned `sunnah_now:bukhari:57` with
  `license: unverified` → `text.visible: false`, and `9999` → `not_found`
  with the route echoed.
- Security: no new identity surface (the resolver is public and reads no
  user rows); inbound links are validated by pure functions before any
  backend touch; the web page renders escaped text only, reads no private
  positions, and never triggers generation. No dashboard, credential, or
  store state changed; the Android emulator and iOS simulator state
  changes were app-local.
- Follow-up review (2026-09-08): the named Terra high URL/association review
  found and repaired one parser mismatch. Percent-encoded IDs and duplicate
  separators are now rejected on iOS, Android, backend, and web rather than
  opening the native reader while the fallback rejects the same link. New
  parity fixtures cover encoded IDs and encoded slashes. The iOS AASA and
  entitlement identifiers match; live AASA is valid. The F3 source was
  committed in `4dfdaf3`; this review hardening follows as a separate commit.
- External follow-up: the live canonical URL still serves the pre-F3 fallback.
  The local Vercel CLI has no authenticated account, so deployment needs an
  owner-authenticated Vercel session or a configured non-secret deployment
  path. D3G still owns the Play signing fingerprint and live
  `assetlinks.json`; do not create or substitute a fingerprint until the
  Play Console track is available.
- Next allowed session: R1. This task stopped before R1.

### R1 session record (2026-09-08)

- Outcome: complete. `ReadingPosition` V1 now has the same Convex, Swift, and
  Kotlin wire shape. It stores the F1 provider anchor, content and layout
  versions, volume and chapter context, a stable page key, a one-based display
  page, a raw logical offset, a normalized intra-hadith offset, and `updatedAt`.
- Design: the existing per-user, per-collection `readingProgress` row owns an
  optional V1 position. Legacy fields remain as a derived projection for old
  clients. This avoids a second authoritative table. The pure resolver trusts
  the raw hint only when the content version, layout signature, page key,
  display page, and anchor match. Otherwise it resolves the exact semantic
  anchor. A missing anchor selects the nearest dotted-decimal provider ID,
  preferring the stored volume and chapter, and resets both offsets to zero.
- Backend: `lib/readingPositions.ts` owns validation, legacy conversion, and
  deterministic resolution. `saveReadingProgress` accepts both generations,
  resolves cache-row replacement through provider identity, and applies only a
  newer `updatedAt`. Guest merge uses the same write path. The bounded
  `migrateR1ReadingProgress` backfill keeps all legacy fields.
  `getReaderPage` now returns a SHA-256 content version, pagination version,
  and content-addressed page key. No provider or AI call moved outside Convex.
- Clients: iOS stores the V1 payload as optional SwiftData JSON beside its
  legacy guest fields. Android adds the optional payload to the existing guest
  JSON file. Both clients decode old rows, produce V1 merge payloads, use
  `Double` for every Convex number, and compute the same SHA-256 layout
  signature from locale, visibility, font, size, width class, and pagination
  version. Android guest writes now reject older timestamps instead of
  replacing newer local progress.
- Reader behavior: both clients save a V1 position for the first hadith on the
  current page with zero offsets. R2 owns visible-anchor capture, offset
  restoration, and entry-point routing. R1 changed no visual, localization, or
  accessibility behavior.
- Evidence: backend typecheck and all 70 backend tests passed. All 70 iOS unit
  tests passed on simulator `0B7AA212-A540-4621-8C0A-155C4B063A76`. All 57
  Android debug unit tests passed with JDK 21. The suites cover old-row and
  guest migration, wire round trips, latest-wins replay, cache-row replacement,
  content and layout changes, pagination-signature changes, and missing
  anchors. Development Convex `festive-cobra-664` accepted the new schema and
  validators. A live Bukhari page returned `cv1` and `pg1` digests plus
  pagination version 1. The development backfill migrated five existing rows;
  its second run reported five unchanged and no deferred rows.
- Security and external state: all signed-in functions still derive identity
  from Clerk. Position validators reject malformed versions, identities, and
  numeric ranges. Development data changed only through the R1 backfill.
  Production, dashboards, credentials, stores, and release state were not
  touched.
- Next allowed session: R2. This task stopped before R2.

### R2 session record (2026-09-09)

- Outcome: complete in `7ff3a39`. Continue Reading and Saved restore a stored
  semantic anchor and normalized offset. Today, links, and notification targets
  open at the requested hadith start unless they carry a valid private
  position.
- Clients: both readers save after the initial target resolves, after stable
  scroll changes, after page changes, and on close. Android ignores the pager's
  synthetic first emission during a deep-link landing. Both clients preserve
  signed-out reading and the source-aware close path.
- Evidence refreshed before R3: all pre-R3 iOS and Android unit tests passed.
  Canonical links opened Bukhari 57 on Volume 2, page 12 in both installed
  clients. R3 extends the same position path for very long hadiths.
- Backend and external state: R2 added no schema change. Production,
  dashboards, credentials, and stores did not change.
- Next allowed session: R3.

### R3 session record (2026-09-09)

- Outcome: implementation complete. The physical-device gate remains open.
  Do not start R4 until both physical clients pass the R3 matrix.
- Root cause: iOS treated every left swipe as forward, while Android used the
  pager's default physical order. Neither client connected F2 direction
  metadata to paging. The iOS offset capture also inferred the final hadith's
  height from a missing next anchor.
- Direction contract: one logical policy per client resolves `auto`, `rtl`, and
  `ltr`. A left swipe moves to the previous page in RTL and to the next page in
  LTR. Previous and next stay logical accessibility actions. End controls swap
  physical order and arrow direction in RTL.
- Reading behavior: Arabic-only pages resolve to RTL in `auto` mode.
  Translation-only and mixed pages follow the translation locale. Each Arabic
  block keeps local RTL layout. Both clients now honor the existing Arabic and
  translation visibility preferences in the reader.
- iOS: `ReaderPagingPanHandler` observes the window without cancelling the
  vertical `ScrollView`. It accepts either a settled horizontal distance or a
  short high-velocity flick, ignores vertical and cancelled gestures, and
  removes itself on teardown. Position capture uses each hadith's measured
  height. Restoration converts the normalized intra-hadith offset with the
  measured item and viewport heights.
- Android: `DirectionAwareHorizontalPager` fixes its local layout direction and
  uses `reverseLayout` only for RTL page flow. The nested `LazyColumn` remains
  the native vertical scroller. The end controls and pager expose logical
  accessibility actions.
- Backend: `chunkReaderHadiths` did not change. New fixtures prove deterministic
  source order, the 5,200-character boundary, the ten-item cap, and one intact
  page for a single hadith longer than the target size.
- Automated evidence: backend typecheck and 73 tests passed. All 76 iOS unit
  tests passed. Five focused iOS gesture tests and four simulator UI tests
  covered the full direction and visibility matrix, velocity, cancellation,
  one-line pages, long pages, boundaries, end controls, and vertical scrolling.
  All 60 Android unit tests passed. Six Android 16 emulator tests drove the
  production pager for LTR, RTL, velocity, cancellation, a nested long-page
  scroll, boundaries, and accessibility controls.
- Runtime evidence: both installed clients opened Bukhari 57 on Volume 2,
  page 12. The Android reader moved backward to page 11 on a right swipe in LTR
  and remained on page 11 after a vertical swipe.
- Open gate: Xcode lists the paired iPhone, but the physical UI run timed out
  because the device was unavailable for preparation. Unlock and attach the
  iPhone by cable, or enable its local-network Developer Mode connection.
  `adb devices -l` reports only the Android emulator. Run the same fixture and
  installed-reader matrix on both physical devices, then record the result
  here. No R4 code has started.

### R4 session record (2026-09-09)

- Outcome: implementation and named Terra high review complete on both
  clients. The owner directed this session to proceed despite R3's
  physical-device gate still being open, so that gate remains recorded above
  and still requires its physical-device matrix.
- All 16 Sajda reference images were opened at original detail before code;
  the ten R4-mapped images drove the implemented behaviors: revealed chrome
  with expanded progress, compact thin progress while reading, source-provided
  chapter openings, minimal hadith dividers, System/Light/Paper/Dark themes,
  a focused type sheet with live preview and A−/A+ size steps, visibility
  pills, and direction-aware end controls.
- Themes: reader-scoped `ReaderPalette` (iOS environment values, Android
  CompositionLocal) resolves the F2 `ReaderTheme` preference against the OS
  appearance. Every reader surface — page, chrome, sheets, note editor —
  follows the palette; the rest of the app keeps its dark canvas. System
  follows light/dark; Light, Paper, and Dark are fixed palettes.
- Typography: Amiri, Scheherazade New, and Noto Naskh Arabic (all SIL OFL 1.1)
  are bundled on both platforms with the license text attached beside the
  binaries; records re-verified 2026-09-09 in `docs/FONT_LICENSES.md`. The
  reader settings sheet offers the four faces with a live preview and an
  A−/A+ ladder (18/22/26/30/34/40 pt). Dynamic Type and Android font scaling
  continue to govern UI text; the Arabic face uses the preference size.
- Chrome and progress: with chrome hidden, a thin top progress bar shows the
  page fraction (a11y-hidden; the expanded pill carries the description);
  revealing the chrome shows the top bar and expanded page/volume pills. Page
  turns snap under Reduce Motion (iOS `accessibilityReduceMotion`, Android
  animator-duration-scale 0).
- Boundaries and dividers: `ReaderChapterBoundaries` renders a strong chapter
  header only for source-provided `chapterName` transitions — Hadithly never
  invents a chapter. The numbered medallion became a quiet reference label,
  and hadiths separate with restrained hairlines instead of cards.
- Visibility: reader settings offers Arabic and Translation pills on both
  platforms; the store rejects hiding the last visible layer (F2 contract),
  and the UI surfaces that rule.
- Position recovery: `reanchorAfterLayoutChange` (both platforms) rebuilds
  restoration from the last stable semantic anchor against the recomputed
  layout signature after any font, size, visibility, or translation-locale
  change; the page keys its applied restoration on a generation counter so
  the re-scroll happens exactly once. Theme and direction do not touch the
  layout signature.
- Files: iOS — `ReaderPalette.swift`, `ReaderChapterBoundaries.swift`,
  `ReaderView.swift`, `ReaderSheets.swift`, `ReaderModel.swift`,
  `Theme.swift`, `ReaderPreferences.swift`, `Info.plist`, fonts under
  `Resources/Fonts/`, fixture extended with R4 variables; Android —
  `Theme.kt`, `ArabicTypefaces.kt`, `ReaderChapterBoundaries.kt`,
  `ReaderScreen.kt`, `ReaderViewModel.kt`, `ReaderPreferences.kt`,
  `ReaderTypographicFixture.kt`, `MainActivity.kt`, fonts under `res/font`
  plus `assets/font-licenses/`.
- Tests: backend untouched (no schema, API, or migration change). iOS 86/86
  unit tests (10 new in `ReaderR4Tests`) and 5/5 UI tests including the new
  `testR4LanguageThemeAndAccessibilityMatrix` (en/ar/ur × four themes with
  revealed chrome, compact chrome, and large-content cases) on the Adat
  iPhone 17 Pro simulator. Android unit tests pass with JDK 21 (8 new in
  `ReaderR4Test`) and the R3 instrumentation suite passes on the hadithly
  emulator. A screenshot matrix (fixture-driven, 3 languages × 4 themes per
  platform) was captured locally; it exposed and fixed one real defect — the
  fixture translation text relied on the default label color and was
  invisible on light backgrounds.
- Security and external state: no new identity, network, or AI surface; all
  preference mutations still flow through the F2 stores and derive identity
  from Clerk on the backend. No production, dashboard, credential, or store
  state changed; development Convex was untouched.
- Terra review repair (2026-09-09): Android reader settings now scroll at
  large font scales; visibility, theme, font, and language choices expose
  toggle/radio semantics to TalkBack; both clients provide an explicit
  screen-reader action to reveal hidden chrome; the duplicate Android
  reference line was removed; and `UIAppFonts` now registers all three iOS
  Arabic faces rather than silently falling back to the system face. Touch
  targets for iOS chrome and type steps meet 44 points and Android type steps
  meet 48 dp.
- Review evidence: iOS 86/86 unit tests and its 12-case R4 language/theme
  fixture matrix passed; Android debug unit tests and 6/6 emulator
  instrumentation tests passed. The iOS app bundle was inspected to confirm
  the three `UIAppFonts` entries. A direct Android Urdu/Paper fixture launch
  exposed the expanded progress, source-provided chapter title, Arabic, Urdu
  translation, and logical page controls in the accessibility hierarchy. The
  unrelated live Phase 4 translation UI test still cannot load a stored
  translation; its five reader fixture tests passed.
- Blockers and next: R3's physical-device matrix remains open as recorded.
  Next allowed session: R5 only after the owner confirms the R3 gate.

### R5 session record (2026-09-09)

- Outcome: implementation complete on backend and both clients. The owner
  directed this session to proceed while R3's physical-device gate is still
  open, so that gate remains recorded above and still requires its
  physical-device matrix.
- All 16 Sajda reference images were opened at original detail before code;
  only the R5 mapping was applied: `contents from menu.PNG` (navigable
  contents sheet with progress context, minus Quran-only Surah/Juz grouping),
  `context menu when holding ayah to do actions.PNG` (long-press actions
  without a permanent toolbar, minus Play Ayah and Ask Siri), and `menu
  open.PNG` (quiet compact menu, minus audio/search rows). The three H3
  private-saved references were reviewed in orientation only.
- Backend (pushed to development Convex `festive-cobra-664`; production
  untouched): `lib/sunnahNow.ts` gains source-provided `ChapterOutlineEntry`
  values and a pure `aggregateVolumeOutline` (volume order, counts, and
  first-seen titles preserved; hadiths without chapter identity still count
  toward the volume; nothing is synthesized). `collectionOutlines` schema and
  `upsertOutline` accept the optional per-volume `chapters` array; old cached
  outlines still validate and `getCollectionOutline` rebuilds once when the
  chapters key is missing. `resolveCanonicalLink` returns optional `volumeId`,
  `chapterId`, and `chapterName` canonical targets. New pure
  `formatCanonicalHadithUrl` builder (throws on malformed input; drops
  unsupported locale params instead of sharing them silently).
- Live backend proof: Bukhari outline rebuilt on dev — 97 volumes, 3,512
  source-provided chapters (English titles with Arabic titles where the
  provider supplies them). `resolveCanonicalLink` for Bukhari 57 returns
  `volumeId 2`, `chapterId 42` with its source chapter name.
- iOS: the permanent per-hadith action row and inline Suggest/Report text row
  are gone. Each hadith block has a native `.contextMenu` titled with its
  reference and a quiet trailing ellipsis (`reader.moreActions`, 44pt,
  secondary tint) opening a native `Menu` with the identical actions:
  Bookmark, Favorite, Note, Copy, Share (ShareLink with only the canonical
  URL), plus secondary Report (only when a loaded non-English translation
  exists) and Suggest Translation (existing sheets/flows reused; guests keep
  the sign-in notice). VoiceOver custom actions expose all seven on every
  block. Contents sheet lists volumes that expand to source-provided chapters
  (title, count, Arabic subtitle) plus a jump-to-reference field: well-formed
  numbers navigate the R2 target path (same stale fallback as canonical
  links); malformed input shows an inline error and keeps the sheet open.
  `ReaderShare` owns the URL builder (round-trips through
  `CanonicalHadithLink.parse`) and the copy formatter (visible Arabic and/or
  translation, `— collection · Hadith id · source` line, `· AI translation`
  suffix only for AI text, never the URL). Pre-R5 outlines without chapters
  render volumes exactly as before.
- Android: same behavior through native Compose patterns — `combinedClickable`
  long-press and a 48dp quiet overflow open one shared `DropdownMenu`;
  TalkBack custom actions mirror the menu; copy via ClipboardManager and
  share via `ACTION_SEND` chooser carry the specified payloads; contents
  bottom sheet, chapter jump, and back-compat match iOS.
- Tests: backend typecheck clean, 81/81 tests (8 new: chapter aggregation,
  URL builder, resolver targets). iOS 99/99 unit tests (13 new in
  `ReaderR5Tests`) plus `ReaderR5UITests` 5/5 and `ReaderPagingUITests` 5/5 on
  the Adat iPhone 17 Pro simulator. Android 80/80 debug unit tests (12 new in
  `ReaderR5Test`) plus `ReaderR5SheetTest` 7/7 fresh on the hadithly emulator
  (contents chapters, chapter tap, jump valid/invalid, long-press and overflow
  menus, report gating) and the pager suite unchanged. The simulator screen
  recording shows the native R5 menu (Bookmark, Favorite, Add Note, Copy,
  Share, Suggest Translation) rendering over the reader.
- The unrelated live Phase 4 translation UI test fails exactly as recorded in
  R4: no stored Russian translation loads on dev, so its Report poll exhausts
  ("Stored translation never loaded"). Its R5 menu adaptation was repaired in
  passing (menu toggle-dismiss, hadith-agnostic settling, bidirectional
  search, verdict-dismissal guard); the remaining blocker is the dev content
  gap, not R5 code.
- Security and external state: no new identity, network, or AI surface; share
  carries only the F3 canonical URL; copy carries no URL and labels AI text.
  Sheets preserve exact scroll position on both clients. No dashboard,
  credential, or store state changed.
- Next allowed session: H1. This task stopped before H1.

### R6 session record (proposed 2026-09-09, owner-directed reader polish)

- Goal: make the reader feel like the Sajda references — calm page, hidden
  chrome, bottom-circle controls — without breaking R1/R2 positions, F2
  direction/visibility contracts, F1 source labeling, or the R5 action set.
- Image mapping: revealed chrome plus bottom circles from `when clicking
  anywhere … expands.PNG`; the expanding card stack from `menu open.PNG`;
  thin centered progress and divider-free text from `middle of page, progress
  bar on top, notice minimal divisions between ayahs.PNG`; adjacent page
  buttons from `end of page reader.PNG`; quiet `10:2`-style markers and
  chapter openings from `start page reader.PNG`, `translation + arabic.PNG`,
  and `new surah (could be new chapter in hadithly).PNG`; sheets and
  submenus from `settings open from menu.PNG`, `arabic fonts and size.PNG`,
  `color themes options.PNG`, and `contents from menu.PNG`.
- Slices (owner tests each slice before the next starts):
  - A (first): page density — volume corner label with hadith range,
    start-aligned text, trailing/leading narrator line, minimal `n`-style
    hadith markers, grade dot plus compact label with a tap-for-source sheet,
    chevrons beside the page number, quiet name-only chapter lines, `N
    hadiths` under volume titles. Covers owner notes 3, 7, 8, 9.
  - B (quick wins): haptic on tap-toggle only, hidden native scroll
    indicators, pills moved to the top (static content).
  - C: note 1 — thin dynamic neutral page bar when focused; two filling pills
    at the top when unfocused; no green, no full-width, no mid-screen bar.
  - D: note 2 — no top header; bottom-left back circle, bottom-right menu
    circle expanding upward; scroll or menu-open collapses to focused.
  - E: note 4 — card-stack menu aesthetic plus settings, contents, theme,
    and font subviews in the Sajda pattern (Quran-only modes rejected).
  - F: note 5 — interactive track-the-finger paging with mid-gesture cancel
    (iOS moves to a native paging container; Android pager tuned).
  - G: note 6 — cross-volume swipe and end-of-volume next/previous volume
    actions.
- Owner corrections round 2 (2026-09-09, resolved): page navigation is TWO
  bottom pills — previous and next neighbor page numbers in the Sajda `209
  Page` style — not one centered cluster. At volume edges the pills show the
  neighboring volume's full localized name (`‹ Volume 1`, `Volume 3 ›`) and
  both pills and swipe cross volumes (first page of next / last page of
  previous, with loading state on first fetch). The narrator shows in every
  mode: with the translation in mixed mode, above the Arabic and RTL-aligned
  in Arabic-only mode. Volume references always use full names, never bare
  numbers. Slice B keeps haptic plus hidden scroll indicators; pills-to-top
  is dropped in favor of the bottom pills.
- Owner confirmations (2026-09-09, resolved): Arabic keeps RTL shaping with
  start alignment (never LTR glyphs); the source name leaves the page but
  stays one tap away on the grade label (copy/share keep full source lines);
  the R5 ellipsis is deleted with no visual replacement — the sighted path
  is long-press only, and VoiceOver/TalkBack custom actions are the
  screen-reader equivalent. `menu open.PNG`'s bottom-right stack is the only
  menu: location card, Bookmarks and Notes, Settings, a bottom action row
  (bookmark/note for the positioned hadith; no playback, search stays
  deferred), and X dismiss. Its bookmark acts on the positioned (R2 anchor)
  hadith. Slice A builds on both apps together.
- Gate: R5's action set unchanged and reachable, positions survive every
  restyle, shared links still pass F3 routing. Stop before H1.
- Progress 2026-09-10: Codex implemented the round-2 corrections plus slices
  C, D, F, G on both apps (`80d21d2` two-pill volume paging, `eacd5ad`
  boundary swipe, `c707dee` wider end controls, `61f775b` bottom chrome,
  `a6d8c72` positioned menu actions and drag paging). Repair pass: two stale
  UI expectations updated to the new chrome (pill labels, menu-path
  contents), dead top-bar and bottom-pill chrome deleted on both apps,
  location card wired to contents, Phase4 language path moved to the menu.
  Evidence: backend 81/81, Android 105/105 unit plus 19+7+7/33
  instrumentation on the hadithly emulator, iOS 127/127 unit plus R6A 17/17,
  paging 5/5, and R5 live 5/5 on simulator. The Phase4 live test still stops
  at the recorded dev-content gate (no stored Russian translation), with the
  menu-path language switch verified working. `docs/R6_READER_VIDEO.md`
  holds the frame-by-frame Sajda recording notes for context-less models.
- Fixes round 3 (2026-09-11, owner video `ScreenRecording_09-11-2026
  01-56-24_1.MP4`, 197 s: Sajda reference plus Hadithly defects): (1)
  axis-locked drag paging with pre-rendered neighbor pages; (2) Arabic
  narrator line (`narratorAr`, RTL) in Arabic-only mode, volume/chapter names
  follow the visible layers; (3) source truth: provider English is
  Sunnah.now, never Sunnah.com; (4) any scroll collapses to focused (no
  haptic) and closes the menu; (5) tap-toggle focus plays haptic, scroll
  never does; (6) focused thin narrow dynamic page bar below the notch,
  unfocused static volume bar plus thicker page bar, no mid-screen bar;
  (7) prefetch outline plus first page on Library/Home/Saved entry and
  adjacent volumes in the reader; (8) menu restyle to the Sajda order
  (Contents, Bookmarks and Notes, Settings, Bookmark plus functional
  English-text Search), bookmark placement choice, filled state, chevron-left
  back; (9) green note indicator by the hadith label; (10) Sajda-styled
  contents, settings, search-results, and reader Bookmarks and Notes sheets.
  Search contract (new public query): `hadiths:searchEnglish { text,
  collectionSlug?, limit? }` returns `[{ hadithId, canonicalId,
  collectionSlug, providerHadithId, referenceDisplay, snippet }]` over
  cached English text only.

### H1 Home and reader-polish completion (2026-09-13)

- Outcome: Today keeps one tappable authenticity source-and-scope label with
  its grade dot. The label opens the existing native source sheet. The daily
  card no longer repeats a translation provider line. Home now presents up to
  three private Continue Reading cards and the seven collections as full-bleed
  horizontal rails. Both rails use the same wordless, code-native collection
  covers as Library.
- Library: both clients default to a two-column cover grid and provide one
  direct grid-or-list toggle. List rows reuse the cover treatment and show a
  collection number, full collection name, and an empty progress slot. This
  changes no progress data, no progress calculation, and no backend contract.
  H2 remains unopened.
- Reader: a first visit now scrolls to the actual page-top header. Android
  counts the header as a LazyColumn item before resolving an R1 or R2 hadith
  target. iOS resets a page without a target or cached offset to its header.
  Existing cached offsets and R1/R2 target restoration keep precedence.
- Evidence: backend `npm test` passed 96 tests and `npm run typecheck` passed.
  Android JDK 21 `testDebugUnitTest assembleDebug` passed. iOS `xcodegen
  generate`, build, `TodayTests` 3/3, `ReaderR6Round3Tests` 34/34, and the focused
  `ReaderR6AUITests/testFreshVolumePageShowsItsHeaderAboveTheFirstHadith`
  passed on the current iPhone 17 Pro simulator. Android unit coverage adds a
  fresh-page header index regression. Real iOS and Android screenshots showed
  the Home rails, the source sheet, Library grid and list, Urdu translation,
  Arabic-only reading, and a fresh reader page with its volume header visible.
- External state: no backend file changed, so no Convex deployment ran. No
  dashboard, credential, store, or progress semantic changed.

### H2 Library progress and cover completion (2026-09-13)

- Library now reads a private, platform-neutral progress summary from Convex.
  The summary combines a source-outline count with the reader's latest
  semantic anchor. It returns unopened, in-progress, completed, stale, and
  unavailable states. Guests receive only public count state.
- The generated collection covers are bundled on iOS and Android. Each cover
  carries its collection name and distinct restrained Islamic geometry.
- Reader repair: zero-offset scroll snapshots no longer act as hadith-anchor
  restores. A new page therefore lands at its actual header. Nonzero cached
  offsets and explicit R1/R2 targets still win.
- Evidence: development Convex deployed successfully. A live guest query
  returned all seven source-outline totals. Backend typecheck and 96 tests,
  Android JDK 21 unit tests and debug build, and focused iOS reader and Today
  tests passed. The Android emulator showed the updated Daily label, generated
  covers, unopened progress state, and the next reader page at its true top.

### H3 Saved migration, guest folders, and proof (2026-09-13)

- Saved now has one canonical `(user, hadith)` record with independent
  bookmark, favorite, and note facets. The rollout query folds those records
  together with the three legacy tables, so shipped rollback clients can keep
  reading their existing projections while current iOS and Android callers use
  `listSavedSnapshot`. Reading progress remains the independent second
  subscription.
- Guest stores preserve their existing bookmark, favorite, note, and progress
  data. iOS adds SwiftData folder and membership models; Android adds defaulted
  JSON fields, so old local stores decode as an empty-folder state. A merge
  includes folders and folded Saved items, unions facets, chooses the newest
  note, preserves an existing server folder when the guest item is unfiled,
  and clears local data only after the mutation succeeds.
- Folder names are NFC-normalized, trimmed, limited to 64 Unicode scalar
  values, and reject control characters. Ownership is checked on assignment,
  deletion, and restore. Deletion unfiles material and returns an undo receipt;
  undo restores only memberships that have not moved since deletion.
- Evidence: `npx convex dev --once`, backend typecheck, and 98 backend tests
  passed. The deterministic representative payload fixture measured 1,433
  UTF-8 bytes for the three legacy Saved streams and 1,347 bytes for the
  unified snapshot, a 6.0% reduction. It also proves that progress is not in
  the Saved payload. iOS simulator build and `GuestMergePlannerTests`, plus
  Android JDK 21 unit/debug build, passed. Android instrumentation compiled
  but could not run because no Android device was connected.

### H3 Saved interaction refinement (2026-09-14)

- The global Saved destination and the reader's Bookmarks & Notes sheet now
  use one native Saved row per platform. The row body opens the exact hadith,
  facet icons remove only their facet, the folder button changes membership,
  and the chevron expands an inline preview. Rows retain saved-time metadata
  and show folder names only in the all-folders scope.
- Folder names select on tap and expose deletion on hold. Folder and facet
  removals use compact top undo notices. Bookmark, favorite, and note removal
  asks first by default; readers may choose `Don't ask again` and can restore
  the confirmation in Settings. Undo calls an idempotent facet-restore
  mutation rather than toggling stale state.
- Saved row context menus now include move, remove, copy, share, and suggest
  translation actions in both Saved surfaces. Daily Hadith matches the reader
  bookmark, favorite, note, copy, share, and suggestion action set; reporting
  remains absent when Daily has no reportable translation identifier.
- Evidence: development Convex deployed; backend typecheck and 98 tests passed.
  The full iOS unit suite, focused Saved shortcut UI test, and simulator build
  passed. Android JDK 21 unit tests, debug and instrumentation builds, and all
  51 emulator instrumentation tests passed, including the shared-row hit-target
   and preview fixture.

### Cross-device private sync follow-up (reported 2026-09-30)

- The owner signed into the Android emulator with the same account used on
  iOS. Android reported a guest-data merge, but the account's existing iOS
  reading progress and Saved entries did not appear. Reproduce with two
  signed-in devices, inspect the owned backend progress and Saved rows plus
  both clients' subscriptions and merge ordering, then verify restoration in
  both directions. This is a separate follow-up; it does not expand E1.

### S1 Settings and profile completion (2026-09-17)

- Settings is now a grouped root (account, reading, library, general,
  danger) with eleven finished destinations on both clients: profile,
  appearance, app language, hadith translation, reading & type, offline
  storage, notifications, subscription, privacy & data, help & support, and
  about & legal. Every row navigates or performs a real action; the
  signed-out root keeps the guest card and hides profile-only rows.
- Profile shows the Clerk avatar (AsyncImage on iOS, initial badge on
  Android), editable first/last name and username, and read-only email.
  iOS adds change-photo via `setProfileImage`; Android has no Clerk photo
  API in its SDK, so the avatar stays read-only there.
- Appearance, languages, direction, visibility, Arabic font ladder, size
  slider with preview, and the Saved confirm-removal toggle all reuse the
  F2 stores. Subscription shows tier, quota use, and expiry from
  `users:getCurrentUser`, with plans (quota paywall), restore, and store
  management actions. Offline shows real cache size, a clear-cache action,
  an O2 locked notice with an explainer sheet, and a system-storage entry;
  no dead placeholders.
- New identity-scoped `users:exportCurrentUserData` query returns only
  portable data (account summary, preferences, Saved folders/items joined
  to canonical hadith identity, reading progress, legacy rows, own
  submissions). iOS gates export behind device biometrics/passcode plus a
  valid Clerk session; Android uses an explicit confirm plus a system
  save dialog and asserts the forbidden fragments. Deletion keeps its
  separate store-subscription warning on both platforms.
- The admin queue is out of both consumer apps: iOS `AdminReviewView` and
  Android `AdminReviewSheet` deleted, `canModerate` subscriptions removed,
  and the Phase 4 UI flow now asserts the review entry is absent (E4 owns
  the secured exception tool).
- Evidence: development Convex deployed; backend typecheck and 102 tests
  passed (4 new export isolation tests). iOS 174/174 unit tests (8 new
  S1) and the new signed-out `SettingsS1UITests` navigation matrix (10
  destinations) passed on the iPhone 17 Pro simulator. Android JDK 21
  155/155 unit tests (8 new S1) passed; debug build installed on the
  hadithly emulator showed the Settings root and Offline destination with
  a real cache size. No production, credential, or store state changed.
- Next allowed session: O1. This task stopped before O1.

### O1 offline dump manifests (2026-09-18)

- Outcome: complete. Versioned per-collection base dumps and separate
  live-default translation packs generate reproducibly, publish through
  Convex storage, and expose the plan's manifest contract (schema version,
  content version, byte size, SHA-256, minimum app version, generation
  time, license record, compatible packs). iOS and Android add decoders
  and fixture validation only; O2 owns download UI.
- License (verified then shipped): the invite email and docs.sunnah.now
  state the project is MIT-licensed and "free to use locally"; the
  database README states its files "can also be used for offline use
  cases" with versioned release dumps. The data repo itself carries no
  SPDX file (GitHub `license: null`), so `recordSunnahNowLicense`
  records `verified` with `permitsDisplay` + `permitsOfflineDistribution`
  true and `permitsRedistribution` false, never overwriting a later
  verified row. E3 owns production-grade confirmation.
- Backend: `lib/offlineDumps.ts` (pure canonical JSON, dotted-id order,
  fail-closed row/pack/manifest validators, `assertManifestForBytes`
  activation gate); `offlineArtifacts` table; public `getBaseManifest`,
  `getPackManifest`, `getOfflineManifests`; Node
  `actions/offlineDumps:generateCollectionDump` (hash-then-store, skips
  storage on identical content version, skips empty packs). New
  `translations` index `by_language_status_default` scopes packs to live
  defaults; history stays in Convex, out of the dumps.
- Fail-closed: missing/unverified license, duplicate provider IDs,
  invalid grades, bad references (slug, id shape, cross-collection rows,
  unknown volume/chapter, empty Arabic), and re-serialization drift all
  throw `OfflineDumpError` before any bytes publish.
- iOS: `Core/Offline/OfflineDump.swift` (Codable + strict `init(from:)`,
  CryptoKit activation gate). Android: `core/offline/OfflineDumps.kt`
  (@Serializable + `MessageDigest` gate). Both mirror the backend
  fixtures; no UI changed.
- Evidence: backend typecheck clean, 126/126 tests (24 new); iOS 184/184
  unit tests (9 new) on the iPhone 17 Pro (26.2) simulator; Android
  164/164 unit tests (8 new) with JDK 21. Dev `festive-cobra-664`
  deployed: two identical Bukhari generations returned identical
  `contentVersion`/`sha256` (`06ffe29c…`, second run `reused: true`);
  the public manifest serves a download URL whose bytes match size and
  hash (1,544,910 bytes, 635 hadiths, canonical order, verified license
  embedded). No production, credential, dashboard, or store state changed.
- Behavior note: the verified dev license flips the F3 fallback to
  `text.visible: true` on development — the trigger F3 designed for.
  Production is untouched and still suppresses text.
- Next allowed session: O2. This task stopped before O2.

### O2 download and update offline collections (2026-09-18)

- Outcome: complete. Both clients manage base-dump and translation-pack
  downloads through the same verify → stage → migrate-check → activate
  pipeline: size estimates from manifests, doubled-bytes storage preflight,
  progress, pause/cancel/retry, Range resume where the server honors it,
  checksum + license + schema + pack-compatibility gating, atomic pointer
  flip, previous-version retention with pointer rollback, stale/update
  badges, per-collection deletion, and a Wi-Fi-only toggle. The previous
  copy stays readable until the replacement and the Saved/R1 anchor check
  pass. Deleting a download removes files only. Choices stay device-local
  (registry under app files, never synced or exported). No backend change;
  manifests come from the O1 `getOfflineManifests` query.
- iOS: `Core/Offline/OfflineModels.swift` (state, registry, semver,
  server-mirrored chunking, dotted-id order), `OfflineDownloader.swift`
  (URLSession foreground transport with 206-append/200-restart),
  `OfflineStore.swift` (registry, boot reconcile, run-generation guard,
  anchor-gated activation, reader fallback). `AppEnvironment` owns the
  store with a subscribe-first-emission manifest provider and per-slug
  Saved/R1 anchor providers. `ReaderModel` falls back to the active dump
  (outline + content-sized pages + single-hadith jump) only when a fetch
  throws. `OfflineStorageView` replaces the locked notice with per-row
  actions and storage accounting.
- Android: `core/offline/OfflineModels.kt`, `OfflineDownloader.kt`
  (HttpURLConnection, Range resume), `OfflineStore.kt` (same pipeline,
  StateFlow revision for recomposition), `ConvexRepository`
  `getOfflineManifests`, `HadithlyApplication` wiring with the same anchor
  providers, `ReaderViewModel` fallback, `SettingsScreen` rows.
- Repair found by tests, fixed in session: (1) a cancelled run's catch
  resumed after `retry` re-queued and clobbered the new run — both stores
  now carry a run-generation guard; (2) `.accessibilityIdentifier` on the
  iOS row container hid its buttons from XCTest — rows use
  `.accessibilityElement(children: .contain)`; (3) Android collected the
  store revision StateFlow without reading it, so the screen never
  recomposed after refresh — the destination now keys on the revision.
- Evidence: backend untouched. iOS 195/195 unit tests (11 new
  `OfflineStoreTests`: happy path, corrupt update, missing anchors,
  pause/resume, reconcile, rollback refusal, app-update block, delete,
  chunking, dotted order, corrupt-registry rebuild) on the iPhone 17 Pro
  (26.2) simulator; Android 176/176 unit tests (12 new
  `OfflineStoreTest`, incl. incompatible-pack refusal and the
  generation-guard regression) with JDK 25 (JDK 21 unavailable on this
  machine; AGENTS.md still names 21). Simulator UI test
  `OfflineStorageUITests` renders all seven rows and completes a live
  1.5 MB Bukhari download → activation on dev (40 s). Emulator drive of
  the installed debug build: offline screen renders with live manifest
  sizes, a no-manifest Download degrades to its blocked notice, and a
  live Bukhari download activates in ~15 s ("Downloaded", header usage
  1.5 MB). No production, credential, dashboard, or store state changed.
- Transport note: downloads run in the foreground with resume; iOS
  suspends work in the background and Android may doze it — an
  interrupted run reports `paused`/`failed` and resumes, never activating
  partial bytes. A background URLSession/WorkManager upgrade stays
  optional.
- Repair pass (2026-09-18, owner report: only Bukhari downloadable;
  offline Bukhari open hung). Three root causes, all fixed on both
  clients with regression tests: (1) dev had published only the Bukhari
  dump — Muslim generation failed fail-closed on provider id "0"
  (the Muqaddimah, real content). The dump id pattern is now
  `^[0-9]{1,12}(\.[0-9]{1,12})*$` in backend/iOS/Android, matching R1
  (F3 links stay strict); all seven base dumps are published on dev
  (1.5–8.6 MB). (2) One shared run task/job meant a second collection's
  download cancelled the first — runs are now per-slug. (3) A hung
  network call stranded the reader on a spinner forever and, on Android,
  an offline open crashed in `saveProgress`: offline pages claimed the
  dump's `od1:` version, violating the R1 `cv1:` contract. Fetches now
  race a 10 s bound into the existing offline fallback, and offline
  pages carry legacy wire values (semantic anchors still restore
  exactly). Emulator airplane-mode proof: Bukhari 1 renders offline with
  Arabic, zero fatals. Evidence: backend 126/126, iOS 199/199 unit plus
  the live-download UI test, Android 179/179 unit. No production, credential,
  dashboard, or store state changed.
- Repair round 2 (2026-09-18, owner report: single-collection downloads;
  offline open still infinite). Findings: (1) Pack choice was already
  preferred-locale-only (manifests fetched for `translationLocale`, one
  pack row per collection, stale-pack badges) — no change; dev holds no
  live translations so packs stay unit-covered only. (2) The remaining
  hang did not reproduce on current builds: Android airplane-mode and
  stalled-server opens render Bukhari offline with zero fatals, and a
  new iOS single-launch UI test (`-forceOfflineReader` DEBUG hook:
  download online, then read offline in the same launch) renders the
  dump with Arabic and no spinner — the earlier stall-test failure was
  a methodology flaw (container churn across invocations left no dump,
  plus an xcconfig `//`-comment quoting bug in the test setup). The one
  genuine hang vector left was the download path itself — manifest
  fetches had no bound, so a stalled subscription queued forever; both
  stores now race manifest fetches against a 15 s bound into the
  existing failed-with-retry path. If the owner still sees a spinner,
  the running build predates the 10 s reader bound — rebuild/reinstall
  and retest. Evidence: backend 126/126, iOS 199/199 unit plus both UI
  tests, Android 179/179 unit. No production, credential, dashboard, or
  store state changed.
- Repair round 3 (2026-09-18, owner still saw the spinner on iOS).
  Reproduced on the owner's physical iPhone 16 Pro with a true hanging
  server (local stalling listener, app pointed at it): `loading=true`
  past 90 s with the dump present — the 10 s task-group timeouts never
  fired on-device although they always fire on the simulator. Root
  cause: on a stalled network every in-flight Convex call can pin a
  cooperative-pool thread, and the iPhone's 6-thread pool can wedge so
  hard that Swift timer tasks never run (the simulator's bigger pool
  always survived, which is why this never reproduced there). Fix: a
  pool-independent `OfflineProbe` (URLSession, own threads, 3 s bound,
  30 s TTL) runs before every reader fetch and manifest fetch; when the
  backend is unreachable the reader serves the dump (or fails fast with
  an offline message) without ever issuing the hung call. The 10 s
  task-group bounds stay as backstop. Proof on the physical device:
  plain open against the stalled server renders the dump in ~20 s
  (previously infinite); DEBUG-only `-forceOfflineReader` UI test
  (download online, read offline in one launch) passes on-device;
  200/200 iOS unit, 179/179 Android unit. Android needed no change
  (its `withTimeout` rides a dedicated scheduler and was proven twice
  on-device). Secrets restored on both platforms; the owner's phone
  was left with the fixed production build installed. No production,
  credential, dashboard, or store state changed.
- Next allowed session: N1. This task stopped before N1.

### N1 translated exact-target notifications (2026-09-18)

- Outcome: implementation complete on backend and both clients. The
  physical-device gate remains open: a physical iPhone (`alimkhan`) was
  visible to xcodebuild during this session and the Android FCM re-test
  against `hadithlyapp` is still deferred, so the locale, DST, zone-change,
  denial, retry, duplicate, stale-target, approved, and AI-label cases must
  still pass on physical devices before W1.
- Model decision (owner-confirmed): notification service generation stays
  on **Gemini 2.5 Flash-Lite** paid tier (already wired, strongest cheap-tier
  multilingual, N1 outputs are globally cached so cost is negligible either
  way). **Qwen3.7 Flash via OpenRouter** ($0.03/$0.13 per 1M, 201 languages)
  is the evaluated fallback, decided by a kk/ur/sw fixture plus L1
  native-speaker review. No second provider inside N1. Medium models
  (GPT-5 mini, Claude Haiku 4.5) and Kimi K3 are overkill for globally
  cached output; DeepSeek V4 Flash is cheaper but weaker on Swahili/Bengali-
  class pairs with peak/off-peak billing; GLM free tier fits dev only.
- Approved = AI-approved: resolution is live `official` default first, live
  `gemini_ai` default second (AI-approved at generation time), one quota-free
  ungrounded service generation third (globally cached via
  `cacheGeminiTranslation`, no quota event). No community/admin gate in the
  notification path. Unresolved content skips with an observable reason;
  Arabic-only or wrong-language bodies are never sent.
- IANA decision (owner-confirmed): fresh registrations hard-require the IANA
  zone; `tzOffsetMinutes` stays read-only for one release. The backfill
  never invents a zone from an offset (one offset maps to many DST regimes);
  zone-less rows skip observably as `missing-timezone` until the client
  re-registers. Stale-token decision (owner-confirmed): delete on the first
  permanent rejection (APNs 400/410, FCM UNREGISTERED/INVALID_ARGUMENT),
  bounded retry (3 attempts per local date, 2^n-minute backoff capped at 4h)
  for transients, full-run stop on 429, plus 30-day unseen purge.
- Backend (deployed to development Convex `festive-cobra-664`; production
  untouched): `lib/notifyContent.ts` (buckets, IANA clock, due selection,
  error classes, labeled payload builder); `pushTokens` gains `timezone`,
  `uiLocale`, `translationLocale`, `deliveryBucket`, retry fields,
  `lastError`, `lastSeenAt` plus the `by_enabled_bucket` index; the 15-min
  cron scans 96 indexed buckets in bounded pages (cap 500 sends/run),
  picks one daily hadith per timezone, resolves one translation per
  (hadith, locale), and returns `skippedReasons`. `migrateN1PushTokens`
  backfilled the one dev row (second run: 0 migrated / 1 unchanged); a live
  dev cron run returns clean with no providers configured there.
- iOS: registration, settings save, and locale-change sync upload IANA zone
  plus both locales; foreground banner, background/terminated routing via
  the existing canonical boundary (volumeId/locale/ai keys ride along).
  Android: same profile via `DevicePushProfile`; notification parsing
  extracted to pure `notificationHadithTarget` for cold/warm intents; FID
  targeting re-verified as FCM's recommended path (legacy offset kept
  read-only for one release).
- Evidence: backend typecheck clean, 159/159 tests (33 new: buckets,
  DST fixture, due/idempotency, retry bounds, error classes, approved-first,
  AI label, no-Arabic-fallback, permanent-delete, backpressure, migration
  idempotency); iOS 204/204 unit tests (4 new notification-target tests) on
  the iPhone 17 Pro (26.2) simulator; Android 184/184 unit tests (5 new)
  with JDK 25 (JDK 21 unavailable on this machine; AGENTS.md still names
  21). No production, credential, dashboard, or store state changed.
- Live-device repair (2026-09-19, owner report: no notification at the set
  time): the client's push row was perfect (IANA zone, bucket, locales) —
  dev Convex simply had no APNs credentials, so the cron early-returned.
  With owner confirmation, the D1 key MU78HDD896 (Sandbox & Production) was
  installed into **dev only** with `APNS_ENVIRONMENT=sandbox`. The first
  live send then exposed a real latent bug in `lib/apns.ts`: DER signatures
  with a padded r/s integer (~75% of P-256 signatures) crashed
  `derSignatureToRaw` (`targetStart out of range`); D1's smoke test had
  passed on a 25% lucky signature. Fixed by stripping the DER leading zero
  (new `apns.test.ts` verifies 50 converted signatures; pre-fix code fails
  it), redeployed, and the matured retry sent live: `sent: 1` to the
  owner's iPhone with Apple-accepted delivery. Owner confirmation of
  on-phone receipt and exact-target open is the remaining gate item.
- Copy repair (2026-09-19, owner review): the title joined collectionName +
  referenceDisplay, but provider displays already read "Collection · Hadith
  N" — the collection appeared twice. The builder now uses the display
  as-is when it already contains the collection, prefixing only otherwise.
  The AI body label stays (product rule 3; removing it needs an explicit
  owner override of the rule, currently not given).
- Secret-handling incident (2026-09-19): `npx convex env list | cut -d= -f1`
  printed the PEM body and key fragments because multiline values contain
  no `=`. The MU78HDD896 private key and GEMINI/SUNNAH fragments entered
  the local AI transcript. Same self-contained situation as the waived
  2026-09-03 exposure; rotation is the owner's call. Never use bare
  `env list` for name checks — see the mistakes list.
- Next allowed session: physical-device matrix, then W1. This task stopped
  before W1.

### W1 and W2 widget verification follow-up (2026-09-24)

- The native Daily Hadith and Continue Reading widgets are present in
  `41ce3e7`. `96576e1` removes hadith excerpts from Continue Reading caches,
  clears old cache keys, and localizes its reference and progress copy for
  English, Arabic, and Urdu. The app still resolves a widget tap from the
  current private R1 position, rather than storing that position in the widget.
- Backend scope: no new widget API. E1 work remains separate from the widget
  payload. iOS app and extension builds passed, as did the focused widget
  snapshot and route tests. Android unit tests and debug assembly passed.
  The installed Android Continue Reading widget visibly showed its Arabic
  no-progress state on the `hadithly` emulator. The old excerpt field is absent
  from both snapshot shapes.
- Open W1/W2 gate rows: installed iOS locked rendering and exact nonzero-offset
  restoration; synced widget display; no-progress first-install on iOS; and
  offline and deleted-download behavior on both platforms, plus iOS stale
  behavior. The host's
  Xcode 27 setup has no controllable Simulator app window, but XCTest can drive
  SpringBoard. The Android reader's immediate fetch timeout was fixed in
  `65e4fb8`. The N1 and R3 physical-device gates above remain open. Neither
  widget is marked fully passed by this record.
- On 2026-09-25, an installed Android Continue Reading widget displayed an
  Arabic guest-progress fixture with reference and hadith ordinal, then
  returned to its Arabic no-progress state when that progress was deleted.
  `ContinueWidgetRuntimeTest` checked the live launcher text and the device
  cache; it passed after fixing a Glance composition that kept an old visible
  snapshot after the cache was cleared. The app-wide collection-summary
  subscriber now retries after a closed Convex channel instead of crashing the
  process. Android assembly, unit tests, and the installed-widget test passed;
  iOS app build and unit tests passed. The iOS reader UI test reached the
  collection but failed at `OfflineFetchTimeout`; direct development Convex
  outline and page calls each took about three to four seconds. Android's
  installed reader now opens through the app, and its guest evidence sheet
  correctly requires sign-in. This does not close the remaining W2
  live-device cases above.
- The installed Android widget also displayed progress created by reading
  Bukhari in the app, with Arabic reference and `Hadith 1 of 7277`. Its tap
  opened the reader. A nonzero semantic position (`normalizedOffset` about
  `0.50`) exposed a reader lifecycle save that reset the position to zero;
  both native readers now prefer their last stable scroll anchor when saving
  on close. On Android the stored offset remained `0.505` after the next
  widget tap. A later tap on the same installed widget visibly reopened the
  reader at the saved hadith content near the chapter boundary, and the
  private position still recorded `0.505`. Android guest semantic restoration
  now has device evidence; iOS, synced progress, lock, stale/offline, and
  deleted-download cases remain open.
- On 2026-09-27, `W2WidgetGalleryUITests` used SpringBoard on the iPhone 18 Pro
  iOS 27 simulator to open Hadithly's WidgetKit gallery, select and install
  Continue Reading, and read its populated guest reference and progress from
  the home-screen accessibility tree. A widget tap opened a rendered Bukhari
  reader page. The gallery and populated tap route now have installed-device
  evidence. A second run on a newly created empty simulator reached the widget
  picker but Xcode stalled there for ten minutes; it was interrupted and that
  test-created simulator was removed. The no-progress first-install and exact
  nonzero-offset iOS cases remain open.
- The installed Android widget also rendered a 37-hour-old Arabic guest
  position with an explicit stale-position message, then cleared the visible
  reference when that test fixture was deleted. The focused emulator test
  passed. The emulator's earlier test-created guest reading position was
  recreated through the reader after this fixture run; its widget again showed
  the ordinary Arabic reference and progress.
- On 2026-09-28, the iOS small widget dropped its gauge to give the required
  reference and progress enough width. After an app and extension build and a
  simulator install, the settled home-screen widget showed the full
  `Sahih al-Bukhari · Hadith 2` reference and `Hadith 2 of 7277` progress.

### E1 evidence intake implementation (2026-09-27–2026-10-02)

- `1b2013b` adds the owned draft and evidence-slot lifecycle, authenticated
  Convex HTTP upload route, server-side byte and file validation, private
  quarantine, expiry and orphan cleanup, legacy backfill, old-path closure,
  account deletion, and owner export. The schema and functions were deployed
  to development with `npx convex dev --once`; backend typechecking and all
  176 tests passed. The development backfill migrated two legacy proposals
  and flagged two already-live community translations; repeat runs changed
  zero rows. No E1 evidence was sent to AI or published.
- Both native apps now have a signed-in evidence form with one to three HTTPS
  links or JPEG, PNG, WebP, or PDF files, local draft recovery, upload progress,
  cancellation, retry, private status, and account-specific local storage.
  Account deletion removes that account's local draft metadata and copied
  files. Android's installed reader reached the guest sign-in gate. Native
  assembly, iOS build, unit suites, and focused local cleanup and preflight
  checks passed. The focused iOS E1 UI test reached the same guest sign-in
  sheet on the iPhone 18 Pro simulator. Earlier runs hit an intermittent
  reader `OfflineFetchTimeout`. The separate report UI check skipped because
  no stored Russian translation loaded in development; report privacy remains
  a live test prerequisite outside the E1 evidence path.
- On 2026-09-28, the iOS simulator was signed in and the live E1 form opened.
  Its first URL-draft attempt returned `Unknown hadith`: native readers send
  the canonical ID while E1 only looked up Convex document IDs. E1 now resolves
  both, including for legacy proposal lookup. The backend fix passed 177 tests
  and was deployed to development with `npx convex dev --once`. A subsequent
  iOS UI run stalled in the Xcode test runner before upload; no new development
  submission was created. Android remains signed out. Both clients now expose
  withdrawal of a private awaiting-processing suggestion. The signed-in
  upload/readback/no-publication gate and remaining native device matrix were
  still open at that point.
- On 2026-09-30, the signed-in iOS and Android forms each submitted an HTTPS
  source and restored its private awaiting-processing status. The Android
  system picker selected a 64 × 64 PNG; upload reached private quarantine.
  An iOS app-hosted test used its restored Clerk session to upload a generated
  PNG to the same authenticated HTTP route, read back its owned
  `quarantined_unscanned` slot, finalized it, and read back
  `awaiting_processing`. Backend typechecking and 178 tests, Android assembly
  and unit tests, and the focused iOS live tests passed. During these tests,
  development had no new `aiReview` or community translation: the old counts
  stayed at two reviews and two live community translations. All disposable
  test submissions and evidence were withdrawn; the development tables
  returned to two existing approved submissions, zero evidence items, and 19
  translations.
- Live testing also found that older cached hadith rows can lack a stored
  `canonicalId`; E1 now falls back to the indexed provider reference. Android
  now catches transient unauthenticated subscription failures, reactivates
  Convex from the cached Clerk session, keeps the confirmation action above
  the navigation bar, and synchronously saves the remote draft ID before
  upload. A new Android suggestion survived force-stop and relaunch, restored
  the owned private confirmation, and was withdrawn. The original Android PNG
  upload reached quarantine, but its local draft ID was lost before this fix;
  that disposable row was withdrawn through the owned API.
- On 2026-09-30, after restarting the iOS simulator, a focused UI test opened
  Files, selected the PNG, confirmed it with **Open**, and submitted it. The
  test reopened the owned private confirmation and withdrew the suggestion.
  A second focused iOS test cancelled Files and confirmed the form remained
  usable with submission
  disabled.
- On 2026-10-02, Android's system picker returned to the form on cancellation
  without adding a file. A 7.69 MB PNG displayed the progress bar and
  Cancel upload action. Cancellation left the local file for retry; submitting
  again after restoring network reached the private confirmation. The test row
  was withdrawn. Accessibility inspection found text-sized iOS action targets
  and a confirmation identifier inherited by its child button. The iOS form
  now gives actions 44-point targets, separates the status and button
  identifiers, and labels its editor and spoken upload progress; Android labels
  its progress indicator. The iOS simulator build and Android assembly/unit
  tests passed. A focused iOS accessibility UI run stalled before app launch,
  so the updated VoiceOver target tree is unverified. E1 remains open for the
  iOS progress/cancellation, account-switch, RTL, and assistive-technology
  device matrix. E2 has not started.

### E2 safe processing verification (2026-10-10)

- The owner authorized E2 while explicitly retaining E1's remaining device gate.
  E2 adds private safe HTTPS fetch, ClamAV scanning before extraction, bounded
  image/PDF OCR, untrusted text with source offsets, and coarse native processing,
  failed, infected, and Retry states. No E3 review or publication was added.
- Action-time approvals covered Google billing, a $10 monthly Cloud Run cap,
  private processor deployment, and a dedicated development invocation credential.
  The worker and invoker have no project roles; only the invoker can call the
  one-slot service. Canonical service URL and runtime readbacks are recorded in
  `docs/E2_VERIFICATION.md`.
- Typechecking and 190 backend tests passed. All 12 Linux scanner/fetch/OCR
  controls passed. Actual private-cloud requests passed IAM, scan, OCR, malformed
  PDF, private-address, HTTPS snapshot, and source-offset checks. The deployed
  Convex workflow passed owner privacy, three manual attempts, withdrawal, and
  preservation of existing records.
- Both native status tests passed. Each signed-in native integration uploaded a
  generated PNG and PDF plus an HTTPS source, observed all three items ready, and
  withdrew its disposable submission. The owner approved short-lived Clerk test
  tickets after the earlier sessions were absent; their private files were removed.
- Live testing exposed parallel jobs overrunning the single cloud slot. A Convex
  worker lease now serializes claims, retains waiting items without spending an
  attempt, schedules the next job immediately, and survives withdrawal until the
  old request completes. Both three-item native checks then passed concurrently.
- Docker was fully cleaned at the owner's explicit request. Final readback shows
  no containers, images, volumes, or build cache, and only built-in networks.
- `docs/COST_REVIEW.md` records the separate requested cost audit. September's
  free-tier limit was database I/O, mainly large progress-summary and outline
  reads. Its hypothetical Starter overage was about $0.12. No Convex upgrade,
  backend migration, or Q1 cost repair was performed.
- Stop before E3. E1's remaining device matrix stays open.

### E3 automated publication (2026-10-11)

- Confirmed E2's development pass and completed only E3. E4 has not started;
  E1 and the separate release/device gates remain open.
- Deterministic exact provenance and separate access/reuse rights gate two isolated
  independent model reviews. Both raw confidences must exceed 0.95; the exact
  boundary, ambiguous licenses, injections, contradictions, unsupported text,
  stale dependencies, abuse, and missing provenance do not publish.
- Cached source policies and exact-file permissions automatically reassess held
  contributions. No routine admin approval queue exists. Both native apps show
  private status and citations; community reader sources are tappable, stored
  English defaults render before provider English, and review scores stay private.
- 232 backend tests/typecheck, 219 iOS unit tests, two iOS UI tests, four Android
  UI tests, Android unit/build checks, 14 Linux scanner/security/OCR tests, and
  private cloud access controls passed. Both authenticated native clients uploaded
  real PNG evidence, observed OCR and automatic publication, and read the public
  default. Four actual Gemini passes used two distinct model versions.
- Updated the existing private development Cloud Run service to ready revision
  `00002-7r5` with its existing IAM, identities, 1 CPU/1 GiB, and one-instance
  limits. Temporary credential/ticket copies and synthetic fixtures were removed.
- Version 1 translation packs cannot preserve per-entry rights/attribution and
  citations. New pack exports and existing pack manifests are blocked; licensed
  base dumps remain available. O2 must add a versioned rights-preserving pack
  before its real translation-pack gate can pass.
- Two independent adversarial reviewers found concrete issues; accepted repairs
  passed regressions and both final reviews reported no findings. Details:
  `docs/E3_VERIFICATION.md`, `docs/E3_REVIEW.md`, `docs/OPEN_GATES.md`.
- The owner's app-wide direction is now automated routine content decisions,
  with optional operator exception handling. E4's prompt and future topic
  classification follow that direction. No E4 or Q1 implementation was added.

### E4 evidence lifecycle (2026-10-11)

- Confirmed E3's development pass and implemented only E4. Earlier E1, device,
  widget, sync, and release gates remain open. Q1 has not started.
- Reports, appeals, exceptions, sampled audits, source changes, and transient
  processing failures resolve automatically with bounded retries. E3's atomic
  mutation remains the sole publisher. No human approval queue exists.
- Rights changes and comparison ancestry invalidate public reads immediately.
  Native loaded translations observe availability and each permission deadline;
  unsupported installed version-1 packs cannot render stored translation text.
- Appeals derive ownership from the Clerk JWT and retain a fixed 30-day window
  per adverse decision. Successful publication ends that private window. Retries
  and appeals cannot extend it. Expiry and takedown erase sensitive content and
  retain only detached, typed audit facts.
- The optional JWT/operator CLI is outside both consumer apps. Its actions
  require a current case version and reason, and record verified identity through
  a private mapping plus immutable before/after facts. It has no publication or
  deterministic-gate waiver command.
- Local proof: backend typecheck and 257 tests, 222 iOS unit tests and three UI
  tests, 194 Android unit tests and five UI tests passed. Two independent
  read-only blast-radius reviews produced reproduced findings that were repaired
  with focused regressions. `docs/E4_VERIFICATION.md` records the details.
- The owner approved development deployment, legacy migration, and bounded real
  native checks. Two unproven legacy community publications were withdrawn;
  repeat migration changed zero rows. Development source/model checks remain
  fail-closed. Production, IAM, billing settings, and credentials are unchanged.
- The initial live challenge outputs omitted Arabic comparisons and were held.
  The request now constrains the complete comparison set; incomplete judgments
  retry within the same safety/publication gate. Both signed-in native report and
  appeal flows passed without skips. Sixteen accepted passes used 22 actual model
  calls, within the approved 24-call ceiling. Fixture setup was made idempotent;
  a premature synthetic decision was repaired through a guarded recheck.
- Fixture cleanup preserved all existing user, evidence, translation, and case
  IDs. Only permitted detached audit facts, daily admission counters, and anonymous
  global spend events remain. No ticket or credential was created or copied.
- E4 passed in development. Stop before Q1.

### Q1 rolling quotas and operating cost (2026-10-12)

- Implemented only Q1 and the owner's related read-cost repair. F1's completion
  was confirmed. At the local checkpoint, rollout and physical gates remained
  open. The approved development follow-up below supersedes that checkpoint.
  Q2 has not started. See `docs/Q1_DESIGN.md` and `docs/Q1_VERIFICATION.md`.
- Immutable global success events replace monthly user counters. Private charge
  bindings enforce five free/100 Pro new generations in a rolling seven days.
  Atomic reservations and fenced completion unify user and notification service
  generation. Cache/approved winners, failures and retries cannot double charge.
  Deletion erases private bindings and keeps anonymous global success facts.
- Both readers use one cache-only exact-locale page batch, including for guests.
  New generation is one explicit hadith action. Purchase retry resumes only
  rejected requests. Allowance/retry appears with requested content; account and
  locale transitions erase private request state. Settings has restore/manage
  without a quota display or paywall shortcut.
- Ordinary Gemini has structured output, bounded input/output, no Search, no
  repair call and no SDK retry. Numeric prompt-free token/cost telemetry settles
  a monthly server budget reservation. Unknown/abandoned calls retain it.
  Authentication, one-use bound challenges, native App Attest/Play Integrity
  verification, account/global rate/concurrency and spend caps protect admission.
- Convex cost repair materializes small collection counts and removes seven
  unused full-outline Library subscriptions on each client. The representative
  count fixture is over 100 times smaller and still produces identical progress
  after the full outlines are removed. October 10's audit attributed the earlier
  cap to database I/O, not egress. A current dashboard refresh needed sign-in;
  no post-rollout bill saving is claimed.
- Local proof: backend typecheck and 292 tests; iOS 224 local unit tests plus
  four Q1 UI tests on iPhone 18 Pro iOS 27; Android 195 unit plus three installed
  Q1 UI tests on `hadithly`, Android 16, JDK 21. The two unrelated E2/E3 live iOS
  tests remain opt-in and were skipped. Q1 tests have no skips. Independent reviews
  reproduced permission/source/proof races and stale native allowance state;
  accepted repairs are covered by actual regression checks.
- At the initial checkpoint, no live deployment, migration, cloud/credential/billing setting, paid Gemini
  request, or push ran. The finished local work is committed under `AGENTS.md`.
  Next allowed work is Q1's explicit development action boundary and integrity
  proof. Prior release, E1, widget, sync, rights and device gates remain open.

### Q1/E2 approved development follow-up and iPhone language repair (2026-10-12)

- Q1 deployed only to `festive-cobra-664`. Four obsolete monthly aggregates
  erased and seven compact counts materialized; repeats changed zero rows.
  Account entitlements, Saved, folders, progress and existing translations
  preserved. Actual count payload fell from 965,228 to 1,077 bytes (99.89%).
- Live backend proved five free generations, cache reuse at exhaustion, sixth
  rejection, fixture-only Pro upgrade/retry and service zero-user-charge.
  Authenticated iOS simulator generation/cache/allowance passed. Real physical
  Apple attestation and assertion admitted two generations and rejected replay.
  Android real guest cache/exact-locale/auth-denial passed. Across these runs,
  ten new global generations produced ten unique immutable events and ten
  ungrounded calls, estimated token cost $0.000455.
- Deleted ten disposable self-authored sources and private charge bindings,
  preserved existing rows and anonymous global facts, restored strict development
  policy, removed the temporary internal fixture module and redeployed. Final
  backend typecheck/293 tests pass. No production or billing-plan change or push.
- E2 security/cloud/workflow and both real signed-in native PNG/PDF/HTTPS
  upload/processing/withdrawal journeys re-ran successfully. This refresh is
  committed as `4ab8846`; E1 and release gates remain separate.
- Reproduced the owner's English-looking RTL screen on the physical iPhone:
  stored app language was Arabic, translation English, and reader direction LTR.
  Missing shell translations and dynamic Settings labels produced mixed chrome;
  navigation titles also retained the previous locale. Both apps now localize
  shell/destinations, and iOS titles/date follow live app-locale changes. The
  owner's app and translation are left in English. Complete LA1 remains future.
- Final local proof: iOS 225 passes, four explicitly opt-in live skips, zero
  failures; Android 195 units; installed Android four Q1/language UI tests and
  physical iPhone six Q1/language UI tests pass with zero skips/failures.
- Still open: authenticated Android and physical iPhone Clerk-to-generation
  journey need a development login. Two temporary tickets were authorized but
  not created because no usable Clerk admin session/key is available. Real Play
  Integrity remains explicitly deferred until Play Console exists. Q1's full
  platform gate is not declared passed. Stop before Q2.

### Q2 products, entitlements and pricing (2026-10-12)

- The owner directed Q2 to proceed while D3A release handoffs, D3G and Q1's full
  authenticated-device/Play gates remained open. Those prerequisites are not
  retroactively marked passed. Only Q2 ran; stop before L1.
- Base prices remain USD 2.99/month and 24.99/year. The owner approved all 175
  exact Apple regional monthly/annual tiers after the cost table. The selected
  60% paid-unit margin floor passes at typical quota bursts under 30% store fees,
  export taxes/proceeds and a 15% FX haircut. Worst margins are 78.6% monthly and
  71.7% annual. Free subsidy, fixed overhead and maximum-size text stress are
  excluded; price adequacy is not proof of willingness to pay.
- The approved free/service generation pool is $2 inside the existing $10
  monthly ordinary AI cap. Cached reading survives exhaustion. Rejected free
  budget admissions cannot consume shared provider-attempt slots. Hosting,
  evidence review and fixed overhead are not covered by this translation cap.
- Exact catalog and current RevenueCat snapshots now determine one own-account
  `pro` entitlement. Finite cancellation/grace/expiry, hold/refund/revocation,
  overlapping purchases, replay and ownership conflicts share quota authority.
  Durable delivery, bounded retry, hourly failed/stalled-worker recovery and
  deletion-safe bindings replace direct event tier writes.
- Both native apps fence account changes and serialize SDK identity with store
  operations. Persisted unresolved purchase ownership protects relaunch before
  settlement. Manage/restore remains in Settings, quota rejection remains the
  only paywall entry, and weekly/Family Sharing stay off.
- Development-only rollout, existing subscriber-read key and $10/$2 caps were
  approved and read back. Apple products are both level 1, multiseat off, with
  16-day paid-renewal grace in sandbox only. One US tester was created by the
  owner. Original-account restore behavior is saved in RevenueCat. Apple could
  not disable Streamlined Purchasing without an updated approved binary.
- Proof: backend typecheck/314 tests; Android 198 units plus two installed Q2
  tests; iOS five installed UI checks and final four purchase tests; six actual
  Swift manager transport checks. Signed live development HTTP, real RevenueCat
  reconciliation and replay pass, with fixture cleanup. Store receipts and
  cross-platform sandbox journeys remain open. See `docs/Q2_VERIFICATION.md`.
- The owner's real Google sign-in inside the physical Hadithly development app
  was verified. Both the app offering and independent StoreKit product lookup
  still returned zero Apple products. Fresh Business readback shows Paid Apps
  Agreement **New**, with a legal-entity update required before signing. The
  owner was asked to finish that legal/tax/banking handoff. No store purchase
  was attempted and no legal agreement was accepted by the agent.
- Owner follow-up advanced Apple Paid Apps Agreement to **Pending User Info**.
  Banking is processing; both U.S. tax forms and the DSA trader declaration
  remain unfinished. The agent inspected forms and explained identifiers without
  entering private information or submitting declarations. Activation and real
  product availability remain open; see the latest Q2 verification record.
- October 13 readback supersedes that financial status: both U.S. tax forms are
  **Active**, while Paid Apps Agreement and banking are **Processing**. The
  physical product-read retry cannot run while the iPhone is disconnected.
  Full Q2 remains an open store gate. The owner subsequently authorized LA1
  while retaining that gate, as recorded below.
- A separately approved sandbox-only RevenueCat webhook is saved for development.
  Its real dashboard TEST exposed an app-ID validation defect; authenticated
  synthetic tests now acknowledge without any grant or reconciliation. Actual
  purchase events retain exact app/environment admission. Production is unchanged.

### LA1 crash reports, logs, uptime and alerts (2026-10-13)

- R5/S1/E4 development gates passed; H3/O2/W2/Q2 entry gates did not all pass.
  The owner explicitly directed LA1 to proceed with those gates retained.
- Selected Sentry Developer for pre-upload native payload filtering and symbols,
  direct fixed-code Convex/web envelopes, and four existing-project Google uptime
  checks. Crashlytics could not meet the fatal-message/identifier redaction
  boundary. No Linear, replay, analytics, paid upgrade or second app backend.
- Four actual synthetic reports have readable redacted vendor evidence and the
  shared release `hadithly@fdf9ebf96361`, environment `development`. iOS Release
  and Android non-debuggable verification builds exercised fatal/restart paths.
  The retained Apple symbols have neutral paths and no uploaded source contents.
- Owner-confirmed Google test alert; test mode is off. Four saved policies each
  require two failed regions for ten minutes, with an owner email channel.
  Sentry's four-project development rule has a one-hour per-issue cooldown.
- Recorded 5,000 shared free Sentry errors/month, 800 backend and 200 web
  admitted reports/month, five native reports/day/device, and 107,136 Google
  regional executions/month for the fixed four-check configuration. These are
  admission/configuration ceilings, not an unverified Google/Convex billing
  hard stop. Provider hard-limit/log-retention readback remains release work.
- Privacy findings were fixed and proven: server-derived geography is filtered;
  symbol paths map to a neutral build root. Approved initial test issues and the
  obsolete dSYM were deleted. Temporary upload-only tokens were revoked.
- Proof: backend typecheck/321 tests; Android builds/199 units; final iOS full
  suite 238 executed, seven pre-existing opt-in skips, zero failures; actual
  compressed Cocoa envelope test; four vendor-export audit and policy JSON.
  See `docs/LA1_DESIGN.md`, `docs/LA1_OPERATIONS.md`, `docs/LA1_VERIFICATION.md`,
  `docs/LA1_EVIDENCE.json`, and `docs/LA1_UPTIME_EVIDENCE.json`.
- Production activation, disclosures/store privacy, physical native cache/retry/
  upgrade matrix, ANR/tombstone proof and older gates remain open. Development
  only was deployed. Native test reporting was turned off. Stop before LA2.

### LA2 private aggregate analytics and first experience (2026-10-14)

- Owner-approved four-screen native onboarding and quota sheet expansion. Eight
  existing languages, System appearance, guest entry, reused initial Clerk modes,
  offline original/CC0 prepared example and decorative book artwork. Quota,
  prices, product ownership and Q2 backend entitlement confirmation are retained.
- Ten closed event families, 77 literal variants. Native typed facts become
  short local ordered onboarding/paywall flows and bounded counters; Convex alone
  receives summaries and exports anonymous day/platform totals to PostHog EU.
  No native PostHog SDK, persistent reader identity, content or locale collection.
- Owner approved free development setup, credentials, dashboard changes and
  deployment. Created a separate free organization because the existing one was
  paid. Project304602 has no card, capped allowance, IP discard, autocapture/replay
  disabled. Six queried panels are on dashboard1020618. Production is untouched.
- Actual Swift/Kotlin transports produced five deterministic fixtures per
  platform. Actual guest onboarding→visible reading counters followed on both
  installed platforms. 62 vendor grouped rows exactly match frozen Convex counts;
  final provider properties contain only the sixteen approved coarse fields.
- The one-time internal current-day verification export used an explicit flag
  confined to the exact development URL. Normal cron/production settlement remains
  day-end plus24h. The flag is removed; development collection/export is off after
  proof. Exports are labelled development verification, never production readers.
- Backend typecheck/333 tests; native serialization/cap/expiry/order checks and
  real onboarding/guest-reader journeys pass. Rerunnable audit checks catalog,
  resource parity, dashboard definitions, strict payloads and exact provider totals.
  Separate GPT-6.1 Sol High privacy/deletion review passed its scoped local gate.
- Full sign-up/sign-in, assistive technology/large-text/reduced-motion and physical
  offline/routing/restoration matrix, genuine store receipts, legal consent and
  privacy publication/production activation remain open. See `LA2_VERIFICATION.md`,
  `LA2_REVIEW.md`, `LA2_OPERATIONS.md` and `OPEN_GATES.md`. Stop before LA3.

### LA3 support and operational controls (2026-10-14)

- LA2's development implementation, aggregate provider proof, and scoped privacy
  review passed. Its full device/account/store/legal/production gates stay open.
  The owner requested only LA3 with GPT-6.1 Sol High and a separate delivery
  security/cost review. L1 has not started.
- Added an exact-origin, Turnstile-verified public support form with atomic
  per-contact/global admission, fixed owner-only operational mail, signed delivery
  webhooks, suppression, retention, and bounded email attempts. Clerk still owns
  authentication mail. Both native Help & Support links already reach this surface.
- Added a static five-component status page with an explicitly synthetic incident,
  stale/unknown handling, plain-text rendering, and provider-outage fallbacks.
- Real current-schema Convex export/wipe/import on an isolated anonymous local
  backend restored five synthetic documents and one storage file exactly. Shared
  development and production data were untouched. RPO of 24 hours and RTO of 4 hours are objectives;
  production encrypted off-device copies/scheduling/deletion replay remain open.
- Backend typecheck and 346 tests pass. Browser form/status checks pass with
  synthetic network fixtures; real public form/Turnstile and operator receipt also
  pass. A monthly 100-pair evidence review admission limit
  closes an uncapped calendar-month path; it is not a whole-provider dollar cap.
- Owner-approved live activation completed: support forwards only to the selected
  Gmail mailbox; verified EU Resend domain and domain-scoped sending-only key;
  received SPF/DKIM/DMARC PASS; exactly three controlled synthetic messages;
  real protected form and reference-only operator delivery; public synthetic status
  exercise. Private synthetic request removed and temporary verifier deleted.
  Production Convex, real-user data and paid plans were not changed.
- Saved $30 monthly all-services Google alarm covers both Hadithly projects with
  actual 50/80/100%, forecast 100% and the selected owner channel. Existing $10
  Cloud Run cap remains. Convex Free, Resend Free/overages off and Vercel Hobby/no
  card are documented. The all-services alarm and review count cap are not dollar
  hard caps. Provider contract/invoice and commercial hosting gates remain.
- The owner later requested engagement email design. Three optional-consent HTML
  and plain-text drafts plus a preview gallery are separate unsent artifacts.
  No contacts, marketing chain, tracking, second auth-email system or paid upgrade
  was activated. See `docs/LA3_ENGAGEMENT_EMAILS.md`.
- See `docs/LA3_OPERATIONS.md`, `docs/LA3_COST_LEDGER.json`,
  `docs/LA3_RECOVERY_EVIDENCE.json`, `docs/LA3_LIVE_EVIDENCE.json` and
  `docs/LA3_VERIFICATION.md`. Approved development/live proof is complete; the
  production operations and earlier release gates remain recorded. Stop before L1.

### LA4 pre-launch web-reader deferral (2026-10-14)

- Decision: defer. This is a dependency/evidence audit, not a passed post-launch
  acceptance gate. L1 has not started, D4 remains blocked, and native launch is
  unestablished. Earlier device, release, production and rights gates stay open.
- The actual canonical URL serves the older 1,212-byte static `noindex` routing
  notice. `/canonical.js` is 404; the local F3 licensed-text resolver is not live.
  Its production deployment gate remains open. The landing page matches checkout.
- Correctly scoped Vercel production analytics returned `404 Web Analytics not
  found`. LA2's 62 provider rows are development verification, not referral or
  desktop demand; development collection/export is off. Missing evidence is not
  zero demand. No analytics or account setting was changed.
- O1's source record denies general redistribution. Per-corpus/translation web,
  commercial, cache and indexing scope remain unproven. Vercel Hobby commercial
  eligibility and shared provider usage/invoices also remain open. Published
  prices and illustrative byte/cache math are not actual monthly costs.
- Maximum future proposal: 100 canonical pages from one collection, Arabic plus
  one affirmatively licensed existing translation, signed-out/read-only, Convex
  authority and data-only static/CDN delivery. No accounts, contributions, AI,
  Saved sync, subscriptions, search or second backend. No implementation sessions
  were created. Proposed demand and shutdown thresholds authorize no spend or code.
- GLM through OpenCode Go failed with a subscription-required 403. The requested
  Luna high fallback authored the record; separate Terra medium reviewed rights,
  architecture and costs. Only documentation/evidence changed. See
  `docs/LA4_DECISION.md`, `docs/LA4_EVIDENCE.json`, `docs/LA4_REVIEW.md` and
  `docs/LA4_VERIFICATION.md`. Reopen after native launch and a real 28-day demand
  window, with the recorded rights/hosting/cost proof. Stop here.

### Future topic browsing with the Jev classifier (not a session)

- TypeSafe AI's **Jev** (System One model, launched 2026-09-15, early access
  via typesafe.ai plus OpenRouter/Vercel/Cloudflare; $0.042 per 1M input
  tokens, output free; typed Choice/Noul/Score answers with calibrated
  probabilities, ~100 ms) is the recorded candidate for classifying hadiths
  into browsable topics: one Choice call per hadith over an owner-approved
  taxonomy. Low-confidence results receive one independent automated check,
  then remain unclassified if unresolved. Optional operator correction must not
  become a required review backlog.
- Requires an owner-approved topic taxonomy first. Auto-assigned topics must
  be labeled as such and never presented as authoritative grades or rulings
  (product rule 3). No code in any current session; a future post-L1 session
  owns the evaluation.

### Reader settings UI repair (2026-10-15)

- Owner-authorized follow-up to the five reader-settings screenshots. Both native
  entry points now use shared, compact settings controls. iOS uses grouped lists,
  navigation links, switches, checkmark choices and size steppers; Android uses
  Material list items, switches, radio choices and size controls.
- Reading & type retains direction and Saved removal confirmation. The reader
  opens a compact, expandable sheet with native navigation and dismissal.
  Previews, fonts, size bounds, languages, themes and all-hidden rejection remain.
- Choosing a reader appearance enables the existing separate-reader preference,
  so that the chosen theme actually applies when app appearance was linked.
- Follow-up: added flags to language choices on both clients. Corrected the
  screenshot fixture to use the reader palette after a reader-only Paper change;
  the production reader wrapper already supplied that palette. A failing rendered
  background-color regression reproduced the misleading dark preview. Both clients
  now check rendered Paper pixels in their native UI tests.
- Verification and repeat commands: `docs/READER_SETTINGS_UI_VERIFICATION.md`.
  Existing physical-device, sync, offline-pack, widget, quota/store, operational
  and release gates remain open in `docs/OPEN_GATES.md`. L1 has not started.

### Native interface loading, surfaces and motion (2026-10-15)

- Owner-authorized follow-up: Light canvas/surface/elevated hierarchy, native
  content skeletons, AI waiting and completed-text reveal, prepared onboarding
  reveal and short step/selection/expansion feedback across both native apps.
- Collection numbers now sit beside collection names in Library grid/list and
  the Today shelf. Cached content stays visible on refresh; initial Saved and
  subscription loads distinguish loading, empty and failed states.
- Used the official Transitions.dev skill to find missing feedback, then ran one
  hosted Motion Agent polish on an isolated UI-only web study. The free-plan
  service reported 1/10 fixes used. Its score describes that study only; native
  code uses SwiftUI/Compose and separate runtime checks.
- Verification and screenshots: `docs/verification/NATIVE_INTERFACE_POLISH.md`.
  New copy is scoped generated draft text, pending native-speaker review.
  Physical-device, accessibility traversal, authenticated/live-service and all
  earlier gates remain open in `docs/OPEN_GATES.md`. Stop before L1.

### Reader source details, hints and page continuity (2026-10-15)

- Owner follow-up to native polish: merged translation citations/provenance into
  the hadith reference sheet, removed the separate reading badge, added a
  one-time nonblocking action hint, and refined Settings title/sign-in presentation.
- Automatic translation defaults on for visible untranslated content, with a
  device-local manual switch in both settings entry points. Existing sign-in,
  device-proof, allowance and publication rules remain the generation boundary.
- Native red checks reproduced an iOS 177.33 pt preview/active-layout handoff and
  an Android cache-append snap-back during a drag. Shared iOS page rendering and
  guarded Android synchronization repair those causes; native gesture behavior
  and reduced-motion controls remain in place.
- Verification and exact remaining gates: `docs/READER_INTERACTION_POLISH.md`.
  No live paid-generation, backend/schema, external-service or release action is
  part of this follow-up. Stop before L1.

## Delegation policy

Use GLM-5.3-Flash through OpenCode Go as the default author for bounded sessions
whose contracts, files, and tests are explicit: F2, F3, R4, R5, R6, H1, H2, S1,
W1, W2, LA2, LA3, LA4, and the bulk of L1. These are meaningful product
sessions. Give GLM one small vertical slice at a time, require it to run both
platform tests, and end with a compact patch/evidence handoff. GPT-5.6 Luna at
medium or high is the first substitute if GLM is unavailable.

Use GPT-5.6 Terra for bounded work with migrations, lifecycle state, or several
integrations, and as a short review gate for GLM-authored patches. Use GPT-5.6
Sol for signed-in dashboards, production auth, credentials, store money,
authenticity, security boundaries, hard data migrations, concurrency, and final
release decisions. Use Sol xhigh only where the table names it. Reserve max for
a failed xhigh recovery or final security audit.

GLM may design and implement within an already approved contract, but it does
not receive authority to create or revoke credentials, submit stores, rewrite
Git history, approve religious grades or source licenses, change payment
semantics, delete user data, or waive a security gate. Those remain user actions
or Terra/Sol review gates. A review gate inspects the diff, reruns risk-focused
tests, and either accepts it or returns a narrow fix list; it does not redo the
whole session.

Use one working tree at a time. Give each task the exact session prompt. Before
switching between OpenCode and Codex, require a clean checkpoint commit or a
named stash created by the user. Never let two agents edit the same worktree.

Official OpenAI guidance names Sol as the flagship model, Terra as the balanced
model, and Luna as the efficient high-volume model. It recommends medium as the
starting effort and high or xhigh only when they improve measured quality.
ChatGPT Plus limits vary with task size and model, so check the usage dashboard
instead of budgeting by message count.

OpenCode Go currently includes GLM-5.3-Flash and GPT-5.6 Luna. Its model list and
allowances can change. As of 2026-09-02, its own estimate is about 1,580 typical
GLM-5.3-Flash requests per five-hour allowance, 3,950 weekly, and 7,900 monthly;
the service lists GLM prompts as not used for training with zero-day retention.
That makes GLM a sensible first author for the bounded sessions above, not a
second-class fallback. Run `/models` before assigning a task and never send
secrets, production data, private notes, or unpublished user evidence to delegated
coding models. Authorized app review models may process permitted private evidence
only under E3's consent, paid-service, licensing, and isolation boundaries.

## Skills and tools by work type

- D0 through D4 use `computer-use:computer-use` and
  `chrome:control-chrome`. Use the signed-in browser, not a cloud task. Ask the
  user to take over for passwords, one-time codes, CAPTCHAs, financial terms,
  account creation, key creation, permission changes, publication, and
  revocation confirmation.
- F1, R1, O1, E1, E3, and Q1 use `architect`, `codebase-design`,
  `principle-foundational-thinking`, `principle-type-system-discipline`, and
  `typescript-best-practices`.
- R2 through R5 and H1 through S1 use `frontend-design`,
  `principle-experience-first`, and `principle-exhaust-the-design-space` when a
  new interaction has no settled answer.
- Patches that cross features use `blast-radius`. Hard failures use
  `diagnosing-bugs` and `principle-fix-root-causes`.
- Every implementation session ends with `principle-prove-it-works`. Web
  fallback verification may use Playwright. Native verification uses Xcode,
  `simctl`, Gradle, Android emulator tools, and physical devices where the gate
  requires them.
- Documentation uses `technical-writing`, `writing-for-agents`, and `unslop`.
- Never use Relay.

## Dependencies

```text
D0 -> G0 -> M0 -> D1 -> D2 -> D3A-ops
D2 -> D3G
D2 -> F1
D3A-domain + F2 -> F3
F1 + D3A-entitlements -> Q1
D3A-release + D3G -> D4
F1 -> F2
F1 -> R1 -> R2 -> R3 -> R4 -> R5 -> R6
R2 -> H1 -> H2 -> H3 -> S1
F1 -> O1 -> O2
F2 + F3 + R2 -> N1
N1 + R2 -> W1 -> W2
F1 -> E1 -> E2 -> E3 -> E4
Q1 + D3G -> Q2
R5 + H3 + S1 + O2 + W2 + E4 + Q2 -> LA1 -> LA2 -> LA3
D4 + LA3 -> L1 -> native launch -> LA4
```

`D3A` and `D3G` are the available-platform and Google Play release tracks of
D3. `D3A-ops` covers the domain, RevenueCat products and offering, webhook, and
app-side SDK configuration. `D3A-domain` is the live domain and association
work. `D3A-entitlements` is the backend and RevenueCat entitlement wiring.
`D3A-release` covers store agreements, compliance answers, iOS sandbox evidence,
and final release handoffs. These labels are dependency slices, not new
sessions.

Full D3 passes only after `D3A-release` and D3G pass. While either release track
is open, continue from F1 through any dependency path that does not reach D4 or
Q2. F2 and F3 may run in sequence while R1 remains unopened. After F3, follow
the listed order. Do not parallelize sessions that modify the same schema,
client navigation, or shared preference models.

## Gate rules

Every session records:

- the intended outcome and the files it changed;
- iOS behavior and Android behavior, including an explicit no-change parity
  check where applicable;
- backend, schema, API, and migration effects;
- accessibility and localization evidence;
- unit, integration, UI, visual, and runtime checks that apply;
- security and prompt-injection checks;
- dashboard changes and direct evidence;
- blockers and the next allowed session.

A build is evidence that code compiles. It is not evidence that a user journey
works. Dashboard configuration is evidence only after a direct readback and an
end-to-end request. A session cannot pass with skipped required tests, an
unreviewed migration, placeholder content, or unverified external state.

## User inputs that cannot be inferred

Collect these only when the matching session reaches the final action:

- D3A needs the legal seller name, support contact, tax and banking details,
  final territories, and store agreement acceptance.
- F3 needs proof that the user controls `hadithly.app` if D3A cannot establish
  it.
- E3 needs affirmative source licenses or permissions. Absence of a prohibition
  is not permission.
- Q2 needs approval of final regional price tiers after the plan shows store
  fees, taxes, provider cost, and contribution margin.
- L1 needs native-speaker approval for each Wave 1 locale and final store
  screenshots.

## Mistakes that still matter

- Connected Android tasks can install/remove packages on newly attached phones.
  Follow the [native skill's guarded runner instructions](../.agents/skills/hadithly-native-review/SKILL.md).
  See [the device targeting incident](ANDROID_UI_TARGET_INCIDENT.md).

- Swift and Kotlin numeric Convex arguments must use `Double` for `v.number()`.
- Android Convex calls, including subscription collection, run on
  `Dispatchers.IO`.
- Android wire numbers decode as `Double`. Reified calls name their return
  type.
- Reader targets use the same content-sized chunking algorithm as page serving.
- A deep-linked reader ignores the Android pager's synthetic initial page.
- SwiftUI's vertical `ScrollView` consumes ordinary paging gestures. The current
  reader uses a simultaneous window pan recognizer. R3 may replace it only with
  device evidence.
- Convex subscriptions opened before authentication can remain empty. Reopen
  them on every auth transition.
- Each Node-dependent Convex file needs its own `\"use node\"` directive.
- `CLERK_FRONTEND_API_URL` and Clerk's Convex integration must agree on
  `aud: \"convex\"`.
- Never expose a secret through a command argument, terminal output, screenshot,
  document, or chat. Install a tested replacement before revocation.
- `convex env list | cut -d= -f1` does NOT redact multiline values (PEM
  bodies contain no `=` and pass through intact). Pipe stdin for `env set`,
  and never dump `env list` into a transcript to check names.

## Current external references

- [OpenAI GPT-5.6 model guidance](https://developers.openai.com/api/docs/guides/latest-model)
- [GPT-5.6 Sol model](https://developers.openai.com/api/docs/models/gpt-5.6-sol)
- [Codex usage with ChatGPT plans](https://help.openai.com/en/articles/11369540-codex-and-chatgpt-plan-usage-limits)
- [OpenCode Go models and limits](https://opencode.ai/docs/go/)
- [Gemini API pricing](https://ai.google.dev/gemini-api/docs/pricing)
- [Apple Small Business Program](https://developer.apple.com/app-store/small-business-program/)
- [Google Play service fees](https://support.google.com/googleplay/android-developer/answer/112622)
- [RevenueCat pricing](https://www.revenuecat.com/pricing/)
- [Convex pricing](https://www.convex.dev/pricing)
