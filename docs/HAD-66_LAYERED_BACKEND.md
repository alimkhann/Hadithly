# HAD-66 5D.2 · Layered corpus backend

The backend extends the existing offline release registry with schema 3 Arabic and translation layers. The [schema 3 contract](HAD-66_LAYERED_CONTENT.md) defines the manifest and object bytes. Both native clients use explicit schema 3 routes for layered editions and retain their schema 2 routes for existing releases.

## Registry and compatibility

- The catalog uses the existing collection pointer table. Only schema 3 Arabic releases set the optional layered pointer and use its separate active index. Translation pointers are keyed by collection, exact Arabic content digest, and exact locale. Both versions can occupy one collection row. The existing schema 2 responses, grants, Saved state, Continue offsets, routes and exact links require no backfill.
- Each immutable layer binds one grant in the existing grant table and one existing license record. A grant binds the full manifest digest, expiry and public or exact verified account audience. Before returning a manifest, access receipt, locator or artifact, Convex checks the current license, grant and withdrawal state. A translation always requires authority for its exact Arabic edition too. Arabic and translation keep separate expiry receipts.
- Operators stage through the [local staging action](../backend/convex/layeredContentAdmin.ts). The action verifies object bytes and byte-range indexes. Translation staging verifies its private alignment receipt against the Arabic content digest, publisher edition, source record IDs and reviewed canonical targets. The review receipt and deployment-local identifiers stay out of portable objects.
- Activation uses compare-and-swap and checks that exact recorded artifacts and required translation reviews remain available. A missing object can be restored only from bytes with its exact original digest and size. The same rule applies to an identical re-uploaded review receipt. Withdrawal and expiry invalidate access and clear a matching active pointer. Rollback is explicit and rechecks grants and objects. An older still-authorized installed version remains available by exact manifest digest for its valid window.
- Convex stores one metadata row for each distinct object. Storage holds the bytes. Arabic passage locators use up to 512 compact positions per hash bucket. Their key binds the ordered Arabic indexes so metadata or grant changes can reuse the locator. Reading a passage sequentially uses the verified local shard. There is no database query per passage.
- Register an exact alias only after an independent review. Crosswalks record reviewed relationships such as split or combined, without becoming aliases. Lookup of a reviewed legacy tuple can return its exact deployment-local hadith ID via the existing provider index. Canonical lookup returns a Saved ID only when a single reviewed legacy address is available. The existing Saved and Continue APIs still own private state and account isolation.

## Local operator workflow

The [ingestion writer](../scripts/content/ingest_layered.py) takes normalized, pinned Arabic or translation input and produces schema 3 digest-named manifests, packed rows, indexes and outline shards. Arabic input uses the HAD-61 projection shape with edition, license and ordered volume records. The translation input names the exact Arabic content digest, publisher edition, locale, and explicitly assigned canonical targets. The operator provides independently reviewed alignments to staging as a separate file. An unverified source may be built for local validation and cannot obtain a delivery grant.

```sh
python3 -B scripts/content/ingest_layered.py arabic "$projection" "$private_output" \
  --collection-id synthetic-corpus --collection-name "Synthetic corpus" --min-app-version 1.2.0

node scripts/content/stage-layered-release.mjs --backend "$isolated_backend" \
  --manifest "$private_manifest" --grant "$approved_local_grant"
```

Use a fresh output directory outside Git. For translations add `--arabic-release` and `--review`. Translation review receipts support up to 8 MiB of UTF-8 JSON in this workflow. The approved local operator creates the grant with `layeredContentAdmin:issueLayerGrant` against the exact manifest SHA-256 and license ID. The staging command uses the isolated anonymous deployment state, checks rights before upload, and reuses existing verified blobs. Activation is a separate internal operation. The anonymous local binding and route require a loopback deployment URL and `HADITHLY_LAYERED_CONTENT_ENABLED=true`.

