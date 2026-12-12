"""Build a separate Rowad appendix from reviewed Arabic witnesses."""

import argparse
import runpy
from pathlib import Path

from ingest import digest, encode
from ingest_fawaz import PREVIEW_TOOL, load_edition
from ingest_layered import (
    arabic_content_digest,
    build_arabic,
    build_translation,
    load_json,
    private_output,
    require,
)
from ingest_layered_search import build as build_search
from ingest_rowad_layered import AUDIT, packed_rows

COLLECTION = "rowad-nawawi-appendix"
ROWAD = "Rowad Translation Center"
NUMBERING = "rowad-kk-forty"


def descriptor(edition, publisher, url, revision, snapshot):
    return {
        "edition": {
            "editionId": edition, "publisher": publisher, "sourceUrl": url,
            "revision": revision, "snapshotSHA256": snapshot,
        },
        "license": {
            "sourceKey": edition, "sourceName": publisher, "sourceUrl": url,
            "terms": {"kind": "unverified"},
        },
    }


def build(source, fawaz, review_path, review_sha256, output):
    data = review_path.read_bytes()
    require(digest(data) == review_sha256, "Rowad appendix review changed")
    review = load_json(data)
    inventory = load_json((AUDIT / "regional.json").read_bytes())
    rowad = next(item for item in inventory["sources"] if item["id"] == "islamhouse-rowad")
    html = next(item for item in rowad["artifacts"] if item["path"] == "raw/nawawi.html")
    require(review["rowadSnapshotSHA256"] == html["sha256"]
            == digest((source / html["path"]).read_bytes()), "Rowad HTML snapshot changed")
    extract = runpy.run_path(str(AUDIT / "extract_regional.py"))
    rows = {row["id"]: row for row in extract["nawawi_records"](source)
            if row["collection"] == "nawawi-forty-extension"}
    require(set(rows) == set(review["entries"]), "Review must account for every Rowad appendix entry")
    preview = runpy.run_path(str(PREVIEW_TOOL))
    revision = preview["SNAPSHOT"]
    require(revision == review["fawazRevision"], "Review refers to another Arabic source revision")
    pinned = preview["load_receipt"](fawaz)
    arabic, kazakh, lineage = [], [], {}
    for label, row in rows.items():
        decision = review["entries"][label]
        require(digest(row["text"].encode()) == decision["rowadTextSHA256"]
                and decision["evidence"].strip(), f"Rowad review does not match entry {label}")
        if decision["status"] == "held":
            continue
        require(decision["status"] == "matched", f"Unknown appendix decision at {label}")
        code = decision["arabicEdition"]
        require(code.startswith("ara-"), f"Invalid Arabic witness at appendix {label}")
        path, book = load_edition(pinned, code)
        source_id = decision["arabicSourceRecordId"]
        witness = next(record for record in book["hadiths"] if str(record["hadithnumber"]) == source_id)
        require(digest(witness["text"].encode()) == decision["arabicTextSHA256"]
                and str(witness["arabicnumber"]) == decision["arabicPrintedNumber"],
                f"Arabic witness changed for appendix {label}")
        canonical = f"{COLLECTION}-{label}"
        numbers = [{"scheme": NUMBERING, "label": label}]
        citations = [
            {"scheme": f"fawaz-{code}", "label": source_id},
            {"scheme": f"fawaz-arabic-{code}", "label": decision["arabicPrintedNumber"]},
        ]
        arabic.append({
            "canonicalId": canonical, "sourceRecordId": f"{code}/{source_id}", "text": witness["text"],
            "bookId": "appendix", "grades": [], "printedNumbers": [*numbers, *citations],
        })
        kazakh.append({
            "canonicalId": canonical, "sourceRecordId": label, "text": row["text"], "printedNumbers": numbers,
            "publisherDetails": {
                "title": row["chapter"], "explanation": "", "gradeLabel": "", "attribution": ROWAD,
                "sourceUrl": row["source_anchor"], "categories": [],
            },
        })
        url = f"https://github.com/fawazahmed0/hadith-api/blob/{revision}/editions/{path.name}"
        lineage[label] = {
            "arabicEdition": code, "arabicSourceRecordId": source_id, "arabicSourceUrl": url,
            "arabicPrintedNumber": decision["arabicPrintedNumber"],
            "arabicSnapshotSHA256": digest(path.read_bytes()), "arabicTextSHA256": decision["arabicTextSHA256"],
            "rowadAnchor": row["source_anchor"], "rowadTextSHA256": decision["rowadTextSHA256"],
        }
    require(arabic, "No reviewed appendix alignments")
    fawaz_url = f"https://github.com/fawazahmed0/hadith-api/tree/{revision}/editions"
    with private_output(output) as directory:
        base = build_arabic({
            **descriptor("rowad-appendix-arabic-witnesses", "Fawaz Hadith API", fawaz_url, revision,
                         digest(encode(lineage))),
            "volumes": [{
                "id": "appendix-volume",
                "outline": [
                    {"kind": "volume", "id": "appendix-volume", "title": "Rowad Forty Hadith Appendix"},
                    {"kind": "book", "id": "appendix", "title": "Appendix"},
                ],
                "passages": arabic,
            }],
        }, directory / "ar", collection_id=COLLECTION, collection_name="Rowad Forty Hadith Appendix",
            min_app_version="0.1.0")
        base_path = directory / "ar" / f"{digest(encode(base))}.json"
        translation = build_translation({
            **descriptor("rowad-kk-2020-appendix", ROWAD, html["url"], "2020-10-19", html["sha256"]),
            "locale": "kk", "arabicContentSHA256": arabic_content_digest(base), "passages": kazakh,
        }, base_path, directory / "kk")
        translation_path = directory / "kk" / f"{digest(encode(translation))}.json"
        require(list(packed_rows(base, base_path.parent)) == arabic
                and list(packed_rows(translation, translation_path.parent)) == kazakh,
                "Appendix readback differs from the reviewed source")
        result = {
            "arabicManifestSHA256": base_path.stem, "kazakhManifestSHA256": translation_path.stem,
            "rowadSnapshotSHA256": html["sha256"], "reviewSHA256": review_sha256,
            "entryLineage": lineage, "quarantined": [label for label in rows if label not in lineage],
            "arabicSearch": build_search(base_path, directory / "ar-search"),
            "kazakhSearch": build_search(translation_path, directory / "kk-search"),
        }
        (directory / "receipt.json").write_bytes(encode(result) + b"\n")
        return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for name in ("source", "fawaz", "review", "output"):
        parser.add_argument(f"--{name}", type=Path, required=True)
    parser.add_argument("--review-sha256", required=True)
    args = parser.parse_args()
    print(encode(build(args.source, args.fawaz, args.review, args.review_sha256, args.output)).decode())


if __name__ == "__main__":
    main()
