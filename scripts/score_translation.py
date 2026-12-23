import argparse
import json
from collections import Counter
from hashlib import sha256
from math import ceil
from pathlib import Path
from statistics import median


def costs(rows):
    latency = sorted(r["durationMs"] for r in rows)
    return dict(n=len(rows), p50=median(latency), p95=latency[ceil(len(rows) * .95) - 1],
                **{k: sum(r["usage"][k] for r in rows)
                   for k in ("inputTokens", "outputTokens", "thinkingTokens")},
                microUsd=sum(r["microUsd"] for r in rows))


def score(path):
    data = (path / "freeze.json").read_bytes()
    if sha256(data).hexdigest() != "7d081eaab0f328b268a5929ae8bcd397e9679520c63949e3e53e3efa772ec014":
        raise ValueError("Wrong freeze")
    instructions = json.loads((Path(__file__).parents[1] / "backend/tools/translation-review-prompt.json").read_bytes())
    rows = [[], []]
    reviews = []
    for locale in ("ru", "kk", "es-419"):
        for kind in ("hadith", "explanation"):
            counts = [Counter(), Counter()]
            for key, group in json.loads(data)["groups"].items():
                if group["split"] != "holdout":
                    continue
                name = f"{key}.{locale}.{kind}"
                receipt = json.loads((path / "review" / f"{name}.json").read_bytes())
                if sorted(receipt["arms"]) != [0, 1] or receipt["model"] != "gemini-3.1-flash-lite":
                    raise ValueError(name)
                pair = [json.loads((path / "holdout" / f"{name}.{arm}.json").read_bytes()) for arm in receipt["arms"]]
                a, b = (json.loads(row["raw"])["translation"] for row in pair)
                packet = dict(locale=locale, kind=kind, arabic=group[kind], A=a, B=b)
                contents = "\n".join([*instructions, json.dumps(packet, ensure_ascii=False, separators=(",", ":"))])
                if sha256(contents.encode()).hexdigest() != receipt["digest"]:
                    raise ValueError(f"Review input changed for {name}")
                usage = receipt["metadata"]
                tokens = dict(inputTokens=usage["promptTokenCount"], outputTokens=usage["candidatesTokenCount"],
                              thinkingTokens=usage.get("thoughtsTokenCount", 0))
                reviews.append(dict(durationMs=receipt["durationMs"], usage=tokens,
                                    microUsd=ceil(tokens["inputTokens"] * .25 + 1.5 *
                                                  (tokens["outputTokens"] + tokens["thinkingTokens"]))))
                for label, arm, row in zip("AB", receipt["arms"], pair, strict=True):
                    if (row["id"], row["locale"], row["kind"], row["arm"]) != (key, locale, kind, arm):
                        raise ValueError(name)
                    rows[arm].append(row)
                    counts[arm]["held"] += row["state"] != "candidate"
                    if receipt["finish"] != "STOP":
                        counts[arm]["pending"] += 1
                        continue
                    verdict = json.loads(receipt["raw"])[label]
                    severity = verdict["severity"]
                    source, target = verdict["source"], verdict["target"]
                    if severity != "none" and (not (source or target) or not verdict["reason"] or
                                               source not in group[kind] or target not in json.loads(row["raw"])["translation"]):
                        counts[arm]["pending"] += 1
                    elif severity in ("critical", "major", "minor", "none"):
                        counts[arm][severity] += 1
                        if severity in ("critical", "major") and row["state"] == "candidate":
                            counts[arm]["passed_with_error"] += 1
                    else:
                        raise ValueError(name)
            print(locale, kind, *[[c[k] for k in ("critical", "major", "minor", "none", "pending", "held", "passed_with_error")] for c in counts])
    for arm in rows:
        print(set(row["modelVersion"] for row in arm), costs(arm))
    print("review", costs(reviews))


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("directory", type=Path)
    score(parser.parse_args().directory)
