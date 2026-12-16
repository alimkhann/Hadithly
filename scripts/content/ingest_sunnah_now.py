"""Prepare schema 3 migration candidates from the seven pinned HAD-41 archives."""

import argparse
import json
from io import BytesIO
from pathlib import Path
from zipfile import ZipFile

from ingest import digest, encode
from ingest_layered import (
    arabic_content_digest,
    build_arabic,
    build_translation,
    private_output,
    require,
)

AUDIT = Path(__file__).resolve().parents[2] / "docs/evidence/HAD-41/coverage.json"
RELEASE = "https://github.com/sunnah-now/database/releases/download/v0.1.1"
COLLECTIONS = {
    "abu-dawood": ("abu-dawood", "Abu Dawood"),
    "bukhari": ("bukhari", "Sahih al-Bukhari"),
    "ibn-majah": ("ibn-majah", "Ibn Majah"),
    "mishkat-al-masabih": ("mishkat-al-masabih", "Mishkat al-Masabih"),
    "sahih-muslim": ("muslim", "Sahih Muslim"),
    "sunan-nasai": ("sunan-nasai", "Sunan an-Nasa'i"),
    "tirmidhi": ("tirmidhi", "Jami` at-Tirmidhi"),
}


def snapshot(path, pin):
    data = path.read_bytes()
    require(len(data) == pin["bytes"] and digest(data) == pin["sha256"],
            f"{path.name} differs from the HAD-41 archive pin")
    with ZipFile(BytesIO(data)) as archive:
        rows = json.loads(archive.read(f"{path.stem}/hadith.json"))
    require(isinstance(rows, list) and rows, "Missing publisher passages")
    return rows


def describe(slug, locale, pin):
    edition = f"sunnah-now-{slug}-{locale}"
    return {
        "edition": {
            "editionId": edition, "publisher": "Sunnah.now", "sourceUrl": pin["url"],
            "revision": "v0.1.1", "snapshotSHA256": pin["sha256"],
        },
        "license": {
            "sourceKey": edition, "sourceName": "Sunnah.now", "sourceUrl": pin["url"],
            "terms": {"kind": "unverified"},
        },
    }


def source_id(value):
    require(type(value) is int and value >= 0, "Invalid Sunnah.now numeric identifier")
    return str(value)


def passage_identity(slug, number):
    return {
        "canonicalId": f"sunnah-now-{slug}-{number}", "sourceRecordId": number,
        "printedNumbers": [{"scheme": "sunnah-now", "label": number}],
    }


def localized_passages(rows, slug, locale):
    source_locale = {"en": "en", "ur": "ur", "sq": "al"}[locale]
    translations, missing, narrator_bytes = [], [], {}
    for row in rows:
        if not row["language"]["ar"]["text"].strip():
            continue
        number = source_id(row["id"])
        language = row["language"].get(source_locale, {})
        body = language.get("text", "")
        if not body.strip():
            missing.append(number)
            continue
        narrator = language.get("narrator", "")
        if narrator.strip():
            narrator_bytes[number] = len(narrator.encode())
            body = f"{narrator}\n{body}"
        translations.append({**passage_identity(slug, number), "text": body})
    return translations, missing, narrator_bytes


def project(rows, slug, label, *, include_english):
    volumes, chapters, references, translations, blank_arabic, blank_english = [], {}, [], [], [], []
    seen_ids, seen_volumes = set(), set()
    current_volume = None
    for row in rows:
        number = source_id(row["id"])
        require(number not in seen_ids, f"Duplicate Sunnah.now passage ID in {slug}: {number}")
        seen_ids.add(number)
        metadata = row["metadata"]
        volume_number = source_id(metadata["volume"]["id"])
        chapter = metadata["chapter"]
        chapter_number = source_id(chapter["id"])
        volume_id = f"volume-{volume_number}"
        book_id = f"book-{volume_number}"
        chapter_id = f"volume-{volume_number}-chapter-{chapter_number}"
        if volume_id != current_volume:
            require(volume_id not in seen_volumes, f"Noncontiguous source volume in {slug}: {volume_number}")
            seen_volumes.add(volume_id)
            current_volume = volume_id
            volumes.append({"id": volume_id, "passages": [], "outline": [
                {"kind": "volume", "id": volume_id, "title": volume_number},
                {"kind": "book", "id": book_id, "title": label},
            ]})
        titles = {locale: value["text"] for locale, value in chapter["language"].items()}
        title = titles["ar"]
        require(title.strip(), f"Missing Arabic chapter title in {slug}: {chapter_id}")
        if chapter_id not in chapters:
            chapters[chapter_id] = {"arabic": title, "titles": {}}
            volumes[-1]["outline"].append({
                "kind": "chapter", "id": chapter_id, "title": title, "bookId": book_id,
            })
        require(chapters[chapter_id]["arabic"] == title, f"Conflicting Arabic headings in {slug}: {chapter_id}")
        for locale, localized_title in titles.items():
            chapters[chapter_id]["titles"].setdefault(locale, {}).setdefault(localized_title, []).append(number)
        text = row["language"]["ar"]["text"]
        if not text.strip():
            blank_arabic.append(number)
            continue
        identity = passage_identity(slug, number)
        volumes[-1]["passages"].append({
            **identity, "text": text, "bookId": book_id, "chapterId": chapter_id, "grades": [],
        })
        references.append({
            "address": {"kind": "legacy", "provider": "sunnah_now", "collectionSlug": slug,
                        "providerHadithId": number},
            "canonicalId": identity["canonicalId"],
        })
    if include_english:
        translations, blank_english, _ = localized_passages(rows, slug, "en")
    return volumes, chapters, references, translations, blank_arabic, blank_english


