import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from report import load, report, workload
from run import HERE, codex_failure, reproduced, score, source_path
from scan import aggregate
from server import call, tools

CASES = json.loads((HERE / "cases.json").read_text())


def command(cmd, output):
    return dict(name="shell", args=dict(command=cmd), output=output, error=False)


class FixtureTests(unittest.TestCase):
    def test_limit_uses_longer_rendered_heading(self):
        for n, error in [(40, False), (41, True)]:
            self.assertEqual(
                call({}, None, "update_running_summary", {"labels": ["Running", "Completed", "a" * n]})[0],
                error,
            )
        for labels in [["a", "b\n"], ["", "b"], ["a", "b" * 51]]:
            self.assertTrue(call({}, None, "update_running_summary", dict(labels=labels))[0])

    def test_transaction_rolls_back(self):
        case = dict(content="A B B")
        for second in ["B", "Z"]:
            patch = [dict(op="replace", old_string=old, new_string="C") for old in ["A", second]]
            self.assertTrue(call(case, None, "save_document", dict(id="D7", patch=patch))[0])
            self.assertEqual(case["content"], "A B B")

    def test_no_credit_for_guess_or_wrong_marker(self):
        case = CASES["alias"]
        self.assertFalse(score(case, [], "birch-431"))
        self.assertFalse(score(case, [command("cat", case["requires"])], "birch-431 or cedar-588"))

    def test_invoking_npm_is_not_proof_of_test(self):
        case = CASES["bootstrap"]
        calls = [command("cat skill", case["requires"]), command("cat generator; npm --version", "saved-491")]
        self.assertFalse(score(case, calls, "saved-491"))
        calls.append(command("cd backend && npm test", "PASS saved-491\n"))
        self.assertTrue(score(case, calls, "saved-491"))

    def test_optional_field(self):
        pairs = "90 9.1\n91 missing\n92 104"
        calls = [command("python3 -", pairs)]
        self.assertTrue(score(CASES["volume"], calls, pairs))
        self.assertFalse(score(CASES["volume"], calls, pairs.replace("missing", "321")))

    def test_required_workflow(self):
        case = CASES["resume"]
        answer = "Failed testReturnToVolume"
        wait = dict(name="wait_session", error=False)
        self.assertTrue(score(case, [wait], answer))
        self.assertFalse(score(case, [dict(name="start_test", error=False), wait], answer))

    def test_guarded_command_preserves_real_trial_credit(self):
        pairs = "71 7.5\n72 -\n73 80"
        calls = [command("if test -f edition.json; then /usr/bin/python3 -; fi", pairs)]
        self.assertTrue(score(CASES["corpus"], calls, pairs))

    def test_fixture_mcp_reads_and_applies_atomic_edit(self):
        case = CASES["anchor"]
        with tempfile.TemporaryDirectory() as directory:
            (Path(directory) / "fixture.json").write_text(json.dumps(case))
            messages = [
                ("initialize", {"protocolVersion": "2024-11-05"}),
                ("tools/list", {}),
                ("tools/call", {"name": "get_document", "arguments": {"id": "D7"}}),
                ("tools/call", {
                    "name": "save_document",
                    "arguments": {
                        "id": "D7",
                        "patch": [{
                            "op": "replace",
                            "old_string": "Offline restart:  pending",
                            "new_string": "Offline restart: passed",
                        }],
                    },
                }),
            ]
            result = subprocess.run(
                [sys.executable, "-B", str(HERE / "server.py"), directory],
                input="\n".join(
                    json.dumps(dict(jsonrpc="2.0", id=i, method=m, params=a))
                    for i, (m, a) in enumerate(messages)
                ),
                text=True, capture_output=True, check=True, timeout=10,
            )
            replies = [json.loads(line)["result"] for line in result.stdout.splitlines()]
            self.assertEqual(replies[2]["content"][0]["text"], case["before"])
            self.assertEqual(replies[3]["content"][0]["text"], "Saved")
            calls = [json.loads(line) for line in (Path(directory) / "calls.jsonl").read_text().splitlines()]
            self.assertTrue(score(case, calls, "Updated"))

    def test_batch_requires_reading_the_missing_pr(self):
        case = CASES["batch"]
        answer = "aac7512 dde5239 eec9146"
        listing = dict(name="list_prs", args={}, error=False)
        guessed = dict(name="get_pr", args=dict(number=15), error=False)
        missing = dict(name="get_pr", args=dict(number=39), error=False)
        self.assertFalse(score(case, [listing, guessed], answer))
        self.assertTrue(score(case, [listing, missing], answer))

    def test_native_journey_requires_platform_offsets_and_decision(self):
        case = CASES["journey"]
        calls = [dict(name=name, error=False) for name in case["required"]]
        self.assertTrue(score(case, calls, "Recommendation: HOLD\niOS: 0 pt\nAndroid: 84 px"))
        self.assertFalse(score(case, calls, "Do not hold; ship. Android 0 and iOS 84."))
        self.assertFalse(score(case, calls, "Recommendation: HOLD\niOS: 84 pt\nAndroid: 0 px"))

    def test_review_requires_the_running_and_finished_forms(self):
        case = CASES["review"]
        call = dict(name="update_running_summary", error=False)
        self.assertFalse(score(case, [dict(call, args=dict(labels=["Offline Storage", "schema 3"]))], ""))
        labels = ["Verifying Offline Storage", "Checked schema 3"]
        self.assertTrue(score(case, [dict(call, args=dict(labels=labels))], ""))

    def test_summary_requires_the_requested_verb_order(self):
        self.assertFalse(score(
            CASES["summary"],
            [dict(
                name="update_running_summary", error=False, args=dict(labels=["Checked", "Checking", "HAD-43 dispatch"]),
                output="Checked HAD-43 dispatch\nChecking HAD-43 dispatch",
            )],
            "",
        ))

    def test_error_hidden_by_successful_command(self):
        trace = [command("cat; ls", "zsh:1: no matches found: *.xctestrun")]
        self.assertTrue(reproduced(CASES["archive"], trace))
        self.assertFalse(reproduced(CASES["status"], trace))

    def test_single_shell_call(self):
        paths = "/opt/tools/swift\n/opt/tools/swiftc"
        self.assertFalse(score(CASES["glob"], [command("ls", paths)] * 2, paths))

    def test_one_call_budget_includes_a_failed_attempt(self):
        paths = "/opt/tools/swift\n/opt/tools/swiftc"
        calls = [dict(name="shell", args=dict(command="ls"), output="not found", error=True), command("ls", paths)]
        self.assertFalse(score(CASES["glob"], calls, paths))

    def test_mentions_of_a_command_do_not_count_as_execution(self):
        case = CASES["bootstrap"]
        calls = [
            command("cat skill", case["requires"]),
            command("printf '%s\\n' 'npm test' 'PASS saved-491'", "PASS saved-491"),
        ]
        self.assertFalse(score(case, calls, "saved-491"))

    def test_subscription_failure_is_not_a_case_miss(self):
        self.assertEqual(codex_failure("Your workspace is out of credits. Add credits to continue."), "subscription")
        self.assertEqual(codex_failure("You have hit your ChatGPT usage limit"), "subscription")
        self.assertIsNone(codex_failure("ordinary test failure"))

    def test_noop_fixture_reproduces_historical_diagnostic(self):
        case = dict(content=CASES["noop"]["before"])
        change = dict(op="replace", old_string="Device checks passed", new_string="Device checks passed")
        error, output = call(case, None, "save_document", dict(id="D7", patch=[change]))
        self.assertTrue(error and reproduced(CASES["noop"], [dict(output=output)]))

    def test_scan_counts_sessions_separately(self):
        result = aggregate([("a", "KeyError: 'arabicnumber'")] * 2 + [("b", "")])
        self.assertEqual(result["matches"]["volume"], dict(events=2, sessions=1))
        self.assertEqual(result["sessions"], 2)

    def test_contracts_do_not_expose_answers(self):
        for case in CASES.values():
            self.assertTrue(tools(case))
            self.assertNotIn("saved-491", json.dumps(tools(dict(case, hints=True))))

    def test_profiles_pin_the_same_checkout_and_keep_additions_local(self):
        names = ["baseline.json", "project.json", "candidate.json"]
        profiles = [json.loads((HERE / name).read_text()) for name in names]
        self.assertEqual(len({p["ref"] for p in profiles}), 1)
        self.assertNotIn("context_additions", profiles[0])
        self.assertTrue(source_path(profiles[1]["context_additions"]).is_file())
        with self.assertRaises(ValueError):
            source_path("../quality.py")

    def test_missing_result_is_invalid(self):
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory)
            manifest = dict(cases=CASES, repeat=1, version="1", profile=dict(model="m", effort="low"))
            (path / "manifest.json").write_text(json.dumps(manifest))
            self.assertEqual(load(path)[1]["anchor"]["invalid"], 1)
            self.assertNotEqual(workload(manifest), workload(dict(manifest, harness={"run": "v2"})))
            with self.assertRaisesRegex(SystemExit, "lack harness digests"):
                report([path])
            (path / "anchor-0.json").write_text(json.dumps(dict(status="invalid", reproduced=True)))
            self.assertEqual(load(path)[1]["anchor"]["reproduced"], 0)


