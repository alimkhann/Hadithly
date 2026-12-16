import io
import json
import sqlite3
import sys
import tempfile
import unittest
from contextlib import closing, contextmanager, redirect_stdout
from functools import partial
from http.server import BaseHTTPRequestHandler, HTTPServer
from pathlib import Path
from threading import Thread
from time import time
from unittest.mock import patch
from urllib.request import ProxyHandler, build_opener
from zipfile import ZipFile

import schedule_hadeethenc
from ingest import digest
from ingest_hadeethenc_layered import build_layers
from monitor_hadeethenc import FixedPublisherOrigin, fetch_archive, release_pins
from stage_hadeethenc import stage
from test_monitor_hadeethenc import archive_with_rows


def snapshot(text, credit="Publisher", *, version=1, removed=False):
    with tempfile.TemporaryDirectory() as temp:
        database = Path(temp) / "publisher"
        with closing(sqlite3.connect(database)) as db, db:
            db.executescript("""
                CREATE TABLE hadeeths (id, current, hadeeth, title, grade, attribution, explanation,
                                       reference, version, tarteeb);
                CREATE TABLE categories (id INTEGER);
                CREATE TABLE category_hadeeth (id INTEGER, hadeeth_id INTEGER, category_id INTEGER);
            """)
            for number in [1751, 4303, 4560, *range(5000, 5510)]:
                if removed and number == 5509:
                    continue
                db.execute("INSERT INTO hadeeths VALUES (?,1,?,'Title','Grade',?,'Explanation','Ref',?,?)",
                           (number, text if number == 1751 else "Stable", credit, version if number == 1751 else 1, number))
        output = io.BytesIO()
        with ZipFile(output, "w") as archive:
            archive.writestr("ar.sqlite", database.read_bytes())
        return output.getvalue()


class Handler(BaseHTTPRequestHandler):
    def log_message(self, *_):
        pass

    def do_GET(self):
        server = self.server
        server.requests.append((self.path, self.headers.get("If-None-Match")))
        status = server.status
        if status == 0:
            self.close_connection = True
            return
        etag = f'"{digest(server.body)}"'
        if status == 200 and self.headers.get("If-None-Match") == etag:
            status = 304
        self.send_response(status)
        if status == 302:
            self.send_header("Location", "/unauthorized?token=PRIVATE")
        if status == 429:
            self.send_header("Retry-After", "8000")
        self.send_header("ETag", etag)
        self.send_header("Last-Modified", server.modified)
        if status == 200:
            self.send_header("Content-Length", str(len(server.body) + server.short))
        self.end_headers()
        if status == 200:
            self.wfile.write(server.body)
            server.downloads += 1


def local_fetch(port, url, locale, scratch, validators, limit):
    assert url == release_pins()[locale]["url"]
    opener = build_opener(ProxyHandler({}), FixedPublisherOrigin())
    return fetch_archive(opener, f"http://127.0.0.1:{port}/{locale}", locale, scratch, validators, limit)


@contextmanager
def publisher(root):
    with HTTPServer(("127.0.0.1", 0), Handler) as server:
        server.requests = []
        server.downloads = server.short = 0
        server.status = 200
        server.modified = "Wed, 02 Dec 2026 00:00:00 GMT"
        server.body = snapshot("Original")
        pins = {"ar": {**release_pins()["ar"], "bytes": len(server.body), "sha256": digest(server.body)}}
        (root / "ar.sqlite.zip").write_bytes(server.body)
        thread = Thread(target=server.serve_forever, args=(0.02,))
        thread.start()
        try:
            with patch("schedule_hadeethenc.release_pins", return_value=pins), patch(
                "stage_hadeethenc.release_pins", return_value=pins,
            ):
                yield server, pins
        finally:
            server.shutdown()
            thread.join()


def run_tick(server, root, now):
    with patch("schedule_hadeethenc.time", return_value=now), patch("monitor_hadeethenc.time", return_value=now):
        with redirect_stdout(io.StringIO()) as stream:
            code = schedule_hadeethenc.main(
                [str(root), "--allow-publisher", "--locale", "ar", "--interval", "3600"],
                fetch=partial(local_fetch, server.server_port),
            )
    output = stream.getvalue()
    assert "PRIVATE" not in output and "ETag" not in output and len(output) < 700
    result = json.loads(output)
    assert code == int(result["status"] in {"unavailable", "blocked", "review-required"})
    return result


