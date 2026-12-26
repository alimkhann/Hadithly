# Reader pagination work

November 28, 2026. A local Convex test used a warm 800-record volume, a
12-record adjacent volume, and page size 10. The sample includes long Arabic
records and an English translation. It opens hadith 25, requests the next ten pages,
then opens the adjacent volume. A separate request targets a missing hadith.
The provider fallback test starts with an incomplete volume and substitutes
local provider replies.

| Measurement | Before | After |
| --- | ---: | ---: |
| Reader actions for exact open and ten ordinal turns | 11 | 11 |
| Pagination passes for exact hadith 25 | 2 | 1 |
| Pagination passes for missing target | 2 | 1 |
| Pagination passes across ten ordinal requests | 10 | 10 |
| Cached records returned internally per first-volume request | 800 | 800 |
| Serialized bytes of those cached records per request | 1,114,289 | 1,114,289 |
| Serialized bytes of the exact page reply | 11,064 | 11,064 |
| Total serialized bytes of the next ten replies | 91,985 | 91,985 |

The local response digest matched across the full journey, including exact
landing, each ordinal page, the adjacent volume, and the missing-target
fallback. The SHA-256 digest was
`705ed204db564183f48e3ffbb5dc7d5376a51c567cfa9565b591feae413371f3`.
Page keys and content versions matched before and after within the
provider and cached paths. The fixture already produced different hashes
between the provider response and its later cached representation. Both
paths returned the same records, page number and pagination version.

[The reader page action](../backend/convex/actions/hadithData.ts) now computes
one layout for target lookup and response assembly. Both native clients keep
the same request and reply. Native exact landing, semantic Continue, and
cross-volume paging run through the checks in
[Reader entry verification](READER_ENTRY_VERIFICATION.md).

Backend type checking and all 594 backend tests passed.

### Native replay against local Convex

The apps used the normal Library and Reader screens with the seeded
800-record volume on a local Convex server. Both started a guest journey
in English with automatic translation off. Both opened hadith 25
through Contents and swiped ten times. The eleven rendered stops
matched on iPhone 18 Pro on iOS 27 and on the Android 16 emulator,
with both the old and new backend implementations. Each run rendered
Volume 1, pages 4 through 14, in order. The Android replay also passed
with the Reader's Next page accessibility action.

The deterministic table above counts direct page requests. The native
replay also runs each app's normal prefetch. It verifies the rendered
destinations and does not provide a controlled latency comparison.

## Remaining reads

At the November baseline, the warm action still read the whole cached volume before returning one page.
A local Saved sample with 25 bookmarks made five owner-scoped collection
reads and 25 individual hadith lookups. The compatibility reply was 28,903
JSON bytes. Both native apps still subscribe to that reply. The bounded
Saved interface also has callers. Android's application widget worker and
Library ViewModel each subscribe to collection-progress summaries. The
subscription overlap is a source finding.

The exact-open change removes one layout pass from each targeted request
while preserving its inputs and output. Whole-volume reads recur on
every warm page turn, and Saved lookup count grows with the number of
items. Changing either read needs a caller and traffic audit. Live
frequency, billed reads and end-to-end latency are open.

### Development readback, November 28

A read-only sample of retained development executions covered 07:05 to
08:50 UTC. It recorded 32 page actions and 32 volume-query completions.
Eighteen volume queries returned cached results. The volume queries
recorded 3,964 document reads and 9,208,986 database read bytes. The page
actions recorded 237,696 bytes of network egress. Five progress-summary
query completions read 35 documents and 4,580 database bytes. The sample
contained no Saved compatibility snapshot completion. The interval
contains ambient development activity and cannot attribute calls to a
specific reader, client, or build.

Android's pinned Convex Mobile 0.8.0 client also ran two collectors for the
same progress-summary function against a local test socket. Both received
the value. The socket saw one query registration. Cancelling the first
collector left that registration active, and cancelling the second removed
it. Treat Library and widget collectors as two local consumers of one
wire subscription on the same client. The test did not measure decode time
or Compose work.

The live read sample puts whole-volume reads first for future data work.
The compatibility snapshot still has an N+1 lookup shape and needs its
own representative signed-in observation. The same-client Android
collectors have no demonstrated duplicate query on the wire. The layout
pass change remains local, so the sample does not measure its effect on
live action time or billing.

### November database I/O

The Convex team dashboard showed 1.22 GB of database I/O against a 1 GB
Free allowance on November 28. Reads accounted for 96.2%. The project
breakdown attributed the displayed total to Hadithly. A read-only capture
at 10:27 UTC recorded 1.223 GB on development and 2.4 MB on production for
the month. These meters identify the deployment driving the current total.
The shorter execution sample above identifies an expensive Reader path.
Its share of the full month remains unknown.

