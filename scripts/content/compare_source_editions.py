"""Offline API vs dump audit. See compare_source_editions.md for capture contracts."""

import argparse
import hashlib
import json
import re
import sys
from collections import Counter, defaultdict
from decimal import Decimal
from pathlib import Path

from ingest_sunnah_now import AUDIT, COLLECTIONS, RELEASE, snapshot


def identifier(value):
    if type(value) not in (str, int, Decimal) or not str(value).strip():
        raise ValueError("Missing source identifier")
    return str(value)


def unique(rows):
    result = {}
    for row in rows:
        key = identifier(row["sourceRecordId"])
        if key in result:
            raise ValueError("Duplicate source identifier")
        result[key] = row
    if not result:
        raise ValueError("Empty capture cannot prove parity")
    return result


def normalize(provider, collection, payload):
    if provider == "sunnah-now":
        for row in payload:
            if not isinstance(row.get("language"), dict):
                raise ValueError("Missing passage languages")
            yield {**row, "sourceRecordId": identifier(row["id"])}
    elif provider == "fawaz":
        sections = payload["metadata"]["sections"]
        for row in payload["hadiths"]:
            book = identifier(row["reference"]["book"])
            yield {**row, "sourceRecordId": identifier(row["hadithnumber"]), "section": sections.get(book)}
    elif provider == "sunnah-com":
        if payload["collection"] != collection:
            raise ValueError("Wrong collection")
        books = unique({"sourceRecordId": b["bookNumber"], "names": b["book"]} for b in payload["books"])
        for page in payload["pages"]:
            for row in page["data"]:
                if row["collection"] != collection:
                    raise ValueError("Wrong collection")
                languages = unique({**x, "sourceRecordId": x["lang"]} for x in row["hadith"])
                book = books[identifier(row["bookNumber"])]
                yield {**row, "sourceRecordId": identifier(languages["ar"]["urn"]),
                       "hadith": languages, "bookTitles": book["names"]}
    else:
        if not isinstance(payload, list):
            raise ValueError("Expected sourceRecordId rows")
        yield from payload


def fields(row, prefix=""):
    for key, value in row.items():
        if not re.fullmatch(r"[a-zA-Z0-9_-]{1,80}", key):
            raise ValueError("Invalid field path")
        name = prefix + key
        if isinstance(value, dict):
            yield from fields(value, name + ".")
        elif value is not None and value != [] and (not isinstance(value, str) or value.strip()):
            yield name, value


def same(left, right):
    if type(left) is not type(right):
        return False
    if isinstance(left, dict):
        return left.keys() == right.keys() and all(same(left[k], right[k]) for k in left)
    if isinstance(left, list):
        return len(left) == len(right) and all(same(a, b) for a, b in zip(left, right))
    return left == right


def compare(api, dump):
    left, right = unique(api), unique(dump)
    changes = defaultdict(Counter)
    examples = defaultdict(lambda: defaultdict(list))
    coverage = {"api": Counter(), "dump": Counter()}
    changed = 0
    for key in sorted(left.keys() | right.keys()):
        a = dict(fields(left.get(key, {})))
        b = dict(fields(right.get(key, {})))
        coverage["api"].update(a.keys())
        coverage["dump"].update(b.keys())
        if same(a, b):
            continue
        changed += 1
        if not a or not b:
            a, b = ({"$record": True} if side else {} for side in (a, b))
        for field in sorted(a.keys() | b.keys()):
            if field not in a:
                kind = "missing_api"
            elif field not in b:
                kind = "missing_dump"
            elif not same(a[field], b[field]):
                kind = "conflict"
            else:
                continue
            changes[kind][field] += 1
            if len(examples[kind][field]) < 5:
                examples[kind][field].append(key)
    return {"apiRows": len(left), "dumpRows": len(right), "matched": len(left.keys() & right.keys()),
            "commonOrderChanged": [k for k in left if k in right] != [k for k in right if k in left],
            "changedRecords": changed, "coverage": coverage, "changes": changes, "examples": examples}


def read_pages(directory, slug, requests):
    pages = sorted(directory.glob(f"{slug}-page-*.json"))
    digest = hashlib.sha256()
    rows = []
    pinned_pages = 0
    for number, path in enumerate(pages, 1):
        request = requests[path.name]
        expected = f"/book/{slug}/hadith?page={number}&pageSize=100"
        data = path.read_bytes()
        if request["path"] != expected or request["status"] != 200 or request["bytes"] != len(data):
            raise ValueError("Unverified book list page")
        page_digest = hashlib.sha256(data)
        if "sha256" in request:
            if request["sha256"] != page_digest.hexdigest():
                raise ValueError("Book list page checksum mismatch")
            pinned_pages += 1
        digest.update(page_digest.digest())
        page = json.loads(data)
        if not isinstance(page, list) or len(page) > 100 or not page and path != pages[-1]:
            raise ValueError("Invalid book list page")
        rows.extend(page)
    if not pages or page:
        raise ValueError("Missing terminating empty page")
    return rows, {"apiPageDigest": digest.hexdigest(), "pageCount": len(pages),
                  "pagesBoundToReceiptSHA256": pinned_pages,
                  "apiReceiptVerification": "all-pages-digest-bound" if pinned_pages == len(pages) else
                                            "partial-digest-binding" if pinned_pages else "path-status-size-only"}


