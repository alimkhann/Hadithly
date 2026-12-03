"""Build schema 3 Arabic layers from the pinned Samt export."""

import argparse
import gzip
import json
from pathlib import Path
from uuid import uuid5
from zipfile import ZipFile

from ingest import IDENTITY_NAMESPACE, digest, encode
from ingest_layered import build_arabic, private_output, require
from ingest_samt import (
    EXPORT_PREFIX,
    LEDGER,
    POLICY,
    RELEASE,
    SOURCE,
    VERSION,
    verify_snapshot,
)


def projection(collection, edition, snapshot, records):
    edition_id = f"shamela-{edition['shamela_id']}"
    volumes, quarantine, heading_exceptions = [], [], []
    volume = None
    previous_position = None
    previous_book, previous_chapter = None, None
    seen = set()
    for row in records:
        source_id = row["id"]
        require(row["collection"] == collection and row["edition"] == edition, "Samt edition membership changed")
        require(source_id not in seen, "Samt source identity repeated")
        seen.add(source_id)
        volume_numbers = {location["juz"] for location in row["loc"]}
        require(len(volume_numbers) == 1, "Samt record must belong to one volume")
        number = next(iter(volume_numbers))
        book, chapter = row["kitab"], row["bab"]
        position = (number, book["n"], chapter["n"])
        require(previous_position is None or position >= previous_position, "Samt heading order changed")
        if previous_position is None or position[0] != previous_position[0]:
            volume_id = f"volume-{number}"
            volume = {
                "id": volume_id,
                "outline": [{"kind": "volume", "id": volume_id, "title": f"الجزء {number}"}],
                "passages": [],
            }
            volumes.append(volume)
            previous_book, previous_chapter = None, None

        book_position = position[:2]
        book_id = f"volume-{number}-book-{book['n']}"
        if previous_book != book_position:
            volume["outline"].append({"kind": "book", "id": book_id, "title": book["title"] or edition["name"]})
            previous_book = book_position
        chapter_title = chapter["title"]
        chapter_id = f"{book_id}-chapter-{chapter['n']}"
        if chapter_title and previous_chapter != position:
            title = chapter_title
            if len(title.encode("utf-16-le")) > 1024:
                heading_exceptions.append({"headingId": chapter_id, "sourceTitle": title, "reason": "title_exceeds_client_limit"})
                title = f"الباب {chapter['n']}"
            volume["outline"].append({
                "kind": "chapter", "id": chapter_id, "title": title, "bookId": book_id,
            })
            previous_chapter = position
        previous_position = position

        text = row["text"]
        if not text.strip() or "\0" in text or "\ufffd" in text:
            quarantine.append({"sourceRecordId": source_id, "reason": "blank_or_malformed_text"})
            continue
        # Source numbering and modern editorial fields remain in the exact
        # upstream snapshot. The delivery layer covers text and Samt's outline.
        canonical_id = str(uuid5(IDENTITY_NAMESPACE, f"samt:{edition_id}:{source_id}"))
        passage = {"canonicalId": canonical_id, "sourceRecordId": canonical_id, "text": text,
                   "bookId": book_id, "printedNumbers": [], "grades": []}
        if chapter_title:
            passage["chapterId"] = chapter_id
        volume["passages"].append(passage)

    return {
        "edition": {"editionId": edition_id, "publisher": "open-hadith-data by samt-qa",
                    "sourceUrl": RELEASE, "revision": VERSION, "snapshotSHA256": snapshot},
        "license": {"sourceKey": f"samt-{collection}-classical-text-and-collation",
                    "sourceName": "open-hadith-data by samt-qa", "sourceUrl": POLICY,
                    "terms": {"kind": "unverified"}},
        "volumes": volumes,
    }, quarantine, heading_exceptions


def build(raw, output, *, selected=()):
    source = next(item for item in json.loads(LEDGER.read_bytes())["sources"] if item["id"] == "samt")
    pins = {item["path"]: item for item in source["artifacts"]}
    for name in ("samt.zip", "samt-manifest.json"):
        verify_snapshot(raw / name, pins[name])
    manifest_bytes = (raw / "samt-manifest.json").read_bytes()
    manifest = json.loads(manifest_bytes)
    require(manifest["version"] == VERSION[1:] and manifest["vowels"] == "stripped", "Unexpected Samt release")
    collections = tuple(selected) or tuple(key for key in manifest["counts"] if key != "malik")
    require(len(set(collections)) == len(collections) and all(
        key in manifest["counts"] and key != "malik" for key in collections
    ), "Select distinct supplementary Samt collections")
    results = []
    with private_output(output) as directory, ZipFile(raw / "samt.zip") as archive:
        require(archive.read(EXPORT_PREFIX + "manifest.json") == manifest_bytes, "Samt manifests differ")
        for collection in collections:
            filename = f"jsonl/{collection}.jsonl.gz"
            compressed = archive.read(EXPORT_PREFIX + filename)
            pin = manifest["files"][filename]
            require(len(compressed) == pin["bytes"] and digest(compressed) == pin["sha256"],
                    f"Samt member differs from its receipt for {collection}")
            decoded = gzip.decompress(compressed)
            records = [json.loads(line) for line in decoded.splitlines()]
            require(decoded.endswith(b"\n") and len(records) == manifest["counts"][collection],
                    f"Unexpected Samt source count for {collection}")
            edition = manifest["editions"][collection]
            source_data, quarantine, heading_exceptions = projection(collection, edition, pin["sha256"], records)
            layer = build_arabic(source_data, directory / collection, collection_id=f"samt-{collection}",
                                 collection_name=edition["name"], min_app_version="0.1.0")
            require(layer["passageCount"] + len(quarantine) == len(records), "Samt source membership count differs")
            results.append({
                "collection": collection, "sourceRows": len(records), "passages": layer["passageCount"],
                "layer": f"{collection}/{digest(encode(layer))}.json", "sourceMember": {"path": filename, **pin},
                "quarantine": quarantine, "headingExceptions": heading_exceptions,
            })
        (directory / "inventory.json").write_bytes(encode({
            "upstream": SOURCE, "version": VERSION, "archive": pins["samt.zip"], "manifest": pins["samt-manifest.json"],
            "scope": "Classical Arabic and represented book and chapter headings",
            "attribution": "open-hadith-data by samt-qa. Packaged for Hadithly with modern editorial fields omitted.",
            "collections": results,
        }) + b"\n")
    return results


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("raw", type=Path, help="Pinned HAD-57 Samt downloads")
    parser.add_argument("output", type=Path, help="New private output directory")
    parser.add_argument("--collection", action="append", default=[])
    args = parser.parse_args()
    result = build(args.raw, args.output, selected=args.collection)
    print(json.dumps({"collections": len(result), "passages": sum(item["passages"] for item in result)}))
