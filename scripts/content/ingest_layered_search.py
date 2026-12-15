"""Index one verified schema 3 source edition for portable lexical search."""

import argparse
import re
import sqlite3
import unicodedata
from contextlib import closing
from hashlib import file_digest
from pathlib import Path

from ingest import encode
from ingest_layered import (
    MANIFEST_BYTES,
    private_output,
    read_object,
    require,
    verified_shards,
)

SCHEMA_VERSION = 1
CJK = re.compile(r"[\u3041-\u30ff\u3400-\u9fff\U00020000-\U0002fa1f]+")
ARABIC_SCRIPT_LOCALES = {"ar", "fa", "ps", "ur"}
MAX_RESULTS = 50


def search_text(original, locale):
    language = locale.split("-")[0]
    text = unicodedata.normalize("NFKC", original).lower()
    if language in ARABIC_SCRIPT_LOCALES:
        text = "".join(
            char for char in text if char != "ـ"
            and not (0x0600 <= ord(char) <= 0x08FF and unicodedata.category(char).startswith("M"))
        )
    if language in {"ja", "zh"}:
        def bigrams(match):
            run = match.group()
            return " " + " ".join(run[i:i + 2] for i in range(max(1, len(run) - 1))) + " "

        text = CJK.sub(bigrams, text)
    return text


def exact_query(original, locale):
    if len(original) > 256:
        return None
    normalized = unicodedata.normalize("NFKC", original.strip())
    if locale.split("-")[0] in {"ja", "zh"} and len(normalized) == 1 and CJK.fullmatch(normalized):
        return "characters", normalized
    text = search_text(original, locale)
    tokens = "".join(char if unicodedata.category(char)[0] in {"L", "M", "N"} else " " for char in text).split()
    return ("tokens", '"' + " ".join(tokens) + '"') if tokens else None


def insert_shard(db, shard, pack, locale, offset):
    passages = []
    for row, passage in enumerate(pack):
        canonical_id = passage["canonicalId"]
        ordinal = offset + row + 1
        passages.append((ordinal, canonical_id, shard["volumeId"], shard["index"]["sha256"], row))
        text = passage["text"]
        characters = ""
        if locale.split("-")[0] in {"ja", "zh"}:
            characters = " ".join("".join(CJK.findall(unicodedata.normalize("NFKC", text))))
        db.execute(
            "INSERT INTO lexical(docid, tokens, characters) VALUES (?, ?, ?)",
            (ordinal, search_text(text, locale), characters),
        )
        aliases = {(item["scheme"], item["label"]) for item in passage["printedNumbers"]}
        db.executemany(
            "INSERT INTO aliases(scheme, label, ordinal) VALUES (?, ?, ?)",
            ((scheme, label, ordinal) for scheme, label in sorted(aliases)),
        )
    db.executemany("INSERT INTO passages VALUES (?, ?, ?, ?, ?)", passages)
    return len(passages)


def build(manifest_path, output):
    manifest = read_object(manifest_path, manifest_path.stem, MANIFEST_BYTES)
    require(
        manifest["format"] == "hadithly-offline-manifest" and manifest["schemaVersion"] == 3
        and manifest["kind"] in {"base", "pack"},
        "Expected a schema 3 corpus manifest",
    )
    metadata = {
        "searchSchemaVersion": SCHEMA_VERSION,
        "collectionId": manifest["collectionId"],
        "editionId": manifest["edition"]["editionId"],
        "locale": manifest["locale"],
        "manifestSHA256": manifest_path.stem,
        "passageCount": manifest["passageCount"],
    }
    with private_output(output) as directory:
        path = directory / "search.sqlite"
        with closing(sqlite3.connect(path)) as db, db:
            db.executescript("""
                PRAGMA page_size=4096;
                PRAGMA user_version=1;
                CREATE TABLE metadata(key TEXT PRIMARY KEY, value TEXT NOT NULL) WITHOUT ROWID;
                CREATE TABLE passages(
                    ordinal INTEGER PRIMARY KEY,
                    canonicalId TEXT NOT NULL UNIQUE,
                    volumeId TEXT NOT NULL,
                    indexSHA256 TEXT NOT NULL,
                    shardRow INTEGER NOT NULL
                );
                CREATE TABLE aliases(
                    scheme TEXT NOT NULL, label TEXT NOT NULL, ordinal INTEGER NOT NULL,
                    PRIMARY KEY(scheme, label, ordinal)
                ) WITHOUT ROWID;
                CREATE VIRTUAL TABLE lexical USING fts4(tokens, characters, content="", tokenize=unicode61);
            """)
            db.executemany("INSERT INTO metadata VALUES (?, ?)", ((key, str(value)) for key, value in metadata.items()))
            count = 0
            for shard, pack in verified_shards(manifest_path.parent, manifest):
                count += insert_shard(db, shard, pack, manifest["locale"], count)
            require(count == manifest["passageCount"], "Published and indexed passage counts differ")
            db.execute("INSERT INTO lexical(lexical) VALUES ('optimize')")
        with path.open("rb") as stream:
            index_sha256 = file_digest(stream, "sha256").hexdigest()
        metadata.update(
            indexSHA256=index_sha256, byteSize=path.stat().st_size,
            sqliteVersion=sqlite3.sqlite_version, unicodeVersion=unicodedata.unidata_version,
        )
        (directory / "receipt.json").write_bytes(encode(metadata) + b"\n")
        return metadata


def search(db, query, locale, limit=20):
    match = exact_query(query, locale)
    if not match:
        return []
    column, terms = match
    return db.execute(
        "SELECT canonicalId, volumeId, indexSHA256, shardRow FROM lexical "
        f"JOIN passages ON passages.ordinal = lexical.docid WHERE {column} MATCH ? ORDER BY ordinal LIMIT ?",
        (terms, max(1, min(limit, MAX_RESULTS))),
    ).fetchall()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("output", type=Path, help="new directory outside all Git worktrees")
    args = parser.parse_args()
    try:
        receipt = build(args.manifest, args.output)
    except (KeyError, OSError, ValueError, sqlite3.Error) as error:
        parser.exit(1, f"{error}\n")
    print(encode(receipt).decode())


if __name__ == "__main__":
    main()
