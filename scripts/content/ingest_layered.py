"""Write local schema 3 artifacts from already normalized edition data."""

import argparse
import json
import os
import re
from contextlib import contextmanager
from pathlib import Path
from shutil import rmtree

from ingest import digest, encode

FORMAT = "hadithly-offline-manifest"
SCHEMA_VERSION = 3
MANIFEST_BYTES = 128 * 1024
SHARDS_PER_LAYER = 256
ROWS_PER_SHARD = 512
INDEX_BYTES = 128 * 1024
PACK_BYTES = 2 * 1024 * 1024
RECORD_BYTES = 256_000
OUTLINE_BYTES = 256 * 1024
SHA256 = re.compile(r"[0-9a-f]{64}")
STABLE_ID = re.compile(r"[a-z0-9][a-z0-9-]{0,79}")
PASSAGE_FIELDS = {"canonicalId", "sourceRecordId", "text", "printedNumbers"}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def load_json(data):
    def unique_fields(fields):
        result = dict(fields)
        require(len(result) == len(fields), "Duplicate JSON field in corpus input")
        return result

    return json.loads(data, object_pairs_hook=unique_fields)


@contextmanager
def private_output(output):
    output = output.resolve()
    require(not any((parent / ".git").exists() for parent in (output, *output.parents)),
            "Choose an output path outside all Git worktrees")
    require(not output.exists(), "Choose a new directory for the corpus output")
    output.mkdir(mode=0o700)
    try:
        yield output
    except BaseException:
        rmtree(output)
        raise


def write_object(output, data):
    receipt = {"sha256": digest(data), "byteSize": len(data)}
    target = output / f"{receipt['sha256']}.json"
    if not target.exists():
        descriptor = os.open(target, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)
        with os.fdopen(descriptor, "wb") as stream:
            stream.write(data)
    return receipt


def json_array(rows):
    return b"[" + b",".join(rows) + b"]"


def outline_chunks(headings):
    rows, size = [], 1
    for heading in headings:
        kind = heading["kind"]
        require(kind in {"volume", "book", "chapter"}, "Invalid outline heading")
        expected = {"kind", "id", "title", "bookId"} if kind == "chapter" else {"kind", "id", "title"}
        require(set(heading) == expected, "Unexpected outline fields")
        data = encode(heading)
        require(len(data) + 2 <= OUTLINE_BYTES, "Outline heading exceeds its byte limit")
        if len(rows) >= ROWS_PER_SHARD or size + len(data) + 1 > OUTLINE_BYTES:
            yield rows
            rows, size = [], 1
        rows.append(data)
        size += len(data) + 1
    if rows:
        yield rows


def pass_rows(rows, seen, *, arabic):
    canonical_ids, source_ids = seen
    required = PASSAGE_FIELDS | {"bookId", "grades"} if arabic else PASSAGE_FIELDS
    permitted = required | {"publisherDetails"}
    if arabic:
        permitted.add("chapterId")
    for row in rows:
        require(required <= row.keys() <= permitted, "Unexpected or missing passage fields")
        require(isinstance(row["text"], str) and row["text"].strip() and "\x00" not in row["text"],
                "Invalid passage text")
        canonical_id, source_id = row["canonicalId"], row["sourceRecordId"]
        require(isinstance(canonical_id, str) and STABLE_ID.fullmatch(canonical_id),
                "Invalid canonical passage ID")
        require(isinstance(source_id, str) and source_id.strip() and "\x00" not in source_id,
                "Missing publisher passage ID")
        require(canonical_id not in canonical_ids and source_id not in source_ids, "Duplicate passage identity")
        canonical_ids.add(canonical_id)
        source_ids.add(source_id)
        yield row


def write_passage_shard(output, volume_id, pack, index):
    return {
        "volumeId": volume_id, "count": len(pack),
        "pack": write_object(output, json_array(pack)),
        "index": write_object(output, json_array(index)),
    }


