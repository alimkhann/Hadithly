import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]


class MonthlyProjectionTests(unittest.TestCase):
    def project(self, valid=True, **changes):
        inputs = json.loads((ROOT / "docs/q2-pricing/monthly-load.json").read_text())
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "load.json"
            path.write_text(json.dumps(inputs | changes))
            result = subprocess.run(
                [sys.executable, str(ROOT / "scripts/check-q2-pricing.py"), "--monthly-load", str(path)],
                capture_output=True, text=True, check=False,
            )
        if not valid:
            self.assertNotEqual(result.returncode, 0)
            self.assertEqual(result.stdout, "")
            return None
        self.assertEqual(result.returncode, 0, result.stderr)
        return json.loads(result.stdout)

    def test_cache_hits_skip_spend_and_retries_count(self):
        report = self.project()
        self.assertEqual(report["attempts"], 5680)
        self.assertEqual(report["aiDemandUsd"], 2.272)
        self.assertEqual(report["headroom"]["freeUsd"], 0.384)
        self.assertEqual(report["atOrAboveWarning"], ["freeUsd"])
        self.assertEqual(report["overLimit"], [])
        self.assertEqual(report["breakEvenProAtFixedLoad"], 34)
        self.assertFalse(report["billedUsageVerified"])

    def test_service_work_uses_free_pool_without_changing_reader_cache_hits(self):
        report = self.project(serviceAttempts=1000)
        self.assertEqual(report["overLimit"], ["freeUsd"])
        self.assertEqual(report["headroom"]["freeUsd"], -0.016)
        self.assertEqual(report["cacheHitFraction"], self.project()["cacheHitFraction"])

    def test_demand_above_caps_remains_visible(self):
        report = self.project(freeRequests=35000, peakDailyAttempts=1200)
        self.assertEqual(report["overLimit"], ["freeUsd", "allUsd", "monthAttempts", "dayAttempts"])
        self.assertLess(report["headroom"]["allUsd"], 0)

    def test_invalid_load_refused(self):
        for overrides in [
            {"freeCacheHits": 9801}, {"proReaders": False}, {"peakDailyAttempts": 1},
            {"otherVariableUsd": -1}, {"fixedUsd": float("nan")}, {"proRequests": 0},
        ]:
            with self.subTest(overrides=overrides):
                self.project(valid=False, **overrides)


if __name__ == "__main__":
    unittest.main()
