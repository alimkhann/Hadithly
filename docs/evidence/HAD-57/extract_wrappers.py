"""Read the HAD-57 wrappers evidence without contacting any service."""

import csv
import io
import json
import re
import tarfile
from itertools import groupby
from operator import itemgetter
from urllib.parse import urlsplit

TOON_VERSION = "db81b0bd1d9cbfa4fe8c30148066c687056542e3"
TOON_ARCHIVE = "raw/toon-db81b0bd-full.tar.gz"
API_VERSION = "1.0.0@2026-11-29"
LIVE_PREVIEW = "2026-11-29"
TOON_HEADER = re.compile(r"hadiths\[(\d+)\]\{([^}]+)\}:")
HADISLAM_COLLECTIONS = {
    "forty-hadith-of-an-nawawi": "nawawi",
    "forty-hadith-of-shah-waliullah-dehlawi": "dehlawi",
    "forty-hadith-qudsi": "qudsi",
    "muwatta-imam-malik": "malik",
    "sahih-al-bukhari": "bukhari",
    "sahih-muslim": "muslim",
    "sunan-abu-dawud": "abudawud",
    "sunan-al-tirmidhi": "tirmidhi",
    "sunan-an-nasai": "nasai",
    "sunan-ibn-majah": "ibnmajah",
}


def toon_sections(archive, issues=None):
    if issues is None:
        issues = []
    with tarfile.open(archive, "r|gz") as tar:
        for member in tar:
            parts = member.name.split("/")[1:]
            if (
                not member.isfile()
                or len(parts) not in (4, 6)
                or parts[0] != "editions"
                or parts[-2] != "sections"
                or not parts[-1].endswith(".toon")
                or (len(parts) == 6 and parts[2] != "translations")
            ):
                continue
            edition = parts[1]
            source_locale = parts[3] if len(parts) == 6 else "ar"
            section = parts[-1][:-5]
            with tar.extractfile(member) as handle:
                header = handle.readline().decode().strip()
                match = TOON_HEADER.fullmatch(header)
                if not match and header.startswith('"') and header.endswith('"'):
                    unquoted_header = ",".join(next(csv.reader([header], strict=True)))
                    match = TOON_HEADER.fullmatch(unquoted_header)
                    if match:
                        issues.append((member.name, "csv-quoted header", 0))
                if not match:
                    raise ValueError(f"Unrecognized TOON header in {member.name!r}")
                columns = match[2].split(",")
                body = handle.read().decode()
            declared_count = int(match[1])
            try:
                rows = [
                    row
                    for row in csv.reader(io.StringIO(body, newline=""), strict=True)
                    if row
                ]
            except csv.Error:
                issues.append((member.name, "invalid CSV file", declared_count))
                continue
            if len(rows) != declared_count:
                raise ValueError(f"TOON header count mismatch in {member.name!r}")
            valid_rows = [
                row for row in rows if len(row) == len(columns) and row[0].strip()
            ]
            if len(valid_rows) != len(rows):
                issues.append((member.name, "invalid row width or ID", len(rows) - len(valid_rows)))
            yield edition, source_locale, section, (
                dict(zip(columns, row)) for row in valid_rows
            )


def toon_record(edition, source_locale, section, row, scope):
    locale = {"roman-ur": "ur-Latn"}.get(source_locale, source_locale)
    original = locale == "ar"
    text = row["arabic"] if original else row["text"]
    result = {
        "source": "hadith-api-toon",
        "collection": edition,
        "edition": edition,
        "locale": locale,
        "id": row["hadithnumber"],
        "text": text,
        "chapter": section,
        "scope": scope,
        "version": TOON_VERSION,
    }
    if original:
        result["arabic"] = text
        result["grade"] = row.get("grades")
        result["reference"] = row.get("reference")
    if "\\n" in text:
        result["comparison_text"] = text.replace("\\n", "\n")
        if original:
            result["comparison_arabic"] = result["comparison_text"]
    if text.lstrip().startswith("[AI-translation]"):
        result["translation_kind"] = "machine"
    return result


def arabic_toon_records(catalogue_count, buffered_arabic):
    count = sum(bool(row["arabic"].strip()) for _, _, row in buffered_arabic)
    for edition, section, row in buffered_arabic:
        complete = count == catalogue_count and edition != "bahjat-al-sadi"
        yield toon_record(edition, "ar", section, row, "full-book" if complete else "partial")


def toon_records(root, issues=None):
    with (root / "raw" / "toon-info.toon").open(encoding="utf-8", newline="") as handle:
        next(handle)
        expected_arabic = {row[0]: int(row[2]) for row in csv.reader(handle)}
    grouped_sections = groupby(toon_sections(root / TOON_ARCHIVE, issues), key=itemgetter(0))
    for edition, edition_sections in grouped_sections:
        buffered_arabic = []
        emitted_arabic = False
        for _, locale, section, rows in edition_sections:
            if locale == "ar":
                if emitted_arabic:
                    raise ValueError(f"Arabic sections follow translations in {edition!r}")
                buffered_arabic.extend((edition, section, row) for row in rows)
                continue
            if not emitted_arabic:
                yield from arabic_toon_records(expected_arabic[edition], buffered_arabic)
                buffered_arabic.clear()
                emitted_arabic = True
            for row in rows:
                yield toon_record(edition, locale, section, row, "partial")
        if not emitted_arabic:
            yield from arabic_toon_records(expected_arabic[edition], buffered_arabic)