def passage_shards(volume_id, rows, output):
    pack, index, pack_size, index_size = [], [], 1, 1

    for row in rows:
        record = encode(row)
        require(len(record) <= RECORD_BYTES, "Passage record exceeds its byte limit")
        entry = {
            "canonicalId": row["canonicalId"], "offset": pack_size,
            "byteSize": len(record), "sha256": digest(record),
        }
        pointer = encode(entry)
        if len(pack) >= ROWS_PER_SHARD or pack_size + len(record) + 1 > PACK_BYTES or (
            index_size + len(pointer) + 1 > INDEX_BYTES
        ):
            yield write_passage_shard(output, volume_id, pack, index)
            pack, index, pack_size, index_size = [], [], 1, 1
            pointer = encode({**entry, "offset": 1})
        pack.append(record)
        index.append(pointer)
        pack_size += len(record) + 1
        index_size += len(pointer) + 1

    if pack:
        yield write_passage_shard(output, volume_id, pack, index)


def manifest_fields(source, collection_id, collection_name, min_app_version):
    require(isinstance(collection_id, str) and STABLE_ID.fullmatch(collection_id), "Invalid collection ID")
    require(isinstance(collection_name, str) and collection_name.strip(), "Missing collection name")
    require(re.fullmatch(r"[0-9]{1,4}\.[0-9]{1,4}\.[0-9]{1,4}", min_app_version), "Invalid minimum app version")
    edition = source["edition"]
    require(
        edition.keys() == {"editionId", "publisher", "sourceUrl", "revision", "snapshotSHA256"}
        and all(isinstance(value, str) and value.strip() for value in edition.values())
        and STABLE_ID.fullmatch(edition["editionId"])
        and SHA256.fullmatch(edition["snapshotSHA256"]),
        "Missing or invalid publisher edition revision",
    )
    license_record = source["license"]
    require(license_record.keys() == {"sourceKey", "sourceName", "sourceUrl", "terms"} and all(
        isinstance(license_record[field], str) and license_record[field].strip()
        for field in ("sourceKey", "sourceName", "sourceUrl")
    ), "Missing or invalid license descriptor")
    terms = license_record["terms"]
    if terms["kind"] == "unverified":
        require(terms.keys() == {"kind"}, "Unexpected unverified license fields")
    else:
        flags = {"permitsDisplay", "permitsRedistribution", "permitsOfflineDistribution"}
        require(
            terms["kind"] == "verified"
            and terms.keys() == flags | {"kind", "licenseName", "licenseUrl", "verifiedAt"}
            and all(type(terms[field]) is bool for field in flags)
            and type(terms["verifiedAt"]) is int
            and 0 < terms["verifiedAt"] <= (1 << 53) - 1
            and all(isinstance(terms[field], str) and terms[field].strip() for field in ("licenseName", "licenseUrl")),
            "Invalid verified license descriptor",
        )
    return {
        "format": FORMAT, "schemaVersion": SCHEMA_VERSION, "collectionId": collection_id,
        "collectionName": collection_name, "edition": edition, "license": license_record,
        "minAppVersion": min_app_version,
    }


def finish_manifest(output, manifest):
    data = encode(manifest)
    require(0 < len(manifest["shards"]) <= SHARDS_PER_LAYER, "Invalid number of passage shards")
    require(len(data) <= MANIFEST_BYTES, "Manifest exceeds its byte limit")
    write_object(output, data)
    return manifest


def arabic_content_digest(manifest):
    fields = {key: manifest[key] for key in ("collectionId", "edition", "outline", "schemaVersion", "shards")}
    if "passageOrder" in manifest:
        fields["passageOrder"] = manifest["passageOrder"]
    return digest(encode(fields))


