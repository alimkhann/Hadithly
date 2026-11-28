# Reader entry verification

November 28, 2026. Tests use iPhone 18 Pro on iOS 27 and `emulator-5554`
on Android 16. Reader entry fixtures use synthetic page transports.
The [architecture map](ARCHITECTURE.md) links the production callers.

- Each platform resolves a fresh collection or a saved reading position in
  one Reader entry module. Today and Library call that resolver. Android's
  Today shelf now resumes a saved position, matching Library and iOS.
- The Continue rail keeps its existing legacy exact-reference fallback.
  Saved and canonical link targets retain their own source. A canonical link
  lets the Reader model infer the volume. iOS retains the source cover zoom
  and Android retains the reader-scoped ViewModel store and origin animation.
- The entry fixtures exercise those target constructors, their native
  presentation and model, and explicit Close to the same source. Their page
  transport is local. OS link association and live delivery remain open.

## Baseline

iOS reproduced semantic Continue and vertical scrolling without a page turn.
The opening Retry fixture stopped at the equal-width assertion on iOS 27.
Android passed semantic Continue and first-page failure with Retry and Close.

## Entry results

- Both native entry journeys opened a fresh collection, reopened with a saved
  position, then exercised Continue, Saved, and a parsed canonical link.
  Each asserted the expected hadith and returned to its own source on Close.
- Both native outline and first-page Retry fixtures recovered the original
  target. The iOS controls now use the same localized label width for Close
  and Retry. Both iOS recovery tests passed their existing size checks.
- Android Back left Reader open while Back and drag dismissed its child sheet.
  The accessible Close action then exited. The iOS canonical-volume and
  Continue widget unit tests also passed.
- The lint runner now requests fixed Git diff prefixes. The local Git setting
  previously labelled working paths with `w/`, skipping edited tracked lines.

## Fixture extraction

The eight standalone iOS debug views formerly inside ReaderView now have
files named for their journeys. ReaderView keeps production rendering and
the swipe recognizer. ReaderFixturePage supplies the shared synthetic page
to the entry, opening, Contents navigation, and type sizing fixtures.

The source comparison preserves 55 literal accessibility selectors and
59 environment keys from the moved views. All 14 guarded root launch
arguments still match. The existing automation guard and the per-file
`DEBUG` compilation checks both remain. The comment review removed stale
fixture notes and one never-written diagnostic state. The diagnostic's
accessibility identifier remains available to the Continue check.

Both native app routes use the same page model and backend method after the
move. The first post-move iOS run passed entry, opening recovery, vertical
paging, Contents expansion, cross-volume gestures, and the Reader chrome
audit across all 15 supported locales. The Contents return test now
reveals idle controls. The menu fixture sets layout direction from the
locale it uses for text.

The iOS rerun passed Contents Go and Close, menu order, short and tall
semantic Continue, and translation sizing. It also passed the four native
presentation unit tests and the warmed-volume reuse test. The iOS Release
simulator build passed. Android passed Debug and Release builds, 240 unit
tests, and both targeted emulator runs. The second run covered Reader entry,
Contents under prefetch, guest Saved and return, semantic Continue, and a
three-volume gesture. Android Lint reported zero errors.

## Public links and installed devices

The origin and Apple's associated-domains CDN both served the same app ID
and `/hadith/*` rule on November 28. Chrome at 390 px rendered the public
fallback for three URLs. The valid link showed Sahih al-Bukhari, hadith 57,
the authenticity scope, and an app link to the same reference. The stale
link showed the unavailable state. The malformed link showed the invalid
state without contacting the resolver. The valid and stale links each
made one read-only resolver request. All three pages returned HTTP 200
and set `noindex`.

The owner selected **Open in Hadithly** from Notes on the installed iPhone
16 Pro. A warm open kept the previous passage. A cold open landed on
hadith 57. The warm-navigation check below uses synthetic content and
tests routing after link delivery.

After approval, Xcode built commit `450482b` from a clean checkout for
the same iPhone. The signed app contained the expected application
identifier and `applinks:hadithly.app` entitlement. CoreDevice confirmed
the in-place installation of Hadithly 0.1.0, build 1. This Debug build
uses the development backend. The owner left Reader at a different
passage before choosing **Open in Hadithly** from Notes. The updated
app opened hadith 57 on the physical iPhone.

`/.well-known/assetlinks.json` returned HTTP 404. The signed-in Play
Console opened its developer registration page, so the Play App Signing
SHA-256 fingerprint remains unavailable. Release App Links require that
fingerprint, publication of the association file, and a verified open on
a Play-signed Android installation.

