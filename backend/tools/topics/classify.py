import argparse
import fcntl
import hashlib
import http.client
import json
import os
import re
import signal
import time
from pathlib import Path

from evaluate import evaluate

ROOT = Path(__file__).resolve().parents[3]
MANIFEST = "0e74c1d617a6ebeeb5b03dc33346b5ccdca620e33417cb8f64198a685cc37ef7"
PACK = "302d764d76a39a90d9aca8fe9006111eb83d21703936d6d153818e2df1cde10a"
DISCOVERY = "7e47e5a6d4f20e615a23f95c68e7a6abeda47147a725d5304248d0f153070762"
LOCAL = "jevos-v4"
JEV = "jev-1.16.0"
SUBJECTS = {
    "intention": ("intentions behind actions", ["intention", "intentions"]),
    "prayer": (
        "ritual prayer (salah), excluding personal supplication",
        ["prayer", "prayers"],
    ),
    "fasting": ("fasting", ["fasting"]),
    "charity": ("charity, including alms or charitable deeds", ["charity", "alms"]),
    "anger": ("controlling anger", ["angry", "anger"]),
    "neighbors": ("treatment of neighbors", ["neighbours", "neighbors"]),
    "pilgrimage": ("pilgrimage to Mecca", ["pilgrimage"]),
    "forgiveness": ("God forgiving sins", ["forgiveness"]),
    "knowledge": ("seeking knowledge", ["knowledge"]),
}
QUESTIONS = {
    key: {
        "type": "noul",
        "instructions": f"Does this title explicitly mention {subject}?",
    }
    for key, (subject, _) in SUBJECTS.items()
}
THRESHOLD = 0.90


def verified(data, digest):
    if hashlib.sha256(data).hexdigest() != digest:
        raise ValueError("Source revision changed")
    return json.loads(data)


def titles():
    data = (ROOT / "testdata/nawawi-discovery.json").read_bytes()
    return [row["title"] for row in verified(data, DISCOVERY)]


def shown(title, scores):
    words = set(re.findall("[a-z]+", title.lower()))
    return [
        key
        for key, score in scores.items()
        if score >= THRESHOLD and words.intersection(SUBJECTS[key][1])
    ]


def request(connection, path, payload=None, headers=None):
    try:
        body = json.dumps(payload) if payload is not None else None
        connection.request(
            "POST" if body else "GET",
            path,
            body,
            {"Content-Type": "application/json", **(headers or {})},
        )
        response = connection.getresponse()
        if response.status != 200:
            raise RuntimeError(f"Request refused ({response.status})")
        return response.read(65537)
    finally:
        connection.close()


def grant():
    response = json.loads(
        request(
            http.client.HTTPConnection("127.0.0.1", 18770, timeout=5),
            "/api/query",
            {
                "path": "layeredContent:getLayeredSearchIndexes",
                "format": "json",
                "args": {
                    "schemaVersion": 3,
                    "arabicManifestSHA256": MANIFEST,
                    "locale": "ar",
                },
            },
        )
    )
    if response["status"] != "success" or not any(
        row["locale"] == "ar"
        and row["access"]["manifestSHA256"] == MANIFEST
        and row["index"]["manifestSHA256"] == MANIFEST
        and row["access"]["expiresAt"] > time.time() * 1000
        for row in response["value"]
    ):
        raise PermissionError("No current search grant")


def passages():
    grant()
    data = request(
        http.client.HTTPConnection("127.0.0.1", 18771, timeout=5),
        f"/content/layered/{MANIFEST}/{MANIFEST}/{PACK}",
    )
    rows = verified(data, PACK)
    if [row["sourceRecordId"] for row in rows] != [str(i) for i in range(1, 43)]:
        raise ValueError("Discovery order mismatch")
    return [row["canonicalId"] for row in rows]


def decide(payload):
    if payload["model"] == LOCAL:
        return json.loads(
            request(
                http.client.HTTPConnection("127.0.0.1", 8017, timeout=30),
                "/v1/systemone",
                payload,
            )
        )
    if payload["model"] != JEV:
        raise ValueError("Unsupported model")
    return json.loads(
        request(
            http.client.HTTPSConnection("api.typesafe.ai", timeout=30),
            "/v1/systemone",
            payload,
            {"Authorization": "Bearer " + os.environ["JEV_API_KEY"]},
        )
    )


def scores_from(reply, model):
    answers = reply["answers"]
    if reply["model"] != model or answers.keys() != QUESTIONS.keys():
        raise ValueError("Model or taxonomy mismatch")
    if any(answer["type"] != "noul" for answer in answers.values()):
        raise ValueError("Expected independent binary answers")
    return validated_scores({key: answers[key]["noul"] for key in QUESTIONS})


