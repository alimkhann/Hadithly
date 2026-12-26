# HAD-58 HadeethEnc expansion

The [three-entry pilot](HAD-45_CONTENT_PILOT.md) grew into a grant-bound catalog that uses the existing Reader, Saved links, and offline installer. The publisher's editions were verified in an isolated local environment. A synthetic catalog also exercised the development HTTPS origin. Delivery defaults to disabled and requires an approved origin. [Linear issue](https://linear.app/hadithly/issue/HAD-58)

## Editions and permitted use

| Edition | Publisher release | Exact accepted entries |
| --- | --- | ---: |
| Arabic | v1.8.0 | 3,581 |
| English | v1.25.0 | 2,326 |
| Russian | v2.25.0 | 2,222 |
| Japanese (expansion trial) | v1.8.0 | 179 |
| Urdu (expansion trial) | v1.36.0 | 2,091 |
| Chinese (expansion trial) | v1.16.0 | 680 |

The core import has 2,221 entries with all three editions. The archive hash,
original Arabic wording, and Arabic revision must agree before a translation
joins the shared original. Unavailable translations stay sparse. A rejected
edition is recorded with its reason in the validation report. Ingestion
round-trips the publisher's fields, including explanation, grade, attribution,
revision, and taxonomy. The publisher supplies the attribution in these exports.
The Reader displays HadeethEnc.com and the selected edition's version. The
collection keeps the three pilot positions and UUIDs and appends the other
source IDs. It is the curated HadeethEnc encyclopedia.

