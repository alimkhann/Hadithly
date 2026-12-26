# Hadithly architecture

Start here when a change crosses a screen, a native data store, or Convex.
Use [CONTEXT.md](../CONTEXT.md) for product terms and the
[code guide](CODE_GUIDE.md) for implementation rules.

```mermaid
flowchart LR
    Entry["Today, Library, Saved, onboarding, links, notifications"]
    Entry --> IOSEntry["iOS tabs share one ReaderEntry cover"]
    Entry --> AndroidEntry["Android ReaderEntry scopes each open to its own ViewModel"]
    IOSEntry --> IOS["iOS Reader model"]
    AndroidEntry --> Android["Android Reader ViewModel"]
    Widgets["Native widgets"] --> Entry
    IOS --> Native["Native preferences, Saved, reading position and page cache"]
    Android --> Native
    IOS --> Convex["Convex"]
    Android --> Convex
    Convex --> ReaderOutline["Reader outline action returns usable cached outlines"]
    ReaderOutline --> OutlineRefresh["Cold or explicit refresh fetches inline. Stale cached outlines refresh in the background."]
    OutlineRefresh --> Providers
    Convex --> ReaderPages["Reader page action computes one layout per volume request"]
    ReaderPages --> Volume["Cached volume records"]
    ReaderPages --> ColdVolume["Page through the provider volume, with a bounded book fallback"]
    ColdVolume --> Providers
    ColdVolume --> Volume
    Site["Public site"] --> Canonical["Production canonical query resolves cached references and checks display rights"]
    Canonical --> Convex
    Convex --> Data["Content, private sync, translations and allowances"]
    Convex --> Providers["Hadith and translation providers"]
    Convex --> Evidence["Private evidence processor"]
    Convex --> Manifest["Authorized offline manifest"]
    Manifest --> Artifact["Checksummed offline artifact"]
    Artifact --> Native
    Import["Pinned corpus snapshots"] --> Ingestion["Corpus adapter and validation"]
    Ingestion --> Static["Immutable collection index, content chunks, and permanent pack"]
    Convex --> Pilot["Development v2 manifest"]
    Pilot --> Static
    Static --> Native
    Convex --> Layered["Schema 3 local catalog and exact-layer grants"]
    Layered --> Shards["Verified outline, index and passage shards"]
    Shards --> Native
    Native --> Installed["Atomic installed edition and selected locales"]
```

### Reader entry identity

Daily feed and widget responses add `readerTarget` with the canonical ID and
exact provider passage reference. Push carries the same identity in flat
`canonicalId` and `provider` fields. The notification or widget locale describes
the displayed text; it does not change the Reader's selected translation.
Reader and Saved share `/hadith/{provider}/{collectionSlug}/{providerHadithId}`.
The additional segment keeps older two-segment parsers from opening a different
provider. Only a reviewed legacy anchor can supply this address for a layered
passage. Saved metadata carries the provider separately from private facts.
The apps and web fallback also accept one `provider` query parameter on the
old path. Qualified requests resolve that provider or stay unavailable.
Existing unqualified public links retain their documented compatibility behavior.

Continue prefers the stored semantic position over any stale cache row ID. Sync
exposes an optional exact target for a readable row and a separate optional
`unavailableTargets` list for positions whose source row is missing. Neither
legacy position writes nor guest sync substitute a nearby report. Layered paths
continue to bind the exact Arabic manifest and any explicitly selected translation
manifest. No route changes Saved identity or the selected reference edition.

### Reader speech

Play in the passage menu and the equivalent accessibility action open a
foreground player whenever a visible passage has eligible text. Reader supplies
the exact Arabic or selected translation, passage identity, locale, edition and
expiry. The player lists each source and queues only those with matching local
voices. A missing voice disables that source. An empty queue disables Play.

The reference expands the compact controls. Progress is read-only. Arabic
can continue into the selected translation of the same passage. Moving to
another passage cancels the old audio. Explicit previous and next controls
continue only from active playback. Changing the reading language, losing the
source or leaving the foreground closes the player.

The iOS dock owns the speech synthesizer and audio session. Android scopes its
speech engine to the resumed Reader and releases playback with the sheet.
It unlinks each temporary file after submitting the chunk and keeps an open
descriptor for playback. Neither app stores listening history or requests
server audio.

## Closed beta feedback

Only builds explicitly marked `external-beta` expose feedback. Set
`HADITHLY_RELEASE_CHANNEL=external-beta` in Xcode Debug or pass
`-PhadithlyChannel=external-beta` to Gradle. The iOS root and full-screen
Reader each host the sheet. The iOS build script adds dictation purpose strings only to the beta plist. Android hosts it around MainTabs. Settings opens
the same editor when the persisted shake preference is off.

