import json
import sqlite3
import tempfile
import unittest
from contextlib import closing
from pathlib import Path

from ingest import digest, encode
from ingest_layered import (
    arabic_content_digest,
    build_arabic,
    build_translation,
    write_object,
)
from ingest_layered_search import build as build_search
from ingest_layered_search import search


def edition(locale):
    return {
        "editionId": f"fixture-{locale}",
        "publisher": "Fixture publisher",
        "sourceUrl": "https://example.test/edition",
        "revision": "1",
        "snapshotSHA256": digest(locale.encode()),
    }


def projection(counts=(2, 1)):
    volumes = []
    position = 0
    for number, count in enumerate(counts, 1):
        volume_id, book_id, chapter_id = f"volume-{number}", f"book-{number}", f"chapter-{number}"
        outline = [
            {"kind": "volume", "id": volume_id, "title": str(number)},
            {"kind": "book", "id": book_id, "title": f"Book {number}"},
            {"kind": "chapter", "bookId": book_id, "id": f"empty-{number}", "title": "Empty chapter"},
            {"kind": "chapter", "bookId": book_id, "id": chapter_id, "title": "Fixture chapter"},
        ]
        rows = []
        for offset in range(count):
            position += 1
            rows.append({
                "canonicalId": f"passage-{position}",
                "sourceRecordId": f"fixture:{number}:{offset}",
                "text": f"ألف باء {position}",
                "bookId": book_id,
                "chapterId": chapter_id,
                "printedNumbers": [] if offset == 2 else [{"scheme": "print", "label": "1"}],
                "grades": [],
            })
        volumes.append({"id": volume_id, "outline": outline, "passages": rows})
    return {
        "edition": edition("ar"),
        "license": {
            "sourceKey": "fixture",
            "sourceName": "Fixture publisher",
            "sourceUrl": "https://example.test/terms",
            "terms": {"kind": "unverified"},
        },
        "volumes": volumes,
        "summary": {"projected": True},
    }


def build(source, output):
    return build_arabic(
        source, output, collection_id="fixture-corpus", collection_name="Fixture", min_app_version="1.0.0",
    )


def manifest_path(root, manifest):
    for path in root.glob("*.json"):
        if json.loads(path.read_bytes()) == manifest:
            return path
    raise AssertionError("Missing manifest")


def read(root, receipt):
    data = (root / f"{receipt['sha256']}.json").read_bytes()
    if len(data) != receipt["byteSize"] or digest(data) != receipt["sha256"]:
        raise AssertionError("Object differs from receipt")
    return data


def translation(source, arabic):
    return {
        "edition": edition("en"),
        "license": source["license"],
        "locale": "en",
        "arabicContentSHA256": arabic_content_digest(arabic),
        "passages": [
            {"canonicalId": "passage-3", "sourceRecordId": "test:3", "text": "Three", "printedNumbers": []},
            {"canonicalId": "passage-1", "sourceRecordId": "test:1", "text": "One", "printedNumbers": []},
        ],
    }


