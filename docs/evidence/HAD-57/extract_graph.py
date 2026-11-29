"""Parse Arabic source editions, research corpora, and the official API fixture."""

import csv
import gzip
import io
import json
import re
import sqlite3
from hashlib import sha256
from html.parser import HTMLParser
from zipfile import ZipFile

MHASHIM = "1515f6cba21efed20d8916bf55acef1dffa0d2d5"
LK = "c45fa64aa40bf1d4a34b9b35359640a583b02881"
SUNNAH = "8fdbe7afcaa37abaf20e3d507522ce6c347acd2d"
KG = "8ae7e3d5be284a6b32a989cd41866343fc19501c"
MHASHIM_BOOKS = {
    "Maliks_Muwataa": "malik",
    "Musnad_Ahmad_Ibn-Hanbal": "ahmad",
    "Sahih_Al-Bukhari": "bukhari",
    "Sahih_Muslim": "muslim",
    "Sunan_Abu-Dawud": "abu-dawood",
    "Sunan_Al-Darimi": "darimi",
    "Sunan_Al-Nasai": "sunan-nasai",
    "Sunan_Al-Tirmidhi": "tirmidhi",
    "Sunan_Ibn-Maja": "ibn-majah",
}
LK_BOOKS = {
    "AbuDaud": "abu-dawood", "Bukhari": "bukhari", "IbnMaja": "ibn-majah",
    "Muslim": "muslim", "Nesai": "sunan-nasai", "Tirmizi": "tirmidhi",
}
ARABIC_BOOKS = {
    "صحيح البخاري": "bukhari", "صحيح مسلم": "muslim", "سنن أبي داود": "abu-dawood",
    "سنن الترمذي": "tirmidhi", "سنن النسائي": "sunan-nasai", "سنن ابن ماجه": "ibn-majah",
    "مسند أحمد": "ahmad", "موطأ مالك": "malik", "سنن الدارمي": "darimi",
}
KG_CANONICAL_BOOKS = dict(enumerate(
    ("bukhari", "muslim", "tirmidhi", "abu-dawood", "sunan-nasai", "ibn-majah", "darimi", "malik", "ahmad"),
    start=1,
))
GRAPH_QUERY = """
SELECT h.id, h.book_id, h.no_inbook AS number, h.nass AS text, h.matn AS grade,
       h.matn_start IS NOT NULL AND h.matn_end IS NOT NULL AS matn,
       EXISTS (SELECT 1 FROM sanads AS s WHERE s.hadith_id = h.id) AS has_chain
FROM hadiths AS h ORDER BY h.book_id, h.no_inbook, h.id
"""


def csv_members(archive):
    return (name for name in sorted(archive.namelist()) if name.endswith(".csv"))


def csv_cell(value):
    return "" if value is None or value.strip().lower() in {"nan", "null"} else value


def mhashim_records(root):
    with ZipFile(root / "mhashim.zip") as archive:
        for name in csv_members(archive):
            collection = MHASHIM_BOOKS[name.split("/")[1]]
            vocalized = "_mushakkala" in name
            with io.TextIOWrapper(archive.open(name), encoding="utf-8-sig", newline="") as file:
                for row in csv.reader(file):
                    identifier, text, *commentary = row
                    yield {
                        "source": "mhashim6", "collection": collection,
                        "edition": "vocalized" if vocalized else "unvocalized-copy",
                        "scope": "full-book", "locale": "ar", "id": identifier,
                        "text": text, "commentary": commentary[0] if commentary else None,
                        "version": MHASHIM,
                    }


def lk_records(root):
    with ZipFile(root / "lk.zip") as archive:
        for name in csv_members(archive):
            collection = LK_BOOKS[name.split("/")[1]]
            with io.TextIOWrapper(archive.open(name), encoding="utf-8-sig", newline="") as file:
                for line, row in enumerate(csv.DictReader(file), start=2):
                    identifier = csv_cell(row["Hadith_number"])
                    arabic = csv_cell(row["Arabic_Hadith"])
                    for locale, column in (("ar", "Arabic"), ("en", "English")):
                        yield {
                            "source": "lk-corpus", "collection": collection,
                            "edition": "lrec-2020", "scope": "partial",
                            "locale": locale, "id": identifier,
                            "record_id": f"{name.rsplit('/', 1)[1]}:{line}",
                            "text": csv_cell(row[f"{column}_Hadith"]),
                            "arabic": arabic, "chapter": csv_cell(row[f"Chapter_{column}"]),
                            "narrator": csv_cell(row[f"{column}_Isnad"]),
                            "reference": identifier, "grade": csv_cell(row.get(f"{column}_Grade")),
                            "version": LK,
                        }