Run the [reproducible local verification](../scripts/verify-layered-content-local.mjs) with Node 22, Python 3.12, backend dependencies and a private evidence path. It creates its own isolated anonymous Convex instance and signs its two synthetic accounts locally. Supply `--private-samt` only on an authorized machine with the 5D.1 projection. The synthetic verification needs no provider or hosted deployment.

```sh
node scripts/verify-layered-content-local.mjs --output "$private_evidence"
```

## Hosted account acceptance

An existing Convex cloud deployment can enable schema 3 with
`HADITHLY_LAYERED_CONTENT_ENABLED=true` and
`HADITHLY_LAYERED_HOSTED_ACCOUNT_ONLY=true`.
The hosted catalog and artifact route require a grant for the exact verified
account. Use the source's approved scope and a bounded grant window. A grant
for local public verification cannot serve these hosted routes.

Both native apps send the captured session token to the configured Convex
cloud query origin or its matching site origin. They verify the returned
account subject and isolate catalog and installed data by deployment and
account. On iOS the catalog directory is excluded from device backup.
Sign-out, account changes and explicit withdrawal clear protected Reader and
Contents state. In a connectivity failure, an installed edition can open
while its local authorization receipt remains valid and matches the verified
Arabic manifest digest.

## Invited hosted account access (preparation; default deny)

One active immutable manifest keeps its existing anchor grant and license. An operator may separately approve an exact hosted manifest for invitations with internal layeredInvitations:approveInvitations (verified rights receipt reference, immutable approval revision SHA-256, bounded expiry). No invitations are admitted without this explicit approval. The operator then uses inviteReader with the exact manifest digest, verified invited account token identifier and expiry. Each invitation owns a separate contentReleaseGrants ID; neither the content identity nor the original active pointer changes. Arabic and translation each require their own invitation. Catalog membership is indexed by account and collection; exact Reader, locator, installed/search index and artifact access recheck active pointer, anchor license and grant, current approval generation, token identifier, effective individual grant and expiry.

Use revokeReader with its expected exact grant ID to revoke only that invitation. Re-invitation receives a new grant ID; stale revocation cannot invalidate a later grant. revokeInvitations with expected approval generation stops all invited access for that manifest, not anchor access. A new approval generation requires new individual grants. Global release withdrawal still denies all. Invitation expiry is capped by approval and anchor expiry. Offline content remains subject to its already-issued expiry and native access revalidation; disconnected devices cannot instantly learn a revocation.

Invitation membership does not confer AI-generation permissions. Hosted meaning remains separately default-deny; its exact semantic approval must list the effective invited grant IDs, and result receipts bind the effective grant. The original local/public delivery and private generation admission are unchanged. The candidate manifests, grants and invitation approvals must not be configured or activated in a hosted deployment without separately authorized release operation; local synthetic tests are not native or hosted acceptance.

## Private hosted R2 storage

Hosted schema 3 may use the existing private R2 bucket for immutable corpus
objects. Convex retains catalog, access, review receipts, and passage locators.
Its private artifact service checks the grant before requesting an object and
verifies its size and SHA-256 before reading or slicing the bytes. Local
staging and previously registered Convex storage objects use the same registry.

Before opening a hosted staging window, count verified local objects and bytes:

```sh
node scripts/content/stage-layered-release.mjs --plan --manifest "$sealed_manifest"
```

Add `--object-dir "$sealed_objects"` only when the digest-named files are kept
apart from the manifest. The plan re-hashes each layer object without contacting
Convex or R2. It reports an upper bound on new objects, not the actual bucket
delta, current quota, search-index size, or permission to distribute. It never
selects a deployment.

