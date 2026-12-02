"""Prepare the pinned Samt Arabic edition for local artifact validation."""

import argparse
import gzip
import json
import re
import tempfile
import zipfile
from collections import Counter
from hashlib import file_digest
from pathlib import Path
from uuid import uuid5

from ingest import HERE, IDENTITY_NAMESPACE, digest, encode, write_bundle

REPO = HERE.parents[1]
LEDGER = REPO / "docs/evidence/HAD-57/coverage.json"
PUBLISHER = "samt-qa"
SOURCE = "https://github.com/samt-qa/open-hadith-data"
VERSION = "v0.1.0"
REVISION = "ffffa854216bf2d0e34d20cdf5c6497f2deb3157"
RELEASE = f"{SOURCE}/releases/tag/{VERSION}"
POLICY = f"{SOURCE}/blob/{REVISION}/LICENSE-DATA.md"
PROVENANCE = f"{SOURCE}/blob/{REVISION}/PROVENANCE.md"
SOURCE_COLLECTION = "malik"
COLLECTION_SLUG = "samt-muwatta-malik"
COLLECTION_NAME = "Muwatta Malik (Yahya recension)"
EDITION = "shamela-1699"
GENERATED_AT = 1795219200000
LICENSE_KEY = "samt-malik-local-assessment"
MEMBER = f"jsonl/{SOURCE_COLLECTION}.jsonl.gz"
EXPORT_PREFIX = f"open-hadith-data-{VERSION[1:]}/"
NARRATION_METADATA = (
    "text_plain", "isnad", "matn", "matn_method", "matn_confidence", "verse_refs",
    "corrected", "corrections",
)
EDITION_REFERENCES = ("id", "number", "numbers", "refs", "loc")
SOURCE_FIELDS = {*NARRATION_METADATA, *EDITION_REFERENCES, "collection", "edition", "kitab", "bab", "text"}
HARAKAT = re.compile(r"[\u0610-\u061a\u064b-\u065f\u0670\u06d6-\u06dc\u06df-\u06e8\u06ea-\u06ed\u08d3-\u08ff]")
SEARCH_FOLDS = str.maketrans("أإآٱىة", "اااايه", "ـ")


def verify_snapshot(path, receipt):
    with path.open("rb") as stream:
        if path.stat().st_size != receipt["bytes"] or file_digest(stream, "sha256").hexdigest() != receipt["sha256"]:
            raise ValueError(f"{path.name} differs from the HAD-57 pin")


def source_rows(raw):
    ledger = json.loads(LEDGER.read_bytes())
    source = next(item for item in ledger["sources"] if item["id"] == "samt")
    pins = {item["path"]: item for item in source["artifacts"]}
    for name in ("samt.zip", "samt-manifest.json"):
        verify_snapshot(raw / name, pins[name])
    manifest_bytes = (raw / "samt-manifest.json").read_bytes()
    manifest = json.loads(manifest_bytes)
    with zipfile.ZipFile(raw / "samt.zip") as archive:
        if archive.read(EXPORT_PREFIX + "manifest.json") != manifest_bytes:
            raise ValueError("Embedded Samt manifest differs from the pinned release manifest")
        compressed = archive.read(EXPORT_PREFIX + MEMBER)
    member = manifest["files"][MEMBER]
    if len(compressed) != member["bytes"] or digest(compressed) != member["sha256"]:
        raise ValueError("Samt edition member differs from the publisher manifest")
    decoded = gzip.decompress(compressed)
    rows = [json.loads(line) for line in decoded.splitlines()]
    if (not decoded.endswith(b"\n") or manifest["version"] != VERSION[1:] or manifest["vowels"] != "stripped"
            or len(rows) != manifest["counts"][SOURCE_COLLECTION]):
        raise ValueError("Unexpected Samt edition release, layer or record count")
    receipt = {
        "release": RELEASE, "revision": REVISION, "license": POLICY, "provenance": PROVENANCE,
        "archive": pins["samt.zip"], "manifest": pins["samt-manifest.json"],
        "member": {"path": MEMBER, **member, "decodedBytes": len(decoded)},
        "edition": manifest["editions"][SOURCE_COLLECTION],
    }
    return rows, receipt


