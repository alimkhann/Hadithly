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

## Verified installation footprint

Add `--verify-installation` to the artifact comparison to read the full set of
Arabic pack, index and outline files and verify each raw SHA-256 and byte count.
The tool counts each digest once, as the native object stores do. These are
the immutable object bytes for a fresh Arabic-only install. The manifest,
install metadata, filesystem allocation and optional search index contribute
additional device storage.

| Edition | Passages | Immutable objects | Logical object bytes |
| --- | ---: | ---: | ---: |
| Fawaz Arabic Nawawi | 42 | 3 | 63,073 |
| HadeethEnc Arabic | 3,581 | 23 | 21,886,923 |
| Sunnah.now Bukhari v0.1.1 | 7,277 | 291 | 11,289,180 |
| Fawaz Arabic Bukhari | 7,580 | 31 | 12,313,918 |
| Samt Ibn Abi Shaybah | 40,757 | 200 | 26,749,949 |

Use the same pinned manifest hashes when comparing installation reads or
storage. The smallest and largest editions both have an opening outline
budget of one object. The full immutable byte set defines the ceiling for a
fresh verified Arabic install's retained content objects.

## Small and large native editions

The Android 16 x86-64 emulator used an isolated Linux loopback registry.
It registered the previously approved owner-local manifests for four editions
and matched their Arabic artifact receipts to the prepared copies. Five fresh
Reader sessions per edition opened the exact first source passage, then
repeated the page in the same session. A separate fresh install was reopened
with the artifact endpoint unavailable. The offline turn sample includes
42 consecutive pages for Fawaz and 100 for each larger edition. Search timing
starts before the first installed Arabic query and includes building its index.

| Edition | Cold open before → after, median ms | Warm after, median ms | Offline open before → after, ms | Offline turn p95 after, ms | Index build and first query after |
| --- | ---: | ---: | ---: | ---: | ---: |
| Fawaz Arabic Nawawi | 212 → 154 | 1.89 | 11.6 → 14.5 | 1.98 | 96 ms |
| Sunnah.now Bukhari | 6,641 → 142 | 0.90 | 124.1 → 3.8 | 0.96 | 4.35 s |
| HadeethEnc Arabic | 196 → 144 | 0.99 | 41.0 → 37.2 | 1.12 | 2.42 s |
| Samt Ibn Abi Shaybah | 1,671 → 126 | 0.56 | 130.6 → 34.7 | 0.71 | 10.83 s |

The control used `2a699b51`. The candidate includes the lazy outline and
paired remote shard changes. This exercise uses local Linux transport and is
separate from the native replay against the Mac loopback registry. The
installed object directory retained 63,223, 11,708,393, 21,940,112 and
27,516,053 bytes, respectively. This measured directory includes verified
local heading summaries. The Arabic-only search index measured 86,016 bytes
for Fawaz and 20,103,168 bytes for Samt, within the existing 32 MiB budget.

The iPhone 18 Pro simulator repeated the four-edition workload against the
same Linux registry over SSH. This replay used the lazy outline Reader. Its
installed object directory sizes matched Android for all four editions.

| Edition | Cold open median, ms | Warm median, ms | Offline open, ms | Offline turn p95, ms | Index build and first query |
| --- | ---: | ---: | ---: | ---: | ---: |
| Fawaz Arabic Nawawi | 131 | 0.39 | 2.8 | 0.71 | 36 ms |
| Sunnah.now Bukhari | 117 | 0.50 | 2.3 | 0.54 | 3.13 s |
| HadeethEnc Arabic | 409 | 1.05 | 19.2 | 0.48 | 1.13 s |
| Samt Ibn Abi Shaybah | 213 | 0.34 | 28.3 | 0.24 | 7.20 s |

The iPhone Samt index used 20,074,496 bytes. The four-edition native test host
peaked at 398,848 KiB across 114 RSS samples. The Android instrumentation
process measured 248,979 to 261,340 KiB PSS immediately before the installs
and 250,473 to 257,044 KiB after the install, offline-read and search checks.
These process samples include their harnesses. The separate rendered Reader
sample below describes the UI path.

## Paired remote Arabic shard reads

A cold remote Arabic shard already has separately verified index and pack
receipts. Fetch the pair concurrently and recheck access before caching the
joined result. A retained install continues to use its existing disk path.
Translation reads still validate their alignment against the Arabic index.
The artifact request count and checksum work for each remote shard stay the
same. The change overlaps the two reads.

The matched real Bukhari data journey produced the following medians in
milliseconds. Android used ten control trials and five trials on the reviewed
candidate. iOS used five trials on each build. Both registry and OS caches
were warm. The first candidate trial on iOS took 202 ms, with a 30–51 ms range
across the remaining cold Reader trials. Warm iOS reads rounded below 1 ms.

