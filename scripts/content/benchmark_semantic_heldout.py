"""Measure a pinned local retrieval model against disjoint judged passage queries."""

import argparse
import csv
import json
import math
import sqlite3
from collections import defaultdict
from contextlib import closing
from dataclasses import dataclass
from pathlib import Path
from statistics import median
from tempfile import TemporaryDirectory
from time import perf_counter

from benchmark_discovery import ALIASES, ROOT, checked
from ingest import digest, encode
from ingest_fawaz import arabic_projection
from ingest_layered import build_arabic, require
from ingest_layered_search import build, search, search_text, verified_shards

LOCALES = ("ar", "en", "ru", "kk")
SCOPES = {"ara-bukhari": ("book-1", "book-2", "book-3"), "ara-nawawi": (), "ara-qudsi": ()}
E5_MODEL_SHA = "f80102d3f2a1229f387d3c81909990d8945513e347b0eab049f7de3c6f98c193"
E5_TOKENIZER_SHA = "0b44a9d7b51c3c62626640cda0e2c2f70fdacdc25bbbd68038369d14ebdf4c39"
LIMIT = 5


@dataclass(frozen=True)
class Case:
    split: str
    edition: str
    locale: str
    query: str
    targets: frozenset[str]


def read_cases(path):
    by_query, by_target, cases = {}, {}, []
    with path.open(encoding="utf-8", newline="") as stream:
        reader = csv.DictReader(stream, delimiter="\t")
        require(reader.fieldnames == ["split", "edition", "targets", *LOCALES], "Unexpected fixture columns")
        for row in reader:
            split, edition = row["split"], row["edition"]
            require(split in {"calibration", "test"} and edition in SCOPES, "Unexpected fixture scope")
            targets = frozenset() if row["targets"] == "-" else frozenset(row["targets"].split(","))
            for target in targets:
                require(target.isascii() and target.isdecimal(), "Invalid source record ID")
                key = edition, target
                require(by_target.setdefault(key, split) == split, "Source record leaked across splits")
            for locale in LOCALES:
                raw = row.get(locale)
                require(isinstance(raw, str), "Missing query")
                query = raw.strip()
                normalized = search_text(query, locale)
                require(bool(normalized) and search_text(query, "ar") not in ALIASES,
                        "Missing query or shipped alias")
                key = edition, locale, normalized
                require(key not in by_query, "Duplicate query in edition and locale")
                by_query[key] = split
                cases.append(Case(split, edition, locale, query, targets))
    for locale in LOCALES:
        for split in ("calibration", "test"):
            scoped = [case.targets for case in cases if case.locale == locale and case.split == split]
            require(any(scoped) and any(not t for t in scoped), "Missing positive or abstention cases")
    return cases


def corpus(edition, inputs, output):
    output.mkdir()
    pins = json.loads((ROOT / "docs/evidence/HAD-41/coverage.json").read_bytes())["source_artifacts"]
    pin = next(item for item in pins if item["file"] == f"{edition}.min.json")
    path = inputs / "editions" / pin["file"]
    source = arabic_projection(edition, pin["url"].split("/")[-3], path, json.loads(checked(path, pin["sha256"])))
    scope = SCOPES[edition]
    volume = source["volumes"][0]
    if scope:
        volume["passages"] = [row for row in volume["passages"] if row["bookId"] in scope]
        volume["outline"] = [item for item in volume["outline"] if item["kind"] == "volume" or item["id"] in scope]
    manifest = build_arabic(source, output / "base", collection_id=f"fawaz-{edition}",
                            collection_name=edition, min_app_version="0.1.0")
    manifest_path = output / "base" / (digest(encode(manifest)) + ".json")
    start = perf_counter()
    receipt = build(manifest_path, output / "fts")
    rows = [item for _shard, pack in verified_shards(manifest_path.parent, manifest) for item in pack]
    raw_to_canonical = {row["sourceRecordId"]: row["canonicalId"] for row in volume["passages"]}
    reverse = {canonical: raw for raw, canonical in raw_to_canonical.items()}
    return rows, reverse, {"snapshot_sha256": pin["sha256"], "passages": len(rows),
                           "books": scope or "all", "fts_bytes": receipt["byteSize"],
                           "fts_build_ms": round((perf_counter() - start) * 1000, 3)}


