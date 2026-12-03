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

SQLite limits an index to 32 MiB. The cache evicts older indexes above 96 MiB.
Publishing an install, rolling back, removing it, or recording a denied
grant prunes superseded indexes. Search uses the existing authorization
record and exact Arabic dependency. A retained eligible rollback can rebuild
its index. Neither queries nor indexes include private Saved or reading
activity.

## Coverage and cost

Online schema 3 Readers use the same installed index when they have the
edition. Without an install, Search prompts for a download. Legacy Sunnah.now
continues to use the existing cached English query. Installed schema 3 search
adds zero Convex calls and zero CDN bytes to a search on a warm or cold index.

The Mac authoring comparison used six pinned HadeethEnc editions spanning
11,079 rows. Portable contentless FTS4 sidecars totalled 8,921,088 bytes and
matched on repeat. A one-time transfer of all six sidecars would add that
amount of delivery before any queries. Serving only selected locales or
volume shards can reduce transfer, with request and index-coverage overhead.
Hosted sidecar costs and usefulness still require an actual user-journey
measurement. Neither hosted sidecars nor another service are required by the
installed search implementation. [Authoring comparison](https://github.com/alimkhann/Hadithly/pull/74)

## Real Bukhari replay

Use the existing private pinned Sunnah.now v0.1.1 artifact bundle and its
local registry recipe. The registry for the focused tests uses API port 18754
and artifact port 18755. Verify the registry's active Arabic and English
selection before the device lease. The tests require 7,277 Arabic and 7,276
English passages. Reference 6857 is a real missing-English case in volume 92.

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

Keep source data and receipts in the private artifact directory. Record
index build plus first query, warm query percentiles, index bytes, cold
Reader data open and 100 offline page reads. The Reader timings exclude
rendering and gestures. Hosted acceptance remains with HAD-66 and HAD-63.
