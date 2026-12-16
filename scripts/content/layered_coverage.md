# Count aligned members and publisher metadata

Run from the repository root. Keep the manifests, source files and reports
in a private directory outside Git.

```sh
python3 scripts/content/ingest_sunnah_now.py "$ARCHIVES" "$OUTPUT" --min-app-version 0.1.0
python3 scripts/content/layered_coverage.py "$ARABIC_MANIFEST" "$TRANSLATION_MANIFEST" > "$REPORT"
```

The importer checks each v0.1.1 archive against its HAD-41 pin. It takes
the original and translation from one record in one collection. Publisher
language code `al` maps to `sq`. A missing or blank Arabic body excludes that
record from alignment. A narrator alone cannot fill an omission.

Each locale directory includes `narrators.json`. Its byte lengths address
the UTF-8 prefix of the exact translated passage by source ID. When present,
one newline separates that prefix from the unchanged body. The manifest
and snapshot digests identify the source. The alignment files are review
candidates. Staging requires a separate reviewed receipt and grant.

The coverage command checks the index, pack bytes, source group and canonical
membership in order. It keeps editions separate. Each count uses the pair
of volume and book IDs within one Arabic content digest. A numeric section,
category or selected appendix retains its own scope. Complete means every
usable member of that group has text in this pack. Partial means some do.
Unavailable means none do. Omit the translation path for an unassessed base.

Grade counts describe the Arabic source. Multiple labels record differing
strings on a passage, without deciding which assertion applies. An unknown
classification can carry a named grade. An empty array supplies no grade.
Translated chapter counts measure separate verified title objects. They
exclude titles found only in source archives.

These are prepared counts. Generated text, license eligibility, active
pointers and public release require separate evidence. A denied or expired
pack remains ineligible regardless of its aligned count. Never add counts
from two alternate packs to estimate distinct members.

Use the [source comparison](compare_source_editions.md) to check the scoped
capture against the dump before selecting a revision. A single comparison
leaves recurring drift detection, notification and recovery untested.
