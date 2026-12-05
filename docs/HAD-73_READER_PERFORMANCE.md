# HAD-73 Reader performance

## Opening outline

The schema 3 manifest already gives Reader the ordered volume IDs and exact
passage counts. Previously, opening a collection loaded the first outline
shard of every volume serially to get its source title. The Reader now loads
that shard for the opening volume. Contents resolves the titles of visible
volumes and loads the exact heading destinations when a volume expands. A
volume ID provides the label while its source title loads. The existing
neighbor prefetch can supply a verified title without another request.

The rows below use the existing prepared Arabic artifacts. The comparison
verifies the byte count and SHA-256 of each first outline shard before reading
its volume heading. The byte counts cover outline bodies only. The baseline
counts the initial outline step and excludes a possible refetch if the opening
volume's headings were evicted before the first page.

| Edition | Passages | Volumes | Serial requests | Serial body bytes | Lazy requests | Lazy default-open body bytes | Compact summary bytes |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Sunnah.now Bukhari v0.1.1 | 7,277 | 97 | 97 | 641,883 | 1 | 715 | 5,039 |
| Samt Ibn Abi Shaybah | 40,757 | 20 | 20 | 876,474 | 1 | 45,370 | 1,285 |
| Fawaz Arabic Bukhari | 7,580 | 1 | 1 | 6,559 | 1 | 6,559 | 64 |
| Fawaz Arabic Nawawi | 42 | 1 | 1 | 171 | 1 | 171 | 62 |
| HadeethEnc Arabic | 3,581 | 1 | 1 | 33,609 | 1 | 33,609 | 66 |

Four-way parallel loading would reduce the maximum serial dependency chain
to 25 waves for Bukhari and five for Samt. It would still issue all of the
requests and transfer every first outline body. The compact summary column
is the measured size of rendering just the volume ID, source title and count
as JSON. A summary could make Contents labels immediate and reduce late title
requests. It would require an authorized delivery and compatibility decision.
Reader still uses the selected volume's source outline for chapter text and
heading destinations, so substituting the compact summary for that fetch
would require a separate measurement.

Repeat the artifact comparison with the existing prepared manifests identified
by the original inventories. Keep the files and raw reports on owner-controlled
storage.

```sh
python3 scripts/content/measure_layered_outline.py \
  "Bukhari=$BUKHARI_ARABIC_MANIFEST" "Samt=$SAMT_ARABIC_MANIFEST" \
  "Fawaz=$FAWAZ_ARABIC_MANIFEST" "HadeethEnc=$HADEETHENC_ARABIC_MANIFEST"
```

## Native benchmark and regression