def source_position(row, edition):
    if row.keys() != SOURCE_FIELDS or row["collection"] != SOURCE_COLLECTION or row["edition"] != edition:
        raise ValueError("Samt record contains unexpected fields or a different edition")
    if not re.fullmatch(r"malik:(?:[1-9][0-9]*(?:\.[0-9]+)?|u[1-9][0-9]*)", row["id"]):
        raise ValueError("Invalid Samt source ID")
    text = row["text"]
    if (not text.strip() or "\ufffd" in text or "\0" in text or HARAKAT.search(text)
            or " ".join(text.translate(SEARCH_FOLDS).split()) != row["text_plain"]):
        raise ValueError("Invalid Arabic display or search text")
    if any(part is not None and part not in text for part in (row["isnad"], row["matn"])):
        raise ValueError("The extracted isnad or matn is outside its narration")
    locations = row["loc"]
    if not locations or any(
        location.keys() != {"juz", "page"}
        or any(type(value) is not int or value <= 0 for value in location.values())
        for location in locations
    ) or len({location["juz"] for location in locations}) != 1:
        raise ValueError("Invalid page locations or narration spanning volumes")
    kitab, bab = row["kitab"], row["bab"]
    if any(group.keys() != {"n", "title"} or type(group["n"]) is not int for group in (kitab, bab)):
        raise ValueError("Invalid Samt book or chapter descriptor")
    if (kitab["n"] < 1 or not kitab["title"] or bab["n"] < 0
            or (bab["n"] == 0) != (bab["title"] is None)):
        raise ValueError("Invalid Samt book or chapter value")
    numbers = row["numbers"]
    printed = numbers["printed"]
    if (numbers.keys() - {"printed", "unnumbered"} or not isinstance(printed, list)
            or any(type(number) is not int or number < 1 for number in printed)
            or row["number"] != (printed[0] if printed else None)
            or bool(printed) == (numbers.get("unnumbered") is True)):
        raise ValueError("Invalid Samt edition numbering")
    if type(row["corrected"]) is not bool or row["corrected"] != bool(row["corrections"]) or any(
        correction.keys() != {"item", "witnesses"} for correction in row["corrections"]
    ):
        raise ValueError("Invalid Samt correction provenance")
    return locations[0]["juz"], kitab["n"], bab["n"]


