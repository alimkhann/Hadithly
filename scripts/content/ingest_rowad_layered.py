"""Build the reviewed Rowad Kazakh Nawawi pack from the pinned publisher HTML."""

import argparse
import runpy
from pathlib import Path

from ingest import digest, encode
from ingest_layered import (
    MANIFEST_BYTES,
    PACK_BYTES,
    arabic_content_digest,
    build_translation,
    load_json,
    private_output,
    read_object,
    require,
)

AUDIT = Path(__file__).resolve().parents[2] / "docs/evidence/HAD-57"


def packed_rows(manifest, folder):
    for shard in manifest["shards"]:
        pack = shard["pack"]
        rows = read_object(folder / f"{pack['sha256']}.json", pack["sha256"], PACK_BYTES, pack["byteSize"])
        require(len(rows) == shard["count"], "Passage count differs from the reviewed shard")
        yield from rows


def build(source, arabic_path, review_path, review_sha256, output):
    inventory = load_json((AUDIT / "regional.json").read_bytes())
    rowad = next(item for item in inventory["sources"] if item["id"] == "islamhouse-rowad")
    pin = next(item for item in rowad["artifacts"] if item["path"] == "raw/nawawi.html")
    require(digest((source / pin["path"]).read_bytes()) == pin["sha256"], "Rowad publisher snapshot changed")

    review_bytes = review_path.read_bytes()
    require(digest(review_bytes) == review_sha256, "Reviewed alignment receipt changed")
    review = load_json(review_bytes)
    arabic = read_object(arabic_path, arabic_path.stem, MANIFEST_BYTES)
    arabic_digest = arabic_content_digest(arabic)
    require(
        arabic["collectionId"] == "fawaz-ara-nawawi" and arabic["passageCount"] == 42
        and review["arabicContentSHA256"] == arabic_digest,
        "Review is bound to a different Arabic edition",
    )
    arabic_members = tuple(packed_rows(arabic, arabic_path.parent))
    matched = review["matches"]
    extract = runpy.run_path(str(AUDIT / "extract_regional.py"))
    published = list(extract["nawawi_records"](source))
    require(len(matched) == len(arabic_members) == 42 and len(published) == 50, "Reviewed membership count changed")
    core, extension = published[:42], published[42:]
    require(extension == review["unpairedExtension"], "Publisher extension differs from the retained review")

    passages = []
    for kazakh, arabic_row, approved in zip(core, arabic_members, matched, strict=True):
        require(
            kazakh["collection"] == "nawawi"
            and kazakh["id"] == approved["rowadSourceRecordId"] == arabic_row["sourceRecordId"]
            == approved["arabicSourceRecordId"]
            and kazakh["source_anchor"] == approved["rowadAnchor"]
            and arabic_row["canonicalId"] == approved["arabicCanonicalId"]
            and digest(kazakh["text"].encode()) == approved["rowadTextSHA256"]
            and digest(arabic_row["text"].encode()) == approved["arabicTextSHA256"],
            "Rowad member differs from the reviewed alignment",
        )
        passages.append({
            "canonicalId": arabic_row["canonicalId"],
            "sourceRecordId": kazakh["id"],
            "text": kazakh["text"],
            "printedNumbers": [{"scheme": "rowad-kk-forty", "label": kazakh["id"]}],
        })

    edition = {
        "editionId": "rowad-kk-2020-html", "publisher": "Rowad Translation Center",
        "sourceUrl": pin["url"], "revision": "2020-10-19", "snapshotSHA256": pin["sha256"],
    }
    require(edition == review["rowadSource"], "Rowad edition differs from the reviewed source")
    with private_output(output) as folder:
        manifest = build_translation({
            "edition": edition,
            "license": {
                "sourceKey": "islamhouse-rowad-kk-2830506",
                "sourceName": "IslamHouse / Rowad Translation Center",
                "sourceUrl": pin["url"],
                "terms": {"kind": "unverified"},
            },
            "locale": "kk",
            "arabicContentSHA256": arabic_digest,
            "passages": passages,
        }, arabic_path, folder / "kk")
        require(list(packed_rows(manifest, folder / "kk")) == passages, "Rowad output changed reviewed text or order")
        result = {
            "manifestSHA256": digest(encode(manifest)),
            "reviewSHA256": review_sha256,
            "arabicManifestSHA256": arabic_path.stem,
            "sourceSnapshotSHA256": pin["sha256"],
            "pairedPassages": len(passages),
            "unpairedExtensionPassages": len(extension),
        }
        (folder / "receipt.json").write_bytes(encode(result) + b"\n")
        return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, required=True, help="pinned HAD-57 regional directory")
    parser.add_argument("--arabic-manifest", type=Path, required=True)
    parser.add_argument("--review", type=Path, required=True, help="existing private regional membership receipt")
    parser.add_argument("--review-sha256", required=True)
    parser.add_argument("--output", type=Path, required=True, help="new directory outside all Git worktrees")
    args = parser.parse_args()
    try:
        result = build(args.source, args.arabic_manifest, args.review, args.review_sha256, args.output)
    except (KeyError, OSError, ValueError) as error:
        parser.exit(1, f"{error}\n")
    print(encode(result).decode())


if __name__ == "__main__":
    main()
