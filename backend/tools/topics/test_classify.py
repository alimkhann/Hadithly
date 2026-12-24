import json
import tempfile
import unittest
from pathlib import Path
from unittest.mock import Mock, patch

import classify as c
from evaluate import evaluate


class TopicRun(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.path = Path(folder.name) / "run.json"
        self.reply = {
            "model": c.LOCAL,
            "answers": {key: {"type": "noul", "noul": 0.99} for key in c.QUESTIONS},
            "usage": {"input_tokens": 200, "output_tokens": 0},
        }
        self.decide = Mock(return_value=self.reply)
        self.grant = Mock()
        self.titles = c.titles()
        self.gold = {
            "labels": {str(i): [] for i in range(1, 43)},
            "negatives": [[1, "anger"]],
        }
        self.gold["labels"]["16"] = ["anger"]

    def run_batch(self, budget=4, batch=2):
        return c.run_batch(self.path, c.LOCAL, budget, batch, self.grant, self.decide)

    def test_independent_questions_use_only_allowlisted_titles(self):
        state = self.run_batch()
        request = self.decide.call_args_list[0].args[0]
        self.assertEqual(request["state"], self.titles[0])
        self.assertEqual(set(request), {"model", "state", "questions"})
        self.assertEqual(len(request["questions"]), 9)
        self.assertEqual({q["type"] for q in request["questions"].values()}, {"noul"})
        self.assertEqual(list(state["results"]), ["1", "2"])
        self.assertEqual(c.shown(self.titles[0], state["results"]["1"]), ["intention"])
        self.assertEqual(
            set(c.shown("Pilgrimage and fasting", state["results"]["1"])),
            {"pilgrimage", "fasting"},
        )
        self.assertEqual(c.shown("Fasting", {"fasting": 0.89}), [])
        self.assertEqual(
            c.shown("Praying with raised hands", state["results"]["1"]), []
        )

    def test_revoked_grant_does_not_consume_attempt(self):
        self.grant.side_effect = PermissionError
        with self.assertRaises(PermissionError):
            self.run_batch()
        self.decide.assert_not_called()

    def test_interrupted_attempt_counts_across_resume(self):
        self.decide.side_effect = [self.reply, KeyboardInterrupt, self.reply]
        with self.assertRaises(KeyboardInterrupt):
            self.run_batch()
        state = self.run_batch(budget=3)
        self.assertEqual(state["attempts"], 3)
        self.assertEqual(list(state["results"]), ["1", "2"])
        self.assertEqual(self.decide.call_args_list[1], self.decide.call_args_list[2])
        self.run_batch(budget=3)
        self.assertEqual(self.decide.call_count, 3)

    def test_bad_response_does_not_become_abstention(self):
        for value in [True, 1.1, -1, None, float("nan")]:
            self.reply["answers"]["prayer"]["noul"] = value
            with self.assertRaises(ValueError):
                self.run_batch(budget=8)
        self.assertEqual(json.loads(self.path.read_text())["results"], {})
        self.reply["model"] = "jev-latest"
        with self.assertRaises(ValueError):
            self.run_batch(budget=8)

    def test_checkpoint_cannot_cross_profiles(self):
        self.run_batch()
        with self.assertRaises(ValueError):
            c.run_batch(self.path, c.JEV, 4, 1, self.grant, self.decide)
        self.assertEqual(self.decide.call_count, 2)

    def test_jev_contract_and_score_validation(self):
        self.reply["model"] = c.JEV
        state = c.run_batch(self.path, c.JEV, 1, 1, self.grant, self.decide)
        payload = self.decide.call_args.args[0]
        self.assertEqual(payload["model"], "jev-1.16.0")
        self.assertEqual(state["profile"]["model"], payload["model"])
        self.assertEqual(state["inputTokens"], 200)
        state["results"]["1"]["prayer"] = 2
        c.save(self.path, state)
        with self.assertRaises(ValueError):
            c.run_batch(self.path, c.JEV, 2, 1, self.grant, self.decide)
        self.assertEqual(self.decide.call_count, 1)

    def test_changed_source_and_zero_budget_make_no_calls(self):
        with self.assertRaises(ValueError):
            c.verified(b"[]", c.PACK)
        self.run_batch(budget=0)
        self.decide.assert_not_called()

    def test_no_unscored_catalog_replaces_existing_one(self):
        output = self.path.parent / "existing.json"
        output.write_bytes(b"previous")
        rows = {str(i): dict.fromkeys(c.QUESTIONS, 0) for i in range(1, 43)}
        with patch.object(
            c, "evaluate", side_effect=lambda rows: evaluate(rows, self.gold)
        ):
            with self.assertRaises(ValueError):
                c.export({"results": rows}, list(range(42)), output)
        self.assertEqual(output.read_bytes(), b"previous")

    def test_successful_evaluation_exports_a_held_catalog(self):
        output = self.path.parent / "catalog.json"
        rows = {str(i): dict.fromkeys(c.QUESTIONS, 0) for i in range(1, 43)}
        rows["16"]["anger"] = 1
        with patch.object(
            c, "evaluate", side_effect=lambda rows: evaluate(rows, self.gold)
        ):
            c.export(
                {"profile": {"model": c.LOCAL}, "results": rows},
                [str(i) for i in range(42)],
                output,
            )
        value = json.loads(output.read_text())
        self.assertFalse(value["presentationEnabled"])
        self.assertEqual(value["entries"][0]["topics"], ["anger"])