def prepare_records(rows, receipt):
    edition = receipt["edition"]
    archive = receipt["archive"]
    if f"shamela-{edition['shamela_id']}" != EDITION:
        raise ValueError("Unexpected Samt base edition")
    records, edition_references, positions = [], [], []
    ids, books, chapters = set(), {}, {}
    for line, row in enumerate(rows, 1):
        position = source_position(row, edition)
        volume, book, chapter = position
        kitab, bab = row["kitab"], row["bab"]
        if row["id"] in ids or (positions and position < positions[-1]):
            raise ValueError(f"Duplicate identity or moved narration at Samt line {line}")
        if books.setdefault(book, kitab["title"]) != kitab["title"] or (
            chapters.setdefault((volume, book, chapter), bab["title"]) != bab["title"]
        ):
            raise ValueError(f"Inconsistent hierarchy at Samt line {line}")
        ids.add(row["id"])
        positions.append(position)
        canonical = str(uuid5(IDENTITY_NAMESPACE, f"samt:{EDITION}:{row['id']}"))
        number = str(line)
        records.append({
            "canonicalId": canonical, "provider": "local_dump", "collectionSlug": COLLECTION_SLUG,
            "collectionName": COLLECTION_NAME, "providerHadithId": number,
            "volumeId": str(volume), "chapterId": f"{book}.{chapter}", "arabicText": row["text"],
            "referenceDisplay": f"{COLLECTION_NAME} · Samt export row {number}",
            "authenticity": {
                "kind": "unverified", "normalizedGrade": "unknown", "claimScope": "hadith",
                "sourceLabel": "No grade supplied", "sourceName": PUBLISHER, "sourceUrl": RELEASE,
                "verificationMethod": "none",
            },
            "sourceEditions": {"ar": [{
                "text": None, "grades": [], "categories": [],
                "source": {
                    "publisher": PUBLISHER, "edition": EDITION, "version": VERSION,
                    "collection": SOURCE_COLLECTION, "number": number, "url": RELEASE,
                    "snapshotUrl": archive["url"], "snapshotSHA256": archive["sha256"],
                },
                "rights": {
                    "id": LICENSE_KEY, "display": False, "offline": False, "freeAccess": False,
                    "terms": POLICY, "policy": PROVENANCE,
                },
                "fields": {
                    "edition": edition, "kitab": kitab, "bab": bab,
                    **{key: row[key] for key in NARRATION_METADATA},
                },
            }]},
        })
        edition_references.append({
            "canonicalId": canonical, "sourceLine": line, "edition": EDITION,
            **{key: row[key] for key in EDITION_REFERENCES},
        })
    printed = Counter(
        (row["kitab"]["n"], number) for row in rows for number in row["numbers"]["printed"]
    )
    report = {
        "imported": len(records), "volumes": dict(Counter(str(volume) for volume, _, _ in positions)),
        "books": len(books), "namedChapters": sum(title is not None for title in chapters.values()),
        "withoutChapter": sum(chapter == 0 for _, _, chapter in positions),
        "unnumbered": sum(ref["number"] is None for ref in edition_references),
        "repeatedPrintedNumbersWithinBook": sum(count > 1 for count in printed.values()),
        "extraOccurrencesAtRepeatedNumbers": sum(count - 1 for count in printed.values()),
        "corrections": sum(row["corrected"] for row in rows),
        "withVerseReferences": sum(bool(row["verse_refs"]) for row in rows),
        "verseReferences": sum(len(row["verse_refs"]) for row in rows),
        "matnMethods": dict(Counter(row["matn_method"] for row in rows)),
        "matnConfidence": dict(Counter(row["matn_confidence"] or "unset" for row in rows)),
    }
    return records, edition_references, report


def build(raw, output):
    output = output.resolve()
    if output.exists() or any((parent / ".git").exists() for parent in output.parents):
        raise ValueError("Choose a new output directory outside Git worktrees")
    rows, receipt = source_rows(raw)
    records, references, report = prepare_records(rows, receipt)
    config = {
        "collectionSlug": COLLECTION_SLUG, "collectionName": COLLECTION_NAME,
        "generatedAt": GENERATED_AT, "sources": {"ar": {"version": VERSION}},
    }
    license_record = {
        "sourceKey": LICENSE_KEY, "sourceName": PUBLISHER, "sourceUrl": POLICY, "terms": {"kind": "unverified"},
    }
    with tempfile.TemporaryDirectory(dir=output.parent) as scratch:
        result = Path(scratch) / "result"
        result.mkdir(mode=0o700)
        write_bundle(result / "bundle", config, records, license_record, 1, expanded=True)
        (result / "validation.json").write_bytes(encode({
            **report, "source": receipt, "scope": "local-validation",
            "attribution": f"open-hadith-data by {PUBLISHER} ({SOURCE}) · CC BY 4.0 for Samt's contributions",
        }) + b"\n")
        (result / "edition-references.json").write_bytes(encode(references) + b"\n")
        result.rename(output)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("raw", type=Path, help="HAD-57 graph directory with the two pinned Samt downloads")
    parser.add_argument("output", type=Path, help="new local directory outside the worktree")
    args = parser.parse_args()
    build(args.raw, args.output)
