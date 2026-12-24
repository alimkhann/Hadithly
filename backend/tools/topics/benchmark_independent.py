import argparse
import hashlib
import json
import sys
import time
from pathlib import Path

import classify as c

FIXTURE_SHA256 = "b36fb785acbb67e0f8e0300deac412b3a770014f67a85fae4845fb8f45526d61"


def question_hash():
    return hashlib.sha256(json.dumps([c.QUESTIONS, c.SUBJECTS]).encode()).hexdigest()


def validate_receipt(receipt, allow_historical_unbound=False):
    if receipt["model"] != c.LOCAL or receipt["fixtureSHA256"] != FIXTURE_SHA256:
        raise ValueError("Receipt is not for this local challenge")
    profile = {"questionsSHA256": question_hash(), "threshold": c.THRESHOLD}
    present = profile.keys() & receipt.keys()
    if not present and allow_historical_unbound:
        return False
    if present != profile.keys() or any(
        receipt[key] != expected for key, expected in profile.items()
    ):
        raise ValueError("Receipt questions or threshold are absent or changed")
    return True


def score(rows, results):
    if len(rows) != len(results):
        raise ValueError("Incomplete challenge")
    truth = {(i, topic) for i, row in enumerate(rows) for topic in row["topics"]}
    arms = {key: set() for key in ("keywords", "modelOnly", "display")}
    for i, (row, result) in enumerate(zip(rows, results, strict=True)):
        if result["i"] != i:
            raise ValueError("Changed challenge order")
        scores = c.validated_scores(result["scores"])
        for key, picked in (
            ("keywords", c.shown(row["title"], dict.fromkeys(c.QUESTIONS, 1))),
            (
                "modelOnly",
                [topic for topic, value in scores.items() if value >= c.THRESHOLD],
            ),
            ("display", c.shown(row["title"], scores)),
        ):
            arms[key].update((i, topic) for topic in picked)
    metrics = {}
    for key, shown in arms.items():
        false = shown - truth
        correct = len(shown & truth)
        metrics[key] = {
            "shown": len(shown),
            "correct": correct,
            "reference": len(truth),
            "precision": correct / len(shown) if shown else None,
            "recall": correct / len(truth),
            "falsePositiveRows": sorted(false),
            "hardNegativeHits": sum(not rows[i]["topics"] for i, _ in false),
            "coveredRows": len({i for i, _ in shown}),
        }
    return metrics


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("receipt", type=Path)
    parser.add_argument("--run-local", action="store_true")
    parser.add_argument("--allow-historical-unbound", action="store_true")
    args = parser.parse_args()
    if args.run_local and args.allow_historical_unbound:
        parser.error("Historical unbound is replay-only")
    fixture = Path(__file__).with_name("independent_titles.json").read_bytes()
    if hashlib.sha256(fixture).hexdigest() != FIXTURE_SHA256:
        parser.error("Changed synthetic challenge")
    rows = json.loads(fixture)
    if args.run_local:
        if args.receipt.exists():
            parser.error("Choose a fresh receipt")
        start = time.monotonic()
        results = []
        for i, row in enumerate(rows):
            reply = c.decide(
                {"state": row["title"], "model": c.LOCAL, "questions": c.QUESTIONS}
            )
            results.append({"i": i, "scores": c.scores_from(reply, c.LOCAL)})
        receipt = {
            "model": c.LOCAL,
            "fixtureSHA256": FIXTURE_SHA256,
            "questionsSHA256": question_hash(),
            "threshold": c.THRESHOLD,
            "seconds": round(time.monotonic() - start, 3),
            "results": results,
        }
        with args.receipt.open("x") as output:
            json.dump(receipt, output, indent=2)
    else:
        receipt = json.loads(args.receipt.read_bytes())
    try:
        bound = validate_receipt(receipt, args.allow_historical_unbound)
    except ValueError as error:
        parser.error(str(error))
    if not bound:
        print(
            "Historical unbound replay: questions and threshold not recorded",
            file=sys.stderr,
        )
    print(json.dumps(score(rows, receipt["results"]), indent=2))


if __name__ == "__main__":
    main()
