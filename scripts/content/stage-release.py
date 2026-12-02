"""Verify a portable content release and stage its explicit object inventory."""

import argparse
import gzip
import hashlib
import json
import re
import shutil
import tempfile
from pathlib import Path

from ingest import encode

CHECKSUM = re.compile(r"[a-f0-9]{64}")
PUBLIC_CACHE = "public, max-age=31536000, immutable"


def object_receipt(source, kind, descriptor, limit):
    checksum, size = descriptor["sha256"], descriptor["byteSize"]
    if not CHECKSUM.fullmatch(checksum) or type(size) is not int or not 0 < size <= limit:
        raise ValueError(f"Invalid {kind} receipt")
    name = f"{kind}-{checksum}.json"
    path = source / name
    if kind == "pack":
        if path.stat().st_size != size:
            raise ValueError("Unexpected pack size")
        with path.open("rb") as stream:
            digest = hashlib.file_digest(stream, "sha256").hexdigest()
        data = None
    else:
        with gzip.open(path, "rb") as stream:
            data = stream.read(size + 1)
        if len(data) != size:
            raise ValueError(f"Unexpected decoded {kind} size")
        digest = hashlib.sha256(data).hexdigest()
    if digest != checksum:
        raise ValueError(f"Checksum mismatch for {name}")
    receipt = {
        "key": name, "contentType": "application/json", "cacheControl": PUBLIC_CACHE,
        "decodedSHA256": checksum, "decodedBytes": size, "wireBytes": path.stat().st_size,
    }
    if kind != "pack":
        receipt["contentEncoding"] = "gzip"
    return receipt, data


def note_edition_coverage(row, editions):
    for locale, variants in row["sourceEditions"].items():
        if len(variants) != 1:
            raise ValueError(f"Release needs one pinned edition per locale: {locale}")
        source = variants[0]["source"]
        pin = {"locale": locale, "edition": source["edition"], "version": source["version"],
               "snapshotSHA256": source["snapshotSHA256"]}
        existing = editions.get(locale)
        if existing is not None and {key: existing[key] for key in pin} != pin:
            raise ValueError(f"Mixed pinned editions for locale {locale}")
        editions[locale] = {**pin, "count": 1 if existing is None else existing["count"] + 1}


def inventory(source, manifest):
    if manifest["format"] != "hadithly-offline-manifest" or manifest["schemaVersion"] != 2 or manifest["kind"] != "base":
        raise ValueError("Unsupported release manifest")
    pack, _ = object_receipt(source, "pack", manifest, 96_000_000)
    if pack["key"] != manifest["packPath"]:
        raise ValueError("Pack path must match the immutable key")
    index_descriptor = manifest["index"]
    index, data = object_receipt(source, "index", index_descriptor, 2_097_152)
    entries = json.loads(data)
    if not isinstance(entries, list) or not 1 <= len(entries) == index_descriptor["count"] <= 4096:
        raise ValueError("Unexpected index membership count")
    objects = {receipt["key"]: receipt for receipt in (pack, index)}
    numbers, identities = set(), set()
    editions = {}
    with (source / pack["key"]).open("rb") as stream:
        for entry in entries:
            if set(entry) != {"number", "canonicalId", "sha256", "byteSize", "packRecord"}:
                raise ValueError("The reusable index may contain only portable passage descriptors")
            number, identity = entry["number"], entry["canonicalId"]
            if number in numbers or identity in identities:
                raise ValueError("Duplicate passage identity")
            numbers.add(number)
            identities.add(identity)
            chunk, data = object_receipt(source, "chunk", entry, 256_000)
            envelope = json.loads(data)
            if (envelope["schemaVersion"] != 2 or envelope["format"] != "hadithly-content"
                    or envelope["collectionSlug"] != manifest["collectionSlug"]
                    or envelope["license"] != manifest["license"]):
                raise ValueError(f"Chunk envelope does not match the release for {number}")
            chunk_rows = envelope["hadiths"]
            record = entry["packRecord"]
            start, size = record["offset"], record["byteSize"]
            if type(start) is not int or type(size) is not int or not 0 < size <= 256_000 or not (
                0 <= start <= pack["decodedBytes"] - size
            ):
                raise ValueError(f"Invalid pack range for {number}")
            stream.seek(start)
            row_bytes = stream.read(size)
            row = json.loads(row_bytes)
            if hashlib.sha256(row_bytes).hexdigest() != record["sha256"] or chunk_rows != [row] or (
                row["canonicalId"] != identity or row["providerHadithId"] != number
                or row["collectionSlug"] != manifest["collectionSlug"]
            ):
                raise ValueError(f"Pack range or chunk identity mismatch for {number}")
            authenticity = row.get("authenticity", {})
            metadata = ("kind", "claimScope", "sourceLabel", "sourceName", "sourceUrl", "verificationMethod")
            if not all(isinstance(authenticity.get(key), str) and authenticity[key].strip() for key in metadata):
                raise ValueError(f"Missing Reader authenticity metadata for {number}")
            note_edition_coverage(row, editions)
            objects[chunk["key"]] = chunk
    expected = {item["locale"]: (item["version"], item["count"]) for item in manifest["locales"]}
    found = {key: (value["version"], value["count"]) for key, value in editions.items()}
    if expected != found:
        raise ValueError("Manifest locale coverage does not match the staged passages")
    return sorted(objects.values(), key=lambda item: item["key"]), [editions[key] for key in sorted(editions)]


def stage(source, manifest_path, output):
    if output.exists():
        raise ValueError("Choose a new staging directory")
    manifest = json.loads(manifest_path.read_bytes())
    terms = manifest["license"]["terms"]
    if terms["kind"] != "verified" or any(
        terms.get(use) is not True for use in ("permitsDisplay", "permitsRedistribution", "permitsOfflineDistribution")
    ):
        raise ValueError("Staging requires verified display, redistribution and offline rights")
    objects, editions = inventory(source, manifest)
    with tempfile.TemporaryDirectory(dir=output.parent) as scratch:
        stage_root = Path(scratch) / "release"
        (stage_root / "objects").mkdir(parents=True)
        for receipt in objects:
            name = receipt["key"]
            shutil.copyfile(source / name, stage_root / "objects" / name)
        (stage_root / "upload.json").write_bytes(encode({
            "collectionSlug": manifest["collectionSlug"],
            "contentVersion": manifest["contentVersion"],
            "objects": objects,
        }) + b"\n")
        (stage_root / "release.json").write_bytes(encode({
            **{key: manifest[key] for key in (
                "collectionSlug", "collectionName", "contentVersion", "generatedAt", "minAppVersion", "index"
            )},
            "pack": {key: manifest[key] for key in ("sha256", "byteSize")},
            "editions": editions,
            "licenseSourceKey": manifest["license"]["sourceKey"],
        }) + b"\n")
        stage_root.rename(output)
    return len(objects)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("manifest", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    print(f"Staged {stage(args.source, args.manifest, args.output)} verified portable objects")
