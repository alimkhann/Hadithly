import tempfile
import unittest
from pathlib import Path

from ingest import encode
from ingest_layered import build_translation, write_object
from layered_coverage import coverage
from test_ingest_layered import build, manifest_path, projection, translation


class CoverageTests(unittest.TestCase):
    def setUp(self):
        root = tempfile.TemporaryDirectory()
        self.addCleanup(root.cleanup)
        source = projection()
        row = source["volumes"][0]["passages"][0]
        row["grades"] = [
            {"authority": name, "label": label, "grade": "unknown", "sourceUrl": "https://example.test"}
            for name, label in (("A", "First"), ("B", "Second"))
        ]
        base = build(source, Path(root.name) / "ar")
        self.arabic = manifest_path(Path(root.name) / "ar", base)
        self.directory = Path(root.name) / "en"
        self.pack = build_translation(translation(source, base), self.arabic, self.directory)

    def report(self, pack):
        receipt = write_object(self.directory, encode(pack))
        return coverage(self.arabic, self.directory / (receipt["sha256"] + ".json"))

    def test_counts_canonical_members_per_book_with_repeated_printed_labels(self):
        books = self.report(self.pack)["books"]
        self.assertEqual([(b["bookId"], b["aligned"], b["members"], b["coverage"]) for b in books],
                         [("book-1", 1, 2, "partial"), ("book-2", 1, 1, "complete")])
        self.assertEqual(books[0]["translatedChapters"], 0)
        self.assertEqual(books[0]["passagesWithMultipleGradeLabels"], 1)
        self.assertEqual(books[0]["assertions"], 2)
        self.assertEqual(books[0]["classified"], 0)

    def test_missing_members_and_ineligible_titles_are_not_counted(self):
        single = dict(self.pack, shards=self.pack["shards"][:1], passageCount=1)
        self.assertEqual(self.report(single)["books"][1]["coverage"], "unavailable")
        with self.assertRaisesRegex(ValueError, "outline edition"):
            self.report(dict(single, translatedOutline=[{}]))
        self.assertEqual(coverage(self.arabic)["books"][0]["coverage"], "unassessed")

    def test_rejects_foreign_revision_shard_and_duplicate_members(self):
        first, last = self.pack["shards"]
        for change in [
            {"arabicContentSHA256": "0" * 64},
            {"shards": [dict(first, arabicIndexSHA256=last["arabicIndexSHA256"]), last]},
            {"shards": [first, first]},
        ]:
            with self.subTest(change=change), self.assertRaises(ValueError):
                self.report(self.pack | change)
