import json
import tempfile
import unittest
from pathlib import Path
from zipfile import ZipFile

from ingest import digest
from ingest_sunnah_now import localized_passages, project, snapshot


def passage(number, volume, *, arabic=" Arabic ", english=" English ", narrator=" Narrator: "):
    return {
        "id": number,
        "metadata": {
            "volume": {"id": volume},
            "chapter": {"id": 1, "language": {"ar": {"text": " Arabic chapter "}}},
        },
        "language": {"ar": {"text": arabic}, "en": {"text": english, "narrator": narrator}},
    }


class SunnahNowIngestionTest(unittest.TestCase):
    def test_keeps_source_order_chapter_scope_and_original_numbers(self):
        rows = [passage(0, 1), passage(14, 1, english=" "), passage(31, 2, arabic=" ")]
        rows[0]["metadata"]["chapter"]["language"]["en"] = {"text": " Exact English heading "}
        rows[1]["metadata"]["chapter"]["language"]["en"] = {"text": ""}
        volumes, chapters, references, translations, blank_arabic, blank_english = project(
            rows, "bukhari", "Sahih al-Bukhari", include_english=True)

        first, second = volumes
        self.assertEqual([row["sourceRecordId"] for row in first["passages"]], ["0", "14"])
        self.assertEqual(first["passages"][0]["text"], " Arabic ")
        self.assertEqual(first["passages"][0]["printedNumbers"], [{"scheme": "sunnah-now", "label": "0"}])
        self.assertEqual(first["outline"][-1]["title"], " Arabic chapter ")
        self.assertNotEqual(first["outline"][-1]["id"], second["outline"][-1]["id"])
        self.assertEqual(chapters["volume-1-chapter-1"]["titles"]["en"], {
            " Exact English heading ": ["0"], "": ["14"],
        })
        self.assertEqual(references[0]["address"], {
            "kind": "legacy", "provider": "sunnah_now", "collectionSlug": "bukhari", "providerHadithId": "0",
        })
        self.assertEqual(references[0]["canonicalId"], translations[0]["canonicalId"])
        self.assertEqual(translations[0]["text"], " Narrator: \n English ")
        self.assertEqual(blank_arabic, ["31"])
        self.assertEqual(blank_english, ["14"])

    def test_projects_only_exact_language_on_the_same_nonempty_arabic_record(self):
        rows = [passage(0, 1), passage(2, 1), passage(4, 2, arabic=" ")]
        rows[0]["language"]["ur"] = {"narrator": " راوی ", "text": " متن "}
        rows[0]["language"]["al"] = {"text": " Shqip "}
        rows[1]["language"]["ur"] = {"narrator": "alone", "text": " "}
        rows[2]["language"]["ur"] = {"text": "no base"}
        translated, gaps, boundaries = localized_passages(rows, "bukhari", "ur")
        self.assertEqual([(r["canonicalId"], r["text"]) for r in translated],
                         [("sunnah-now-bukhari-0", " راوی \n متن ")])
        self.assertEqual(gaps, ["2"])
        self.assertEqual(boundaries, {"0": len(" راوی ".encode())})
        self.assertEqual(localized_passages(rows, "bukhari", "sq")[0][0]["text"], " Shqip ")

    def test_rejects_duplicate_provider_id(self):
        with self.assertRaisesRegex(ValueError, "Duplicate Sunnah.now passage ID"):
            project([passage(1, 1), passage(1, 2)], "bukhari", "Sahih al-Bukhari", include_english=False)

    def test_only_reads_bytes_matching_the_pin(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "bukhari.zip"
            rows = [passage(1, 1)]
            with ZipFile(path, "w") as archive:
                archive.writestr("bukhari/hadith.json", json.dumps(rows))
            payload = path.read_bytes()
            pin = {"bytes": len(payload), "sha256": digest(payload)}
            self.assertEqual(snapshot(path, pin), rows)
            path.write_bytes(payload[:-1] + bytes([payload[-1] ^ 1]))
            with self.assertRaisesRegex(ValueError, "differs from the HAD-41 archive pin"):
                snapshot(path, pin)


if __name__ == "__main__":
    unittest.main()
