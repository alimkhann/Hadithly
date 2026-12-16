"""Build exact-locale layers from the existing HAD-41 archive pins."""

import argparse
import json
from pathlib import Path
from uuid import uuid5

from ingest import (
    GRADES,
    HERE,
    IDENTITY_NAMESPACE,
    IDENTITY_REGISTER,
    SCALE_CONFIG,
    HadeethEnc,
    digest,
    encode,
)
from ingest_layered import (
    arabic_content_digest,
    build_arabic,
    build_translation,
    private_output,
    require,
)

AUDIT = HERE.parents[1] / "docs/evidence/HAD-41/coverage.json"
COLLECTION_ID = "hadeethenc-pilot"
SOURCE = "HadeethEnc.com"
TERMS = "https://hadeethenc.com/en/home"
HELD_LOCALES = {"pa": "Punjabi SQLite and CSV revisions differ. Reconcile the edition before using it."}


def publisher_details(edition):
    raw = edition["fields"]
    details = {
        "title": raw["title"], "explanation": raw["explanation"],
        "gradeLabel": raw["grade"], "attribution": raw["attribution"],
        "sourceUrl": edition["source"]["url"], "sourceOrder": raw["tarteeb"],
        "arabicRevision": raw["version"] if "version" in raw else raw["ar_version"],
        "categories": [{
            "id": item["id"], "title": item["title"],
            **({"parentId": item["parent_id"]} if item["parent_id"] is not None else {}),
            **({"order": item["num"]} if item["num"] is not None else {}),
        } for item in edition["categories"]],
    }
    for key, field in (
        ("hints", "hints"), ("words_meanings", "wordMeanings"), ("reference", "reference"),
        ("title_clean", "normalizedTitle"), ("hadeeth_clean", "normalizedText"),
        ("explanation_clean", "normalizedExplanation"), ("current", "sourceCurrentFlag"),
    ):
        if raw.get(key) is not None:
            details[field] = raw[key]
    return details


def layer_source(locale, pin):
    return {
        "edition": {
            "editionId": f"hadeethenc-{locale}", "publisher": SOURCE, "sourceUrl": pin["url"],
            "revision": pin["version"], "snapshotSHA256": pin["sha256"],
        },
        "license": {"sourceKey": f"hadeethenc-layered-{locale}", "sourceName": SOURCE,
                    "sourceUrl": TERMS, "terms": {"kind": "unverified"}},
    }


def passage(number, canonical_id, text, edition):
    require("\0" not in text and "\ufffd" not in text, "Malformed publisher text")
    return {"canonicalId": canonical_id, "sourceRecordId": number, "text": text,
            "printedNumbers": [{"scheme": "hadeethenc", "label": number}],
            "publisherDetails": publisher_details(edition)}


def build(raw, output, *, selected=()):
    audit = json.loads(AUDIT.read_bytes())
    known = json.loads((HERE / "hadeethenc-pilot.json").read_bytes())["sources"]
    promotion = json.loads(SCALE_CONFIG.read_bytes())
    revisions = {locale: spec["version"] for locale, spec in (known | promotion["additionalSources"]).items()}
    receipts = {item["file"]: item for item in audit["source_artifacts"]
                if item["url"].startswith("https://hadeethenc.com/downloads/sqlite/")}
    sources = {
        locale: {**receipts[f"{locale}.sqlite.zip"],
                 "version": revisions.get(locale, f"archive-{audit['snapshot_date_almaty'][:10]}")}
        for locale in audit["hadeethenc_catalog_locales"]
    }
    require(all(locale in sources and locale != "ar" for locale in selected), "Unknown translation locale")
    locales = sorted(set(selected) or (sources.keys() - {"ar"}))
    return build_layers(raw, output, sources, locales)


