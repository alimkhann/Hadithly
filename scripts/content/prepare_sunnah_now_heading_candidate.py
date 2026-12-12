"""Prepare private English title candidates without changing either Sunnah.now edition."""

import argparse
import json
import re
from pathlib import Path

from ingest import digest, encode
from ingest_layered import (
    FORMAT,
    MANIFEST_BYTES,
    OUTLINE_BYTES,
    ROWS_PER_SHARD,
    SCHEMA_VERSION,
    SHARDS_PER_LAYER,
    arabic_content_digest,
    load_json,
    private_output,
    read_object,
    require,
    write_object,
)
from ingest_sunnah_now import AUDIT, COLLECTIONS, RELEASE, describe, project, snapshot

FORMAT_CANDIDATE = "hadithly-private-chapter-title-candidate"
RECEIPT_BYTES = 8 * 1024 * 1024
TITLE_UNITS = 512
VERSION = re.compile(r"[0-9]{1,4}\.[0-9]{1,4}\.[0-9]{1,4}")


def verified_manifest(path, locale, pin):
    manifest = read_object(path, path.stem, MANIFEST_BYTES)
    require(
        (manifest.get("format"), manifest.get("schemaVersion"), manifest.get("collectionId"))
        == (FORMAT, SCHEMA_VERSION, "bukhari")
        and manifest.get("edition") == describe("bukhari", locale, pin)["edition"]
        and manifest.get("locale") == locale
        and manifest.get("kind") == ("base" if locale == "ar" else "pack"),
        "Candidate must use the exact pinned Sunnah.now Bukhari editions",
    )
    return manifest


def verified_receipt(path, expected_titles, content_digest, source_digest):
    with path.open("rb") as stream:
        data = stream.read(RECEIPT_BYTES + 1)
    require(len(data) <= RECEIPT_BYTES, "Migration receipt exceeds its byte limit")
    receipt = load_json(data)
    require(
        receipt.get("snapshotSHA256") == source_digest
        and receipt.get("arabicContentSHA256") == content_digest
        and receipt.get("chapterTitles") == expected_titles,
        "Chapter-title receipt differs from the pinned snapshot or Arabic content digest",
    )
    return digest(data)


def verified_outline(arabic, directory, volumes):
    expected = iter((v["id"], h) for v in volumes for h in v["outline"])
    shards = arabic.get("outline", [])
    require(0 < len(shards) <= SHARDS_PER_LAYER, "Invalid Arabic outline shard count")
    for shard in shards:
        receipt = shard["object"]
        headings = read_object(
            directory / f"{receipt['sha256']}.json", receipt["sha256"], OUTLINE_BYTES, receipt["byteSize"]
        )
        require(
            isinstance(headings, list) and 0 < len(headings) == shard["count"] <= ROWS_PER_SHARD,
            "Invalid Arabic heading row count",
        )
        volume = shard["volumeId"]
        for heading in headings:
            require((volume, heading) == next(expected, None), "Sealed Arabic heading differs from pinned source")
        yield volume, receipt["sha256"], headings
    require(next(expected, None) is None, "Sealed Arabic outline has missing source headings")


def prepare(archive, arabic_path, english_path, receipt_path, output, pin, *, compatible_client_version=None):
    require(archive.name == "bukhari.zip", "Expected the audited Bukhari archive")
    arabic = verified_manifest(arabic_path, "ar", pin)
    english = verified_manifest(english_path, "en", pin)
    content_digest = arabic_content_digest(arabic)
    require(english.get("arabicContentSHA256") == content_digest, "English pack targets another Arabic content digest")
    require("translatedOutline" not in english, "Expected the original English pack without translated headings")
    if compatible_client_version is not None:
        older = english["minAppVersion"]
        require(
            VERSION.fullmatch(compatible_client_version) and VERSION.fullmatch(older)
            and tuple(map(int, compatible_client_version.split("."))) > tuple(map(int, older.split("."))),
            "Choose a newer minimum app version that understands translated outlines",
        )
    slug, label = COLLECTIONS[archive.stem]
    volumes, chapters, _, _, _, _ = project(snapshot(archive, pin), slug, label, include_english=False)
    chapter_titles = {heading: entry["titles"] for heading, entry in chapters.items()}
    receipt_digest = verified_receipt(receipt_path, chapter_titles, content_digest, pin["sha256"])

    with private_output(output) as directory:
        metrics = {"eligibleEnglish": 0, "missingEnglish": 0, "ambiguousEnglish": 0}
        records = []
        for volume, outline_digest, headings in verified_outline(arabic, arabic_path.parent, volumes):
            titles = []
            for heading in headings:
                if heading["kind"] != "chapter":
                    continue
                options = [title for title in chapter_titles[heading["id"]].get("en", {}) if title.strip()]
                if len(options) != 1:
                    outcome = "missingEnglish" if not options else "ambiguousEnglish"
                    metrics[outcome] += 1
                    continue
                title, = options
                require("\x00" not in title and len(title.encode("utf-16-le")) // 2 <= TITLE_UNITS,
                        "Publisher title fails the display bounds")
                titles.append({"headingId": heading["id"], "title": title})
                metrics["eligibleEnglish"] += 1
            if not titles:
                continue
            data = encode(titles)
            require(len(data) <= OUTLINE_BYTES, "English candidate exceeds the outline shard byte limit")
            records.append({
                "volumeId": volume,
                "arabicOutlineSHA256": outline_digest,
                "count": len(titles),
                "object": write_object(directory, data),
            })

        require(sum(metrics.values()) == len(chapters), "Candidate title outcomes do not reconcile")
        coverage = {"chapterCount": len(chapters), **metrics}
        candidate = {
            "format": FORMAT_CANDIDATE, "version": 1, "locale": "en", "collectionId": slug,
            "snapshotSHA256": pin["sha256"], "sourceReceiptSHA256": receipt_digest,
            "arabicManifestSHA256": arabic_path.stem, "arabicContentSHA256": content_digest,
            "englishManifestSHA256": english_path.stem, "shards": records, "coverage": coverage,
        }
        audit = {
            "status": "private-candidate-not-activated",
            "candidate": write_object(directory, encode(candidate)),
            "candidateShardCount": len(records), **coverage,
        }
        if compatible_client_version is not None:
            require(records, "No eligible English chapter titles")
            manifest_data = encode({
                **english, "minAppVersion": compatible_client_version, "translatedOutline": records,
            })
            require(len(manifest_data) <= MANIFEST_BYTES, "Extended English manifest exceeds its byte limit")
            audit["englishPackCandidate"] = write_object(directory, manifest_data)
        (directory / "audit.json").write_bytes(encode(audit) + b"\n")
    return audit


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    parser.add_argument("arabic_manifest", type=Path)
    parser.add_argument("english_manifest", type=Path)
    parser.add_argument("migration_receipt", type=Path)
    parser.add_argument("output", type=Path, help="New private directory outside all Git worktrees")
    parser.add_argument("--compatible-client-version",
                        help="Also write a separate unsigned-for-staging English manifest for this newer app version")
    args = parser.parse_args()
    pin = next(
        entry for entry in json.loads(AUDIT.read_bytes())["source_artifacts"]
        if entry["url"] == f"{RELEASE}/bukhari.zip"
    )
    print(json.dumps(prepare(
        args.archive, args.arabic_manifest, args.english_manifest, args.migration_receipt, args.output, pin,
        compatible_client_version=args.compatible_client_version,
    ), indent=2))


if __name__ == "__main__":
    main()
