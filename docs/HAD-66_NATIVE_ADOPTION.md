# HAD-66 / 5D.3 native schema 3 adoption

The iOS and Android Library, Reader, Contents, and Offline Storage use the layered corpus through their existing entry points. Development builds use the local Convex API and its paired artifact port. The initial native transport selects public grants. The owner-private Fawaz build keeps its separate catalog, container, and import flow.

## Reproduce with synthetic content

Start the same 7,277-passage synthetic corpus in an anonymous local Convex project. Use Node 22, Python 3.12, and the repository lockfile. The fixture starts with 16 inaccessible catalog rows followed by the visible corpus. It serves independent English and Russian editions, a reviewed legacy link to volume 2, sparse translations, and unnumbered and repeated printed labels.

```sh
npm ci --prefix backend
node scripts/verify-layered-content-local.mjs --serve-native --output "$PRIVATE_NATIVE_RECEIPT"
```

Keep the connection receipt outside all Git worktrees. Point the native Debug fixture at the local API and forward the paired artifact port separately if using the Mac over SSH. Use the guarded device workflow, placeholder configuration with a syntactically valid synthetic Clerk key, and a task-specific checkout. The Android native data-path test uses `HAD66_NATIVE_TEST_URL`. The iOS test reads the fixture URL from the test environment or the built app configuration and uses the dedicated forwarded port 18740. The iOS UI test uses `HAD66_NATIVE_UI=1`. Use the existing Android instrumentation runner and its explicit emulator serial.

Run the existing backend verification without `--serve-native` for server-side grant, rollback, withdrawal, schema 2, and account isolation controls. An authorized machine can add `--private-samt` with a locally generated structure projection. That replay verifies that Samt cannot obtain a delivery grant. It never transfers the private source to a native UI test or GitHub.

Re-stage an older isolated Arabic release before using online Contents. Staging derives counts and first-passage locations from verified rows. Installing Arabic derives the same summaries from the installed files for offline Contents.

## Focused measurements

The first native data-path runs used the same isolated Convex fixture. The iOS test ran in the iPhone 18 Pro simulator. The Android test ran in the JVM on the Mac. These data-path timings predate the compact Contents summaries and exclude on-screen rendering and animation.

| Check | iOS | Android |
| --- | ---: | ---: |
| Cold Reader data open | 317 ms | 317 ms |
| Offline first-page read | 22 ms | 5 ms |
| Ten offline page reads, p50 / p95 | <1 ms / <1 ms | <1 ms / 1 ms |
| English install | 8,155,921 bytes in 66 requests | 8,155,921 bytes in 66 requests |
| Russian with Arabic installed | 217,809 bytes in 32 requests | 217,809 bytes in 32 requests |
| Retained files after both locales | 8,392,085 bytes | 8,392,079 bytes |

The current local backend replay transferred 8,155,921 bytes in 66 English artifact requests and 217,809 bytes in 32 Russian artifact requests after English. A selected-manifest transaction read eight Convex documents. The volume 2 Contents summary used one query, returned 216 bytes of JSON and fetched zero passage packs. The earlier iOS Library-to-first-Arabic interaction measured 2,469 ms once. Rendered page-turn and process-memory measurements remain pending.

## 5D.4 acceptance

1. Pin each candidate edition, revision, publisher attribution, expected boundary passages, and authorized translation coverage. Record the exact display, offline, audience, and redistribution rights before enabling delivery.
2. Re-run the signed-out and signed-in native journeys on eligible devices with matched cold Reader open, ten and 100 page turns, a cross-volume jump, and an interrupted selected-language install. Record transfer and grant reads, page latency, process memory, and retained storage. Exercise independent expiry and withdrawal on the exact installed version and reopen the old authorized version using rollback.
3. Use the legacy links, Saved, and Continue controls alongside schema 2 HadeethEnc. A locale update should transfer only its new objects. A correction or withdrawal must preserve access only to authorized editions, and it must never guess an alias from a printed number.
4. Keep the private Samt and Fawaz evidence on owner-controlled storage. Hosted Convex, R2 delivery, publisher activation, and store release require separate acceptance.