Follow the [corpus development policy](evidence/HAD-57/README.md#development-and-release)
with the pinned artifacts. The publisher's
developer terms allow attributed app use, offline storage, commercial
projects, and format changes that preserve the original text and metadata.
Use those terms directly where they cover the operation. Keep the full text
of accepted passages, source metadata, and edition credits. Label selections
accurately, send corrections upstream, and ingest verified publisher updates.
The download terms also forbid deleting content. The exact question for the
hosted bundle is whether that condition permits omitting whole entries that
failed validation or alignment. Use the existing pre-launch record for that
public use. Core reading and downloading stay free.
[Publisher download terms](https://hadeethenc.com/en) · [Pinned developer policy](https://github.com/IslamHouse-API/multilingual-quran-hadith-islamic-content-database-api-hub/blob/2d8afef6ad3b994f2e21f06671497157b0b8cf1e/README.md) · [Pre-launch rights review](OPEN_GATES.md#corpus-rights-review)

## Reproduce the local catalog

From the worktree root, set `raw` to the archived SQLite ZIP directory,
`out` and `refs` to separate private scratch directories, and `local_convex` to the isolated
anonymous development project described in [HAD-45](HAD-45_CONTENT_PILOT.md).
The [core pins](../scripts/content/hadeethenc-pilot.json) and
[trial pins](../scripts/content/hadeethenc-expansion.json) record the archive
receipts. The local Convex selection must use a loopback URL and no auth or
scheduled jobs. Keep the raw exports and generated artifacts out of Git.

```sh
python3 -B scripts/content/ingest.py "$raw" "$out" --expanded --sequence 2
python3 -B scripts/content/seed-references.py \
  "$local_convex" "$out/references.json" "$out/saved-references.json"
python3 -B scripts/content/ingest.py "$raw" "$out" --expanded --sequence 2 \
  --saved-references "$out/saved-references.json" --saved-reference-dir "$refs"
cp "$out/manifest.json" "$out/core.json"
python3 -B scripts/content/ingest.py "$raw" "$out" --expanded --sequence 3 \
  --saved-references "$out/saved-references.json" --saved-reference-dir "$refs" --locale ja --locale ur --locale zh
cp "$out/manifest.json" "$out/extra.json"
python3 -B scripts/content/serve.py "$out"
```

In a second terminal, serve only the deployment-local Saved reference files
on port 8746.

```sh
python3 -B scripts/content/serve.py "$refs" --saved-references
```

For Android, forward ports 8745 and 8746 to the explicitly selected emulator.
The manifest binds the deployment-local Saved reference receipt to the
portable index. The apps check both hashes, the matching index digest and the
complete ordered Saved ID list before accepting the snapshot.

To prepare the exact reusable object set for an approved HTTPS rehearsal, run
the offline validator with a new output directory.

```sh
python3 -B scripts/content/stage-release.py "$out" "$out/core.json" "$staged"
```

Use the keys and HTTP metadata in `$staged/upload.json`. The staged
`objects` directory contains the index, installed pack and chunks. The
deployment-local Saved overlay, validation report and import inputs stay in
the local development environment. The stage command verifies all content
digests and compares each installed byte range with its corresponding chunk.

Set `HADITHLY_DEVELOPMENT_CONTENT` on that isolated Convex deployment to the
selected manifest. Stream the immutable objects from the loopback server.
Convex supplies the authorization and index receipt from configuration. It
does zero per-passage lookups for the indexed catalog. Both apps verify the
index, compare existing canonical identities, and pin the chosen snapshot
while reading. The origin sends a gzip index and chunks and an
identity-encoded, range-capable installable pack. Installed reads verify one
JSON passage by byte offset. Installation verifies the whole file and every
range before activation. Automatic reading downloads use a separate
64-chunk evictable cache. The registry keeps a recovery copy of its pointers.

Immutable chunks can be reused across generation changes when the passage is
unchanged. To correct or expand the catalog, pin new source bytes and version,
review the validation report and stable identities, generate a new
manifest, and verify it before switching the pointer. Keep the preceding
manifest and immutable files available during validation. Roll back by
reselecting a verified preceding manifest or by using the previously verified
installed pack when the active file fails verification. Set the local manifest
to `withdrawn` to simulate confirmed withdrawal. The compatibility fixture can read with its last verified
grant while disconnected. Published releases enforce the deadline described below.

## Build all usable schema 3 editions

Use the SQLite ZIPs from the [HAD-41 source inventory](evidence/HAD-41/coverage.json).
The command checks the recorded archive digests and writes to a new private
directory. Use `--locale ja` to build a narrower candidate with the same Arabic base.

```sh
python3 scripts/content/ingest_hadeethenc_layered.py "$raw" "$out"
```

The December 3 local replay verified 65,938 passages across Arabic and
70 translations. All 71 exact pack digests matched through the shared
schema 3 registry and all 71 layers were withdrawn. The schema 3 candidate
reuses the schema 2 canonical IDs. The layer keeps publisher text, credit,
explanation, category links, references, Arabic revision and ordering metadata.
The publisher's normalized Arabic text is stored separately from the original.
Arabic source categories determine the Contents order.
The inventory identifies quarantined or absent entries. Punjabi remains on hold
because its current SQLite and pinned CSV editions differ.

Both native readers decode and display the optional publisher details. Complete
signed-in native acceptance in the canonical hosted environments. An archive
date identifies a snapshot when an upstream publisher version is unavailable.
Use the existing HadeethEnc terms and the [pre-launch rights review](OPEN_GATES.md#corpus-rights-review)
for the exact scope of a proposed release.

## Check the publisher for updates

Obtain publisher polling approval before running the monitor against a private directory. It reuses the established pins
for Arabic, English, Russian, Japanese, Urdu and Chinese. Pass `--inventory`
with the approved schema 3 inventory to monitor every usable locale in that build.
Pass `--baseline-dir` with the verified pinned archives to compare source records
when the publisher changes an archive.

```sh
python3 -B scripts/content/monitor_hadeethenc.py "$out" --locale ar
```

Each publisher request and archive validation runs under a 90-second deadline.
The monitor validates the SQLite database and the required edition columns before
retaining an archive and its HTTP validators. It records the digest and next retry time, honoring the
publisher's `Retry-After` deadline for throttled or unavailable requests. Pass
`--min-interval-seconds` to limit polling for each exact locale and publisher
URL. An early invocation keeps the existing observation and reports the later
of the configured interval and any publisher retry deadline. A changed archive
becomes a separate candidate. Keep the pinned release active
while comparing source revisions, alignment, replacement and withdrawal. The
monitor changes no release pointers and runs only when invoked.

### Schedule a private check

Leave the timer off until the owner approves the publisher, exact locales,
host and cadence. After approval, configure a host timer to invoke the
following command every 15 minutes. Use absolute paths and one persistent
private directory for the publisher. Reuse the prior observation directory
to preserve validators and outstanding retry deadlines.

```sh
python3 -B scripts/content/schedule_hadeethenc.py "$out" --allow-publisher --locale ar --interval 86400
```

Repeat `--locale` for each approved core or expansion pin. The timer rotates
among due locales, issues at most one request per invocation and enforces
15 minutes between publisher requests. The per-locale interval defaults to
one day and has a one-hour minimum. Each tick takes a nonblocking directory
lock and reserves the next request time in `schedule.json` before fetching.
Overlaps and early ticks make zero requests. A failed request extends the
publisher delay through the retry deadline. The locale receipt keeps the
last verified validators, archive digest and up to 16 superseded digests.
A 304 needs a hash-verified local copy. Without usable validators the next
due request must fetch the body.

Alert on nonzero exit and missing timer output. Keep stdout private. Inspect
the last schedule receipt and `$out/<locale>/observation.json` locally.

- For `blocked` or an interrupted reservation, check disk, ownership and
  receipt integrity. Restore damaged state from a private backup.
- For `unavailable`, keep reading the last release and wait for the recorded
  deadline. Check transport, origin and publisher revision before intervening.
  Never bypass backoff by changing directories.
- For `review-required`, confirm the publisher version independently and
  compare the exact digest against the current observation. Prepare only that
  edition with the verified baseline archives. This step runs offline.

```sh
python3 -B scripts/content/stage_hadeethenc.py "$out" --baseline-dir "$raw" \
  --locale ar --snapshot "$sha256" --version "$version"
```

Inspect `$out/<locale>/<sha256>/changes.json` and `inventory.json`. The builder
requires a newer vMAJOR.MINOR.PATCH revision. Resolve removals, older row
revisions, changed source scope, missing credit or alignment failures before
continuing. A translation depends on the pinned Arabic archive. A new Arabic
revision requires separate translation alignment and approval. Keep archives
and prior manifests for review and rollback. Replaying a build compares the
files and refuses to overwrite a mismatch.

Local candidates carry unverified terms. Follow the
[schema 3 release process](HAD-66_LAYERED_BACKEND.md) for reviewed identity,
rights, final manifest and exact grant. Stage only missing objects. Verify
the manifest, index and passage readback before switching the expected active
digest. Roll back to a retained, still eligible release using the current
digest as the precondition. The monitor has no registry credentials or
activation step.

Run the controlled publisher and local registry proof with Python 3.12 and
the backend test dependencies installed.

```sh
python3 -B -m unittest discover -s scripts/content
npm --prefix backend test -- convex/layeredContent.test.ts
```

The fixture uses loopback and synthetic SQLite archives. It demonstrates a
one-record correction in 513 passages, reuse of three of five objects, replay
without uploads, and rollback. A changed official archive, approved recurring
operation, hosted grants, deployment readback and native update acceptance
remain separate checks. Local request counts do not measure hosted charges.

## Stage and switch catalog releases

Staging also emits `release.json` with the pack and index receipts and the
publisher snapshot, version and coverage for every locale. It derives that
metadata from the verified passage ranges. Use it with the
[Convex operator functions](../backend/convex/contentReleases.ts).

A version-specific grant supplies `grantId` and the approved
`offlineAccessUntil` timestamp in milliseconds. It links to the existing
verified publisher license. Its scope must match the collection, version,
pack and index digests, deadline and exact edition list. Stage the joined
receipt with `contentReleases:stage`.
Activation requires a configured origin and the expected current version.
Pass `null` when creating the first active pointer. Point at a prior eligible
receipt to roll back. Withdraw a specific release ID to remove that version
from discovery and future rollback. The registry schedules removal of an
active pointer at its approved deadline. Validate the bounded catalog and
manifest readback before exposing a release to clients.

Operators can inspect the active catalog and manifest with the internal
`listCatalog` and `getManifest` queries before enabling client delivery.
On an approved deployment, `HADITHLY_CONTENT_DELIVERY_ENABLED=true` enables
the signed-out `listPublishedCatalog` and `getPublishedManifest` queries. The
same grant checks and pagination apply. The flag is disabled by default.

`getInstalledAccess` checks the exact collection and version and returns the
pack digest, index digest and offline deadline. It supports a previously
published version during an update or rollback. Staged, revoked, withdrawn
and expired versions return null. Clients must check the deadline against
their local clock before opening an installed passage or cached chunk, even
while disconnected. A transport error permits use of a still-current last
verified grant. A confirmed denial ends access to that version.

An anonymous loopback Convex deployment served the 3,581-entry HadeethEnc
catalog and a separate 256-entry synthetic catalog. The signed-out catalog
response was 794 bytes with eight document reads. Each published manifest
used four document reads and returned 1,862 or 1,434 HTTP body bytes. The
installed-access response was 228 bytes with three document reads for
either collection. An unknown version read zero documents. The disabled
catalog also read zero documents.

Both apps discover published collections by catalog page. Opening a collection
loads its own manifest and verified index. The Reader binds every passage
to the approved publisher edition revision. Permanent downloads use the
existing installer and indexed byte-range reads. The store checks the
deadline before a read and keeps confirmed denials across app restarts.
While reading, the client subscribes to that exact version's access receipt
and stops displaying its text on confirmed withdrawal. A deadline also
ends reading when the client is disconnected.

The portable origin serves the same bytes for each deployment. To preserve
existing Saved keys, generate the ordered references against the target
Convex deployment and retain the index digest in the reference document.
On an authorized deployment, call the internal
`prepareSavedReferenceUpload` mutation and upload the decoded JSON as
`application/json`. Attach the returned storage ID, decoded byte count and
SHA-256 to the staged release as `savedReferences`. The operator verifies the
storage file before staging. Both apps accept its URL only from the
configured Convex origin and verify the checksum and index binding.
The isolated rehearsal served 3,581 ordered references in 125,425 bytes.
The files contain public content reference IDs. Saved items, notes and
reading positions remain in the existing private account store.

## Measurements and release steps

| Core catalog | Local measurement |
| --- | ---: |
| Convex manifest body | 1,313 bytes |
| Expanded six-edition manifest body | 1,463 bytes |
| Expanded manifest cold Convex reads | 0 rows, 0 I/O bytes |
| Original core index with embedded Saved IDs, decoded / gzip | 1,219,499 / 523,325 bytes |
| Portable core index, decoded / gzip | 1,036,868 / 431,679 bytes |
| Separate core Saved references, decoded / gzip | 125,425 / 71,083 bytes |
| Core JSON pack, identity transport | 44,221,112 bytes |
| Six-edition JSON pack, identity transport | 57,182,763 bytes |
| Combined passage, mean gzip | 3,901 bytes |
| Arabic-only / English-only / Russian-only payload means | 2,446 / 1,391 / 1,917 bytes |

The separate files add one cold local HTTP request. The staged reusable
index, pack and chunks total 3,583 objects and 59,315,432 wire bytes.
Regenerating without deployment-local Saved IDs produced the same index,
chunk keys and pack. The reusable origin rejects Saved reference requests.

The [benchmark](../scripts/content/benchmark.py) compares three fresh
processes per format with the same 3,581 passages. Cold includes opening and
initial parsing. Warm is the mean of the next 100 passages. Peak RSS is for
the Python process on the Mac.

| Format | Median first read | Warm mean | Peak RSS |
| --- | ---: | ---: | ---: |
| Whole-file JSON | 154 ms | <0.001 ms | 220 MB |
| Indexed SQLite | 0.40 ms | 0.054 ms | 27 MB |
| Indexed JSON with range digest | 6.50 ms | 0.070 ms | 33 MB |

The core catalog passed the iOS 27 iPhone 18 Pro and Android 16 emulator
Reader and Settings journeys. Both rendered the English and Russian publisher
editions and installed the 44 MB core pack. Both updated to the 57 MB
six-edition pack, reopened a late entry with the origin offline and the
reading cache held aside, and used the previous pack with an unreadable
primary registry and the active pack unavailable. The local control plane
returned a null manifest on confirmed withdrawal. Both native Readers also
rendered Japanese, Urdu and Chinese at #3061 with their exact publisher
versions, then showed the missing-translation state at sparse #2936.

The Android install test took 5.4 seconds for the core pack and 5.5 seconds
for the update. The iOS test took 25.4 and 36.2 seconds respectively. These
times include automation and Settings navigation. Matching iOS test steps
from Library tap to the first Arabic visibility check were 1.6 seconds from
the local origin and 2.3 seconds from the installed pack. The Android
Reader and language-switch test took 3.4 seconds in the core suite and
4.4 seconds in a later installed-pack run. These single-run timings include
test polling and use the simulator or emulator. They do not show a native
speedup. The installed Reader process reached roughly 608 MiB RSS on iOS
and 436 MiB on Android in half-second samples. This includes the app and
runtime. The format benchmark above isolates the passage lookup.

Indexed JSON keeps the current installer and avoids a second storage engine.
SQLite FTS5 and online search are tracked in [HAD-64](https://linear.app/hadithly/issue/HAD-64).
Each combined chunk shares one Arabic original with its eligible translations.
Across the core catalog, the combined chunks total 14.66 MB compressed over
3,581 requests. A modeled split with shared Arabic uses 9.43 MB and 3,581
requests for Arabic only, 12.67 MB and 5,907 for Arabic plus English, and
13.69 MB and 5,803 for Arabic plus Russian. Reading both translations raises
that layout to 16.92 MB and 8,129 requests, plus roughly 320 KB of compressed
index metadata. Combined chunks stay in use. The one-passage-ahead model
added 365 KB to 379 KB of one-passage sessions. The native path continues to
load passages on demand. These are local corpus measurements and request
projections.

Retain [HAD-16](https://linear.app/hadithly/issue/HAD-16) for bounded Continue
ownership, exact grants, and account transitions. [HAD-17](https://linear.app/hadithly/issue/HAD-17)
will use the shared installer with its own approved Bukhari edition and grant.
[HAD-35](https://linear.app/hadithly/issue/HAD-35) tracks private synchronization,
and [HAD-61](https://linear.app/hadithly/issue/HAD-61) tracks future source onboarding.

## Native delivery rehearsal

The iPhone 18 Pro simulator and Android 16 emulator repeated the same
signed-out Library-to-Reader and Settings download journey. The first two
rows used the same 256-entry snapshot and manifest grant, changing only the
content origin. The final row used the pinned 3,581-entry core release and
its real deployment-local Saved overlay.

| Snapshot and origin | iOS cold / warm / install | Android cold / warm / install |
| --- | ---: | ---: |
| 256 entries, local HTTP | 1,651 / 2,259 / 2,737 ms | 449 / 301 / 281 ms |
| 256 entries, Cloudflare HTTPS | 1,681 / 2,245 / 2,740 ms | 1,865 / 284 / 338 ms |
| 3,581 entries, local HTTP | 1,605 / 2,255 / 3,684 ms | 757 / 300 / 3,265 ms |

Cold starts with an empty disk reading cache and no installed pack. Warm
reopens in the same app process. Reader times run from collection tap to
the first Arabic text check. Installation times run from the download tap
to active-pack confirmation. These are single automation samples and
include OS, UI and polling time. Sampled peak whole-app RSS during the core
journey was 637 MiB on iOS and 521 MiB on Android.

For the published core release, the two apps restarted with an unreadable
primary registry, a verified recovery copy and the reading cache held aside.
Convex and both local origins were suspended. Both apps quarantined the
unreadable registry, opened the installed pack and reached the final passage
#66541 through Contents. Separate unit checks cover expiry at the exact
deadline and the live withdrawal tests cover removal of visible text on
confirmed denial. An offline client can use a still-current grant until it
reconnects or the verified local deadline arrives.

## Live development origin

Cloudflare is authoritative for `hadithly.app`, with registration at Porkbun.
The 15 existing public records matched the prior DNS answers on both new
authoritative servers. The apex, `www` and Clerk endpoints passed post-cutover
checks. The dedicated Worker custom domain is `content-dev.hadithly.app`.
It has a valid TLS certificate and a binding to the private Standard R2 bucket
`hadithly-content-dev`. The `r2.dev`, `workers.dev` and Worker preview endpoints
are disabled. The current host serves a health check with delivery disabled.
[Health check](https://content-dev.hadithly.app/health)

The development origin served exactly 258 synthetic objects totaling 548,860
stored bytes. One-time, scoped staging writes verified immutable keys and
wire checksums. Normal DNS probes verified SHA-256 on decoded data, strong
ETags and 304 responses, and a 16,256-byte `206` pack range with the correct
offsets. The gzip index was 29,056 wire bytes and 72,761 bytes decoded. The
sample gzip chunk was 807 wire bytes and 1,853 bytes decoded. The pack was
313,438 identity-encoded bytes. Three first reads missed the edge cache and
all three repeats hit it in the sampled data center. Scoped hostname purge
returned the previously warmed index to a cache miss. The withdrawal removed
the manifest and exact installed grant before the Worker denied the former
index, chunk and pack URLs. A final purge scoped to the development hostname
left the private fixture available for reproducible reactivation.

Cloudflare's adaptive bucket analytics reported 268 successful `PutObject`,
20 `GetObject` and four `HeadBucket` operations in the rehearsal window.
The upload client recorded 258 successful writes. The sampled storage matched
the inventory. Provider bandwidth reported 313,438 bytes uploaded and
1,253,752 bytes downloaded for transfers of at least 100 KiB. The figures are
below the published Standard monthly allowances on their own. Account-wide
allowance consumption, rounding and invoice totals govern actual cost.
[R2 pricing](https://developers.cloudflare.com/r2/pricing/) · [R2 analytics](https://developers.cloudflare.com/r2/platform/metrics-analytics/)

For the next hosted release, apply the recorded terms to the exact delivery surface,
traffic budget and expiry. Stage only the approved immutable inventory in a
private bucket using a scoped staging credential. Keep the publisher grant,
activation pointer and separate Saved overlay in the target Convex deployment.
Use identity encoding for resumable packs and preserve gzip and decoded SHA-256
for indexes and chunks. If permission requires controlled delivery, validate
the exact release entitlement at the edge before consulting the shared cache.
Confirm effective cache lifetime, per-host purge, monitoring and rollback
before activation. Verify the publisher release in Cloud Development and
pre-release Production through the HAD-63 plan. [HAD-63](https://linear.app/hadithly/issue/HAD-63)

## Collection translation coverage

The Library coverage sheet explicitly requests an optional publisher union from
`layeredContent:listLayeredLocales`. Normal reading, edition selection and
downloads keep their existing response. During verified translation staging, a
compact canonical-position bitmap is derived from the checked Arabic index and
publisher rows. Its separate registered row is bound to the immutable
translation release and exact Arabic content digest. No additional artifact
read or generated content is needed. With at most 131,072 canonical passages,
a bitmap is at most 16 KiB. The read path only unions the bitmaps of the at most
three currently authorized editions per locale, never fetching text or scanning
passage rows. Single-edition or complete coverage needs no bitmap lookup.

Each returned count carries the exact visible manifest set and earliest access
expiry. A revoked, withdrawn or changed edition is excluded on the next read.
Native views accept the count only for the same visible manifest set and expire
the snapshot no later than that deadline. Existing released packs lacking a
bitmap remain a lower bound when multiple packs overlap, until independently
verified restaging of those exact artifacts under their current grants. Old
servers and offline installed-only lists retain conservative counts.

The schema 3 generation cache is private and expiring; it does not establish
public translation coverage. There is no authorized schema 3 shared AI
publication writer or invalidation-safe materialized shared-revision ledger.
The AI-exclusive and missing portions therefore remain unknown except when
publisher coverage is complete. Do not label absent measurements as missing
or count private generations as collection translations. An exact public AI
aggregate would require a separate reviewed shared publication path, exact
source/locale membership and invalidation on sharing approval, expiry,
revocation, evidence removal and publisher changes.

An ordinary unpinned collection tap ranks the actually selected default
reader translation of each admitted reference edition, by exact translated
canonical count, then fraction, then the existing stable fallback order.
A batched authorized metadata query accepts at most eight exact catalog
manifest candidates; it reads no text packs and does not create a grant.
Installed eligible counts remain available offline. The coverage sheet's
publisher union is broader than the default reader pack because alternate
publisher fallback is a separate reading preference. A saved reference or
publisher selection, already-readable progress displayed on a Library card,
Continue, Saved, deep link and widget exact reference do not participate in
automatic ranking. Old servers may supply verified manifest metadata only
when they explicitly report the compact query missing; access and transport
failures do not trigger a fan-out retry. Unknown counts do not beat known
counts; an entirely unknown work keeps the established fallback.
