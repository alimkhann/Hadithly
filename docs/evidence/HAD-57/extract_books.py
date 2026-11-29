"""HAD-57 record iterators. The optional Parquet conversion lives in work/."""
import csv
import html
import json
import re
import tarfile
import zipfile
from collections import defaultdict
from pathlib import Path, PurePosixPath

PRESENTATION_TAGS = re.compile(r"<(?:/?[a-zA-Z][^<>]*|![^<>]*)>")
HOUSE_MARKUP = re.compile(r"\[/?(?:narrator|prematn|matn)(?:\s+[^\]]*)?\]", re.I)

AHMED_VERSION = "ca32fd72aa16eeeb9a819c80bb65c9e78766532d"
JAGUAR_VERSION = "v1.1.0"
HOUSE_VERSION = "2026-07-21"
HUB_VERSION = "32a371203985ba890923108cecea0da6842a569c"
QURANLAB_VERSION = "9e5d61d8cff3c3b95745e11f9d0fe2efccb6126d"

CURATED_COLLECTIONS = {
    "bulugh_almaram", "dehlawi", "fadail_ayaat_suar", "hadeethenc", "hisn",
    "jami_saghir", "mishkat-al-masabih", "nawawi", "qudsi", "riyadussalihin",
    "shamail",
}

COLLECTION_ALIASES = {
    "abudawud": "abu-dawood",
    "adab": "aladab_almufrad",
    "ahmed": "ahmad",
    "bulugh": "bulugh_almaram",
    "hisn_almuslim": "hisn",
    "ibn_majah": "ibn-majah",
    "ibnmajah": "ibn-majah",
    "mishkat": "mishkat-al-masabih",
    "mishkat_almasabih": "mishkat-al-masabih",
    "musnad_ahmad": "ahmad",
    "nasai": "sunan-nasai",
    "nawawi40": "nawawi",
    "qudsi40": "qudsi",
    "riyad_assalihin": "riyadussalihin",
    "shahwaliullah40": "dehlawi",
    "shamail_muhammadiyah": "shamail",
}


def collection_key(value):
    return COLLECTION_ALIASES.get(value, value)


def collection_scope(key, incomplete=False):
    if collection_key(key) in CURATED_COLLECTIONS:
        return "curated"
    return "partial" if incomplete else "full-book"


def text_or_empty(value):
    return value if isinstance(value, str) else ""


def passage_pair(fields, arabic, translations):
    yield {**fields, "locale": "ar", "text": text_or_empty(arabic)}
    for locale, text in translations.items():
        yield {
            **fields,
            "locale": locale,
            "text": text_or_empty(text),
            "arabic": text_or_empty(arabic),
        }


def ahmed_records(root):
    with tarfile.open(root / "raw/ahmed.tar.gz", "r|gz") as archive:
        for member in archive:
            if "/db/by_book/" not in member.name or not member.name.endswith(".json"):
                continue
            key = PurePosixPath(member.name).stem
            book = json.load(archive.extractfile(member))
            for row in book["hadiths"]:
                common = {
                    "source": "ahmedbaset-json",
                    "collection": collection_key(key),
                    "edition": key,
                    "id": str(row["idInBook"]),
                    "display_id": str(row["idInBook"]),
                    "record_id": f'{key}/{row["idInBook"]}',
                    "chapter": str(row["chapterId"]) if row.get("chapterId") is not None else "",
                    "scope": collection_scope(key, incomplete=key == "ahmed"),
                    "version": AHMED_VERSION,
                    "source_global_id": str(row["id"]),
                }
                for record in passage_pair(common, row["arabic"], {"en": row["english"]["text"]}):
                    if record["locale"] == "en":
                        record["narrator"] = row["english"]["narrator"]
                        if key == "darimi":
                            record["scope"] = "partial"
                    yield record


