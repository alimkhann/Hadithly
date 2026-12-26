import base64
import json
import os
import plistlib
import secrets
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from local_convex import (
    CLOUD_DEVELOPMENT,
    LAYERED_EDGE_DEV_SITE,
    LAYERED_EDGE_PROD_SITE,
    PRODUCTION,
    PRODUCTION_CLERK_KEY,
)

ROOT = Path(__file__).resolve().parents[1]
URL = "http://192.168.10.11:3798"


class LocalConvexTests(unittest.TestCase):
    def setUp(self):
        home = tempfile.TemporaryDirectory()
        self.addCleanup(home.cleanup)
        self.home = Path(home.name)
        self.profile = self.home / ".config/hadithly/local-convex.json"
        self.output = self.home / "Info.plist"
        self.key = secrets.token_hex(32)

    def command(self, *args, override="", configuration="Debug", success=True, settings=None):
        result = subprocess.run(
            [sys.executable, str(ROOT / "scripts/local_convex.py"), *args],
            env={
                **os.environ,
                "HOME": str(self.home),
                "CONVEX_URL": override,
                "CONFIGURATION": configuration,
                "SCRIPT_INPUT_FILE_0": str(ROOT / "ios/Hadithly/Info.plist"),
                "SCRIPT_OUTPUT_FILE_0": str(self.output),
                **(settings or {}),
            },
            text=True,
            input=self.key,
            capture_output=True,
        )
        self.assertTrue(self.key not in result.stdout + result.stderr)
        self.assertEqual(result.returncode == 0, success, result.stderr)
        return result.stdout.strip()

    def test_only_closed_beta_debug_builds_request_feedback_permissions(self):
        for channel in ("", "external-beta-preview", "external-beta", "testflight-beta"):
            with self.subTest(channel=channel), patch.dict(os.environ, HADITHLY_RELEASE_CHANNEL=channel):
                self.command("ios", override=CLOUD_DEVELOPMENT)
                info = plistlib.loads(self.output.read_bytes())
                enabled = channel == "external-beta"
                self.assertEqual(info.get("HadithlyReleaseChannel"), channel if enabled else None)
                self.assertEqual("NSMicrophoneUsageDescription" in info, enabled)
                self.assertEqual("NSSpeechRecognitionUsageDescription" in info, enabled)
        for channel in ("external-beta", "testflight-beta"):
            with self.subTest(release_channel=channel), patch.dict(os.environ, HADITHLY_RELEASE_CHANNEL=channel):
                self.command("ios", configuration="Release", override=PRODUCTION)
                info = plistlib.loads(self.output.read_bytes())
                self.assertNotIn("HadithlyReleaseChannel", info)
                self.assertNotIn("NSMicrophoneUsageDescription", info)
                self.assertNotIn("NSSpeechRecognitionUsageDescription", info)

    def test_shared_profile_and_isolated_overrides(self):
        self.assertEqual(self.command("android"), "http://127.0.0.1:3210")
        self.command("configure", URL)
        self.assertEqual(self.profile.stat().st_mode & 0o777, 0o600)
        self.assertEqual(self.command("android"), URL)
        self.command("ios")
        info = plistlib.loads(self.output.read_bytes())
        self.assertEqual(info["ConvexURL"], URL)
        self.assertTrue(info["LocalQaKey"] == self.key)
        for override in (URL, "http://127.0.0.1:18762", CLOUD_DEVELOPMENT, "https://example.invalid"):
            self.assertEqual(self.command("android", override=override), override)
            self.command("ios", override=override)
            info = plistlib.loads(self.output.read_bytes())
            self.assertTrue("LocalQaKey" not in info)
            self.assertEqual(info["ConvexURL"], override)

    def test_rejects_unsafe_configuration_without_fallback(self):
        for url in (PRODUCTION, "http://8.8.8.8:3210", URL + "/query", URL + "?secret", "http://10.0.0.1:65535"):
            self.command("configure", url, success=False)
            self.command("android", override=url, success=False)
            self.command("ios", override=url, success=False)
        self.command("configure", CLOUD_DEVELOPMENT, success=False)
        self.command("configure", "http://127.0.0.1:3210", success=False)
        self.command("configure", URL)
        self.profile.chmod(0o644)
        self.command("android", success=False)
        self.profile.chmod(0o600)
        self.profile.write_text(json.dumps({"url": URL, "localQaKey": "invalid"}))
        self.command("ios", success=False)

    def test_release_requires_production_and_excludes_private_settings(self):
        self.command("configure", URL)
        self.command("ios", override=URL, configuration="Release", success=False)
        self.command("ios", override=PRODUCTION, configuration="Release")
        info = plistlib.loads(self.output.read_bytes())
        self.assertTrue("LocalQaKey" not in info)
        self.assertNotIn("NSAppTransportSecurity", info)
        self.assertNotIn("HadithlyReleaseChannel", info)
        self.command("ios", override=CLOUD_DEVELOPMENT, configuration="Release", success=False)

    def test_production_edge_requires_explicit_release_and_cohort(self):
        self.command("ios", configuration="Release", override=PRODUCTION)
        info = plistlib.loads(self.output.read_bytes())
        self.assertNotIn("LayeredEdgeProductionEnabled", info)
        self.assertNotIn("LayeredEdgeProductionSiteOrigin", info)
        cohort = "a1" * 32
        flags = {
            "CLERK_PUBLISHABLE_KEY": PRODUCTION_CLERK_KEY,
            "APP_ATTEST_ENVIRONMENT": "production",
            "HADITHLY_LAYERED_EDGE_PRODUCTION_ENABLED": "YES",
            "HADITHLY_LAYERED_EDGE_PRODUCTION_SITE_ORIGIN": LAYERED_EDGE_PROD_SITE,
            "HADITHLY_LAYERED_EDGE_PRODUCTION_COHORT_APPROVAL": cohort,
        }
        self.command("ios", configuration="Release", override=PRODUCTION, settings=flags)
        info = plistlib.loads(self.output.read_bytes())
        self.assertEqual(info["LayeredEdgeProductionEnabled"], "YES")
        self.assertEqual(info["LayeredEdgeProductionSiteOrigin"], LAYERED_EDGE_PROD_SITE)
        self.assertNotIn(cohort.encode(), self.output.read_bytes())
        for key, value in (
            ("HADITHLY_LAYERED_EDGE_PRODUCTION_ENABLED", "NO"),
            ("HADITHLY_LAYERED_EDGE_PRODUCTION_SITE_ORIGIN", LAYERED_EDGE_DEV_SITE),
            ("HADITHLY_LAYERED_EDGE_PRODUCTION_SITE_ORIGIN", LAYERED_EDGE_PROD_SITE + ".evil.invalid"),
            ("HADITHLY_LAYERED_EDGE_PRODUCTION_COHORT_APPROVAL", ""),
            ("HADITHLY_LAYERED_EDGE_CONVEX_SITE_ORIGIN", LAYERED_EDGE_DEV_SITE),
            ("CLERK_PUBLISHABLE_KEY", "pk_live_wrongissuer"),
            ("APP_ATTEST_ENVIRONMENT", "development"),
            ("SWIFT_ACTIVE_COMPILATION_CONDITIONS", "DEBUG"),
        ):
            with self.subTest(key=key):
                self.command("ios", configuration="Release", override=PRODUCTION,
                             settings={**flags, key: value}, success=False)
        for configuration in ("Debug", "TestFlightBeta"):
            self.command("ios", configuration=configuration, override=CLOUD_DEVELOPMENT,
                         settings=flags, success=False)

    def test_testflight_beta_uses_a_separate_verified_build_profile(self):
        issuer = "fixture-qa.clerk.accounts.dev"
        clerk = "pk_test_" + base64.urlsafe_b64encode((issuer + "$").encode()).decode().rstrip("=")
        flags = {
            "CLERK_PUBLISHABLE_KEY": clerk,
            "CLERK_FRONTEND_API_URL": "https://" + issuer,
            "REVENUECAT_API_KEY": "appl_FixtureBetaKey",
            "APP_ATTEST_ENVIRONMENT": "production",
            "HADITHLY_PROTECTED_CORPUS_ENABLED": "NO",
            "HADITHLY_RELEASE_CHANNEL": "external-beta",
            "DIAGNOSTICS_DSN": "",
            "LOCAL_QA_KEY": "",
            "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "",
        }
        self.command("configure", URL)
        self.command("ios", configuration="TestFlightBeta", override=CLOUD_DEVELOPMENT, settings=flags)
        info = plistlib.loads(self.output.read_bytes())
        self.assertEqual(info["ConvexURL"], CLOUD_DEVELOPMENT)
        self.assertEqual(info["HadithlyReleaseChannel"], "testflight-beta")
        self.assertEqual(info["ProtectedCorpusEnabled"], "NO")
        self.assertNotIn("LocalQaKey", info)
        self.assertNotIn("NSAppTransportSecurity", info)
        self.assertEqual(info["NSMicrophoneUsageDescription"], "Dictate feedback into a draft. Audio is not attached.")
        self.assertEqual(info["NSSpeechRecognitionUsageDescription"], "Convert your feedback to editable text on this device.")
        cohort = "a1" * 32
        self.command("ios", configuration="TestFlightBeta", override=CLOUD_DEVELOPMENT,
                     settings={**flags, "HADITHLY_PROTECTED_CORPUS_ENABLED": "YES",
                               "HADITHLY_TESTFLIGHT_COHORT_APPROVAL": cohort})
        approved = plistlib.loads(self.output.read_bytes())
        self.assertEqual(approved["ProtectedCorpusEnabled"], "YES")
        self.assertNotIn(cohort.encode(), self.output.read_bytes())
        self.assertNotIn("LayeredEdgeConvexSiteOrigin", approved)
        edge_flags = {**flags, "HADITHLY_PROTECTED_CORPUS_ENABLED": "YES",
                      "HADITHLY_TESTFLIGHT_COHORT_APPROVAL": cohort,
                      "HADITHLY_LAYERED_EDGE_CONVEX_SITE_ORIGIN": LAYERED_EDGE_DEV_SITE}
        self.command("ios", configuration="TestFlightBeta", override=CLOUD_DEVELOPMENT, settings=edge_flags)
        self.assertEqual(plistlib.loads(self.output.read_bytes())["LayeredEdgeConvexSiteOrigin"], LAYERED_EDGE_DEV_SITE)
        self.command("ios", configuration="TestFlightBeta", override=CLOUD_DEVELOPMENT,
                     settings={**edge_flags, "HADITHLY_LAYERED_EDGE_CONVEX_SITE_ORIGIN": "https://unrelated.convex.site"}, success=False)
        self.command("ios", configuration="TestFlightBeta", override=CLOUD_DEVELOPMENT,
                     settings={**flags, "HADITHLY_LAYERED_EDGE_CONVEX_SITE_ORIGIN": LAYERED_EDGE_DEV_SITE}, success=False)

        self.command("ios", configuration="TestFlightBeta", override=CLOUD_DEVELOPMENT,
                     settings={**flags, "HADITHLY_PROTECTED_CORPUS_ENABLED": "YES",
                               "HADITHLY_TESTFLIGHT_COHORT_APPROVAL": "invalid"}, success=False)
        self.command("ios", configuration="TestFlightBeta", override=CLOUD_DEVELOPMENT,
                     settings={**flags, "HADITHLY_TESTFLIGHT_COHORT_APPROVAL": cohort}, success=False)
        for origin in (URL, PRODUCTION):
            self.command("ios", configuration="TestFlightBeta", override=origin, settings=flags, success=False)
        for key, value in (
            ("APP_ATTEST_ENVIRONMENT", "development"),
            ("HADITHLY_PROTECTED_CORPUS_ENABLED", "YES"),
            ("DIAGNOSTICS_DSN", "fixture"),
            ("LOCAL_QA_KEY", self.key),
            ("CLERK_PUBLISHABLE_KEY", clerk.replace("pk_test_", "pk_live_")),
            ("CLERK_FRONTEND_API_URL", "https://another.clerk.accounts.dev"),
            ("REVENUECAT_API_KEY", ""),
            ("REVENUECAT_API_KEY", "appl_your_key"),
            ("SWIFT_ACTIVE_COMPILATION_CONDITIONS", "DEBUG"),
            ("SWIFT_ACTIVE_COMPILATION_CONDITIONS", "DIAGNOSTICS_VERIFICATION"),
            ("SWIFT_ACTIVE_COMPILATION_CONDITIONS", "FAWAZ_PREVIEW"),
        ):
            with self.subTest(key=key):
                self.command("ios", configuration="TestFlightBeta", override=CLOUD_DEVELOPMENT,
                             settings={**flags, key: value}, success=False)


if __name__ == "__main__":
    unittest.main()