## Warm canonical links

On the iPhone 18 Pro simulator, an incoming link could not replace the
open Library Reader in the baseline. iOS now uses one Reader cover for
the tabs. The cover keeps its presentation while a new entry ID replaces
its Reader content. Today and Library retain distinct animation origins.
The same test then opened the exact linked hadith, swiped away, opened
the same link again, and closed to Library.

On the Android 16 emulator, intent delivery to the existing activity
opened the target once. Sending the same URL again after moving a page
timed out in the baseline. MainActivity now makes a new Reader target
for each accepted intent. The retest passed both opens and the return
to Library.

Both tests used the normal app screens and seeded local Convex. The iOS
probe passed a URL to LinkRouter from the mounted Reader. The Android
probe called MainActivity's new-intent handler. The native Reader entry
flow passed again on both test targets. The updated physical iPhone
also passed the Notes warm-link check. Android domain verification
remains open.

The iOS Library header test also passed with a cached Reader page.
It accepts the opening Close button or reveals Close on the rendered
page, then checks that the Library layout button is hittable again.
The separate first-page failure fixture passed Retry and Close.

## Android Release collection opening

The owner reported collection opening failures on a phone and emulator.
The Android 16 emulator opened all seven Library collections and
returned from their Readers against seeded local Convex. The local run
used the production Reader UI and Android Convex SDK.

The development deployment returned chapter-aware public outlines for
all seven collections. The endpoint configured in the Android Release
build returned no public outline for six collections. Bukhari returned
97 volumes with no `chapters` fields. The current outline action attempts
a provider refresh for a missing outline or a cached outline without
chapters. Public readback confirms the release cache state. The release
resolver also returned errors on public lookups for Bukhari 1 and Muslim 1.
A physical Android run remains open.

### Production readback

The approved read-only capture on November 28 covered retained completions
from November 24 at 23:26 UTC to November 28 at 09:26 UTC. It contained
seven successful public outline queries and three failed canonical resolver
requests. The deployed function list confirms that production lacks
`hadiths:resolveCanonicalLink`. It includes both Reader actions and
`hadiths:listByVolume`, but none of those functions had a completion in
this sample. The later emulator test captured the collection-opening failure.

### Android emulator reproduction

On November 28, a guest opened Bukhari from Library in English with
automatic translation off on the Android 16 emulator. The development
build rendered a hadith in 2.02 seconds. The nearby development log window
contained one successful outline action and three successful page actions.

The one approved production test used the same Android Reader with the
Release backend. The Library tap at 10:03:08 UTC ended 10.20 seconds later
with “Couldn't load the collection contents.” The Reader's outline
deadline is 10 seconds. The matching production log window contains one
successful outline action with 8.92 seconds of server execution and one
successful outline upsert. Public readback shows the outline timestamp
advanced to 10:03:21 UTC, after the client showed the error. It still had
97 volumes with no `chapters` fields. The client timed out waiting for the
refresh and never reached the first page request. The log window has no
Reader page completion.

A separate local emulator run against a seeded legacy outline passed
three inputs to the existing Android activity. The Continue widget input
opened the saved position at hadith 25, the notification input opened
hadith 57, and the canonical URL opened hadith 86. All three returned to
Library. That test started at the activity's intent handler.

On a separate Android 16 emulator run, the launcher pinned the actual
Continue Reading widget. Tapping it opened saved Bukhari 25. Tapping a
synthetic notification in the Android notification shade opened Bukhari
57. These checks used seeded local Convex. Android also resolved and
delivered a package-scoped HTTPS intent for Bukhari 86 to the app. Verified
domain association on a Play-signed build and external push delivery still
require their own checks.

### Recovering from an outline refresh failure

A local Convex instance with a legacy Bukhari outline and no provider
credential reproduced the failure. The ordinary outline action failed
even though volumes of 800 and 12 hadiths were present. The revised
action returns the existing nonempty outline if the automatic provider
refresh throws. It preserves the outline's original freshness timestamp.
An explicit refresh or an open without a usable cached outline still
surfaces the error. The regression test failed before the change and
passed afterward. Backend type checking and all 595 tests passed.

Both native apps opened the cached collection against that local
backend, jumped to hadith 25, and completed ten swipes through page 14.
The old outline supplied the same volume IDs and counts on both apps.

### Opening while a cached outline refreshes

