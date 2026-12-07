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
from uuid import UUID, uuid5

HERE = Path(__file__).resolve().parent
IDENTITY_REGISTER = HERE.parents[1] / "backend/convex/lib/developmentContentIdentities.json"
TERMS = "https://hadeethenc.com/en/home"
POLICY = (
    "https://github.com/IslamHouse-API/multilingual-quran-hadith-islamic-content-database-api-hub/"
    "blob/2d8afef6ad3b994f2e21f06671497157b0b8cf1e/README.md"
)
SOURCE = "HadeethEnc.com"
IDENTITY_NAMESPACE = UUID("b0b3d30c-7a93-4b7d-9a11-6197f164ff22")
SCALE_CONFIG = HERE / "hadeethenc-expansion.json"
GRADES = {"صحيح": "sahih", "حسن": "hasan", "ضعيف": "daif"}


def encode(value):
    return json.dumps(value, ensure_ascii=False, sort_keys=True, separators=(",", ":"), allow_nan=False).encode()


def digest(data):
    return hashlib.sha256(data).hexdigest()


class SourceAdapter(Protocol):
    def editions(self, number: str, quarantine: list | None = None) -> tuple[str, dict]: ...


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

    def editions(self, number, quarantine=None):
        original = self.rows["ar"][0].get(number)
        if not original or not original["hadeeth"].strip() or not original["reference"].strip():
            raise ValueError("missing original text or references")
        editions = {}
        for locale, (records, categories) in self.rows.items():
            row = records.get(number)
            if row is None:
                continue
            problem = None
            if locale != "ar" and (
                row["ar_version"] != original["version"] or row["hadeeth_ar"] != original["hadeeth"]
            ):
                problem = "Arabic revision or exact passage mismatch"
            else:
                for field in ("hadeeth", "title", "grade", "attribution", "explanation"):
                    if not isinstance(row[field], str) or not row[field].strip():
                        problem = f"empty {field}"
                        break
            if problem is not None:
                if quarantine is None or locale == "ar":
                    raise ValueError(f"{locale}: {problem}")
                quarantine.append({"number": number, "locale": locale, "reason": problem})
                continue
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


def build_records(config, adapter: SourceAdapter, *, sparse=False):
    records, quarantine = [], []
    for number, canonical_id in config["identities"].items():
        try:
            original, editions = adapter.editions(number, quarantine if sparse else None)
            if not sparse and set(editions) != set(config["sources"]):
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
            quarantine.append({"number": number, "locale": "ar", "reason": str(error)})
    return records, quarantine


def write_object(output, name, value, *, compress=False):
    data = encode(value)
    checksum = digest(data)
    filename = f"{name}-{checksum}.json"
    wire = gzip.compress(data, mtime=0) if compress else data
    target = output / filename
    if not target.exists():
        with tempfile.NamedTemporaryFile(dir=output, delete=False) as temporary:
            temporary.write(wire)
            pending = Path(temporary.name)
        pending.replace(target)
    elif target.read_bytes() != wire:
        raise ValueError(f"Existing immutable object differs: {filename}")
    return {"path": filename, "sha256": checksum, "byteSize": len(data), "wireBytes": len(wire)}


def build(raw, output, sequence=1, *, expanded=False, extra_locales=(), references=None, reference_dir=None):
    if (references is None) != (reference_dir is None) or (references is not None and not expanded):
        raise ValueError("Saved references require an expanded build and a separate output directory")
    if reference_dir is not None:
        public_root = output.resolve()
        reference_root = reference_dir.resolve()
        if (public_root == reference_root or public_root.is_relative_to(reference_root)
                or reference_root.is_relative_to(public_root)):
            raise ValueError("Content and Saved reference directories must be disjoint")
    config = json.loads((HERE / "hadeethenc-pilot.json").read_bytes())
    legacy = json.loads(IDENTITY_REGISTER.read_bytes())
    study = json.loads(SCALE_CONFIG.read_bytes()) if expanded else {}
    for locale in sorted(set(extra_locales)):
        config["sources"][locale] = study["additionalSources"][locale]
    adapter = HadeethEnc(raw, config["sources"])
    identities = legacy.copy()
    if expanded:
        # Preserve the original three page positions. Append the rest by numeric publisher ID.
        for number in sorted(adapter.rows["ar"][0], key=int):
            identities.setdefault(number, str(uuid5(IDENTITY_NAMESPACE, f"hadeethenc:encyclopedia:{number}")))
        config["collectionName"] = study["collectionName"]
    config["identities"] = identities
    if len(set(identities.values())) != len(identities) or any(
        not re.fullmatch(r"[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}", key) for key in identities.values()
    ):
        raise ValueError("identity register contains an invalid or duplicate canonical ID")
    records, quarantine = build_records(config, adapter, sparse=expanded)
    if expanded:
        for locale, (rows, _) in adapter.rows.items():
            quarantine.extend(
                {"number": number, "locale": locale, "reason": "no current Arabic original"}
                for number in sorted(rows.keys() - identities.keys(), key=int)
            )
        imported = {row["providerHadithId"]: row for row in records}
        for number in legacy:
            record = imported.get(number)
            if record is None or not {"ar", "en", "ru"}.issubset(record["sourceEditions"]):
                raise ValueError(f"Existing pilot entry {number} lost an original edition")
    duplicate_texts = Counter(digest(row["arabicText"].encode()) for row in records)
    report = {
        "schemaVersion": 2, "sources": config["sources"], "imported": len(records),
        "localeCounts": dict(Counter(locale for row in records for locale in row["sourceEditions"])),
        "quarantine": quarantine,
        "allCoreLocales": sum({"ar", "en", "ru"}.issubset(row["sourceEditions"]) for row in records),
        "duplicateArabicPassageGroups": sum(n > 1 for n in duplicate_texts.values()),
        "crosswalks": [], "linguisticOrReligiousReviewPerformed": False,
    }
    output.mkdir(parents=True, exist_ok=True)
    (output / "validation.json").write_bytes(encode(report) + b"\n")
    if quarantine and not expanded:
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
    return write_bundle(output, config, records, license_record, sequence, expanded=expanded,
                        references=references, reference_dir=reference_dir)


