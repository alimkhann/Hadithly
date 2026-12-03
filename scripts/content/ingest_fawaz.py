"""Build private layered Fawaz artifacts from the pinned HAD-41 snapshot."""

import argparse
import json
import runpy
from decimal import Decimal
from pathlib import Path

from ingest import digest, encode
from ingest_layered import (
    arabic_content_digest,
    build_arabic,
    build_translation,
    private_output,
    require,
)

PREVIEW_TOOL = Path(__file__).resolve().parents[2] / "ios/FawazPreview/Tools/make_preview.py"


def layer_descriptor(edition, revision, path):
    source_url = f"https://github.com/fawazahmed0/hadith-api/blob/{revision}/editions/{path.name}"
    return {
        "edition": {
            "editionId": edition,
            "publisher": "Fawaz Hadith API",
            "sourceUrl": source_url,
            "revision": revision,
            "snapshotSHA256": digest(path.read_bytes()),
        },
        "license": {
            "sourceKey": f"fawaz-{edition}",
            "sourceName": "Fawaz Hadith API",
            "sourceUrl": source_url,
            "terms": {"kind": "unverified"},
        },
    }


def identities(edition, record):
    number = str(record["hadithnumber"])
    identifiers = [{"scheme": "fawaz", "label": number}]
    if record.get("arabicnumber") is not None:
        identifiers.append({"scheme": "fawaz-arabic", "label": str(record["arabicnumber"])})
    reference = record["reference"]
    identifiers.append({"scheme": f"fawaz-book-{reference['book']}", "label": str(reference["hadith"])})
    return {
        "canonicalId": "fawaz-" + digest(encode([edition, number])),
        "sourceRecordId": number,
        "text": record["text"],
        "printedNumbers": identifiers,
    }


def load_edition(pinned, code):
    path = pinned[f"editions/{code}.min.json"]
    data = json.loads(path.read_text(), parse_float=Decimal)
    records = data["hadiths"]
    require(len({str(row["hadithnumber"]) for row in records}) == len(records), "Duplicate Fawaz record ID")
    return path, data


def text_issue(text):
    if "\0" in text:
        return "null_character"
    if "\ufffd" in text:
        return "replacement_character"
    return None


def arabic_projection(code, revision, path, data):
    descriptor = layer_descriptor(code, revision, path)
    sections = data["metadata"]["sections"]
    outline = [{"kind": "volume", "id": "edition", "title": "Fawaz edition"}]
    outline.extend(
        {"kind": "book", "id": f"book-{book}", "title": title if title.strip() else f"Book {book}"}
        for book, title in sorted(sections.items(), key=lambda item: int(item[0]))
    )
    rows = []
    for record in data["hadiths"]:
        if not record["text"].strip() or text_issue(record["text"]):
            continue
        book = record["reference"]["book"]
        require(str(book) in sections, "Fawaz passage references an undeclared book")
        grades = [
            {"grade": "unknown", "label": item["grade"], "authority": item["name"],
             "sourceUrl": descriptor["edition"]["sourceUrl"]}
            for item in record.get("grades", [])
            if item["name"].strip() and item["grade"].strip()
        ]
        rows.append({**identities(code, record), "bookId": f"book-{book}", "grades": grades})
    return {**descriptor, "passageOrder": "source",
            "volumes": [{"id": "edition", "outline": outline, "passages": rows}]}