def validated_scores(scores):
    if scores.keys() != QUESTIONS.keys() or any(
        type(value) not in (int, float) or not 0 <= value <= 1
        for value in scores.values()
    ):
        raise ValueError("Invalid probabilities")
    return scores


def save(path, value):
    temporary = path.with_suffix(".partial")
    temporary.write_text(json.dumps(value, ensure_ascii=False, indent=2) + "\n")
    temporary.replace(path)


def run_batch(path, model, budget, batch, authorize, classify):
    profile = {
        "sourceRevision": "df57907be35291c91ad6a6691180e22ca9920784",
        "model": model,
        "manifestSHA256": MANIFEST,
        "packSHA256": PACK,
        "discoverySHA256": DISCOVERY,
        "taxonomy": "topics-v1",
        "classification": "binary-v1",
        "questionsSHA256": hashlib.sha256(
            json.dumps([QUESTIONS, SUBJECTS]).encode()
        ).hexdigest(),
    }
    state = (
        json.loads(path.read_bytes())
        if path.exists()
        else {
            "profile": profile,
            "results": {},
            "attempts": 0,
            "inputTokens": 0,
        }
    )
    if state["profile"] != profile:
        raise ValueError("Start a separate checkpoint for this profile")
    if type(state["attempts"]) is not int or state["attempts"] < len(state["results"]):
        raise ValueError("Invalid attempt count")
    for scores in state["results"].values():
        validated_scores(scores)
    for number, title in enumerate(titles(), 1):
        if batch == 0 or state["attempts"] >= budget:
            break
        if str(number) in state["results"]:
            continue
        authorize()
        state["attempts"] += 1
        save(path, state)
        reply = classify({"state": title, "model": model, "questions": QUESTIONS})
        state["results"][str(number)] = scores_from(reply, model)
        state["inputTokens"] += reply["usage"]["input_tokens"]
        save(path, state)
        batch -= 1
    return state


def export(state, ids, output):
    results = state["results"]
    predictions = {
        str(i): shown(title, results[str(i)]) for i, title in enumerate(titles(), 1)
    }
    keywords = {
        str(i): shown(title, dict.fromkeys(QUESTIONS, 1))
        for i, title in enumerate(titles(), 1)
    }
    raw = {
        number: [key for key, score in scores.items() if score >= THRESHOLD]
        for number, scores in results.items()
    }
    metrics = evaluate(predictions)
    print(
        json.dumps(
            {
                "keywords": evaluate(keywords),
                "modelOnly": evaluate(raw),
                "display": metrics,
            }
        )
    )
    if not metrics["passed"]:
        raise ValueError("Quality threshold failed")
    labels = json.loads(Path(__file__).with_name("labels.json").read_bytes())
    entries = [
        {
            "canonicalId": canonical,
            "number": number,
            "topics": topics,
            "confidence": {topic: results[str(number)][topic] for topic in topics},
        }
        for number, canonical in enumerate(ids, 1)
        if (topics := predictions[str(number)])
    ]
    if any(names.keys() != QUESTIONS.keys() | {"prefix"} for names in labels.values()):
        raise ValueError("Missing localized label")
    save(
        output,
        {
            **state["profile"],
            "displayPolicy": "corroborated-v2",
            "presentationEnabled": False,
            "threshold": THRESHOLD,
            "labels": labels,
            "entries": entries,
        },
    )


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("checkpoint", type=Path)
    parser.add_argument("--model", choices=[LOCAL, JEV], default=LOCAL)
    parser.add_argument("--max-attempts", required=True, type=int, choices=range(0, 51))
    parser.add_argument("--batch", type=int, default=4, choices=range(1, 9))
    parser.add_argument("--export", type=Path)
    parser.add_argument("--allow-billable-jev", action="store_true")
    args = parser.parse_args()
    if args.export and args.export.resolve() == args.checkpoint.resolve():
        parser.error("Choose a separate export file")
    if args.model == JEV and not (args.allow_billable_jev and os.getenv("JEV_API_KEY")):
        parser.error("Jev needs separate spend approval and credentials")
    signal.signal(signal.SIGTERM, signal.default_int_handler)
    with args.checkpoint.with_suffix(".lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        ids = passages()
        state = run_batch(
            args.checkpoint, args.model, args.max_attempts, args.batch, grant, decide
        )
        print(
            len(state["results"]),
            "complete,",
            state["attempts"],
            "attempts,",
            state["inputTokens"],
            "input tokens",
        )
        if args.export:
            if len(state["results"]) != len(ids):
                parser.error("Incomplete batch run, catalog unchanged")
            grant()
            export(state, ids, args.export)


if __name__ == "__main__":
    main()