class LayeredIngestionTests(unittest.TestCase):
    def test_blank_text_cannot_count_as_coverage(self):
        with tempfile.TemporaryDirectory() as scratch:
            root = Path(scratch)
            source = projection()
            arabic = build(source, root / "ar")
            english = translation(source, arabic)
            english["passages"][0]["text"] = " \u00a0\n"
            with self.assertRaisesRegex(ValueError, "passage text"):
                build_translation(english, manifest_path(root / "ar", arabic), root / "en")
            source["volumes"][0]["passages"][0]["text"] = None
            with self.assertRaisesRegex(ValueError, "passage text"):
                build(source, root / "blank")

    def test_translation_requires_the_actual_arabic_pack(self):
        with tempfile.TemporaryDirectory() as scratch:
            root = Path(scratch)
            source = projection()
            arabic = build(source, root / "ar")
            pack = root / "ar" / (arabic["shards"][-1]["pack"]["sha256"] + ".json")
            pack.write_bytes(pack.read_bytes().replace(b"passage-3", b"passage-9"))
            with self.assertRaisesRegex(ValueError, "immutable receipt"):
                build_translation(translation(source, arabic), manifest_path(root / "ar", arabic), root / "en")
            self.assertFalse((root / "en").exists())

    def test_shard_receipts_cannot_omit_the_decoded_size(self):
        with tempfile.TemporaryDirectory() as scratch:
            root = Path(scratch)
            source = projection()
            arabic = build(source, root / "ar")
            arabic["shards"][0]["index"]["byteSize"] = None
            write_object(root / "ar", encode(arabic))
            path = manifest_path(root / "ar", arabic)
            with self.assertRaisesRegex(ValueError, "receipt size"):
                build_translation(translation(source, arabic), path, root / "en")
            with self.assertRaisesRegex(ValueError, "receipt size"):
                build_search(path, root / "search")

    def test_translation_and_search_reject_resealed_index_with_wrong_range(self):
        with tempfile.TemporaryDirectory() as scratch:
            root = Path(scratch)
            source = projection()
            arabic = build(source, root / "ar")
            shard = arabic["shards"][0]
            index = json.loads(read(root / "ar", shard["index"]))
            index[0]["offset"] += 1
            shard["index"] = write_object(root / "ar", encode(index))
            write_object(root / "ar", encode(arabic))
            path = manifest_path(root / "ar", arabic)
            with self.assertRaisesRegex(ValueError, "indexed byte range"):
                build_translation(translation(source, arabic), path, root / "en")
            with self.assertRaisesRegex(ValueError, "indexed byte range"):
                build_search(path, root / "search")
            self.assertFalse((root / "search").exists())

    def test_builds_deterministic_multi_volume_objects_with_utf8_byte_ranges(self):
        source = projection((3639, 3638))
        with tempfile.TemporaryDirectory() as scratch:
            one, two = Path(scratch) / "one", Path(scratch) / "two"
            manifest = build(source, one)
            self.assertEqual(build(source, two), manifest)
            self.assertEqual({file.name for file in one.iterdir()}, {file.name for file in two.iterdir()})
            self.assertTrue(all(file.read_bytes() == (two / file.name).read_bytes() for file in one.iterdir()))
            self.assertEqual(manifest["passageCount"], 7277)
            self.assertEqual(manifest["license"]["terms"], {"kind": "unverified"})
            self.assertEqual(len(manifest["shards"]), 16)
            self.assertEqual(manifest["shards"][8]["firstPosition"], 3640)
            self.assertEqual(manifest["shards"][8]["volumeId"], "volume-2")
            headings = json.loads(read(one, manifest["outline"][0]["object"]))
            self.assertEqual(headings[2]["id"], "empty-1")
            first_shard = manifest["shards"][0]
            raw_pack = read(one, first_shard["pack"])
            index = json.loads(read(one, first_shard["index"]))
            for row, pointer in zip(source["volumes"][0]["passages"], index, strict=False):
                start = pointer["offset"]
                raw_row = raw_pack[start:start + pointer["byteSize"]]
                self.assertEqual(pointer["sha256"], digest(raw_row))
                self.assertEqual(json.loads(raw_row), row)
            file = manifest_path(one, manifest)
            self.assertEqual(file.stem, digest(file.read_bytes()))

    def test_splits_by_bytes_and_rejects_an_oversized_record(self):
        source = projection((13,))
        volume = source["volumes"][0]
        for row in volume["passages"]:
            row["text"] = "ب" * 100_000
        for index in range(300):
            volume["outline"].append({
                "kind": "chapter", "bookId": "book-1", "id": f"empty-extra-{index}", "title": "ب" * 500,
            })
        with tempfile.TemporaryDirectory() as scratch:
            root = Path(scratch)
            manifest = build(source, root / "bounded")
            self.assertEqual([shard["count"] for shard in manifest["shards"]], [10, 3])
            self.assertTrue(all(shard["pack"]["byteSize"] <= 2 * 1024 * 1024 for shard in manifest["shards"]))
            self.assertGreater(len(manifest["outline"]), 1)
            self.assertEqual(sum(shard["count"] for shard in manifest["outline"]), 304)
            volume["passages"][0]["text"] = "ب" * 128_000
            with self.assertRaisesRegex(ValueError, "record exceeds"):
                build(source, root / "oversized")
            self.assertFalse((root / "oversized").exists())

    def test_aligns_sparse_translation_to_the_same_exact_arabic_revision(self):
        source = projection()
        with tempfile.TemporaryDirectory() as scratch:
            root = Path(scratch)
            arabic_dir = root / "ar"
            arabic = build(source, arabic_dir)
            arabic_path = manifest_path(arabic_dir, arabic)
            passages = translation(source, arabic)
            english = build_translation(passages, arabic_path, root / "en")
            self.assertEqual(english["passageCount"], 2)
            receipt = build_search(manifest_path(root / "en", english), root / "search")
            self.assertEqual(receipt["passageCount"], 2)
            self.assertEqual(receipt["manifestSHA256"], digest(encode(english)))
            with closing(sqlite3.connect(root / "search" / "search.sqlite")) as db:
                self.assertEqual(search(db, "Three", "en"), [
                    ("passage-3", "volume-2", english["shards"][1]["index"]["sha256"], 0),
                ])
            self.assertEqual(
                [shard["arabicIndexSHA256"] for shard in english["shards"]],
                [shard["index"]["sha256"] for shard in arabic["shards"]],
            )
            self.assertEqual(json.loads(read(root / "en", english["shards"][0]["pack"]))[0]["text"], "One")
            self.assertNotIn("outline", english)
            passages["arabicContentSHA256"] = "a" * 64
            with self.assertRaisesRegex(ValueError, "Arabic content digest"):
                build_translation(passages, arabic_path, root / "stale")
            passages["arabicContentSHA256"] = english["arabicContentSHA256"]
            passages["passages"][0]["canonicalId"] = "unknown"
            with self.assertRaisesRegex(ValueError, "outside the Arabic edition"):
                build_translation(passages, arabic_path, root / "unknown")
            self.assertFalse((root / "unknown").exists())

    def test_reordering_does_not_rename_passages_and_translation_requires_intact_index(self):
        source = projection((3,))
        with tempfile.TemporaryDirectory() as scratch:
            root = Path(scratch)
            first = build(source, root / "first")
            source["volumes"][0]["passages"].reverse()
            reordered = build(source, root / "reordered")
            self.assertNotEqual(arabic_content_digest(first), arabic_content_digest(reordered))
            raw = read(root / "reordered", reordered["shards"][0]["pack"])
            self.assertEqual([row["canonicalId"] for row in json.loads(raw)],
                             ["passage-3", "passage-2", "passage-1"])

            index = root / "reordered" / f"{reordered['shards'][0]['index']['sha256']}.json"
            index.write_bytes(index.read_bytes().replace(b"passage-3", b"passage-9"))
            with self.assertRaisesRegex(ValueError, "immutable receipt"):
                build_translation(translation(source, reordered), manifest_path(root / "reordered", reordered),
                                  root / "invalid")
            self.assertFalse((root / "invalid").exists())

    def test_output_rejects_git_worktrees_and_existing_directories(self):
        with tempfile.TemporaryDirectory() as scratch:
            root = Path(scratch)
            with self.assertRaisesRegex(ValueError, "new directory"):
                build(projection(), root)
            (root / ".git").write_text("gitdir: /example/worktrees/sibling\n")
            with self.assertRaisesRegex(ValueError, "outside all Git worktrees"):
                build(projection(), root / "private-export")


if __name__ == "__main__":
    unittest.main()
