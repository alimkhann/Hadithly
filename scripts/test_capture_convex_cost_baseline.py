"""Exercise the cost-capture CLI against a fake local Convex executable."""

import json
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SOURCE = Path(__file__).with_name("capture-convex-cost-baseline.py")
WINDOW = ("1970-01-01T00:01:40Z", "1970-01-01T00:03:20Z")


class CaptureCostBaselineTest(unittest.TestCase):
    def capture(self, unit="calls", timestamps=None):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            script = root / "scripts" / SOURCE.name
            executable = root / "backend/node_modules/.bin/convex"
            script.parent.mkdir()
            executable.parent.mkdir(parents=True)
            shutil.copyfile(SOURCE, script)
            usage = {
                "seedStatus": "complete",
                "metrics": {
                    "functionCalls": {"unit": unit, "usage": {"current_day": 9, "current_month": 61}},
                    "databaseIoGb": {"unit": "GB", "usage": {"current_day": 0, "current_month": 0.01}},
                },
            }
            logs = [
                {"kind": "Completion", "identifier": "actions/hadithData:getReaderPage", "timestamp": timestamp}
                for timestamp in (timestamps or [])
            ]
            executable.write_text(
                f"#!{sys.executable}\n"
                "import sys\n"
                f"if sys.argv[1:] == ['deployment', 'usage', '--deployment', 'fixture', '--json']: print({json.dumps(usage)!r})\n"
                f"elif sys.argv[1:] == ['logs', '--deployment', 'fixture', '--history', '1', '--jsonl']: print({chr(10).join(map(json.dumps, logs))!r})\n"
                "else: sys.exit(67)\n",
                encoding="utf-8",
            )
            executable.chmod(0o700)
            output = root / "capture.json"
            command = [sys.executable, str(script), "--deployment", "fixture", "--output", str(output)]
            if timestamps is not None:
                command += [
                    "--log-history", "1", "--log-sample-seconds", "1",
                    "--since", WINDOW[0], "--until", WINDOW[1],
                ]
            result = subprocess.run(command, capture_output=True, text=True, timeout=5, check=False)
            return result, json.loads(output.read_text(encoding="utf-8")) if output.exists() else None

    def test_rejects_unit_from_a_different_metric(self):
        result, output = self.capture("dollars")
        self.assertEqual(result.returncode, 1)
        self.assertIsNone(output)

    def test_accepts_the_expected_units(self):
        result, output = self.capture()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(output["metrics"]["functionCalls"]["unit"], "calls")
        self.assertEqual(output["metrics"]["databaseIoGb"]["unit"], "GB")

    def test_reports_both_edges_without_counting_outside_window(self):
        result, output = self.capture(timestamps=[99, 100, 199, 200])
        self.assertEqual(result.returncode, 0, result.stderr)
        sample = output["sampledExecutionLogs"]
        self.assertIs(sample["historyReachesWindowStart"], True)
        self.assertIs(sample["observedCompletionAtOrAfterWindowEnd"], True)
        self.assertEqual(sample["functions"]["actions/hadithData:getReaderPage"]["completionEvents"], 2)
        self.assertIsNone(sample["functions"]["actions/hadithData:getReaderPage"]["databaseReadDocuments"])

    def test_distinguishes_unobserved_end_and_no_completions(self):
        result, output = self.capture(timestamps=[99, 150])
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIs(output["sampledExecutionLogs"]["observedCompletionAtOrAfterWindowEnd"], False)
        result, output = self.capture(timestamps=[])
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIsNone(output["sampledExecutionLogs"]["observedCompletionAtOrAfterWindowEnd"])

    def capture_retained_local_log(self, logs, extra_args=()):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            script = root / "scripts" / SOURCE.name
            script.parent.mkdir()
            shutil.copyfile(SOURCE, script)
            source = root / "events.jsonl"
            source.write_bytes(b"\n".join(
                event if isinstance(event, bytes) else (event if isinstance(event, str) else json.dumps(event)).encode()
                for event in logs
            ))
            output = root / "capture.json"
            command = [
                sys.executable, str(script), "--local-log", str(source), "--output", str(output),
                "--since", WINDOW[0], "--until", WINDOW[1], *extra_args,
            ]
            result = subprocess.run(command, capture_output=True, text=True, timeout=5, check=False)
            return result, json.loads(output.read_text(encoding="utf-8")) if output.exists() else None

    def test_replays_local_file_reads_without_hosted_usage_command(self):
        def completion(timestamp, identifier, stats):
            return {"kind": "Completion", "identifier": identifier, "timestamp": timestamp,
                    "usageStats": stats, "privatePayload": "DO NOT COPY"}

        route = "GET /content/layered/" + "/".join(["a" * 64, "b" * 64, "c" * 64])
        result, output = self.capture_retained_local_log([
            completion(99, route, {"storageReadBytes": 9000}),
            completion(100, route, {"storageReadBytes": 2048, "storageWriteBytes": 0,
                                    "databaseIoReadBytes": 64, "networkEgressBytes": 17}),
            completion(198, "GET /content/layered/*", {"storageReadBytes": 0, "storageWriteBytes": 0,
                                                   "databaseIoReadBytes": 0, "networkEgressBytes": 0}),
            completion(199, "actions/hadithData:getReaderPage", {"databaseIoReadBytes": 64}),
            completion(200, route, {"storageReadBytes": 9000}),
        ])
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIsNone(output["deployment"])
        self.assertIsNone(output["metrics"])
        sample = output["sampledExecutionLogs"]
        row = sample["functions"]["GET /content/layered/"]
        self.assertEqual(row["completionEvents"], 2)
        self.assertEqual(row["storageReadBytes"], 2048)
        self.assertEqual(row["storageWriteBytes"], 0)
        self.assertEqual(row["databaseIoReadBytes"], 64)
        self.assertEqual(row["networkEgressBytes"], 17)
        self.assertIsNone(sample["functions"]["actions/hadithData:getReaderPage"]["storageReadBytes"])
        self.assertTrue(sample["historyReachesWindowStart"])
        self.assertTrue(sample["observedCompletionAtOrAfterWindowEnd"])
        self.assertNotIn("DO NOT COPY", json.dumps(output))
        self.assertNotIn(route, json.dumps(output))

    def test_attributes_exact_search_and_paged_saved_functions(self):
        names = ("hadiths:search", "hadiths:searchEnglish", "librarySync:savedHead",
                 "librarySync:savedFactsPage", "librarySync:savedReference", "librarySync:savedText")
        result, report = self.capture_retained_local_log([
            {"kind": "Completion", "timestamp": 130, "identifier": name,
             "cachedResult": True, "usageStats": {"databaseReadDocuments": 2}}
            for name in (*names, "librarySync:savedFactsPage:fixture-private-suffix")
        ])
        self.assertEqual(result.returncode, 0, result.stderr)
        functions = report["sampledExecutionLogs"]["functions"]
        self.assertEqual(set(functions), {*names, "other"})
        self.assertTrue(all(functions[name]["databaseReadDocuments"] == 2 for name in names))
        self.assertTrue(all(functions[name]["cachedResultEvents"] == 1 for name in names))
        self.assertEqual(functions["other"]["completionEvents"], 1)
        self.assertNotIn("fixture-private-suffix", json.dumps(report))

    def test_retained_local_log_rejects_live_log_flags(self):
        result, output = self.capture_retained_local_log([], ["--log-sample-seconds", "1"])
        self.assertNotEqual(result.returncode, 0)
        self.assertIsNone(output)

    def test_unknown_identifiers_are_aggregated_without_echoing_values(self):
        identifiers = ["account:private_subject_8372", "https://private.example/secret-user", "f" * 64]
        result, output = self.capture_retained_local_log([
            {"kind": "Completion", "timestamp": 130, "identifier": identifier,
             "usageStats": {"storageReadBytes": 1}} for identifier in identifiers
        ])
        self.assertEqual(result.returncode, 0, result.stderr)
        sample = output["sampledExecutionLogs"]
        self.assertEqual(set(sample["functions"]), {"other"})
        self.assertEqual(sample["functions"]["other"]["storageReadBytes"], 3)
        for identifier in identifiers:
            self.assertNotIn(identifier, json.dumps(output))
        self.assertEqual(sample["quality"], {"partial": False, "rejectedOrTruncatedRecords": 0})

    def test_marks_malformed_records_partial_without_leaking_them(self):
        result, output = self.capture_retained_local_log([
            {"kind": "Completion", "timestamp": 130, "identifier": "collections:getOutline"},
            {"kind": "Progress", "message": "not a completion"},
            {"kind": "Completion", "timestamp": "private_timestamp", "identifier": "collections:getOutline"},
            {"kind": "Completion", "timestamp": 131},
            {"kind": "Completion", "timestamp": 132, "identifier": "collections:getOutline", "usageStats": "bad"},
            "[]",
            '{"kind":"Completion","identifier":"truncated_private_value"',
        ])
        self.assertEqual(result.returncode, 0, result.stderr)
        sample = output["sampledExecutionLogs"]
        self.assertEqual(sample["quality"], {"partial": True, "rejectedOrTruncatedRecords": 5})
        self.assertEqual(sample["functions"]["collections:getOutline"]["completionEvents"], 1)
        self.assertNotIn("truncated_private_value", json.dumps(output))
        self.assertNotIn("private_timestamp", json.dumps(output))

    def test_truncated_utf8_tail_keeps_the_previous_completion(self):
        result, report = self.capture_retained_local_log([
            {"kind": "Completion", "timestamp": 130, "identifier": "collections:getOutline",
             "usageStats": {"storageReadBytes": 17}},
            b'{"kind":"Completion","identifier":"\xe2\x82',
        ])
        self.assertEqual(result.returncode, 0, result.stderr)
        sample = report["sampledExecutionLogs"]
        self.assertEqual(sample["quality"], {"partial": True, "rejectedOrTruncatedRecords": 1})
        self.assertEqual(sample["functions"]["collections:getOutline"]["storageReadBytes"], 17)

    def test_rejects_unbounded_or_fractional_counters_and_unbounded_action_memory(self):
        def completed(count, memory=64, duration=1):
            return {"kind": "Completion", "timestamp": 130, "identifier": "actions/hadithData:getReaderPage",
                    "udfType": "Action", "executionTime": duration,
                    "usageStats": {"storageReadBytes": count, "memoryUsedMb": memory}}
        result, report = self.capture_retained_local_log([
            completed(8), completed(10**309), completed(0.5), completed(10, 1e308, 1e308),
        ])
        self.assertEqual(result.returncode, 0, result.stderr)
        sample = report["sampledExecutionLogs"]
        self.assertEqual(sample["quality"], {"partial": True, "rejectedOrTruncatedRecords": 3})
        row = sample["functions"]["actions/hadithData:getReaderPage"]
        self.assertEqual(row["completionEvents"], 1)
        self.assertEqual(row["storageReadBytes"], 8)
        self.assertAlmostEqual(row["actionMemoryGbHours"], 64 / (1024 * 3600))

    def test_output_hard_link_cannot_overwrite_the_retained_log(self):
        with tempfile.TemporaryDirectory() as name:
            root = Path(name)
            source = root / "events.jsonl"
            previous = b'{}\n'
            source.write_bytes(previous)
            output = root / "capture.json"
            output.hardlink_to(source)
            result = subprocess.run([
                sys.executable, str(SOURCE), "--local-log", str(source), "--output", str(output),
                "--since", WINDOW[0], "--until", WINDOW[1],
            ], capture_output=True, text=True, timeout=5, check=False)
            self.assertNotEqual(result.returncode, 0)
            self.assertEqual(source.read_bytes(), previous)


if __name__ == "__main__":
    unittest.main()
