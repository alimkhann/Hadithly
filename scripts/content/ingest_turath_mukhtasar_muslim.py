"""Seal Turath's pinned al-Mundhiri edition with source page and note evidence."""

import argparse
import re
from collections import Counter, defaultdict
from pathlib import Path

from ingest import digest, encode
from ingest_layered import build_arabic, load_json, private_output, require
from ingest_layered_search import build as build_search
from ingest_rowad_layered import AUDIT, packed_rows
from ingest_turath_tajrid import DIGITS

COLLECTION = "turath-mukhtasar-muslim-17616"
SOURCE = "raw/turath-book-17616.json"
HEADING = re.compile(r"<span data-type='title' id=toc-(\d+)>(.*?)</span>([^\n]*)")
NUMBER = re.compile(r"^([0-9٠-٩]{1,4}(?:[ \t]+[بم])?)[ \t]*-[ \t]*")
NOTE = re.compile(r"^\(\^([0-9٠-٩]+)\)", re.MULTILINE)
NOTE_MARKER = re.compile(r"\(\^([0-9٠-٩]+)\)")
PUBLISHER = "Al-Maktab al-Islami / Turath"
FIRST_NUMBERED_SOURCE_PAGE, LAST_NUMBERED_SOURCE_PAGE = 20, 589
ATTRIBUTION = "Al-Mundhiri, edited by Muhammad Nasir al-Din al-Albani, 6th edition, 1407 AH / 1987"


def page_notes(footer, next_footer):
    starts = list(NOTE.finditer(footer))
    counts = Counter(note[1] for note in starts)
    notes = {}
    for i, note in enumerate(starts):
        end = starts[i + 1].start() if i + 1 < len(starts) else len(footer)
        text = footer[note.start():end].strip("\n")
        continued = text.endswith(" =")
        if continued:
            continuation = next_footer.lstrip("\n")
            require(continuation.startswith("= "), "Missing next page for publisher footnote")
            first_note = NOTE.search(continuation)
            tail = continuation[:first_note.start()] if first_note else continuation
            text += "\n" + tail.rstrip("\n")
        if counts[note[1]] == 1:
            notes[note[1]] = (text, continued)
    return notes


def project(source, source_url):
    metadata, index = source["ً"], source["٘"]
    require(metadata["ٌ"] == 17616 and metadata["ٓ"] == "2.0", "Unexpected Mukhtasar Muslim edition")
    indexed = index["numbers"]
    headings = index["ٚ"]
    outline = [{"kind": "volume", "id": "edition", "title": metadata["ٍ"]}]
    candidates, editorial, footers, receipts = [], [], [], []
    heading_ids = set()
    book_id = chapter_id = parent_heading = None
    current = None
    pages = source["pages"]
    sections = [page["text"].partition("\n_________") for page in pages]
    for position, (page, (body, separator, footer)) in enumerate(zip(pages, sections, strict=True), 1):
        notes = page_notes(footer, sections[position][2] if position < len(sections) else "")
        if separator:
            footers.append({"sourcePage": position, "text": separator + footer})
        if not FIRST_NUMBERED_SOURCE_PAGE <= position <= LAST_NUMBERED_SOURCE_PAGE:
            editorial.append({"sourcePage": position, "line": 1, "text": body})
            continue
        for line_number, line in enumerate(body.split("\n"), 1):
            heading = HEADING.fullmatch(line)
            if heading:
                number = int(heading[1])
                entry = headings[number - 1]
                require(entry["page"] == position and number not in heading_ids, "Heading source coordinates changed")
                heading_ids.add(number)
                current = None
                heading_id = f"toc-{number}"
                title = heading[2] + heading[3]
                if entry["level"] == 1:
                    book_id, chapter_id, parent_heading = heading_id, None, None
                    outline.append({"kind": "book", "id": book_id, "title": title})
                else:
                    require(entry["level"] in (2, 3) and book_id, "Invalid publisher chapter level")
                    chapter_id = heading_id
                    outline.append({"kind": "chapter", "id": chapter_id, "title": title, "bookId": book_id})
                    if entry["level"] == 2:
                        parent_heading = heading_id
                receipts.append({
                    "headingId": heading_id, "sourcePage": position, "sourceLine": line_number,
                    "level": entry["level"], "indexTitle": entry["title"], "sourceTitle": title,
                    "parentHeadingId": parent_heading if entry["level"] == 3 else None,
                })
                continue
            require(not ("<span" in line or "</span>" in line), "Unrecognized publisher heading markup")
            start = NUMBER.match(line)
            if start:
                require(book_id, "Numbered passage precedes its book")
                current = {
                    "number": start[1].translate(DIGITS), "printed": start[1], "book": book_id,
                    "chapter": chapter_id, "page": position, "line": line_number, "folio": page["page"],
                    "parts": [], "footnotes": {}, "unresolvedNotes": set(),
                }
                candidates.append(current)
                line = line[start.end():]
            if current is None:
                if line.strip():
                    editorial.append({"sourcePage": position, "line": line_number, "text": line})
                continue
            current["parts"].append((position, line_number, line))
            for marker in NOTE_MARKER.findall(line):
                if marker in notes:
                    current["footnotes"][(position, marker)] = notes[marker]
                else:
                    current["unresolvedNotes"].add((position, marker))

    by_label = defaultdict(list)
    for row in candidates:
        by_label[row["number"]].append(row)
    passages, locations = [], []
    for row in candidates:
        number, position, line = row["number"], row["page"], row["line"]
        text = "\n".join(part for _, _, part in row["parts"]).strip("\n")
        require(text.strip() and not re.search(r"[\x00\ufffd]", text), "Invalid publisher passage")
        printed = [{"scheme": "mukhtasar-print", "label": row["printed"]}]
        index_page = indexed.get(number)
        printed_on_index_page = [candidate for candidate in by_label[number] if candidate["page"] == index_page]
        if index_page is not None and (len(by_label[number]) == 1 or printed_on_index_page == [row]):
            printed.append({"scheme": "turath-index", "label": number})
        passage = {
            "canonicalId": f"{COLLECTION}-p{position}-l{line}", "sourceRecordId": f"p{position}-l{line}",
            "text": text, "bookId": row["book"], "grades": [], "printedNumbers": printed,
            "publisherDetails": {
                "title": "", "gradeLabel": "", "attribution": ATTRIBUTION, "reference": str(row["folio"]),
                "explanation": "\n\n".join(text for text, _ in row["footnotes"].values()),
                "sourceUrl": source_url, "categories": [],
            },
        }
        if row["chapter"] is not None:
            passage["chapterId"] = row["chapter"]
        passages.append(passage)
        locations.append({
            "sourceRecordId": passage["sourceRecordId"], "printedLabel": row["printed"], "indexPage": index_page,
            "sourcePages": sorted({p for p, _, _ in row["parts"]}), "sourceLine": line,
            "noteMarkers": [{"sourcePage": p, "marker": marker, "continuationSourcePage": p + 1 if continued else None}
                            for (p, marker), (_, continued) in row["footnotes"].items()],
            "unresolvedNoteMarkers": [{"sourcePage": p, "marker": marker} for p, marker in
                                      sorted(row["unresolvedNotes"])],
            "textSHA256": digest(text.encode()),
        })

    captured = {row["label"] for passage in passages for row in passage["printedNumbers"]
                if row["scheme"] == "turath-index"}
    evidence = {
        "passages": locations, "headings": receipts,
        "indexOnlyHeadings": [row for number, row in enumerate(headings, 1) if number not in heading_ids],
        "editorial": editorial, "pageFooters": footers,
        "unresolvedIndexLabels": [{"label": n, "sourcePage": indexed[n]} for n in indexed.keys() - captured],
        "duplicatePrintedLabels": {n: [row["page"] for row in rows] for n, rows in by_label.items() if len(rows) > 1},
        "indexDisagreements": [{"label": n, "indexPage": indexed[n], "printedPages": [row["page"] for row in rows]}
                              for n, rows in by_label.items() if n in indexed and indexed[n] not in
                              {row["page"] for row in rows}],
        "printOnlyLabels": [n for n in by_label if n not in indexed],
    }
    evidence["unresolvedIndexLabels"].sort(key=lambda row: int(row["label"]))
    return metadata["ٍ"], {"id": "edition", "outline": outline, "passages": passages}, evidence


