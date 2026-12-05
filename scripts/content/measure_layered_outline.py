"""Compare schema 3 Reader outline strategies on prepared Arabic editions."""

import argparse
import hashlib
import json
from collections import Counter
from pathlib import Path


def sha256(data):
    return hashlib.sha256(data).hexdigest()


def verified_object(manifest_path, receipt):
    digest = receipt["sha256"]
    data = manifest_path.with_name(digest + ".json").read_bytes()
    if len(data) != receipt["byteSize"] or sha256(data) != digest:
        raise ValueError(f"Installation object receipt mismatch: {digest}")
    return data


def installation_objects(manifest_path, manifest):
    receipts = [
        receipt
        for shard in manifest["shards"]
        for receipt in (shard["index"], shard["pack"])
    ]
    receipts.extend(shard["object"] for shard in manifest["outline"])
    verified = {}
    for receipt in receipts:
        digest = receipt["sha256"]
        size = receipt["byteSize"]
        if digest in verified:
            if verified[digest] != size:
                raise ValueError(f"Conflicting object sizes: {digest}")
            continue
        verified_object(manifest_path, receipt)
        verified[digest] = size
    return {
        "uniqueObjectCount": len(verified),
        "immutableObjectBytes": sum(verified.values()),
    }


def measure(manifest_path, parallelism, verify_installation=False):
    raw = manifest_path.read_bytes()
    manifest = json.loads(raw)
    digest = sha256(raw)
    if manifest_path.stem != digest or manifest["schemaVersion"] != 3 or manifest["kind"] != "base":
        raise ValueError(f"Expected a digest-addressed schema 3 Arabic manifest: {manifest_path}")

    counts = Counter()
    for shard in manifest["shards"]:
        counts[shard["volumeId"]] += shard["count"]

    first_shards = {}
    for shard in manifest["outline"]:
        first_shards.setdefault(shard["volumeId"], shard["object"])
    if not counts.keys() <= first_shards.keys():
        raise ValueError("A passage volume has no outline")

    summaries = []
    for key, receipt in first_shards.items():
        data = verified_object(manifest_path, receipt)
        heading = json.loads(data)[0]
        if heading["kind"] != "volume" or heading["id"] != key:
            raise ValueError(f"Missing opening heading in volume {key}")
        summaries.append({"volumeId": key, "title": heading["title"], "passages": counts[key]})

    opening = next(key for key in first_shards if counts[key])
    count = len(first_shards)
    result = {
        "manifestSHA256": digest,
        "passages": sum(counts.values()),
        "volumes": count,
        "manifestBytes": len(raw),
        "beforeSerialOutlineRequests": count,
        "beforeOutlineBodyBytes": sum(item["byteSize"] for item in first_shards.values()),
        "boundedParallelRequestWaves": (count + parallelism - 1) // parallelism,
        "candidateCompactSummaryBytes": len(
            json.dumps(summaries, ensure_ascii=False, separators=(",", ":")).encode("utf-8")
        ),
        "lazyOpeningOutlineRequests": 1,
        "lazyOpeningOutlineBodyBytes": first_shards[opening]["byteSize"],
    }
    if verify_installation:
        result["installation"] = installation_objects(manifest_path, manifest)
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("edition", nargs="+", help="NAME=/path/to/digest-addressed Arabic manifest JSON")
    parser.add_argument("--parallelism", type=int, default=4)
    parser.add_argument(
        "--verify-installation",
        action="store_true",
        help="Verify all objects and calculate the immutable install footprint",
    )
    args = parser.parse_args()
    if args.parallelism < 1:
        parser.error("--parallelism must be positive")
    editions = {}
    for argument in args.edition:
        name, separator, path = argument.partition("=")
        if not separator or not name or not path or name in editions:
            parser.error("every edition must have a unique NAME and path")
        editions[name] = measure(Path(path), args.parallelism, args.verify_installation)
    print(json.dumps({"parallelism": args.parallelism, "editions": editions}, indent=2))


if __name__ == "__main__":
    main()
