"""Import pinned publisher exports into the Hadithly v2 Reader artifacts."""

import argparse
import gzip
import hashlib
import json
import re
import sqlite3
import tempfile
import zipfile
from collections import Counter
from contextlib import closing
from pathlib import Path
from typing import Protocol

HERE = Path(__file__).resolve().parent
IDENTITY_REGISTER = HERE.parents[1] / "backend/convex/lib/developmentContentIdentities.json"
TERMS = "https://hadeethenc.com/en/home"
POLICY = (
    "https://github.com/IslamHouse-API/multilingual-quran-hadith-islamic-content-database-api-hub/"
    "blob/2d8afef6ad3b994f2e21f06671497157b0b8cf1e/README.md"
)
SOURCE = "HadeethEnc.com"
GRADES = {"صحيح": "sahih", "حسن": "hasan", "ضعيف": "daif"}


def encode(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"), allow_nan=False).encode()


def digest(data):
    return hashlib.sha256(data).hexdigest()


class SourceAdapter(Protocol):
    def editions(self, number: str) -> tuple[str, dict]: ...


class HadeethEnc:
    def __init__(self, raw, sources):
        self.sources = sources
        self.rows = {locale: self.load(raw, locale, source) for locale, source in sources.items()}

    @staticmethod
    def load(raw, locale, source):
        path = raw / source["file"]
        if path.stat().st_size != source["bytes"] or digest(path.read_bytes()) != source["sha256"]:
            raise ValueError(f"{locale}: source archive differs from the pinned snapshot")
        with zipfile.ZipFile(path) as archive, tempfile.TemporaryDirectory() as directory:
            target = Path(directory) / "publisher.sqlite"
            target.write_bytes(archive.read(f"{locale}.sqlite"))
            with closing(sqlite3.connect(f"{target.as_uri()}?mode=ro", uri=True)) as db:
                if db.execute("PRAGMA quick_check").fetchone() != ("ok",):
                    raise ValueError(f"{locale}: invalid source database")
                db.row_factory = sqlite3.Row
                records = {}
                for row in db.execute("SELECT * FROM hadeeths"):
                    if locale == "ar" and row["current"] != 1:
                        continue
                    key = str(row["id"])
                    if key in records or not re.fullmatch(r"[1-9][0-9]{0,11}", key):
                        raise ValueError(f"{locale}: invalid or duplicate ID {key}")
                    records[key] = dict(row)
                categories = {}
                for row in db.execute(
                    "SELECT links.hadeeth_id, categories.* FROM category_hadeeth AS links "
                    "JOIN categories ON categories.id = links.category_id ORDER BY links.id"
                ):
                    categories.setdefault(str(row["hadeeth_id"]), []).append({
                        key: row[key] for key in row.keys() if key != "hadeeth_id"
                    })
                return records, categories

    def editions(self, number):
        original = self.rows["ar"][0].get(number)
        if not original or not original["hadeeth"].strip() or not original["reference"].strip():
            raise ValueError("missing original text or references")
        editions = {}
        for locale, (records, categories) in self.rows.items():
            row = records.get(number)
            if row is None:
                continue
            if locale != "ar" and (
                row["ar_version"] != original["version"] or row["hadeeth_ar"] != original["hadeeth"]
            ):
                raise ValueError(f"{locale}: Arabic revision or exact passage mismatch")
            for field in ("hadeeth", "title", "grade", "attribution", "explanation"):
                if not isinstance(row[field], str) or not row[field].strip():
                    raise ValueError(f"{locale}: empty {field}")
            fields = {key: value for key, value in row.items() if key not in {"hadeeth", "hadeeth_ar"}}
            edition = self.sources[locale]
            editions[locale] = {
                "text": row["hadeeth"] if locale != "ar" else None,
                "source": {
                    "publisher": SOURCE,
                    "edition": f"hadeethenc-{locale}",
                    "version": edition["version"],
                    "collection": "encyclopedia",
                    "number": number,
                    "url": f"https://hadeethenc.com/{locale}/browse/hadith/{number}",
                    "snapshotUrl": edition["url"],
                    "snapshotSHA256": edition["sha256"],
                },
                "grades": [{"scope": "editorial-entry", "label": row["grade"], "attributedTo": SOURCE}],
                "rights": {"id": "hadeethenc-free-pilot-2026-11-29", "display": True, "offline": True,
                           "freeAccess": True, "terms": TERMS, "policy": POLICY},
                "fields": fields,
                "categories": categories.get(number, []),
            }
        for locale, edition in editions.items():
            recovered = {**edition["fields"], "hadeeth": edition["text"] or original["hadeeth"]}
            if locale != "ar":
                recovered["hadeeth_ar"] = original["hadeeth"]
            if recovered != self.rows[locale][0][number]:
                raise ValueError(f"{locale}: round-trip source preservation failed")
        return original["hadeeth"], editions


def build_records(config, adapter: SourceAdapter):
    records, quarantine = [], []
    for number, canonical_id in config["identities"].items():
        try:
            original, editions = adapter.editions(number)
            if set(editions) != set(config["sources"]):
                raise ValueError("the approved pilot requires all three pinned editions")
            arabic = editions["ar"]
            grade = GRADES.get(arabic["grades"][0]["label"], "unknown")
            records.append({
                "canonicalId": canonical_id,
                "provider": "local_dump",
                "collectionSlug": config["collectionSlug"],
                "collectionName": config["collectionName"],
                "providerHadithId": number,
                "volumeId": "1",
                "arabicText": original,
                "referenceDisplay": f"{SOURCE} #{number}",
                "authenticity": {
                    "kind": "unverified" if grade == "unknown" else "verified",
                    "normalizedGrade": grade,
                    "claimScope": "hadith",
                    "sourceLabel": arabic["grades"][0]["label"],
                    "sourceName": f"{SOURCE} {arabic['source']['version']}",
                    "sourceUrl": arabic["source"]["url"],
                    "verificationMethod": "publisher_grade",
                },
                "sourceEditions": {locale: [edition] for locale, edition in editions.items()},
            })
        except ValueError as error:
            quarantine.append({"number": number, "reason": str(error)})
    return records, quarantine


def write_object(output, name, value, *, compress=False):
    data = encode(value)
    checksum = digest(data)
    filename = f"{name}-{checksum}.json"
    wire = gzip.compress(data, mtime=0) if compress else data
    (output / filename).write_bytes(wire)
    return {"path": filename, "sha256": checksum, "byteSize": len(data), "wireBytes": len(wire)}


def build(raw, output, sequence=1):
    config = json.loads((HERE / "hadeethenc-pilot.json").read_bytes())
    identities = json.loads(IDENTITY_REGISTER.read_bytes())
    config["identities"] = identities
    if len(set(identities.values())) != len(identities) or any(
        not re.fullmatch(r"[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}", key) for key in identities.values()
    ):
        raise ValueError("identity register contains an invalid or duplicate canonical ID")
    records, quarantine = build_records(config, HadeethEnc(raw, config["sources"]))
    duplicate_texts = Counter(digest(row["arabicText"].encode()) for row in records)
    report = {
        "schemaVersion": 2, "sources": config["sources"], "imported": len(records),
        "localeCounts": dict(Counter(locale for row in records for locale in row["sourceEditions"])),
        "quarantine": quarantine, "duplicateArabicPassageGroups": sum(n > 1 for n in duplicate_texts.values()),
        "crosswalks": [], "linguisticOrReligiousReviewPerformed": False,
    }
    output.mkdir(parents=True, exist_ok=True)
    (output / "validation.json").write_bytes(encode(report) + b"\n")
    if quarantine:
        raise ValueError("pilot import quarantined records; see validation.json")
    license_record = {
        "sourceKey": "hadeethenc-free-pilot-2026-11-29",
        "sourceName": SOURCE, "sourceUrl": TERMS,
        "terms": {
            "kind": "verified", "licenseName": "HadeethEnc publisher terms", "licenseUrl": TERMS,
            "permitsDisplay": True, "permitsRedistribution": True, "permitsOfflineDistribution": True,
            "verifiedAt": config["generatedAt"],
        },
    }
    version = "od2:" + digest(encode({"sequence": sequence, "records": records, "license": license_record}))
    header = {
        "format": "hadithly-content", "schemaVersion": 2,
        "collectionSlug": config["collectionSlug"], "collectionName": config["collectionName"],
        "contentVersion": version, "generatedAt": config["generatedAt"] + sequence,
        "license": license_record,
    }
    chunks = []
    for row in records:
        artifact = write_object(output, "chunk", {**header, "hadiths": [row]}, compress=True)
        chunks.append({**artifact, "number": row["providerHadithId"], "canonicalId": row["canonicalId"]})
    pack = write_object(output, "pack", {**header, "hadiths": records})
    manifest = {
        **header, "format": "hadithly-offline-manifest", "kind": "base",
        "minAppVersion": "0.1.0", "compatiblePacks": [],
        "sha256": pack["sha256"], "byteSize": pack["byteSize"], "packPath": pack["path"],
        "chunks": chunks,
    }
    (output / "manifest.json").write_bytes(encode(manifest) + b"\n")
    return manifest


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("raw", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--sequence", type=int, default=1, choices=range(1, 100))
    args = parser.parse_args()
    build(args.raw, args.output, args.sequence)
