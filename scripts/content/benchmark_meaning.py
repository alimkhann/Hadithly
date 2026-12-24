import argparse
import csv
import json
import sqlite3
from collections import defaultdict
from contextlib import closing
from hashlib import sha256
from pathlib import Path
from statistics import median
from tempfile import TemporaryDirectory
from time import perf_counter
from urllib.request import Request, urlopen

from benchmark_held_out import ROOT, indexes, lexical
from ingest_layered import require

MANIFEST = "0e74c1d617a6ebeeb5b03dc33346b5ccdca620e33417cb8f64198a685cc37ef7"
HOLDOUT = "ade70952a041fad8ccf34dd02286114986813d4df3e7547be1a878e2cd80346f"


def replay(port, rows, db):
    ids = {row["sourceRecordId"]: row["canonicalId"] for _, row in rows}
    require(list(ids) == [str(i) for i in range(1, 43)], "Unexpected Nawawi numbering")
    topics = json.loads((ROOT / "testdata/search-topics.json").read_text())
    aliases = {alias: phrase for phrase, words in topics.items() for alias in words}
    for number, target in ids.items():
        require(lexical(db, None, number, aliases) == [target], "Reference miss")
    require(not lexical(db, None, "43", aliases), "Unknown reference matched")
    cases = (ROOT / "testdata/nawawi-blind-v3.tsv").read_bytes()
    require(sha256(cases).hexdigest() == HOLDOUT, "Holdout changed")
    scores = defaultdict(list)
    for case in csv.DictReader(cases.decode().splitlines(), delimiter="\t"):
        locale, text = case["locale"], case["query"]
        target = ids.get(case["target"])
        baseline = target in lexical(db, None, text, aliases)
        body = json.dumps({"manifestSHA256": MANIFEST, "locale": locale, "query": text}).encode()
        request = Request(f"http://127.0.0.1:{port}/content/meaning", data=body,
                          headers={"Content-Type": "application/json"})
        start = perf_counter()
        with urlopen(request, timeout=6) as response:
            require("no-store" in response.headers["Cache-Control"], "Unexpected caching")
            hit = json.load(response)
        elapsed = round(1000 * (perf_counter() - start))
        if hit:
            require(hit["manifestSHA256"] == MANIFEST and ids[str(hit["number"])] == hit["canonicalId"],
                    "Wrong edition or canonical ID")
        scores[locale].append((target is not None, baseline, bool(hit), bool(hit and hit["canonicalId"] == target), elapsed))
    for locale, rows in scores.items():
        positive, base, shown, correct, times = zip(*rows)
        recall = sum(correct) / sum(positive)
        precision = sum(correct) / max(1, sum(shown))
        coverage = sum(shown) / len(rows)
        gain = recall - sum(base) / sum(positive)
        eligible = recall >= .60 and precision >= .80 and coverage >= .50 and gain >= .15
        print(locale, dict(recall=recall, precision=precision, coverage=coverage, gain=gain,
                           p50_ms=median(times), max_ms=max(times), eligible=eligible))
        require(eligible if locale in ("en", "es", "ru") else not any(shown), f"Unexpected gate for {locale}")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("folder", type=Path)
    parser.add_argument("--site-port", type=int, default=18771)
    args = parser.parse_args()
    with TemporaryDirectory() as directory:
        root = Path(directory)
        passages = indexes(args.folder, root, False)
        with closing(sqlite3.connect(root / "ar/search.sqlite")) as connection:
            replay(args.site_port, passages, connection)
