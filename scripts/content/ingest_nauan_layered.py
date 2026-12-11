"""Audit the pinned Nauan edition and build an overlay from reviewed alignments."""

import argparse
import runpy
from collections import Counter
from pathlib import Path
from xml.etree import ElementTree
from zipfile import ZipFile

from ingest import digest, encode
from ingest_layered import (
    MANIFEST_BYTES,
    arabic_content_digest,
    build_translation,
    load_json,
    private_output,
    read_object,
    require,
)
from ingest_layered_search import build as build_search
from ingest_rowad_layered import AUDIT, packed_rows

SOURCE_ID = "islamhouse-nauan-riyadh"
SOURCE_PATH = "raw/islamcontent-riyadh.docx"
NUMBER_SCHEME = "nauan-riyadh-2015"
BOOK = "riyadh-jaguar16-v1"


def word_notes(document, word):
    notes = {}
    layout = {word + "tab": "\t", word + "br": "\n"}
    for note in document.iter(word + "footnote"):
        if note.get(word + "type") is not None:
            continue
        paragraphs = []
        for paragraph in note.iter(word + "p"):
            text = "".join(
                (node.text or "") if node.tag == word + "t" else layout.get(node.tag, "")
                for node in paragraph.iter()
            )
            paragraphs.append(text)
        notes[note.attrib[word + "id"]] = "\n".join(paragraphs).strip()
    return notes


def source_rows(source, arabic_path):
    inventory = load_json((AUDIT / "regional.json").read_bytes())
    publisher = next(item for item in inventory["sources"] if item["id"] == SOURCE_ID)
    pin = next(item for item in publisher["artifacts"] if item["path"] == SOURCE_PATH)
    path = source / SOURCE_PATH
    require(digest(path.read_bytes()) == pin["sha256"], "Nauan publisher snapshot changed")
    extract = runpy.run_path(str(AUDIT / "extract_regional.py"))
    paragraphs = list(extract["word_paragraphs"](path))
    word = extract["WORD"]
    with ZipFile(path) as archive:
        document = ElementTree.fromstring(archive.read("word/document.xml"))
        notes = word_notes(ElementTree.fromstring(archive.read("word/footnotes.xml")), word)
    xml = document.findall(f"./{word}body/{word}p")
    spans = extract["riyadh_spans"](paragraphs)
    published = list(extract["riyadh_records"](source))
    arabic = read_object(arabic_path, arabic_path.stem, MANIFEST_BYTES)
    require(arabic["collectionId"] == BOOK and arabic["passageCount"] == 1896,
            "Unexpected Riyadh Arabic edition")
    arabic_rows = list(packed_rows(arabic, arabic_path.parent))
    arabic_by_number = {row["sourceRecordId"]: row for row in arabic_rows}
    require(len(arabic_by_number) == arabic["passageCount"], "Arabic source IDs are ambiguous")
    label_counts = Counter(row["id"] for row in published)
    body_counts = Counter(row["text"] for row in published)
    rows = {}
    layout_tags = {word + tag for tag in ("br", "tab", "drawing", "endnoteReference")}
    for row, (start, label, _, end, _) in zip(published, spans, strict=True):
        record_id = f"docx-passage-{row['membership_sequence']}"
        witness = arabic_by_number.get(label)
        footnotes = [{"id": ref.attrib[word + "id"], "text": notes[ref.attrib[word + "id"]],
                      "paragraph": index + 1}
                     for index in range(start, end) for ref in xml[index].iter(word + "footnoteReference")]
        layout = [node for paragraph in xml[start:end] for node in paragraph.iter() if node.tag in layout_tags]
        unsupported_layout = [
            node for node in layout
            if not extract["word_inline_layout"](node)
            and not (node.tag == word + "tab" and node.get(word + "pos") is not None)
        ]
        rows[record_id] = {
            "printedLabel": label,
            "paragraphs": [start + 1, end],
            "chapter": row["chapter"],
            "text": row["text"],
            "textSHA256": digest(row["text"].encode()),
            "hasRepeatedLabel": label_counts[label] > 1,
            "hasRepeatedBody": body_counts[row["text"]] > 1,
            "footnotes": footnotes,
            "layoutElements": sorted({node.tag.removeprefix(word) for node in layout}),
            "unsupportedLayoutElements": sorted({node.tag.removeprefix(word) for node in unsupported_layout}),
            "candidateArabicId": witness["canonicalId"] if witness else None,
            "candidateArabicSourceRecordId": witness["sourceRecordId"] if witness else None,
            "candidateArabicTextSHA256": digest(witness["text"].encode()) if witness else None,
        }
    return pin, arabic, rows, arabic_by_number


def publisher_details(edition, notes):
    return {
        "title": "", "explanation": "\n\n".join(note["text"] for note in notes), "gradeLabel": "",
        "attribution": edition["publisher"], "sourceUrl": edition["sourceUrl"], "categories": [],
    }


