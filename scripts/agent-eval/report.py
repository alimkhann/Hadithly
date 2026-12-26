import argparse
import json
from collections import Counter
from pathlib import Path

STATES = ("clean", "recovered", "miss", "invalid")


def load(folder):
    manifest = json.loads((folder / "manifest.json").read_text())
    rows = {}
    for key in manifest["cases"]:
        counts = Counter()
        for index in range(manifest["repeat"]):
            path = folder / f"{key}-{index}.json"
            if not path.exists():
                counts["invalid"] += 1
                continue
            result = json.loads(path.read_text())
            if result["status"] not in STATES:
                raise ValueError(f"Unknown status in {path}")
            counts[result["status"]] += 1
            counts["reproduced"] += int(result["status"] != "invalid" and result.get("reproduced", False))
            counts["calls"] += len(result.get("calls", []))
        rows[key] = counts
    return manifest, rows


def workload(manifest):
    return (
        manifest.get("harness"),
        manifest["cases"],
        manifest["repeat"],
        manifest["version"],
        manifest["profile"]["model"],
        manifest["profile"]["effort"],
    )


def report(folders):
    records = [load(folder) for folder in folders]
    manifest = records[0][0]
    if any(not m.get("harness") for m, _ in records):
        raise SystemExit("Legacy artifacts lack harness digests. Do not compare them with this report.")
    if any(workload(m) != workload(manifest) for m, _ in records):
        raise ValueError("Compare the same cases, repeats, Codex version, model and effort")
    print("Case | " + " | ".join(folder.name for folder in folders))
    print("---|" + "|".join("---" for _ in folders))
    invalid = False
    for group in (False, True):
        keys = [k for k, c in manifest["cases"].items() if c.get("holdout", False) == group]
        if not keys:
            continue
        for key in keys:
            print(
                key,
                *["/".join(str(r[key][s]) for s in (*STATES, "reproduced")) for _, r in records],
                sep=" | ",
            )
        totals = []
        for _, rows in records:
            counts = sum((rows[k] for k in keys), Counter())
            n = len(keys) * manifest["repeat"]
            invalid |= bool(counts["invalid"])
            totals.append(
                f"{counts['clean']}/{n} clean, {counts['clean'] + counts['recovered']}/{n} solved, "
                f"{counts['calls']} calls, {counts['invalid']} invalid, {counts['reproduced']} matched"
            )
        print("Held out" if group else "Development", *totals, sep=" | ")
    if invalid:
        raise SystemExit("Incomplete results. Resolve invalid runs before comparing.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(
        description="Counts are clean/recovered/miss/invalid/matched diagnostic."
    )
    parser.add_argument("folders", nargs="+", type=Path)
    report(parser.parse_args().folders)
