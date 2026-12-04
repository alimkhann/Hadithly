# HAD-10 Reader cost baseline

November 29, 2026. Both simulator journeys passed on `5b98c14`. The largest measured database read was the Daily selection at launch. It read 836 documents and 1,262,170 bytes on each platform, including the 812-document Bukhari collection. Reader volume reads were close behind at 812 documents and 1,248,100 bytes on each platform. [Numeric evidence](verification/convex-cost/had-10-reader-baseline.json)

## Matched workload and cache state

Each app started as a guest with fresh app data, an empty Reader page cache, and no offline downloads or reading progress. Each used a separate process-cold local Convex instance seeded from the same November 28 generated Arabic and English fixture. Bukhari volume 1 had 800 records and volume 2 had 12. Six other collections had the same 12-record support seeds on both instances. The content and outlines were present before launch. The Convex query-result cache and Daily selections started empty. Cron jobs were disabled in the local copy, and provider credentials were absent. [November 28 Reader measurements](READER_PAGE_WORK_VERIFICATION.md) · [Fixture construction](../backend/convex/readerVolumePage.test.ts)

Each app used English UI and translation, 26-point Arabic and 16-point translation, light appearance, and Slide turns. Automatic translation was off before Reader entry. The apps opened Library and Bukhari, showed hadith 1, then used Contents to open hadith 25 on volume 1 page 4. Ten forward swipes reached page 14. A reverse swipe revisited page 13 at hadith 76. Closing and reopening Bukhari in the same process returned to hadith 76 on both apps. Normal prefetch ran throughout.

The tables group completion events by interaction start and include prefetch and reactive work in the same interval. The launch row ends at the collection tap. The reopen row includes two seconds of observation after the text check. Close had zero function calls on both apps. The JSON includes upload bytes, cache hits, close traffic, every turn time, function names, and UTC bounds. Android phase attribution uses a 792 ms clock adjustment measured between the emulator and host.

Time runs from automation issuing the interaction to observing the expected hadith header and visible Arabic text. It includes gestures and the automation framework's wait and polling behavior. The two frameworks use different synchronization, so these are single-run simulator observations with each platform's own time scale. Network bytes come from the loopback relay and include HTTP or WebSocket framing. Convex's local completion records reported zero network egress despite observed relay traffic. Cloud-metered egress, billing, storage usage, and provider billing remain unmeasured. No content-provider or generation calls were recorded. [Convex usage fields](https://docs.convex.dev/production/integrations/log-streams) · [Convex usage limits](https://docs.convex.dev/production/state/limits)

## iOS Reader

iPhone 18 Pro simulator, iOS 27, Xcode 27.0. The native XCTest passed. Cold process launch through Library to first text took 16.04 s.

| Phase | Convex completions | DB documents read | DB bytes read | Client download bytes | Time to visible text |
| --- | ---: | ---: | ---: | ---: | ---: |
| Launch and Library | 11 | 846 | 1,265,491 | 3,811 | |
| Cold Bukhari open | 12 | 823 | 1,259,807 | 34,424 | 2.54 s |
| Contents jump to 25 | 7 | 1 | 10,956 | 23,175 | 5.08 s |
| Ten forward turns | 40 | 70 | 99,840 | 100,721 | 2.06 s median |
| Warm page revisit | 1 | 0 | 0 | 1,221 | 1.81 s |
| Warm collection reopen | 12 | 0 | 0 | 34,462 | 1.95 s |
| Whole journey, including Close | 83 | 1,740 | 2,636,094 | 197,816 | |

## Android Reader

Android 16 emulator, `sdk_gphone64_arm64`. The guarded Compose instrumentation run passed. Cold process launch through Library to first text took 7.25 s. The probe set guest preferences after the process started, which can contribute to the launch completion count. The passing run used a fresh backend and an unmerged Compose tree for its visible-text check after the initial check timed out.

| Phase | Convex completions | DB documents read | DB bytes read | Client download bytes | Time to visible text |
| --- | ---: | ---: | ---: | ---: | ---: |
| Launch and Library | 34 | 857 | 1,274,874 | 7,175 | |
| Cold Bukhari open | 12 | 823 | 1,259,807 | 34,022 | 815 ms |
| Contents jump to 25 | 6 | 0 | 0 | 22,145 | 694 ms |
| Ten forward turns | 40 | 70 | 99,840 | 100,707 | 383 ms median |
| Warm page revisit | 1 | 0 | 0 | 1,219 | 357 ms |
| Warm collection reopen | 11 | 0 | 0 | 32,866 | 469 ms |
| Whole journey, including Close | 104 | 1,750 | 2,634,521 | 198,134 | |

## Signed-in Saved