Both apps call the same outline action. Ordinary opens return a nonempty
cached outline while Convex refreshes stale or legacy data in the
background. Fresh chapter-aware outlines require no refresh. A failed or
empty background result preserves the cached outline and its timestamp.
A later open can pick up the refreshed chapters.

Convex schedules at most one active background job per supported collection
and waits at least one hour between scheduling attempts for that collection.
The mutable job state lives in a small indexed table. A late job result
cannot replace an outline updated since the job started. Checks held the
provider response open while concurrent opens received the same cached
outline and shared one refresh. Separate checks covered refresh failure
and a write that races with an updated outline.

The same guest Library journey ran before and after the backend change.
The local Convex fixture held the first provider response for 16 seconds
and kept the same legacy outline, 800- and 12-record cached volumes,
English settings, and disabled automatic translation in both runs.

| Test device | Before | After |
| --- | --- | --- |
| Android 16 emulator | Opening error at 10.24 s | First hadith rendered at 0.69 s |
| iPhone 18 Pro, iOS 27 simulator | First hadith absent at the 20.86 s test cutoff | First hadith rendered at 1.65 s |

Each retest rendered while the provider request was pending. The readback
after the final refresh found chapters for both original volumes with the
same counts. The shared quality checks passed from a clean copy of the
patch, including 597 backend tests. The working iOS localization catalog
has separate draft changes and was preserved.

Cold opens and explicit refreshes still fetch inline. Production rollout
needs a reviewed deployment diff and approval. Confirm a usable outline
and first Reader page for each supported collection before the production
retest, including the six collections missing from the earlier readback.
The production canonical resolver and Play-signed App Links still need
their separate release checks.

### Production deployment preview

On November 28, the approved Convex dry run evaluated the staged backend
against production. It proposed 141 new indexes across 65 tables and no
index deletions. The additions span several
unreleased areas, including Saved sync, evidence, translation and
account deletion. Convex also reported Free plan usage above its limits.
The dry run completed and no deployment was made.

The production deployment history page requires Pro. A read-only source
capture matched all 38 active module hashes, including source maps. The
September 4 backend at `9783f9f` rebuilt all 38 executable modules exactly
after mapping two generated chunk names. Its two changed source maps
differed only in mappings. The exact production bundle was saved privately
with its module hashes.

The Reader-only candidate `534217c` is based on `9783f9f`. The first
Android probe got past the outline and failed to decode the reading page.
The deployed format supplies flat authenticity fields and lacks the
canonical ID required by both current clients. The candidate adds the
canonical ID and structured authenticity to page responses while retaining
the legacy fields and stable database IDs. Only the two documented manual
collection claims keep a grade. The old outline format still refreshes
after seven days. Backend type checking and eight tests passed.

Against an isolated copy of the release backend with the provider held
for 16 seconds, Android rendered the first hadith in 0.74 seconds and the
iOS simulator rendered it in 1.61 seconds. A local rollback to `9783f9f`
removed the added index, restored the original page format, and preserved
the full cached outline across the switch.

The candidate's production dry run proposed one background-refresh index
and no deletions. Both previews printed a Node.js configuration difference
without naming an old or new version. The old and candidate checkouts both
leave the runtime version unset. A fresh read matched all 38 active
production module hashes after the previews.

