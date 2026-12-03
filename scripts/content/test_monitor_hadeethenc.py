import io
import sqlite3
import tempfile
import unittest
from contextlib import closing
from email.message import Message
from email.utils import formatdate
from hashlib import sha256
from pathlib import Path
from urllib.error import HTTPError
from zipfile import ZipFile

from monitor_hadeethenc import poll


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


def archive_with(member):
    buffer = io.BytesIO()
    with ZipFile(buffer, "w") as archive:
        archive.writestr("ar.sqlite", member)
    return buffer.getvalue()


def pin(archive, locale="ar"):
    return {"url": f"https://hadeethenc.com/downloads/sqlite/{locale}.sqlite.zip",
            "bytes": len(archive), "sha256": sha256(archive).hexdigest()}


class MonitorTest(unittest.TestCase):
    def test_publisher_validators_require_full_database_validation(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            database = root / "input.sqlite"
            with closing(sqlite3.connect(database)) as connection:
                connection.executescript("""
                    CREATE TABLE hadeeths (id INTEGER, current INTEGER);
                    CREATE TABLE categories (id INTEGER);
                    CREATE TABLE category_hadeeth (id INTEGER, hadeeth_id INTEGER, category_id INTEGER);
                    INSERT INTO hadeeths VALUES (1, 1);
                """)
            archive = archive_with(database.read_bytes())
            response = Publisher(archive)
            result = poll("ar", pin(archive), root, opener=response, observed_at=100)
            self.assertTrue(result["databaseVerified"])
            self.assertEqual(result["status"], "pinned")

            result = poll("ar", pin(archive), root, opener=response, observed_at=200)
            self.assertTrue(result["conditionalNotModified"])
            self.assertEqual(response.requests[1]["If-none-match"], '"publisher-revision"')

    def test_valid_file_header_does_not_confirm_database_integrity(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            archive = archive_with(b"SQLite format 3\x00" + b"invalid database" * 20)
            result = poll("ar", pin(archive), root, opener=Publisher(archive), observed_at=100)
            self.assertEqual(result["status"], "unavailable")
            self.assertNotIn("validators", result)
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


if __name__ == "__main__":
    unittest.main()
