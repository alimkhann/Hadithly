"""Check local Samt ingestion without including any source passages."""

import gzip
import json
import runpy
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from ingest_samt import (
    COLLECTION_NAME,
    EDITION,
    HERE,
    build,
    prepare_records,
    verify_snapshot,
)

EDITION_METADATA = {"name": "Fixture edition", "shamela_id": 1699}
RECEIPT = {"edition": EDITION_METADATA, "archive": {"url": "https://example.com/fixture", "sha256": "0" * 64}}
STAGING = runpy.run_path(str(HERE / "stage-release.py"))


def fixture(source_id="malik:1", volume=1, book=1):
    return {
        "id": source_id, "collection": "malik", "edition": EDITION_METADATA,
        "text": "ألف باء", "text_plain": "الف باء", "isnad": "ألف", "matn": "باء",
        "matn_method": "heuristic", "matn_confidence": "low", "verse_refs": [],
        "kitab": {"n": book, "title": f"Fixture book {book}"}, "bab": {"n": 1, "title": "Fixture chapter"},
        "loc": [{"juz": volume, "page": 1}], "number": 1, "numbers": {"printed": [1]},
        "refs": {"witness": [3, 4], "witness_merged": True},
        "corrected": True, "corrections": [{"item": "Fixture correction", "witnesses": ["witness"]}],
    }


class SamtIngestionTests(unittest.TestCase):
    def test_indexed_local_bundle_preserves_boundaries_without_release_rights(self):
        first = fixture()
        second = fixture("malik:1.2", 2, 2)
        with tempfile.TemporaryDirectory() as scratch, patch("ingest_samt.source_rows", return_value=(
            [first, second], RECEIPT
        )):
            root = Path(scratch) / "local"
            build(root.parent, root)
            bundle = root / "bundle"
            manifest_path = bundle / "manifest.json"
            manifest = json.loads(manifest_path.read_bytes())
            pack = (bundle / manifest["packPath"]).read_bytes()
            index_path = bundle / f"index-{manifest['index']['sha256']}.json"
            index = json.loads(gzip.decompress(index_path.read_bytes()))
            self.assertEqual(manifest["locales"], [{"locale": "ar", "version": "v0.1.0", "count": 2}])
            self.assertEqual(manifest["license"]["terms"], {"kind": "unverified"})
            rows = json.loads(pack)["hadiths"]
            self.assertEqual([row["volumeId"] for row in rows], ["1", "2"])
            self.assertEqual([row["chapterId"] for row in rows], ["1.1", "2.1"])
            self.assertEqual([row["collectionName"] for row in rows], [COLLECTION_NAME] * 2)
            self.assertEqual(rows[0]["arabicText"], first["text"])
            self.assertEqual(rows[0]["sourceEditions"]["ar"][0]["grades"], [])
            self.assertEqual(rows[0]["sourceEditions"]["ar"][0]["fields"]["corrections"], first["corrections"])
            self.assertNotIn("witness_merged", pack.decode())
            references = json.loads((root / "edition-references.json").read_bytes())
            self.assertEqual([ref["id"] for ref in references], ["malik:1", "malik:1.2"])
            self.assertEqual([ref["edition"] for ref in references], [EDITION] * 2)
            self.assertEqual(references[0]["refs"], first["refs"])
            self.assertNotEqual(references[0]["canonicalId"], references[1]["canonicalId"])
            for entry, row in zip(index, rows, strict=True):
                record = entry["packRecord"]
                start = record["offset"]
                self.assertEqual(json.loads(pack[start:start + record["byteSize"]]), row)
            self.assertEqual(len(STAGING["inventory"](bundle, manifest)[0]), 4)
            target = root.parent / "staging"
            with self.assertRaisesRegex(ValueError, "Staging requires verified"):
                STAGING["stage"](bundle, manifest_path, target)
            self.assertFalse(target.exists())

    def test_rejects_unapproved_fields_and_duplicate_or_reordered_narrations(self):
        first = fixture()
        leakage = {**first, "grades": ["fixture"]}
        changed_split = {**first, "matn": "different"}
        with self.assertRaisesRegex(ValueError, "unexpected fields"):
            prepare_records([leakage], RECEIPT)
        with self.assertRaisesRegex(ValueError, "outside its narration"):
            prepare_records([changed_split], RECEIPT)
        with self.assertRaisesRegex(ValueError, "Duplicate identity or moved narration"):
            prepare_records([first, first], RECEIPT)
        with self.assertRaisesRegex(ValueError, "Duplicate identity or moved narration"):
            prepare_records([fixture("malik:1.2", volume=2), first], RECEIPT)

    def test_rejects_changed_snapshot_with_same_size(self):
        with tempfile.TemporaryDirectory() as scratch:
            archive = Path(scratch) / "samt.zip"
            archive.write_bytes(b"wrong")
            with self.assertRaisesRegex(ValueError, "differs from the HAD-57 pin"):
                verify_snapshot(archive, {"bytes": 5, "sha256": "0" * 64})

    def test_rejects_output_in_a_different_worktree(self):
        with tempfile.TemporaryDirectory() as scratch:
            other = Path(scratch)
            (other / ".git").write_text("gitdir: /example/worktrees/sibling\n")
            with self.assertRaisesRegex(ValueError, "outside Git worktrees"):
                build(other, other / "local")


if __name__ == "__main__":
    unittest.main()