def jaguar_records(root):
    with zipfile.ZipFile(root / "raw/jaguar-v1.1.0.zip") as archive:
        for name in sorted(archive.namelist()):
            if not name.endswith(".json"):
                continue
            data = json.load(archive.open(name))
            key = data["collection"]["id"]
            common = {
                "source": "jaguar16",
                "collection": collection_key(key),
                "edition": key,
                "version": JAGUAR_VERSION,
            }
            if "duas" in data:
                for position, row in enumerate(data["duas"], 1):
                    fields = {
                        **common,
                        "scope": "curated",
                        "id": row["dua_number"],
                        "display_id": row["dua_number"],
                        "record_id": f"{key}/row/{position}",
                        "chapter": str(row["chapter_number"]),
                        "reference": row.get("hisn_reference") or row.get("reference"),
                    }
                    for record in passage_pair(fields, row["text_ar"], {"en": row["translation"]}):
                        record["edition"] = f'{key}-{record["locale"]}'
                        yield record
                continue
            books = data.get("books") or [{"hadiths": data["hadiths"]}]
            for book_position, book in enumerate(books, 1):
                for row_position, row in enumerate(book["hadiths"], 1):
                    volume = book.get("book_key") or book.get("book_number")
                    chapter = row.get("chapter_number")
                    fields = {
                        **common,
                        "scope": collection_scope(key, incomplete=key in {"ahmad", "muslim", "bukhari"}),
                        "id": row["hadith_number"],
                        "display_id": row["hadith_number"],
                        "record_id": f"{key}/book/{book_position}/row/{row_position}",
                        "chapter": ".".join(str(value) for value in (volume, chapter) if value is not None),
                        "narrator": row.get("narrator"),
                        "reference": row.get("source_reference") or row.get("reference"),
                        "grade": row.get("grade_en") or row.get("grade_ar") or row.get("source_grade"),
                        "has_variants": row.get("has_variants"),
                        "source_url": row.get("url_source"),
                    }
                    for record in passage_pair(fields, row["text_ar"], {"en": row["text_en"]}):
                        record["edition"] = f'{key}-{record["locale"]}'
                        if key == "darimi" and record["locale"] == "en":
                            record["scope"] = "partial"
                        yield record


def hub_book_members(root):
    """Read each collection as a group. Archive members are sorted by path."""
    with tarfile.open(root / "raw/hub.tar.gz", "r|gz") as archive:
        current_key = None
        files = {}
        for member in archive:
            path = PurePosixPath(member.name)
            if not member.isfile() or path.parent.parent.name != "books":
                continue
            key = path.parent.name
            if key != current_key:
                if files:
                    yield current_key, files
                current_key = key
                files = {}
            if path.suffix == ".txt" or path.name == "gradings.json":
                files[path.name] = archive.extractfile(member).read().decode("utf-8")
        if files:
            yield current_key, files


def hub_lines(text):
    return [tuple(line.split("|", 2)) for line in text.removesuffix("\n").split("\n")]


def hub_comparison(text):
    return html.unescape(PRESENTATION_TAGS.sub(" ", text).replace(r"\n", " "))


def hub_records(root):
    for key, files in hub_book_members(root):
        lines = {Path(name).stem: hub_lines(value) for name, value in files.items() if name.endswith(".txt")}
        grades = json.loads(files.get("gradings.json", "{}"))
        arabic_count = sum(len(parts) == 3 and parts[0] == "hadith" for parts in lines["ar"])
        incomplete_locales = {
            locale for locale, locale_lines in lines.items()
            if sum(len(parts) == 3 and parts[0] == "hadith" and bool(parts[2].strip()) for parts in locale_lines) < arabic_count
        }
        book = chapter = None
        sequential_book = 0
        sequential_chapters = defaultdict(int)
        for index, parts in enumerate(lines["ar"]):
            if len(parts) != 3:
                continue
            category, identifier, arabic = parts
            if category == "book":
                if not identifier:
                    sequential_book += 1
                book = identifier or str(sequential_book)
                chapter = None
            elif category == "chapter":
                if not identifier:
                    sequential_chapters[book] += 1
                chapter = identifier or str(sequential_chapters[book])
            elif category == "hadith":
                fields = {
                    "source": "hadithhub",
                    "collection": collection_key(key),
                    "edition": key,
                    "id": identifier,
                    "display_id": identifier,
                    "record_id": f"{key}/line/{index + 1}",
                    "chapter": ".".join(x for x in (book, chapter) if x),
                    "grade": " | ".join(f"{grader}: {grade}" for grader, grade in grades.get(identifier, [])),
                    "version": HUB_VERSION,
                    "scope": collection_scope(key),
                }
                arabic_comparison = hub_comparison(arabic)
                yield {
                    **fields, "edition": f"{key}-ar", "locale": "ar", "text": arabic,
                    "comparison_text": arabic_comparison,
                }
                for locale, language_lines in lines.items():
                    if locale == "ar":
                        continue
                    locale_parts = language_lines[index] if index < len(language_lines) else ()
                    aligned = len(locale_parts) == 3 and locale_parts[:2] == parts[:2]
                    text = locale_parts[2] if aligned else ""
                    yield {
                        **fields,
                        "edition": f"{key}-{locale}",
                        "locale": locale,
                        "text": text,
                        "comparison_text": hub_comparison(text),
                        "arabic": arabic if aligned else "",
                        "comparison_arabic": arabic_comparison if aligned else "",
                        "scope": "partial" if locale in incomplete_locales and fields["scope"] == "full-book" else fields["scope"],
                        "aligned_line": aligned,
                    }


