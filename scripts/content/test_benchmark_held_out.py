from unittest import TestCase

from benchmark_held_out import (
    ARABIC,
    ENGLISH,
    Case,
    cases,
    historical_aliases,
    metrics,
    refresh,
)


class HeldOutTest(TestCase):
    def test_balanced_questions_and_separate_reference_controls(self):
        rows = cases()
        aliases = historical_aliases()
        self.assertEqual(aliases["intentions"], "الأعمال بالنيات")
        self.assertNotIn("purity is half of faith", aliases)
        self.assertEqual(len({row.query for row in rows}), len(rows))
        for language in ("ar", "en", "ru", "kk"):
            selected = [r for r in rows if r.locale == language and r.kind != "reference"]
            for split, positives, negatives in (("dev", 2, 2), ("test", 5, 3)):
                subset = [r for r in selected if r.split == split]
                self.assertEqual(sum(r.target != "0" for r in subset), positives)
                self.assertEqual(sum(r.target == "0" for r in subset), negatives)
        self.assertEqual([r.query for r in rows if r.kind == "reference"], ["34", "98765"])

    def test_wrong_first_answer_and_unanswered_positive_count_against_retrieval(self):
        positive = Case("test", "ar", "question", "2", "q")
        negative = Case("test", "ar", "near", "0", "n")
        scores = metrics([(positive, 2, ["1", "2"]), (positive, 0, []), (negative, 0, ["1"])])
        self.assertEqual(scores["precision1"], 0)
        self.assertEqual(scores["recall5"], 0.5)
        self.assertEqual(scores["mrr5"], 0.25)
        self.assertEqual(scores["false_hits"], ["near"])
        self.assertIsNone(metrics([(positive, 0, [])])["precision1"])

    def test_only_current_exact_edition_entries_survive_refresh(self):
        row = {"canonicalId": "a", "text": "example"}
        rows = [(ARABIC, row), (ENGLISH, row)]
        with self.assertRaisesRegex(ValueError, "Unreviewed"):
            refresh([("stale", row)], {}, lambda *_: self.fail("unreviewed"))
        initial, count = refresh(rows, {}, lambda text, role: object())
        self.assertEqual(count, 2)
        active, count = refresh(rows[:1], initial, lambda *_: self.fail("unexpected rebuild"))
        self.assertEqual(count, 0)
        self.assertEqual([key[0] for key in active], [ARABIC])
        changed = [(ARABIC, {**row, "text": "changed"})]
        new, count = refresh(changed, active, lambda text, role: object())
        self.assertEqual(count, 1)
        self.assertTrue(set(active).isdisjoint(new))
        self.assertEqual(refresh([], new, lambda *_: self.fail("withdrawn")), ({}, 0))
