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

The warm action still reads the whole cached volume before returning one page.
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
