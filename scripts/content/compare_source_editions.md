# Compare API captures to publisher exports

Run from the repository root. This command reads local files only. It never
publishes content, changes grades or chooses a replacement edition.

## Sunnah.now

Use the HAD-56 authenticated, paginated book lists, not single-hadith responses.
The latter have returned the same passage for different collections. Supply
the original seven HAD-41 publisher archives. The script checks their byte
counts and SHA-256 pins before decoding.

```sh
python3 scripts/content/compare_source_editions.py --sunnah-now "$LIVE" "$ZIPS" 2026-11-30
```

The capture directory contains `requests.jsonl` and `<slug>-page-0001.json`
onward, including an empty terminal page. Each request receipt records
`file`, `path` (for example `/book/bukhari/hadith?page=1&pageSize=100`),
`status` and `bytes`. When a receipt supplies a `sha256`, a mismatch fails the
audit even if the new bytes are the same length. The page digest hashes the
concatenated binary SHA-256 digests in page order. A digest in the report
identifies the files read; it does not authenticate the historical capture.
Legacy HAD-56 receipts bind path, status and length only. The report labels
that case, partial coverage, and digest binding for every page separately.
The revision argument labels the capture, not today's API. Keep API captures,
manifests and audit output private.

## Other editions

Run `python3 scripts/content/compare_source_editions.py --manifest pairs.json`.
Supply one pair per publisher, collection and edition, including separate
language editions. Each side must independently declare the same identity.
Use exact file digests, paths relative to the manifest and distinct revision
labels as appropriate. Mark a snapshot complete only after checking source
identity and pagination against the provider. The script cannot verify these
attestations from unlabelled payloads. The report calls scope
`manifest-attested`, not publisher-verified. For Fawaz, set the pair-level
`fawazMetadataName` when the expected upstream value is known and stable.
The audit then requires that exact name on both sides. Several releases
can share that name; it does not replace the separate edition attestation.

```json
[
  {
    "provider": "fawaz", "collection": "bukhari", "edition": "ara-bukhari",
    "api": {"unavailable": "not_captured"},
    "dump": {
      "provider": "fawaz", "collection": "bukhari", "edition": "ara-bukhari",
      "revision": "REPLACE_WITH_COMMIT", "complete": true,
      "path": "ara-bukhari.min.json", "sha256": "REPLACE_WITH_SHA256"
    }
  }
]
```

- Fawaz uses the complete edition JSON, including section headings and
  references. The publisher record key is `hadithnumber` within this exact
  edition, never across editions or providers.
- `sunnah-com` takes a capture with `collection`, `books` and `pages[].data`.
  Arabic URN identifies a row. The audit compares translated URNs, bodies,
  chapter titles, grades and book titles, not just displayed numbers.
- Other providers need a JSON array of objects with `sourceRecordId` and
  comparable fields on both sides. Keep locale, reference, grade authority
  and scope explicit. Do not synthesize IDs from text or printed numbers.
- Set either side's `unavailable` to `not_captured`, `not_configured`,
  `unsupported` or `incomplete` instead of supplying a partial capture.

Fawaz also compares the edition title, all section titles and section ranges
separately. `metadataChanges` includes standalone sections without passage
rows; passage row counts stay unchanged. No title or range values are printed.

Exit 0 means all compared fields and common record order agree, 1 means
differences or unverified pairs, 2 means invalid input. Coverage counts
nonempty fields per row. Null values, blank strings and empty lists count
as absent. Nonblank text is exact, including diacritics. Arrays are compared
intact, so grade order, authority or scope changes are visible as conflicts.
Types must match as well: a boolean is not equivalent to the number 1.
Field names and source record IDs appear in the private report. Use stable
IDs and schema names only, not private text, keys or credentials.
The report shows up to five source IDs per changed field and category.
`$record` means the entire record is missing. Neither matching data nor a
missing grade implies a scholarly judgment. The comparison covers passage
rows and linked headings, not standalone titles without any passage.
