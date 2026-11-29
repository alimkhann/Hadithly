"""Check record accounting, crosswalk ambiguity, and the aggregate evidence."""

import unittest
from pathlib import Path
from tempfile import TemporaryDirectory

from audit import (
    BASELINE_DIR,
    RIGHTS,
    ROOT,
    BaselineIndex,
    Edition,
    arabic_key,
    had41,
    language_matrix,
    load_json,
    receipt,
)


def bukhari_text(identifier, text, **fields):
    return {
        "source": "sunnah-now", "collection": "bukhari", "locale": "ar",
        "scope": "full-book", "id": identifier, "text": text, **fields,
    }


class RecordTests(unittest.TestCase):
    def test_arabic_comparison_matches_had41_rules(self):
        for text in ("أَثَرٌ۩", "ى ٱلْعِلْمُ ـ أُخِذَ", "﷽", "قَالَ إِبْرَاهِيمُ", "Rāwī ۞"):
            self.assertEqual(arabic_key(text), had41.arabic_key(text))

    def test_split_and_ambiguous_matches_keep_original_references(self):
        baseline = BaselineIndex([
            bukhari_text("0", "خبر مقدم"),
            bukhari_text("1", "نص أول"),
            bukhari_text("2a", "نص ثان"),
            bukhari_text("3", "نص مكرر"),
            bukhari_text("4", "نص مكرر"),
        ])
        edition = Edition("candidate", "bukhari", "print-a", "ar")
        for identifier, value in (("88", "نص أول نص ثان"), ("3b", "نص مكرر"), ("0", "خَبَر مُقَدَّم")):
            edition.add(bukhari_text(identifier, value), {})
        result = edition.result(baseline, {})
        mapping = result["arabic_crosswalk_candidates"]["sunnah-now"]
        self.assertEqual(mapping["counts"]["unique_same_display_id"], 1)
        self.assertEqual(mapping["examples"]["ambiguous_exact_candidate"][0]["baseline_ids"], ["3", "4"])
        self.assertEqual(mapping["examples"]["candidate_equals_join_of_two_baseline_rows"][0]["baseline_ids"], ["1", "2a"])
        self.assertEqual(result["non_decimal_display_id"], 1)
        self.assertEqual(result["nonempty"], 3)

    def test_crosswalk_uses_one_arabic_baseline_edition(self):
        baseline = BaselineIndex([
            bukhari_text("57", "نص", source="fawaz", crosswalk_edition=True),
            bukhari_text("57", "نَص", source="fawaz", crosswalk_edition=False),
        ])
        edition = Edition("candidate", "bukhari", "print-a", "ar")
        edition.add(bukhari_text("57", "نص"), {})
        self.assertEqual(edition.mapping(baseline, "fawaz")["counts"]["unique_same_display_id"], 1)

    def test_blank_text_duplicate_labels_and_locale_pairing(self):
        baseline = BaselineIndex([bukhari_text("1", "Translation", locale="en", arabic="صحيح")])
        edition = Edition("candidate", "bukhari", "print-a", "en")
        baseline_texts = baseline.translation_to_arabic["bukhari", "en"]
        edition.add(bukhari_text("005.1", "", record_id="1"), baseline_texts)
        edition.add(bukhari_text("005.1", "Translation", record_id="2", arabic="مختلف"), baseline_texts)
        edition.add(bukhari_text("005.2", "[AI-translation] label", record_id="3"), baseline_texts)
        result = edition.result(baseline, {})
        self.assertEqual(result["empty_fields"], 1)
        self.assertEqual(result["display_id_collision_extra_rows"], 1)
        self.assertEqual(result["id_collision_extra_rows"], 0)
        self.assertEqual(result["known_translation_with_different_arabic"], 1)
        self.assertEqual(result["flagged_machine_translation"], 1)

    def test_digest_change_rejected(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            path = root / "example.csv"
            info = {"path": path.name, "url": "https://example.invalid/example.csv", "version": "1"}
            path.write_text("fixture\n")
            expected = receipt(root, info, None)
            path.write_text("changes\n")
            with self.assertRaisesRegex(ValueError, "differs"):
                receipt(root, info, expected)


class EvidenceTests(unittest.TestCase):
    def test_committed_matrix_and_language_grid(self):
        report = load_json(ROOT / "coverage.json")
        historical = load_json(BASELINE_DIR / "coverage.json")
        sources = {source["id"]: source for source in report["sources"]}
        summaries = {item["source"]: item for item in report["candidate_summary"]}
        self.assertEqual(sources.keys(), summaries.keys())
        self.assertEqual(report["baseline"]["edition_locale_rows"], len(historical["coverage"]))
        results = {}
        for row in report["coverage"]:
            self.assertIn(row["source"], sources)
            self.assertEqual(row["rows"], row["empty_fields"] + row["nonempty"])
            self.assertLessEqual(row["unique_nonempty_ids"], row["nonempty"])
            self.assertLessEqual(row["distinct_comparison_texts"], row["nonempty"])
            self.assertTrue(set(RIGHTS) <= row["rights"].keys())
            results[row["source"]] = results.get(row["source"], 0) + row["rows"]
        for source in sources.values():
            self.assertEqual(summaries[source["id"]]["rows"], results.get(source["id"], 0))
            for artifact in source["artifacts"]:
                self.assertRegex(artifact["sha256"], r"^[0-9a-f]{64}$")
                self.assertGreater(artifact["bytes"], 0)
        with TemporaryDirectory() as folder:
            output = Path(folder) / "grid.csv"
            language_matrix(output, report["coverage"], historical)
            self.assertEqual(output.read_bytes(), (ROOT / "language-collection.csv").read_bytes())


if __name__ == "__main__":
    unittest.main()