For the next cost session, compare a cold open and ten page turns on both
apps with the same licensed fixture and cache state. Include a warm revisit
and use the local backend for repeated trials. Compare bounded server page
reads with reusing versioned reading content on device. Measure bytes read,
downloads, render time, and whether the same hadith and reading position
survive reopening. Keep a representative signed-in Saved read in the
comparison before changing its compatibility subscription.

A downloaded-library experience remains a separate product decision.
The current architecture keeps Convex responsible for catalog identity,
authorization, and private sync. Any offline prototype must use authorized,
checksummed content and prove how updates and revocation reach the apps.

## Repeat the local test

```sh
cd backend
HADITHLY_READER_VOLUME_REPORT=/tmp/hadithly-reader-volume.jsonl \
  npm test -- convex/readerVolumePage.test.ts
```


## Exact compatibility layout

December 26. The unchanged native Reader action can read an explicitly prepared
legacy Sunnah.now volume layout. The existing volume index has no source chapter
or numeric label ordering, and a fixed offset cannot reproduce the 5,200-character
pagination budget. The layout contains the ordered cached document and provider
IDs, display character lengths, and the original content hash; it contains no
passage text and does not create a release or grant. The action still uses the
current outline count and the same public signed-out Sunnah.now Reader boundary.
It never uses another provider's row for the same label.

Preparation is an internal operation over one already-cached volume. It requires
an exact outline count, at most 2,048 rows, no duplicate or unsupported provider
labels, and a successful scan within the 4 MiB read budget. No provider calls or
writes to corpus rows are required. One query transaction reads the layout and
the requested rows, and the normal writers invalidate the layout atomically
when text, ordering or authenticity changes. A missing, superseded, oversized,
incomplete, or unsupported layout falls back to the existing Reader. A layout
does not change the existing rights model or claims in its rows.

The stored layout has a separate internal semantics version. Increment
`LEGACY_READER_LAYOUT_SEMANTICS_VERSION` whenever a code change can alter the
derived Reader identity, normalized authenticity, or any field feeding
`readerVolumeDigestLine`, even if the native pagination version and raw rows
still match. A layout without the current internal version is not served;
the authoritative fallback and explicit materialization rebuild its hash.
Write-time invalidation compares the same ordered digest fields directly,
without serializing the complete Arabic and translation text twice. Only
the small structured authenticity claim uses canonical comparison when
needed; unrelated providers and rows without either volume skip projection
comparison entirely.

The path is **off by default**. For an authorized local or Development canary,
first prepare the exact collection and volume with
`hadiths:materializeLegacyReaderVolume`, then set
`HADITHLY_LEGACY_READER_PAGE_LAYOUT=true` on that same deployment. Removal of the
flag rolls back immediately; invalidated volumes must be prepared again
explicitly. During rollout measure read bytes including outlines, layout
preparation, fallbacks, and actual page mix. Do not deploy, enable or backfill
against production using this verification.

| Synthetic 800-row volume, same exact open | Legacy | Prepared |
| --- | ---: | ---: |
| Hadith documents read | 800 | 1 (one long passage fills this page) |
| Layout documents read | 0 | 1 |
| Serialized JSON bytes of counted DB documents | 1,217,907 | 63,100 |
| Serialized JSON bytes of counted DB documents, next page | not measured | 63,452 (10 hadiths + layout) |

These are local Convex-test document reads and JSON sizes, excluding the unchanged
outline. They are not hosted billing bytes, storage receipts, or a latency
claim. The original page key and content version, all passage IDs, and the public
response match for the tested exact, ordinal, missing-label and out-of-range
requests.

An independent anonymous Convex instance on Omarchy also replayed the
800-passage exact open with byte-identical JSON replies. Before preparing
the layout, the uncached volume query read 800 documents and 1,191,888 DB
bytes; the prepared query read two documents and 75,806 bytes (93.6% less).
The one-time preparation read 801 documents and 1,192,120 bytes and wrote
one 65,002-byte layout. These measurements preceded the addition of the
small internal version field. The unchanged outline is excluded from page
counts. The test did not measure write-time projection comparison CPU,
hosted billing, or projected savings across arbitrary volume sizes.

## Legacy offline dumps

The separate V1 [dump generator](../backend/convex/actions/offlineDumps.ts) reads
an entire cached collection to produce a deterministic base JSON blob, then
stores it in Convex file storage. It is an internal action, with no checked-in
scheduled or native generator call. V1 translation delivery is disabled:
the format has no per-translation rights and attribution binding. Existing V1
base manifests can still return Convex storage URLs where their own current
offline/public redistribution check allows it; the named Development exception
does not authorize production redistribution.

Do not redirect those old URLs to the schema 3 R2 delivery route: V1 has no
exact edition/artifact grant binding and its eligible recipients and client file
format differ. The R2-ready replacement is to select an existing, licensed,
immutable schema 3 release through its own catalog and delivery grants. Before
retiring V1 storage, verify supported clients no longer rely on V1 for their
exact collection, including signed-out behavior, installed Saved/Continue
references, and download/revoke in the intended environment. No live artifacts
were copied, republished, or retired by this change.