def build_layers(raw, output, sources, locales):
    promotion = json.loads(SCALE_CONFIG.read_bytes())
    adapter = HadeethEnc(raw, {"ar": sources["ar"]})
    arabic_source = adapter.rows["ar"][0]
    identities = json.loads(IDENTITY_REGISTER.read_bytes())
    for number in sorted(arabic_source, key=int):
        identities.setdefault(number, str(uuid5(IDENTITY_NAMESPACE, f"hadeethenc:encyclopedia:{number}")))
    rows, quarantine, headings = [], [], {"volume": "الموسوعة"}
    for number, canonical_id in identities.items():
        try:
            original, editions = adapter.editions(number)
            arabic = editions["ar"]
            entry = passage(number, canonical_id, original, arabic)
        except ValueError as error:
            quarantine.append({"locale": "ar", "number": number, "reason": str(error)})
            continue
        categories = arabic["categories"]
        if categories:
            first = categories[0]
            book_id = f"category-{first['id']}"
            require(headings.setdefault(book_id, first["title"]) == first["title"], "Source category identity changes")
        else:
            book_id = "uncategorized"
            headings.setdefault(book_id, "غير مصنف")
        raw_grade = arabic["fields"]["grade"]
        grades = []
        if len(raw_grade.encode("utf-16-le")) <= 256 and "\0" not in raw_grade:
            grades.append({"grade": GRADES.get(raw_grade, "unknown"), "label": raw_grade,
                           "authority": SOURCE, "sourceUrl": arabic["source"]["url"]})
        rows.append({
            **entry, "bookId": book_id, "grades": grades,
        })
    outline = [{"kind": "volume", "id": "volume", "title": headings.pop("volume")}]
    outline.extend({"kind": "book", "id": key, "title": title} for key, title in headings.items())
    counts = {}
    arabic_ids = {row["sourceRecordId"] for row in rows}
    with private_output(output) as directory:
        manifest = build_arabic({
            **layer_source("ar", sources["ar"]), "passageOrder": "source",
            "volumes": [{"id": "volume", "outline": outline, "passages": rows}],
        }, directory / "ar", collection_id=COLLECTION_ID, collection_name=promotion["collectionName"], min_app_version="0.1.0")
        arabic_path = directory / "ar" / f"{digest(encode(manifest))}.json"
        arabic_digest = arabic_content_digest(manifest)
        counts["ar"] = {"passages": manifest["passageCount"], "manifest": str(arabic_path.relative_to(directory))}
        for locale in locales:
            if locale in HELD_LOCALES:
                counts[locale] = {"passages": 0, "manifest": None, "hold": HELD_LOCALES[locale]}
                continue
            adapter.sources[locale] = sources[locale]
            adapter.rows[locale] = HadeethEnc.load(raw, locale, sources[locale])
            translations = []
            for number in adapter.rows[locale][0]:
                if number not in arabic_ids:
                    quarantine.append({"locale": locale, "number": number, "reason": "no usable current Arabic original"})
                    continue
                _, editions = adapter.editions(number, quarantine)
                edition = editions.get(locale)
                if edition is None:
                    continue
                try:
                    translations.append(passage(number, identities[number], edition["text"], edition))
                except ValueError as error:
                    quarantine.append({"locale": locale, "number": number, "reason": str(error)})
            adapter.rows.pop(locale)
            adapter.sources.pop(locale)
            counts[locale] = {"passages": 0, "manifest": None}
            if translations:
                pack = build_translation({
                    **layer_source(locale, sources[locale]), "locale": locale,
                    "arabicContentSHA256": arabic_digest, "passages": translations,
                }, arabic_path, directory / locale)
                counts[locale] = {"passages": pack["passageCount"], "manifest": f"{locale}/{digest(encode(pack))}.json"}
        (directory / "inventory.json").write_bytes(encode({
            "sources": sources, "editions": counts, "quarantine": quarantine,
            "arabicContentSHA256": arabic_digest,
        }) + b"\n")
    return counts


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("raw", type=Path, help="Pinned HAD-41 HadeethEnc downloads")
    parser.add_argument("output", type=Path, help="New private output directory")
    parser.add_argument("--locale", action="append", default=[])
    args = parser.parse_args()
    results = build(args.raw, args.output, selected=args.locale)
    print(json.dumps({"usableLocales": sum(bool(row["manifest"]) for row in results.values()),
                      "passages": sum(row["passages"] for row in results.values())}))
