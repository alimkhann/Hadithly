"""Regenerate exact native display titles; --check verifies both tables.

Alias evidence: HAD-57 coverage and Samt PROVENANCE.md (pinned commit
ffffa854216bf2d0e34d20cdf5c6497f2deb3157), HAD-41 ingestion, and the
https://sunnah.com/ collection links. Labels are familiar Latin-script book
titles, not permissions, edition equivalence, or publisher metadata changes.
"""
import argparse
import json
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SOURCE = ROOT / "testdata/collection-display-titles.json"
MARKER = "// BEGIN collection display titles (generated; scripts/content/collection_titles.py)"
END = "// END collection display titles"


def quote(value):
    return json.dumps(value, ensure_ascii=False)


def generate(check):
    groups = json.loads(SOURCE.read_text())
    aliases = [alias for slugs in groups.values() for alias in slugs]
    if len(aliases) != len(set(aliases)) or not all(groups.values()):
        raise ValueError("Duplicate or empty exact display alias")
    catalog = json.loads((ROOT / "testdata/unified-reading-work-catalog.json").read_text())
    titles = {alias: title for title, slugs in groups.items() for alias in slugs}
    for work in catalog:
        for edition in work["editions"]:
            if titles.get(edition["slug"]) != work["title"]:
                raise ValueError(f"Display title disagrees with reviewed work: {edition['slug']}")

    kotlin = [
        MARKER,
        "internal fun collectionDisplayTitle(slug: String, original: String): String = when (slug) {",
    ]
    swift = [
        "    " + MARKER,
        "    static func collectionDisplayTitle(for slug: String, original: String) -> String {",
        "        switch slug {",
    ]
    for title, slugs in groups.items():
        kotlin += ["    " + ", ".join(map(quote, slugs)) + " -> " + quote(title)]
        swift += ["        case " + ", ".join(map(quote, slugs)) + ": return " + quote(title)]
    kotlin += ["    else -> original", "}", END]
    swift += ["        default: return original", "        }", "    }", "    " + END]
    files = [
        ("android/app/src/main/kotlin/com/hadithly/app/features/library/LibraryEditions.kt", kotlin,
         "internal fun libraryWorkIdentity"),
        ("ios/Hadithly/Features/Reader/LibraryModel.swift", swift, "    static func workID"),
    ]
    for relative, lines, before in files:
        path = ROOT / relative
        original = path.read_text()
        if MARKER in original:
            start = original.rfind("\n", 0, original.index(MARKER)) + 1
            stop = original.index(END, start) + len(END)
            new = original[:start] + "\n".join(lines) + original[stop:]
        else:
            if original.count(before) != 1:
                raise ValueError(f"Missing unique generation anchor: {relative}")
            new = original.replace(before, "\n".join(lines) + "\n\n" + before, 1)
        if check and new != original:
            raise SystemExit(f"Stale generated titles: {relative}")
        if not check:
            path.write_text(new)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    generate(parser.parse_args().check)