def samt_records(root):
    manifest = json.loads((root / "samt-manifest.json").read_text(encoding="utf-8"))
    with ZipFile(root / "samt.zip") as archive:
        for name in sorted(archive.namelist()):
            if not name.endswith(".jsonl.gz"):
                continue
            relative = name.split("/", 1)[1]
            expected = manifest["files"][relative]
            raw = archive.read(name)
            if len(raw) != expected["bytes"] or sha256(raw).hexdigest() != expected["sha256"]:
                raise ValueError(f"Samt file failed publisher checksum: {name}")
            with gzip.open(io.BytesIO(raw), "rt", encoding="utf-8") as file:
                for line in file:
                    row = json.loads(line)
                    yield {
                        "source": "samt", "collection": row["collection"],
                        "edition": f"shamela-{row['edition']['shamela_id']}", "scope": "full-book",
                        "locale": "ar", "id": (
                            str(row["number"]) if row["number"] is not None else row["id"]
                        ),
                        "record_id": row["id"], "text": row["text"],
                        "chapter": row["bab"].get("title") or row["kitab"].get("title"),
                        "narrator": row.get("narrators"), "reference": row["refs"],
                        "matn": row["matn"], "segmentation_method": row["matn_method"],
                        "segmentation_confidence": row["matn_confidence"],
                        "version": manifest["version"],
                    }


class PlainHTML(HTMLParser):
    def __init__(self):
        super().__init__()
        self.parts = []

    def handle_data(self, data):
        self.parts.append(data)


def html_text(value):
    parser = PlainHTML()
    parser.feed(value)
    return " ".join(parser.parts)


MYSQL_ROW = re.compile(r"\((?:'(?:[^'\\]|\\.)*'|[^()'])*\)")
MYSQL_VALUE = re.compile(r"'((?:[^'\\]|\\.)*)'|([^,]+)")
MYSQL_ESCAPE = {"n": "\n", "r": "\r", "t": "\t", "0": "\0", "Z": "\x1a"}


def mysql_rows(path, table):
    prefix = f"INSERT INTO `{table}` VALUES "
    with path.open(encoding="utf-8") as file:
        for line in file:
            if not line.startswith(prefix):
                continue
            for row in MYSQL_ROW.findall(line[len(prefix):]):
                yield [
                    re.sub(r"\\(.)", lambda m: MYSQL_ESCAPE.get(m[1], m[1]), quoted)
                    if not bare else ("" if bare == "NULL" else bare)
                    for quoted, bare in MYSQL_VALUE.findall(row[1:-1])
                ]


def sunnah_fixture_records(root):
    for row in mysql_rows(root / "sunnah-fixture.sql", "HadithTable"):
        if len(row) != 17:
            raise ValueError("Unexpected Sunnah.com fixture schema")
        for locale, indices in (("ar", (7, 8, 9, 10)), ("en", (11, 12, 13, 14))):
            urn, chapter, text, grade = (row[index] for index in indices)
            yield {
                "source": "sunnah-com", "collection": row[0],
                "edition": "public-git-api-fixture", "scope": "sample",
                "locale": locale, "id": row[5], "record_id": urn,
                "text": text, "comparison_text": html_text(text),
                "arabic": row[9], "comparison_arabic": html_text(row[9]),
                "chapter": chapter, "reference": row[16], "grade": grade, "version": SUNNAH,
            }


