#!/usr/bin/env python3
"""Build a local Fawaz Preview database from the pinned HAD-41 files."""

import argparse
import hashlib
import json
import os
import sqlite3
import sys
import tempfile
from contextlib import closing
from decimal import Decimal
from pathlib import Path
from urllib.parse import urlsplit

REPO = Path(__file__).resolve().parents[3]
SNAPSHOT = "df57907be35291c91ad6a6691180e22ca9920784"
LANGUAGES = {
    "ara": "ar", "ben": "bn", "eng": "en", "fra": "fr", "ind": "id",
    "rus": "ru", "tam": "ta", "tur": "tr", "urd": "ur",
}
SCHEMA = """
PRAGMA application_id = 0x4657415A;
PRAGMA user_version = 1;
PRAGMA foreign_keys = ON;
CREATE TABLE snapshot (revision TEXT NOT NULL);
CREATE TABLE collection (id TEXT PRIMARY KEY, title TEXT NOT NULL);
CREATE TABLE edition (
    id TEXT PRIMARY KEY, collection TEXT NOT NULL REFERENCES collection(id),
    locale TEXT NOT NULL, language TEXT NOT NULL, title TEXT NOT NULL, credit TEXT NOT NULL,
    source TEXT NOT NULL, comments TEXT NOT NULL, rtl INTEGER NOT NULL,
    populated INTEGER NOT NULL, total INTEGER NOT NULL
);
CREATE TABLE book (
    edition TEXT NOT NULL REFERENCES edition(id), number INTEGER NOT NULL, title TEXT NOT NULL,
    PRIMARY KEY (edition, number)
);
CREATE TABLE passage (
    edition TEXT NOT NULL, number TEXT NOT NULL, ordinal INTEGER NOT NULL, book INTEGER NOT NULL,
    book_number INTEGER NOT NULL, arabic_number TEXT, text TEXT NOT NULL,
    PRIMARY KEY (edition, number), FOREIGN KEY (edition, book) REFERENCES book(edition, number)
);
"""


def load_receipt(source):
    manifest = json.loads((REPO / "docs/evidence/HAD-41/coverage.json").read_bytes())
    prefix = f"/fawazahmed0/hadith-api/{SNAPSHOT}/"
    verified = {}
    for entry in manifest["source_artifacts"]:
        url_path = urlsplit(entry["url"]).path
        if not url_path.startswith(prefix):
            continue
        name = url_path.removeprefix(prefix)
        path = source / name
        with path.open("rb") as source_file:
            checksum = hashlib.file_digest(source_file, "sha256").hexdigest()
        if path.stat().st_size != entry["bytes"] or checksum != entry["sha256"]:
            raise ValueError(f"HAD-41 checksum mismatch for {name}")
        verified[name] = path
    if len(verified) != 75:
        raise ValueError("Expected 75 pinned Fawaz source files")
    return verified


def write_collection(database, slug, definition, load_edition):
    database.execute("INSERT INTO collection VALUES (?, ?)", (slug, definition["name"]))
    editions = [(entry, load_edition(entry["name"])) for entry in definition["collection"]]
    references = {}
    for _, edition in editions:
        for row in edition["hadiths"]:
            raw = row["hadithnumber"]
            key = Decimal(raw)
            reference = (str(raw), row["reference"])
            if references.setdefault(key, reference) != reference:
                raise ValueError("Fawaz editions disagree on a passage reference")
    order = {number: index for index, number in enumerate(sorted(references))}
    for entry, data in editions:
        write_edition(database, slug, entry, data, order)


def write_edition(database, slug, entry, data, order):
    code = entry["name"]
    metadata = data["metadata"]
    rows = data["hadiths"]
    database.execute(
        "INSERT INTO edition VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
        (
            code, slug, LANGUAGES[code.split("-", 1)[0]], entry["language"],
            entry["book"] or metadata["name"], entry["author"], entry["source"], entry["comments"],
            entry["direction"] == "rtl", sum(bool(row["text"].strip()) for row in rows), len(rows),
        ),
    )
    database.executemany(
        "INSERT INTO book VALUES (?, ?, ?)",
        ((code, int(number), title) for number, title in metadata["sections"].items()),
    )
    database.executemany(
        "INSERT INTO passage VALUES (?, ?, ?, ?, ?, ?, ?)",
        (passage(code, row, order) for row in rows),
    )


def passage(code, row, order):
    number = row["hadithnumber"]
    reference = row["reference"]
    arabic = row.get("arabicnumber")
    return (
        code, str(number), order[Decimal(number)], reference["book"], reference["hadith"],
        None if arabic is None else str(arabic), row["text"],
    )


def write_preview(destination, revision, catalog, load_edition):
    destination = destination.resolve()
    if destination.is_relative_to(REPO) or destination.suffix != ".fawazpreview":
        raise ValueError("Choose a .fawazpreview output file outside the repository")
    if destination.exists():
        raise ValueError("Output already exists")
    with tempfile.NamedTemporaryFile(dir=destination.parent, delete=False) as temporary:
        candidate = Path(temporary.name)
    try:
        with closing(sqlite3.connect(candidate)) as database, database:
            database.executescript(SCHEMA)
            database.execute("INSERT INTO snapshot VALUES (?)", (revision,))
            for slug, definition in catalog.items():
                write_collection(database, slug, definition, load_edition)
        os.link(candidate, destination)
    finally:
        candidate.unlink(missing_ok=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="Local HAD-41 raw/fawaz directory")
    parser.add_argument("output", type=Path, help="Private .fawazpreview file outside this checkout")
    args = parser.parse_args()
    try:
        files = load_receipt(args.source)
        catalog = json.loads(files["editions.json"].read_bytes())

        def load_edition(code):
            return json.loads(files[f"editions/{code}.min.json"].read_bytes(), parse_float=Decimal)

        write_preview(args.output, SNAPSHOT, catalog, load_edition)
    except (KeyError, OSError, ValueError, sqlite3.Error) as error:
        print(f"Could not prepare the local preview ({type(error).__name__}).", file=sys.stderr)
        return 1
    print("Prepared the owner-private Fawaz preview from 75 verified source files.")
    return 0


if __name__ == "__main__":
    sys.exit(main())
