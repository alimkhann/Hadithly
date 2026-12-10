"""Seal pinned HadithHub/OpenITI Arabic editions with edition-local identities."""

import argparse
import re
import runpy
from hashlib import file_digest
from pathlib import Path
from tarfile import open as open_tar

from ingest import digest, encode
from ingest_layered import build_arabic, load_json, private_output, require
from ingest_layered_search import build as build_search
from ingest_rowad_layered import AUDIT, packed_rows

OPENITI_LINK = re.compile(r"^\|\s*(\w+)\s*\|\s*(\S+)\s*\|\s*(https://\S+)\s*\|$", re.MULTILINE)
DARIMI_VERSION = "0255CabdAllahDarimi.Sunan.JK000842-ara1"
DARIMI_PRIMARY_URL = (
    "https://raw.githubusercontent.com/OpenITI/release/cfc4157a3cf2054c0888f133970a4eaa3e22e58c/"
    "data/0255CabdAllahDarimi/0255CabdAllahDarimi.Sunan/" + DARIMI_VERSION
)
DARIMI_PRIMARY_SHA256 = "9018a1a6cb4301d4e085c0f35a248cc0e0b4d88b4deed8ab2ee92995a5c8b248"


def project(collection, lines):
    first, *content = lines
    require(len(first) == 3 and first[0] == "collection" and first[2].strip(), "Missing publisher collection title")
    outline = [{"kind": "volume", "id": "edition", "title": first[2]}]
    passages, introductions, quarantine, heading_exceptions = [], [], [], []
    book = chapter = None
    for number, line in enumerate(content, start=2):
        require(len(line) == 3, f"Malformed publisher row at line {number}")
        category, label, text = line
        require(category in {"book", "chapter", "book_intro", "hadith"}, f"Unknown publisher row type at {number}")
        if category == "book":
            book, chapter = f"book-{number}", None
            outline.append({"kind": "book", "id": book, "title": text})
        elif category == "chapter":
            require(book, f"Chapter has no book at line {number}")
            chapter = f"chapter-{number}"
            title = text
            title_bytes = text.encode("utf-16-le")
            if len(title_bytes) > 1024:
                heading_exceptions.append({"headingId": chapter, "sourceLine": number, "sourceTitle": text})
                title = title_bytes[:1022].decode("utf-16-le", errors="ignore").rstrip() + "…"
            outline.append({"kind": "chapter", "id": chapter, "title": title, "bookId": book})
        elif category == "book_intro":
            introductions.append({"sourceLine": number, "bookId": book, "chapterId": chapter, "text": text})
        elif not (book and label.strip() and text.strip()) or re.search(r"[\x00\ufffd]|</?[a-zA-Z]+[\s>]", text):
            quarantine.append({"sourceLine": number, "printedLabel": label, "textSHA256": digest(text.encode())})
        else:
            passage = {
                "canonicalId": f"{collection}-{number}", "sourceRecordId": f"line-{number}", "text": text,
                "printedNumbers": [{"scheme": "openiti-edition-number", "label": label}], "bookId": book, "grades": [],
            }
            if chapter:
                passage["chapterId"] = chapter
            passages.append(passage)
    return (
        first[2], {"id": "edition", "outline": outline, "passages": passages}, introductions, quarantine,
        heading_exceptions,
    )


def build(source, output, books):
    archive_path = source / "raw/hub.tar.gz"
    inventory = load_json((AUDIT / "coverage.json").read_bytes())
    hub = next(item for item in inventory["sources"] if item["id"] == "hadithhub")
    pin = next(item for item in hub["artifacts"] if item["path"] == "raw/hub.tar.gz")
    with archive_path.open("rb") as stream:
        require(file_digest(stream, "sha256").hexdigest() == pin["sha256"], "HadithHub archive changed")
    extract = runpy.run_path(str(AUDIT / "extract_books.py"))
    revision = extract["HUB_VERSION"]
    with open_tar(archive_path, "r:gz") as archive:
        member = archive.extractfile(f"hadith-db-{revision}/openiti_sources/SOURCES.md")
        require(member is not None, "No OpenITI source ledger in the pinned archive")
        upstream = {key: (uri, url) for key, uri, url in OPENITI_LINK.findall(member.read().decode())}
        if "darimi" in books:
            # The mirror includes the digital witness even though its source table omits it.
            darimi = archive.extractfile(f"hadith-db-{revision}/openiti_sources/darimi.mARkdown")
            require(darimi is not None and file_digest(darimi, "sha256").hexdigest() == DARIMI_PRIMARY_SHA256,
                    "Darimi differs from its pinned OpenITI digital witness")
            upstream["darimi"] = (DARIMI_VERSION, DARIMI_PRIMARY_URL)
    require(books and set(books) <= upstream.keys(), "Select exact OpenITI-backed publisher collections")
    editions = {}
    with private_output(output) as directory:
        for key, files in extract["hub_book_members"](source):
            if key not in books:
                continue
            uri, url = upstream[key]
            collection = "hadithhub-" + key.replace("_", "-")
            source_url = f"https://github.com/GibreelAbdullah/hadith-db/blob/{revision}/data/books/{key}/ar.txt"
            text = files["ar.txt"]
            name, volume, introductions, quarantine, headings = project(collection, extract["hub_lines"](text))
            layer = directory / collection
            manifest = build_arabic({
                "edition": {
                    "editionId": collection, "publisher": f"OpenITI / HadithHub ({uri})", "sourceUrl": source_url,
                    "revision": revision, "snapshotSHA256": digest(text.encode()),
                },
                "license": {
                    "sourceKey": collection, "sourceName": "OpenITI / HadithHub", "sourceUrl": source_url,
                    "terms": {"kind": "unverified"},
                },
                "volumes": [volume],
            }, layer, collection_id=collection, collection_name=name, min_app_version="0.1.0")
            require(list(packed_rows(manifest, layer)) == volume["passages"], "Arabic source text or order changed")
            identity = digest(encode(manifest))
            search = build_search(layer / f"{identity}.json", directory / f"{collection}-search")
            (directory / f"{collection}-editorial.json").write_bytes(encode(introductions) + b"\n")
            if headings:
                (directory / f"{collection}-source-headings.json").write_bytes(encode(headings) + b"\n")
            editions[collection] = {
                "sourceUrl": source_url, "sourceSnapshotSHA256": manifest["edition"]["snapshotSHA256"],
                "openitiVersion": uri, "openitiSourceUrl": url, "manifestSHA256": identity,
                "passages": manifest["passageCount"], "editorialBlocks": len(introductions),
                "quarantined": quarantine, "oversizedSourceHeadings": len(headings), "search": search,
            }
            if key == "darimi":
                editions[collection]["openitiSnapshotSHA256"] = DARIMI_PRIMARY_SHA256
        require(len(editions) == len(set(books)), "Missing requested OpenITI edition")
        result = {"archive": pin, "editions": editions}
        (directory / "receipt.json").write_bytes(encode(result) + b"\n")
        return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--book", action="append", required=True)
    parser.add_argument("--output", type=Path, required=True)
    args = parser.parse_args()
    result = build(args.source, args.output, args.book)
    print(encode({key: value["passages"] for key, value in result["editions"].items()}).decode())


if __name__ == "__main__":
    main()
