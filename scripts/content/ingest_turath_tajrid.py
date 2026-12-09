"""Seal the numbered passages in Turath's pinned Tajrid edition."""

import argparse
import re
from collections import defaultdict
from pathlib import Path

from ingest import digest, encode
from ingest_layered import build_arabic, load_json, private_output, require
from ingest_layered_search import build as build_search
from ingest_rowad_layered import AUDIT, packed_rows

COLLECTION = "turath-tajrid-96283"
SOURCE = "raw/turath-book-96283.json"
NUMBER_PREFIX = re.compile(r"^\s*(?:[0-9٠-٩]{1,4}\s*-\s*)+")
DIGITS = str.maketrans("٠١٢٣٤٥٦٧٨٩", "0123456789")
PUBLISHER = "Mu’assasat al-Risalah Nashirun / Turath"
EDITION = "Al-Zubaydi, edited by Hasan Abd al-Mun‘im Shalabi and Kisra Salih al-Ali, 1430 AH / 2009"
SUPPLEMENT = "هذا الحديث من زوائد الضياء الداغستاني وليس من أصل الزبيدي"
SUPPLEMENT_MARKUP = f'<span data-type="title">{SUPPLEMENT}</span>'
HEADING = re.compile(r'<span data-type="title" id=toc-(\d+)>(.*?)</span>')


