#!/usr/bin/env python3
import json
import os
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]


class ReleaseToolingTests(unittest.TestCase):
    def setUp(self):
        self.temporary = tempfile.TemporaryDirectory()
        self.addCleanup(self.temporary.cleanup)
        self.root = Path(self.temporary.name)

    def write(self, relative, content):
        path = self.root / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(content)
        return path

    def script(self, name):
        path = self.root / "scripts" / name
        path.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(REPO / "scripts" / name, path)
        return path

    def invoke(self, *command, env=None):
        return subprocess.run(
            command, cwd=self.root, env=env, capture_output=True, text=True, check=False
        )

    def test_launch_placeholders_and_scanner_errors_fail_closed(self):
        script = self.script("check-launch-site.sh")
        for name in (
            "index.html", "privacy/index.html", "support/index.html", "delete-account/index.html",
            "terms/index.html", "hadith/index.html", "styles.css", "vercel.json",
        ):
            self.write("site/" + name, "fixture")
        for name in ("apple-app-site-association.json", "assetlinks.template.json"):
            self.write("site/.well-known/" + name, (REPO / "site/.well-known" / name).read_text())
        command = ("bash", str(script), "--source")
        self.assertEqual(0, self.invoke(*command).returncode)
        self.write("site/index.html", "{{UNRESOLVED}}")
        placeholder = self.invoke(*command)
        self.assertNotEqual(0, placeholder.returncode)
        self.assertIn("publish-blocking placeholders", placeholder.stderr)
        self.write("site/index.html", "fixture")
        rg = self.write("bin/rg", '#!/bin/sh\nexit "$FIXTURE_RG_STATUS"\n')
        rg.chmod(0o755)
        env = {**os.environ, "PATH": str(rg.parent) + os.pathsep + os.environ["PATH"]}
        for status in (2, 127):
            with self.subTest(scanner_status=status):
                result = self.invoke(*command, env={**env, "FIXTURE_RG_STATUS": str(status)})
                self.assertNotEqual(0, result.returncode, result.stdout)
                self.assertIn("placeholder scan failed", result.stderr)

    def test_green_evidence_requires_an_observed_pass_and_rejects_errors(self):
        script = self.script("collect-native-refinement-evidence.py")
        output = self.root / "evidence.json"
        command = (sys.executable, str(script), "--output", str(output))
        self.assertEqual(0, self.invoke(*command).returncode)
        result = self.invoke(*command, "--require-green")
        self.assertNotEqual(0, result.returncode)
        self.assertIn("No passing", result.stderr)
        directory = self.root / "android"
        target = "android/TEST-fixture.xml"
        for result_xml, expected in (
            ("<testcase classname='fixture' name='pass'/>", "Passed"),
            ("<testcase classname='fixture' name='skip'><skipped/></testcase>", "Skipped"),
            ("<testcase classname='fixture' name='bad'><error/></testcase>", "Failed"),
        ):
            with self.subTest(result=expected):
                self.write(target, "<testsuite>" + result_xml + "</testsuite>")
                result = self.invoke(*command, "--require-green", "--android-unit-dir", str(directory))
                self.assertEqual(expected == "Passed", result.returncode == 0, result.stderr)
                self.assertEqual(
                    1,
                    json.loads(output.read_text())["android"]["unit"]["counts"][expected]
                )

    def test_green_evidence_requires_passing_cases_in_each_requested_suite(self):
        script = self.script("collect-native-refinement-evidence.py")
        output = self.root / "evidence.json"
        command = (
            sys.executable, str(script), "--output", str(output), "--require-green",
            "--ios-result", "fixture.xcresult",
            "--android-unit-dir", str(self.root / "android"),
        )
        self.write("android/TEST-fixture.xml", "<testsuite><testcase name='pass'/></testsuite>")
        self.write("xcresult/summary.json", json.dumps({"startTime": "2026-01-01", "result": "Passed"}))
        tests = self.write("xcresult/tests.json", '{"testNodes":[]}')
        xcrun = self.write("bin/xcrun", '#!/bin/sh\ncat "$FIXTURE_XCRESULT/$4.json"\n')
        xcrun.chmod(0o755)
        env = {
            **os.environ,
            "PATH": str(xcrun.parent) + os.pathsep + os.environ["PATH"],
            "FIXTURE_XCRESULT": str(tests.parent),
        }
        result = self.invoke(*command, env=env)
        self.assertNotEqual(0, result.returncode)
        self.assertIn("No passing", result.stderr)
        tests.write_text(json.dumps({"testNodes": [
            {"nodeType": "Test Case", "nodeIdentifier": "testPass", "result": "Passed"}
        ]}))
        result = self.invoke(*command, env=env)
        self.assertEqual(0, result.returncode, result.stderr)
        self.assertEqual({"Passed": 1}, json.loads(output.read_text())["ios"]["latestCounts"])

    def test_analytics_optimized_check_rejects_drift_and_invalid_catalog(self):
        script = self.script("generate-analytics-catalog.py")
        source = self.write("docs/analytics-catalog.json", (REPO / "docs/analytics-catalog.json").read_text())
        command = (sys.executable, "-O", str(script))
        self.assertEqual(0, self.invoke(*command).returncode)
        self.assertEqual(0, self.invoke(*command, "--check").returncode)
        output = self.root / "backend/convex/lib/analyticsCatalog.ts"
        output.write_text("outdated")
        result = self.invoke(*command, "--check")
        self.assertNotEqual(0, result.returncode)
        self.assertIn("Catalog drift", result.stderr)
        catalog = json.loads(source.read_text())
        catalog["version"] = 2
        source.write_text(json.dumps(catalog))
        self.assertNotEqual(0, self.invoke(*command).returncode)
        self.assertEqual("outdated", output.read_text())
        catalog["version"] = 1
        variants = next(iter(catalog["families"].values()))
        variants.append(variants[0])
        source.write_text(json.dumps(catalog))
        result = self.invoke(*command)
        self.assertNotEqual(0, result.returncode)
        self.assertIn("Duplicate analytics metric", result.stderr)
        self.assertEqual("outdated", output.read_text())

    def test_optimized_symbol_preflight_rejects_invalid_bundles_without_running_upload(self):
        script = self.script("upload-diagnostics-symbols.py")
        marker = self.root / "invoked"
        npx = self.write("bin/npx", '#!/bin/sh\nprintf "%s\\n" "$@" > "$FIXTURE_MARKER"\n')
        npx.chmod(0o755)
        env = {
            **os.environ,
            "PATH": str(npx.parent) + os.pathsep + os.environ["PATH"],
            "FIXTURE_MARKER": str(marker),
        }
        binary = self.write("fixture.dSYM/Contents/Resources/DWARF/test", "symbol from /Users/synthetic")
        bundle = self.root / "fixture.dSYM"
        command = (sys.executable, "-O", str(script), str(bundle))
        result = self.invoke(*command, "--dry-run", env=env)
        self.assertNotEqual(0, result.returncode)
        self.assertFalse(marker.exists())
        binary.write_text("neutral symbols")
        token = self.write("synthetic-token", "fixture")
        token.chmod(0o644)
        result = self.invoke(*command, "--token-file", str(token), env=env)
        self.assertNotEqual(0, result.returncode)
        self.assertFalse(marker.exists())
        self.assertEqual(0, self.invoke(*command, "--dry-run", env=env).returncode)
        self.assertIn("--no-upload", marker.read_text().splitlines())
        self.assertIn("--no-sources", marker.read_text().splitlines())


if __name__ == "__main__":
    unittest.main()