def build_arabic(source, output, *, collection_id, collection_name, min_app_version):
    manifest = manifest_fields(source, collection_id, collection_name, min_app_version)
    if "passageOrder" in source:
        require(source["passageOrder"] == "source", "Unknown Arabic passage order")
        manifest["passageOrder"] = source["passageOrder"]
    volumes = source["volumes"]
    seen_passages = set(), set()
    outline, shards, count, volume_ids = [], [], 0, set()
    with private_output(output) as directory:
        for volume in volumes:
            require(volume.keys() == {"id", "outline", "passages"}, "Unexpected volume fields")
            volume_id = volume["id"]
            require(isinstance(volume_id, str) and STABLE_ID.fullmatch(volume_id) and volume_id not in volume_ids,
                    "Invalid or duplicate volume ID")
            volume_ids.add(volume_id)
            if "passageOrder" in manifest:
                require(all(heading["kind"] != "chapter" for heading in volume["outline"]),
                        "Source passage order requires a book-only outline")
            for headings in outline_chunks(volume["outline"]):
                outline.append({
                    "volumeId": volume_id, "count": len(headings),
                    "object": write_object(directory, json_array(headings)),
                })
                require(len(outline) <= SHARDS_PER_LAYER, "Invalid number of outline shards")

            rows = pass_rows(volume["passages"], seen_passages, arabic=True)
            for shard in passage_shards(volume_id, rows, directory):
                shards.append({**shard, "firstPosition": count + 1})
                require(len(shards) <= SHARDS_PER_LAYER, "Invalid number of passage shards")
                count += shard["count"]

        require(outline, "Missing Arabic outline")
        return finish_manifest(directory, {
            **manifest, "kind": "base", "locale": "ar", "outline": outline,
            "shards": shards, "passageCount": count,
        })


def read_object(path, expected_sha, max_size, expected_size=None):
    require(SHA256.fullmatch(expected_sha), "Invalid object digest")
    with path.open("rb") as stream:
        data = stream.read(max_size + 1)
    require(len(data) <= max_size and (expected_size is None or len(data) == expected_size)
            and digest(data) == expected_sha, "Object differs from its immutable receipt")
    value = load_json(data)
    require(encode(value) == data, "Object is not canonical JSON")
    return value


def read_receipt(directory, receipt, limit):
    hash_value = receipt["sha256"]
    require(type(receipt["byteSize"]) is int and 0 < receipt["byteSize"] <= limit, "Invalid receipt size")
    return read_object(directory / f"{hash_value}.json", hash_value, limit, receipt["byteSize"])


def verified_passages(directory, shard, seen, *, arabic):
    pack = read_receipt(directory, shard["pack"], PACK_BYTES)
    index = read_receipt(directory, shard["index"], INDEX_BYTES)
    require(type(shard["count"]) is int and len(pack) == len(index) == shard["count"]
            and 0 < len(pack) <= ROWS_PER_SHARD, "Inconsistent passage shard")
    rows = pass_rows(pack, seen, arabic=arabic)
    position = 1
    for passage, indexed in zip(rows, index, strict=True):
        canonical_id = passage["canonicalId"]
        record = encode(passage)
        require(
            indexed["canonicalId"] == canonical_id and type(indexed["offset"]) is int and indexed["offset"] == position
            and type(indexed["byteSize"]) is int and len(record) == indexed["byteSize"] and len(record) <= RECORD_BYTES
            and indexed["sha256"] == digest(record),
            "Passage differs from its indexed byte range",
        )
        position += len(record) + 1
    require(position == shard["pack"]["byteSize"], "Passage pack framing is invalid")
    return pack


def verified_shards(directory, manifest):
    arabic = manifest["kind"] == "base"
    require(0 < len(manifest["shards"]) <= SHARDS_PER_LAYER, "Invalid number of passage shards")
    seen = set(), set()
    count = 0
    for shard in manifest["shards"]:
        if arabic:
            require(type(shard["firstPosition"]) is int and shard["firstPosition"] == count + 1,
                    "Invalid Arabic shard position")
        rows = verified_passages(directory, shard, seen, arabic=arabic)
        count += len(rows)
        yield shard, rows
    require(type(manifest["passageCount"]) is int and count == manifest["passageCount"],
            "Published and verified passage counts differ")


