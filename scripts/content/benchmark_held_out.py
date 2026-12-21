"""Score one pinned CPU retrieval model per Linux process against the Nawawi v1 holdout."""

import argparse
import csv
import json
import resource
import sqlite3
from contextlib import closing, nullcontext
from math import ceil
from pathlib import Path
from statistics import median
from tempfile import TemporaryDirectory
from time import perf_counter, process_time
from typing import NamedTuple

from benchmark_discovery import ROOT, checked
from ingest import digest, encode
from ingest_fawaz import arabic_projection, identities, layer_descriptor
from ingest_layered import (
    arabic_content_digest,
    build_arabic,
    build_translation,
    require,
)
from ingest_layered_search import build, search, search_text

E5 = "multilingual-e5-small"
LABSE = "LaBSE"
PINS = {
    E5: {
        "model_quantized.onnx": "f80102d3f2a1229f387d3c81909990d8945513e347b0eab049f7de3c6f98c193",
        "tokenizer.json": "0b44a9d7b51c3c62626640cda0e2c2f70fdacdc25bbbd68038369d14ebdf4c39",
    },
    LABSE: {
        "model_quantized.onnx": "2d209704455c8e5718dbef9c46ca22c823eb35256b74b4122d90845310c7ef82",
        "tokenizer.json": "09216b42d2697b7b4a26ac05ff09ba8bf52dc19b896c5ceee8bbff9f39055322",
        "model.safetensors": "f866c945fa2147ce4940c8ead0b4b20af4217e0f4664bd35f41c2a0967c4fe77",
    },
}
ARABIC = "ee8f80e1d8f880833762c1808c3163687d3bac4cc84ffc2b024f5294e0af2304"
ENGLISH = "b5b1630e7c13727cdb7dca5b948b58964f0bbc06d4747b1fc739c1dcb63b512d"


def edition(folder, code):
    pins = json.loads((ROOT / "docs/evidence/HAD-41/coverage.json").read_bytes())["source_artifacts"]
    pin = next(item for item in pins if item["file"] == f"{code}.min.json")
    path = folder / "editions" / pin["file"]
    return code, pin["url"].split("/")[-3], path, json.loads(checked(path, pin["sha256"]))


def indexes(folder, root, paired):
    source = arabic_projection(*edition(folder, "ara-nawawi"))
    manifest = build_arabic(source, root / "base", collection_id="fawaz-ara-nawawi",
                            collection_name="Forty Hadith of an-Nawawi", min_app_version="0.1.0")
    require(digest(encode(manifest)) == ARABIC, "Rejudge the new Arabic edition")
    base = root / "base" / f"{ARABIC}.json"
    rows = [(ARABIC, row) for row in source["volumes"][0]["passages"]]
    packs = [(base, root / "ar")]
    if paired:
        code, revision, path, data = edition(folder, "eng-nawawi")
        translations = [
            {**identities(code, r), "canonicalId": identities("ara-nawawi", r)["canonicalId"]}
            for r in data["hadiths"]
        ]
        target = {**layer_descriptor(code, revision, path), "locale": "en",
                  "arabicContentSHA256": arabic_content_digest(manifest), "passages": translations}
        pack = build_translation(target, base, root / "pack")
        require(digest(encode(pack)) == ENGLISH, "English alignment differs from reviewed HAD-78 manifest")
        rows.extend((ENGLISH, row) for row in translations)
        packs.append((root / "pack" / f"{ENGLISH}.json", root / "en"))
    for path, out in packs:
        start = perf_counter()
        receipt = build(path, out)
        print("FTS4", path.stem, receipt["byteSize"], "bytes", 1000 * (perf_counter() - start), "ms")
    return rows


class Case(NamedTuple):
    split: str
    locale: str
    kind: str
    target: str
    query: str


def historical_aliases():
    topics = json.loads(checked(
        ROOT / "testdata/nawawi-retrieval-v1-topics.json",
        "a5ccacf70f8bffac4990a0e5c6feddb98ca01bc5b1c7fae173fe361fd2279e70",
    ))
    return {alias: phrase for phrase, aliases in topics.items() for alias in aliases}


