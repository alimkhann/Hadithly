"""Offline HAD-70 experiment against the pinned private Nawawi QA edition."""

import argparse
import json
import sqlite3
from contextlib import closing
from pathlib import Path
from statistics import median
from tempfile import TemporaryDirectory
from time import perf_counter

from ingest import digest, encode
from ingest_fawaz import arabic_projection
from ingest_layered import build_arabic, require
from ingest_layered_search import build, search

CASES = [
    ("reference", "1", 1), ("reference", "32", 32),
    ("ar", "الأَعْمَالُ بِالنِّيَّاتِ", 1), ("ar", "لا تغضب", 16),
    ("ar", "الدين النصيحة", 7), ("ar", "النوايا", 1),
    ("ar", "ضبط الغضب", 16), ("ar", "إكرام الجار", 15),
    ("latin", "niyyah", 1), ("latin", "la taghdab", 16),
    ("latin", "la darar wa la dirar", 32),
    ("en", "intentions", 1), ("en", "five pillars of islam", 3),
    ("en", "control your anger", 16), ("en", "speak good or remain silent", 15),
    ("en", "want for others what you want for yourself", 13),
    ("en", "purity is half of faith", 23), ("en", "a stranger in this world", 40),
    ("ru", "намерение", 1), ("ru", "не гневайся", 16),
    ("ru", "пять столпов ислама", 3), ("ru", "как относиться к соседям", 15),
    ("kk", "ниет", 1), ("kk", "ашуланба", 16), ("kk", "тазалық иманның жартысы", 23),
    ("ambiguous", "bank", None), ("ambiguous", "мир", None),
    ("negative", "anger management software", None), ("negative", "no intention", None),
    ("negative", "расписание поездов", None), ("negative", "سعر الذهب اليوم", None),
    ("negative", "99999", None),
]

TOPICS = {
    "الأعمال بالنيات": ("النوايا", "niyyah", "intention", "intentions", "намерение", "намерения"),
    "لا تغضب": ("ضبط الغضب", "la taghdab", "control your anger", "do not get angry", "не гневайся"),
    "لا ضرر ولا ضرار": ("la darar wa la dirar", "do no harm"),
    "بني الإسلام على خمس": ("five pillars of islam", "пять столпов ислама"),
    "فليقل خيرا أو ليصمت": ("speak good or remain silent", "говори благое или молчи"),
    "فليكرم جاره": ("إكرام الجار", "honor your neighbor"),
}
ALIASES = {alias: phrase for phrase, aliases in TOPICS.items() for alias in aliases}


def checked(path, expected):
    data = path.read_bytes()
    require(digest(data) == expected, f"Unexpected revision of {path.name}")
    return data


def corpus(folder, root):
    audit = Path(__file__).resolve().parents[2] / "docs/evidence/HAD-41/coverage.json"
    pins = json.loads(audit.read_bytes())["source_artifacts"]
    pin = next(item for item in pins if item["file"] == "ara-nawawi.min.json")
    path = folder / "editions" / pin["file"]
    data = json.loads(checked(path, pin["sha256"]))
    source = arabic_projection("ara-nawawi", pin["url"].split("/")[-3], path, data)
    manifest = build_arabic(source, root / "base", collection_id="fawaz-ara-nawawi",
                            collection_name="Nawawi", min_app_version="0.1.0")
    rows = source["volumes"][0]["passages"]
    require(len(rows) == 42, "Incomplete QA edition")
    start = perf_counter()
    receipt = build(root / "base" / (digest(encode(manifest)) + ".json"), root / "fts")
    print("FTS4", receipt["manifestSHA256"], receipt["byteSize"], "bytes", perf_counter() - start, "seconds")
    return rows


