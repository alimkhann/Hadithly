# HAD-10 local infrastructure and cost replay

December 17, 2026. Baseline: `d56c2228e7a6c2fa9bc6adf4ee14e6c91f937f4e`.
This is a disposable Linux server replay using synthetic data. It does not replace
the native [HAD-10 baseline](HAD-10_READER_COST_BASELINE.md) or
[HAD-73 measurements](HAD-73_READER_PERFORMANCE.md).

## What actually ran

A clean clone installed the locked npm dependencies (Convex CLI 1.45.0).
The table uses Node 22.16.0. An earlier Node 24 run used the same workload and
reported the same database I/O totals.
Standalone Convex `precompiled-2026-11-30-e48d3c8` (Linux binary SHA-256
`98bc4792fde6378393cee09038fc1f12dddf2525e3907bdcebcdd6b69c4eda7d`)
booted fresh SQLite, initialized schema metadata version 135, built the current
indexes, and listened only on loopback. Telemetry, schedules, provider credentials
and all paid or hosted calls were disabled. The full bundle reached the local
deployment endpoint but could not initialize its Node action executor: the sandbox
denied creation of the executor's Unix socket. The measured copy excluded the
18 Node-only modules and retained the repository's isolate queries and artifact
handler. It is not the full backend or an OCI wrapper result.

The SQL-backed fixture contained 7,277 synthetic cached passages over 91 volumes,
1,000 Saved records for one synthetic user, and 7,277 synthetic layered passages
with 34 artifact objects. Tests ran one request at a time. First means the first
call to that route after seeding, not cold OS or network state. Warm is the
median and p95 of 20 serial calls to the same target (for the pack, exact ETags).
Timings include local HTTP and the driver, not rendering. JSON column is the
serialized returned value, not on-wire egress; the pack rows use HTTP body bytes.

| Loopback path | First ms | Warm p50 / p95 ms | First value/body bytes | DB docs / DB I/O bytes across 21 calls |
| --- | ---: | ---: | ---: | ---: |
| Reader inner volume query, 80 rows | 44.83 | 8.47 / 22.56 | 104,923 | 80 / 106,611 |
| English search, 20 hits | 49.46 | 2.06 / 7.13 | 26,421 | 20 / 25,460 |
| Daily candidate page, 1,024 eligible rows | 203.30 | 3.43 / 7.47 | 109,710 | 1,024 / 1,365,041 |
| Legacy Saved snapshot helper, 1,000 rows | 617.16 | 19.19 / 53.75 | 1,299,602 | 2,001 / 1,598,103 |
| Layered manifest, 7,277 passages | 20.24 | 1.64 / 2.85 | 5,555 | 4 / 6,365 |
| Layered pack, full then exact ETag | 89.36 | 23.75 / 29.31 | 448,839 then 0 | 4 / 6,544 (authorization) |

The first five query targets and artifact authorization reported 20 cache hits
out of 21 completions each. The 20 conditional pack responses transferred no
body. Storage-read reporting was 8,079,102 bytes on Node 22 and 8,976,780 bytes
on the earlier run. Some completions appeared under the full path with zero
storage counters instead of the wildcard with populated counters. These are
reported lower bounds, not a read count for every 304. Do not treat a 304 as a
storage-read reduction or skip the integrity and authorization checks. Backend
RSS was 279,004 KiB after deployment and 428,508 KiB after the Node 22 workload;
two samples do not establish peak memory.