def cases():
    data = checked(ROOT / "testdata/nawawi-retrieval-v1.tsv",
                   "9971baff6a86df6aa9bb9b83be16361b1e9678690059680f549a12db13d10aa5")
    rows = list(csv.reader(data.decode().splitlines(), delimiter="\t"))
    items = [Case(*row) for row in rows[1:]]
    dev = {x.target for x in items if x.split == "dev"}
    test = {x.target for x in items if x.split == "test"}
    require(dev & test == {"0"}, "Development passage leaked")
    require(not (dev | test) & {"1", "3", "15", "16", "32"}, "Topic example leaked")
    return items


def load_encoder(folder, model):
    import numpy as np
    import onnxruntime as ort
    from tokenizers import Tokenizer

    files = {name: checked(folder / model / name, sha) for name, sha in PINS[model].items()}
    tokenizer = Tokenizer.from_str(files["tokenizer.json"].decode())
    tokenizer.enable_truncation(max_length=512)
    options = ort.SessionOptions()
    options.intra_op_num_threads = 1
    session = ort.InferenceSession(files["model_quantized.onnx"], options, providers=["CPUExecutionProvider"])
    if model == LABSE:
        from safetensors.numpy import load

        dense = load(files["model.safetensors"])

    def embed(text, role):
        text = search_text(text, "ar")
        tokens = tokenizer.encode(f"{role}: {text}" if model == E5 else text)
        ids = np.array([tokens.ids], dtype=np.int64)
        inputs = {"input_ids": ids, "attention_mask": np.ones_like(ids), "token_type_ids": np.zeros_like(ids)}
        hidden = session.run(["last_hidden_state"], {i.name: inputs[i.name] for i in session.get_inputs()})[0][0]
        if model == E5:
            vector = hidden.mean(axis=0)
        else:
            vector = np.tanh(dense["linear.weight"] @ hidden[0] + dense["linear.bias"])
        norm = np.linalg.norm(vector)
        require(np.isfinite(norm) and norm > 0, "Invalid embedding")
        return vector / norm

    return embed


def refresh(rows, previous, embed):
    updated = {}
    changed = 0
    for manifest, row in rows:
        require(manifest in {ARABIC, ENGLISH}, "Unreviewed benchmark manifest")
        key = manifest, row["canonicalId"], digest(encode(row["text"]))
        if key in previous:
            updated[key] = previous[key]
        else:
            updated[key] = embed(row["text"], "passage")
            changed += 1
    return updated, changed


def lexical(db, translation, query, topics):
    if query.isdecimal():
        return [row[0] for row in db.execute(
            "SELECT canonicalId FROM aliases JOIN passages USING(ordinal) "
            "WHERE scheme='fawaz' AND label=? ORDER BY ordinal LIMIT 5", (query,)
        )]
    hits = search(translation, query, "en", 5) if translation else []
    hits.extend(search(db, query, "ar", 5))
    if topics and not hits:
        phrase = topics.get(search_text(query.strip(), "ar"))
        if phrase:
            hits = search(db, phrase, "ar", 5)
    return list(dict.fromkeys(row[0] for row in hits))[:5]


def metrics(results):
    positives = [rank for case, rank, _ in results if case.target != "0"]
    answered = sum(bool(hits) for _, _, hits in results)
    correct = positives.count(1)
    return {
        "precision1": correct / answered if answered else None,
        "recall1": correct / len(positives),
        "recall5": sum(map(bool, positives)) / len(positives),
        "mrr5": sum(1 / rank for rank in positives if rank) / len(positives),
        "answered": answered,
        "false_hits": [case.kind for case, _, hits in results if case.target == "0" and hits],
    }


