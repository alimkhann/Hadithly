"""Compare complete private Sunnah.com API captures with a pinned SQL export."""

import argparse
import gzip
import hashlib
import json
import re
import sys
from collections import Counter, defaultdict
from decimal import Decimal
from html.parser import HTMLParser
from pathlib import Path

from capture_sunnah_com import ORIGIN
from ingest_sunnah_com import checked_books, present

COLUMNS = tuple("""collection bookNumber babID englishBabNumber arabicBabNumber hadithNumber
ourHadithNumber arabicURN arabicBabName arabicText arabicgrade1 englishURN englishBabName
englishText englishgrade1 last_updated xrefs""".split())
GZIP_SHA256 = "1cbd4665949fe1902d2442f4164c547f646092d287ad65f3223cde879397dcb5"
INSERT = "INSERT INTO `HadithTable` VALUES"
SQL_TOKEN = re.compile(r"'(?:[^'\\]|\\.)*'|NULL|-?[0-9]+(?:\.[0-9]+)?")
ESCAPES = dict(zip("0bnrtZ\\'\"", "\0\b\n\r\t\x1a\\'\""))


def decode_escape(match):
    escape = match.group(1)
    if escape not in ESCAPES:
        raise ValueError("Unknown SQL escape")
    return ESCAPES[escape]


def sql_tuple(line):
    if not line.startswith("(") or not line.endswith(("),", ");")):
        raise ValueError("Invalid SQL row boundary")
    result, index = [], 1
    for _ in COLUMNS:
        match = SQL_TOKEN.match(line, index)
        if not match:
            raise ValueError("Unrecognized SQL field")
        value = match.group()
        index = match.end()
        if value.startswith("'"):
            while index < len(line) and line[index] == "'":
                tail = SQL_TOKEN.match(line, index)
                if not tail or not tail.group().startswith("'"):
                    raise ValueError("Unterminated SQL quote")
                value = value[:-1] + "''" + tail.group()[1:]
                index = tail.end()
            value = re.sub(r"\\(.)|('')", lambda m: "'" if m.group(2) else decode_escape(m), value[1:-1])
        result.append(None if value == "NULL" and not match.group().startswith("'") else value)
        if line[index] != ("," if len(result) < len(COLUMNS) else ")"):
            raise ValueError("SQL row does not match the pinned schema")
        index += 1
    if index != len(line) - 1:
        raise ValueError("Unexpected SQL row suffix")
    return dict(zip(COLUMNS, result))


def sql_rows(stream):
    columns = []
    active = False
    schema = False
    inserts = 0
    for raw in stream:
        line = raw.rstrip("\r\n")
        if active:
            yield sql_tuple(line)
            active = not line.endswith(";")
        elif line == "CREATE TABLE `HadithTable` (":
            schema = True
        elif schema:
            if match := re.match(r"^  `([A-Za-z0-9_]+)` ", line):
                columns.append(match.group(1))
            if line.startswith(")"):
                schema = False
        elif line == INSERT:
            if tuple(columns) != COLUMNS:
                raise ValueError("Unexpected dump table schema")
            inserts += 1
            active = True
        elif line.startswith(("INSERT", "REPLACE", "(")):
            raise ValueError("Unexpected SQL data statement")
    if active or schema or not inserts:
        raise ValueError("Incomplete SQL dump")


