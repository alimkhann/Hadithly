"""Rebuild an exact search index from verified corpus shards before operator approval."""

import argparse
import json
import sqlite3
from pathlib import Path
from tempfile import TemporaryDirectory

from ingest_layered_search import build


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("expected", help="exact manifest digest, index digest and byte size to approve")
    args = parser.parse_args()
    expected = json.loads(args.expected)
    with TemporaryDirectory(prefix="hadithly-search-verify-") as directory:
        output = Path(directory) / "rebuilt"
        receipt = build(args.manifest, output)
        actual = {field: receipt[field] for field in ("manifestSHA256", "indexSHA256", "byteSize")}
        if actual != expected:
            raise ValueError("Rebuilt search index differs from the proposed exact edition receipt")
        database = (output / "search.sqlite").as_uri() + "?mode=ro&immutable=1"
        with sqlite3.connect(database, uri=True) as db:
            health = db.execute("PRAGMA quick_check").fetchall()
            count, = db.execute("SELECT count(*) FROM passages").fetchone()
            metadata = dict(db.execute("SELECT key, value FROM metadata"))
            if health != [("ok",)] or count != receipt["passageCount"] or any(
                metadata[key] != str(receipt[key])
                for key in ("manifestSHA256", "collectionId", "editionId", "locale", "passageCount")
            ):
                raise ValueError("Rebuilt search index failed its SQLite integrity or edition check")


if __name__ == "__main__":
    main()