def evaluate(name, items, ids, retrieve):
    results, elapsed = [], []
    cpu = process_time()
    for repeat in range(3):
        for case in items:
            start = perf_counter()
            hits = retrieve(case.query)
            elapsed.append((perf_counter() - start) * 1000)
            require(len(set(hits)) == len(hits) and set(hits).issubset(ids.values()), "Unknown or repeated ID")
            if repeat:
                continue
            target = ids.get(case.target)
            rank = hits.index(target) + 1 if target in hits else 0
            if case.kind == "reference":
                require(hits == ([target] if target else []), "Reference routing changed")
            else:
                results.append((case, rank, hits))
    print(json.dumps({
        "method": name, "cpu_ms": 1000 * (process_time() - cpu),
        "p50_ms": median(elapsed), "p95_ms": sorted(elapsed)[ceil(len(elapsed) * .95) - 1],
        "all": metrics(results),
        "languages": {lang: metrics([row for row in results if row[0].locale == lang])
                      for lang in ("ar", "en", "ru", "kk")},
        "ranks": [rank for _, rank, _ in results],
    }))


def run(folder, root, model, paired):
    items = cases()
    aliases = historical_aliases()
    rows = indexes(folder, root, paired)
    ids = {row["sourceRecordId"]: row["canonicalId"] for manifest, row in rows if manifest == ARABIC}
    require(all(c.target == "0" or c.target in ids for c in items), "Missing relevance target")
    test = [case for case in items if case.split == "test"]
    start = perf_counter()
    with closing(sqlite3.connect(root / "ar/search.sqlite")) as db, (
        closing(sqlite3.connect(root / "en/search.sqlite")) if paired else nullcontext()
    ) as translation:
        lexical(db, translation, items[0].query, {})
        print("first FTS4 ms", 1000 * (perf_counter() - start))
        evaluate("FTS4", test, ids, lambda q: lexical(db, translation, q, {}))
        evaluate("topics", test, ids, lambda q: lexical(db, translation, q, aliases))
        print("lexical peak KiB", resource.getrusage(resource.RUSAGE_SELF).ru_maxrss)
        if model == "lexical":
            return
        start = perf_counter()
        cpu = process_time()
        cold = start
        embed = load_encoder(folder, model)
        print(model, "load ms", 1000 * (perf_counter() - start), "cpu s", process_time() - cpu)
        start = perf_counter()
        cpu = process_time()
        vectors, count = refresh(rows, {}, embed)
        print("build", count, "s", perf_counter() - start, "cpu s", process_time() - cpu,
              "bytes", sum(v.nbytes for v in vectors.values()))
        def ranked(query):
            vector = embed(query, "query")
            scores = {}
            for (_, key, _), value in vectors.items():
                scores[key] = max(scores.get(key, -2), float(value @ vector))
            return sorted(((score, key) for key, score in scores.items()), reverse=True)

        ranked(items[0].query)
        print("cold model + build + first retrieval ms", 1000 * (perf_counter() - cold))
        for size, expected in ((len(rows), 0), (len(rows) - 1, 0), (len(rows), 1)):
            start = perf_counter()
            vectors, count = refresh(rows[:size], vectors, embed)
            require(count == expected and len(vectors) == size, "Unexpected incremental update")
            print("refresh", size, "encoded", count, "ms", 1000 * (perf_counter() - start))

        cutoff = max(ranked(c.query)[0][0] for c in items if c.split == "dev" and c.target == "0")
        print("strict cutoff", cutoff)

        def retrieve(query, hybrid, threshold):
            if hybrid or query.isdecimal():
                hits = lexical(db, translation, query, aliases)
                if hits or query.isdecimal():
                    return hits
            return [key for score, key in ranked(query)[:5] if score > threshold]

        evaluate(model, test, ids, lambda q: retrieve(q, False, -2))
        evaluate(model + " calibrated", test, ids, lambda q: retrieve(q, False, cutoff))
        evaluate(model + " hybrid", test, ids, lambda q: retrieve(q, True, cutoff))
        print("peak KiB", resource.getrusage(resource.RUSAGE_SELF).ru_maxrss)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("folder", type=Path)
    parser.add_argument("model", choices=["lexical", E5, LABSE])
    parser.add_argument("--paired", action="store_true")
    args = parser.parse_args()
    with TemporaryDirectory() as temp:
        run(args.folder, Path(temp), args.model, args.paired)
