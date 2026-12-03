import json
import tempfile
import unittest
from pathlib import Path

from ingest import digest, encode
from ingest_fawaz import arabic_projection, write_reviewed_translation
from ingest_layered import build_arabic


class FawazIngestionTests(unittest.TestCase):
    def test_keeps_unavailable_reviewed_rows_in_inventory(self):
        with tempfile.TemporaryDirectory() as scratch:
            self.check_quarantine(Path(scratch))

    def check_quarantine(self, root):
        arabic_code, translation_code = "ara-example", "eng-example"
        revision = "pinned"
        arabic_data = self.edition(["\ufffd", "السند", "المتن"])
        translation_data = self.edition(["First", "Second\ufffd", "Third"])
        arabic_path = self.write_edition(root, arabic_code, arabic_data)
        translation_path = self.write_edition(root, translation_code, translation_data)
        projection = arabic_projection(arabic_code, revision, arabic_path, arabic_data)
        manifest = build_arabic(
            projection, root / arabic_code, collection_id="fawaz-ara-example",
            collection_name="Example", min_app_version="0.1.0",
        )
        manifest_name = f"{digest(encode(manifest))}.json"
        shard = manifest["shards"][0]["pack"]
        rows = json.loads((root / arabic_code / f"{shard['sha256']}.json").read_bytes())
        self.assertEqual([row["sourceRecordId"] for row in rows], ["2", "3"])

        pinned = {f"editions/{translation_path.name}": translation_path}
        metadata = {arabic_code: ("example", "ar"), translation_code: ("example", "en")}
        arabic = {arabic_code: (projection, manifest, manifest_name)}
        quarantine = {arabic_code: {"1": "replacement_character"},
                      translation_code: {"2": "replacement_character"}}
        review = {
            "arabicEdition": arabic_code,
            "translationEdition": translation_code,
            "arabicSnapshotSHA256": digest(arabic_path.read_bytes()),
            "translationSnapshotSHA256": digest(translation_path.read_bytes()),
            "matches": [{"arabicSourceRecordId": str(i), "translationSourceRecordId": str(i)} for i in (1, 2)],
        }
        review_path = root / "review.json"
        review_path.write_bytes(encode(review))
        omitted = write_reviewed_translation(root, review_path, pinned, metadata, arabic, quarantine, revision)
        self.assertIsNone(omitted["manifest"])
        self.assertEqual(omitted["passages"], 0)
        self.assertEqual(omitted["quarantinedMatches"], review["matches"])
        self.assertTrue((root / arabic_code / manifest_name).is_file())

        review["matches"].append({"arabicSourceRecordId": "3", "translationSourceRecordId": "3"})
        review_path.write_bytes(encode(review))
        result = write_reviewed_translation(root, review_path, pinned, metadata, arabic, quarantine, revision)
        self.assertEqual(result["passages"], 1)
        self.assertEqual(result["quarantinedMatches"], review["matches"][:2])
        self.assertTrue((root / result["manifest"]).is_file())

    @staticmethod
    def edition(texts):
        return {
            "metadata": {"sections": {"1": "Source Heading"}},
            "hadiths": [
                {"hadithnumber": position, "text": text, "reference": {"book": 1, "hadith": position}}
                for position, text in enumerate(texts, 1)
            ],
        }

    @staticmethod
    def write_edition(root, code, payload):
        path = root / f"{code}.min.json"
        path.write_bytes(encode(payload))
        return path
