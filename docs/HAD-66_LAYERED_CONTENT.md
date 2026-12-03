# HAD-66 5D.1 · Multi-volume content contract

[HAD-66](https://linear.app/hadithly/issue/HAD-66) extends the versioned offline release pipeline to store the Arabic edition independently of each translation. The contract is shared by the publisher-side validator, the future Convex selection endpoint, and the future Swift and Kotlin decoders. Existing schema 1 and 2 endpoints, release artifacts, URL parsing and Reader storage retain their current wire contracts. Clients must explicitly opt in to schema 3 before Convex selects it.

## Identity and structure

- `collectionId` identifies a registered collection. The edition ID within it identifies a publisher edition. The edition revision and source snapshot SHA-256 identify exact input. Canonical passage IDs come from the approved collection register and are opaque to clients. A new order or revision does not assign new passage IDs. Use the pair of collection ID and canonical passage ID wherever a collection is not already in scope.
- The outline is an ordered stream of volume, book and chapter headings. A volume starts its first outline shard. Later shards for that volume continue its outline. A book or chapter that continues into another volume can repeat its same ID and definition. Empty headings have no passage members. A passage always belongs to a book and may have no chapter. A passage shard belongs to one real volume, and its one-based start position only determines reading order.
- Publisher record IDs and printed labels serve different purposes. The edition scopes `sourceRecordId`. Each `printedNumbers` entry supplies a numbering scheme and an original label. The enclosing edition, volume and book supply context. An empty array represents absent numbering. A number lookup may return several passages. Grade arrays carry only attributed publisher claims and may be empty.
- Review a route or publisher record before adding an exact alias. Legacy addresses retain the provider, slug and provider ID already used by Saved and Continue. Keep the existing URL, provider key and normalized offset when an alias is missing or ineligible. Crosswalks retain evidence and cardinality for exact, split, combined, variant and unresolved cases. Even an exact crosswalk does not change identity. A translation alignment review also identifies the exact target Arabic content digest. It cannot be inferred from a matching number or from the translation payload.

## Manifests, indexes and grants

- Each schema 3 `hadithly-offline-manifest` describes one Arabic base or one translation pack. The base carries outline and passage shard receipts. A translation carries only its own sparse rows and binds to the exact Arabic content digest and one Arabic index digest per shard. Multiple bounded translation shards can cover one Arabic shard. Verify every source row against an independently reviewed alignment in the Arabic edition before staging.
- An Arabic base with a book-only outline can declare `passageOrder: "source"`. Passage order stays in the exact order of the Arabic shards within each volume. The publisher can return to a previous book without repeating its Contents heading. Volume order and heading membership still apply. Without the field, passages follow the outline's book and chapter order. When present, the declaration is part of the Arabic content digest.
- Receipts use SHA-256 and decoded byte sizes. Canonical JSON is UTF-8, compact, with object keys sorted and array order preserved. A passage pack is a JSON array. Its separate index supplies ordered canonical IDs, zero-based byte offsets, record sizes and hashes. Offsets address identity-encoded pack bytes. Staging validates the framing and every row. The reader verifies the authorized receipt and each range it consumes against the index. Indexes and outlines can travel gzip-compressed. Digest and byte limits apply after decoding.
- The manifest cap is 128 KiB. Each layer can have up to 256 passage shards. Arabic can also have up to 256 outline shards. Each shard holds at most 512 rows. An index is capped at 128 KiB decoded, a pack at 2 MiB, a record at 256,000 bytes and an outline shard at 256 KiB. Readers and transport adapters must enforce the declared lengths while streaming, before decoding or allocating an oversized response. Shard boundaries are independent of identity.
- The Arabic content digest covers the edition and exact outline and passage shard receipts. A change to rights or presentation metadata can reissue a grant for the same Arabic bytes. The grant itself binds the exact full manifest digest and has a per-layer expiry. The current license must still match the authorized manifest, with affirmative display, redistribution and offline rights. Convex owns release and grant revocation, the active pointer, and audience eligibility. The pure planner takes that authoritative state and a set of already verified local digests. It supplies separate Arabic and translation receipts and the earlier expiry for a combined view. Translation expiry can leave Arabic readable through its own valid receipt. A cached object digest never confers access.
- Publish and roll back via compare-and-swap on the active pointer. Recheck the retained release, each grant and the exact required objects before switching. An expired, withdrawn or revoked release cannot roll back. Invalidate the affected local authorization at the next successful online refresh and stop use at its expiry while disconnected. Controlled delivery must check the relevant grant and audience before an edge cache hit.
- The optional deployment-local Saved reference shard uses one ordered array of IDs bound to one exact Arabic passage-index digest. The same bytes must not enter a public corpus object. Convex must verify an independently checksummed receipt from its storage and that every ID matches the canonical passage in the corresponding index slot. Shape validation alone cannot prove that mapping.

## Private hosted acceptance

Hosted Convex uses the same immutable schema 3 catalog and artifact service.
It requires both the layered-content switch and the hosted account-only switch.
An exact verified account grant is required for registration, activation,
catalog discovery, and downloads. Published loopback fixtures cannot be opened
on a hosted deployment under that switch. Hosted artifact requests use the
selected deployment’s HTTPS site and must include the verified account session.
Hosted catalog and access receipts identify the authorized account subject.
The ordinary iOS and Android apps keep hosted catalog and installed editions
under the deployment and subject. The Reader rechecks that subject before
using previously verified bytes. Signed-out readers retain their existing
local and legacy reading paths.

An isolated Cloud Development replay verified the ten immutable objects for
Samt Muwatta, the 1,903-passage Arabic edition. Guest and wrong-account access
were denied. The exact content passed complete reads, a range read, an ETag
read, and withdrawal. Standard hosted environments and ordinary native hosted
acceptance remain open.

## Fixture measurements

The reproducible fixture holds 7,277 Arabic passages over two volumes, 1,455 English translations and 428 Russian translations. Transport estimates use gzip for the indexes and outlines and identity encoding for packs. Bytes exclude manifest transfer unless stated. No client cache, source provider, or hosted service takes part in the measurement.

| Layer | Manifest bytes | Decoded indexes and outline | Objects | Estimated transfer bytes |
| --- | ---: | ---: | ---: | ---: |
| Arabic | 5,267 | 1,020,946 | 34 | 6,756,535 |
| English | 6,116 | 202,465 | 32 | 603,218 |
| Russian | 6,083 | 59,233 | 32 | 178,536 |

The largest Arabic index, pack and outline are 71,799, 450,271 and 313 bytes respectively. Across both translation layers the largest index is 14,337 bytes and the largest pack is 37,957 bytes. A cold Arabic-plus-English install transfers 7,359,753 object bytes across 66 requests. The manifests add 11,383 bytes before transport encoding. Adding Russian with verified Arabic already cached transfers 178,536 object bytes across 32 requests. Repeating Arabic for the second install would add another 6,756,535 bytes and 34 requests. The two locales plus Arabic use 98 distinct objects. One empty catalog page with 16 filtered candidates preserves its continuation and exposes the 17th through 19th entries on the second request. The existing v2 query scans at most 17 pointers and reads up to 48 release, grant and license rows per page.

The projected 5D.2 exact-layer selection is one indexed pointer and two reads each for the release, grant and license, with no passage content in Convex. The seven illustrative rows total 12,491 bytes using the Convex SDK document-size calculator, before additional query/index overhead. An exact passage locator with collection, Arabic digest, canonical ID, index digest and position is 305 bytes in the sample, or about 2.22 MB for 7,277 rows before index overhead. Measure actual transaction metrics and compare to compact locators in 5D.2 before selecting storage. A monolithic legacy-style Saved map for 7,277 synthetic 33-character IDs is 262,062 bytes and approaches the existing 300,000-byte limit. The largest equivalent map shard is 18,522 bytes. Even 512 maximum-width 64-character IDs fit the new 36,000-byte bound.

At the published R2 Standard Class B rate of $0.36 per million, 1,000 identical cold English installs would incur about $0.024 in Class B charges if every object GET reached R2 and requests were fully billable. The model excludes Workers charges, retries, cache hits, usage rounding and account allowances. Actual provider calls, CDN hit rate, live Convex I/O, bandwidth and billing were not measured. The Arabic fixture is an engineering payload and cannot predict a publisher edition's compression. [Convex limits](https://docs.convex.dev/production/state/limits) · [R2 pricing](https://developers.cloudflare.com/r2/pricing/)

The private HAD-61 replay compared original passage IDs and Arabic text against the pinned export and the verified v2 pack. The contract validator accepted 1,903 passages across two volumes, 61 books and 701 headings, including 46 empty chapters, with 71 unnumbered passages and five repeated book-local labels. The delivery grant check rejected that artifact. The replay did not register any mapping. The single-volume HadeethEnc pilot and expanded v2 build regenerated byte for byte.

## Reproduce

Use Node 22 and Python 3.12. The synthetic suite needs no credentials or publisher bytes.

```sh
npm ci --prefix backend
node scripts/generate-convex-api-local.mjs --bootstrap
HAD66_MEASURE=1 npm --prefix backend test -- --disableConsoleIntercept \
  layeredContent.test.ts contentReleases.test.ts canonicalLinks.test.ts
```

When the private HAD-61 artifact is available, use a new restricted directory outside Git for the local projection. Keep the projection and original source bytes on the authorized machine.

```sh
umask 077
python3 -B scripts/content/check_layered_samt.py "$had61_private" "$private_projection"
HAD66_LOCAL_STRUCTURE="$private_projection" npm --prefix backend test -- layeredContent.test.ts
```

## 5D.2 and 5D.3 handoff

1. **5D.2 Convex and ingestion.** Starting on verified main, use real source editions in the existing ingestion pipeline under the [corpus development policy](evidence/HAD-57/README.md#development-and-release). Retain the local synthetic regression suite. Reuse the release registry and grant checks with an explicit client schema capability, immutable layer pointers and independent expiries. Use bounded indexes for edition retrieval and exact canonical passage location. Keep HadeethEnc schema 2 clients working, scope the Saved overlay to its deployment, and test access rechecks, targeted withdrawal, compare-and-swap conflict and rollback. Keep the cursor independent of visible catalog rows. Measure the cold and cached Arabic-plus-English journey with actual Convex transaction metrics. Coordinate any later Worker delivery with HAD-63 and verify the exact rights, audience and budget before enabling it.
2. **5D.3 Native consumption.** Keep the existing Reader entry points and add schema 3 support to the native content stores. Use the same real edition and locale choices on iOS and Android. Verify the full outline, true-volume jumps, exact link, Saved and semantic Continue, then cold install, locale switch, offline restart, independent expiry, rollback and withdrawal. Preserve legacy paths and handle empty filtered pages by following a bounded cursor. Keep installed approved content separate from evictable cache. Index only eligible installed editions for [HAD-64](https://linear.app/hadithly/issue/HAD-64). Record native fixture parity as a regression result. Complete real-source acceptance on the targets in the corpus policy and record the device and language results.