def encoder(folder):
    import numpy as np
    import onnxruntime as ort
    from tokenizers import Tokenizer

    model = checked(folder / "model_quantized.onnx", E5_MODEL_SHA)
    tokenizer = Tokenizer.from_str(checked(folder / "tokenizer.json", E5_TOKENIZER_SHA).decode())
    tokenizer.enable_truncation(max_length=256)
    tokenizer.enable_padding(pad_id=1, pad_token="<pad>")
    options = ort.SessionOptions()
    options.intra_op_num_threads = 2
    options.inter_op_num_threads = 1
    session = ort.InferenceSession(model, options, providers=["CPUExecutionProvider"])

    def embed(texts, prefix):
        encoded = tokenizer.encode_batch([f"{prefix}: {text}" for text in texts])
        ids = np.array([v.ids for v in encoded], dtype=np.int64)
        mask = np.array([v.attention_mask for v in encoded], dtype=np.int64)
        inputs = {"input_ids": ids, "attention_mask": mask, "token_type_ids": np.zeros_like(ids)}
        states = session.run(["last_hidden_state"], {i.name: inputs[i.name] for i in session.get_inputs()})[0]
        values = (states * mask[..., None]).sum(axis=1) / mask.sum(axis=1, keepdims=True)
        norms = np.linalg.norm(values, axis=1, keepdims=True)
        require(np.all(np.isfinite(values)) and np.all(norms > 0), "Invalid embedding")
        return (values / norms).astype(np.float32)

    return embed


def percentile95(values):
    return round(sorted(values)[math.ceil(len(values) * .95) - 1], 3)


def metrics(cases_and_hits):
    positives = [(case.targets, hits) for case, hits in cases_and_hits if case.targets]
    negatives = [hits for case, hits in cases_and_hits if not case.targets]
    first = sum(bool(hits) and hits[0] in targets for targets, hits in positives)
    recall = sum(len(set(hits) & targets) / len(targets) for targets, hits in positives) / len(positives)
    ranks = [next((i for i, hit in enumerate(hits, 1) if hit in targets), 0) for targets, hits in positives]
    return {"positives": len(positives), "negatives": len(negatives), "correct_at_1": first,
            "any_hit_at_5": sum(map(bool, ranks)), "recall_at_5": round(recall, 4),
            "mrr_at_5": round(sum(1 / rank for rank in ranks if rank) / len(ranks), 4),
            "negative_false_hits": sum(map(bool, negatives)),
            "positive_abstained": sum(not hits for _, hits in positives)}


def accepted(ranked, threshold):
    return [item for item, score in ranked if score >= threshold]


def calibrate(calibration):
    thresholds = {math.nextafter(score, math.inf) for ranked, _ in calibration.values() for _, score in ranked}
    thresholds.add(-1.0)
    best = None
    for threshold in sorted(thresholds):
        report = metrics([
            (case, baseline or accepted(ranked, threshold))
            for case, (ranked, baseline) in calibration.items()
        ])
        key = (-report["negative_false_hits"], report["correct_at_1"],
               report["recall_at_5"], report["mrr_at_5"], threshold)
        if best is None or key > best[0]:
            best = key, threshold, report
    return best[1:]


def timed(action):
    start = perf_counter()
    result = action()
    return result, (perf_counter() - start) * 1000


def passage_windows(text, words):
    if not words:
        return [text]
    tokens = text.split()
    stride = words * 3 // 4
    return [" ".join(tokens[start:start + words])
            for start in range(0, max(1, len(tokens) - words + stride), stride)]


