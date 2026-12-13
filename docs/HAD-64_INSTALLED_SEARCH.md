# HAD-64 installed corpus search

The existing Reader search sheet searches the active downloaded schema 3
Arabic edition and the selected installed translation. Results from either
language open the exact canonical passage in the Arabic edition, including
across volumes. Printed numbers, `scheme:number` and `book-id:number` are exact
aliases. Repeated printed numbers can return multiple passages. An absent
translation contributes no searchable text. Results identify their publisher.

## Bounds and lifecycle

Each edition gets a disposable FTS4 index keyed by its manifest digest. The
first query builds it from the verified local passage shards, one shard at a
time, on the installation executor. The query accepts at most 1,024 UTF-8
bytes and returns at most 25 results. The preview keeps the first 240 Unicode
scalars of the original passage. Search normalization removes Arabic-script
marks in the Arabic blocks and spaces CJK characters for phrase matching,
including single-character queries. It never changes Reader text.

Installed index format 3 stores the manifest digest inside the database.
Before reading snippets, the app checks it against the authorized layer,
not just the filename. A legacy or mismatched index rebuilds on demand
from the verified shards. This does not change the portable index format.

SQLite limits an index to 32 MiB. The cache evicts older indexes above 96 MiB.
Publishing an install, rolling back, removing it, or recording a denied
grant prunes superseded indexes. Search uses the existing authorization
record and exact Arabic dependency. A retained eligible rollback can rebuild
its index. Neither queries nor indexes include private Saved or reading
activity.

## Coverage and cost

Schema 3 Readers use the installed index when they have the authorized
edition. A search with both selected layers installed needs no Convex calls
or network bytes. For a missing installed layer, Search checks for a separately
registered index for the exact edition. Hosted results require a live grant,
and the sheet identifies online and offline language coverage. Legacy Sunnah.now
continues to use its existing cached English query.

The portable database belongs to the same 96 MiB disposable cache. Its
ordered blocks each carry a size and digest. The client verifies the
assembled digest and keeps these files separate from offline installations.
Confirmed search-only withdrawal invalidates the open results. Offline Arabic
can still serve independently authorized results if its hosted translation
loses network access.

The Mac authoring comparison used six pinned HadeethEnc editions spanning
11,079 rows. Portable contentless FTS4 sidecars totalled 8,921,088 bytes and
matched on repeat. A one-time transfer of all six sidecars would add that
amount of delivery before any queries. Serving only selected locales or
volume shards can reduce transfer, with request and index-coverage overhead.
The pinned real Bukhari Arabic and English indexes took six requests and
10,838,016 delivered bytes on the isolated corpus route. The figures measure
artifact transfer. Canonical cloud usage and CDN costs still require a
hosted acceptance run. [Authoring comparison](https://github.com/alimkhann/Hadithly/pull/74)

## HadeethEnc measurements

A macOS run used the native Swift FTS4 index and schema 3 passage decoder
against the six existing HadeethEnc editions. It verified the manifest,
index, and passage hashes, checked a printed alias and a phrase in each
edition, and checked one-character searches in Japanese and Chinese. Query
p95 uses 40 alternating exact and phrase queries per edition. These results
measure the index only and exclude the Reader and device rendering.

| Edition | Passages | Index bytes | Build ms | Query p95 ms |
| --- | ---: | ---: | ---: | ---: |
| Arabic | 3,581 | 3,059,712 | 1,332 | 0.16 |
| English | 2,326 | 1,703,936 | 641 | 1.27 |
| Russian | 2,222 | 2,228,224 | 814 | 0.11 |
| Urdu | 2,091 | 1,945,600 | 744 | 0.74 |
| Japanese | 179 | 241,664 | 90 | 0.06 |
| Chinese | 680 | 610,304 | 119 | 0.15 |

The same Swift build indexed the largest prepared Samt edition by passage
count, Musannaf Ibn Abi Shaybah. Its 40,757 passages took 7.86 s and produced a
20,074,496-byte database, within the 32 MiB per-index bound. A real Arabic query
returned the 25-result limit. This desktop run measures offline index creation
from the published artifact and excludes device installation.

## Real Bukhari replay

Use the existing private pinned Sunnah.now v0.1.1 artifact bundle and its
local registry recipe. The registry for the focused tests uses API port 18754
and artifact port 18755. Verify the registry's active Arabic and English
selection before the device lease. The tests require 7,277 Arabic and 7,276
English passages. Register only the archived HAD-17 reviewed legacy reference
1 for the local exact-link check. Reference 6857 is a real missing-English case
in volume 92 and stays a canonical-only target in this fixture.

Run `HadithlyTests/LayeredSearchTests` under `LA2Verification` with
`TEST_RUNNER_HAD64_REAL_BUKHARI=1`. For the rendered check also set
`TEST_RUNNER_HAD45_CONTENT_PILOT=1` and select
`DevelopmentContentUITests/testPinnedBukhariSearchOpensTheExactDownloadedPassage`.
Use an isolated checkout, the pinned iPhone 18 Pro simulator, and the shared
device lease. Use loopback fixture configuration and a placeholder Clerk key.

Use the matching Android Debug loopback configuration and forward both
fixture ports on the designated emulator.

```sh
python3 scripts/run-android-ui-tests.py --serial emulator-5554 \
  --class com.hadithly.app.LayeredSearchAcceptanceTest \
  --class 'com.hadithly.app.DevelopmentContentJourneyTest#pinnedBukhariSearchOpensTheExactDownloadedPassage'
```

| Real Bukhari replay | Index build and first query | Index bytes | Warm query p50 / p95 | Cold Reader data open | 100 offline page reads p50 / p95 |
| --- | ---: | ---: | ---: | ---: | ---: |
| iPhone 18 Pro simulator, iOS 27.0 | 4.99 s | 11,411,456 | 9.99 / 13.35 ms | 1.87 s | 0.31 / 0.54 ms |
| Pixel 7 emulator, Android 16 on Linux | 8.05 s | 11,436,032 | 13.95 / 18.24 ms | 7.04 s | 0.48 / 0.56 ms |
| Android 16 emulator on Mac | 4.58 s | 11,436,032 | 8.97 / 11.69 ms | 4.94 s | 0.45 / 0.65 ms |

Both Readers opened real reference 6857 in volume 92. Its English
translation is missing in the published edition. The English authorization
denial removed its index and rejected the old English hit. The installed
Arabic edition still returned 6857. The rendered Android journey also
reopened reviewed reference 1 from its link, guest Saved, and Today’s
Continue after a process restart in airplane mode. Contents opened the
installed second volume offline at reference 8.

Keep source data and receipts in the private artifact directory. Record
index build plus first query, warm query percentiles, index bytes, cold
Reader data open and 100 offline page reads. The Reader timings exclude
rendering and gestures. Hosted acceptance remains with HAD-66 and HAD-63.