def hadislam_records(root):
    for slug, collection in HADISLAM_COLLECTIONS.items():
        payload = json.loads((root / "raw" / f"hadislam-{slug}.json").read_bytes())
        scope = "curated" if len(payload["items"]) == payload["total"] else "sample"
        for row in payload["items"]:
            identifier = str(row["hadithIndex"])
            if row["hadithIndexMinor"] is not None:
                identifier += f".{row['hadithIndexMinor']}"
            for language, text in row["text"].items():
                locator = {
                    "book": row["bookIndex"],
                    "bookHadithIndex": row["bookHadithIndex"],
                }
                result = {
                    "source": "hadislam",
                    "collection": collection,
                    "edition": f"{slug}-vocalized" if language == "ar-diacritics" else slug,
                    "locale": "ar" if language == "ar-diacritics" else language,
                    "id": identifier,
                    "text": text,
                    "arabic": text if language == "ar-diacritics" else row["text"].get("ar"),
                    "chapter": str(row["bookIndex"]),
                    "reference": locator,
                    "grade": row["grades"],
                    "scope": scope,
                    "version": API_VERSION,
                }
                yield result


def sunnahsource_records(root):
    for product in ("hadith", "hadith-22-books"):
        payload = json.loads((root / "raw" / f"sunnahsource-{product}.json").read_bytes())
        rows = payload["items"] if "items" in payload else [payload["sample_hadith"]]
        for row in rows:
            title = row.get("collection", row.get("book"))
            collection = "muslim" if "Muslim" in title else "bukhari"
            for locale, text in {"ar": row["arabic"], **row["translations"]}.items():
                yield {
                    "source": "sunnahsource",
                    "collection": collection,
                    "edition": product,
                    "locale": locale,
                    "id": str(row["hadith_number"]),
                    "text": text,
                    "arabic": row["arabic"],
                    "narrator": row.get("narrator"),
                    "scope": "sample",
                    "version": LIVE_PREVIEW,
                }


def records(root):
    yield from toon_records(root)
    yield from hadislam_records(root)
    yield from sunnahsource_records(root)


TOHED_CARD = re.compile(
    r'<a class="hx-card" href="([^"]+)"[^>]*>.*?<span class="hx-card-f">.*?<b>([0-9,]+)</b>',
    re.DOTALL,
)


def tohed_catalogues(raw):
    catalogues = {}
    for name in ("tohed", "tohed-en"):
        rows = TOHED_CARD.findall((raw / f"{name}.html").read_text(encoding="utf-8"))
        items = {
            urlsplit(link).path.split("/")[2]: int(count.replace(",", ""))
            for link, count in rows
        }
        if len(items) != len(rows):
            raise ValueError(f"Repeated Tohed catalogue title in {name}")
        catalogues[name] = {
            "declared_per_collection": items, "collections": len(items), "sum_of_declared": sum(items.values()),
        }
    return catalogues


def turath_editions(raw):
    result = {}
    for name in ("turath-book-17616", "turath-book-96283"):
        item = json.loads((raw / f"{name}.json").read_bytes())
        pages = item["pages"]
        metadata = next(value for value in item.values() if isinstance(value, dict) and "ّ" in value)
        indexes = next(value for value in item.values() if isinstance(value, dict) and "numbers" in value)
        number_index = indexes["numbers"]
        result[name] = {
            "file_version": metadata["ٓ"], "page_rows": len(pages),
            "populated_pages": sum(bool((page.get("text") or "").strip()) for page in pages),
            "number_index_count": len(number_index),
            "distinct_pages_in_number_index": len(set(number_index.values())),
        }
    return result


def hadislam_editions(raw):
    catalogue = {entry["slug"]: entry for entry in json.loads((raw / "hadislam-editions.json").read_bytes())}
    totals = {}
    for slug, collection in HADISLAM_COLLECTIONS.items():
        content = json.loads((raw / f"hadislam-{slug}.json").read_bytes())
        totals[slug] = {
            "collection": collection, "catalogue_count": catalogue[slug]["hadithCount"],
            "list_row_count": content["total"], "sampled_rows": len(content["items"]),
            "advertised_variants": catalogue[slug]["availableLanguages"],
            "sampled_rows_with_grades": sum(bool(row["grades"]) for row in content["items"]),
        }
    return totals


def details(root):
    raw = root / "raw"
    parser_issues = []
    for _ in toon_sections(root / TOON_ARCHIVE, parser_issues):
        pass
    return {
        "hadith-api-toon": {
            "status": "measured",
            "recoverable_csv_wrapped_headers": sum(
                issue == "csv-quoted header" for _, issue, _ in parser_issues
            ),
            "quarantined_invalid_rows": sum(
                count for _, issue, count in parser_issues if issue == "invalid row width or ID"
            ),
            "quarantined_invalid_csv_files": sum(
                issue == "invalid CSV file" for _, issue, _ in parser_issues
            ),
            "declared_rows_in_quarantined_csv_files": sum(
                count for _, issue, count in parser_issues if issue == "invalid CSV file"
            ),
        },
        "tohed": {
            "status": "declared",
            "coverage_type": "publisher catalogue cards",
            "catalogues": tohed_catalogues(raw),
        },
        "turath": {
            "status": "measured",
            "coverage_type": "edition-local narration number indexes and volume/page text",
            "editions": turath_editions(raw),
        },
        "hadislam": {
            "status": "sampled",
            "coverage_type": "publisher API totals and measured passage sample",
            "editions": hadislam_editions(raw),
        },
    }