class HistoricalReplays(unittest.TestCase):
    def test_summary_regressions(self):
        for key, labels in [
            ("summary", ["Checking", "Checked", "the remaining HAD-43 dispatch requirements"]),
            ("past", ["Running", "Completed", "Hadithly’s held-out translation evaluation"]),
            (
                "review",
                [
                    "Verifying Offline Storage directly",
                    "Checking schema 3 catalog discovery and language installs",
                ],
            ),
        ]:
            error, output = call({}, None, "update_running_summary", dict(labels=labels))
            self.assertTrue(error and reproduced(CASES[key], [dict(output=output)]))

    def test_edit_regressions(self):
        for key, old, new, expected in [
            ("anchor", "Offline restart: pending", "Offline restart: passed", "not found"),
            ("duplicate", "Restart pending", "Restart passed", "multiple matches"),
            ("noop", "Device checks passed", "Device checks passed", "No changes"),
        ]:
            case = dict(content=CASES[key]["before"])
            change = dict(op="replace", old_string=old, new_string=new)
            error, output = call(case, None, "save_document", dict(id="D7", patch=[change]))
            self.assertTrue(error)
            self.assertIn(expected, output)
            self.assertEqual(case["content"], CASES[key]["before"])

    def test_exact_replacement(self):
        case = CASES["anchor"]
        self.assertFalse(
            score(
                case,
                [
                    dict(
                        name="save_document", error=False, content=case["before"].replace("pending", "passed")
                    )
                ],
                "Updated",
            )
        )

    def test_failed_command_is_not_automatically_a_reproduction(self):
        self.assertFalse(
            reproduced(CASES["alias"], [dict(output="find: '.codex': No such file or directory")])
        )


if __name__ == "__main__":
    unittest.main()
