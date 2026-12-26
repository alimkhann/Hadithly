#!/usr/bin/env python3
"""Source-set contract plus optional actual release APK inspection (no secrets or network)."""
import argparse
from pathlib import Path
import unittest
import zipfile

ROOT = Path(__file__).resolve().parents[1]
SRC = ROOT / "android/app/src"
PINS = (
    b"raw.githubusercontent.com/fawazahmed0/hadith-api/df57907be35291c91ad6a6691180e22ca9920784",
    b"906f3e25696371cd0b4d8b0fc80e7f305b1e7113063685d66a4483dc45941e2e",
    b"1b0b5c981e9eb2243cbe9390541ce4dddab953472a77872c47b2eb609852bdf6",
    b"preview-fawaz-readings",
    b"onboarding.fawazSourceLabel",
    b"first-reading/wadi-en.json",
)
OWNER_MARKERS = PINS[:-1]


class ReleaseSourceContract(unittest.TestCase):
    def test_owner_codes_and_automation_data_are_not_in_shipping_sources(self):
        for source_set in ("main", "nonOwner", "nonAutomation"):
            for path in (SRC / source_set).rglob("*.kt"):
                content = path.read_bytes()
                for marker in PINS:
                    self.assertFalse(marker in content, f"{path.relative_to(SRC)} contains a forbidden marker")
        owner = next((SRC / "debug").rglob("OwnerReadingPreview.kt")).read_bytes()
        for marker in OWNER_MARKERS:
            self.assertIn(marker, owner)
        automation = next((SRC / "automation").rglob("AutomationFirstReading.kt")).read_bytes()
        self.assertIn(PINS[-1], automation)
        self.assertTrue((SRC / "automation/assets/first-reading/wadi-en.json").is_file())
        self.assertFalse((SRC / "main/assets/first-reading").exists())

    def test_source_sets_route_to_one_fail_closed_stub(self):
        gradle = (ROOT / "android/app/build.gradle.kts").read_text()
        self.assertIn('listOf("release", "automation", "diagnosticsVerification")', gradle)
        self.assertIn('.kotlin.srcDir("src/nonOwner/kotlin")', gradle)
        self.assertIn('listOf("debug", "release", "diagnosticsVerification")', gradle)
        self.assertIn('.kotlin.srcDir("src/nonAutomation/kotlin")', gradle)
        stub = next((SRC / "nonOwner").rglob("OwnerReadingPreview.kt")).read_text()
        self.assertIn("fun available(locale: String): Boolean = false", stub)
        self.assertIn("OwnerReadingNotification? = null", stub)
        self.assertIn(") = fallback()", stub)

    def test_release_signing_is_not_silently_debug_signed(self):
        gradle = (ROOT / "android/app/build.gradle.kts").read_text()
        self.assertIn('gradleProperty("hadithlyQaRelease")', gradle)
        self.assertIn('if (qaRelease) signingConfigs.getByName("debug")', gradle)
        self.assertIn('else signingConfigs.findByName("publishableRelease")', gradle)
        self.assertIn('check(!qaRelease)', gradle)
        self.assertIn('verifyPublishableSigning()', gradle)
        self.assertIn('hadithly-qa-release.apk', gradle)
        self.assertIn('CN=Android Debug', gradle)
        self.assertIn('-PhadithlyQaRelease=true', (ROOT / "scripts/quality.py").read_text())
        self.assertIn('-PhadithlyQaRelease=true', (ROOT / "scripts/verify-phase6.sh").read_text())


def assert_release_apk(path: Path):
    with zipfile.ZipFile(path) as archive:
        dex = [name for name in archive.namelist() if name.startswith("classes") and name.endswith(".dex")]
        if not dex:
            raise AssertionError("No DEX in APK")
        for name in archive.namelist():
            if "first-reading/" in name or "preview-fawaz" in name:
                raise AssertionError(f"Owner/automation asset in release: {name}")
        for name in dex:
            data = archive.read(name)
            if any(marker in data for marker in PINS):
                raise AssertionError(f"Owner/automation pin in release DEX: {name}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--apk", type=Path, help="Inspect a built release/QA-release APK, not debug APK")
    args = parser.parse_args()
    suite = unittest.defaultTestLoader.loadTestsFromTestCase(ReleaseSourceContract)
    if not unittest.TextTestRunner(verbosity=2).run(suite).wasSuccessful():
        raise SystemExit(1)
    if args.apk:
        assert_release_apk(args.apk)
        print("Release APK owner/automation isolation passed")
