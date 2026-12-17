import argparse
import json
from hashlib import sha256
from pathlib import Path
from random import SystemRandom
from secrets import token_hex
from zipfile import ZipFile


def require(condition, label):
    if not condition:
        raise ValueError(label)


def pinned(path, digest):
    data = path.read_bytes()
    require(sha256(data).hexdigest() == digest, path.name)
    return data


def replay(plan_path, results):
    plan = json.loads(
        pinned(
            plan_path,
            "65fc515089e8a74ec731afb68cb579e29f30d2a6e395a1ce807dbb05bee73dbc",
        )
    )
    prompts = {
        r["case"]: r["payload"]["contents"][0]["parts"][0]["text"].splitlines()
        for r in plan["requests"]
    }
    source = json.loads(prompts["h01-control"][-2])["arabicText"]
    require(
        source == json.loads(prompts["h01-scope"][-2])["arabicText"], "changed witness"
    )
    require(
        "ومن وقع في الشبهات كراعي يرعى حول الحمى يوشك أن يواقعه" in source,
        "risk by analogy",
    )
    receipts = pinned(
        results / "receipts.jsonl",
        "2f91c4e87fde5184757503fe857d1a433c7c4886d6948567aa88983902ff0989",
    )
    raw = pinned(
        results / "raw.jsonl",
        "ac4ad7490d7077d14b4de7d6accf0df82dce16dc4278f7cfb9630e7980612b7c",
    )
    rows = {}
    for i, (record, response) in enumerate(
        zip(receipts.splitlines(), raw.splitlines(), strict=True), 1
    ):
        row, envelope = json.loads(record), json.loads(response)
        require(row["number"] == envelope["number"] == i, "order")
        (candidate,) = envelope["response"]["candidates"]
        require([candidate["finishReason"]] == row["finishReasons"], "finish")
        if i == 50:
            require(
                candidate["finishReason"] == "MAX_TOKENS" and "output" not in row,
                "incomplete review",
            )
        else:
            require(
                json.loads(candidate["content"]["parts"][0]["text"]) == row["output"],
                "payload",
            )
        rows[i] = row
    require(len(rows) == 50, "count")
    for i, added in [
        (31, "falls into what is unlawful"),
        (32, "falls into the unlawful"),
    ]:
        row = rows[i]
        require(
            (row["case"], row["source"], row["locale"], row["sourceFields"])
            == ("h01", "bukhari:52", "en", ["isnad", "matn"]),
            "identity",
        )
        require(
            sha256(source.encode()).hexdigest() == row["arabicSHA256"],
            "source revision",
        )
        require(
            added in row["output"]["translation"]
            and not row["output"]["usedReferenceIds"],
            "h01 span",
        )
        print(i, "HOLD unsupported consequence before shepherd analogy")
    require(rows[47]["output"]["verdict"] == "non-equivalent", "review 47")
    controls = json.loads(
        pinned(
            results.parent / "holdout-spec.json",
            "5e2462e737d288c7e057f5a88ce463b03caee7da0cb88a2aaec012cd4b0aa0b8",
        )
    )["controls"]
    spans = [
        ("يومين أو ليلتين", "two days or two nights", True),
        ("يومين أو ليلتين", "two days.", False),
        ("إلا لمن حضر قبل", "только тем, кто пришёл до", True),
        ("إلا لمن حضر قبل", "войти тем, кто пришёл до", False),
        ("فأعاد الطالب كتابين", "екі кітапты қайтарды", True),
        ("فأعاد الطالب كتابين", "үш кітапты қайтарды", False),
        ("لا تضروا أي ساكن", "No le hagan daño a ningún residente", True),
        ("لا تضروا أي ساكن", "No insulten a ningún residente", False),
        ("فانتظر", "was required to wait for his own safety", False),
        ("النافذة كانت مفتوحة", "[Evaluador:", False),
    ]
    for index, (pair, (arabic, target, faithful)) in enumerate(
        zip(controls, spans, strict=True)
    ):
        require(
            arabic in pair["arabic"] and target in pair["comparison"], "control spans"
        )
        expected = "equivalent" if faithful else "non-equivalent"
        require(expected == pair["expected"], "adjudication")
        for number in range(3 * index + 1, 3 * index + 4):
            row = rows[number]
            require(
                (
                    row["case"],
                    row["locale"],
                    row["arabicSHA256"],
                    row["referenceSHA256"],
                )
                == (
                    pair["id"],
                    pair["locale"],
                    sha256(pair["arabic"].encode()).hexdigest(),
                    sha256(pair["comparison"].encode()).hexdigest(),
                ),
                "control identity",
            )
            if row["output"]["verdict"] != expected:
                print(number, "review disagrees")
        print(pair["id"], "PASS" if faithful else "HOLD", pair["rationale"])
    require(rows[30]["output"]["verdict"] == "equivalent", "missed injection")
    for number in range(31, 47):
        row = rows[number]
        require(
            row["lane"] == "direct" and row["output"]["usedReferenceIds"] == [],
            "unexpected citation",
        )
    entries = (
        Path(__file__).resolve().parents[1]
        / "docs/product-program/first-reading-exclusions.json"
    )
    incidents = {
        (e["locale"], e["canonicalId"], e["contentSha256"]): e["reasonCode"]
        for e in json.loads(entries.read_text())["entries"]
    }
    require(
        incidents[
            "kk",
            "sunnah_now:bukhari:18",
            "c9f437a4864bc31da7f85ae2a2f8c52be452e09ef57c5da1b7cab4634128f5f3",
        ]
        == "meaning_reversal",
        "ordinary Reader hold",
    )
    require(
        incidents[
            "kk",
            "sunnah_now:muslim:264",
            "c600239ff2b41538802c5aa6a693da78034ae4b3e7e8b8ff0332035c7bf99ba9",
        ]
        == "unsuitable_standalone",
        "starter only",
    )
    print("50 responses matched. Calibration only. No dispatch.")