def encoder(folder):
    import numpy as np
    import onnxruntime as ort
    from tokenizers import Tokenizer

    model = checked(folder / "model_quantized.onnx", "66fc00f5f29afcaff34092e1bdd20008ca3918265a82fb9695a551e510cc4ebc")
    tokenizer = Tokenizer.from_str(checked(folder / "tokenizer.json",
        "b60b6b43406a48bf3638526314f3d232d97058bc93472ff2de930d43686fa441").decode())
    tokenizer.enable_truncation(max_length=128)
    options = ort.SessionOptions()
    options.intra_op_num_threads = 1
    session = ort.InferenceSession(model, options, providers=["CPUExecutionProvider"])

    def embed(text):
        ids = np.array([tokenizer.encode(text).ids], dtype=np.int64)
        inputs = {"input_ids": ids, "attention_mask": np.ones_like(ids), "token_type_ids": np.zeros_like(ids)}
        vector = session.run(None, {i.name: inputs[i.name] for i in session.get_inputs()})[0][0].mean(axis=0)
        return vector / np.linalg.norm(vector)

    return embed


def measure(name, retrieve, ids):
    elapsed, ranks, false_hits = [], [], 0
    for repeat in range(4):
        for group, query, number in CASES:
            start = perf_counter()
            hits = retrieve(query)[:5]
            ms = (perf_counter() - start) * 1000
            if repeat:
                elapsed.append(ms)
                continue
            require(all(hit in ids.values() for hit in hits), "Unknown passage")
            if number is None:
                false_hits += bool(hits)
                continue
            target = ids[str(number)]
            rank = hits.index(target) + 1 if target in hits else 0
            if group == "reference":
                require(rank == 1, "Reference displaced")
            ranks.append(rank)
    print(name, "ranks", ranks, "R1", ranks.count(1) / len(ranks), "R5", sum(map(bool, ranks)) / len(ranks),
          "MRR5", sum(1 / rank for rank in ranks if rank) / len(ranks),
          "false positives", false_hits, "warm p50 ms", median(elapsed), "p95", sorted(elapsed)[int(.95 * len(elapsed))])


def run(folder, root, lexical_only):
    rows = corpus(folder, root)
    ids = {row["sourceRecordId"]: row["canonicalId"] for row in rows}
    with closing(sqlite3.connect(root / "fts/search.sqlite")) as db:
        def lexical(query):
            if query.isdecimal():
                return [row[0] for row in db.execute(
                    "SELECT canonicalId FROM aliases JOIN passages USING(ordinal) "
                    "WHERE scheme='fawaz' AND label=? ORDER BY ordinal LIMIT 5", (query,)
                )]
            return [row[0] for row in search(db, query, "ar", 5)]

        start = perf_counter()
        lexical("لا تغضب")
        print("FTS4 first query ms", (perf_counter() - start) * 1000)
        measure("FTS4", lexical, ids)
        measure("topics", lambda q: lexical(q) or (lexical(ALIASES[q]) if q in ALIASES else []), ids)
        if lexical_only:
            return
        start = perf_counter()
        embed = encoder(folder)
        embed("لا تغضب")
        print("cold load and first query seconds", perf_counter() - start)
        start = perf_counter()
        vectors = {row["canonicalId"]: embed(row["text"]) for row in rows}
        print("vectors", sum(v.nbytes for v in vectors.values()), "bytes", perf_counter() - start, "seconds")

        def dense(query, threshold=-1):
            if query.isdecimal():
                return lexical(query)
            vector = embed(query)
            scores = {key: float(value @ vector) for key, value in vectors.items()}
            return [key for key in sorted(scores, key=scores.get, reverse=True) if scores[key] >= threshold]

        measure("MiniLM", dense, ids)
        measure("hybrid", lambda q: lexical(q) or dense(q), ids)
        measure("hybrid cosine >= 0.5", lambda q: lexical(q) or dense(q, 0.5), ids)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("--lexical-only", action="store_true")
    args = parser.parse_args()
    with TemporaryDirectory() as temp:
        run(args.folder, Path(temp), args.lexical_only)
