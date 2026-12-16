import io
import json
import tempfile
import unittest
from pathlib import Path
from urllib.error import HTTPError

from capture_sunnah_com import NoRedirect, capture
from ingest import digest, encode
from ingest_sunnah_com import build
from test_ingest_sunnah_com import response


class Stub:
    def __init__(self, responses):
        self.responses = iter(responses)
        self.urls = []

    def open(self, request, *, timeout):
        self.urls.append(request.full_url)
        if request.get_header("X-api-key") != "dummy-acquisition-key":
            raise AssertionError("Expected credential header")
        reply = next(self.responses)
        if isinstance(reply, Exception):
            raise reply
        return io.BytesIO(encode(reply))


def fake_pages():
    fixture = response()
    fixture["books"][0]["debug"] = "dummy-acquisition-key"
    catalogue = {"data": fixture["books"], "total": 1, "limit": 1, "previous": None, "next": None}
    return [catalogue, *fixture["pages"]]


class CaptureTest(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.output = self.root / "captures"

    def run_capture(self, replies, max_pages=3, max_records=2, collections=("bukhari",)):
        transport = Stub(replies)
        delays = []
        result = capture(self.output, collections, max_pages, max_records, "dummy-acquisition-key",
                         opener=transport, clock=lambda: 0, pause=delays.append)
        return result, transport.urls, delays

    def test_private_capture_replays_via_importer(self):
        result, urls, delays = self.run_capture(fake_pages())
        self.assertEqual(urls, [
            "https://api.sunnah.com/v1/collections/bukhari/books?page=1&limit=100",
            "https://api.sunnah.com/v1/collections/bukhari/books/1/hadiths?page=1&limit=100",
            "https://api.sunnah.com/v1/collections/bukhari/books/1/hadiths?page=2&limit=100",
        ])
        self.assertEqual(delays, [1, 1])
        self.assertEqual((result["requests"], result["records"]), (3, 2))
        for path in self.output.iterdir():
            self.assertNotIn("dummy-acquisition-key", path.read_text())
            self.assertEqual(path.stat().st_mode & 0o777, 0o600)
        pinned = result["collections"]["bukhari"]
        self.assertEqual(digest((self.output / "bukhari-catalogue-pages.json").read_bytes()), pinned["catalogueSHA256"])
        row = json.loads((self.output / "bukhari.json").read_bytes())["pages"][0]["data"][0]
        self.assertEqual(row["hadith"][0]["grades"][0]["grade"], " Good ")
        imported = build(self.output / "bukhari.json", self.root / "packs", pinned["snapshotSHA256"], "Bukhari", "1.0.0")
        self.assertEqual(imported["layers"]["en"]["passages"], 2)

    def test_budget_does_not_retry_or_keep_partial_capture(self):
        for max_pages, max_records in [(1, 2), (2, 2), (3, 1)]:
            with self.subTest(max_pages=max_pages, max_records=max_records):
                replies = fake_pages()[:max_pages]
                with self.assertRaisesRegex(ValueError, "budget"):
                    self.run_capture(replies, max_pages, max_records)
                self.assertFalse(self.output.exists())

    def test_refuses_redirect_auth_and_rate_limit_without_printing_body(self):
        handler = NoRedirect()
        self.assertIsNone(handler.redirect_request(None, None, 302, None, None, "https://example.test"))
        for status in (302, 401, 403, 429):
            error = HTTPError("https://api.sunnah.com", status, "secret", {}, io.BytesIO(b"secret"))
            with self.assertRaisesRegex(ValueError, rf"HTTP {status}\); capture stopped$"):
                self.run_capture([error])
            self.assertFalse(self.output.exists())

    def test_require_explicit_scope_and_reject_non_endpoint_book(self):
        with self.assertRaisesRegex(ValueError, "collection slugs"):
            self.run_capture([], collections=())
        replies = fake_pages()[:1]
        replies[0]["data"][0]["bookNumber"] = "../evil"
        with self.assertRaisesRegex(ValueError, "book identifier"):
            self.run_capture(replies)
        self.assertFalse(self.output.exists())

    def test_allowlisted_field_must_not_echo_key(self):
        replies = fake_pages()
        replies[1]["data"][0]["hadith"][0]["body"] = "dummy-acquisition-key"
        with self.assertRaisesRegex(ValueError, "Credential appeared"):
            self.run_capture(replies)
        self.assertFalse(self.output.exists())

    def test_later_page_pagination_never_coerces_numbers_or_booleans(self):
        for field, value in [("total", 2.0), ("limit", True), ("previous", True)]:
            with self.subTest(field=field):
                replies = fake_pages()
                replies[-1][field] = value
                with self.assertRaisesRegex(ValueError, "Invalid response pagination"):
                    self.run_capture(replies)
                self.assertFalse(self.output.exists())

    def test_rejects_malformed_grade_arrays_bad_body_and_repeated_urn(self):
        for field, value, error in [
            ("grades", {}, "Malformed grade"),
            ("grades", ["bad"], "Malformed grade"),
            ("body", "bad\ufffd", "Invalid body"),
            ("urn", 101, "repeated source URN"),
        ]:
            with self.subTest(field=field, value=value):
                replies = fake_pages()
                replies[-1]["data"][0]["hadith"][0][field] = value
                with self.assertRaisesRegex(ValueError, error):
                    self.run_capture(replies)
                self.assertFalse(self.output.exists())

    def test_cumulative_response_budget_stops_capture(self):
        replies = fake_pages()
        byte_budget = len(encode(replies[0])) + len(encode(replies[1]))
        stub = Stub(replies)
        with self.assertRaisesRegex(ValueError, "byte budget"):
            capture(self.output, ("bukhari",), 3, 2, "dummy-acquisition-key", max_bytes=byte_budget,
                    opener=stub, clock=lambda: 0, pause=lambda _: None)
        self.assertEqual(len(stub.urls), 2)
        self.assertFalse(self.output.exists())

    def test_tirmidhi_pagination_failure_identifies_path_and_page_without_data(self):
        data = response("tirmidhi")
        catalogue = fake_pages()[0]
        pages = data["pages"]
        pages[1] = {"message": "dummy-acquisition-key secret publisher response"}
        stub = Stub([catalogue, *pages])
        with self.assertRaisesRegex(ValueError, r"pagination at /v1/collections/tirmidhi/books/1/hadiths page 2$"):
            capture(self.output, ["tirmidhi"], 3, 2, "dummy-acquisition-key", opener=stub,
                    clock=lambda: 0, pause=lambda _: None)
        self.assertFalse(self.output.exists())
        self.assertEqual(len(stub.urls), 3)

    def test_official_malik_collection_scan_preserves_validated_pages_and_replays(self):
        data = response("malik")
        data["pages"][1]["data"][0]["bookNumber"] = "2"
        stub = Stub(data["pages"])
        receipt = capture(self.output, ["malik"], 2, 2, "dummy-acquisition-key", opener=stub,
                          collection_scan=True, page_size=1, clock=lambda: 0, pause=lambda _: None)
        self.assertEqual(stub.urls, [
            "https://api.sunnah.com/v1/hadiths?page=1&limit=1&collection=malik",
            "https://api.sunnah.com/v1/hadiths?page=2&limit=1&collection=malik",
        ])
        saved = self.output / "malik.json"
        self.assertEqual(json.loads(saved.read_bytes()), {"collection": "malik", "collectionPages": data["pages"]})
        meta = receipt["collections"]["malik"]
        self.assertNotIn("catalogueSHA256", meta)
        self.assertEqual(meta["bookMetadataSource"], "passage-groups")
        imported = build(saved, self.root / "imported", meta["snapshotSHA256"], "Muwatta Malik", "1.0.0")
        self.assertEqual(imported["bookMetadataSource"], "passage-groups")
        self.assertEqual(imported["catalogCompleteness"], "unverified")
        self.assertEqual(imported["layers"]["ar"]["passages"], 2)

    def test_collection_scan_does_not_guess_book_order_or_scope(self):
        for number, collection in [("1", "tirmidhi"), ("2", "malik")]:
            with self.subTest(number=number, collection=collection):
                data = response("malik")["pages"]
                data[0]["data"][0]["bookNumber"] = "2"
                later_book = data[1]["data"][0]
                later_book["collection"] = collection
                first = data[0]["data"][0]
                third = json.loads(encode(first))
                third["bookNumber"] = number
                for item in third["hadith"]:
                    item["urn"] += 2
                data[1]["next"] = 3
                data.append({"data": [third], "total": 3, "limit": 1, "previous": 2, "next": None})
                for page in data:
                    page["total"] = 3
                with self.assertRaisesRegex(ValueError, "wrong scope|interleaves books"):
                    capture(self.output, ["malik"], 3, 3, "dummy-acquisition-key", opener=Stub(data),
                            collection_scan=True, page_size=1, clock=lambda: 0, pause=lambda _: None)
                self.assertFalse(self.output.exists())
