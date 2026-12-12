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
        for name, text in [
            (IOS, """CLERK_PUBLISHABLE_KEY = pk_live_fixturesOnly
REVENUECAT_API_KEY = appl_fixturesOnly
PRIVACY_POLICY_URL = https:/$()/hadithly.app/privacy
TERMS_OF_USE_URL = https:/$()/hadithly.app/terms/
"""),
            (ANDROID, """clerk.publishableKey = pk_live_fixturesOnly
revenuecat.apiKey = goog_fixturesOnly
privacy.url = https://hadithly.app/privacy/
terms.url = https://hadithly.app/terms
"""),
        ]:
            path = self.root / name
            path.parent.mkdir()
            path.write_text(text)

    def check_files(self, expected):
        result = subprocess.run(
            [sys.executable, str(Path(__file__).with_name("check_paid_release.py")), "--root", str(self.root)],
            text=True, capture_output=True, check=False,
        )
        self.assertEqual(result.returncode, expected)
        for private in ("fixturesOnly", "confidential", "Traceback"):
            self.assertNotIn(private, result.stdout + result.stderr)
        return result.stderr

    def test_both_platforms_have_matching_production_shape(self):
        self.check_files(0)

    def test_unusable_or_cross_environment_values_are_redacted(self):
        for name, old, new in [
            (ANDROID, "goog_fixturesOnly", ""),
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