def build(source, output):
    inventory = load_json((AUDIT / "coverage.json").read_bytes())
    turath = next(item for item in inventory["sources"] if item["id"] == "turath")
    pin = next(item for item in turath["artifacts"] if item["path"] == SOURCE)
    raw = (source / SOURCE).read_bytes()
    require(len(raw) == pin["bytes"] and digest(raw) == pin["sha256"], "Mukhtasar Muslim source snapshot changed")
    title, volume, evidence = project(load_json(raw), pin["url"])
    with private_output(output) as directory:
        layer = directory / "ar"
        manifest = build_arabic({
            "edition": {
                "editionId": COLLECTION, "publisher": PUBLISHER, "sourceUrl": pin["url"],
                "revision": "Turath 2.0, al-Maktab al-Islami 1407 AH / 1987", "snapshotSHA256": pin["sha256"],
            },
            "license": {
                "sourceKey": COLLECTION, "sourceName": PUBLISHER, "sourceUrl": pin["url"],
                "terms": {"kind": "unverified"},
            },
            "volumes": [volume],
        }, layer, collection_id=COLLECTION, collection_name=title, min_app_version="0.1.0")
        sha = digest(encode(manifest))
        require(list(packed_rows(manifest, layer)) == volume["passages"], "Packed text differs from the source projection")
        (directory / "source-evidence.json").write_bytes(encode(evidence) + b"\n")
        receipt = {
            "source": pin, "editionCredit": ATTRIBUTION, "manifestSHA256": sha, "passages": manifest["passageCount"],
            "sourceEvidenceSHA256": digest((directory / "source-evidence.json").read_bytes()),
            "unresolvedIndexLabels": evidence["unresolvedIndexLabels"],
            "duplicatePrintedLabels": evidence["duplicatePrintedLabels"],
            "indexDisagreements": evidence["indexDisagreements"], "printOnlyLabels": evidence["printOnlyLabels"],
            "search": build_search(layer / f"{sha}.json", directory / "ar-search"),
        }
        (directory / "receipt.json").write_bytes(encode(receipt) + b"\n")
        return receipt


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    print(encode(build(args.source, args.output)).decode())


if __name__ == "__main__":
    main()
