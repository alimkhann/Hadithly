"""Compare whole-file JSON, indexed JSON and SQLite using identical passages."""

import argparse
import gzip
import json
import resource
import sqlite3
import statistics
import subprocess
import sys
import time
from contextlib import closing
from pathlib import Path

from ingest import digest, encode


def compressed_bytes(value):
    return len(gzip.compress(encode(value), mtime=0))


def prepare(pack, database):
    document = json.loads(pack.read_bytes())
    rows = document["hadiths"]
    if database.exists():
        raise ValueError("Choose a new scratch database path")
    with closing(sqlite3.connect(database)) as db, db:
        db.execute("CREATE TABLE passages (page INTEGER PRIMARY KEY, number TEXT UNIQUE, record BLOB)")
        db.executemany(
            "INSERT INTO passages VALUES (?, ?, ?)",
            ((index, row["providerHadithId"], encode(row)) for index, row in enumerate(rows)),
        )
    combined = []
    language_specific = {locale: [] for locale in ("en", "ru")}
    shared_arabic = []
    for source_row in rows:
        editions = source_row["sourceEditions"]
        arabic = {**source_row, "sourceEditions": {"ar": editions["ar"]}}
        shared_arabic.append(compressed_bytes(arabic))
        combined.append(compressed_bytes(source_row))
        for locale in language_specific:
            if locale in editions:
                language_specific[locale].append(
                    compressed_bytes({"canonicalId": source_row["canonicalId"], locale: editions[locale]})
                )
    return {
        "entries": len(rows),
        "jsonBytes": pack.stat().st_size,
        "gzipJsonBytes": len(gzip.compress(pack.read_bytes(), mtime=0)),
        "sqliteBytes": database.stat().st_size,
        "gzipSqliteBytes": len(gzip.compress(database.read_bytes(), mtime=0)),
        "meanGzipEntryBytes": statistics.mean(combined),
        "meanSharedArabicBytes": statistics.mean(shared_arabic),
        "meanLocaleOnlyBytes": {locale: statistics.mean(sizes) for locale, sizes in language_specific.items()},
    }


def indexed_json_lookup(pack, index, page):
    record = index[page]["packRecord"]
    with pack.open("rb") as file:
        file.seek(record["offset"])
        data = file.read(record["byteSize"])
    if len(data) != record["byteSize"] or digest(data) != record["sha256"]:
        raise ValueError("Indexed passage bytes did not match")
    return json.loads(data)


def measure_lookup(start, lookup):
    assert lookup(0)["arabicText"]
    cold = time.perf_counter() - start
    start = time.perf_counter()
    for page in range(1, 101):
        assert lookup(page)["arabicText"]
    warm = (time.perf_counter() - start) / 100
    resident = resource.getrusage(resource.RUSAGE_SELF).ru_maxrss
    return {
        "firstReadMs": cold * 1_000,
        "warmMeanReadMs": warm * 1_000,
        "peakProcessRSSBytes": resident if sys.platform == "darwin" else resident * 1024,
    }


def read_trial(pack, database, index_path, format_name):
    start = time.perf_counter()
    if format_name == "sqlite":
        with closing(sqlite3.connect(f"{database.resolve().as_uri()}?mode=ro", uri=True)) as db:
            def lookup(page):
                record = db.execute("SELECT record FROM passages WHERE page=?", (page,)).fetchone()[0]
                return json.loads(record)

            return measure_lookup(start, lookup)
    if format_name == "indexed-json":
        index = json.loads(gzip.decompress(index_path.read_bytes()))

        def lookup(page):
            return indexed_json_lookup(pack, index, page)

        return measure_lookup(start, lookup)
    rows = json.loads(pack.read_bytes())["hadiths"]
    return measure_lookup(start, rows.__getitem__)

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("pack", type=Path)
    parser.add_argument("database", type=Path)
    parser.add_argument("--index", type=Path, help="Gzip collection index for the same pack")
    parser.add_argument("--trial", choices=("json", "sqlite", "indexed-json"))
    args = parser.parse_args()
    if args.trial:
        if args.trial == "indexed-json" and not args.index:
            parser.error("indexed-json requires --index")
        print(json.dumps(read_trial(args.pack, args.database, args.index, args.trial)))
        return
    measurements = prepare(args.pack, args.database)
    formats = ["json", "sqlite"]
    command = [sys.executable, __file__, str(args.pack), str(args.database)]
    if args.index:
        formats.append("indexed-json")
        command.extend(["--index", str(args.index)])
        measurements["gzipIndexBytes"] = args.index.stat().st_size
    for fmt in formats:
        measurements[fmt] = [
            json.loads(subprocess.check_output([*command, "--trial", fmt], text=True))
            for _ in range(3)
        ]
    print(json.dumps(measurements, indent=2))


if __name__ == "__main__":
    main()
