import json
import tempfile
import unittest
from pathlib import Path

from ingest import digest, encode
from ingest_layered import verified_shards
from ingest_sunnah_com import build


def response(slug="bukhari"):
    def row(i):
        return {
            "collection": slug, "bookNumber": "1", "chapterId": "1.5", "hadithNumber": f"{i}a",
            "hadith": [
                {"lang": "en", "chapterNumber": "II", "chapterTitle": "English heading", "urn": 100+i,
                 "body": f" English {i} ", "grades": [{"graded_by": "Reviewer", "grade": " Good "}]},
                {"lang": "ar", "chapterNumber": "٢", "chapterTitle": "باب", "urn": 200+i,
                 "body": f" نص {i} ", "grades": []},
            ],
        }
    return {
        "collection": slug,
        "books": [{"bookNumber": "1", "book": [{"lang": "ar", "name": "الكتاب"},
                                                {"lang": "en", "name": "Book title"}], "numberOfHadith": 2}],
        "pages": [{"data": [row(1)], "total": 2, "limit": 1, "previous": None, "next": 2},
                  {"data": [row(2)], "total": 2, "limit": 1, "previous": 1, "next": None}],
    }


class SunnahComTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.source = Path(directory.name) / "capture.json"
        self.output = Path(directory.name) / "packs"

    def run_import(self, data, pin=None):
        self.source.write_bytes(encode(data))
        return build(self.source, self.output, pin or digest(self.source.read_bytes()), "Test collection", "1.0.0")

    def rows(self, receipt, lang):
        directory = self.output / lang
        path = directory / (receipt["layers"][lang]["manifestSHA256"] + ".json")
        manifest = json.loads(path.read_bytes())
        self.assertEqual(manifest["license"]["terms"], {"kind": "unverified"})
        return [row for _, rows in verified_shards(directory, manifest) for row in rows]

    def test_order_identity_and_language_bound_grades(self):
        data = response()
        data["pages"][1]["data"][0]["hadith"][1]["grades"] = [{"graded_by": " محرر ", "grade": " حسن "}]
        result = self.run_import(data)
        ar, en = self.rows(result, "ar"), self.rows(result, "en")
        self.assertEqual([r["sourceRecordId"] for r in ar], ["201", "202"])
        self.assertEqual(en[0]["sourceRecordId"], "101")
        self.assertEqual(en[0]["canonicalId"], "sunnah-com-bukhari-201")
        self.assertEqual(en[0]["text"], " English 1 ")
        aliases = json.loads((self.output / "en-alignment-candidates.json").read_bytes())
        self.assertEqual(aliases[0]["address"]["sourceRecordId"], "101")
        self.assertEqual(aliases[0]["canonicalId"], ar[0]["canonicalId"])
        self.assertEqual(ar[0]["grades"], [])
        self.assertEqual(ar[1]["grades"][0]["authority"], " محرر ")
        self.assertEqual(ar[1]["grades"][0]["label"], " حسن ")
        self.assertEqual(ar[1]["grades"][0]["grade"], "unknown")
        self.assertEqual(ar[0]["printedNumbers"][0]["label"], "1a")
        evidence = json.loads((self.output / "mapping-candidates.json").read_bytes())
        self.assertEqual(evidence["books"], data["books"])
        self.assertEqual(evidence["rows"][0]["hadith"][0]["grades"][0]["grade"], " Good ")
        self.assertEqual(evidence["rows"][0]["hadith"][0]["chapterNumber"], "II")

    def test_missing_arabic_never_shifts_muslim_translation(self):
        data = response("muslim")
        data["pages"][0]["data"][0]["hadith"][1]["body"] = " "
        result = self.run_import(data)
        self.assertEqual([r["canonicalId"] for r in self.rows(result, "en")], ["sunnah-com-muslim-202"])
        self.assertEqual(result["missingArabic"], 1)

    def test_fails_closed_for_incomplete_mixed_or_ambiguous_data(self):
        for damage in [
            lambda data: data["pages"].pop(),
            lambda data: data["pages"].reverse(),
            lambda data: data["pages"][0]["data"][0].update(collection="muslim"),
            lambda data: data["pages"][1]["data"][0]["hadith"][0].update(urn=101),
            lambda data: data["pages"][0]["data"][0]["hadith"][1].update(urn=None),
            lambda data: data["pages"][0]["data"][0]["hadith"][0].update(lang="ar"),
            lambda data: data["pages"][0]["data"][0]["hadith"][1].update(chapterTitle="other"),
        ]:
            with self.subTest(damage=damage):
                data = response()
                damage(data)
                with self.assertRaises(ValueError):
                    self.run_import(data)
                self.assertFalse(self.output.exists())
        with self.assertRaisesRegex(ValueError, "hash mismatch"):
            self.run_import(response(), "0" * 64)

    def test_book_count_drift_and_unattributed_labels_remain_evidence_only(self):
        data = response("muslim")
        data["books"][0]["numberOfHadith"] = 30
        data["pages"][0]["data"][0]["hadith"][1]["grades"] = [{"grade": "Sahih", "graded_by": None}]
        data["pages"][1]["data"][0]["hadith"][0]["body"] = ""
        result = self.run_import(data)
        self.assertEqual(result["bookCountDifferences"], [{"bookNumber": "1", "catalogue": 30, "api": 2}])
        self.assertEqual(result["arabicRowsWithAttributedGrades"], 0)
        self.assertEqual(len(self.rows(result, "en")), 1)
        self.assertEqual(self.rows(result, "ar")[0]["grades"], [])
        evidence = json.loads((self.output / "mapping-candidates.json").read_bytes())
        self.assertEqual(evidence["rows"][0]["hadith"][1]["grades"][0]["grade"], "Sahih")

    def test_rejects_swapped_rows_with_intact_page_headers(self):
        data = response()
        first, second = data["pages"]
        first["data"], second["data"] = second["data"], first["data"]
        with self.assertRaisesRegex(ValueError, "English URN order"):
            self.run_import(data)

    def test_arabic_only_preserves_input_order_and_catalogue_is_unverified(self):
        data = response()
        first, second = data["pages"]
        first["data"], second["data"] = second["data"], first["data"]
        for page in data["pages"]:
            page["data"][0]["hadith"].pop(0)
        result = self.run_import(data)
        self.assertEqual(result["catalogCompleteness"], "unverified")
        self.assertEqual([r["sourceRecordId"] for r in self.rows(result, "ar")], ["202", "201"])

    def test_unknown_capture_metadata_never_leaks_to_sidecars(self):
        data = response()
        data["authorization"] = "secret header"
        data["books"][0]["x_api_key"] = "secret book"
        data["books"][0]["book"][0]["debug"] = "secret book language"
        lang = data["pages"][0]["data"][0]["hadith"][0]
        lang["debug"] = "secret passage"
        lang["grades"][0]["debug"] = "secret grade"
        self.run_import(data)
        for path in self.output.rglob("*.json"):
            self.assertNotIn("secret", path.read_text())

    def test_rejects_nested_values_in_known_source_metadata(self):
        data = response()
        data["pages"][0]["data"][0]["hadith"][0]["grades"][0]["grade"] = {"debug": "secret"}
        with self.assertRaisesRegex(ValueError, "Invalid source field: grade"):
            self.run_import(data)
        self.assertFalse(self.output.exists())
