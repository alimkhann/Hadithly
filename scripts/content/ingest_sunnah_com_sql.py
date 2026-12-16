"""Stage the official pinned Tirmidhi SQL edition as a distinct private candidate."""

import argparse
import gzip
from io import BytesIO, TextIOWrapper
from itertools import groupby
from pathlib import Path

from compare_sunnah_com_sql import GZIP_SHA256, sql_rows
from ingest import digest, encode
from ingest_layered import require
from ingest_sunnah_com import project, write_candidate
from sunnah_com_text import reader_text

SLUG = "tirmidhi"
NAME = "Jami at-Tirmidhi"
NAMESPACE = "sunnah-com-sql"
SOURCE_URL = "https://sunnah.com/tirmidhi"
ORDER_BASIS = "physical-insert-order-validated-by-book-ourHadithNumber-and-both-language-URNs"


def positive(value):
    require(isinstance(value, str) and value.isascii() and value.isdecimal() and int(value) > 0,
            "SQL edition has an invalid identity")
    return int(value)


def archive_record(row):
    # SQL stores labels, not attributed assertions. Preserve raw wording, including blanks.
    def language(code, prefix):
        return {
            "lang": code,
            "urn": positive(row[f"{prefix}URN"]),
            "body": row[f"{prefix}Text"],
            "chapterNumber": row[f"{prefix}BabNumber"],
            "chapterTitle": row[f"{prefix}BabName"],
            "grades": [{"grade": row[f"{prefix}grade1"]}] if row[f"{prefix}grade1"] is not None else [],
        }
    return {"collection": SLUG, "bookNumber": row["bookNumber"], "chapterId": row["babID"],
            "hadithNumber": row["hadithNumber"], "hadith": [language("ar", "arabic"), language("en", "english")]}


def archive_projection(rows):
    books, archive_rows, seen_books, pages = [], [], set(), []
    for book, chunk in groupby((row for row in rows if row["collection"] == SLUG), key=lambda row: row["bookNumber"]):
        positive(book)
        require(book not in seen_books, "SQL source insertion order interleaves books")
        seen_books.add(book)
        publisher_rows = list(chunk)
        order = [tuple(positive(row[key]) for key in ("ourHadithNumber", "arabicURN", "englishURN"))
                 for row in publisher_rows]
        require(all(all(a < b for a, b in zip(left, right, strict=True)) for left, right in zip(order, order[1:])),
                "SQL source insertion order does not agree with order and bilingual identities")
        records = [archive_record(row) for row in publisher_rows]
        total = len(records)
        books.append({"bookNumber": book, "book": [], "numberOfHadith": total})
        for i, position in enumerate(range(0, total, 100)):
            pages.append({"data": records[position:position + 100], "total": total, "limit": 100,
                          "previous": i or None, "next": i + 2 if position + 100 < total else None})
        archive_rows.extend(publisher_rows)
    require(books, "Archive has no Tirmidhi records")
    result = project({"collection": SLUG, "books": books, "pages": pages}, NAME, SOURCE_URL,
                     namespace=NAMESPACE, render=lambda body: reader_text(body, legacy_archive=True))
    for row, original in zip(result[2], archive_rows, strict=True):
        row["sqlOurHadithNumber"] = original["ourHadithNumber"]
    return result


def build(source, output, min_app_version):
    # Never execute SQL or permit an unpinned archive to supply reading content.
    raw = source.read_bytes()
    require(digest(raw) == GZIP_SHA256, "Official SQL gzip hash mismatch")
    with TextIOWrapper(gzip.GzipFile(fileobj=BytesIO(raw)), encoding="utf-8") as stream:
        projection = archive_projection(sql_rows(stream))
    return write_candidate(
        output, projection, SLUG, SOURCE_URL, GZIP_SHA256, NAME, min_app_version, 0,
        metadata={"dataset": "official-sql-2026-06-19", "apiParity": "unverified",
                  "bookMetadataSource": "sql-passage-groups", "passageOrderBasis": ORDER_BASIS,
                  "readerMarkupPolicy": "sql-inert-quran-spans-and-optional-paragraph-ends"},
        namespace=NAMESPACE, revision="sql-2026-06-19",
    )


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--min-app-version", required=True)
    args = parser.parse_args()
    print(encode(build(args.source, args.output, args.min_app_version)).decode())
