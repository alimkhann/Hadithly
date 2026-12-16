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

    def run_import(self, data, pin=None, **options):
        self.source.write_bytes(encode(data))
        return build(self.source, self.output, pin or digest(self.source.read_bytes()), "Test collection", "1.0.0", **options)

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
            lambda data: data["pages"][1].update(limit=True),
            lambda data: data["pages"][1].update(previous=True),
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

    def test_long_chapter_title_kept_verbatim_but_not_in_outline(self):
        data = response()
        title = "🟠" * 257
        for page in data["pages"]:
            page["data"][0]["hadith"][1]["chapterTitle"] = title
        result = self.run_import(data)
        self.assertEqual(result["omittedOutlineChapters"], {"title-exceeds-schema": 1})
        self.assertEqual(result["omittedOutlineMemberships"], 2)
        self.assertTrue(all("chapterId" not in row for row in self.rows(result, "ar")))
        evidence = json.loads((self.output / "mapping-candidates.json").read_bytes())
        self.assertEqual(evidence["rows"][0]["hadith"][1]["chapterTitle"], title)
        self.assertEqual(evidence["rows"][0]["chapterId"], "1.5")

    def test_keeps_original_passage_order_when_one_chapter_has_two_runs(self):
        data = response()
        pages = data["pages"]
        third = json.loads(encode(pages[1]))
        third["data"][0]["hadithNumber"] = "3a"
        third["data"][0]["hadith"][0]["urn"] = 103
        third["data"][0]["hadith"][1]["urn"] = 203
        pages[1]["data"][0]["chapterId"] = "2"
        pages[1]["data"][0]["hadith"][1]["chapterTitle"] = "باب آخر"
        pages[1]["next"] = 3
        third["previous"] = 2
        pages.append(third)
        data["books"][0]["numberOfHadith"] = 3
        for page in pages:
            page["total"] = 3
        result = self.run_import(data)
        self.assertEqual(result["omittedOutlineChapters"], {"noncontiguous-source-order": 1})
        rows = self.rows(result, "ar")
        self.assertEqual([row["sourceRecordId"] for row in rows], ["201", "202", "203"])
        self.assertEqual(["chapterId" in row for row in rows], [False, True, False])

    def test_muslim_introduction_provider_labels_do_not_become_named_grades(self):
        data = response("muslim")
        data["books"][0]["bookNumber"] = "introduction"
        for page in data["pages"]:
            page["data"][0]["bookNumber"] = "introduction"
        en, ar = data["pages"][0]["data"][0]["hadith"]
        en["grades"] = [{"grade": "Sahih", "graded_by": None}]
        ar["grades"] = [{"grade": "صحيح", "graded_by": ""}]
        result = self.run_import(data)
        self.assertEqual(result["arabicRowsWithAttributedGrades"], 0)
        self.assertEqual(result["gradeAssertionCounts"], {"ar": {"blank": 1}, "en": {"null": 1, "named": 1}})
        self.assertEqual(self.rows(result, "ar")[0]["grades"], [])
        evidence = json.loads((self.output / "mapping-candidates.json").read_bytes())
        self.assertEqual([row["grades"] for row in evidence["rows"][0]["hadith"]], [en["grades"], ar["grades"]])

    def test_renders_native_plain_text_preserving_raw_hash_and_reference(self):
        data = response()
        en, ar = data["pages"][0]["data"][0]["hadith"]
        en["body"] = '<p>It &gt; 2 &amp; &#x201C;good&#x201D;.</p><p>A <i>word</i><br />Last.</p>'
        ar["body"] = '<p>نص <a href="https://sunnah.com/bukhari:1">مرجع</a></p><p>آخر</p>'
        ar["chapterTitle"] = '<a href="#heading">باب</a>'
        data["pages"][1]["data"][0]["hadith"][1]["chapterTitle"] = ar["chapterTitle"]
        receipt = self.run_import(data)
        self.assertEqual(self.rows(receipt, "en")[0]["text"], "It > 2 & “good”.\n\nA word\nLast.")
        self.assertEqual(self.rows(receipt, "ar")[0]["text"], "نص مرجع\n\nآخر")
        evidence = json.loads((self.output / "mapping-candidates.json").read_bytes())
        ar_entry = evidence["rows"][0]["hadith"][1]
        self.assertEqual(ar_entry["bodySHA256"], digest(ar["body"].encode()))
        self.assertEqual(ar_entry["readerTextSHA256"], digest("نص مرجع\n\nآخر".encode()))
        self.assertEqual(ar_entry["references"], [{"href": "https://sunnah.com/bukhari:1", "label": "مرجع"}])
        self.assertEqual(ar_entry["chapterTitle"], ar["chapterTitle"])

    def test_malformed_or_active_source_markup_is_not_silently_discarded(self):
        for broken in ["<p>untagged", "<p>x</p><i", "<!not-a-comment>visible",
                       "<p>fine<script>something</script></p>", "<p><i>misnested</p></i>"]:
            with self.subTest(broken=broken):
                data = response()
                data["pages"][0]["data"][0]["hadith"][0]["body"] = broken
                with self.assertRaises(ValueError):
                    self.run_import(data)
                self.assertFalse(self.output.exists())

    def test_oversized_and_excess_named_grades_remain_in_evidence_only(self):
        data = response("abudawud")
        oversized = {"grade": "ص" * 129, "graded_by": "Reviewer"}
        eligible = {"grade": "Sahih", "graded_by": "Reviewer"}
        data["pages"][0]["data"][0]["hadith"][1]["grades"] = [oversized, eligible]
        data["pages"][1]["data"][0]["hadith"][1]["grades"] = [
            {"grade": "Hasan", "graded_by": f"Reviewer {n}"} for n in range(17)
        ]
        result = self.run_import(data)
        self.assertEqual([g["label"] for g in self.rows(result, "ar")[0]["grades"]], ["Sahih"])
        self.assertEqual(self.rows(result, "ar")[1]["grades"], [])
        self.assertEqual(result["namedGradeCoverage"]["ar"], {
            "passagesWithNamedAssertions": 2,
            "passagesWithUsableNamedAssertions": 1,
            "assertionsOutsideSchemaBounds": 18,
        })
        rows = json.loads((self.output / "mapping-candidates.json").read_bytes())["rows"]
        self.assertEqual(rows[0]["hadith"][1]["grades"][0], oversized)
        self.assertEqual(len(rows[1]["hadith"][1]["grades"]), 17)

    def test_balanced_nested_publisher_links_keep_all_visible_labels(self):
        data = response("nasai")
        page = data["pages"][0]["data"][0]["hadith"]
        page[0]["body"] = '<p>Start <a href="#outer">outer <a href="#inner">inner</a> end</a>.</p>'
        result = self.run_import(data)
        self.assertEqual(self.rows(result, "en")[0]["text"], "Start outer inner end.")
        evidence = json.loads((self.output / "mapping-candidates.json").read_bytes())
        references = evidence["rows"][0]["hadith"][0]["references"]
        self.assertEqual(references, [{"href": "#inner", "label": "inner"},
                                      {"href": "#outer", "label": "outer inner end"}])

    def test_exact_same_official_record_can_supply_named_english_grade_when_enabled(self):
        data = response("nasai")
        en = data["pages"][0]["data"][0]["hadith"][0]
        en["grades"] *= 2
        receipt = self.run_import(data, include_english_grades=True)
        self.assertEqual(receipt["rowsWithSameRecordEnglishGrades"], 2)
        grades = self.rows(receipt, "ar")[0]["grades"]
        self.assertEqual([(g["grade"], g["label"], g["authority"]) for g in grades],
                         [("unknown", " Good ", "Reviewer")])
        rows = json.loads((self.output / "mapping-candidates.json").read_bytes())["rows"]
        self.assertEqual(rows[0]["gradeProjection"], {"sourceLocale": "en", "sourceURN": 101})

    def test_english_grade_projection_requires_bodies_author_and_no_arabic_label(self):
        data = response()
        pages = data["pages"]
        en1, ar1 = pages[0]["data"][0]["hadith"]
        en2, ar2 = pages[1]["data"][0]["hadith"]
        ar1["grades"] = [{"grade": "صحيح", "graded_by": ""}]
        en2["grades"] = [{"grade": "Sahih", "graded_by": None}, {"grade": " ", "graded_by": "Grader"}]
        result = self.run_import(data, include_english_grades=True)
        self.assertEqual(result["rowsWithSameRecordEnglishGrades"], 0)
        self.assertEqual([row["grades"] for row in self.rows(result, "ar")], [[], []])

    def test_english_grade_never_matches_another_official_record(self):
        data = response()
        first, second = data["pages"]
        first["data"][0]["hadith"].pop(1)
        second["data"][0]["hadith"][0]["body"] = ""
        result = self.run_import(data, include_english_grades=True)
        self.assertEqual(result["rowsWithSameRecordEnglishGrades"], 0)
        self.assertEqual(self.rows(result, "ar")[0]["grades"], [])

    def test_existing_named_arabic_grade_wins_and_missing_english_urn_is_rejected(self):
        data = response()
        en, ar = data["pages"][0]["data"][0]["hadith"]
        en["urn"] = None
        with self.assertRaisesRegex(ValueError, "source URN"):
            self.run_import(data, include_english_grades=True)
        en["urn"] = 101
        ar["grades"] = [{"grade": "حسن", "graded_by": "Arabic Reviewer"}]
        receipt = self.run_import(data, include_english_grades=True)
        grades = self.rows(receipt, "ar")[0]["grades"]
        self.assertEqual([(g["label"], g["authority"]) for g in grades], [("حسن", "Arabic Reviewer")])
        self.assertEqual(receipt["rowsWithSameRecordEnglishGrades"], 1)

    def test_another_exact_language_does_not_become_english_grade_evidence(self):
        data = response()
        for page in data["pages"]:
            page["data"][0]["hadith"][0]["lang"] = "en-US"
        result = self.run_import(data, include_english_grades=True)
        self.assertEqual(result["rowsWithSameRecordEnglishGrades"], 0)
        self.assertEqual(result["layers"]["en-US"]["passages"], 2)
        self.assertEqual([row["grades"] for row in self.rows(result, "ar")], [[], []])
