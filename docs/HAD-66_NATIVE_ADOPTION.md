# HAD-66 / 5D.3 native schema 3 adoption

The iOS and Android Library, Reader, Contents, and Offline Storage use the layered corpus through their existing entry points. Development builds use the local Convex API and its paired artifact port. The initial native transport selects public grants. The owner-private Fawaz build keeps its separate catalog, container, and import flow.

## Reproduce with synthetic content

Start the same 7,277-passage synthetic corpus in an anonymous local Convex project. Use Node 22, Python 3.12, and the repository lockfile. The fixture starts with 16 inaccessible catalog rows followed by the visible corpus. It serves independent English and Russian editions, a reviewed legacy link to volume 2, sparse translations, and unnumbered and repeated printed labels.

```sh
npm ci --prefix backend
node scripts/verify-layered-content-local.mjs --serve-native --output "$PRIVATE_NATIVE_RECEIPT"
```

Keep the connection receipt outside all Git worktrees. Point the native Debug fixture at the local API and forward the paired artifact port separately if using the Mac over SSH. Use the guarded device workflow, placeholder configuration with a syntactically valid synthetic Clerk key, and a task-specific checkout. The Android data-path suite uses `HAD66_NATIVE_TEST_URL`. The iOS suite reads the fixture URL from the test environment or the built app configuration and uses the dedicated forwarded port 18740. The iOS UI test uses `HAD66_NATIVE_UI=1`.

Run the Android Reader and direct Offline Storage journeys on the designated emulator. The latter verifies Settings-first discovery and installing a second language on the same Arabic manifest.

```sh
python3 scripts/run-android-ui-tests.py --serial emulator-5554 \
  --class com.hadithly.app.DevelopmentContentJourneyTest#layeredLibraryOpensReaderAndReviewedReference \
  --class com.hadithly.app.DevelopmentContentJourneyTest#layeredOfflineStorageOpensDirectlyAndInstallsSelectedLanguages
```

Use a fresh fixture with `--serve-native --native-paged-catalog` and run the direct Offline Storage case alone to verify scrolling to a collection beyond the first visible page. That fixture adds a full page of small synthetic collections ahead of the large one. To verify recovery, use a loopback test proxy that returns one HTTP 503 for `listLayeredCatalog` after `sample-corpus-15`, then forwards the retry. The corpus should appear and both language installs should finish.

Run the existing backend verification without `--serve-native` for server-side grant, rollback, withdrawal, schema 2, and account isolation controls. An authorized machine can add `--private-samt` with a locally generated structure projection. That replay verifies that Samt cannot obtain a delivery grant. It never transfers the private source to a native UI test or GitHub.

Re-stage an older isolated Arabic release before using online Contents. Staging derives counts and first-passage locations from verified rows. Installing Arabic derives the same summaries from the installed files for offline Contents.

The manifest readers accept the optional Arabic `passageOrder: "source"` declaration. They use the exact shard and index order and open each Contents heading at its first passage in that order.

## Focused measurements

The data-path runs used the isolated 7,277-passage Convex fixture. The iOS tests ran on the iPhone 18 Pro simulator on iOS 27.0 at `49c118bb`. The Android data-path suite ran in the JVM on Linux at `c8caabad`. These timings exclude on-screen rendering and animation.

| Check | iOS | Android |
| --- | ---: | ---: |
| Cold Reader data open | 284 ms | 272 ms |
| Offline first-page read | 12 ms | 5 ms |
| Ten offline page reads, p50 / p95 | <1 ms / <1 ms | <1 ms / 1 ms |
| English install | 8,155,921 bytes in 66 requests | 8,155,921 bytes in 66 requests |
| Russian with Arabic installed | 217,809 bytes in 32 requests | 217,809 bytes in 32 requests |
| Retained files after both locales | 8,393,570 bytes | 8,393,564 bytes |

The local backend replay transferred 8,155,921 bytes in 66 English artifact requests and 217,809 bytes in 32 Russian artifact requests after English. A selected-manifest transaction read eight Convex documents. The volume 2 Contents summary used one query, returned 216 bytes of JSON and fetched zero passage packs.

The rendered Android Settings journey on the paged fixture transferred 7,414,446 Arabic bytes in 34 artifact requests and 741,475 English bytes in 32 requests. Adding Russian transferred 217,809 bytes in 32 requests and issued zero additional Arabic artifact requests.

All six focused iOS tests passed, including the rendered Contents jump into volume 2 and the manual return to volume 1. The rendered Reader opened in 1,679 ms. Ten rendered page turns measured 1,669 ms p50 and 1,706 ms p95. Seventy-two app-process samples peaked at 599,648 KiB RSS.

The Android 16 Pixel 7 emulator on Linux rendered the first passage in 1,000 ms. Ten rendered page turns measured 314 ms p50 and 684 ms p95. Seven app-process samples peaked at 330,788 KiB PSS and 446,808 KiB RSS. The rendered timings on both platforms include the injected gesture and test wait. The Android app also reopened the reviewed volume 2 passage through Saved and Continue after a process restart in airplane mode with the fixture forwards removed.

## 5D.4 acceptance

1. Pin each candidate edition, revision, publisher attribution, expected boundary passages, and authorized translation coverage. Record the exact display, offline, audience, and redistribution rights before enabling delivery.
2. Re-run the signed-out and signed-in native journeys on eligible devices with matched cold Reader open, ten and 100 page turns, a cross-volume jump, and an interrupted selected-language install. Record transfer and grant reads, page latency, process memory, and retained storage. Exercise independent expiry and withdrawal on the exact installed version and reopen the old authorized version using rollback.
3. Use the legacy links, Saved, and Continue controls alongside schema 2 HadeethEnc. A locale update should transfer only its new objects. A correction or withdrawal must preserve access only to authorized editions, and it must never guess an alias from a printed number.
4. Keep the private Samt and Fawaz evidence on owner-controlled storage. Hosted Convex, R2 delivery, publisher activation, and store release require separate acceptance.
5. Run the required exact-head PR quality status only after the designated Mac is available and the device lock can be obtained within its disk guard. Record the focused iOS simulator test count, the cold Reader time, ten rendered page turns, and app memory with the Android receipt before promoting this slice.
