import base64
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

from check_paid_release import ANDROID, IOS


class PaidReleaseTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.clerk = "pk_live_" + base64.b64encode(b"clerk.hadithly.app$").decode().rstrip("=")
        for name, text in [
            (IOS, f"""CLERK_PUBLISHABLE_KEY = {self.clerk}
REVENUECAT_API_KEY = appl_fixturesOnly
PRIVACY_POLICY_URL = https:/$()/hadithly.app/privacy
TERMS_OF_USE_URL = https:/$()/hadithly.app/terms/
"""),
            (ANDROID, f"""clerk.publishableKey = {self.clerk}
revenuecat.apiKey = goog_fixturesOnly
privacy.url = https://hadithly.app/privacy/
terms.url = https://hadithly.app/terms
"""),
        ]:
            path = self.root / name
            path.parent.mkdir()
            path.write_text(text)

    def check_files(self, expected, protected=""):
        env = dict(os.environ, HADITHLY_PROTECTED_CORPUS_ENABLED=protected)
        result = subprocess.run(
            [sys.executable, str(Path(__file__).with_name("check_paid_release.py")), "--root", str(self.root)],
            text=True, capture_output=True, check=False, env=env,
        )
        self.assertEqual(result.returncode, expected)
        for private in (self.clerk, "fixturesOnly", "confidential", "Traceback"):
            self.assertFalse(private in result.stdout + result.stderr, "Unredacted release diagnostic")
        return result.stderr

    def test_both_platforms_use_the_production_issuer(self):
        self.check_files(0)

    def test_explicit_production_bindings(self):
        for platform in (IOS, ANDROID):
            path = self.root / platform
            scheme = "https:/$()/" if platform == IOS else "https://"
            path.write_text(path.read_text() + f"""CONVEX_URL = {scheme}giddy-ox-648.eu-west-1.convex.cloud
CLERK_FRONTEND_API_URL = {scheme}clerk.hadithly.app
REVENUECAT_ENVIRONMENT = PRODUCTION
HADITHLY_PROTECTED_CORPUS_ENABLED = NO
""")
        self.check_files(0)

    def test_matching_live_prefixes_require_the_production_issuer(self):
        for issuer in (b"other.invalid$", b"clerk.hadithly.app.evil.invalid$", b"clerk.hadithly.app"):
            key = "pk_live_" + base64.b64encode(issuer).decode().rstrip("=")
            for name in (IOS, ANDROID):
                path = self.root / name
                path.write_text(path.read_text().replace(self.clerk, key))
            self.assertNotIn(key, self.check_files(1))
            for name in (IOS, ANDROID):
                path = self.root / name
                path.write_text(path.read_text().replace(key, self.clerk))

    def test_paid_check_excludes_private_corpus_inputs(self):
        self.check_files(1, protected="YES")
        self.check_files(0, protected="NO")
        path = self.root / IOS
        path.write_text(path.read_text() + "HADITHLY_PROTECTED_CORPUS_ENABLED = YES\n")
        self.check_files(1)

    def test_conflicting_release_bindings(self):
        for platform in (IOS, ANDROID):
            path = self.root / platform
            source = path.read_text()
            for override in (
                "HADITHLY_PROTECTED_CORPUS_ENABLED = YES",
                "CONVEX_URL = http:/$()/localhost",
                "CONVEX_CLOUD_URL = confidential.invalid",
                "CLERK_FRONTEND_API_URL = confidential.invalid",
                "REVENUECAT_ENVIRONMENT = SANDBOX",
            ):
                with self.subTest(platform=platform, setting=override.partition(" ")[0]):
                    path.write_text(source + override + "\n")
                    self.check_files(1)
            path.write_text(source)

    def test_unusable_or_cross_environment_values_are_redacted(self):
        for name, old, new in [
            (ANDROID, "revenuecat.apiKey", "# confidential\frevenuecat.apiKey"),
            (ANDROID, "revenuecat.apiKey", "revenuecat.apiKey\u00a0"),
            (ANDROID, "goog_fixturesOnly", ""),
            (ANDROID, "goog_fixturesOnly", "goog_fixturesOnly "),
            (IOS, "pk_live_", "pk_test_"),
            (ANDROID, "goog_", "test_"),
            (ANDROID, "goog_", "appl_"),
            (IOS, "appl_", "test_"),
            (IOS, "appl_", "sk_"),
            (ANDROID, "pk_live_", "pk_test_"),
            (ANDROID, "pk_live_", "pk_live_confidential"),
            (IOS, "https:/$()/", "https://"),
            (ANDROID, "hadithly.app", "hadithly.app.confidential"),
            (ANDROID, "goog_", "goog_your_"),
            (IOS, "appl_", "appl_confidential\nREVENUECAT_API_KEY = appl_"),
        ]:
            with self.subTest(name=name, new=new):
                path = self.root / name
                source = path.read_text()
                path.write_text(source.replace(old, new))
                self.check_files(1)
                path.write_text(source)

    def test_reject_overrides_and_ambiguous_settings(self):
        for platform, override in [
            (ANDROID, "revenuecat.apiKey: test_confidential"),
            (ANDROID, "revenuecat.apiKey test_confidential"),
            (ANDROID, r"revenuecat.\u0061piKey = test_confidential"),
            (IOS, "REVENUECAT_API_KEY[sdk=iphoneos*] = test_confidential"),
            (IOS, '#include "confidential.xcconfig"'),
        ]:
            with self.subTest(platform=platform):
                path = self.root / platform
                source = path.read_text()
                path.write_text(source + override + "\n")
                self.check_files(1)
                path.write_text(source)

    def test_missing_input_reports_which_file(self):
        (self.root / IOS).unlink()
        self.assertIn(IOS, self.check_files(1))


if __name__ == "__main__":
    unittest.main()