One synthetic owner with 25 bookmarks used the native clients' compatibility query through the local Convex HTTP API. Convex verified a locally signed identity and rejected the same query without authentication. One uncached `librarySync:savedSnapshot` read returned all 25 items. It read 77 documents and 50,878 database bytes and sent 31,525 bytes through the relay, including the HTTP response framing. The probe measured the signed-in query and its response. A native Clerk sign-in and Saved render were outside this probe. [Saved query](../backend/convex/librarySync.ts) · [Owner-scoped reads and hadith lookups](../backend/convex/library.ts) · [Convex JWT verification](https://docs.convex.dev/auth/advanced/custom-jwt)

## Largest costs and next test

1. **Daily launch selection.** The Today and Daily widget actions share `pickDailyHadith`. With an empty selection cache, it calls `hadiths:listByCollection` until it finds an eligible item. The 836 document reads include three uncached collection queries on each platform. Android also recorded nine cached collection queries. This is the largest database cost in the measured launch-to-revisit journey. Frequency with previously persisted Daily selections remains open. [Daily selection](../backend/convex/actions/daily.ts) · [Collection query](../backend/convex/hadiths.ts)
2. **Reader volume retrieval.** Each platform called `getReaderPage` 18 times, including prefetch and three calls on the warm collection reopen. The first reads of volumes 1 and 2 cost 1,234,288 and 13,812 database bytes. The other 16 `listByVolume` results were cached. All ten forward-phase volume queries were cache hits. The 99,840 database bytes in that phase came from translation-default reads. The warm page revisit issued zero page actions, and the warm collection reopen still downloaded about 33–34 KB while reading zero database bytes. [Reader action](../backend/convex/actions/hadithData.ts) · [Volume query](../backend/convex/hadiths.ts)
3. **Saved compatibility snapshot.** Its 25 per-item hadith lookups add to the owner-scoped reads. This sample establishes the local cost at 25 bookmarks. Signed-in usage frequency remains open. [Saved read path](../backend/convex/library.ts)

The smallest change worth testing is a local Bukhari-only Daily cache-miss comparison. Feed the existing day-based selection a compact, ordered list of eligible IDs and load the chosen record by ID. Use the current lookup as the fallback when that list is missing or stale. Repeat the same fresh-cache journeys and check database bytes and the selected canonical ID. Verify that eligibility and revocation still apply, and that translation provenance and quota behavior match the baseline. No optimization was applied.

## HAD-73 Daily cache-miss follow-up

An isolated local Convex instance imported the prepared Sunnah.now Bukhari
snapshot through the normal cache upsert. The signed-out Today action picked
from the first 42 records, the first 812 records, and the full 7,277 records.
The runner cleared the saved Daily choice between attempts, invalidated the
candidate query ranges for cold trials, and then repeated with cached
candidate queries. Cron and external providers were disabled. The measured
wall time starts at the local action request and ends at its parsed result.

| Cached Bukhari records | Action cold p50 before → after | Backend result bytes before → after |
| --- | ---: | ---: |
| 42 | 66 → 52 ms | 117,818 → 4,436 |
| 812 | 236 → 149 ms | 1,820,827 → 86,712 |
| 7,277 | Read limit error → 774 ms | Read limit error → 793,767 across 8 pages |

Result bytes are the uncompressed JSON values crossing the Convex query
boundary. The 812-record case still reads 812 documents and 1,911,188
database bytes on a cache miss. The 42- and 812-record picks matched the full
public payload digest after dropping the isolated database ID. The full run
matched the existing date-based choice calculated from the same 7,277
source IDs. The failed baseline read had already scanned 6,908 records and
17,219,686 database bytes. The candidate read all 7,277 records and
18,236,556 bytes across eight queries, with at most 2,786,892 database
bytes per query in this fixture. With the saved choice still cleared and
the candidate query results cached, the full selection took a median
80 ms across two repeats.

For a repeat, use the same pinned private Sunnah.now snapshot on both local
builds, seed through the existing provider mapper, and preserve the date and
timezone. Clear the stored Daily selection and update only the cache metadata
on one document per page to force query cache misses. Compare the Today
payload and the query completion records. The regression test exercises the
normal action with an eligible passage beyond a full ineligible page. A
scratch mutation that stopped after page one failed this test because the
action returned no passage. Each page asks Convex to read up to 1,024
records or 4 MiB. The document that crosses the byte threshold can also
count toward usage. A separate synthetic test with eight large documents
forced real incomplete pages. Using the scanned row count to resize the
first retry cut the selection from 11 queries and 39,865,631 bytes to
three queries and 9,342,201 bytes. The selected payload digest matched.
These local results measure internal serialization and bound individual
database reads. Hosted usage, spending, and device rendering have
separate acceptance checks. [Convex transaction limits](https://docs.convex.dev/production/state/limits#transactions)