def quranlab_rows(file):
    with file.open(encoding="utf-8") as rows:
        for line in rows:
            yield json.loads(line)


def quranlab_records(root):
    directory = root / "work/quranlab-json"
    with (root / "raw/quranlab-configs.csv").open(encoding="utf-8") as file:
        configs = list(csv.DictReader(file))
    arabics = {}
    for entry in configs:
        config = entry["config_name"]
        if not config.endswith("-ar"):
            continue
        by_key = {}
        collisions = set()
        for row in quranlab_rows(directory / f"{config}.jsonl"):
            key = row["hadith_key"]
            if key in by_key:
                collisions.add(key)
            by_key[key] = row["text"]
        arabics[entry["collection_id"]] = {
            key: text for key, text in by_key.items() if key not in collisions
        }
    for entry in configs:
        config = entry["config_name"]
        key = entry["collection_id"]
        rows = list(quranlab_rows(directory / f"{config}.jsonl"))
        scope = collection_scope(key)
        if scope == "full-book" and not config.endswith("-ar"):
            if {row["hadith_key"] for row in rows} != set(arabics.get(key, {})):
                scope = "partial"
        for row in rows:
            identifier = row.get("hadith_number", row.get("hadeethenc_id"))
            if identifier is None:
                raise ValueError(f"Missing hadith number in {config}")
            grade = row.get("grade_summary")
            if not grade and row.get("grade"):
                grade = " | ".join((row["grader"], row["grade"]))
            record = {
                "source": "quranlab",
                "collection": collection_key(key),
                "edition": config,
                "locale": row["language"],
                "id": str(identifier),
                "display_id": str(identifier),
                "record_id": row["hadith_key"],
                "text": text_or_empty(row["text"]),
                "chapter": str(row["book_number"]) if row.get("book_number") is not None else "",
                "reference": row.get("sunnah_url"),
                "grade": grade,
                "scope": scope,
                "version": QURANLAB_VERSION,
                "source_key": row["hadith_key"],
                "upstream": entry["source"],
            }
            if row["language"] != "ar":
                arabic = arabics.get(key, {}).get(row["hadith_key"])
                if arabic is not None:
                    record["arabic"] = arabic
            yield record


def house_comparison(text):
    return HOUSE_MARKUP.sub(" ", hub_comparison(text))


def house_records(root):
    with zipfile.ZipFile(root / "raw/house-bukhari.zip") as archive:
        for name in sorted(archive.namelist()):
            if name == "books-index.json" or not name.endswith(".json"):
                continue
            package = json.load(archive.open(name))
            for row in package["data"]:
                arabic = next((part["body"] for part in row["hadith"] if part["lang"] == "ar"), "")
                for part in row["hadith"]:
                    grade = " | ".join(
                        f'{grade["graded_by"]}: {grade["grade"]}' if grade["graded_by"] else grade["grade"]
                        for grade in part["grades"] if grade.get("grade")
                    )
                    identifier = row["hadithNumber"]
                    record = {
                        "source": "house-of-islam",
                        "collection": "bukhari",
                        "edition": f'bukhari-{part["lang"]}',
                        "locale": part["lang"],
                        "id": identifier,
                        "display_id": identifier,
                        "record_id": f'{row["bookNumber"]}/{part["urn"]}',
                        "text": part["body"],
                        "comparison_text": house_comparison(part["body"]),
                        "chapter": f'{row["bookNumber"]}/{part["chapterNumber"]}',
                        "grade": grade,
                        "scope": "sample",
                        "version": HOUSE_VERSION,
                    }
                    if part["lang"] != "ar":
                        record["arabic"] = arabic
                        record["comparison_arabic"] = house_comparison(arabic)
                    yield record


def records(root):
    yield from ahmed_records(root)
    yield from jaguar_records(root)
    yield from hub_records(root)
    yield from quranlab_records(root)
    yield from house_records(root)
