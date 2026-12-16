import argparse
import json
import re
import shutil
import tempfile
from pathlib import Path

from ingest import encode
from ingest_hadeethenc_layered import build_layers, layer_source
from ingest_layered import (
    MANIFEST_BYTES,
    OUTLINE_BYTES,
    SHA256,
    read_object,
    read_receipt,
    require,
    verified_shards,
)
from monitor_hadeethenc import FETCH_FAILURES, compare_revision, release_pins, valid_url


def verify(directory, sources):
    inventory = json.loads((directory / "inventory.json").read_bytes())
    require(inventory["sources"] == sources and not inventory["quarantine"], "Unresolved source quarantine")
    for locale, source in sources.items():
        edition = inventory["editions"][locale]
        path = directory / edition["manifest"]
        manifest = read_object(path, path.stem, MANIFEST_BYTES)
        require(manifest["edition"] == layer_source(locale, source)["edition"] and manifest["locale"] == locale,
                "Publisher identity changed")
        for shard in manifest.get("outline", []):
            rows = read_receipt(path.parent, shard["object"], OUTLINE_BYTES)
            require(len(rows) == shard["count"], "Unexpected outline count")
        for _, rows in verified_shards(path.parent, manifest):
            for row in rows:
                details = row["publisherDetails"]
                require(details["attribution"].strip() and details["sourceUrl"] ==
                        f"https://hadeethenc.com/{locale}/browse/hadith/{row['sourceRecordId']}",
                        "Missing attribution or incorrect publisher identity")
    return inventory["editions"]


def revision(version):
    require(re.fullmatch(r"v[0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6}", version), "Expected vMAJOR.MINOR.PATCH")
    return tuple(map(int, version[1:].split(".")))


def check_replay(output, destination):
    require(not destination.is_symlink(), "Invalid staging directory")
    for path in output.rglob("*"):
        stored = destination / path.relative_to(output)
        require(not stored.is_symlink(), "Invalid staged artifact")
        if path.is_file():
            require(stored.stat().st_size == path.stat().st_size and stored.read_bytes() == path.read_bytes(),
                    "Staged artifacts differ from the verified build")


def stage(root, baseline, locale, snapshot, version):
    pins = release_pins()
    require(locale in pins and valid_url(pins[locale]["url"], locale) and SHA256.fullmatch(snapshot),
            "Expected an exact monitored locale and digest")
    pin = pins[locale]
    require(revision(version) > revision(pin["version"]),
            "Supply the reviewed publisher revision")
    directory = root / locale
    require(not directory.is_symlink(), "Invalid observation directory")
    observation = json.loads((directory / "observation.json").read_bytes())
    require(observation["status"] == "review-required" and observation["locale"] == locale
            and observation["url"] == pin["url"] and observation["pinSHA256"] == pin["sha256"]
            and observation["sha256"] == snapshot != pin["sha256"]
            and observation["databaseVerified"] is True and observation["editionColumnsVerified"] is True,
            "Observation differs from the reviewed snapshot")
    archive = directory / f"{snapshot}.sqlite.zip"
    require(not archive.is_symlink(), "Invalid candidate archive")
    candidate = {**pin, "version": version, "sha256": snapshot, "bytes": observation["bytes"]}
    changes = compare_revision(locale, baseline, pin, archive, candidate)
    require(not changes["removed"] and not changes["regressed"], "Review withdrawals and older revisions")
    require(changes["added"] or changes["changed"], "No current record changes")
    sources = {"ar": pins["ar"], locale: candidate}
    with tempfile.TemporaryDirectory(dir=directory) as temporary:
        work = Path(temporary)
        for language, source in sources.items():
            path = archive if language == locale else baseline / source["file"]
            shutil.copyfile(path, work / source["file"])
        output = work / "layers"
        build_layers(work, output, sources, sources.keys() - {"ar"})
        editions = verify(output, sources)
        (output / "changes.json").write_bytes(encode(changes))
        destination = directory / snapshot
        if destination.exists():
            check_replay(output, destination)
        else:
            output.rename(destination)
    return {"status": "review-required", "locale": locale, "sha256": snapshot, "version": version,
            "manifest": editions[locale]["manifest"], "passages": editions[locale]["passages"],
            "added": len(changes["added"]), "changed": len(changes["changed"])}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description="Prepare one reviewed snapshot locally without issuing a grant")
    parser.add_argument("output", type=Path)
    parser.add_argument("--baseline-dir", type=Path, required=True)
    parser.add_argument("--locale", required=True)
    parser.add_argument("--snapshot", required=True)
    parser.add_argument("--version", required=True)
    args = parser.parse_args()
    try:
        print(json.dumps(stage(args.output.resolve(), args.baseline_dir, args.locale, args.snapshot, args.version)))
    except (*FETCH_FAILURES, AttributeError):
        parser.error("Keep the active release. Check the observation, version, source diff, attribution and alignment.")