def sanadset_records(root):
    csv.field_size_limit(16 * 1024 * 1024)
    with (root / "sanadset.csv").open(encoding="utf-8-sig", newline="") as file:
        for line, row in enumerate(csv.DictReader(file), start=2):
            text = row["Hadith"] or ""
            yield {
                "source": "sanadset", "collection": ARABIC_BOOKS.get(row["Book"], row["Book"]),
                "edition": "mendeley-v5", "scope": "metadata",
                "locale": "ar", "id": row["Num_hadith"] or "", "record_id": str(line),
                "text": text, "comparison_text": re.sub(r"</?[A-Z]+>", "", text),
                "narrator": int(float(row["Sanad_Length"] or 0)) > 0,
                "reference": row["Num_hadith"], "matn": row["Matn"], "version": "5",
            }


def graph_records(root):
    path = (root / "hadith-kg.db").resolve()
    with sqlite3.connect(f"{path.as_uri()}?mode=ro&immutable=1", uri=True) as db:
        db.row_factory = sqlite3.Row
        # The graph joins a source item to sources and chains by internal graph IDs.
        for row in db.execute(GRAPH_QUERY):
            collection = KG_CANONICAL_BOOKS.get(row["book_id"], f"kg-{row['book_id']}")
            yield {
                "source": "hadith-kg", "collection": collection,
                "edition": f"graph-book-{row['book_id']}", "scope": "metadata",
                "locale": "ar", "id": str(row["number"] or row["id"]),
                "record_id": str(row["id"]), "text": row["text"] or "",
                "narrator": row["has_chain"],
                "reference": row["number"], "grade": row["grade"],
                "matn": row["matn"], "version": KG,
            }


def details(root):
    path = (root / "hadith-kg.db").resolve()
    with sqlite3.connect(f"{path.as_uri()}?mode=ro&immutable=1", uri=True) as db:
        counts = {
            table: db.execute(f"SELECT count(*) FROM {table}").fetchone()[0]
            for table in ("books", "hadiths", "sanads", "sanad_rawis", "rawis", "alems", "aqwal",
                          "meaning_groups", "hadith_rawis", "hadith_ayas", "topics")
        }
        editions = db.execute(
            "SELECT id, name, author_name, dar, tabaa, hadith_qty FROM books ORDER BY id"
        ).fetchall()
        checks = {
            "hadiths_with_a_chain": "SELECT count(DISTINCT hadith_id) FROM sanads",
            "hadiths_with_multiple_chains": """
                SELECT count(*) FROM (SELECT hadith_id FROM sanads GROUP BY hadith_id HAVING count(*) > 1)
            """,
            "rawi_stubs": "SELECT count(*) FROM rawis WHERE is_stub = 1",
            "mentions_without_rawi": "SELECT count(*) FROM hadith_rawis WHERE rawi_id IS NULL",
            "mentions_with_unknown_rawi": """
                SELECT count(*) FROM hadith_rawis AS h LEFT JOIN rawis AS r ON r.id = h.rawi_id
                WHERE h.rawi_id IS NOT NULL AND r.id IS NULL
            """,
            "missing_matn_span": """
                SELECT count(*) FROM hadiths WHERE matn_start IS NULL OR matn_end IS NULL
            """,
            "present_matn_span_out_of_range": """
                SELECT count(*) FROM hadiths
                WHERE matn_start < 0 OR matn_end > length(nass) OR matn_start >= matn_end
            """,
        }
        return {"hadith-kg": {
            "upstream_from_db_meta": db.execute("SELECT value FROM meta WHERE key = 'source'").fetchone()[0],
            "table_rows": counts,
            "types": dict(db.execute("SELECT type, count(*) FROM hadiths GROUP BY type ORDER BY type")),
            "checks": {name: db.execute(sql).fetchone()[0] for name, sql in checks.items()},
            "book_index": [
                {"edition": f"graph-book-{key}", "collection": KG_CANONICAL_BOOKS.get(key, f"kg-{key}"),
                 "title": title, "collector": author, "print_publisher": publisher,
                 "print_edition": edition, "declared_rows": total}
                for key, title, author, publisher, edition, total in editions
            ],
        }}


def records(root):
    yield from mhashim_records(root)
    yield from lk_records(root)
    yield from samt_records(root)
    yield from sunnah_fixture_records(root)
    yield from graph_records(root)
    yield from sanadset_records(root)