A fresh public outline read returned Bukhari with 97 volumes and no
cached outline for the other six supported collections. The November
[usage readback](READER_PAGE_WORK_VERIFICATION.md#november-database-io)
places almost all of the database I/O on development. The production
canonical resolver remains a separate release dependency.

### Production Bukhari retest

The approved production deploy of `534217c` completed on November 28.
Convex validated the schema, added `collectionOutlineRefreshes.by_collection`,
and reported no index deletions. Function readback found the public outline
and page actions and the two internal refresh functions.

Both guests opened Bukhari once from Library with automatic translation off.
The Android 16 emulator rendered at 2.94 seconds. The iPhone 18 Pro simulator
rendered at 3.63 seconds. The iOS test video shows Bukhari 1. The automated
suffix assertion failed because the accessibility label ends in the
localized grade. The saved video established the exact number without
another production open.
The matching Android window recorded a successful outline and two successful
page actions. The iOS window recorded a successful outline and three
successful page actions. No Reader action failed in either window.

The release evidence covers Bukhari. The six cold collections still need
provider-backed catalog preparation and native verification. The canonical
resolver and verified Android App Links remain separate release checks.

### Cold catalog candidate

A November 28 read-only check found no production outline for six
collections. Four of the six already had at least one cached hadith.
Development returned fresh outlines for all six. Their first-volume
counts ranged from 793 to 2,203.

Before `0100fb9`, the deployed volume fetch used a single provider response. The old code
cached 50 records from a synthetic 2,203-record Mishkat volume and missed
an exact open at hadith 2199. The provider documents a paginated volume
endpoint. [Sunnah.now volume endpoint](https://docs.sunnah.now/api/volume-hadiths.html)

Candidate `77686a9` follows the provider pages, caches complete volumes in
100-record batches, and uses the book endpoint if the volume response is
short. If the fallback is still short, Reader receives a retryable failure
before any partial volume is cached. The candidate also supports seeding an
absent outline from the fresh development snapshot. It preserves the source
timestamp and leaves an existing production outline intact.

Both native test targets opened all six collections with separate cold
databases and a synthetic provider using the measured first-volume counts.
The Mishkat replay cached 2,203 records in 23 volume requests and later
resolved hadith 2199 on page 220 from cache. Backend type checking and 12
tests passed. The production dry run showed no index additions or deletions.
The runtime heading in the preview came from comparing a deployed `null`
Node.js override with the candidate's omitted override. Neither sets a
runtime version. This first candidate stayed local.

The first candidate also changed the empty-cache Daily Hadith path because
it shared Reader's volume fetch. In a fixed-date fixture, deployed code
`534217c` used one request, cached 50 records, and selected hadith 21.
Candidate `77686a9` used three requests, cached 205, and selected hadith 86.
The current canary candidate `0100fb9` restores the original one-request
sample and selection. Reader still paginates the full volume. All 13 tests
and type checking passed on the release branch. The updated production
dry run passed without index additions or deletions.

Seeding the outline snapshots would avoid an estimated 666 provider requests
for rebuilding outlines from the live book endpoints. Warming the six
first volumes would take about 74 provider requests if the volume endpoint
returns full pages. Start with Ibn Majah, whose normal path is eight
requests. Confirm its actual provider behavior and exact landing on both
native test targets before continuing. Live account allowance and broader
catalog coverage remain unverified.

#### Ibn Majah canary rehearsal

The exact five-volume outline payload prepared for production was seeded
into an empty local Convex deployment running `0100fb9`. Retrying the
seed returned the same document ID and preserved the source timestamp.
Reading the fresh outline made zero provider requests.

The synthetic volume endpoint served 793 records in eight requests.
The indexed cache contained all 793. Page two and the exact open at
synthetic hadith 793 made zero further provider requests. The exact open
returned page 80.

For the live canary, check the snapshot is still inside the seven-day
outline TTL, seed Ibn Majah, warm volume 1 once, and verify its indexed
count before opening either native app. This gives both native checks
the same warm volume and avoids two simultaneous cold fetches. Verify
the provider traffic and native landing before preparing another collection.

### Production first-volume rollout

The approved deploy of `0100fb9` completed on November 28 with no index
additions or deletions. Production accepted the fresh Ibn Majah outline
and returned all five volumes with the original timestamp. Volume 1 went
from zero to 793 cached records. The guest native checks both opened hadith
10 and returned to Library. The Android 16 emulator took 2.10 seconds to
render the reference. The iPhone 18 Pro simulator took 3.72 seconds.

The same rollout then seeded the remaining five outlines and warmed one
first volume at a time. Both native guest builds ran in English with
automatic translation off. Each opened the reference verified on the
backend and returned to Library.

| Collection | First reference | First-volume records | Android | iOS |
| --- | ---: | ---: | ---: | ---: |
| Ibn Majah | 10 | 793 | 2.10 s | 3.72 s |
| Muslim | 0 | 837 | 1.41 s | 2.65 s |
| Nasa'i | 1 | 876 | 2.71 s | 2.40 s |
| Abu Dawood | 9 | 1,241 | 2.77 s | 2.25 s |
| Tirmidhi | 15 | 1,131 | 1.12 s | 2.33 s |
| Mishkat | 20 | 2,203 | 1.62 s | 2.25 s |

The production logs for the Ibn Majah warm recorded one successful page
action and eight cache mutations writing 793 documents and 1,702,501
database bytes. The retained log window for the later five collections
starts after the rollout began. Their database counts come from direct index
readback. Live upstream request totals remain unavailable. These smoke
checks cover first-volume starts on the emulator and simulator. See the
[public website cutover](#public-website-cutover) for the separate web check.

### Cold volume fetch on main

The main-branch backend previously asked the volume endpoint for its default
page and then scanned the collection if that response was short. The provider's
published implementation allows up to 100 records per page for both endpoints.
[Provider pagination source](https://github.com/sunnah-now/api/blob/9e08bdaea3862d4c37f66c8ca33b8d2eb100e8a9/src/lib/utils.ts)

An 800-record cold exact-open fixture made 18 provider requests before the
fix and eight after it. The next open for the same hadith used the cache with
no provider request. The fallback fixture reached an exact target with one
volume request and eight book requests. When both endpoints were short,
the action now fails before writing any of those records. Daily selection
still takes its original single provider sample when it lacks cached content.

The iPhone 18 Pro simulator and Android 16 emulator both rendered the six
first openings and returned to Library. Each ran against its own local
Convex database and synthetic provider. Reader made 74 volume requests on
each target. A separate 144 book requests refreshed legacy outlines seeded
without chapter lists. The cached Mishkat volume then resolved hadith 2199
on page 220 in both databases. The backend suite passed all 599 tests, plus
type checking and lint on the changed TypeScript files.

The isolated production deployment is `0100fb9`. It uses a 50-record
book fallback. Main uses the documented 100-record cap for both paths.

### Production canonical resolver candidate

The public fallback's configuration on November 28 still pointed to
development. Development resolved Bukhari 57. The same request to the
production Convex deployment failed because the public resolver was absent.
The website calls this resolver. Each mobile app parses the link locally
and opens its Reader through the native data path.

Commit `893763e` adds the missing resolver to the isolated release
branch on top of `77686a9`. It looks up cached references through the
existing provider index. A successful lookup returns the reference, source,
and authenticity scope. The release schema lacks verified public display
rights, so the candidate withholds all passage text and translations.

Release `4fc3151` includes the Daily Hadith correction. Backend
type checking and all 15 tests passed. The browser showed the reference,
source, authenticity scope, and app link for a synthetic Bukhari 57 at
`pos=v12`. It also rendered the unavailable and invalid states for an
uncached ID and a malformed link.

After the catalog rollout, an indexed read confirmed that production has
Bukhari 57 in volume 2. A dry run of `4fc3151` against the deployed
backend reported no index additions or deletions.

### Live production resolver readback

The approved rollout of `4fc3151` completed on November 28 with no index
changes. The live query resolved Bukhari 57 to volume 2, returned position
version 12, and reported the source and collection authenticity scope. The
response withheld passage text and translation because public display
rights remain unverified in this deployment. Bukhari 344 returned an
uncached reference. A malformed reference returned an empty route.

### Public website cutover

The staged website at `860d2e0` passed a Chromium replay against the live
production resolver. The deployment was then promoted to `hadithly.app` on
November 28. The same browser checks passed on the public domain. Bukhari
57 showed the reference, source, and authenticity scope and withheld passage
text. Bukhari 344 showed an unavailable web preview and kept the app action.
Both app links preserved `locale` and `pos`, and both pages kept `noindex`.
The malformed reference issued no resolver request.

Vercel confirmed that the public domain points to the staged deployment.
The deployed canonical page, Apple association, support, status, operations,
and diagnostics files matched the staged files byte for byte. The `www`
hostname served the production resolver configuration.
The eight local browser scenarios, site source checks, and JavaScript lint
also passed.
The CLI created a temporary bypass credential during the protected preview
check. After promotion, that credential was revoked and the project
protection settings were verified. Play-signed Android App Links are a
separate release check.

### Web fallback during resolver failure

A local browser replay used the same response shape as the missing production
resolver. For a valid link, the old page showed an error that suggested
opening the app while its app and support links were hidden. The updated page
shows both links. The app link preserves the hadith URL, including `pos` and
`locale` when present. The resolved, unavailable, and malformed browser states
also passed. The malformed link made no resolver request. This check verifies
the rendered links and their destinations.

The release branch switched the canonical destination on top of the fallback
fix. The Android domain association release check requires `assetlinks.json`
from the Play signing certificate.

Bukhari 344 resolved during the development check. The matching indexed
production read found no cached record. The updated fallback describes
this case as an unavailable web preview and preserves the app and support
actions. A local Chromium replay verified all four states, including an
exact app-link destination with `locale` and `pos` preserved. The malformed
link made zero resolver requests. This check covers the web action and
destination. Native link handling remains a separate check.