def sunnah_now(directory, archives, revision):
    pins = {p["file"]: p for p in json.loads(AUDIT.read_bytes())["source_artifacts"]
            if p["url"].startswith(RELEASE + "/")}
    log = (directory / "requests.jsonl").read_text().splitlines()
    requests = {p["file"]: p for p in map(json.loads, log)}
    if len(requests) != len(log):
        raise ValueError("Duplicate request receipt")
    for stem, (slug, _) in COLLECTIONS.items():
        path = archives / f"{stem}.zip"
        pin = pins[path.name]
        rows, evidence = read_pages(directory, slug, requests)
        yield {"provider": "sunnah-now", "collection": slug, "edition": "book-list",
               "apiRevision": revision, **evidence,
               "dumpRevision": "v0.1.1", "dumpSHA256": pin["sha256"], "status": "compared",
               **compare(normalize("sunnah-now", slug, rows), normalize("sunnah-now", slug, snapshot(path, pin)))}


def audit(entry, directory):
    identity = {k: identifier(entry[k]) for k in ("provider", "collection", "edition")}
    result = {**identity, "scopeEvidence": "manifest-attested"}
    expected_name = entry.get("fawazMetadataName")
    if expected_name is not None and (identity["provider"] != "fawaz" or not isinstance(expected_name, str)
                                      or not expected_name.strip()):
        raise ValueError("Invalid Fawaz metadata name check")
    sides = {}
    edition_metadata = {}
    for side in ("api", "dump"):
        capture = entry[side]
        if "unavailable" in capture:
            reason = capture["unavailable"]
            if reason not in ("not_captured", "not_configured", "unsupported", "incomplete"):
                raise ValueError("Unknown capture status")
            result[side + "Unavailable"] = reason
            continue
        if identity["provider"] == "sunnah-now":
            raise ValueError("Use --sunnah-now for verified list receipts")
        if any(capture[k] != v for k, v in identity.items()):
            raise ValueError("Provider, collection or edition mismatch")
        result[side + "Revision"] = identifier(capture["revision"])
        data = (directory / capture["path"]).read_bytes()
        digest = hashlib.sha256(data).hexdigest()
        if digest != capture["sha256"]:
            raise ValueError("Snapshot checksum mismatch")
        result[side + "SHA256"] = digest
        payload = json.loads(data, parse_float=Decimal)
        if expected_name is not None and payload["metadata"]["name"] != expected_name:
            raise ValueError("Fawaz metadata name mismatch")
        if identity["provider"] == "fawaz":
            metadata = payload["metadata"]
            edition_metadata[side] = [{
                "sourceRecordId": "edition",
                **{key: metadata[key] for key in ("name", "sections", "section_details") if key in metadata},
            }]
        sides[side] = normalize(identity["provider"], identity["collection"], payload)
        if capture["complete"] is not True:
            raise ValueError("Only complete snapshots can establish parity")
    if len(sides) < 2:
        for side, rows in sides.items():
            result[side + "Rows"] = len(unique(rows))
        return {**result, "status": "not_compared"}
    if expected_name is not None:
        result["scopeEvidence"] = "manifest-attested+fawaz-metadata-name"
    if edition_metadata:
        result["metadataChanges"] = compare(**edition_metadata)["changes"]
    return {**result, "status": "compared", **compare(**sides)}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--manifest", type=Path)
    mode.add_argument("--sunnah-now", nargs=3, metavar=("CAPTURES", "ARCHIVES", "CAPTURE_REVISION"))
    args = parser.parse_args()
    if args.manifest:
        entries = json.loads(args.manifest.read_bytes())
        if not isinstance(entries, list) or not entries:
            parser.error("Expected nonempty capture manifest")
        reports = [audit(entry, args.manifest.parent) for entry in entries]
    else:
        captures, archives, revision = args.sunnah_now
        reports = list(sunnah_now(Path(captures), Path(archives), identifier(revision)))
    print(json.dumps(reports, indent=2, sort_keys=True))
    return int(any(r["status"] != "compared" or r["changedRecords"] or r["commonOrderChanged"] or r.get("metadataChanges") for r in reports))


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (OSError, KeyError, ValueError, AttributeError, TypeError):
        print("Invalid or incomplete capture. Check identity, schema, page receipts and checksums.", file=sys.stderr)
        sys.exit(2)
