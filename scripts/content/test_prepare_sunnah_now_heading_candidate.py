import json
import tempfile
import unittest
from pathlib import Path
from zipfile import ZipFile

from ingest import digest, encode
from ingest_layered import (
    arabic_content_digest,
    build_arabic,
    build_translation,
    write_object,
)
from ingest_sunnah_now import RELEASE, describe, project
from prepare_sunnah_now_heading_candidate import prepare
from test_ingest_sunnah_now import passage


def source_passage(number, volume, chapter, english_title=None):
    row = passage(number, volume)
    heading = row["metadata"]["chapter"]
    heading["id"] = chapter
    if english_title is not None:
        heading["language"]["en"] = {"text": english_title}
    return row


class SunnahNowHeadingCandidateTest(unittest.TestCase):
    def setUp(self):
        private = tempfile.TemporaryDirectory()
        self.addCleanup(private.cleanup)
        self.base = Path(private.name)
        self.archive = self.base / "bukhari.zip"
        self.output = self.base / "output"
        self.receipt = self.base / "migration-candidates.json"
        self.rows = [
            source_passage(1, 1, 1, " Exact publisher title "),
            source_passage(2, 1, 1, " Exact publisher title "),
            source_passage(3, 1, 2),
            source_passage(4, 1, 3, "Competing title one"),
            source_passage(5, 1, 3, "Competing title two"),
            source_passage(6, 2, 1, "Same chapter number, different volume"),
            source_passage(7, 2, 2, " "),
        ]
        with ZipFile(self.archive, "w") as zipped:
            zipped.writestr("bukhari/hadith.json", encode(self.rows))
        raw = self.archive.read_bytes()
        self.pin = {"url": f"{RELEASE}/bukhari.zip", "bytes": len(raw), "sha256": digest(raw)}
        volumes, chapters, _, translations, _, _ = project(
            self.rows, "bukhari", "Sahih al-Bukhari", include_english=True
        )
        ar = build_arabic(
            {**describe("bukhari", "ar", self.pin), "volumes": volumes}, self.base / "ar",
            collection_id="bukhari", collection_name="Sahih al-Bukhari", min_app_version="0.1.0",
        )
        self.arabic = self.base / "ar" / f"{digest(encode(ar))}.json"
        content_digest = arabic_content_digest(ar)
        en = build_translation(
            {
                **describe("bukhari", "en", self.pin), "locale": "en",
                "arabicContentSHA256": content_digest, "passages": translations,
            },
            self.arabic, self.base / "en",
        )
        self.english = self.base / "en" / f"{digest(encode(en))}.json"
        self.receipt.write_bytes(encode({
            "snapshotSHA256": self.pin["sha256"], "arabicContentSHA256": content_digest,
            "chapterTitles": {key: entry["titles"] for key, entry in chapters.items()},
        }))

    def prepare(self, **options):
        return prepare(self.archive, self.arabic, self.english, self.receipt, self.output, self.pin, **options)

    def read_sealed(self, receipt):
        data = (self.output / f"{receipt['sha256']}.json").read_bytes()
        self.assertEqual({"sha256": digest(data), "byteSize": len(data)}, receipt)
        return json.loads(data)

    def write_input(self, directory, payload):
        receipt = write_object(directory, encode(payload))
        return directory / f"{receipt['sha256']}.json"

    def test_only_exact_unique_titles_are_sealed_without_touching_base(self):
        arabic_before = self.arabic.read_bytes()
        english_before = self.english.read_bytes()
        audit = self.prepare()
        self.assertEqual(audit["status"], "private-candidate-not-activated")
        self.assertEqual(
            (audit["chapterCount"], audit["eligibleEnglish"], audit["missingEnglish"], audit["ambiguousEnglish"]),
            (5, 2, 2, 1),
        )
        self.assertEqual(self.arabic.read_bytes(), arabic_before)
        self.assertEqual(self.english.read_bytes(), english_before)
        candidate = self.read_sealed(audit["candidate"])
        self.assertEqual(candidate["arabicManifestSHA256"], self.arabic.stem)
        self.assertEqual(candidate["englishManifestSHA256"], self.english.stem)
        self.assertEqual(candidate["locale"], "en")
        self.assertEqual(candidate["coverage"], {
            "chapterCount": 5, "eligibleEnglish": 2, "missingEnglish": 2, "ambiguousEnglish": 1,
        })
        self.assertEqual(
            [(s["volumeId"], self.read_sealed(s["object"])) for s in candidate["shards"]],
            [
                ("volume-1", [{"headingId": "volume-1-chapter-1", "title": " Exact publisher title "}]),
                ("volume-2", [
                    {"headingId": "volume-2-chapter-1", "title": "Same chapter number, different volume"},
                ]),
            ],
        )
        originals = json.loads(arabic_before)["outline"]
        self.assertEqual(
            [shard["arabicOutlineSHA256"] for shard in candidate["shards"]],
            [shard["object"]["sha256"] for shard in originals],
        )

    def test_new_english_manifest_is_separate_and_requires_a_compatible_client_version(self):
        original = self.english.read_bytes()
        with self.assertRaisesRegex(ValueError, "Choose a newer minimum app version"):
            self.prepare(compatible_client_version="0.1.0")
        self.assertFalse(self.output.exists())
        audit = self.prepare(compatible_client_version="0.1.1")
        enhanced = self.read_sealed(audit["englishPackCandidate"])
        candidate = self.read_sealed(audit["candidate"])
        self.assertEqual(enhanced, {
            **json.loads(original), "minAppVersion": "0.1.1", "translatedOutline": candidate["shards"],
        })
        self.assertEqual(self.english.read_bytes(), original)
        self.assertNotEqual(self.english.stem, audit["englishPackCandidate"]["sha256"])

    def test_rejects_tampered_migration_receipt_even_with_unchanged_pin_and_content_digest(self):
        receipt = json.loads(self.receipt.read_bytes())
        receipt["chapterTitles"]["volume-1-chapter-1"]["en"] = {"Injected title": ["1", "2"]}
        self.receipt.write_bytes(encode(receipt))
        with self.assertRaisesRegex(ValueError, "Chapter-title receipt differs"):
            self.prepare()
        self.assertFalse(self.output.exists())

    def test_rejects_a_different_source_archive(self):
        with ZipFile(self.archive, "w") as zipped:
            zipped.writestr("bukhari/hadith.json", encode(self.rows[:-1]))
        with self.assertRaisesRegex(ValueError, "differs from the HAD-41 archive pin"):
            self.prepare()
        self.assertFalse(self.output.exists())

    def test_rejects_english_manifest_bound_to_another_arabic_content_digest(self):
        english = json.loads(self.english.read_bytes())
        english["arabicContentSHA256"] = "a" * 64
        self.english = self.write_input(self.english.parent, english)
        with self.assertRaisesRegex(ValueError, "targets another Arabic content digest"):
            self.prepare()
        self.assertFalse(self.output.exists())

    def test_rejects_arabic_heading_membership_even_when_receipt_and_english_are_rebound(self):
        arabic = json.loads(self.arabic.read_bytes())
        shard = arabic["outline"][0]
        headings = json.loads((self.arabic.parent / f"{shard['object']['sha256']}.json").read_bytes())
        headings[2]["id"] = "wrong-heading"
        shard["object"] = write_object(self.arabic.parent, encode(headings))
        self.arabic = self.write_input(self.arabic.parent, arabic)
        content_digest = arabic_content_digest(arabic)
        english = json.loads(self.english.read_bytes())
        english["arabicContentSHA256"] = content_digest
        self.english = self.write_input(self.english.parent, english)
        receipt = json.loads(self.receipt.read_bytes())
        receipt["arabicContentSHA256"] = content_digest
        self.receipt.write_bytes(encode(receipt))
        with self.assertRaisesRegex(ValueError, "Sealed Arabic heading differs"):
            self.prepare()
        self.assertFalse(self.output.exists())


if __name__ == "__main__":
    unittest.main()