def write_bundle(output, config, records, license_record, sequence, *, expanded=False,
                 references=None, reference_dir=None):
    output.mkdir(parents=True, exist_ok=True)
    locale_counts = Counter(locale for row in records for locale in row["sourceEditions"])
    version = "od2:" + digest(encode({"sequence": sequence, "records": records, "license": license_record}))
    header = {
        "format": "hadithly-content", "schemaVersion": 2,
        "collectionSlug": config["collectionSlug"], "collectionName": config["collectionName"],
        "contentVersion": version, "generatedAt": config["generatedAt"] + sequence,
        "license": license_record,
    }
    chunks = []
    for row in records:
        chunk_header = header
        if expanded:
            chunk_header = {
                **header, "contentVersion": "od2:" + digest(encode({"row": row, "license": license_record})),
                "generatedAt": config["generatedAt"],
            }
        artifact = write_object(output, "chunk", {**chunk_header, "hadiths": [row]}, compress=True)
        if artifact["byteSize"] > 256_000:
            raise ValueError(f"Chunk exceeds decoded byte limit for {row['providerHadithId']}")
        chunks.append({**artifact, "number": row["providerHadithId"], "canonicalId": row["canonicalId"]})
    pack = write_object(output, "pack", {**header, "hadiths": records})
    manifest = {
        **header, "format": "hadithly-offline-manifest", "kind": "base",
        "minAppVersion": "0.1.0", "compatiblePacks": [],
        "sha256": pack["sha256"], "byteSize": pack["byteSize"], "packPath": pack["path"],
        "chunks": chunks,
    }
    if expanded:
        if not 1 <= len(chunks) <= 4096 or pack["byteSize"] > 96_000_000:
            raise ValueError("Collection exceeds the bounded v2 format")
        reference_rows = [{"number": row["providerHadithId"], "canonicalId": row["canonicalId"]} for row in records]
        if references is not None and (
            set(references) != {row["number"] for row in reference_rows}
            or not all(isinstance(value, str) and re.fullmatch(r"[a-z0-9]{20,64}", value)
                       for value in references.values())
            or len(set(references.values())) != len(reference_rows)
        ):
            raise ValueError("Saved references must identify each passage exactly once")
        pack_bytes = (output / pack["path"]).read_bytes()
        offset = pack_bytes.index(b'"hadiths":[') + len(b'"hadiths":[')
        for row, item in zip(records, chunks, strict=True):
            encoded = encode(row)
            end = offset + len(encoded)
            if pack_bytes[offset:end] != encoded or pack_bytes[end:end + 1] not in {b",", b"]"}:
                raise ValueError("Offline pack layout differs from its byte index")
            item["packRecord"] = {"offset": offset, "byteSize": len(encoded), "sha256": digest(encoded)}
            offset = end + 1
            item.pop("path")
            item.pop("wireBytes")
        index = write_object(output, "index", chunks, compress=True)
        if index["byteSize"] > 2_097_152:
            raise ValueError("Collection index exceeds its decoded byte limit")
        manifest.pop("chunks")
        manifest["index"] = {"sha256": index["sha256"], "byteSize": index["byteSize"], "count": len(chunks)}
        if references is not None:
            reference_dir.mkdir(parents=True, exist_ok=True)
            overlay = write_object(reference_dir, "references", {
                "indexSHA256": index["sha256"],
                "ids": [references[entry["number"]] for entry in chunks],
            }, compress=True)
            manifest["savedReferences"] = {"sha256": overlay["sha256"], "byteSize": overlay["byteSize"]}
        manifest["locales"] = [
            {"locale": locale, "version": source["version"], "count": locale_counts[locale]}
            for locale, source in config["sources"].items()
            if locale_counts[locale] > 0
        ]
        (output / "references.json").write_bytes(encode(reference_rows) + b"\n")
    pending = output / "manifest.pending"
    pending.write_bytes(encode(manifest) + b"\n")
    pending.replace(output / "manifest.json")
    return manifest


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("raw", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--sequence", type=int, default=1, choices=range(1, 100))
    parser.add_argument("--expanded", action="store_true")
    parser.add_argument("--locale", action="append", default=[])
    parser.add_argument("--saved-references", type=Path)
    parser.add_argument("--saved-reference-dir", type=Path)
    args = parser.parse_args()
    if (args.locale or args.saved_references or args.saved_reference_dir) and not args.expanded:
        parser.error("--locale and Saved reference options require --expanded")
    if (args.saved_references is None) != (args.saved_reference_dir is None):
        parser.error("--saved-references and --saved-reference-dir must be supplied together")
    build(
        args.raw, args.output, args.sequence, expanded=args.expanded, extra_locales=args.locale,
        references=json.loads(args.saved_references.read_bytes()) if args.saved_references else None,
        reference_dir=args.saved_reference_dir,
    )
