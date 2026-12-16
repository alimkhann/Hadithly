"""Measure source book membership in an immutable schema 3 release."""

import argparse
import json
from dataclasses import asdict, dataclass
from pathlib import Path

from ingest_layered import (
    FORMAT,
    MANIFEST_BYTES,
    OUTLINE_BYTES,
    SCHEMA_VERSION,
    arabic_content_digest,
    exact_translation_locale,
    read_object,
    read_receipt,
    require,
    verified_shards,
)


@dataclass
class Book:
    volumeId: str
    bookId: str
    members: int = 0
    chapters: int = 0
    translatedChapters: int = 0
    aligned: int = 0
    graded: int = 0
    assertions: int = 0
    passagesWithMultipleGradeLabels: int = 0
    classified: int = 0
    multipleAuthorities: int = 0
    withPrintedReferences: int = 0

    def record(self, row):
        self.members += 1
        self.withPrintedReferences += bool(row["printedNumbers"])
        grades = row["grades"]
        require(all(grade["label"].strip() and grade["authority"].strip()
                    and grade["sourceUrl"].startswith("https://") for grade in grades), "Missing grade attribution")
        self.multipleAuthorities += len({grade["authority"] for grade in grades}) > 1
        self.graded += bool(grades)
        self.assertions += len(grades)
        self.passagesWithMultipleGradeLabels += len({grade["label"] for grade in grades}) > 1
        self.classified += any(grade["grade"] != "unknown" for grade in grades)


def manifest(path, kind):
    layer = read_object(path, path.stem, MANIFEST_BYTES)
    require((layer["format"], layer["schemaVersion"], layer["kind"]) == (FORMAT, SCHEMA_VERSION, kind),
            "Unexpected layer")
    return layer


def grouping(base):
    if base["collectionId"] == "hadeethenc-pilot":
        return "curated-category"
    if base["collectionId"] == "rowad-nawawi-appendix":
        return "curated-appendix"
    if base["edition"]["publisher"] == "Sunnah.now":
        return "numeric-section"
    return "outline-book"


def coverage(arabic_path, translation_path=None):
    base = manifest(arabic_path, "base")
    require(base["locale"] == "ar", "Expected Arabic base")
    content = arabic_content_digest(base)
    books, chapters, anchors = {}, {}, {}
    for index, shard in enumerate(base["outline"]):
        volume = shard["volumeId"]
        headings = read_receipt(arabic_path.parent, shard["object"], OUTLINE_BYTES)
        require(len(headings) == shard["count"], "Invalid outline count")
        anchor = (volume, shard["object"]["sha256"])
        require(anchor not in anchors, "Duplicate outline dependency")
        positions = {}
        anchors[anchor] = index, positions
        for position, heading in enumerate(headings):
            key = volume, heading["id"]
            if heading["kind"] == "book":
                require(key not in books, "Duplicate book")
                books[key] = Book(*key)
            elif heading["kind"] == "chapter":
                require(key not in chapters, "Duplicate chapter")
                book = books[volume, heading["bookId"]]
                book.chapters += 1
                chapters[key] = book
                positions[heading["id"]] = position

    members = {}
    for shard, rows in verified_shards(arabic_path.parent, base):
        volume = shard["volumeId"]
        for row in rows:
            book = books[volume, row["bookId"]]
            if "chapterId" in row:
                require(chapters[volume, row["chapterId"]] is book, "Chapter outside source book")
            book.record(row)
            members[row["canonicalId"]] = len(members), shard["index"]["sha256"], book

    result = {"schemaVersion": 1, "grouping": grouping(base), "collectionId": base["collectionId"],
              "arabicManifest": arabic_path.stem,
              "arabicContentSHA256": content, "arabicEdition": base["edition"]}
    if translation_path:
        pack = manifest(translation_path, "pack")
        require(pack["collectionId"] == base["collectionId"] and pack["arabicContentSHA256"] == content
                and exact_translation_locale(pack["locale"]), "Foreign translation edition")
        result.update(translationManifest=translation_path.stem, translationEdition=pack["edition"], locale=pack["locale"])
        previous = -1
        for shard, rows in verified_shards(translation_path.parent, pack):
            for row in rows:
                member = members.get(row["canonicalId"])
                require(member is not None, "Foreign translation member")
                ordinal, dependency, book = member
                require(ordinal > previous and dependency == shard["arabicIndexSHA256"]
                        and book.volumeId == shard["volumeId"], "Invalid translation membership")
                previous = ordinal
                book.aligned += 1
        previous = -1
        if "translatedOutline" in pack:
            edition = base["edition"]
            require(pack["translatedOutline"] and base["collectionId"] == "bukhari" and pack["locale"] == "en"
                    and edition["publisher"] == "Sunnah.now" and edition["revision"] == "v0.1.1"
                    and edition["editionId"] == "sunnah-now-bukhari-ar"
                    and pack["edition"] == dict(edition, editionId="sunnah-now-bukhari-en"),
                    "Unverified translated outline edition")
        for shard in pack.get("translatedOutline", []):
            volume = shard["volumeId"]
            anchor = volume, shard["arabicOutlineSHA256"]
            require(anchor in anchors, "Foreign translated outline dependency")
            index, positions = anchors[anchor]
            titles = read_receipt(translation_path.parent, shard["object"], OUTLINE_BYTES)
            require(index > previous and 0 < len(titles) == shard["count"], "Invalid translated outline")
            previous = index
            last = -1
            for title in titles:
                heading = title["headingId"]
                require(positions.get(heading, -1) > last and title["title"].strip()
                        and "\0" not in title["title"] and len(title["title"].encode("utf-16-le")) <= 1024,
                        "Invalid translated chapter")
                last = positions[heading]
                chapters[volume, heading].translatedChapters += 1

    result["books"] = []
    for book in books.values():
        status = "unavailable" if not book.aligned else "complete" if book.aligned == book.members else "partial"
        result["books"].append({**asdict(book), "coverage": status if translation_path else "unassessed"})
    return result


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("arabic", type=Path)
    parser.add_argument("translation", type=Path, nargs="?")
    args = parser.parse_args()
    print(json.dumps(coverage(args.arabic, args.translation), ensure_ascii=False))
