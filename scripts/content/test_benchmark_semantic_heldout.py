"""Offline tests for held-out evaluation invariants; the model and corpus are not fixtures."""

import tempfile
import unittest
from pathlib import Path

from benchmark_semantic_heldout import (
    ROOT,
    Case,
    accepted,
    calibrate,
    metrics,
    passage_windows,
    read_cases,
)


class SemanticHeldoutTest(unittest.TestCase):
    def test_real_fixture_has_fixed_balanced_splits(self):
        cases = read_cases(ROOT / "testdata/search-semantic-cases.tsv")
        for split, positives in (("calibration", 24), ("test", 36)):
            scoped = [case for case in cases if case.split == split]
            self.assertEqual(sum(bool(case.targets) for case in scoped), positives)
            self.assertEqual(sum(not case.targets for case in scoped), 12)

    def test_fixture_rejects_source_identity_leakage_and_shipped_alias(self):
        header = "split\tedition\ttargets\tar\ten\tru\tkk\n"
        base = "calibration\tara-bukhari\t3\tأين\tWhere\tГде\tҚайда\n"
        mutations = [
            ("test\tara-bukhari\t3\tمتى\tWhen\tКогда\tҚашан\n", "Source record leaked"),
            ("test\tara-bukhari\t4\tلماذا\tintentions\tПочему\tНеліктен\n", "shipped alias"),
        ]
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "cases.tsv"
            for mutation, error in mutations:
                with self.subTest(error=error):
                    path.write_text(header + base + mutation, encoding="utf-8")
                    with self.assertRaisesRegex(ValueError, error):
                        read_cases(path)

    def test_windows_overlap_and_cover_long_passages(self):
        for count in range(1, 145):
            terms = list(map(str, range(count)))
            chunks = [chunk.split() for chunk in passage_windows(" ".join(terms), 64)]
            self.assertEqual(set(terms), {term for chunk in chunks for term in chunk})
            self.assertTrue(all(len(chunk) <= 64 for chunk in chunks))
            self.assertTrue(all(set(left) & set(right) for left, right in zip(chunks, chunks[1:])))

    def test_calibration_blocks_false_hits_but_can_abstain_on_positives(self):
        positive = Case("calibration", "e", "ar", "positive", frozenset({"1"}))
        negative = Case("calibration", "e", "ar", "negative", frozenset())
        harder = Case("calibration", "e", "ar", "harder", frozenset({"3"}))
        threshold, report = calibrate({
            positive: ([("1", .82)], []),
            negative: ([("2", .81)], []),
            harder: ([("3", .80)], []),
        })
        self.assertGreater(threshold, .81)
        self.assertLessEqual(threshold, .82)
        self.assertEqual(report["correct_at_1"], 1)
        self.assertEqual(report["positive_abstained"], 1)
        self.assertEqual(report["negative_false_hits"], 0)
        heldout = Case("test", "e", "ar", "new negative", frozenset())
        eval_report = metrics([(positive, ["1"]), (heldout, accepted([("4", .9)], threshold))])
        self.assertEqual(eval_report["negative_false_hits"], 1)
