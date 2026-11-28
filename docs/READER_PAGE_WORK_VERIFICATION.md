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

## Repeat the local test

```sh
cd backend
HADITHLY_READER_VOLUME_REPORT=/tmp/hadithly-reader-volume.jsonl \
  npm test -- convex/readerVolumePage.test.ts
```
