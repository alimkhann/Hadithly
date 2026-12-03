# HAD-61 Samt Arabic preparation

The local validation edition is Muwatta Malik, Yahya recension, from Samt v0.1.0. The release uses Muhammad Fu'ad Abd al-Baqi's edition, Shamela 1699. The work is outside the seven current Sunnah.now Reader collections. The bundle uses the existing v2 pack, chunks and byte-range index. It is a local validation artifact with an unverified delivery license. The staging tool rejects it. [HAD-61](https://linear.app/hadithly/issue/HAD-61) · [Samt release](https://github.com/samt-qa/open-hadith-data/releases/tag/v0.1.0)

## Source and rights

The release tag resolves to `ffffa854216bf2d0e34d20cdf5c6497f2deb3157`. The archive and separate manifest match the [HAD-57 ledger](evidence/HAD-57/coverage.json). The embedded manifest matches the separate manifest byte for byte. The selected gzip member matches the publisher's manifest.

| Checked input | Bytes | SHA-256 |
| --- | ---: | --- |
| Samt release ZIP | 224,668,402 | `7d3a5f32f9a509affbb6921b8bbeaf589261e844a1e9db2a2779ea7797f20d7d` |
| Samt manifest | 12,661 | `efa8d19ca1edbe362a2c9ba7d65ab89bc53f30c05c4febc5eed79cd6875f9a33` |
| `jsonl/malik.jsonl.gz` | 493,311 | `71dcd06293bd9b64e8b4891e51ad3b5d9a7e1030ea2647592ec46f70957c098c` |
| Turath snapshot of Shamela 1699 | 2,442,960 | `3a9e16d3fde34cacb16e27a0d6c25e98b8b1760469c332e205f50bbc0e5e398c` |
| Turath snapshot of independent Shamela 28107 witness | 5,882,139 | `360bbd020b06b3183825c7d248152deee3063f56830461fcc78f06f1e6ef3f80` |
| HAD-41 Fawaz Arabic witness, revision `df57907be35291c91ad6a6691180e22ca9920784` | 2,008,602 | `8bcc8001df35cfff1697f792d99d9fa5a865e7d89734ff8a77bd49d12f7465b7` |

Samt identifies the classical matn and isnad as public domain. Its CC BY 4.0 grant covers Samt's record structure, collation, documentation and fixes. Credit open-hadith-data by samt-qa and identify the Hadithly packaging and field selection. The grant excludes modern editors' footnotes, grades, vocalization and numbering. Keep original edition numbers, alternate references and page locations in the private `edition-references.json` receipt. The bundle includes source attribution, exact unvocalized narration text, separate search text, books and chapters, the attributed Samt split method and confidence, verse references and correction provenance. Samt confidence describes the isnad/matn split. Grade arrays are empty. The upstream source files and Fawaz witness are comparison inputs. Display and offline redistribution require an affirmative grant for the exact artifact and audience. [Samt license](https://github.com/samt-qa/open-hadith-data/blob/ffffa854216bf2d0e34d20cdf5c6497f2deb3157/LICENSE-DATA.md) · [Samt provenance](https://github.com/samt-qa/open-hadith-data/blob/ffffa854216bf2d0e34d20cdf5c6497f2deb3157/PROVENANCE.md) · [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/legalcode.en)

For supplementary editions, run `python3 -B scripts/content/ingest_samt_layered.py "$SAMT_DOWNLOADS" "$PRIVATE_OUTPUT"` with the pinned HAD-57 downloads and a new output directory. Pass repeated `--collection` options to build specific editions. The schema 3 writer retains Samt's source order, volumes, distinct edition identities, and headings present in the passage export. Delivered records use opaque IDs because the export IDs can embed modern print numbers. Headings that exceed the client limit use their source ordinal in Contents, with the complete heading in the private inventory. The inventory also records blank or malformed source IDs. Keep the pinned raw archives as the source for original numbering and modern fields. Use the existing Muwatta workflow and its separately verified outline for the Yahya recension.

## Structural validation

- Read back all 1,903 source rows in order. Volume 1 has 982 and volume 2 has 921. The bundle preserves 61 books, 655 named chapters represented by narrations and one narration without a chapter. Samt's source extraction documents 701 chapter headings including headings without narration rows. Whole-edition Contents with those headings requires separate evidence and a contract that represents them.
- Retained 71 unnumbered narrations and five repeated printed numbers within their respective books, with six extra occurrences at those numbers. The pinned export has no blank Arabic passages. The readback compared Arabic UTF-8 bytes, hierarchy, metadata, byte-range membership and the original edition references across all rows.
- Preserved the single Samt correction with its named Shamela 28107 witness. The uncorrected phrase occurs in the pinned base. The corrected phrase occurs in the pinned witness and the Samt release. [Samt extraction report](https://github.com/samt-qa/open-hadith-data/blob/ffffa854216bf2d0e34d20cdf5c6497f2deb3157/reports/malik-AB-report.md) · [Samt witness report](https://github.com/samt-qa/open-hadith-data/blob/ffffa854216bf2d0e34d20cdf5c6497f2deb3157/reports/malik-W28107-report.md) · [Correction decision](https://github.com/samt-qa/open-hadith-data/blob/ffffa854216bf2d0e34d20cdf5c6497f2deb3157/decisions/source-fixes.json)

## Identity comparison

The adapter assigns a provisional UUID to each Samt edition-qualified record. Numeric v2 addresses are export row ordinals for this private build. Keep them out of durable public links, Saved and Continue across revisions. The private receipt keeps exact source IDs and distinguishes repeated printed numbers. The candidate list establishes zero identity mappings.

The pinned Fawaz comparison found zero verbatim matches and 1,450 unique normalized exact matches. Of those, 27 share the same Fawaz global number, 1,372 have different printed numbers, and 51 are unnumbered in Samt. All 1,450 match the corresponding book, and 628 also share the book-local number. There are 453 Samt rows without a normalized exact match. Nine Samt rows match a join of two adjacent Fawaz rows. Twelve Samt pairs match one Fawaz row. No normalized exact comparison produced competing matches in this edition. Samt's broader collation flags 85 rows against Fawaz and 101 against Shamela 28107 for merged alignments. Keep these review candidates separate from the narrower exact probes. [HAD-57 comparison method](evidence/HAD-57/REPRODUCE.md#passage-comparison)

For the existing catalog, the HAD-41 Bukhari replay checked link resolution, Saved identity and semantic Continue after re-ingestion and layout change. The HAD-56 change accepts the Muslim introduction at ID 0. Bukhari remains a comparison control for ambiguity and segmentation. HAD-57 found that Samt Bukhari #512 matches Sunnah.now #503 and #970, and Samt #402 matches the join of #397 and #398. [HAD-41 replay](evidence/HAD-41/README.md#reproduce-the-audit) · [HAD-57 findings](evidence/HAD-57/README.md)

## Local sizes

| Artifact | Decoded bytes | Compressed bytes |
| --- | ---: | ---: |
| Pinned edition JSONL | 4,408,549 | 493,311 |
| v2 pack | 6,662,611 | 577,163 |
| v2 byte-range index | 544,767 | 227,239 |
| 1,903 v2 chunks | 7,596,493 | 2,662,634 |

The pack's gzip size is a local measurement. The existing byte-range installer consumes its 6,662,611 identity-encoded bytes. The largest chunk was 35,643 decoded and 5,735 compressed bytes, measured independently across the chunks. These are filesystem measurements. No Convex reads, transfer billing or CDN usage was measured.

## Reproduce

Use Python 3.12 and an artifact directory outside Git. Restore only the two Samt files through the [existing downloader](evidence/HAD-57/REPRODUCE.md). Use fresh output directories for both builds.

```sh
had61=/absolute/path/outside/git/HAD-61
umask 077
python3 -B docs/evidence/HAD-57/download.py "$had61/input" --source samt
python3 -B scripts/content/ingest_samt.py "$had61/input/graph" "$had61/first"
python3 -B scripts/content/ingest_samt.py "$had61/input/graph" "$had61/second"
diff -qr "$had61/first" "$had61/second"
python3 -B -m unittest discover -s scripts/content -p test_ingest_samt.py
```

The tested Python 3.12.16 runs yielded 1,909 identical files. The pack SHA-256 is `db30fbdf6939265c432a33485590d27254b927ec5f3bf9aa283d9b7287e83708`. The decoded index SHA-256 is `684ba0a8b4958587188509d09016c996e89625e6e4075857f497fa2c946bbc7f`. Review the local validation and identity receipts without exporting the source files.

## HAD-66 integration

1. Keep the private adapter's exact Arabic, order, volume location, edition provenance and correction decisions as inputs to the existing v2 release pipeline. Decide how the registry represents true volume IDs, book and chapter membership, empty headings and bounded indexed volume shards. Use content digests for immutable versioning and a real edition identity register for stable routes. Test a collection with at least 7,277 entries and catalog traversal past an empty filtered page.
2. Authorize each Arabic and translation edition separately. Bind each locale overlay to its exact Arabic edition, revision and approved canonical members. A selected locale download fetches its own shards plus the required shared Arabic once. Missing translations remain missing. Leave unreviewed split, combined and many-to-many references outside the identity register.
3. Extend Convex grant checks and the existing manifest and installer together. Retain expiry, atomic activation, last-known-good rollback and withdrawal. Use the HAD-63 transport under the [corpus development policy](evidence/HAD-57/README.md#development-and-release). Keep Saved IDs in the deployment-local reference layer, keep existing legacy routes and anchors, and exercise both apps through cold open, Contents, exact link, Saved, Continue, selected-language offline, correction and withdrawal. Measure bytes, reads and requests with the same journey on both apps. [HAD-66](https://linear.app/hadithly/issue/HAD-66) · [HAD-63](https://linear.app/hadithly/issue/HAD-63)

The current native checks require volume ID `1`, delivery rights and a nonempty grade array. The Arabic validation bundle records actual volume IDs, private scope and absent grades. Native rendering and install acceptance for this edition belong to the contract work above.