def build(source, output, min_app_version):
    pins = {item["file"]: item for item in json.loads(AUDIT.read_bytes())["source_artifacts"]
            if item["url"].startswith(RELEASE + "/")}
    receipt = {}
    with private_output(output) as directory:
        for stem, (slug, label) in COLLECTIONS.items():
            archive = source / f"{stem}.zip"
            pin = pins[archive.name]
            rows = snapshot(archive, pin)
            volumes, chapters, references, _, blank_arabic, _ = project(
                rows, slug, label, include_english=False)
            collection_dir = directory / slug
            collection_dir.mkdir(mode=0o700)
            arabic = build_arabic({**describe(slug, "ar", pin), "volumes": volumes},
                                  collection_dir / "ar", collection_id=slug, collection_name=label,
                                  min_app_version=min_app_version)
            arabic_sha = digest(encode(arabic))
            content_digest = arabic_content_digest(arabic)
            (collection_dir / "migration-candidates.json").write_bytes(encode({
                "snapshotSHA256": pin["sha256"], "arabicContentSHA256": content_digest, "references": references,
                "chapterTitles": {chapter: heading["titles"] for chapter, heading in chapters.items()},
            }))
            entry = {
                "sourceRows": len(rows), "volumeCount": len(volumes), "arabicPassages": arabic["passageCount"],
                "blankArabicRecords": blank_arabic, "arabicManifestSHA256": arabic_sha,
                "migrationCandidates": len(references),
            }
            entry["translations"] = {}
            for locale in ("en", "ur", "sq"):
                translations, gaps, narrator_bytes = localized_passages(rows, slug, locale)
                if not translations:
                    continue
                descriptor = describe(slug, locale, pin)
                pack = build_translation({
                    **descriptor, "locale": locale,
                    "arabicContentSHA256": content_digest, "passages": translations,
                }, collection_dir / "ar" / f"{arabic_sha}.json", collection_dir / locale)
                manifest_sha = digest(encode(pack))
                candidates = encode([
                    {
                        "collectionId": slug, "canonicalId": row["canonicalId"],
                        "arabicContentSHA256": content_digest,
                        "address": {
                            "kind": "edition", "collectionId": slug, "editionId": descriptor["edition"]["editionId"],
                            "snapshotSHA256": pin["sha256"], "sourceRecordId": row["sourceRecordId"],
                        },
                    }
                    for row in translations
                ])
                name = "english" if locale == "en" else locale
                (collection_dir / f"{name}-alignment-candidates.json").write_bytes(candidates)
                boundaries = encode({
                    "manifestSHA256": manifest_sha, "snapshotSHA256": pin["sha256"],
                    "narratorUTF8BytesBySourceId": narrator_bytes,
                })
                (collection_dir / locale / "narrators.json").write_bytes(boundaries)
                entry["translations"][locale] = {
                    "manifestSHA256": manifest_sha, "passages": pack["passageCount"], "missing": gaps,
                    "alignmentSHA256": digest(candidates), "narratorsSHA256": digest(boundaries),
                }
                if locale == "en":
                    entry.update({
                        "englishPassages": pack["passageCount"], "blankEnglishRecords": gaps,
                        "englishManifestSHA256": manifest_sha,
                    })
            receipt[slug] = entry
        (directory / "receipt.json").write_bytes(encode(receipt) + b"\n")
    return receipt


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="HAD-41 raw Sunnah.now archive directory")
    parser.add_argument("output", type=Path, help="new private directory outside all Git worktrees")
    parser.add_argument("--min-app-version", required=True)
    args = parser.parse_args()
    print(json.dumps(build(args.source, args.output, args.min_app_version), indent=2))


if __name__ == "__main__":
    main()