def lifecycle(root):
    with publisher(root) as (server, pins):
        build_layers(root, root / "original", pins, [])
        assert run_tick(server, root, 100)["status"] == "pinned"
        assert run_tick(server, root, 1100)["status"] == "not-due"
        assert run_tick(server, root, 3700)["conditionalNotModified"]
        assert len(server.requests) == 2 and server.downloads == 1
        server.body = snapshot("Correction", version=2)
        updated = run_tick(server, root, 7300)
        assert updated["status"] == "review-required"
        assert run_tick(server, root, 10900)["conditionalNotModified"]
        assert len(server.requests) == 4 and server.downloads == 2
        assert server.requests[-1] == ("/ar", f'"{digest(server.body)}"')
        result = stage(root, root, "ar", updated["sha256"], "v1.8.1")
        assert result["changed"] == 1 and result["passages"] == 513
        assert result == stage(root, root, "ar", updated["sha256"], "v1.8.1")
        return root / "ar" / updated["sha256"]


class ScheduleTest(unittest.TestCase):
    def test_incremental(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            output = lifecycle(root)
            with self.assertRaises(ValueError):
                stage(root, root, "ar", output.name, "v1.7.0")
            manifest = json.loads((output / "inventory.json").read_bytes())["editions"]["ar"]["manifest"]
            index = json.loads((output / manifest).read_bytes())["shards"][0]["index"]["sha256"]
            (output / "ar" / f"{index}.json").write_bytes(b"[]")
            with self.assertRaises(ValueError):
                stage(root, root, "ar", output.name, "v1.8.1")

    def test_failures_preserve_good_validators_and_back_off(self):
        with tempfile.TemporaryDirectory() as temp, publisher(Path(temp)) as (server, pins):
            root = Path(temp)
            now = int(time()) - 10000
            original = run_tick(server, root, now - 4000)
            self.assertTrue(run_tick(server, root, now)["conditionalNotModified"])
            for status, body, short in [(429, b"", 0), (200, b"malformed", 0), (200, snapshot("Incomplete"), 50),
                                        (302, b"", 0), (0, b"", 0), (304, b"stale", 0)]:
                now += 10000
                server.body, server.status, server.short = body, status, short
                failed = run_tick(server, root, now)
                self.assertEqual(failed["status"], "unavailable")
                self.assertEqual(failed["sha256"], original["sha256"])
                self.assertNotIn("conditionalNotModified", failed)
                self.assertEqual(run_tick(server, root, now + 1)["status"], "not-due")
                if status == 429:
                    self.assertGreaterEqual(failed["nextRequestAt"], now + 8000)
            self.assertEqual(len(server.requests), 8)
            self.assertTrue(all(path == "/ar" for path, _ in server.requests))
            self.assertEqual(len(list((root / "ar").glob("*.sqlite.zip"))), 1)
            server.status, server.body = 200, (root / "ar.sqlite.zip").read_bytes()
            self.assertTrue(run_tick(server, root, now + 10000)["conditionalNotModified"])

    def test_crash_after_locale_throttle_blocks_other_locales(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            pins = release_pins()
            (root / "ar").mkdir()
            (root / "schedule.json").write_text(json.dumps({
                "locale": "ar", "observedAt": 100, "nextRequestAt": 1000, "status": "interrupted",
            }))
            (root / "ar/observation.json").write_text(json.dumps({
                "url": pins["ar"]["url"], "locale": "ar", "observedAt": 100, "retryAfter": 8100,
            }))
            with patch("monitor_hadeethenc.fetch_with_deadline", side_effect=AssertionError("early request")):
                result = schedule_hadeethenc.tick(root, {"en": pins["en"]}, 3600, observed_at=1000)
                self.assertEqual(result, {"status": "not-due", "nextRequestAt": 8100})

    def test_inventory_only_locale_honors_existing_publisher_deadline(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            (root / "de").mkdir()
            (root / "de/observation.json").write_text(json.dumps({
                "url": "https://hadeethenc.com/downloads/sqlite/de.sqlite.zip", "locale": "de",
                "observedAt": 100, "retryAfter": 8100,
            }))
            with patch("monitor_hadeethenc.fetch_with_deadline", side_effect=AssertionError("early request")):
                result = schedule_hadeethenc.tick(root, release_pins(), 3600, observed_at=1000)
                self.assertEqual(result, {"status": "not-due", "nextRequestAt": 8100})

    def test_interrupted_attempt_keeps_its_daily_interval_after_rotation(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            pins = {key: release_pins()[key] for key in ("ar", "en")}
            with patch("monitor_hadeethenc.fetch_with_deadline", side_effect=KeyboardInterrupt):
                for now in (100, 1000):
                    with self.assertRaises(KeyboardInterrupt):
                        schedule_hadeethenc.tick(root, pins, 86400, observed_at=now)
                self.assertEqual(json.loads((root / "schedule.json").read_bytes())["locale"], "en")
            with patch("monitor_hadeethenc.fetch_with_deadline", side_effect=AssertionError("early request")):
                result = schedule_hadeethenc.tick(root, pins, 86400, observed_at=1900)
                self.assertEqual(result, {"status": "not-due", "nextRequestAt": 86500})

    def test_restart_after_interrupted_reservation_and_rotation(self):
        with tempfile.TemporaryDirectory() as temp, publisher(Path(temp)) as (server, pins):
            root = Path(temp)
            pins["en"] = release_pins()["en"]
            fetch = partial(local_fetch, server.server_port)
            with patch("monitor_hadeethenc.fetch_with_deadline", side_effect=KeyboardInterrupt):
                with self.assertRaises(KeyboardInterrupt):
                    schedule_hadeethenc.tick(root, pins, 3600, observed_at=100, fetch=fetch)
            receipt = json.loads((root / "schedule.json").read_bytes())
            self.assertEqual(receipt["status"], "interrupted")
            self.assertEqual(schedule_hadeethenc.tick(root, pins, 3600, observed_at=999, fetch=fetch)["status"], "not-due")
            server.status = 302
            self.assertEqual(schedule_hadeethenc.tick(root, pins, 3600, observed_at=1000, fetch=fetch)["locale"], "en")
            self.assertEqual(server.requests, [("/en", None)])

    def test_translation_requires_the_pinned_original(self):
        def translation(text, original):
            with tempfile.TemporaryDirectory() as temp:
                return archive_with_rows(
                    Path(temp), "id,hadeeth,title,grade,attribution,explanation,ar_version,hadeeth_ar,tarteeb",
                    (1751, text, "Title", "Grade", "Publisher", "Explanation", 1, original, 1), "en",
                )

        with tempfile.TemporaryDirectory() as temp, publisher(Path(temp)) as (server, pins):
            root = Path(temp)
            baseline = translation("Old", "Original")
            (root / "en.sqlite.zip").write_bytes(baseline)
            pin = {**release_pins()["en"], "bytes": len(baseline), "sha256": digest(baseline)}
            pins["en"] = pin
            fetch = partial(local_fetch, server.server_port)
            server.body = translation("Updated", "Mismatch")
            schedule_hadeethenc.tick(root, {"en": pin}, 3600, observed_at=100, fetch=fetch)
            with self.assertRaises(ValueError):
                stage(root, root, "en", digest(server.body), "v1.25.1")
            server.body = translation("Updated", "Original")
            schedule_hadeethenc.tick(root, {"en": pin}, 3600, observed_at=4000, fetch=fetch)
            result = stage(root, root, "en", digest(server.body), "v1.25.1")
            self.assertEqual(result["passages"], 1)
            self.assertEqual(result["changed"], 1)

    def test_review_boundary(self):
        with tempfile.TemporaryDirectory() as temp, publisher(Path(temp)) as (server, pins):
            root = Path(temp)
            run_tick(server, root, 100)
            for now, body in [(4000, snapshot("Wrong", " ")), (8000, snapshot("Removed", removed=True))]:
                server.body = body
                candidate = run_tick(server, root, now)
                with self.assertRaises(ValueError):
                    stage(root, root, "ar", candidate["sha256"], "v1.8.1")
                self.assertFalse((root / "ar" / candidate["sha256"]).exists())
            server.body = snapshot("Stale")
            server.modified = "Tue, 01 Dec 2026 00:00:00 GMT"
            self.assertEqual(run_tick(server, root, 12000)["status"], "unavailable")
            with self.assertRaises(ValueError):
                stage(root, root, "ar", candidate["sha256"], "v1.8.1")
            with self.assertRaises(ValueError):
                stage(root, root, "xx", candidate["sha256"], "v1.8.1")


if __name__ == "__main__":
    if sys.argv[1:] == ["--fixture"]:
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            updated = lifecycle(root)
            layers = []
            for directory in [root / "original", updated]:
                path = json.loads((directory / "inventory.json").read_bytes())["editions"]["ar"]["manifest"]
                layers.append({"manifest": json.loads((directory / path).read_bytes()),
                               "objects": [json.loads(file.read_bytes()) for file in (directory / "ar").glob("*.json")
                                           if file != directory / path]})
            print(json.dumps(layers))
    else:
        unittest.main()