def examine(inputs, output, cases, lexical_only, repeats, passage_words=0):
    reports, results, timings = {}, {}, defaultdict(list)
    if not lexical_only:
        import numpy as np

        folder = inputs / "e5"
        embed, load_ms = timed(lambda: encoder(folder))
        _, first_ms = timed(lambda: embed([cases[0].query], "query"))
        reports["model"] = {"onnx_sha256": E5_MODEL_SHA, "tokenizer_sha256": E5_TOKENIZER_SHA,
                            "bytes": sum((folder / f).stat().st_size for f in ("model_quantized.onnx", "tokenizer.json")),
                            "cold_load_ms": round(load_ms, 3), "first_encode_ms": round(first_ms, 3),
                            "max_tokens": 256, "threads": 2, "passage_window_words": passage_words}
    for edition in SCOPES:
        rows, reverse, info = corpus(edition, inputs, output / edition)
        reports[edition] = info
        browser = output / edition / "fts/search.sqlite"
        if not lexical_only:
            chunks = [passage_windows(row["text"], passage_words) for row in rows]
            windows = [window for group in chunks for window in group]
            starts = np.cumsum([0] + [len(group) for group in chunks[:-1]])
            vectors, build_ms = timed(lambda: np.concatenate([embed(windows[i:i + 8], "passage")
                                                                for i in range(0, len(windows), 8)]))
            info.update(vector_bytes=vectors.nbytes, vector_build_ms=round(build_ms, 3), windows=len(windows))
        with closing(sqlite3.connect(browser)) as db:
            def lexical(query):
                return [reverse[row[0]] for row in search(db, query, "ar", LIMIT)]

            def topics(query, base):
                phrase = ALIASES.get(search_text(query.strip(), "ar"))
                return base or (lexical(phrase) if phrase else [])

            scoped = [c for c in cases if c.edition == edition]
            in_scope = set(reverse.values())
            require(all(case.targets <= in_scope for case in scoped), "Judgment points outside the verified scope")
            # Exact IDs are a control and must never reach fuzzy/vector retrieval.
            controls = sorted(set().union(*(c.targets for c in scoped)), key=int)
            number_query = (
                "SELECT canonicalId FROM aliases JOIN passages USING(ordinal) "
                "WHERE scheme='fawaz' AND label=? ORDER BY ordinal LIMIT ?"
            )
            require(all([reverse[hit[0]] for hit in db.execute(number_query, (key, LIMIT))] == [key]
                        for key in controls), "Exact number control failed")
            info["exact_number_controls"] = len(controls)
            for repeat in range(repeats + 1):
                for case in scoped:
                    base, fts_ms = timed(lambda: lexical(case.query))
                    fallback, fallback_ms = timed(lambda: topics(case.query, base))
                    ranked = []
                    if not lexical_only:
                        def dense():
                            q = embed([case.query], "query")[0]
                            scores = np.maximum.reduceat(vectors @ q, starts)
                            indexes = np.argsort(-scores, kind="stable")[:LIMIT]
                            return [(reverse[rows[i]["canonicalId"]], float(scores[i])) for i in indexes]
                        ranked, dense_ms = timed(dense)
                        if repeat:
                            timings["dense"].append(dense_ms)
                            timings["hybrid"].append(fts_ms + fallback_ms + (0 if fallback else dense_ms))
                    if repeat:
                        timings["fts4"].append(fts_ms)
                        timings["topics"].append(fts_ms + fallback_ms)
                    else:
                        results[case] = base, fallback, ranked
        reports[edition] = info
    test = [case for case in results if case.split == "test"]
    methods = {"fts4": lambda r: r[0], "topics": lambda r: r[1]}
    if not lexical_only:
        threshold, calibration_report = calibrate({
            case: (ranked, fallback) for case, (_, fallback, ranked) in results.items()
            if case.split == "calibration"
        })
        reports["calibration"] = {"threshold": threshold, "hybrid": calibration_report}
        methods.update(dense=lambda r: accepted(r[2], -1), hybrid=lambda r: r[1] or accepted(r[2], -1),
                       calibrated_hybrid=lambda r: r[1] or accepted(r[2], threshold))
        timings["calibrated_hybrid"] = timings["hybrid"]
    reports["test"] = {
        method: {
            **{locale: metrics([(case, rank(results[case])) for case in test
                               if locale == "all" or case.locale == locale]) for locale in ("all", *LOCALES)},
            "warm_p50_ms": round(median(timings[method]), 3), "warm_p95_ms": percentile95(timings[method]),
        } for method, rank in methods.items()
    }
    return reports


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("inputs", type=Path)
    parser.add_argument("--cases", type=Path, default=ROOT / "testdata/search-semantic-cases.tsv")
    parser.add_argument("--lexical-only", action="store_true")
    parser.add_argument("--repeats", type=int, choices=range(1, 6), default=3)
    parser.add_argument("--passage-words", type=int, choices=(0, 64, 96), default=0,
                        help="Optional overlapping passage windows; rank once per exact passage")
    args = parser.parse_args()
    with TemporaryDirectory() as temp:
        result = examine(args.inputs, Path(temp), read_cases(args.cases), args.lexical_only,
                         args.repeats, args.passage_words)
    print(json.dumps({"case_sha256": digest(args.cases.read_bytes()), **result}, indent=2, sort_keys=True))


if __name__ == "__main__":
    main()