class RenderedText(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.parts = []

    def handle_data(self, data):
        self.parts.append(data)

    def handle_starttag(self, tag, _attributes):
        if tag in ("br", "p", "li", "div", "tr", "td"):
            self.parts.append(" ")

    def handle_endtag(self, tag):
        self.handle_starttag(tag, ())


def rendered(value):
    p = RenderedText()
    p.feed(value or "")
    p.close()
    return " ".join("".join(p.parts).split())


def urn(value):
    if type(value) not in (str, int) or not re.fullmatch(r"[1-9][0-9]*", str(value)):
        raise ValueError("Invalid publisher URN")
    return int(value)


def decimal_id(value):
    if value is None or not re.fullmatch(r"[0-9]+(?:\.[0-9]+)?", str(value)):
        raise ValueError("Invalid chapter ID")
    return Decimal(str(value))


def add(target, key, row):
    if key in target:
        raise ValueError("Duplicate (language, URN)")
    target[key] = row


def catalogue_books(pages):
    if not isinstance(pages, list) or not pages or not isinstance(pages[0], dict):
        raise ValueError("Empty or invalid book catalogue")
    total, limit = pages[0]["total"], pages[0]["limit"]
    if type(total) is not int or type(limit) is not int or total <= 0 or not 1 <= limit <= 100:
        raise ValueError("Invalid book catalogue bounds")
    page_count = (total + limit - 1) // limit
    if len(pages) != page_count:
        raise ValueError("Book catalogue pagination is incomplete")
    result = []
    for index, page in enumerate(pages):
        previous = index or None
        following = index + 2 if index + 1 < page_count else None
        data = page["data"]
        if (type(page["total"]) is not int or page["total"] != total
            or type(page["limit"]) is not int or page["limit"] != limit
            or type(page["previous"]) is not type(previous) or page["previous"] != previous
            or type(page["next"]) is not type(following) or page["next"] != following
            or not isinstance(data, list) or len(data) != min(limit, total - len(result))):
            raise ValueError("Invalid book catalogue pagination")
        result.extend(data)
    return result


def api_rows(payload, slug):
    if payload["collection"] != slug:
        raise ValueError("Wrong API collection")
    result = {}
    for _, rows in checked_books(payload):
        for row in rows:
            if row["collection"] != slug:
                raise ValueError("Wrong API passage collection")
            for language in row["hadith"]:
                lang = language["lang"]
                if not isinstance(lang, str) or not re.fullmatch(r"[a-z]{2,3}", lang):
                    raise ValueError("Unsupported language key")
                grades = []
                for grade in language["grades"]:
                    label, grader = grade["grade"], grade["graded_by"]
                    if not isinstance(label, str) or not (grader is None or isinstance(grader, str)):
                        raise ValueError("Malformed API grade")
                    grades.append((label, grader))
                add(result, (lang, urn(language["urn"])), {
                    "bookNumber": row["bookNumber"],
                    "chapterId": decimal_id(row["chapterId"]),
                    "hadithNumber": row["hadithNumber"],
                    "chapterNumber": language["chapterNumber"],
                    "chapterTitle": language["chapterTitle"],
                    "body": language["body"],
                    "grades": tuple(grades),
                })
    if not result:
        raise ValueError("Empty API collection")
    return result


def coverage_counts(counter, row, api):
    counter["records"] += 1
    counter["bodies"] += present(row["body"])
    counter["chapterTitles"] += present(row["chapterTitle"])
    counter["chapterNumbers"] += present(row["chapterNumber"])
    if api:
        grades = row["grades"]
        valid_labels = sum(present(label) for label, _ in grades)
        named = sum(present(label) and present(grader) for label, grader in grades)
        counter["rowsWithGradeLabel"] += valid_labels > 0
        counter["gradeLabels"] += valid_labels
        counter["rowsWithNamedGrader"] += named > 0
        counter["namedGraderAssertions"] += named
        counter["rowsWithMultipleLabels"] += valid_labels > 1
    else:
        has_label = present(row["grade1"])
        counter["rowsWithGradeLabel"] += has_label
        counter["gradeLabels"] += has_label


def dump_rows(rows, slugs, archive_coverage=None):
    result = {slug: {} for slug in slugs}
    for row in rows:
        slug = row["collection"]
        if slug not in result and archive_coverage is None:
            continue
        for lang, label in (("ar", "arabic"), ("en", "english")):
            raw_urn = row[label + "URN"]
            if raw_urn == "0" and not row[label + "Text"]:
                continue
            record = {
                "bookNumber": row["bookNumber"],
                "chapterId": decimal_id(row["babID"]),
                "hadithNumber": row["hadithNumber"],
                "chapterNumber": row[label + "BabNumber"],
                "chapterTitle": row[label + "BabName"],
                "body": row[label + "Text"],
                "grade1": row[label + "grade1"],
            }
            identity = (lang, urn(raw_urn))
            if slug in result:
                add(result[slug], identity, record)
            if archive_coverage is not None:
                by_book = archive_coverage.setdefault(slug, {}).setdefault(record["bookNumber"], {})
                coverage_counts(by_book.setdefault(lang, Counter()), record, api=False)
    return result


def book_coverage(api, dump):
    books = defaultdict(lambda: defaultdict(Counter))
    for key, row in api.items():
        lang, _ = key
        counters = books[row["bookNumber"]][lang]
        coverage_counts(counters, row, api=True)
        if lang in {"ar", "en"}:
            archive = dump.get(key)
            if archive is None:
                counters["noExactDumpURN"] += 1
            elif archive["bookNumber"] != row["bookNumber"]:
                counters["dumpBookNumberDiffers"] += 1
            else:
                counters["exactDumpURNSameBook"] += 1
                counters["bodyRawDifferentInSameBook"] += row["body"] != archive["body"]
                first = row["grades"][0][0] if row["grades"] else ""
                counters["primaryGradeLabelDifferentInSameBook"] += first != archive["grade1"]
    no_api = defaultdict(lambda: defaultdict(Counter))
    for key, row in dump.items():
        if key not in api:
            no_api[row["bookNumber"]][key[0]]["noExactAPIURN"] += 1
    return {"apiByBook": books, "dumpOnlyByBook": no_api}


def compare(api, dump):
    result = {}
    for lang in sorted({key[0] for key in api.keys() | dump.keys()}):
        a = {key[1]: row for key, row in api.items() if key[0] == lang}
        if lang not in {"ar", "en"}:
            result[lang] = {"api": len(a), "status": "unsupported-by-dump-schema"}
            continue
        d = {key[1]: row for key, row in dump.items() if key[0] == lang}
        common = a.keys() & d.keys()
        counts = Counter()
        for key in common:
            left, right = a[key], d[key]
            for field in ("bookNumber", "hadithNumber", "chapterNumber", "chapterTitle", "body"):
                counts[field + "RawDifferent"] += left[field] != right[field]
            counts["chapterIdNumericDifferent"] += left["chapterId"] != right["chapterId"]
            for field in ("chapterTitle", "body"):
                counts[field + "RenderedDifferent"] += rendered(left[field]) != rendered(right[field])
            api_grades = left["grades"]
            dump_label = right["grade1"]
            counts["primaryGradeLabelDifferent"] += (api_grades[0][0] if api_grades else "") != dump_label
            counts["gradeLabelSequenceDifferent"] += tuple(label for label, _ in api_grades) != (
                (dump_label,) if dump_label else ()
            )
            counts["apiAdditionalGradeLabels"] += max(0, len(api_grades) - 1)
            counts["apiRowsWithMultipleGrades"] += len(api_grades) > 1
            counts["apiNamedGraderAssertionsNotRepresentedInDump"] += sum(
                present(label) and present(grader) for label, grader in api_grades
            )
            counts["apiNullGraders"] += sum(grader is None for _, grader in api_grades)
            counts["apiEmptyGraders"] += sum(grader == "" for _, grader in api_grades)
            counts["apiWhitespaceOnlyGraders"] += sum(
                isinstance(grader, str) and bool(grader) and not grader.strip() for _, grader in api_grades
            )
        result[lang] = {
            "api": len(a), "dump": len(d), "matched": len(common),
            "missingAPI": len(d.keys() - a.keys()), "missingDump": len(a.keys() - d.keys()),
            "missingAPIExampleURNs": sorted(d.keys() - a.keys())[:5],
            "missingDumpExampleURNs": sorted(a.keys() - d.keys())[:5],
            "commonSourceOrderChanged": [k for k in a if k in common] != [k for k in d if k in common],
            "matchedFieldDifferences": counts,
        }
    return result


FORTY_ARCHIVE_BOOKS = {"nawawi40": "1", "qudsi40": "2"}


def archive_scope(slug, api, dumps):
    direct = dumps.get(slug, {})
    book = FORTY_ARCHIVE_BOOKS.get(slug)
    if direct or book is None:
        return direct, {"collection": slug, "proof": "same-collection-name"}
    rows = {key: row for key, row in dumps.get("forty", {}).items()
            if row["bookNumber"] == book}
    candidate = {"collection": "forty", "bookNumber": book}
    comparable_api = {key: row for key, row in api.items() if key[0] in {"ar", "en"}}
    if ({key[0] for key in comparable_api} == {"ar", "en"}
        and rows.keys() == comparable_api.keys()
        and all(row["bookNumber"] == book for row in comparable_api.values())):
        return rows, {**candidate, "proof": "full-language-urn-set"}
    return {}, {**candidate, "proof": "candidate-not-confirmed"}


def run(dump_path, directories):
    captures = {}
    for directory in directories:
        receipt_data = (directory / "capture-receipt.json").read_bytes()
        receipt = json.loads(receipt_data)
        if receipt.get("source") != ORIGIN:
            raise ValueError("Expected an official Sunnah.com capture receipt")
        for slug, item in receipt["collections"].items():
            if not re.fullmatch(r"[a-z0-9-]{1,80}", slug) or slug in captures:
                raise ValueError("Invalid or duplicate capture collection")
            data = (directory / (slug + ".json")).read_bytes()
            digest = hashlib.sha256(data).hexdigest()
            if digest != item["snapshotSHA256"]:
                raise ValueError("API capture does not match complete receipt")
            catalogue_data = (directory / (slug + "-catalogue-pages.json")).read_bytes()
            if hashlib.sha256(catalogue_data).hexdigest() != item["catalogueSHA256"]:
                raise ValueError("Capture differs from its book catalogue receipt")
            catalogue = json.loads(catalogue_data)
            payload = json.loads(data)
            if (type(item["books"]) is not int or item["books"] != len(payload["books"])
                or catalogue_books(catalogue) != payload["books"]):
                raise ValueError("Book catalogue and passage capture have different identities")
            captures[slug] = (api_rows(payload, slug), digest, hashlib.sha256(receipt_data).hexdigest())
    if not captures:
        raise ValueError("No complete API capture")
    with dump_path.open("rb") as file:
        if hashlib.file_digest(file, "sha256").hexdigest() != GZIP_SHA256:
            raise ValueError("Publisher dump digest mismatch")
        file.seek(0)
        archive_coverage = {}
        with gzip.open(file, "rt", encoding="utf8", errors="strict") as sql:
            archive_collections = set(captures)
            if archive_collections & FORTY_ARCHIVE_BOOKS.keys():
                archive_collections.add("forty")
            dumps = dump_rows(sql_rows(sql), archive_collections, archive_coverage)
    reports = {}
    for slug, capture in sorted(captures.items()):
        offline, scope = archive_scope(slug, capture[0], dumps)
        reports[slug] = {
            "apiSnapshotSHA256": capture[1], "apiReceiptSHA256": capture[2],
            "archiveScope": scope, "languages": compare(capture[0], offline),
            **book_coverage(capture[0], offline),
        }
    return {
        "source": "Sunnah.com", "dumpSHA256": GZIP_SHA256, "dumpDate": "2026-06-19",
        "dumpGradeShape": "single label per language; no structured grader or assessment array",
        "unmeasuredFields": ["xrefs", "standalone chapter catalogue metadata"],
        "apiReceiptScope": "locally checksummed publisher-request receipt; not independently authenticated",
        "archiveByCollectionAndBook": archive_coverage,
        "collections": reports,
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("dump", type=Path)
    parser.add_argument("captures", type=Path, nargs="+")
    args = parser.parse_args()
    try:
        print(json.dumps(run(args.dump, args.captures), indent=2, sort_keys=True))
    except (ValueError, TypeError, AttributeError, IndexError, KeyError, OSError, EOFError):
        print("Invalid input: check immutable pins, API capture receipts and the SQL schema.", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())