Android release compilation and unit tests do not require a signing key. For emulator-only release parity, run `./gradlew -PhadithlyQaRelease=true :app:assembleRelease`; it uses the debug certificate and names the APK `hadithly-qa-release.apk`. QA mode cannot package a release AAB. For a publishable APK or AAB use the real private signing configuration in `android/production.secrets.properties` (or corresponding protected environment variables); missing or debug signing fails packaging. Verify owner fixture exclusion with `python3 -B scripts/test_android_release_hygiene.py --apk <release-apk>`.

Each draft owns its text, app version and optional image. Shake captures the
window before presentation. Settings starts empty and offers a single image
through the system picker without library access. Only the current selection
can update that draft. Both paths preview the removable image in memory.
Opening the system composer is explicit. Android writes a private
cache file only for that handoff, grants read access to the selected recipient,
schedules deletion after ten minutes and prunes expired files on re-entry.
The microphone starts dictation only on request. iOS requires on-device
recognition. Android opens the system speech activity with offline recognition
preferred. The recognizer controls processing. Only editable text returns to
the draft. Hadithly never includes audio in the report.
Neither feedback path submits data to Convex, Sentry or PostHog.

## Presentation tokens

The platform themes own colors and control recipes. App appearance resolves app
chrome; Reader appearance resolves Reader chrome, including Today and Saved
previews. Status marks use the Reader palette's resolved appearance on iOS
and the displayed surface's luminance on Android.
Theme changes do not change persisted reading or translation preferences.