The existing authenticated Convex artifact route remains the default. The
[private edge module](../scripts/content/layered-r2-edge.mjs) is a separate,
off-by-default delivery path for exact, paired Dev and Production origins: it sends the user's bearer token to the configured
Convex site `/content/layered-access/<arabic-manifest>/<layer-manifest>/<object>`
for a fresh, bodyless 204 authorization receipt. The exact R2 key is derived from
the authorized digest, not provided by the caller. The Worker checks the R2's
validated SHA-256 and size before returning the stream, including conditional
and byte-range responses. It does not use shared cache or give out signed URLs.
Authorization is checked on every online request; revocation cannot take back
bytes already delivered. Native offline expiry and digest checks are unchanged.

For future one-edition Dev acceptance only, configure the Worker module with
`CONTENT` bound to the private corpus bucket, `EDGE_ORIGIN` set to
`https://content-dev.hadithly.app`, and `CONVEX_SITE_ORIGIN` set to the exact
hosted Dev origin `https://festive-cobra-664.eu-west-1.convex.site`. Scope the
separate Worker to the HTTPS path route `content-dev.hadithly.app/content/layered/*`
only, in front of the existing custom domain; do not replace the existing
schema 2 Worker, its asset routes or health check. [Cloudflare route precedence](https://developers.cloudflare.com/workers/configuration/routing/custom-domains/#interaction-with-routes)
allows a more specific route in front of a custom domain. Enable `HADITHLY_LAYERED_EDGE_ENABLED=true`
separately in the Worker and selected hosted Convex deployment. Both are off by
default. Old objects without a verified R2 SHA-256 checksum are not edge-eligible;
new immutable single-part uploads include the expected SHA-256 in the S3 PUT
request. Do not delete or overwrite existing objects to force edge eligibility.
Keep the authenticated Convex route for fallback. Verify direct R2 byte delivery,
Range, conditional requests, account isolation/withdrawal and native offline
install in Dev before preparing any separate Production cutover. The module and
mocked tests do not activate the route or establish hosted acceptance.
For the signed-in native Debug Dev build or explicitly approved iOS TestFlightBeta,
pass the same exact control-plane site origin as `HADITHLY_LAYERED_EDGE_CONVEX_SITE_ORIGIN` (iOS build setting) or
`-PhadithlyLayeredEdgeDevSite` (Android). The native clients require the matching
configured HTTPS site and a Clerk test publishable key, and only send bearer
tokens to the fixed first-party Dev host. TestFlightBeta also requires its already-validated Development Clerk issuer,
protected cohort flag and approved fingerprint. Ordinary production releases,
guests and local LAN builds keep their existing routes unless a separately
approved production build opts into the protected schema 3 transport. If edge
returns 404/503 or is unreachable, the client may retry through the independently
authorized Convex route. Redirects, nonavailability HTTP statuses, cancellation
and digest failures are not accepted or retried as valid content.

### Production edge preparation (not activated)

The production pair is exactly `https://giddy-ox-648.eu-west-1.convex.site`
and `https://content.hadithly.app` (the intended new first-party content
hostname; availability and TLS are not established here). It is not an alias
for the Dev Worker. Create a separate production Worker path and bind it to
the approved private production corpus bucket before an authorized cutover.
Never point the Dev Worker, account tokens or bucket at the production route.

Use the same R2 and account-only Convex flags below, plus the edge flag and
`HADITHLY_LAYERED_EDGE_PRODUCTION_ENABLED=true` on the exact production Convex
deployment and its paired Worker. All must be explicitly approved and configured;
the additional production flag defaults off. Worker `CONVEX_SITE_ORIGIN` and
`EDGE_ORIGIN` must match the compiled pair; it rejects mixed or attacker
origins before forwarding any bearer token or reading R2. Retain the Convex
artifact route as an independently authorized fallback during rollout.

A released native build still requires its correct production Clerk SDK key
for `clerk.hadithly.app`. Gate the transport with an exact, independently
reviewed 64-hex cohort fingerprint (a build approval marker, not a credential or
a grant):

| Build | Explicit configuration |
| --- | --- |
| iOS Release | `HADITHLY_LAYERED_EDGE_PRODUCTION_ENABLED=YES`, `HADITHLY_LAYERED_EDGE_PRODUCTION_SITE_ORIGIN=https://giddy-ox-648.eu-west-1.convex.site`, `HADITHLY_LAYERED_EDGE_PRODUCTION_COHORT_APPROVAL=<reviewed fingerprint>` |
| Android publishable Release | `-PhadithlyLayeredEdgeProductionEnabled=true`, `-PhadithlyLayeredEdgeProductionSite=https://giddy-ox-648.eu-west-1.convex.site`, `-PhadithlyLayeredEdgeProductionCohortApproval=<reviewed fingerprint>` |

Debug, local QA, automation, TestFlightBeta (Dev), debug-signed release and
wrong-issuer builds cannot opt into the Production path. Omit all production
edge settings for an ordinary build. The fingerprint is not shipped.
This transport flag is separate from the existing protected schema 2 build
setting. No publication pointer, public grant, collection right, AI processing
scope or account invitation is added by this code. The production route remains
available only to a current, authorized account with exact manifest grants;
ordinary public/guest distribution requires its own reviewed rights and rollout.

Before any production cutover, establish actual schema 3 Dev evidence using
one explicitly approved edition and two isolated test accounts. Stage immutable
objects with verified R2 SHA-256 and pin base and translation grants; never
overwrite old objects just to make their checksums eligible. Verify on each
native platform that online cold and repeated warm read, exact range and
conditional requests, a binary search index chunk, offline install and airplane
mode reopen return verified bytes. Verify wrong-account, revoked and expired
grants fail before R2 access; test a permitted fallback on an unavailable route,
invalid checksum handling, wrong-origin denial, and disabled feature flags.
Do not expose public R2 URLs, enable shared caching, or log authorization headers.

Measure the same ten-page and offline-install workload with proxy and direct
edge in the authorized Dev cohort; capture Convex request counts, DB read
bytes, HTTP action transfer and execution time, R2 GET/HEAD counts and bytes,
and native transferred bytes separately, including cold/warm plus idle
controls. Confirm that the 204 route returns no object body. The earlier
schema 2 Dev origin rehearsal and mocked edge contract are not live schema 3
acceptance. No hosting price, bill or production activation is inferred from a
mock test.

### Bounded artifact membership (optional, account-only)

The direct edge and the Convex proxy share the same protected artifact
authorization query. For sufficiently large manifests, an operator can opt
into its compact, immutable artifact-membership proof. This avoids reading
one or two full manifest documents for every Arabic/translation object.
It does not cache grants, omit source checks, or skip search-index approval.
The global object registry alone is never membership evidence.

The projection is created **only in the verified activation transaction**.
The existing activation verifies registered objects, and hosted R2 activation
verifies actual object bytes and the activation receipt. The projection binds
the exact immutable manifest digest, release ID, publication, and anchor grant
and its activation-time expiry. An SHA-256 first-hex-digit bucket contains at most 128 exact object receipts;
each bucket has its own verified digest. The authority contains at most 16
bucket digests. The compact path still consults live grant, license, reader
identity, invitation generation, active Arabic and translation pointers, and
the immutable object registry. Search chunks retain their independent
current grant and withdrawal checks. Missing or invalid proof for an
expected bucket denies that artifact before R2 is read.

Only the current primary Arabic, translation or translated-outline pointer
slot can use a compact authority. Old writers already clear these pointers
when they withdraw, expire or renew their active release, so a stale proof
cannot bypass the original full-row authorization even if its epoch was
accidentally reused. Historical and alternate-edition access always checks
the full release authority, preserving any still-valid direct or invited
grants. Expired compact anchor receipts also fall back, including expiry
and same-edition reactivation by a pre-projection writer. Live grant and
license reads remain mandatory.

This optimization is separately off by default. On an independently approved
hosted test deployment, set
`HADITHLY_LAYERED_ARTIFACT_AUTHORITY_ENABLED=true` and
`HADITHLY_LAYERED_ARTIFACT_AUTHORITY_EPOCH=<new unique 64-hex rollout revision>`.
Explicitly re-run verified activation for the chosen active R2 edition(s)
to materialize the proof, including the matching translation. For missing
projections, oversized buckets and small manifests that cannot benefit, the
original full-manifest authorization remains available. The projection is
only written if its serialized size plus the largest bucket is under 75% of
the immutable manifest size. Every publication lifecycle transition clears
its prior compact authority in the same database transaction. The grant
renewal path has no compact authorization until verified activation succeeds
with the new grant. Live license changes, grant revocation and expiry
continue to deny immediately without waiting for any materialization.

Rollback: turn the compact flag off before rolling back this code or
restoring an older database snapshot. Rotate the epoch before re-enabling
after rollback, deploy revision change affecting these writes, or restore.
The active-pointer and expiry checks are additional defenses, not permission
to bypass this rollout procedure. Re-verify activation and query parity in
the new epoch; do not reuse an older
authority projection. Epoch mismatches deliberately use the full authoritative
manifest path. The direct-edge feature is independent and can remain off or
be rolled back separately.

Each benefiting release adds one compact authority and at most 16
bucket records in the verified activation transaction. Buckets are immutable
digest/size metadata, not passage copies; invalidation deletes the authority,
and the bounded immutable buckets can be reused on exact renewal. A retired
authority cannot authorize through its buckets. Small editions avoid the
projection writes. This trades bounded one-time writes and metadata storage
for smaller repeated authorization reads; it does not reduce the number of
necessary live rights checks or R2 object transfers.

Local synthetic evidence: for a 50-shard Arabic fixture, the full release
document serialized to 21,643 bytes, compared with 3,502 bytes for the selected
authority, one membership bucket and its bounded active pointer (84% less
serialized input for this fixture, not a billed-byte measurement). The invited
translation authorization used two full release indexed queries on the
original/epoch-mismatched path versus zero full release queries/GETs, one
membership bucket and two additional bounded pointer reads on the compact
path, returning an identical receipt. The R2 mock confirms a full
and range response each performs one object GET; 204 authorization, wrong
account, withdrawal, and corrupted bucket cause no object read. Tests also
exercise current invited grants, expiry, replaced/reinstated active pointers,
independent search approval, dormant renewal with a new grant, and old-writer
primary and alternate withdrawal with a same-epoch stale projection. The
feature has not been activated or measured on a hosted deployment.

### Private R2 staging configuration

Configure the selected hosted Convex deployment with
`HADITHLY_LAYERED_CONTENT_ENABLED`, `HADITHLY_LAYERED_HOSTED_ACCOUNT_ONLY`,
and `HADITHLY_LAYERED_R2_ENABLED` set to `true` for the acceptance window.
Set `HADITHLY_LAYERED_R2_ACCOUNT` and `HADITHLY_LAYERED_R2_BUCKET` to the
existing account and private bucket. Set the bucket-scoped read-only
`HADITHLY_LAYERED_R2_ACCESS_KEY_ID` and
`HADITHLY_LAYERED_R2_SECRET_ACCESS_KEY` in Convex's secret configuration.
Supply the corresponding account and bucket to the staging command with a
separate temporary upload credential in
`HADITHLY_LAYERED_R2_UPLOAD_ACCESS_KEY_ID` and
`HADITHLY_LAYERED_R2_UPLOAD_SECRET_ACCESS_KEY`.
For temporary S3 credentials set the session token in
`HADITHLY_LAYERED_R2_SESSION_TOKEN` or `HADITHLY_LAYERED_R2_UPLOAD_SESSION_TOKEN`
respectively. Scope the credentials to the corpus object prefix.

```sh
node scripts/content/stage-layered-release.mjs --backend "$backend" \
  --deployment "$deployment" --cloud-url "$cloud_url" \
  --manifest "$private_manifest" --grant "$approved_account_grant"
```

The upload creates the object only if its digest-named key is absent. The
staging action verifies the exact bytes in either case. Pass `--existing-r2`
to register publisher artifacts already uploaded and verified in the bucket.
Translation alignment
receipts still upload to Convex using `--arabic-release` and `--review`.
Call `layeredContentAdmin:activateHostedLayer` with the staged release ID and
expected active manifest SHA-256 to activate or roll back R2-backed editions.
The action verifies the R2 bytes again before the atomic pointer switch.
Measure Convex transaction, outbound transfer and R2 object activity against
the available quotas before adding editions.

## Renew an expired private QA grant

Use `layeredContentAdmin:renewExpiredLayerGrant` with the exact manifest SHA-256, the expected prior grant ID and a new expiry within 24 hours. This copies the prior account and verified license, and refuses revoked grants and withdrawn releases. The renewed release is dormant. Run the ordinary scoped activation to verify the same stored artifacts and schedule the new expiry. Clients that saw the earlier expiry must establish a fresh Reader session before the renewed acceptance run.

## Portable exact-edition search indexes

Register a derived search index against the exact layer manifest that supplied its source text. The operator first runs the existing staging command with `--search-index`, `--approve-search-manifest` and `--search-permission`. It rebuilds the approved edition from its verified corpus shards, checks the SQLite integrity and edition metadata, and requires the exact derived digest. That step records the digest, current grant and publisher permission evidence. A separate invocation with `--search-index` stages bytes against that approval. A search index is immutable for that layer. Download uses the existing artifact endpoint and the same Arabic and translation grants. Search-only withdrawal leaves ordinary Reader artifacts accessible.

One index can contain up to 32 MiB, delivered in blocks of at most 2 MiB. The receipt records the full index digest and ordered block digests. Clients can verify each block and the assembled file before opening it read-only. The registry checks access by exact digest and does not add a Search lookup to ordinary passage requests. An index can only be discovered through a separate search selection request.

After renewing a corpus grant, rerun the approval command with the same
verified search receipt and permission reference. Run the staging command
again to verify the stored blocks against the renewed grant. A withdrawn
index stays withdrawn.

## Sunnah.now migration candidates

Use the seven archive files from the [HAD-41 snapshot](evidence/HAD-41/README.md#reproduce-the-audit).
The adapter checks the archive hashes against the existing inventory before
reading the publisher's ordered `hadith.json` members.

```sh
python3 -B scripts/content/ingest_sunnah_now.py "$sunnah_archives" "$private_output" \
  --min-app-version "$candidate_app_version"
python3 -B -m unittest discover -s scripts/content -p 'test_ingest_sunnah_now.py'
```

The seven Arabic layers keep the current collection slugs and use the source's
volume order, volume-scoped chapter IDs, Arabic chapter headings and record
numbers. The English Bukhari layer binds to that exact Arabic release. It
renders the source narrator and passage on separate lines. Bukhari #6857 has
no English passage. Nasa'i #4485 and #5045 have blank Arabic text and stay out
of the Arabic layer. The archive pins retain the original fields.

The private migration files list candidate links between the original
provider address and the new layered ID. They also retain every source chapter
title by locale and the records that carried it. Verify localized Contents
parity and compare the candidates with the existing link, Saved and Continue
targets before recording any reviewed alias or switching the legacy Reader.
The English edition also has a separate alignment candidate file. Run
independent alignment verification before adding the review reference
required by the staging action.
The generated manifests carry unverified delivery terms. Bind the exact Arabic
and English rights, attribution and scope before issuing grants. Check the
three-environment download, update and rollback in [HAD-17](https://linear.app/hadithly/issue/HAD-17).

## Measured local workload

The replay on isolated anonymous Convex used 7,277 Arabic passages in two volumes, 1,455 English translations and 428 Russian translations. Two synthetic accounts exercised audience boundaries with verified JWTs. The measurement uses identity encoding and a cold client object cache for the English install. The Russian switch starts with the same client's verified Arabic objects.

| Reader operation | Manifest payload | Manifest document reads | Manifest database bytes | Object GETs | Object transfer |
| --- | ---: | ---: | ---: | ---: | ---: |
| Cold Arabic and English | 11,809 bytes | 8 | 13,527 bytes | 66 | 8,155,921 bytes |
| Switch to Russian | 11,776 bytes | 8 | 13,527 bytes | 32 | 217,809 bytes |

Each operation used one client manifest call. The switch reused all 34 Arabic objects. The 98 separately authorized object GETs across both operations incurred 584 metadata document reads and about 1.10 MB of database I/O in the local transport. The exact manifest queries did not read file storage. In production sizing, keep the cheap manifest path distinct from the measured local artifact proxy and verify edge authorization before using shared caching.

The three initial layer stages wrote 142 documents and about 508 KB of logged database write I/O. They retained 470 KB of new metadata before index overhead, including 32 locator buckets totaling 431 KB with a 16.7 KB largest bucket. The local SQLite B-trees that back indexes grew by 221,184 bytes including physical page allocation, which is specific to this local backend. There were 98 unique public-contract objects and two private alignment receipts, with 9.14 MB of uploaded bytes. Three activation transactions read 186 metadata documents while rechecking retained objects. No provider calls or paid usage were measured.

The same journey replays an Arabic revision change, a translation-only revision change, rollback, expiry and withdrawal, a 19-entry catalog with an empty filtered first page, and v2 coexistence plus legacy URL, Saved and Continue isolation. The private HAD-61 build validated 1,903 passages and confirmed that the unverified Muwatta license could not issue a grant. Local I/O is evidence for bounds and comparison. Hosted billing, CDN hit rates and native schema 3 behavior are outside this measurement. [Convex transaction limits](https://docs.convex.dev/production/state/limits) · [Cloudflare R2 pricing](https://developers.cloudflare.com/r2/pricing/)

## 5D.3 native handoff

1. Both clients can explicitly request schema 3 through `layeredContent:listLayeredCatalog` and `getLayeredManifest`. Parse an empty filtered page using its continuation cursor. Keep schema 2 catalog and Reader entry points available while schema 3 adoption is staged.
2. Ask for one exact locale. The response returns the authorized Arabic base, an optional authorized translation, each layer's own expiry, the exact Arabic content digest and the artifact path prefix. A null translation represents unavailable exact-locale content. When waking a pinned install, call `getLayeredInstalledAccess` with its exact digests. Preserve Arabic if the response denies only the translation.
3. Fetch `/content/layered/{arabicManifestSHA256}/{layerManifestSHA256}/{objectSHA256}` on the Convex site origin paired with the configured query origin, forwarding the verified session token only to those origins for account-bound content. Cache verified Arabic objects by digest across locale switches. Use whole-shard verification and local caching for normal reading. The range adapter reads a bounded whole stored object before slicing. Use range requests for occasional seek or resume in verification.
4. Call `locateLayeredPassage` for exact canonical or reviewed edition or legacy targets. The result identifies an Arabic index digest, volume, zero-based shard and row, and optional local Saved reference. A missing alias leaves the existing legacy target and normalized Continue offset eligible for the existing Reader path. Do not synthesize aliases from printed numbers, register provisional Samt mappings or write new user state until native acceptance.
5. Verify on both platforms from signed-out cold first open through locale switch, offline restart, expiry, pause and resume, withdrawal, rollback and a retained legacy Saved and Continue path. This slice validates backend contracts and the existing native quality suites. Complete native schema 3 and hosted delivery acceptance with real source editions under the [corpus development policy](evidence/HAD-57/README.md#development-and-release).