def project(book, source_url):
    metadata, index = book["ً"], book["٘"]
    require(metadata["ٌ"] == 96283 and metadata["ٓ"] == "1.1", "Unexpected Tajrid edition")
    title = metadata["ٍ"]
    headings_at = defaultdict(list)
    for number, heading in enumerate(index["ٚ"], 1):
        require(heading["level"] in (1, 2) and heading["title"].strip(), "Invalid Tajrid heading")
        headings_at[heading["page"]].append((number, heading))
    labels_at = defaultdict(list)
    for label, page in index["numbers"].items():
        require(label.isascii() and label.isdecimal() and 1 <= page <= len(book["pages"]), "Invalid Tajrid index")
        labels_at[page].append(label)

    outline = [{"kind": "volume", "id": "edition", "title": title}]
    passages, held, editorial, supplements, headings = [], [], [], [], []
    book_id = chapter_id = None
    for position, page in enumerate(book["pages"], 1):
        raw = page["text"]
        titles = [(int(match[1]), match[2]) for match in HEADING.finditer(raw)]
        require([number for number, _ in titles] == [number for number, _ in headings_at[position]],
                f"Tajrid heading locations differ on page {position}")
        for (number, title), (_, heading) in zip(titles, headings_at[position], strict=True):
            headings.append({"sourcePage": position, "tocId": number, "sourceTitle": title,
                             "indexTitle": heading["title"]})
            if heading["level"] == 1:
                book_id, chapter_id = f"book-{number}", None
                outline.append({"kind": "book", "id": book_id, "title": title})
            else:
                require(book_id, "Tajrid chapter precedes its book")
                chapter_id = f"chapter-{number}"
                outline.append({"kind": "chapter", "id": chapter_id, "title": title, "bookId": book_id})
        labels = sorted(labels_at[position], key=int)
        if not labels:
            if raw.startswith("• ") and raw.endswith(SUPPLEMENT_MARKUP):
                text = raw[2:-len(SUPPLEMENT_MARKUP)].rstrip("\n")
                require(book_id and text.strip() and not re.search(r"[\x00\ufffd]|</?[a-zA-Z]+[\s>]", text),
                        f"Unrecognized Tajrid supplement on source page {position}")
                passage = {
                    "canonicalId": f"{COLLECTION}-supplement-p{position}", "sourceRecordId": f"page-{position}",
                    "text": text, "bookId": book_id, "grades": [], "printedNumbers": [],
                    "publisherDetails": {
                        "title": SUPPLEMENT, "explanation": "", "gradeLabel": "", "attribution": EDITION,
                        "reference": str(page["page"]), "sourceUrl": source_url, "categories": [],
                    },
                }
                if chapter_id is not None:
                    passage["chapterId"] = chapter_id
                passages.append(passage)
                supplements.append({"sourcePage": position, "sourceTextSHA256": digest(raw.encode()),
                                    "textSHA256": digest(text.encode())})
            elif raw.strip():
                require(not raw.startswith("•") and SUPPLEMENT not in raw, f"Unrecognized Tajrid marker on {position}")
                editorial.append({"sourcePage": position, "textSHA256": digest(raw.encode())})
            continue
        match = NUMBER_PREFIX.match(raw)
        printed = re.findall(r"[0-9٠-٩]+", match[0]) if match else []
        text = raw[match.end():] if match else ""
        if not (book_id and [number.translate(DIGITS) for number in printed] == labels and text.strip()) or re.search(
            r"[\x00\ufffd]|</?[a-zA-Z]+[\s>]|^\s*[0-9٠-٩]{1,4}\s*-", text, re.MULTILINE
        ):
            held.append({"sourcePage": position, "labels": labels, "textSHA256": digest(raw.encode())})
            continue
        references = [{"scheme": "turath-index", "label": label} for label in labels]
        references.extend({"scheme": "tajrid-print", "label": label} for label in printed)
        passage = {
            "canonicalId": f"{COLLECTION}-{labels[0]}",
            "sourceRecordId": f"page-{position}", "text": text, "bookId": book_id, "grades": [],
            "printedNumbers": references,
            "publisherDetails": {
                "title": "", "explanation": "", "gradeLabel": "", "attribution": EDITION,
                "reference": str(page["page"]), "sourceUrl": source_url, "categories": [],
            },
        }
        if chapter_id is not None:
            passage["chapterId"] = chapter_id
        passages.append(passage)

    covered = sum(len(row["printedNumbers"]) // 2 for row in passages)
    require(covered + sum(len(row["labels"]) for row in held) == len(index["numbers"]), "Unaccounted Tajrid labels")
    return metadata["ٍ"], {"id": "edition", "outline": outline, "passages": passages}, {
        "indexedLabelsCovered": covered, "quarantined": held, "editorialPages": editorial,
        "unnumberedSupplementPassages": supplements, "sourceHeadings": headings,
    }


def build(source, output):
    coverage = load_json((AUDIT / "coverage.json").read_bytes())
    upstream = next(row for row in coverage["sources"] if row["id"] == "turath")
    pin = next(row for row in upstream["artifacts"] if row["path"] == SOURCE)
    content = (source / SOURCE).read_bytes()
    require(len(content) == pin["bytes"] and digest(content) == pin["sha256"], "Tajrid source snapshot changed")
    title, volume, evidence = project(load_json(content), pin["url"])
    with private_output(output) as directory:
        layer = directory / "ar"
        manifest = build_arabic({
            "edition": {
                "editionId": COLLECTION, "publisher": PUBLISHER, "sourceUrl": pin["url"],
                "revision": "Turath 1.1, Dar al-Risalah 1430 AH / 2009", "snapshotSHA256": pin["sha256"],
            },
            "license": {
                "sourceKey": COLLECTION, "sourceName": PUBLISHER, "sourceUrl": pin["url"],
                "terms": {"kind": "unverified"},
            },
            "volumes": [volume],
        }, layer, collection_id=COLLECTION, collection_name=title, min_app_version="0.1.0")
        sha = digest(encode(manifest))
        require(list(packed_rows(manifest, layer)) == volume["passages"], "Tajrid readback changed publisher material")
        receipt = {
            "source": pin, "editionCredit": EDITION, "manifestSHA256": sha, "passages": manifest["passageCount"],
            **evidence,
            "search": build_search(layer / f"{sha}.json", directory / "ar-search"),
        }
        (directory / "receipt.json").write_bytes(encode(receipt) + b"\n")
        return receipt


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    receipt = build(args.source, args.output)
    print(encode({field: receipt[field] for field in ("passages", "manifestSHA256", "indexedLabelsCovered")}).decode())


if __name__ == "__main__":
    main()
