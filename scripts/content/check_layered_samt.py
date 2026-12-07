"""Project the verified private HAD-61 bundle into the local HAD-66 structure test."""

import argparse
import json
import os
import subprocess
import sys
import tempfile
from collections import Counter
from hashlib import sha256
from pathlib import Path

from ingest_samt import source_rows

SAMT_REVISION = "ffffa854216bf2d0e34d20cdf5c6497f2deb3157"
TURATH_SHA256 = "3a9e16d3fde34cacb16e27a0d6c25e98b8b1760469c332e205f50bbc0e5e398c"
PACK_SHA256 = "db30fbdf6939265c432a33485590d27254b927ec5f3bf9aa283d9b7287e83708"


def checked(path, digest):
    data = path.read_bytes()
    if sha256(data).hexdigest() != digest:
        raise ValueError(f"Unexpected checksum for {path.name}")
    return data


def source_structure(private):
    with tempfile.TemporaryDirectory(prefix="hadithly-layered-samt-") as directory:
        temp = Path(directory)
        for name in ("scripts/extract_shamela.py", "decisions/source-fixes.json"):
            path = temp / name
            path.parent.mkdir()
            path.write_bytes(subprocess.check_output([
                "git", "-C", str(private / "tag"), "show", f"{SAMT_REVISION}:{name}",
            ]))
        upstream = temp / "base/shamela/1699/1699.json"
        upstream.parent.mkdir(parents=True)
        upstream.write_bytes(checked(private / "upstream/1699.json", TURATH_SHA256))
        subprocess.run([sys.executable, "-B", str(temp / "scripts/extract_shamela.py"), "malik", "1699"],
                       check=True, capture_output=True)
        return [json.loads(line) for line in (temp / "text/malik/malik.jsonl").read_bytes().splitlines()]


def project(private):
    bundle = private / "final-a/bundle"
    manifest = json.loads((bundle / "manifest.json").read_bytes())
    if manifest["schemaVersion"] != 2 or manifest["sha256"] != PACK_SHA256 or (
        manifest["license"]["terms"] != {"kind": "unverified"}
    ):
        raise ValueError("Expected the unverified HAD-61 validation bundle")
    pack = json.loads(checked(bundle / f"pack-{PACK_SHA256}.json", PACK_SHA256))
    if pack["license"] != manifest["license"]:
        raise ValueError("HAD-61 license receipt mismatch")
    originals, receipt = source_rows(private / "input/graph")
    refs = json.loads((private / "final-a/edition-references.json").read_bytes())
    extraction = source_structure(private)

    volumes = {}
    source_passages = []
    for item in extraction:
        volume = item["loc"][0]["juz"]
        volume_id = f"volume-{volume}"
        if volume not in volumes:
            volumes[volume] = {
                "id": volume_id, "passages": [],
                "outline": [{"id": volume_id, "kind": "volume", "title": str(volume)}],
            }
        book_id = f"book-{item['kitab']['n']}"
        if item["type"] == "kitab":
            volumes[volume]["outline"].append({"id": book_id, "kind": "book", "title": item["title"]})
        elif item["type"] == "bab":
            volumes[volume]["outline"].append({
                "id": f"{book_id}-chapter-{item['bab']['n']}",
                "kind": "chapter", "title": item["title"], "bookId": book_id,
            })
        elif item["type"] == "hadith":
            source_passages.append((volume, item["kitab"]["n"], item["bab"]["n"], item["numbers"]["printed"]))
        else:
            raise ValueError("Unexpected source structure record")

    for (volume, book, chapter, numbers), row, ref, original in zip(
        source_passages, pack["hadiths"], refs, originals, strict=True,
    ):
        edition, = row["sourceEditions"]["ar"]
        if row["volumeId"] != str(volume) or row["chapterId"] != f"{book}.{chapter}" or (
            row["canonicalId"] != ref["canonicalId"] or ref["numbers"]["printed"] != numbers
        ) or ref["id"] != original["id"] or ref["numbers"] != original["numbers"] or (
            row["arabicText"] != original["text"] or edition["source"]["snapshotSHA256"] != receipt["archive"]["sha256"]
        ) or edition["grades"] or edition["rights"]["display"] or edition["rights"]["offline"]:
            raise ValueError("Private passage no longer agrees with the pinned structure or rights")
        book_id = f"book-{book}"
        passage = {
            "canonicalId": row["canonicalId"], "sourceRecordId": ref["id"], "bookId": book_id,
            "printedNumbers": [{"scheme": "printed", "label": str(number)} for number in numbers],
            "text": row["arabicText"], "grades": [],
        }
        if chapter:
            passage["chapterId"] = f"{book_id}-chapter-{chapter}"
        volumes[volume]["passages"].append(passage)

    numbers = Counter((volume, book, number)
                      for volume, book, _, printed in source_passages for number in printed)
    headings = [heading for volume in volumes.values() for heading in volume["outline"]]
    represented = {row["chapterId"] for volume in volumes.values() for row in volume["passages"]
                   if "chapterId" in row}
    summary = {
        "volumes": [len(volume["passages"]) for volume in volumes.values()],
        "books": sum(heading["kind"] == "book" for heading in headings),
        "chapters": sum(heading["kind"] == "chapter" for heading in headings),
        "emptyChapters": sum(heading["kind"] == "chapter" and heading["id"] not in represented
                             for heading in headings),
        "unnumbered": sum(not row[3] for row in source_passages),
        "repeatedBookNumbers": sum(count > 1 for count in numbers.values()),
    }
    edition, = pack["hadiths"][0]["sourceEditions"]["ar"]
    return {
        "volumes": list(volumes.values()), "license": manifest["license"], "summary": summary,
        "edition": {
            "editionId": edition["source"]["edition"], "publisher": edition["source"]["publisher"],
            "sourceUrl": edition["source"]["url"], "revision": edition["source"]["version"],
            "snapshotSHA256": edition["source"]["snapshotSHA256"],
        },
    }


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("had61_private", type=Path)
    parser.add_argument("private_projection", type=Path)
    args = parser.parse_args()
    output = args.private_projection.resolve()
    if output.exists() or any((parent / ".git").exists() for parent in output.parents):
        parser.error("Choose a new projection path outside all Git worktrees")
    result = project(args.had61_private.resolve())
    descriptor = os.open(output, os.O_CREAT | os.O_EXCL | os.O_WRONLY, 0o600)
    with os.fdopen(descriptor, "w", encoding="utf-8") as stream:
        json.dump(result, stream, ensure_ascii=False)
    print(json.dumps(result["summary"]))


if __name__ == "__main__":
    main()
