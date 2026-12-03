"""Prepare pinned mhashim6 vocalized Arabic editions for local schema 3 validation."""

import argparse
import csv
from io import BytesIO, TextIOWrapper
import json
from pathlib import Path
from zipfile import ZipFile

from ingest import digest, encode
from ingest_layered import build_arabic, private_output, require

AUDIT = Path(__file__).resolve().parents[2] / "docs/evidence/HAD-57/coverage.json"
COLLECTIONS = {
    "Maliks_Muwataa": ("muwatta", "Muwatta Malik"),
    "Musnad_Ahmad_Ibn-Hanbal": ("musnad-ahmad", "Musnad Ahmad"),
    "Sahih_Al-Bukhari": ("bukhari", "Sahih al-Bukhari"),
    "Sahih_Muslim": ("muslim", "Sahih Muslim"),
    "Sunan_Abu-Dawud": ("abu-dawud", "Sunan Abi Dawud"),
    "Sunan_Al-Darimi": ("darimi", "Sunan al-Darimi"),
    "Sunan_Al-Nasai": ("nasai", "Sunan an-Nasa’i"),
    "Sunan_Al-Tirmidhi": ("tirmidhi", "Jamiʿ at-Tirmidhi"),
    "Sunan_Ibn-Maja": ("ibn-majah", "Sunan Ibn Majah"),
}


def project(archive, member, collection_id, title, pin):
    with archive.open(member) as binary, TextIOWrapper(binary, encoding="utf-8-sig", newline="") as text:
        rows = list(csv.reader(text, strict=True))
    require(rows, f"Empty Arabic file for {collection_id}")
    column_count = len(rows[0])
    require(column_count in (2, 3), f"Unexpected column count in {collection_id}")
    book_id = "source-book"
    passages = []
    commentary_count = 0
    for row in rows:
        require(len(row) == column_count, f"Inconsistent column count in {collection_id}")
        number, body = row[:2]
        require(number.isascii() and number.isdecimal() and body.strip(),
                f"Missing numbered Arabic passage in {collection_id}")
        if column_count == 3 and row[2].strip():
            commentary_count += 1
        passages.append({
            "canonicalId": f"{collection_id}-{number}", "sourceRecordId": number,
            "text": body, "bookId": book_id,
            "printedNumbers": [{"scheme": "mhashim6", "label": number}], "grades": [],
        })
    revision = pin["version"]
    source_url = "https://github.com/mhashim6/Open-Hadith-Data/blob/" + revision + "/" + member.split("/", 1)[1]
    return {
        "edition": {
            "editionId": collection_id, "sourceUrl": source_url, "revision": revision,
            "publisher": "mhashim6 Open Hadith Data", "snapshotSHA256": pin["sha256"],
        },
        "license": {
            "sourceKey": collection_id, "sourceName": "mhashim6 Open Hadith Data",
            "sourceUrl": source_url, "terms": {"kind": "unverified"},
        },
        "passageOrder": "source",
        "volumes": [{
            "id": "source-sequence",
            "outline": [
                {"kind": "volume", "id": "source-sequence", "title": "Source sequence"},
                {"kind": "book", "id": book_id, "title": title},
            ],
            "passages": passages,
        }],
    }, commentary_count


def build(path, output, min_app_version):
    coverage = json.loads(AUDIT.read_bytes())
    source = next(source for source in coverage["sources"] if source["id"] == "mhashim6")
    (pin,) = source["artifacts"]
    with path.open("rb") as recorded:
        data = recorded.read(pin["bytes"] + 1)
    require(len(data) == pin["bytes"] and digest(data) == pin["sha256"],
            "Archive differs from the HAD-57 pin")
    receipt = {"revision": pin["version"], "archiveSHA256": pin["sha256"],
               "upstreamSourceIds": source["upstream"], "editions": {}}
    with ZipFile(BytesIO(data)) as archive, private_output(output) as directory:
        for parent, (slug, title) in COLLECTIONS.items():
            collection_id = "mhashim6-" + slug
            matches = [member for member in archive.namelist()
                       if f"/{parent}/" in member and "_mushakkala" in member and member.endswith(".utf8.csv")]
            require(len(matches) == 1, f"Missing exact vocalized member for {collection_id}")
            (member,) = matches
            edition, commentary_count = project(archive, member, collection_id, title, pin)
            manifest = build_arabic(edition, directory / collection_id, collection_id=collection_id,
                                    collection_name=title, min_app_version=min_app_version)
            receipt["editions"][collection_id] = {
                "member": member, "arabicPassages": manifest["passageCount"],
                "manifestSHA256": digest(encode(manifest)),
                "separateCommentaryRowsRetainedInArchive": commentary_count,
                "sourceVolumeAndChapterMetadata": False,
            }
        (directory / "receipt.json").write_bytes(encode(receipt) + b"\n")
    return receipt


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path, help="pinned HAD-57 mhashim archive")
    parser.add_argument("output", type=Path, help="new private directory outside all Git worktrees")
    parser.add_argument("--min-app-version", required=True)
    args = parser.parse_args()
    print(json.dumps(build(args.archive, args.output, args.min_app_version), indent=2))


if __name__ == "__main__":
    main()