def build(source, arabic_path, previous_path, output, review_path=None, review_sha256=None):
    pin, arabic, rows, witnesses = source_rows(source, arabic_path)
    previous = read_object(previous_path, previous_path.stem, MANIFEST_BYTES)
    edition = previous["edition"]
    arabic_digest = arabic_content_digest(arabic)
    require(edition["snapshotSHA256"] == pin["sha256"]
            and previous["arabicContentSHA256"] == arabic_digest and previous["locale"] == "kk",
            "Prior Kazakh release is bound to another source or Arabic dependency")
    prior = list(packed_rows(previous, previous_path.parent))
    members = {row["sourceRecordId"]: row for row in prior}
    used = {row["canonicalId"] for row in prior}
    canonical_ids = {witness["canonicalId"] for witness in witnesses.values()}
    for source_id, member in members.items():
        row = rows[source_id]
        require(member["text"] == row["text"] and member["canonicalId"] in canonical_ids
                and member["printedNumbers"] == [{"scheme": NUMBER_SCHEME, "label": row["printedLabel"]}],
                f"Prior reviewed alignment differs from the source at {source_id}")
        row["mappedArabicId"] = member["canonicalId"]
        row["status"] = "previous_release"
    for row in rows.values():
        row.setdefault("status", "ambiguous_label" if row["hasRepeatedLabel"] else "pending_review")

    decisions, note_augmentations = {}, {}
    if review_path is not None:
        data = review_path.read_bytes()
        require(digest(data) == review_sha256, "Reviewed alignment receipt changed")
        review = load_json(data)
        require(review["sourceSHA256"] == pin["sha256"] and review["arabicManifestSHA256"] == arabic_path.stem
                and review["previousManifestSHA256"] == previous_path.stem,
                "Review is bound to a different publisher source or release")
        decisions = review["decisions"]
        note_augmentations = review.get("noteAugmentations", {})
    for source_id, review in note_augmentations.items():
        member = members[source_id]
        row = rows[source_id]
        notes = row["footnotes"]
        require(
            "publisherDetails" not in member and not row["unsupportedLayoutElements"] and notes
            and all(note["text"] for note in notes) and review["footnotesSHA256"] == digest(encode(notes))
            and review["canonicalId"] == member["canonicalId"] and review["kazakhTextSHA256"] == row["textSHA256"]
            and review["evidence"].strip(),
            f"Invalid prior passage footnote review at {source_id}",
        )
        members[source_id] = {**member, "publisherDetails": publisher_details(edition, notes)}
        row["publisherNoteEvidence"] = review["evidence"]
    for source_id, decision in decisions.items():
        row = rows[source_id]
        target = decision.get("arabicSourceRecordId", row["candidateArabicSourceRecordId"])
        witness = witnesses.get(target)
        require(source_id not in members and decision["evidence"].strip()
                and decision["kazakhTextSHA256"] == row["textSHA256"]
                and decision["arabicTextSHA256"] == (digest(witness["text"].encode()) if witness else None),
                f"Invalid reviewed alignment at {source_id}")
        row["reviewEvidence"] = decision["evidence"]
        action = decision["action"]
        require(action in {"approve", "hold"}, f"Invalid review action at {source_id}")
        row["status"] = "reviewed_hold"
        if action == "approve":
            require(witness and (not row["hasRepeatedLabel"] or "arabicSourceRecordId" in decision)
                    and not row["unsupportedLayoutElements"],
                    f"Approved passage still requires disambiguation or annotation handling at {source_id}")
            canonical = witness["canonicalId"]
            require(canonical not in used, f"Arabic witness already assigned at {source_id}")
            notes = row["footnotes"]
            require(not notes or decision.get("footnotesSHA256") == digest(encode(notes))
                    and all(note["text"] for note in notes), f"Footnotes require exact review at {source_id}")
            used.add(canonical)
            member = {
                "canonicalId": canonical, "sourceRecordId": source_id, "text": row["text"],
                "printedNumbers": [{"scheme": NUMBER_SCHEME, "label": row["printedLabel"]}],
            }
            if notes:
                member["publisherDetails"] = publisher_details(edition, notes)
            members[source_id] = member
            row["status"] = "reviewed_match"
            row["mappedArabicId"] = canonical
            row["mappedArabicSourceRecordId"] = target

    with private_output(output) as directory:
        result = {
            "source": pin, "arabicManifestSHA256": arabic_path.stem,
            "previousManifestSHA256": previous_path.stem, "reviewSHA256": review_sha256,
            "sourceOccurrences": len(rows), "distinctPrintedLabels": len({r["printedLabel"] for r in rows.values()}),
            "distinctBodies": len({r["textSHA256"] for r in rows.values()}),
            "numberingAbsentFromKazakh": sorted(
                {str(index) for index in range(1, 1897)} - {r["printedLabel"] for r in rows.values()}, key=int),
            "statusCounts": dict(Counter(row["status"] for row in rows.values())),
            "footnotedOccurrences": sum(bool(row["footnotes"]) for row in rows.values()),
            "priorPassagesWithReviewedNotesAdded": len(note_augmentations),
        }
        (directory / "alignment.json").write_bytes(encode(rows) + b"\n")
        if len(members) > len(prior) or note_augmentations:
            folder = directory / "kk"
            release = build_translation({
                "edition": edition, "license": {**previous["license"], "terms": {"kind": "unverified"}}, "locale": "kk",
                "arabicContentSHA256": arabic_digest, "passages": list(members.values()),
            }, arabic_path, folder)
            stored = list(packed_rows(release, folder))
            require({row["sourceRecordId"]: row for row in stored} == members,
                    "Overlay readback differs from the reviewed source")
            manifest = folder / f"{digest(encode(release))}.json"
            search_receipt = build_search(manifest, directory / "kk-search")
            result.update(kazakhManifestSHA256=manifest.stem, acceptedPassages=len(stored),
                          searchIndexSHA256=search_receipt["indexSHA256"])
        (directory / "receipt.json").write_bytes(encode(result) + b"\n")
        return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--arabic-manifest", type=Path, required=True)
    parser.add_argument("--previous-kazakh-manifest", type=Path, required=True)
    parser.add_argument("--review", type=Path)
    parser.add_argument("--review-sha256")
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    if bool(args.review) != bool(args.review_sha256):
        parser.error("Pass both --review and --review-sha256 for a reviewed overlay")
    print(encode(build(args.source, args.arabic_manifest, args.previous_kazakh_manifest,
                       args.output, args.review, args.review_sha256)).decode())


if __name__ == "__main__":
    main()