| Data journey | Android control | Android paired | iOS control | iOS paired |
| --- | ---: | ---: | ---: | ---: |
| Cold Reader open | 181 | 159 | 65 | 43 |
| Same-session warm read | 2.51 | 2.08 | <1 | <1 |
| Exact Contents jump | 244 | 186 | 103 | 64 |

Both clients opened exact Bukhari 1 and 8 and passed the partial-install
assertion. The iPhone replay also opened exact Bukhari 6857 from installed
search and rejected the withdrawn English layer while retaining Arabic access.
Its 100 installed page reads measured 0.32/0.46 ms p50/p95. These are local
data-path timings on a small sample of simulator runs.

## Paired installation reads

Both installers verify the same index and pack concurrently within one shard.
They finish and validate that pair before advancing to another shard. Successful-install HTTP
request counts, digest checks, verified bytes, and the authorization checks
before committing the receipt follow the existing installation contract.

| Arabic edition | Android serial → paired, s | iPhone serial → paired, s | Retained object bytes |
| --- | ---: | ---: | ---: |
| Fawaz Arabic Nawawi | 0.29 → 0.22 | 0.17 → 0.15 | 63,223 |
| Sunnah.now Bukhari | 23.78 → 16.68 | 15.86 → 12.13 | 11,708,393 |
| HadeethEnc Arabic | 2.64 → 1.94 | 4.22 → 3.66 | 21,940,112 |
| Samt Ibn Abi Shaybah | 16.19 → 10.01 | 17.08 → 12.85 | 27,516,053 |

These are individual fresh installs on the same local registry. Both iPhone
builds used Xcode 27.2 and the same iOS 27.0 simulator. The Android control
and candidate also used the same toolchain. The fault replay finishes and verifies
a translation pack, interrupts its index, and checks that the existing
authorized English installation still opens. The retry reuses the verified
pack, making 31 requests where the first complete translation install takes 32.

### Reproduce the four-edition regression

Use a private loopback registry on port 18762 serving the approved Arabic
manifests from the four-edition table. Load only the verified prepared
artifact sets and retain the manifest hashes with the replay. The native
fixtures assert each edition's count and exact first passage, one initial
outline title, offline page identity and page turns with the network
unavailable, the retained object ceilings above, and a 32 MiB ceiling for
each installed Arabic search index.

For iOS set `TEST_RUNNER_HAD73_MULTI_EDITION=1` on the simulator
`LA2Verification` run and select
`HadithlyTests/LayeredContentTests/testMeasureRepresentativeArabicReaderEditions`.
On the guarded Android emulator, build with
`CONVEX_URL=http://127.0.0.1:18762`, forward the isolated registry's loopback
ports, and run this test.

```sh
python3 scripts/run-android-ui-tests.py --serial emulator-5554 \
  --class 'com.hadithly.app.LayeredSearchAcceptanceTest#measureRepresentativeArabicReaderEditions'
```

Collect the `HAD73_CORPORA` lines. The latency distributions remain
observations for this device and transport. The outline, storage, exact
identity and offline criteria are independent of simulator load.

## Rendered simulator observations

The Android emulator opened the installed Bukhari Reader in 2,406 ms on the
baseline and 971 ms on the lazy outline candidate in one exploratory run per
build. Both rendered the selected Bukhari 1. The observed time includes the
native harness waiting for the page. The same builds completed ten rendered
swipes from exact Bukhari 6857 through 6867. Median time was 333 ms and 332 ms,
respectively. The longest observed turns were 635 ms and 768 ms. The
60 Hz SwiftShader emulator missed 31 of 33 and 30 of 31 sampled frame
deadlines. App PSS before and after the ten turns was 322,188 and 320,161 KiB
on the baseline, and 337,926 and 320,658 KiB on the candidate.

The iPhone 18 Pro simulator passed the rendered installed search landing at
exact Bukhari 6857. A process sampler collected 91 late-run RSS observations
and recorded a maximum of 545,088 KiB. Matched release-device traces are
still required for a frame-time or process-memory budget.

## Remaining acceptance

Release-device frame timing and memory, physical-device timings, current
hosted Convex reads and delivery bytes, and rendered replay for the small
Fawaz and large Samt editions remain open. The [HAD-10 receipt](HAD-10_READER_COST_BASELINE.md)
describes the legacy database and relay traffic. The [HAD-64 receipt](HAD-64_INSTALLED_SEARCH.md)
records index build time, storage and search latency. Neither receipt meters
the new Reader path on the hosted deployment.