def exact_translation_locale(locale):
    if not isinstance(locale, str) or len(locale) > 35:
        return False
    language, *parts = locale.split("-")
    if not re.fullmatch(r"[a-z]{2,3}", language) or language == "ar" or len(parts) > 7:
        return False
    for part in parts:
        if not re.fullmatch(r"[A-Za-z0-9]{2,8}", part):
            return False
        if part.isalpha():
            canonical = part.title() if len(part) == 4 else part.upper() if len(part) == 2 else part.lower()
        else:
            canonical = part.lower()
        if canonical != part:
            return False
    return True


def build_translation(source, arabic_manifest_path, output):
    arabic = read_object(arabic_manifest_path, arabic_manifest_path.stem, MANIFEST_BYTES)
    require(arabic["format"] == FORMAT and arabic["schemaVersion"] == SCHEMA_VERSION and arabic["kind"] == "base"
            and arabic["locale"] == "ar",
            "Expected a schema 3 Arabic manifest")
    arabic_digest = arabic_content_digest(arabic)
    require(source["arabicContentSHA256"] == arabic_digest, "Translation expects a different Arabic content digest")
    require(exact_translation_locale(source["locale"]), "Expected an exact canonical translation locale")
    manifest = manifest_fields(source, arabic["collectionId"], arabic["collectionName"], arabic["minAppVersion"])
    pending = {row["canonicalId"]: row for row in pass_rows(source["passages"], (set(), set()), arabic=False)}
    shards = []
    with private_output(output) as directory:
        for dependency, rows in verified_shards(arabic_manifest_path.parent, arabic):
            matched = [pending.pop(row["canonicalId"]) for row in rows if row["canonicalId"] in pending]
            for shard in passage_shards(dependency["volumeId"], matched, directory):
                shards.append({**shard, "arabicIndexSHA256": dependency["index"]["sha256"]})
                require(len(shards) <= SHARDS_PER_LAYER, "Invalid number of passage shards")

        require(not pending, "Translation references a passage outside the Arabic edition")
        return finish_manifest(directory, {
            **manifest, "kind": "pack", "locale": source["locale"], "arabicContentSHA256": arabic_digest,
            "shards": shards, "passageCount": sum(shard["count"] for shard in shards),
        })


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    modes = parser.add_subparsers(dest="mode", required=True)
    arabic = modes.add_parser("arabic", help="write Arabic outline, indexes and packs")
    arabic.add_argument("--collection-id", required=True)
    arabic.add_argument("--collection-name", required=True)
    arabic.add_argument("--min-app-version", required=True)
    translation = modes.add_parser("translation", help="write one sparse translation edition")
    translation.add_argument("--arabic-manifest", type=Path, required=True)
    for mode in (arabic, translation):
        mode.add_argument("source", type=Path, help="normalized private JSON input")
        mode.add_argument("output", type=Path, help="new directory outside all Git worktrees")
    args = parser.parse_args()

    try:
        source = load_json(args.source.read_bytes())
        if args.mode == "arabic":
            manifest = build_arabic(source, args.output, collection_id=args.collection_id,
                                    collection_name=args.collection_name, min_app_version=args.min_app_version)
            arabic_digest = arabic_content_digest(manifest)
        else:
            manifest = build_translation(source, args.arabic_manifest, args.output)
            arabic_digest = manifest["arabicContentSHA256"]
    except (OSError, ValueError, KeyError, TypeError, AttributeError) as error:
        parser.exit(1, f"Corpus ingestion failed. {error}\n")

    data = encode(manifest)
    print(json.dumps({
        "manifest": {"sha256": digest(data), "byteSize": len(data)},
        "arabicContentSHA256": arabic_digest,
        "passageCount": manifest["passageCount"],
    }))


if __name__ == "__main__":
    main()