The 1,137,395-byte SQLite deployment snapshot exported 8,350 documents and 35
files. Clean restart preserved the Saved response checksum. Deliberate deletion
of one synthetic Saved row and its independent synthetic storage marker changed
the pre-restore state. Snapshot import restored the exact prior Saved checksum,
storage identifier and marker bytes; shutdown was verified by a refused loopback
connection. This is isolated fixture persistence and restore, not an encrypted
off-device backup, a deletion/revocation recovery proof, or a production RTO.
The existing [operations drill](LA3_OPERATIONS.md#recover-from-a-backup) remains
the full-source acceptance entry point.

Separate in-process checks ran with full source, including the Node actions:
75 Reader, Daily, Saved, and layered cases and TypeScript checking passed. In the
800-row Reader fixture, the cached volume serialized 1,114,289 bytes versus
11,064 for the exact page; ten turns serialized 91,985 response bytes and made
ten layout passes. There were no provider reads. This isn't 1,114,289 bytes of
network egress, and it does not replace the native layered outline benchmarks.
The native and prior infrastructure baselines use different datasets and
boundaries; they cannot establish a regression or improvement against this run.

## Full-source standalone replay on Mac

December 17, 2026. Backend source matched main at
`3e8317b3cbaad4b1b0734d24f1f145b4caae685b`. The pinned
`precompiled-2026-11-30-e48d3c8` ARM64 macOS binary ran a new loopback
SQLite instance. The full backend deployed with synthetic auth and empty crons.
Seed writes were paced after the first attempt hit the 4 MiB/s write limit.
The measurements used Node 22.23.5, 7,277 synthetic passages in 91 volumes,
1,000 Saved records and 34 layered artifacts. These are first-after-seed and
20 serial warm HTTP calls, not native or production latency.

| Loopback request | First ms | Warm p50 / p95 ms | First response |
| --- | ---: | ---: | ---: |
| Reader Node action | 37.44 | 4.29 / 7.02 | 12,028 JSON bytes |
| Daily Node action | 248.25 | 1.82 / 2.59 | 1,930 JSON bytes |
| English search | 7.90 | 0.45 / 0.64 | 26,421 JSON bytes |
| Signed legacy Saved snapshot | 101.87 | 6.56 / 7.29 | 1,299,600 JSON bytes |
| Signed paged Saved, first response | 4.08 | 0.33 / 0.40 | 670 JSON bytes |
| Layered pack, full then conditional | 24.66 | 7.09 / 9.05 | 448,839 body bytes |

The paged Saved result measures one bounded response, not every page. Reported
database read I/O across 21 calls was 1,598,103 bytes for the legacy snapshot
and 696 for the bounded page. The pack verified its bytes and digest, and the
20 exact-ETag requests returned 304 with zero body bytes. The trace still
reported 9,425,619 storage-read bytes across the full and conditional requests.
Counters on Node actions do not include database reads attributed to their
inner queries. None of these counters is an invoice or a production budget.

A 1,140,851-byte snapshot with 35 storage files restored both the exact Saved
checksum and synthetic storage marker after deliberate loss. Restart preserved
the marker, the loss changed the Saved checksum, and both loopback ports refused
connections after shutdown. This passed the standalone replay only. The ARM64
OCI wrapper, native release timings, and hosted provider acceptance were not
tested by this run.

## What the numbers could cost

Illustration only, using [Convex Starter pricing](https://www.convex.dev/pricing)
and [usage definitions](https://docs.convex.dev/production/usage-limits) checked
December 17, 2026: first 1M function calls and 1 GB database I/O included each
month, then $2.20 per million calls and $0.22/GB database I/O. For 100,000
hypothetical repetitions of exactly one Search, one Daily candidate page and one
legacy Saved helper call, 300,000 calls fit that isolated call allowance. The
three observed misses total 2,988,604 database I/O bytes. At 100% misses the model
is 298.86 GB (~$65.53 above the 1 GB allowance); at an assumed 5% miss ratio it
is 14.94 GB (~$3.07). Do not count the synthetic benchmark's 20/21 cache hits as
production behavior. This is not the current native Saved path, an account-wide
forecast, a measured invoice, or an approval to spend. Egress, provider calls,
storage, action compute, containers and fixed hosting are separate; no current
invoices or deployed usage were read.

## Repeat

Install locked dependencies on a disposable checkout with Node 22. To reproduce
the full-source in-process baseline:

```sh
(cd backend && npm ci)
node scripts/generate-convex-api-local.mjs --bootstrap
(cd backend && HADITHLY_READER_VOLUME_REPORT=/tmp/hadithly-new-reader-report.jsonl \
  npm test -- convex/readerVolumePage.test.ts convex/dailySelections.test.ts \
  convex/librarySavedFacts.test.ts convex/librarySavedReads.test.ts convex/layeredContent.test.ts)
(cd backend && npm run typecheck)
python3 scripts/test_capture_convex_cost_baseline.py
```

On a separate authorized test host with Unix sockets and the pinned public Convex
binary available, the repository's existing real deployment harnesses run without
live credentials. Select a fresh output outside Git; the recovery command writes
its report in the disposable checkout.

```sh
node scripts/verify-layered-content-local.mjs --output /tmp/hadithly-new-layered-receipt.json
node scripts/drill-convex-recovery.mjs
python3 scripts/capture-convex-cost-baseline.py \
  --local-log "$ISOLATED_COMPLETIONS" --since "$WINDOW_START" --until "$WINDOW_END" \
  --output /tmp/hadithly-new-cost-summary.json
```

The report reducer names only exact known endpoints, aggregates unknown
identifiers under `other`, and omits raw payloads. Use the native run commands in
the HAD-73 reference for exact release-like rendering and UI timings. Docker
was not installed in the Cloud verifier. To check the separate evidence-processor
OCI wrapper on a Docker-capable disposable host, use the worker's documented
[local image build and tests](../backend/evidence_processor/README.md#local-check).
No production deployment, vendor credentials, or native device state is needed
for these local steps.
