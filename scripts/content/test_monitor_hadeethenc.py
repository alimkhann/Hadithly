import io
import os
import sqlite3
import tempfile
import unittest
from concurrent.futures import ThreadPoolExecutor
from contextlib import closing
from email.message import Message
from email.utils import formatdate
from fcntl import LOCK_EX, LOCK_NB, flock
from hashlib import sha256
from multiprocessing import get_context
from pathlib import Path
from signal import SIGTERM
from struct import pack_into
from threading import Event
from time import monotonic, sleep
from unittest.mock import patch
from urllib.error import HTTPError
from zipfile import ZipFile

from monitor_hadeethenc import fetch_with_deadline, graceful_termination, poll


class Publisher:
    def __init__(self, archive, *, rejects=None, retry=None):
        self.archive = archive
        self.rejects = rejects
        self.retry = retry
        self.requests = []

    def open(self, request, timeout):
        assert timeout > 0
        self.requests.append(dict(request.header_items()))
        headers = Message()
        if self.retry:
            headers["Retry-After"] = self.retry
        if self.rejects is not None or request.has_header("If-none-match"):
            status = self.rejects or 304
            raise HTTPError(request.full_url, status, "Publisher response", headers, io.BytesIO())
        response = io.BytesIO(self.archive)
        response.status = 200
        response.geturl = lambda: request.full_url
        headers["ETag"] = '"publisher-revision"'
        response.headers = headers
        return response


def archive_with(member, locale="ar"):
    buffer = io.BytesIO()
    with ZipFile(buffer, "w") as archive:
        archive.writestr(f"{locale}.sqlite", member)
    return buffer.getvalue()


def pin(archive, locale="ar"):
    return {"url": f"https://hadeethenc.com/downloads/sqlite/{locale}.sqlite.zip",
            "bytes": len(archive), "sha256": sha256(archive).hexdigest()}


def archive_with_rows(directory, columns, values, locale="ar"):
    database = directory / "input.sqlite"
    with closing(sqlite3.connect(database)) as connection, connection:
        connection.executescript(f"""
            CREATE TABLE hadeeths ({columns});
            CREATE TABLE categories (id INTEGER);
            CREATE TABLE category_hadeeth (id INTEGER, hadeeth_id INTEGER, category_id INTEGER);
        """)
        placeholders = ", ".join("?" for _ in values)
        connection.execute(f"INSERT INTO hadeeths VALUES ({placeholders})", values)
    return archive_with(database.read_bytes(), locale)


def stalled_publisher(_url, _locale, _scratch, _validators, _limit):
    with tempfile.TemporaryDirectory() as extracted:
        (Path(extracted) / "extracting.sqlite").write_text(str(os.getpid()))
        sleep(30)


def interruptible_monitor(directory):
    with graceful_termination():
        fetch_with_deadline(pin(b"")["url"], "ar", directory, {}, 1024, fetch=stalled_publisher)


