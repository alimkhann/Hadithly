import hashlib
import json
import sys
from pathlib import Path

GOLD_SHA256 = "e6cec0c133bdd75f53508c2aeab01830143177cb168594a5b71336bab6cf60e8"
IDS = {str(i) for i in range(1, 43)}
TOPICS = {
    "intention",
    "prayer",
    "fasting",
    "charity",
    "anger",
    "neighbors",
    "pilgrimage",
    "forgiveness",
    "knowledge",
}


def unique_rows(items):
    result = dict(items)
    if len(result) != len(items):
        raise ValueError("Duplicate key")
    return result


def pairs(rows):
    if not isinstance(rows, dict) or rows.keys() != IDS:
        raise ValueError(
            "Expected exactly records 1 through 42, with [] for abstentions"
        )
    for number, topics in rows.items():
        if not isinstance(topics, list) or not all(
            isinstance(t, str) and t in TOPICS for t in topics
        ):
            raise ValueError(f"Invalid topics for record {number}")
        if len(set(topics)) != len(topics):
            raise ValueError(f"Duplicate topic for record {number}")
    return {(int(number), topic) for number, topics in rows.items() for topic in topics}


def evaluate(rows, gold=None):
    if gold is None:
        reference = (Path(__file__).parent / ".private" / "gold.json").read_bytes()
        if hashlib.sha256(reference).hexdigest() != GOLD_SHA256:
            raise ValueError("Reference changed")
        gold = json.loads(reference, object_pairs_hook=unique_rows)
    expected = pairs(gold["labels"])
    hard = set(map(tuple, gold["negatives"]))
    if hard & expected or len(hard) != len(gold["negatives"]):
        raise ValueError("Invalid hard negatives")
    shown = pairs(rows)
    covered = sum(bool(topics) for topics in rows.values())
    correct = len(shown & expected)
    false = shown - expected
    precision = correct / len(shown) if shown else None
    return {
        "records": len(rows),
        "decisions": len(rows) * len(TOPICS),
        "covered": covered,
        "coverage": covered / len(rows),
        "displayed": len(shown),
        "correct": correct,
        "reference_positives": len(expected),
        "precision": precision,
        "recall": correct / len(expected),
        "hard_negatives": len(hard),
        "hard_negative_errors": sorted(shown & hard),
        "severe_errors": len(false),
        "false_positives": sorted(false),
        "false_negatives": sorted(expected - shown),
        "passed": covered > 0 and precision >= 0.95 and not false,
    }


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("Usage: python3 evaluate.py predictions.json")
    predictions = json.loads(
        Path(sys.argv[1]).read_bytes(), object_pairs_hook=unique_rows
    )
    result = evaluate(predictions)
    print(json.dumps(result, indent=2))
    sys.exit(0 if result["passed"] else 1)
