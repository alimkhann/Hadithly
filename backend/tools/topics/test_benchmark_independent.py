import unittest

import benchmark_independent as b
import classify as c


class IndependentReceiptTest(unittest.TestCase):
    def setUp(self):
        self.receipt = {
            "model": c.LOCAL,
            "fixtureSHA256": b.FIXTURE_SHA256,
            "questionsSHA256": b.question_hash(),
            "threshold": c.THRESHOLD,
        }

    def test_exact_current_profile_is_bound(self):
        self.assertTrue(b.validate_receipt(self.receipt))

    def test_changed_profile_is_rejected_even_with_historical_flag(self):
        for key, wrong in (("questionsSHA256", "0" * 64), ("threshold", 0.95)):
            with self.subTest(key=key), self.assertRaises(ValueError):
                b.validate_receipt({**self.receipt, key: wrong}, True)

    def test_historical_requires_both_fields_absent_and_explicit_opt_in(self):
        missing = {
            key: value for key, value in self.receipt.items() if key != "threshold"
        }
        with self.assertRaises(ValueError):
            b.validate_receipt(missing, True)
        legacy = {
            key: value for key, value in missing.items() if key != "questionsSHA256"
        }
        with self.assertRaises(ValueError):
            b.validate_receipt(legacy)
        self.assertFalse(b.validate_receipt(legacy, True))
