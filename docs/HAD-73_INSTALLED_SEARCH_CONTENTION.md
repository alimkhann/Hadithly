# HAD-73 installed search during Reader access

Cold installed search formerly held the Android authorization write mutex or
the iOS installation actor through SQLite construction. Concurrent Reader
work that needed the same installation state could wait for the entire
40,757-passage index.

Both clients keep one installed search builder at a time. The build reads
and verifies local immutable shards in a temporary SQLite database apart
from the authorization record. On completion it takes the current exact
selection again before moving the database into the cache. A warm query
continues to use the committed index. The cache retains the already-built
index for the selected edition when it needs to build the other language.

## Real Samt withdrawal

The test opens exact Ibn Abi Shaybah volume 2, starts the first installed
Arabic search, and waits for the temporary database. It reads another page,
refreshes the existing grant, and withdraws it while the builder is still
active. It asserts that the canceled search returns no results or database,
that subsequent Reader access is denied, and that staging is removed.

| Native data path | Android control → candidate, ms | iPhone control → candidate, ms |
| --- | ---: | ---: |
| Same-volume Android page or uncached next-volume iPhone page | 1.36 → 1.00 | 7,006 → 26.08 |
| Authorization refresh | 11,080 → 11.62 | 6,984 → 1.44 |
| Withdrawal itself | 6.28 → 8.84 | 1.09 → 0.71 |

The controls reached withdrawal only after the index finished. The iPhone
control returned a search result first and failed the regression. The
candidate reached withdrawal during indexing and returned from the aborted
search after 49.65 ms on Android and 96.10 ms on iPhone. These are single
native data-path replays after installation. They exclude rendering,
animation and full index construction. See the [four-edition Reader
receipt](HAD-73_READER_PERFORMANCE.md) and [installed search
receipt](HAD-64_INSTALLED_SEARCH.md) for complete index build samples.

A later Android replay against main's verified download progress and
printed-reference changes also opened an uncached next volume during
the build in 28.33 ms. The same run refreshed the grant in 22.32 ms and
withdrew it in 5.15 ms. Both page reads and the refresh finished while
the build was still active.

One release-derived Android emulator replay read the current page in
0.76 ms and an uncached volume in 14.20 ms, refreshed the grant in 4.91 ms,
and applied withdrawal in 2.12 ms. The build was still active after the
page and refresh and published no index after denial. The 128 ms search
duration includes cancellation on withdrawal.

## Bilingual withdrawal and cache reuse

Both clients open Bukhari 6857 from the installed index and verify that a
search for `intentions` finds an English match. The replay verifies that a
previous-format Arabic index rebuilds and still resolves the exact printed
reference. It then fills the derived cache near its 96 MiB limit with an
unrelated collection entry and removes the English index to force a rebuild.
The selected Arabic index survives eviction. An Android control with only
the cache-recency update removed failed that assertion. The same pinned
fixture passed with the update restored.
While the English rebuild runs, it records the translation denial even
when replacing the installed receipt fails. The in-flight query cannot
return an English hit or publish that index. A subsequent Arabic result
still leads to exact Bukhari 6857.

## Replay

On the prepared private registry, serve the verified Arabic Samt edition
on port 18762 and pinned Bukhari Arabic and English on port 18754 or 18756.
Keep the prepared corpus files and credentials in owner-controlled storage.

For the Samt iOS pass set `TEST_RUNNER_HAD73_MULTI_EDITION=1` and use
`HadithlyTests/LayeredSearchTests/testPinnedSamtColdIndexLeavesReaderAndAccessResponsive`.
Use the Bukhari fixture and test in the
[real Bukhari replay](HAD-64_INSTALLED_SEARCH.md#real-bukhari-replay) for
independent translation withdrawal.

On the guarded Android emulator, use the corresponding local registry
as `CONVEX_URL`, forward its loopback ports, and run the test.

```sh
python3 scripts/run-android-ui-tests.py --serial emulator-5554 \
  --class 'com.hadithly.app.LayeredSearchAcceptanceTest#pinnedSamtColdIndexLeavesReaderAndAccessResponsive'
```

Collect the `HAD73_SEARCH` lines. The regression requires that the Reader
page and authorization refresh complete while the index is still building.
It compares the ordering of events and avoids a fixed simulator latency
threshold.
