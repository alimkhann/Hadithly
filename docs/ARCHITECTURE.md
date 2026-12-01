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
```

## Where to start

| Journey | Owners |
| --- | --- |
| App setup and routing | iOS [AppEnvironment](../ios/Hadithly/App/AppEnvironment.swift), [RootView](../ios/Hadithly/App/RootView.swift), and [MainTabsView](../ios/Hadithly/Features/Main/MainTabsView.swift). Android [HadithlyApplication](../android/app/src/main/kotlin/com/hadithly/app/HadithlyApplication.kt), [MainActivity](../android/app/src/main/kotlin/com/hadithly/app/MainActivity.kt), and [MainTabs](../android/app/src/main/kotlin/com/hadithly/app/features/main/MainTabs.kt). |
| Open or resume the Reader | [iOS ReaderEntry](../ios/Hadithly/Features/Reader/ReaderEntry.swift) and [Android ReaderEntry](../android/app/src/main/kotlin/com/hadithly/app/features/reader/ReaderEntry.kt) own the open target. Today and Library use the same collection resolver on each platform. Continue supplies a reading position, and Saved supplies a hadith reference. [MainTabsView](../ios/Hadithly/Features/Main/MainTabsView.swift) presents one iOS cover for tab opens and incoming routes, with a distinct animation origin for each source. [Android MainActivity](../android/app/src/main/kotlin/com/hadithly/app/MainActivity.kt) gives each accepted link a new entry identity, including consecutive opens of the same URL. Android presents the captured origin and owns the per-entry ViewModel store. |
| Outline, page turns, exact landing | [ReaderModel](../ios/Hadithly/Features/Reader/ReaderModel.swift) and [ReaderViewModel](../android/app/src/main/kotlin/com/hadithly/app/features/reader/ReaderViewModel.kt) own reader state and page requests. Android sends them through [ConvexRepository](../android/app/src/main/kotlin/com/hadithly/app/core/data/ConvexRepository.kt). [Hadith data](../backend/convex/actions/hadithData.ts) returns a usable cached outline while [Collections](../backend/convex/collections.ts) schedules and deduplicates needed refreshes. When a legacy outline lacks source bounds, a canonical link can use one same-provider indexed cache lookup for its volume without waiting for the background refresh. A native request that cannot get the optional hint retries the ordinary outline once within the same timeout, so it can still open against an older backend. Cold and explicit outline refreshes fetch inline. For an uncached volume, the [provider adapter](../backend/convex/lib/sunnahNow.ts) pages through the volume endpoint and falls back to the book endpoint if it cannot match the outline count. The action caches the result in batches and uses one layout for exact target lookup and response assembly. [Cached hadiths](../backend/convex/hadiths.ts) return the full indexed volume to the action. See the [local measurements](READER_PAGE_WORK_VERIFICATION.md). |
| Daily selection and widgets | [Daily actions](../backend/convex/actions/daily.ts) own selection and daily payloads. iOS [WidgetKit](../ios/HadithlyWidgets/HadithlyWidgets.swift) and Android [Glance](../android/app/src/main/kotlin/com/hadithly/app/features/widgets/HadithlyWidgets.kt) render snapshots. The apps route taps through [LinkRouter](../ios/Hadithly/App/LinkRouter.swift) and [WidgetEntryActivities](../android/app/src/main/kotlin/com/hadithly/app/features/widgets/WidgetEntryActivities.kt). |
| Identity, Saved items and reading position | [Convex auth](../backend/convex/auth.config.ts) and [identity](../backend/convex/lib/identity.ts) resolve verified credentials. The [iOS](../ios/Hadithly/Core/Saved/UserLibraryModel.swift) and [Android](../android/app/src/main/kotlin/com/hadithly/app/core/data/UserLibraryModel.kt) library models connect local projections to [Library Sync](../backend/convex/librarySync.ts). Both clients still subscribe to the compatibility snapshot alongside bounded reads. |
| Translation and evidence | [Translation records](../backend/convex/translations.ts) and [translation actions](../backend/convex/actions/ai.ts) own exact-locale lookup and generation. Visibility and prefetch are cache-only. [The v2 translation resolver](../backend/convex/v2Translations.ts) joins the active content release to a verified original revision and an independently approved sharing grant. The curated Reader checks the installed publisher edition first and uses the resolver only for missing exact-locale text. The explicit Translate action uses [quota admission and completion](../backend/convex/quotas.ts) to reserve spend, deduplicate work and suspend new provider calls during an outage. The hosted v2 Reader uses [processing grants](../backend/convex/v2Translations.ts), [device integrity](../backend/convex/generationIntegrity.ts), and [durable generation jobs](../backend/convex/v2TranslationJobs.ts) for explicit signed-in translations. The scheduled [worker](../backend/convex/actions/v2TranslationGeneration.ts) verifies the current Arabic bytes before contacting its pinned model and keeps the expiring result private to the requester. Its optional comparison requires a current independent meaning decision for the exact Arabic and comparison digests. The [exact-pair review API](../backend/convex/v2ComparisonReview.ts) binds two independently supplied review passes to the current verified packet. The native [iOS](../ios/Hadithly/Features/Reader/EvidenceSubmissionSheet.swift) and [Android](../android/app/src/main/kotlin/com/hadithly/app/features/reader/EvidenceSubmissionSheet.kt) forms submit to [Convex evidence](../backend/convex/evidence.ts). Curated corrections carry the exact shared revision, release, original Arabic digest and locale. They use the same private upload, consent and scanning flow and remain private after scanning until v2 review takes them up. [Evidence processing](../backend/convex/actions/evidenceProcessing.ts) brokers requests to the [private processor](../backend/evidence_processor/README.md). |
| Offline collections | [Convex offline manifests](../backend/convex/offlineDumps.ts) return the latest compatible base from the [indexed artifact lookup](../backend/convex/lib/offlineManifestQueries.ts). The query checks current rights before issuing a storage URL. V1 translation packs remain disabled. [HAD-55 verification and v2 handoff](HAD-55_OFFLINE_MANIFEST_VERIFICATION.md) The [iOS](../ios/Hadithly/Core/Offline/OfflineStore.swift) and [Android](../android/app/src/main/kotlin/com/hadithly/app/core/offline/OfflineStore.kt) stores verify artifact integrity before activation. [V2 shared overlays](../backend/convex/v2TranslationOverlays.ts) authorize an exact release and locale against separately approved shared revisions. Settings downloads only the selected language. The offline Reader matches the Arabic digest before using the overlay and leaves publisher text in place. On Android, the Reader opens the downloaded outline and page together when there is no default network or the live outline request fails. When reading a downloaded page, a volume turn uses the same download if it covers the destination. |
| Curated development Reader | The [importer](../scripts/content/ingest.py) emits per-entry compressed chunks, a bounded portable membership index, and an indexed JSON download. A separate loopback origin serves deployment-local Saved references bound to the index digest. The [Convex manifest](../backend/convex/lib/developmentContent.ts) authorizes the checksum-addressed bytes on an isolated local deployment. The native offline stores resolve installed passages by verified byte range, then use a bounded reading cache or an on-demand fetch. The Reader pins the manifest and preserves semantic position and private library identity. [HAD-45 pilot](HAD-45_CONTENT_PILOT.md) · [HAD-58 expansion](HAD-58_CONTENT_EXPANSION.md) |
| Content release registry | The [Convex operator API](../backend/convex/contentReleases.ts) stages immutable receipts, checks the exact edition and artifact grant, and switches a bounded catalog pointer with an expected version. Withdrawal disqualifies the affected release from rollback. Disabled-by-default delivery queries expose the same bounded catalog and check exact installed versions independently of the active pointer. The [staging tool](../scripts/content/stage-release.py) generates release receipts from validated portable content. Both native [offline stores](../ios/Hadithly/Core/Offline/OfflineStore.swift) also consume published catalog pages and verify each selected index. Deployment-local Saved references are verified on the Convex origin. Reader access checks the exact grant and persists confirmed version denials. |
| Public site and links | [Canonical fallback](../site/canonical.js) calls the public resolver in [hadiths](../backend/convex/hadiths.ts) through the [production endpoint](../site/convex-config.js). It shows cached reference metadata and preserves the app link. Showing passage text requires verified public display rights. [Support](../site/support.js) and [diagnostics](../site/diagnostics.js) use [Convex HTTP routes](../backend/convex/http.ts). [Status](../site/status.js) reads the published status file. |
| Reader fixtures | [AutomationContext](../ios/Hadithly/Core/Automation/AutomationContext.swift) gates launch flags in [RootView](../ios/Hadithly/App/RootView.swift). The [Reader fixtures directory](../ios/Hadithly/Features/Reader/Fixtures) contains separate entry, opening, paging, Contents, menu and Saved, page rendering, accessibility, and type-sizing fixtures. [ReaderFixturePage](../ios/Hadithly/Features/Reader/Fixtures/ReaderFixturePage.swift) supplies the common synthetic pages. Android uses the guarded [emulator runner](../scripts/run-android-ui-tests.py) and [instrumentation source set](../android/app/src/androidTest). |

When a patch changes ownership, a route, or a data read, update the affected
row and diagram in the same commit. Keep proposed changes in their session
notes until the code is in place.