class MonitorTest(unittest.TestCase):
    def test_fetch_deadline_removes_a_stalled_worker_and_extracted_files(self):
        with tempfile.TemporaryDirectory() as temp:
            directory = Path(temp)
            started = monotonic()
            with self.assertRaises(TimeoutError):
                fetch_with_deadline(pin(b"")["url"], "ar", directory, {}, 1024, fetch=stalled_publisher, seconds=1)
            self.assertLess(monotonic() - started, 10)
            self.assertEqual(list(directory.iterdir()), [])

    def test_sigterm_releases_the_worker_and_its_scratch(self):
        with tempfile.TemporaryDirectory() as temp:
            directory = Path(temp)
            monitor = get_context("spawn").Process(target=interruptible_monitor, args=(directory,))
            monitor.start()
            try:
                deadline = monotonic() + 8
                while not (extracted := list(directory.rglob("extracting.sqlite"))) and monotonic() < deadline:
                    sleep(0.03)
                self.assertEqual(len(extracted), 1)
                worker_pid = int(extracted[0].read_text())
                monitor.terminate()
                monitor.join(timeout=8)
                self.assertEqual(monitor.exitcode, 128 + SIGTERM)
                self.assertEqual(list(directory.iterdir()), [])
                with self.assertRaises(ProcessLookupError):
                    os.kill(worker_pid, 0)
            finally:
                if monitor.is_alive():
                    monitor.terminate()
                    monitor.join(timeout=5)

    def test_retry_after_begins_when_the_publisher_response_arrives(self):
        with tempfile.TemporaryDirectory() as temp, patch("monitor_hadeethenc.time", side_effect=[100, 140]):
            publisher = Publisher(b"", rejects=429, retry="900")
            result = poll("ar", pin(b""), Path(temp), opener=publisher)
            self.assertEqual(result["observedAt"], 100)
            self.assertEqual(result["retryAfter"], 1040)

    def test_publisher_validators_require_full_database_validation(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            archive = archive_with_rows(
                root, "id INTEGER, current INTEGER, hadeeth, title, grade, attribution, explanation, reference, version",
                (1, 1, "Arabic", "Title", "Grade", "Credit", "Explanation", "Reference", "1.0"),
            )
            response = Publisher(archive)
            result = poll("ar", pin(archive), root, opener=response, observed_at=100)
            self.assertTrue(result["databaseVerified"])
            self.assertEqual(result["status"], "pinned")

            result = poll("ar", pin(archive), root, opener=response, observed_at=200)
            self.assertTrue(result["conditionalNotModified"])
            self.assertEqual(response.requests[1]["If-none-match"], '"publisher-revision"')

    def test_rejects_verified_sqlite_without_required_edition_columns(self):
        for locale, columns in (("ar", "id INTEGER, current INTEGER"), ("en", "id INTEGER, ar_version INTEGER")):
            with self.subTest(locale=locale), tempfile.TemporaryDirectory() as temp:
                root = Path(temp)
                archive = archive_with_rows(root, columns, (1, 1), locale)
                result = poll(locale, pin(archive, locale), root, opener=Publisher(archive), observed_at=100)
                self.assertEqual(result["status"], "unavailable")
                self.assertNotIn("validators", result)
                self.assertEqual(list((root / locale).glob("*.sqlite.zip")), [])

    def test_valid_file_header_does_not_confirm_database_integrity(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            archive = archive_with(b"SQLite format 3\x00" + b"invalid database" * 20)
            result = poll("ar", pin(archive), root, opener=Publisher(archive), observed_at=100)
            self.assertEqual(result["status"], "unavailable")
            self.assertNotIn("validators", result)
            self.assertEqual(list((root / "ar").glob("*.sqlite.zip")), [])

    def test_invalid_archive_member_records_backoff_without_aborting_the_poll(self):
        for flag, compression in ((1, 0), (1 << 5, 0), (1 << 6, 0), (0, 99)):
            with self.subTest(flag=flag, compression=compression), tempfile.TemporaryDirectory() as temp:
                root = Path(temp)
                archive = bytearray(archive_with(b"SQLite format 3" * 20))
                central_directory = archive.index(bytes((80, 75, 1, 2)))
                pack_into("<HH", archive, central_directory + 8, flag, compression)
                result = poll("ar", pin(archive), root, opener=Publisher(archive), observed_at=100)
                self.assertEqual(result["status"], "unavailable")
                self.assertEqual(result["error"], "ValueError")
                self.assertGreater(result["retryAfter"], 100)
                self.assertEqual(list((root / "ar").glob("*.sqlite.zip")), [])

    def test_locale_cannot_escape_the_private_root(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp) / "monitor"
            root.mkdir()
            outside = Path(temp) / "outside"
            outside.mkdir()
            for path in ("../outside", str(outside)):
                with self.subTest(path=path), self.assertRaises(ValueError):
                    poll(path, pin(b"", path), root, opener=Publisher(b""), observed_at=100)
            (root / "ar").symlink_to(outside, target_is_directory=True)
            with self.assertRaises(ValueError):
                poll("ar", pin(b""), root, opener=Publisher(b""), observed_at=100)
            self.assertEqual(list(outside.iterdir()), [])

    def test_retry_after_publisher_deadline_controls_next_poll(self):
        for status, header in ((429, "900"), (503, formatdate(1000, usegmt=True))):
            with self.subTest(status=status), tempfile.TemporaryDirectory() as temp:
                root = Path(temp)
                response = Publisher(b"", rejects=status, retry=header)
                result = poll("ar", pin(b""), root, opener=response, observed_at=100)
                self.assertEqual(result["retryAfter"], 1000)
                self.assertEqual(poll("ar", pin(b""), root, opener=response, observed_at=999)["status"], "backoff")
                self.assertEqual(len(response.requests), 1)

    def test_configured_poll_interval_preserves_receipt_and_conditional_request(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            archive = archive_with_rows(
                root, "id INTEGER, current INTEGER, hadeeth, title, grade, attribution, explanation, reference, version",
                (1, 1, "Arabic", "Title", "Grade", "Credit", "Explanation", "Reference", "1.0"),
            )
            publisher = Publisher(archive)
            source = pin(archive)
            receipt = poll("ar", source, root, opener=publisher, observed_at=100, minimum_interval=900)
            self.assertEqual(receipt["status"], "pinned")
            state = root / "ar" / "observation.json"
            retained = state.read_bytes()
            early = poll("ar", source, root, opener=publisher, observed_at=999, minimum_interval=900)
            self.assertEqual(early, {"locale": "ar", "status": "not-due", "nextCheckAt": 1000})
            replacement = pin(b"another approved pin")
            changed_pin = poll("ar", replacement, root, opener=publisher, observed_at=999, minimum_interval=900)
            self.assertEqual(changed_pin, early)
            self.assertEqual(state.read_bytes(), retained)
            self.assertEqual(len(publisher.requests), 1)
            due = poll("ar", source, root, opener=publisher, observed_at=1000, minimum_interval=900)
            self.assertTrue(due["conditionalNotModified"])
            self.assertEqual(len(publisher.requests), 2)

    def test_pin_changes_preserve_publisher_backoff_and_report_the_later_interval(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            publisher = Publisher(b"", rejects=429, retry="120")
            old_pin = pin(b"first")
            new_pin = pin(b"second")
            poll("ar", old_pin, root, opener=publisher, observed_at=100, minimum_interval=900)
            backoff = poll("ar", new_pin, root, opener=publisher, observed_at=200, minimum_interval=900)
            self.assertEqual(backoff, {"locale": "ar", "status": "backoff", "retryAfter": 220, "nextCheckAt": 1000})
            early = poll("ar", new_pin, root, opener=publisher, observed_at=220, minimum_interval=900)
            self.assertEqual(early, {"locale": "ar", "status": "not-due", "nextCheckAt": 1000})
            self.assertEqual(len(publisher.requests), 1)
            due = poll("ar", new_pin, root, opener=publisher, observed_at=1000, minimum_interval=900)
            self.assertEqual(due["pinSHA256"], new_pin["sha256"])
            self.assertEqual(due["failures"], 2)
            self.assertEqual(len(publisher.requests), 2)

    def test_same_edition_polls_serialize_before_honoring_retry_after(self):
        started = Event()
        release = Event()

        class BusyPublisher(Publisher):
            def open(self, request, timeout):
                started.set()
                if not release.wait(10):
                    raise AssertionError("Publisher test did not release the initial request")
                return super().open(request, timeout)

        with tempfile.TemporaryDirectory() as temp, ThreadPoolExecutor(max_workers=2) as workers:
            root = Path(temp)
            publisher = BusyPublisher(b"", rejects=429, retry="900")
            first = workers.submit(poll, "ar", pin(b""), root, opener=publisher, observed_at=100)
            try:
                self.assertTrue(started.wait(10))
                descriptor = os.open(root / "ar", os.O_RDONLY)
                try:
                    with self.assertRaises(BlockingIOError):
                        flock(descriptor, LOCK_EX | LOCK_NB)
                finally:
                    os.close(descriptor)
                second = workers.submit(poll, "ar", pin(b""), root, opener=publisher, observed_at=101)
            finally:
                release.set()
            self.assertEqual(first.result(timeout=10)["retryAfter"], 1000)
            self.assertEqual(second.result(timeout=10)["status"], "backoff")
            self.assertEqual(len(publisher.requests), 1)

    def test_download_that_exceeds_cumulative_deadline_does_not_retain_an_archive(self):
        with tempfile.TemporaryDirectory() as temp, patch(
            "monitor_hadeethenc.monotonic", side_effect=[10, 20, 100],
        ):
            root = Path(temp)
            archive = archive_with(b"unverified database")
            result = poll("ar", pin(archive), root, opener=Publisher(archive), observed_at=100)
            self.assertEqual(result["status"], "unavailable")
            self.assertEqual(result["error"], "TimeoutError")
            self.assertEqual(list((root / "ar").glob("*.sqlite.zip")), [])


if __name__ == "__main__":
    unittest.main()