def write_reviewed_translation(output, review_path, pinned, edition_metadata, arabic, quarantine, revision):
    review = json.loads(review_path.read_bytes())
    require(set(review) == {"arabicEdition", "translationEdition", "arabicSnapshotSHA256",
                           "translationSnapshotSHA256", "matches"}, "Invalid Fawaz review")
    arabic_code, translation_code = review["arabicEdition"], review["translationEdition"]
    projection, manifest, name = arabic[arabic_code]
    collection, locale = edition_metadata[translation_code]
    require(collection == edition_metadata[arabic_code][0] and locale != "ar", "Wrong translation collection or locale")
    base_rows = {r["sourceRecordId"]: r["canonicalId"] for r in projection["volumes"][0]["passages"]}
    path, data = load_edition(pinned, translation_code)
    descriptor = layer_descriptor(translation_code, revision, path)
    require(review["arabicSnapshotSHA256"] == projection["edition"]["snapshotSHA256"]
            and review["translationSnapshotSHA256"] == descriptor["edition"]["snapshotSHA256"],
            "Fawaz alignment review is for a different snapshot")
    translation_rows = {str(r["hadithnumber"]): r for r in data["hadiths"] if r["text"].strip()}
    ordered, omitted = [], []
    for match in review["matches"]:
        require(set(match) == {"arabicSourceRecordId", "translationSourceRecordId"}, "Invalid Fawaz match")
        arabic_id, translation_id = match["arabicSourceRecordId"], match["translationSourceRecordId"]
        require((arabic_id in base_rows or arabic_id in quarantine[arabic_code])
                and translation_id in translation_rows, "Fawaz match has an unknown or blank row")
        if arabic_id in quarantine[arabic_code] or translation_id in quarantine[translation_code]:
            omitted.append(match)
            continue
        row = identities(translation_code, translation_rows[translation_id])
        ordered.append({**row, "canonicalId": base_rows[arabic_id]})
    receipt = {"edition": translation_code, "locale": locale, "quarantinedMatches": omitted}
    if not ordered:
        return {**receipt, "passages": 0, "manifest": None}
    target = {**descriptor, "locale": locale,
              "arabicContentSHA256": arabic_content_digest(manifest), "passages": ordered}
    directory = f"{arabic_code}-{translation_code}"
    result = build_translation(target, output / arabic_code / name, output / directory)
    return {**receipt, "passages": result["passageCount"],
            "manifest": f"{directory}/{digest(encode(result))}.json"}


def build(source, output, reviews=()):
    preview = runpy.run_path(str(PREVIEW_TOOL))
    revision, languages = preview["SNAPSHOT"], preview["LANGUAGES"]
    pinned = preview["load_receipt"](source)
    catalog = json.loads(pinned["editions.json"].read_bytes())
    edition_metadata, quarantine = {}, {}
    inventory, arabic = [], {}
    with private_output(output) as directory:
        for slug, collection in sorted(catalog.items()):
            for entry in collection["collection"]:
                code = entry["name"]
                path, data = load_edition(pinned, code)
                locale = languages[code.split("-", 1)[0]]
                records = data["hadiths"]
                edition_metadata[code] = (slug, locale)
                quarantine[code] = {str(record["hadithnumber"]): issue
                                    for record in records if (issue := text_issue(record["text"]))}
                manifest_receipt = None
                if locale == "ar":
                    projection = arabic_projection(code, revision, path, data)
                    manifest = build_arabic(projection, directory / code,
                                            collection_id=f"fawaz-{code}",
                                            collection_name=collection["name"], min_app_version="0.1.0")
                    name = digest(encode(manifest)) + ".json"
                    arabic[code] = (projection, manifest, name)
                    manifest_receipt = {"path": f"{code}/{name}", "passages": manifest["passageCount"]}
                inventory.append({
                    "collection": slug, "edition": code, "locale": locale, "rows": len(records),
                    "blank": sum(not r["text"].strip() for r in records), "snapshotSHA256": digest(path.read_bytes()),
                    "quarantinedSourceRecords": quarantine[code],
                    "credits": {name: entry[name] for name in ("author", "source", "comments")},
                    "sourceSections": data["metadata"]["sections"], "arabicManifest": manifest_receipt,
                })
        translated = [write_reviewed_translation(directory, p, pinned, edition_metadata, arabic, quarantine, revision)
                      for p in reviews]
        receipt = {"revision": revision, "sourceEditions": inventory, "reviewedTranslations": translated}
        (directory / "fawaz-inventory.json").write_bytes(encode(receipt) + b"\n")
    return receipt


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="pinned HAD-41 raw/fawaz directory")
    parser.add_argument("output", type=Path, help="new private directory outside Git")
    parser.add_argument("--review", type=Path, action="append", default=[])
    args = parser.parse_args()
    receipt = build(args.source, args.output, args.review)
    editions = receipt["sourceEditions"]
    print(json.dumps({"editions": len(editions), "collections": len({r["collection"] for r in editions}),
                      "arabicLayers": sum(r["arabicManifest"] is not None for r in editions),
                      "reviewedTranslations": len(receipt["reviewedTranslations"])}))


if __name__ == "__main__":
    main()