Use the real Bukhari registry documented in [HAD-64](HAD-64_INSTALLED_SEARCH.md#real-bukhari-replay).
Run both clients against the verified 7,277-passage Arabic edition. Each trial
creates a new Reader session with empty client caches and reuses it for the
warm read. The first passage is Bukhari 1. The Contents jump expands volume 2
and follows its heading to the exact Bukhari 8. The timing begins after manifest
selection and ends at the native data model. It excludes rendering, animation,
prefetch from the UI, and harness polling. The regression also checks that the
default volume can open when only its own verified objects are available.
The opening outline budget is one outline object regardless of volume count.

On iOS use the retained iPhone 18 Pro simulator and the `LA2Verification`
scheme with `TEST_RUNNER_HAD73_REAL_BUKHARI=1`. Select
`HadithlyTests/LayeredContentTests/testPinnedBukhariReaderOpenAndDeferredContents`.
On Android use the matching guarded emulator:

```sh
python3 scripts/run-android-ui-tests.py --serial emulator-5554 \
  --class 'com.hadithly.app.LayeredSearchAcceptanceTest#pinnedBukhariReaderOpenAndDeferredContents'
```

Collect the `HAD73_OUTLINE` lines from the native test logs. Five trials give
a median and an observed range. Use a larger release-like sample on fixed
devices for a p95 latency budget.

Five paired trials on the Android 16 x86-64 emulator compared main
`2a699b51` with the lazy outline candidate using the same Mac loopback
registry through SSH. The registry stayed warm. Each app trial started
with a new Reader session. The device and operating-system caches stayed warm.

| Android data journey | Baseline median (range) | Candidate median (range) |
| --- | ---: | ---: |
| Cold Reader open | 6,499 ms (6,354–6,755) | 214 ms (158–235) |
| Same-session warm open | 1.26 ms (0.59–1.57) | 2.47 ms (2.36–2.64) |
| Exact Contents jump | 248 ms (195–283) | 242 ms (227–261) |

The iPhone 18 Pro simulator on iOS 27.0 used the same five-trial journey after
restoring the pinned Sentry framework in the verification build cache.

| iOS data journey | Baseline median (range) | Candidate median (range) |
| --- | ---: | ---: |
| Cold Reader open | 2,408 ms (2,188–3,748) | 65 ms (58–84) |
| Same-session warm open | <1 ms | <1 ms |
| Exact Contents jump | 137 ms (87–208) | 103 ms (57–106) |

The iOS cold data path was about 37× faster. The Android cold data path was
about 30× faster in the first candidate replay. The
reviewed candidate rerun measured 224 ms cold, 1.55 ms warm, and 244 ms for
the Contents jump. A separate installed search and withdrawal replay passed
the exact jump to volume 92. Its 100 offline reads measured 0.48/0.54 ms
p50/p95 on the reviewed candidate and 0.49/0.55 ms on main. The sample is too
small to set a release latency budget.

Local Convex completion logs recorded 30 artifact HTTP responses across the
reviewed candidate's five timed trials. Artifact authorization ran 30 times
with 24 query-cache hits. It read 24 documents and 243,534 database I/O bytes.
The HTTP handlers read 519,325 stored artifact bytes. This covers the opening
volume and the exact Contents jump. It excludes the three artifact reads for
the separate partial-install assertion.

The retained old-path replay log starts during the first trial. It records
486 artifact responses and 7,062,486 database I/O bytes in authorization.
These are lower bounds for the same five-trial workload. Convex local reports zero metered network egress
in both captures. The storage and database counters are local execution
measurements. CDN transfer and hosted billing need a separate matched run.
[Convex usage fields](https://docs.convex.dev/platform-apis/track-usage)

## Adjacent-volume lookahead

The Reader warms the exact previous or next layered volume edge once the
reader is within two pages. It skips edges already in the prepared page
cache. On iPhone and Android, cached sequential turns from Bukhari 1 through
7 warmed the exact next page. The tests followed the prepared pages through
Bukhari 7 → 8 → 7.

Against the real Bukhari loopback fixture, the Android probe created a fresh
Reader at volume 1 and another at volume 92. The logged window ends 1.5 s
after each exact first passage appears. This exploratory comparison covers
one opening per volume and build.

| Two cold opens and lookahead | Eager adjacent warming | Boundary warming |
| --- | ---: | ---: |
| Artifact HTTP requests | 21 | 13 |
| Stored artifact bytes read | 654,639 | 332,503 |
| Artifact-authorization DB documents read | 88 | 64 |
| Artifact-authorization DB I/O bytes | 903,387 | 659,853 |

The transport and database figures come from local completion logs.
The two-opening sample supports the request and byte comparison. Foreground
latency needs a larger matched sample. Reproduce the exact edge
check with Android's `DevelopmentContentJourneyTest.pinnedBukhariPrefetchWarmsExactEdges`
or iOS's `LayeredContentTests.testPinnedBukhariWarmsOnlyTheAdjacentEdge`.
The iOS test uses `TEST_RUNNER_HAD73_REAL_BUKHARI=1`, or additionally
`TEST_RUNNER_HAD73_MULTI_EDITION=1` for the owner-local port 18762 registry.

## Small and large rendered Android editions

The Android 16 emulator opened Fawaz Arabic Nawawi and Samt Ibn Abi Shaybah
from Library on the approved local registry. The probe checks displayed
Arabic against distinct excerpts from the first 11 verified source passages.
It times the collection tap through visible text and ten actual horizontal
swipes with Slide selected. Time includes animation, Compose test synchronization and polling.
PSS samples include the instrumentation process.

| Edition | Tap to visible Arabic, ms | Ten turns p50/p95, ms | Before/after PSS, KiB |
| --- | ---: | ---: | ---: |
| Fawaz Arabic Nawawi | 733 | 366 / 741 | 329,167 / 309,280 |
| Samt Ibn Abi Shaybah | 583 | 251 / 445 | 312,646 / 316,917 |

These are single runs on one emulator. With the port 18762 real-edition
registry, run `DevelopmentContentJourneyTest#rendersPreparedFawazEdition`
and `DevelopmentContentJourneyTest#rendersPreparedSamtEdition`. Collect
`HAD73_RENDER` logs. Warmed registry data, the render test process and the
device's graphics implementation affect the timing.

### Frame timing with data already loaded

The Android frame probe performs three vertical drags on an existing
synthetic fixture with a preloaded long Arabic passage. It made one page
request for the original load and none during the drags. On the 60 Hz
SwiftShader emulator, 49 of 98 frames reached or exceeded their measured
frame-duration budgets. Measured durations were 66 ms at the median and
150 ms at p95. This isolates loaded rendering on the emulator.

The original probe read the asynchronously saved scroll position too early.
Both screenshots showed that the page had scrolled, while the probe
reported zero movement. The fixed probe waits for the saved position
after frame recording ends. It still requires movement over 100 pixels,
the same page, and a single load.

Run `ReaderScrollingPerformanceTest#loadedProductionReaderScrollingPerformance`
on the guarded Android emulator. Pull
`/data/local/tmp/reader-scroll-metrics.json` and pass it to
`python3 scripts/check-reader-scroll-metrics.py --android-json`.

Repeating the same test APK three times per graphics backend on the same
API 36 Pixel 7 AVD produced these distributions. The app and test APKs,
display size and density, gestures, and data fixture matched. The guest
reported the RTX 3060 as its renderer in host graphics mode.

| Android emulator renderer | Median of run medians | Median of run p95 | Frames at or over deadline |
| --- | ---: | ---: | ---: |
| SwiftShader software | 50 ms | 186 ms | 113 / 219 |
| Host RTX 3060 | 27 ms | 66 ms | 55 / 389 |

The first host run still had a 222 ms p95. All six runs passed movement
and page assertions, recorded one data request, and reported zero lost
frame reports. Renderer choice and run-to-run variability both affected
the result. These runs keep a physical-phone frame budget open.

### iPhone simulator text visibility

A December 5 replay on the retained iPhone 18 Pro and iOS 27.0 opened the
real Fawaz and Samt editions through Library. It used the combined paired
reads and bounded prefetch candidate on main `3eb5a205`. The driver checked
pinned Arabic fragments for every expected passage. Its timing starts with
the tap and ends when XCTest finds the expected Arabic text. Time spent
scrolling to expose the Next control was excluded from turn samples.

| Edition | Tap to first visible Arabic | Exact turns p50 / p95 |
| --- | ---: | ---: |
| Fawaz Arabic Nawawi | 2,130 ms | 2,278 / 2,374 ms over ten Next taps |
| Samt Ibn Abi Shaybah | 2,469 ms | Turn sample remains open |

Samt's normal-motion driver logged at least four 60-second idle waits around
its first three tap commands. That run was stopped after recording the wait
and the first visible passage. The Reduced Motion retry on a fresh isolated
simulator stopped at the Library selector before timing a passage. XCTest
overhead is included in the Fawaz values. The [data-path results](#native-benchmark-and-regression)
use separate clocks that stop when the Reader data is ready to present.

## Reader-adjacent database costs

The legacy launch replay read 836 documents and 1,262,170 database bytes for
Daily selection with an empty selection cache. Its existing fallback still
reads collections through `hadiths:listByCollection` to compute the
canonical pick. The same replay read 1,248,100 database bytes for a legacy
Reader volume. Schema 3 reduces the new Reader's artifact fan-out. The two
legacy paths retain their original cost and use separate inputs.

The signed-in compatibility Saved query read 77 documents and 50,878 database
bytes for 25 bookmarks. Study usage frequency and owner-scoped cache reuse
under HAD-10 before changing that access path. The probe used a locally
verified test account and exercised the query with and without its
credentials. [HAD-10 Reader cost baseline](HAD-10_READER_COST_BASELINE.md)

## Remaining acceptance

- Run the same pinned editions on release-like physical Android and iPhone
  builds with fixed text sizes and motion settings. Measure the foreground
  data path, time to visible text, actual frame deadlines and app-process
  memory. Include a long bilingual page, fast turns, Reduced Motion and
  cancellation. The simulator harness includes application overhead and
  cannot set a physical-device frame or memory ceiling.
  [HAD-12 native Reader traces](https://linear.app/hadithly/issue/HAD-12/measure-native-reader-scrolling-and-page-swipe-latency)
- Repeat the fixed cold/warm, prefetch, installation and withdrawal journeys
  against the approved Cloud Development and pre-release hosted artifacts
  with the Mac corpus lane. Match exact manifest digests and collect Convex
  database I/O, function/cache counts and R2 client transfer. The local
  receipts contain logical bytes and local database activity.
  [HAD-63 hosted delivery](https://linear.app/hadithly/issue/HAD-63/verify-hadeethenc-https-delivery-on-r2-with-measured-cost-and)
- Repeat Samt's iPhone simulator turn replay with a driver that can observe
  exact page content without repeated XCTest idle timeouts.
  The [HAD-64 search receipt](HAD-64_INSTALLED_SEARCH.md) records complete
  index build, storage and search latency.
