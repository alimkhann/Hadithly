"""Synthetic data and checks for the Fawaz Preview SQLite interchange."""

import sqlite3
import sys
import tempfile
import unittest
from contextlib import closing
from decimal import Decimal
from pathlib import Path

from make_preview import write_preview

CATALOG = {
    "example": {
        "name": "Example collection",
        "collection": [
            {
                "name": "ara-example", "language": "Arabic", "direction": "rtl",
                "book": "Example Arabic edition", "author": "Example credit", "source": "", "comments": "",
            },
            {
                "name": "rus-example", "language": "Russian", "direction": "ltr",
                "book": "Example Russian edition", "author": "Example translator", "source": "", "comments": "",
            },
        ],
    },
}


def record(number, book, index, text):
    return {"hadithnumber": number, "reference": {"book": book, "hadith": index}, "text": text}


def fixture_edition(code):
    arabic = code.startswith("ara-")
    rows = [
        record(1, 0, 1, "هذه جملة عربية لاختبار اتجاه النص" if arabic else "Пример русского текста"),
        record(Decimal("1.25"), 1, 1, "هذا نص تجريبي طويل لاختبار التفاف السطر على شاشة الهاتف" if arabic else "  "),
    ]
    if not arabic:
        rows[1]["arabicnumber"] = 16
        rows.append(record(3, 1, 2, "В этой записи есть только перевод.") | {"arabicnumber": 17})
    return {"metadata": {"sections": {"0": "", "1": "كتاب الاختبار" if arabic else "Пробный раздел"}}, "hadiths": rows}


def make_fixture(destination):
    write_preview(destination, "synthetic", CATALOG, fixture_edition)


def make_broken_fixture(destination):
    make_fixture(destination)
    with closing(sqlite3.connect(destination)) as database, database:
        database.executescript("""
            ALTER TABLE passage RENAME TO original_passage;
            CREATE TABLE passage AS SELECT * FROM original_passage;
            DROP TABLE original_passage;
            UPDATE passage SET book = 99 WHERE number = '3';
        """)


class PreviewTests(unittest.TestCase):
    def test_number_order_book_membership_and_sparse_editions(self):
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory) / "Synthetic.fawazpreview"
            make_fixture(output)
            with closing(sqlite3.connect(output)) as database:
                self.assertEqual(database.execute("PRAGMA application_id").fetchone()[0], 0x4657415A)
                coverage = database.execute("SELECT id, populated, total FROM edition ORDER BY id").fetchall()
                self.assertEqual(coverage, [("ara-example", 2, 2), ("rus-example", 2, 3)])
                rows = database.execute(
                    "SELECT DISTINCT number, ordinal, book, book_number FROM passage ORDER BY ordinal",
                ).fetchall()
                self.assertEqual(rows, [("1", 0, 0, 1), ("1.25", 1, 1, 1), ("3", 2, 1, 2)])
                self.assertEqual(database.execute("PRAGMA foreign_key_check").fetchall(), [])
            with self.assertRaisesRegex(ValueError, "already exists"):
                make_fixture(output)

    def test_conflicting_references_fail_without_leaving_partial_output(self):
        def conflicting_edition(code):
            data = fixture_edition(code)
            if code == "rus-example":
                data["hadiths"][0]["reference"]["hadith"] = 2
            return data

        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory) / "Broken.fawazpreview"
            with self.assertRaisesRegex(ValueError, "disagree"):
                write_preview(output, "synthetic", CATALOG, conflicting_edition)
            self.assertEqual(list(output.parent.iterdir()), [])


if __name__ == "__main__":
    if len(sys.argv) == 3 and sys.argv[1] == "--make-fixture":
        make_fixture(Path(sys.argv[2]))
    elif len(sys.argv) == 3 and sys.argv[1] == "--make-broken-fixture":
        make_broken_fixture(Path(sys.argv[2]))
    else:
        unittest.main()