SwiftUI and Compose keep their native typography and accessibility behavior.
The public site consumes its own CSS custom properties from one shared
stylesheet. The [design contract](../DESIGN.md#token-ownership) describes which
values to share and which remain scoped to a component, artwork, or user
preference.

## Public website media delivery

The website can load its already-public canyon, handset, preview and ambient
media directly from a separate R2 bucket at `assets.hadithly.app`. The
[website media index](../site/public-media-index.js) pins SHA-256 object versions.
The site still deploys the phone manifests, code and byte-identical same-origin
fallbacks. This shifts successful requests off Vercel; it does not shrink the
deployment bundle or re-encode the visitor's files. Native apps, Convex and
private content delivery do not use this bucket.
Fetched media aborts an idle CDN body as well as an idle connection. Sound and
model transfers keep their original eight- and ten-second limits, reserving at
least half for same-origin fallback. They start on the website origin when
the browser reports Data Saver or a known slow connection. Canyon playback
still allows a progressing read and cancels it when its scene is disposed.
Actual caller cancellation ends the entire read without retrying. Reproduce the
body-stall and cancellation checks with
`python3 scripts/test-site-public-media.py --engine chromium` or `--engine webkit`.

Enable the origin only in an isolated, full website release. Retain the prior
live asset assembly; a clean checkout only has the welcome fallback. After
assembling the [full phone preview](../scripts/assemble-website-preview.py)
and verifying the Cloudflare media bytes, anonymous CORS and video `206`
responses, run `python3 scripts/prepare-public-media.py <site-directory> --enable`.
Leave the flag off when the remote files are not available. Check both browser
families on the protected release before promoting it; keep the previous
Vercel deployment available for rollback. Do not remove same-origin media
while older clients and the new deployment still need it for fallback.

## Reader search

The Reader search sheet uses cached Sunnah.now English for legacy collections.
For schema 3 it asks the layered Reader session for the installed Arabic and
the Reader's selected translation if installed and authorized. The installation
owns the search cache and binds each index to the active immutable manifest.
SQLite FTS4 keeps the same search behavior on the supported native SQLite
builds. Each index is built from verified local shards, uses separate
normalized search text, and resolves results through the Arabic edition's
exact canonical location. Exact printed aliases precede text matches. After
an installed text miss, [topic search](HAD-70_DISCOVERY.md) can retry one
Arabic phrase on the same authorized index. Searches
do not read Saved, Continue, or any other private activity.

The schema 3 Reader uses installed indexes without a network request. Missing
installed locales can use explicitly registered portable indexes. Search shows
online and offline language coverage. The native session verifies the exact
edition grant before using a hosted index and before resolving an online hit.
The shared cache contains verified, disposable SQLite files. Cached legacy
Sunnah.now English still uses its existing query.

The [private topic classifier](HAD-72_TOPICS.md) scores existing Nawawi
discovery titles once per version. Generated catalogs are held after the
independent quality check failed. The owner-local Debug QA path reads an
explicitly enabled [untracked catalog](../catalog/README.md). The Arabic manifest digest
and canonical ID bind each AI caption to the source sheet and search results.
An exact localized topic can add rows from the authorized SQLite index after
text matches. Contents Jump bypasses this expansion. Publisher categories,
grades, share payloads and immutable edition bytes stay independent.

The [private Nawawi beta](evidence/HAD-70/README.md) and
[owner-only Samt Malik expansion](evidence/HAD-70/samt-search.md) add one
submit-only request to the [Convex meaning route](../backend/convex/semantic.ts).
The route selects an index and allowed languages by exact Arabic manifest,
checks the live edition and search grant, reserves one request against the
shared daily cap, then sends the text and index selector to an authenticated
[Worker](../backend/tools/semantic/worker.mjs). The Worker embeds the query
and returns ranked IDs from the selected Vectorize index. Neither the
regular text search nor a disabled meaning locale uses this route.
Convex resolves a strong leader against the current locator after checking
access again. Both apps verify the canonical ID and internal ordinal against
the exact Arabic shard, volume and row, then use the hosted search grant on
tap. Nawawi additionally checks its printed reference; the unnumbered
Samt bundle displays no invented printed number. Locale availability is
edition-specific, not evidence of broad semantic quality or public access.

## Owner-private Fawaz Preview

A separate Debug target uses the existing Hadithly tabs, Library and Reader with a local catalog. The SQLite builder verifies the pinned audit inputs. The preview adapter supplies the normal Reader page cache and exact Fawaz references. The preview target disables account, shared catalog, progress, translation requests, and export paths. [Local import and Android handoff](HAD-78_FAWAZ_PREVIEW.md)

## Corpus release formats

The [layered content contract](HAD-66_LAYERED_CONTENT.md) defines schema 3 Arabic and translation manifests and their immutable shards. The [layered backend](HAD-66_LAYERED_BACKEND.md) uses the existing Convex catalog pointer table, grants and licenses with explicit schema 3 selection. Both native Offline Stores delegate reads and installs to the layered content components. The [Debug profile](../backend/README.md#configure-a-build-host-once) selects one shared LAN origin for authorized builds. The server's `layerReader` combines the verified account with a local delivery allowlist for schema 3 reads. The account remains the sole owner of sync, processing and quota. Explicit loopback overrides support isolated verification. Hosted delivery requires a verified account and an exact grant, and the apps store catalog metadata and installed objects separately for each deployment and account. The existing Library and Reader keep their entry points and render the pinned edition through their normal outline and page models. When an Android Reader entry resolves a legacy address to an authorized schema 3 session, that session owns page loading and its cache even if the screen opened with the shared legacy page store. Reader entry takes ordered volume IDs and passage counts from the verified Arabic manifest and loads the first outline shard only for the opening volume. Contents reads source titles as volume rows appear and loads headings and exact destinations for expanded volumes. Reader pages follow the outline for the volumes they access. Staging and offline Arabic installation both derive heading counts and first-passage locations from verified Arabic rows. Online reading resolves reviewed legacy identities in windows of 32 passages for Saved and Continue. The Arabic installer fetches reviewed references in pages of 32 and stores a local index for exact links and ordinary reading offline. Selected translation manifests bind to the exact Arabic content digest. Atomic installation records select verified, digest-addressed files and retain the previous Arabic revision for authorization-gated rollback. Schema 2 remains an independent fallback before a layered Reader session starts. Hosted search index delivery uses the same exact-edition grants and private artifact route. Its metadata is fetched separately when searching so ordinary Reader requests retain their existing access pattern.

Android Saved passes the hadith ID to the layered Reader. The Reader matches that ID against reviewed provider aliases for the selected Arabic manifest and checks the resolved ID before opening the passage.

Android OfflineStore checks the Wi-Fi preference and active network before starting a layered download and before fetching each missing artifact or page of reviewed aliases.

Library groups visible editions for navigation. Fresh local Library and Today
shelf taps keep explicit reference and publisher choices. On Android, a saved
position also keeps its edition. For otherwise fresh entries with translation
visible, both apps compare verified translated fractions within the work.
Android checks up to five edition manifests concurrently through OfflineStore
and can read a continuation page. A complete installed default needs no probe.
Ties and unavailable evidence retain the normal entry choice, with a readable
installed base preferred offline. Reader resumes only the chosen edition’s
position. Continue, Saved, search and exact links bypass this comparison.
Both apps restore active installations within the current account before
refreshing the catalog. These choices never create a passage alias.

The Reader pins its Arabic reference manifest.
It can authorize a published translation against that exact base and retain a
known translation digest across catalog updates. Discovery returns only grants
visible to the current reader; an unavailable pack is not proof that a passage
is missing. A verified compatible shard is required to establish a source
omission. Translation choices do not change the Arabic narration's grades.
Opted-in discovery can list up to two explicitly registered alternatives per
Arabic content revision and locale, with each grant rechecked. Their registry
slot does not replace the default or make a denied primary silently fall back.
On Android, an opted-in publisher choice may try up to two authorized
alternatives in the same language after a verified omission.
Search matches and guest resumes keep their exact publisher.
After a verified gap, both the opened passage and explicit options use the
same approved shared revision and deadline. Both clients use the opened-passage
lookup for all languages. Explicit options carry the selected publisher digest
through the same authorization and post-read checks. A signed-in processing challenge
receives only a cache hit when approved text already exists.

Installed search serializes index builders separately from installation access
updates. A cold builder uses verified local shard files and a temporary
database. Authorization refresh and Reader access continue during the build.
The installer rechecks the exact selection before publishing the derived
index or returning results. A withdrawn translation can leave Arabic search
available. A withdrawn Arabic edition loses both search and Reader access.

For a cold remote Arabic shard, the Reader session overlaps the verified index
and pack reads and checks access again before publishing the joined cache
entry. Installed Reader shard reads use their verified local files. The
installer verifies the index and pack together within one shard and completes
their integrity checks before advancing to the next shard.

The Reader resolves an exact canonical target from an authorized installation's
verified Arabic shard indexes when it has no cached reviewed alias. It checks
the supplied volume first. Contents checks reviewed legacy references first.
It also accepts a unique printed reference from the active Arabic edition's
verified installed or hosted index. Contents matches the original label exactly
and leaves repeated labels unresolved. Synced Saved and Continue writes and legacy links require reviewed mappings.

For a reviewed schema 3 guest position, both local Readers can reopen one
recent passage without a download. Continue checks the exact edition, page
and translation. The window holds at most 4 MiB of verified artifacts for
24 hours or until either grant expires. A live denial invalidates it.
Installed editions take precedence.

When a passage lacks a reviewed legacy mapping, each app can keep one
guest position per backend. Both exclude it from backups, account import and
sync. The
[iOS Offline Store](../ios/Hadithly/Core/Offline/OfflineStore.swift) requires
the matching installation. The
[Android Offline Store](../android/app/src/main/kotlin/com/hadithly/app/core/offline/OfflineStore.kt)
can also open the exact edition online. Both check the guest scope, Arabic
manifest, canonical passage, shard index and selected translation revision.
The position alone grants no access to text.

Android restores a nonzero offset after the published text settles. A short
passage can initially leave space below the footer. The Reader adds enough
temporary padding to fill that space and reach the saved offset, then reduces
it as neighboring passages join the page.

Android Today, daily push and the Daily widget request the exact provider
passage. A layered edition needs a reviewed alias. The displayed notification
or widget language does not override the Reader's preferences. Continue
widgets open scoped local progress; no account or position travels in the intent.

Layered Reader lookahead warms adjacent volumes as the reader approaches a
boundary. It prepares the previous volume's last page or the next volume's
first page through the same authorized page store used by an explicit turn.

A private schema 2 release can bind one exact account or an explicit group of
up to 16 verified account identities. The cohort's catalog membership index is
written and cleared in the same transaction as the active release pointer.
Artifact and installed-access checks revalidate the immutable grant. The operator
can renew an expired private grant for the same release and audience. Renewal
leaves the release dormant until the operator activates it with the new grant ID.

The [R2 release origin](../scripts/content/r2-release-origin.mjs) streams schema
2 pack bytes and serves checksum-addressed index and chunk objects. Convex
owns discovery, exact manifests, Saved bindings, and release state.
The [schema 3 private edge](HAD-66_LAYERED_BACKEND.md#production-edge-preparation-not-activated)
can also stream exact R2 objects while Convex returns a bodyless, per-request
authorization receipt. It is off by default; Dev and production account
audiences, hosts, cohort approvals and immutable digest checks stay separate.
Without the opt-in, the authenticated Convex artifact proxy remains the
default delivery path.
Both delivery routes can separately opt into the
[bounded artifact membership proof](HAD-66_LAYERED_BACKEND.md#bounded-artifact-membership-optional-account-only)
created only during verified activation. The projection reads a compact
release authority and at most one object bucket rather than repeatedly
reading full large manifests. Publication lifecycle changes invalidate it
transactionally. A compact authority must match a live primary pointer and
unexpired anchor receipt even after an older writer's rollback; historical
and alternate releases use the full authority. Live grants, rights and invitation checks remain shared
with the original authorization. Use the
origin's anonymous HTTPS routes only for permitted audiences. Keep restricted
releases private or behind authorization that precedes cache lookup and every
response.

Account-restricted schema 2 releases use a verified Convex account grant.
The Worker checks the live release before every artifact response and bypasses
shared caches. Convex serves deployment-local Saved maps through an authenticated
route that rechecks the same active release. Existing guest delivery uses its
separate origin configuration. A collection has one active schema 2 pointer.
The restricted Worker configuration must carry the same expiry for each renewed
release before activation.
Use an isolated deployment to accept restricted versions of guest-visible
collections.

The [Fawaz ingestion adapter](../scripts/content/ingest_fawaz.py) uses the same
pinned source inventory as the preview. The adapter writes shared schema 3
artifacts outside Git. Translation inputs bind explicit matches to the exact
Arabic and translation snapshots. Translation alignment and search indexing
share the [schema 3 shard reader](../scripts/content/ingest_layered.py).
It checks passage identities, nonempty text and indexed byte ranges against
the immutable packs before either command publishes its output.

The [Sunnah.now importer](../scripts/content/ingest_sunnah_now.py) prepares
English, Urdu and Albanian from the same records as each Arabic edition.
It records narrator byte lengths alongside each manifest. Original narrator
lines stay in the translation. The [coverage command](../scripts/content/layered_coverage.py)
counts verified members by volume and source group independently of access.

Compatible signed-in clients request translated outlines with the existing
manifest, reading and locale queries. The protected Bukhari English layer
binds each title shard to the same account, source snapshot, Arabic volume
and outline digest. Both installers verify ordered chapter IDs before commit
and keep title objects with their translation during rollback. Reader and
Contents use the displayed translation digest. Missing titles retain the
original chapter and all positions continue to use the Arabic anchor.

## Where to start

| Journey | Owners |
| --- | --- |
| App setup and routing | iOS [AppEnvironment](../ios/Hadithly/App/AppEnvironment.swift), [RootView](../ios/Hadithly/App/RootView.swift), and [MainTabsView](../ios/Hadithly/Features/Main/MainTabsView.swift). Android [HadithlyApplication](../android/app/src/main/kotlin/com/hadithly/app/HadithlyApplication.kt), [MainActivity](../android/app/src/main/kotlin/com/hadithly/app/MainActivity.kt), and [MainTabs](../android/app/src/main/kotlin/com/hadithly/app/features/main/MainTabs.kt). |
| iOS first run | [OnboardingFlowView](../ios/Hadithly/Features/Onboarding/OnboardingFlowView.swift) owns first-run navigation, scenery selection, the device-local weekly goal, and the explicit notification prompt. RootView records completion. The first-reading subscription starts during scenery selection and stays active through the passage. |
| Open or resume the Reader | [iOS ReaderEntry](../ios/Hadithly/Features/Reader/ReaderEntry.swift) and [Android ReaderEntry](../android/app/src/main/kotlin/com/hadithly/app/features/reader/ReaderEntry.kt) own the open target. Today and Library use the same collection resolver on each platform. Continue supplies a reading position, and Saved supplies a hadith reference. [MainTabsView](../ios/Hadithly/Features/Main/MainTabsView.swift) presents one iOS cover for tab opens and incoming routes, with a distinct animation origin for each source. [Android MainActivity](../android/app/src/main/kotlin/com/hadithly/app/MainActivity.kt) gives each accepted link a new entry identity, including consecutive opens of the same URL. Android presents the captured origin and owns the per-entry ViewModel store. |
| Outline, page turns, exact landing | [ReaderModel](../ios/Hadithly/Features/Reader/ReaderModel.swift) and [ReaderViewModel](../android/app/src/main/kotlin/com/hadithly/app/features/reader/ReaderViewModel.kt) own reader state and page requests. Android sends them through [ConvexRepository](../android/app/src/main/kotlin/com/hadithly/app/core/data/ConvexRepository.kt). [Hadith data](../backend/convex/actions/hadithData.ts) returns a usable cached outline while [Collections](../backend/convex/collections.ts) schedules and deduplicates needed refreshes. When a legacy outline lacks source bounds, a canonical link can use one same-provider indexed cache lookup for its volume without waiting for the background refresh. A native request that cannot get the optional hint retries the ordinary outline once within the same timeout, so it can still open against an older backend. Cold and explicit outline refreshes fetch inline. For an uncached volume, the [provider adapter](../backend/convex/lib/sunnahNow.ts) pages through the volume endpoint and falls back to the book endpoint if it cannot match the outline count. When a requested passage is missing from the volume cache, the action checks its indexed provider identity. A known passage with a missing or conflicting volume cannot fall through to a neighboring page. A provider refill that omits a known target fails before cache writes. The action caches valid results in batches and uses one layout for exact target lookup and response assembly. [Cached hadiths](../backend/convex/hadiths.ts) return at most ten text rows plus layout metadata for explicitly prepared volumes on the opt-in path; other requests retain the full-volume fallback. See the [verification and rollout bounds](READER_PAGE_WORK_VERIFICATION.md). |
| Daily selection and widgets | [Daily actions](../backend/convex/actions/daily.ts) own selection and daily payloads. A cold selection reads [eligible identities](../backend/convex/hadiths.ts) in bounded pages, then loads the passage chosen by the [eligibility-checked persistence mutation](../backend/convex/dailySelections.ts). iOS [WidgetKit](../ios/HadithlyWidgets/HadithlyWidgets.swift) and Android [Glance](../android/app/src/main/kotlin/com/hadithly/app/features/widgets/HadithlyWidgets.kt) render snapshots. The apps route taps through [LinkRouter](../ios/Hadithly/App/LinkRouter.swift) and [WidgetEntryActivities](../android/app/src/main/kotlin/com/hadithly/app/features/widgets/WidgetEntryActivities.kt). |
| Purchases and AI access | The [webhook](../backend/convex/http.ts) authenticates RevenueCat and checks the app and environment. The [queue](../backend/convex/subscriptions.ts) records the event, fences stale reads and suspends affected grants in one mutation. A [subscriber refresh](../backend/convex/actions/subscriptions.ts) applies each account’s snapshot and removes its retry binding atomically. Transfers continue through later batches when one subscriber is unavailable. [Finite access](../backend/convex/lib/revenueCat.ts) determines status, account export and [AI admission](../backend/convex/quotas.ts). A scheduled mutation invalidates the plan at its finite deadline and skips superseded renewals. Both clients use the one-shot `quotas:readTranslationAllowance` mutation for server-time reads at the rolling boundary. It shares the allowance calculation with admission and the earlier query. The native purchase managers pin unresolved store operations to their owner and check the account again on completion. The iOS TestFlight beta also opens the existing paywall from [Subscription settings](../ios/Hadithly/Features/Settings/SettingsDestinations.swift) for the current session's server-confirmed Free plan. |
| Anonymous usage counts | On a direct switch between known accounts, [AppEnvironment](../ios/Hadithly/App/AppEnvironment.swift) and [SessionManager](../android/app/src/main/kotlin/com/hadithly/app/core/session/SessionManager.kt) cancel uploads and clear pending counts and recovery timers. First observation and same-account refresh preserve counts. Sign-out clears the queue. Switching accounts leaves the device sharing choice unchanged. Neither app puts account identifiers in a summary. |
| Sign-in and account changes | [SignInView](../ios/Hadithly/Features/Auth/SignInView.swift) and [SignInScreen](../android/app/src/main/kotlin/com/hadithly/app/features/auth/SignInScreen.kt) scope provider work to the current screen. Android creates a fresh [SignInViewModel](../android/app/src/main/kotlin/com/hadithly/app/features/auth/SignInViewModel.kt) each time. Both apps check the returned session against the active Clerk session before reporting success. Profile edits require the original session. Password recovery follows the original sign-in attempt and reuses its verified state on password retry. |
| Identity, Saved items and reading position | [Convex auth](../backend/convex/auth.config.ts) and [identity](../backend/convex/lib/identity.ts) resolve verified credentials. The [iOS](../ios/Hadithly/Core/Saved/UserLibraryModel.swift) and [Android](../android/app/src/main/kotlin/com/hadithly/app/core/data/UserLibraryModel.kt) library models connect local projections to [Library Sync](../backend/convex/librarySync.ts). Both clients still subscribe to the compatibility snapshot alongside bounded reads. |
| Translation and evidence | [Translation records](../backend/convex/translations.ts) and [translation actions](../backend/convex/actions/ai.ts) own exact-locale lookup and generation. Visibility and prefetch are cache-only. [The v2 translation resolver](../backend/convex/v2Translations.ts) joins the active content release to a verified original revision and an independently approved sharing grant. Each sharing or offline approval receipt identifies one grant or overlay. The resolver checks receipt ownership and the approved content digest on reads. Deleting a correction removes its revision and any matching head, retaining only the spent approval digest in `retiredTranslationApprovals`. The curated Reader checks the installed publisher edition first and uses the resolver only for missing exact-locale text. The explicit Translate action uses [quota admission and completion](../backend/convex/quotas.ts) to reserve spend, deduplicate work and suspend new provider calls during an outage. The hosted v2 Reader uses [processing grants](../backend/convex/v2Translations.ts), [device integrity](../backend/convex/generationIntegrity.ts), and [durable generation jobs](../backend/convex/v2TranslationJobs.ts) for explicit signed-in translations. A published or shared cache hit requires no generation reservation even when generation is disabled. The [schema 3 processing policy](HAD-92_PRIVATE_LAYERED_TRANSLATION.md#reviewed-processing-policy) lets an operator approve one exact record and field for signed-in readers already authorized by its pinned delivery grant. The explicit challenge can issue a private account grant; authorization rechecks the linked policy before dispatch and private reads. The scheduled [worker](../backend/convex/actions/v2TranslationGeneration.ts) verifies the current Arabic bytes before contacting its pinned model and keeps the expiring result private to the requester. Its optional comparison requires a current independent meaning decision for the exact Arabic and comparison digests. The [exact-pair review API](../backend/convex/v2ComparisonReview.ts) binds two independently supplied review passes to the current verified packet. The native [iOS](../ios/Hadithly/Features/Reader/EvidenceSubmissionSheet.swift) and [Android](../android/app/src/main/kotlin/com/hadithly/app/features/reader/EvidenceSubmissionSheet.kt) forms submit to [Convex evidence](../backend/convex/evidence.ts). Curated corrections carry the exact shared revision, release, original Arabic digest and locale. They use the same private upload, consent and scanning flow and remain private until [independent v2 review](../backend/convex/evidenceReview.ts) and a separate exact-packet sharing approval agree. Published corrections remain bound to the retained evidence and current rights on online and offline reads. When explicitly enabled, an exact sharing approval queues the [reviewer worker](../backend/convex/actions/evidenceReview.ts). The worker verifies the packet, leases and reserves the reviewer pair, then rechecks the packet at publication. [Evidence processing](../backend/convex/actions/evidenceProcessing.ts) brokers requests to the [private processor](../backend/evidence_processor/README.md). |
| Private schema 3 AI translation | The [exact-source bridge](HAD-92_PRIVATE_LAYERED_TRANSLATION.md) checks the current Arabic edition, passage and processing grant before the existing private AI job can reserve quota or call the provider. The manual sheet can request a [publisher explanation translation](HAD-69_TRANSLATION_BENCHMARK.md) with a separate profile and grant. The settled Reader passage calls `layeredTranslation:resolveOpened` only when published text is missing. It reuses eligible publisher, shared or private results before an optional local fixture request. A default-off metadata path can observe finished, already-verified R2 translations without pulling the original bytes again; misses and generation still verify the bytes. The native preference stores own the reading locale and disclosed automatic translation choice. |
| Shared translation reports | The [signed-in report mutation](../backend/convex/v2Translations.ts) stores the allegation under the reporter's account and deduplicates by exact release, passage, Arabic digest, locale and translation revision. The [evidence dispatcher](../backend/convex/evidenceCases.ts) attaches up to ten reports per pass to [private review cases](../backend/convex/v2ReportReviews.ts). The internal claim carries revision identifiers and one expiring token. Claim and settlement check the current shared revision, rights and live reports. Three attempts can end in a private hold. With no configured reviewer, the dispatcher holds eligible cases privately. A case remains while any exact report is live, and removing the last report cancels its lease. Independent correction approval and audited rights actions control publication and revocation. Tests supply mocked review results. |
| Offline collections | Android Library restores active installations for the current account before catalog refresh. Library and Settings use the same validated translation list for each language and exact Arabic revision. The Library coverage sheet optionally requests the [verified publisher union](HAD-58_CONTENT_EXPANSION.md#collection-translation-coverage). [Convex offline manifests](../backend/convex/offlineDumps.ts) return the latest compatible base from the [indexed artifact lookup](../backend/convex/lib/offlineManifestQueries.ts). The query checks current rights before issuing a storage URL. V1 translation packs remain disabled. [HAD-55 verification and v2 handoff](HAD-55_OFFLINE_MANIFEST_VERIFICATION.md) The [iOS](../ios/Hadithly/Core/Offline/OfflineStore.swift) and [Android](../android/app/src/main/kotlin/com/hadithly/app/core/offline/OfflineStore.kt) stores refresh the authorized manifest on retry and stream bytes into a version-specific staging file. Verification of size, digest and Saved coverage precedes activation. Settings uses the latest verified catalog or exact manifest to offer updates. It asks the store to refresh publisher selection before restoring a retained schema 2 version. The queued rollback stays bound to that version through retry. A prior denial clears only with a matching access receipt. The store verifies the pack and rechecks publisher selection before replacing the retained files. An interrupted transfer keeps its partial file for a checked Range retry. [V2 shared overlays](../backend/convex/v2TranslationOverlays.ts) authorize an exact release and locale against separately approved shared revisions. Settings downloads only the selected language. The offline Reader matches the Arabic digest before using the overlay and leaves publisher text in place. On Android, the Reader opens the downloaded outline and page together when there is no default network or the live outline request fails. When reading a downloaded page, a volume turn uses the same download if it covers the destination. |
| Curated development Reader | The [importer](../scripts/content/ingest.py) emits per-entry compressed chunks, a bounded portable membership index, and an indexed JSON download. A separate loopback origin serves deployment-local Saved references bound to the index digest. The [Convex manifest](../backend/convex/lib/developmentContent.ts) authorizes the checksum-addressed bytes on an isolated local deployment. The native offline stores resolve installed passages by verified byte range, then use a bounded reading cache or an on-demand fetch. The Reader pins the manifest and preserves semantic position and private library identity. [HAD-45 pilot](HAD-45_CONTENT_PILOT.md) · [HAD-58 expansion](HAD-58_CONTENT_EXPANSION.md) |
| Samt Arabic preparation | The [Samt adapter](../scripts/content/ingest_samt.py) verifies the pinned release and calls the same v2 artifact writer. It keeps original edition numbering, alternate references and page locations in a private local receipt. Release staging requires verified delivery rights. [HAD-61 preparation](HAD-61_SAMT_PREPARATION.md) |
| Publisher monitoring | The [host timer entry point](../scripts/content/schedule_hadeethenc.py) serializes rate-limited HadeethEnc checks and the [monitor](../scripts/content/monitor_hadeethenc.py) owns conditional requests and per-locale observations. The [offline candidate builder](../scripts/content/stage_hadeethenc.py) compares a reviewed digest to the pin and verifies schema 3 shards. [Operator review](HAD-58_CONTENT_EXPANSION.md#schedule-a-private-check) precedes grants and activation. |
| Content release registry | The [Convex operator API](../backend/convex/contentReleases.ts) stages immutable receipts, checks the exact edition and artifact grant, and switches a bounded catalog pointer with an expected version. Withdrawal disqualifies the affected release from rollback. Disabled-by-default delivery queries expose the same bounded catalog and check exact installed versions independently of the active pointer. The [staging tool](../scripts/content/stage-release.py) generates release receipts from validated portable content. Both native [offline stores](../ios/Hadithly/Core/Offline/OfflineStore.swift) also consume published catalog pages and verify each selected index. The [publisher reference operator](../backend/convex/publisherReferences.ts) provisions target-local Saved IDs from the deployment’s approved decoded index. The manifest carries the checksummed Saved map on the Convex origin. Reader access checks the exact grant and persists confirmed version denials. |
| Schema 3 passage grades | The [iOS](../ios/Hadithly/Core/Offline/LayeredReaderSession.swift) and [Android](../android/app/src/main/kotlin/com/hadithly/app/core/offline/LayeredReaderSession.kt) Reader sessions carry all grades from the verified Arabic passage into the existing source sheet. Each row preserves the publisher's grade label, authority, and source URL. The Reader header uses a single normalized grade only when the passage supplies one assertion. |
| Public site and links | [Canonical fallback](../site/canonical.js) calls the public resolver in [hadiths](../backend/convex/hadiths.ts) through the [production endpoint](../site/convex-config.js). It shows cached reference metadata and preserves the app link. Showing passage text requires verified public display rights. [Support](../site/support.js) and [diagnostics](../site/diagnostics.js) use [Convex HTTP routes](../backend/convex/http.ts). [Status](../site/status.js) reads the published status file. |
| Reader fixtures | [AutomationContext](../ios/Hadithly/Core/Automation/AutomationContext.swift) gates launch flags in [RootView](../ios/Hadithly/App/RootView.swift). The [Reader fixtures directory](../ios/Hadithly/Features/Reader/Fixtures) contains separate entry, opening, paging, Contents, menu and Saved, page rendering, accessibility, and type-sizing fixtures. [ReaderFixturePage](../ios/Hadithly/Features/Reader/Fixtures/ReaderFixturePage.swift) supplies the common synthetic pages. Android uses the guarded [emulator runner](../scripts/run-android-ui-tests.py) and [instrumentation source set](../android/app/src/androidTest). |

When a patch changes ownership, a route, or a data read, update the affected
row and diagram in the same commit. Keep proposed changes in their session
notes until the code is in place.

### Reader translation checks

The legacy Reader action and v2 worker share output checks in
[translationSafety](../backend/convex/lib/translationSafety.ts). The Reader
requires one complete response with no risk flags and only offered citation
IDs. Completion rechecks permissions. The q1-v3 prompt applies to new jobs.
Display also accepts the previous q1-v2 digest for the same inputs and live
grants. The [local replay and source lookup](HAD-43_TRANSLATION_VERIFICATION.md)
run separately from Reader requests and cannot publish.