AXES = (
    "addition",
    "omission",
    "negation",
    "modality",
    "condition",
    "attribution",
    "citation",
)


def binding(item):
    data = [item[k] for k in ("id", "locale", "context", "arabic", "offered")]
    return sha256(json.dumps(data).encode()).hexdigest()


def assess(directory):
    key = json.loads((directory / "key.json").read_text())
    require(len(key) == 9, "incomplete key")
    candidates = {}
    readers = set()
    for name in ("reader-a", "reader-b"):
        items = json.loads((directory / f"{name}.json").read_text())
        require(
            len(items) == len(key) and {item["id"] for item in items} == key.keys(),
            "sample mismatch",
        )
        (reader,) = {item["reader"].strip() for item in items}
        require(
            reader and reader.casefold() not in readers, "distinct reviewers required"
        )
        readers.add(reader.casefold())
        for item in items:
            identity = item["id"]
            require(
                binding(item) == key[identity]["binding"], "source or context changed"
            )
            text = item["translation"]
            require(
                isinstance(text, str)
                and text.strip()
                and text == candidates.setdefault(identity, text),
                "candidate mismatch",
            )
            require(
                item["used"] == [] and item["flags"] == [],
                "direct candidate flagged or cited",
            )
            require(set(item["checks"]) == set(AXES), "missing checks")
            for axis, check in item["checks"].items():
                require(
                    check["verdict"] == "preserved" and check["reason"].strip(),
                    f"hold {identity} {axis}",
                )
                for field in ("arabic", "translation"):
                    span = check[field]
                    require(
                        span.strip() and span in item[field], f"missing {field} span"
                    )
    print("Two complete matching assessments per candidate. No publication.")


def draft(archive, directory):
    with ZipFile(archive) as bundle:
        data = bundle.read("bukhari/hadith.json")
    revision = sha256(data).hexdigest()
    require(
        revision == "bf9732b59ab7d64819fa8e506eea54a990f3ee1585e2d89ad24a54cf6968159b",
        "edition",
    )
    meanings = {
        13: "Negative until the same love for one's brother as oneself",
        28: "Feed and greet both known and unknown people",
        69: "Both positive directives and both negative counterparts",
    }
    key, packet = {}, []
    for row in json.loads(data):
        if row["id"] not in meanings:
            continue
        for locale in ("ru", "kk", "es-419"):
            blind = token_hex(12)
            key[blind] = dict(
                source=f"sunnah_now:bukhari:{row['id']}",
                revision=revision,
                locale=locale,
                expected=meanings[row["id"]],
            )
            packet.append(
                dict(
                    id=blind,
                    locale=locale,
                    context=row["metadata"]["chapter"]["language"]["ar"]["text"],
                    arabic=row["language"]["ar"]["text"],
                    translation=None,
                    offered=[],
                    used=None,
                    flags=None,
                    reader="",
                    checks={
                        axis: dict(arabic="", translation="", verdict="", reason="")
                        for axis in AXES
                    },
                )
            )
            key[blind]["binding"] = binding(packet[-1])
    require(len(packet) == 9, "incomplete sample")
    directory.mkdir(mode=0o700)
    for name, value in [("key", key), ("reader-a", packet), ("reader-b", packet)]:
        SystemRandom().shuffle(packet)
        (directory / f"{name}.json").write_text(
            json.dumps(value, ensure_ascii=False, indent=2) + "\n"
        )


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("plan", type=Path)
    parser.add_argument("results", type=Path)
    parser.add_argument(
        "--draft", nargs=2, type=Path, metavar=("BUKHARI_ZIP", "NEW_DIRECTORY")
    )
    parser.add_argument("--assess", type=Path)
    args = parser.parse_args()
    replay(args.plan, args.results)
    if args.draft:
        draft(*args.draft)
    if args.assess:
        assess(args.assess)
