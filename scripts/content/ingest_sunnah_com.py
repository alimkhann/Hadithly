"""Build private schema 3 candidates from a pinned, ordered Sunnah.com v1 capture."""

import argparse
import re
from collections import Counter
from pathlib import Path
from urllib.parse import quote

from ingest import digest, encode
from ingest_layered import (
    arabic_content_digest,
    build_arabic,
    build_translation,
    exact_translation_locale,
    load_json,
    private_output,
    require,
)
from sunnah_com_text import reader_text


def present(value):
    return isinstance(value, str) and bool(value.strip()) and "\x00" not in value


def fits(value, limit):
    return present(value) and len(value.encode("utf-16-le")) <= 2 * limit


def valid_pagination(page):
    return isinstance(page, dict) and (
        type(page.get("total")) is int and page["total"] >= 0 and
        type(page.get("limit")) is int and 1 <= page["limit"] <= 100 and
        all(field in page and (page[field] is None or type(page[field]) is int)
            for field in ("previous", "next"))
    )


def checked_scanned_books(capture):
    require("books" not in capture and "pages" not in capture, "Ambiguous capture scope")
    pages = capture["collectionPages"]
    require(isinstance(pages, list) and pages and valid_pagination(pages[0]), "Missing valid collection pages")
    total, limit = pages[0]["total"], pages[0]["limit"]
    require(total > 0 and len(pages) == (total + limit - 1) // limit, "Incomplete collection scan")
    books, last_english_urn = {}, 0
    for index, page in enumerate(pages):
        require(valid_pagination(page) and page["total"] == total and page["limit"] == limit
                and page["previous"] == (index or None)
                and page["next"] == (index + 2 if index + 1 < len(pages) else None)
                and isinstance(page["data"], list) and len(page["data"]) == min(limit, total - index * limit),
                "Incomplete or reordered collection response")
        for row in page["data"]:
            number = row["bookNumber"]
            require(row["collection"] == capture["collection"] and fits(number, 128), "Collection scan row has wrong scope")
            require(number == next(reversed(books), None) or number not in books, "Collection scan interleaves books")
            en_urn = next((item.get("urn") for item in row["hadith"] if item["lang"] == "en"), None)
            if en_urn is not None:
                require(type(en_urn) is int and en_urn > last_english_urn, "Invalid English URN order across books")
                last_english_urn = en_urn
            books.setdefault(number, []).append(row)
    yield from (({"bookNumber": number, "book": []}, rows) for number, rows in books.items())


def checked_books(capture):
    if "collectionPages" in capture:
        yield from checked_scanned_books(capture)
        return
    books, pages = capture["books"], capture["pages"]
    require(isinstance(books, list) and books and isinstance(pages, list), "Missing book catalogue or pages")
    cursor, seen = 0, set()
    for book in books:
        number = book["bookNumber"]
        require(fits(number, 128) and number not in seen, "Invalid or duplicate book")
        seen.add(number)
        require(cursor < len(pages), "Missing book response")
        total, limit = pages[cursor]["total"], pages[cursor]["limit"]
        require(valid_pagination(pages[cursor]), "Invalid pagination")
        page_count = max(1, (total + limit - 1) // limit)
        require(cursor + page_count <= len(pages), "Missing response page")
        rows = []
        for index in range(page_count):
            page = pages[cursor]
            cursor += 1
            require(valid_pagination(page) and page["total"] == total and page["limit"] == limit
                    and page["previous"] == (index or None)
                    and page["next"] == (index + 2 if index + 1 < page_count else None)
                    and isinstance(page["data"], list) and len(page["data"]) == min(limit, total - len(rows)),
                    "Incomplete or reordered book response")
            for record in page["data"]:
                require(record["collection"] == capture["collection"] and record["bookNumber"] == number,
                        "Response belongs to another book or collection")
                rows.append(record)
        yield book, rows
    require(cursor == len(pages), "Unexpected trailing response pages")


def localized(entries):
    require(isinstance(entries, list), "Expected localized data")
    values = {}
    for entry in entries:
        lang = entry["lang"]
        require((lang == "ar" or exact_translation_locale(lang)) and lang not in values,
                "Unsupported or repeated language")
        values[lang] = entry
    return values


def allow_fields(value, **schema):
    result = {}
    for field, types in schema.items():
        if field in value:
            field_value = value[field]
            require(field_value is None or type(field_value) in types, f"Invalid source field: {field}")
            result[field] = field_value
    return result


def book_evidence(book, names):
    return {
        **allow_fields(book, bookNumber=(str,), numberOfHadith=(int,), hadithStartNumber=(int, str),
                       hadithEndNumber=(int, str)),
        "book": [allow_fields(entry, lang=(str,), name=(str,)) for entry in names.values()],
    }


def hadith_evidence(item, rendered_text, references):
    return {
        **allow_fields(item, lang=(str,), chapterNumber=(int, str), chapterTitle=(str,), urn=(int,)),
        "grades": [allow_fields(grade, graded_by=(str,), grade=(str,)) for grade in item.get("grades", [])],
        "bodySHA256": digest(item["body"].encode()) if present(item.get("body")) else None,
        "readerTextSHA256": digest(rendered_text.encode()) if present(rendered_text) else None,
        **({"references": references} if references else {}),
    }


def inspect_record(record, seen):
    require(fits(record["hadithNumber"], 128), "Missing printed number")
    entries = localized(record["hadith"])
    for lang, item in entries.items():
        urn = item.get("urn")
        require(item.get("body") is None or isinstance(item["body"], str) and not re.search(r"[\x00\ufffd]", item["body"]),
                "Invalid body")
        require(isinstance(item.get("grades", []), list)
                and all(isinstance(g, dict) for g in item.get("grades", [])), "Malformed grade data")
        if urn is None and not present(item.get("body")):
            continue
        require(type(urn) is int and urn > 0 and (lang, urn) not in seen, "Invalid or repeated source URN")
        seen.add((lang, urn))
    return entries


def chapter_omissions(rows, render=reader_text):
    titles, omitted, current = {}, {}, None
    for record in rows:
        ar = localized(record["hadith"]).get("ar", {})
        chapter, title = record.get("chapterId"), render(ar.get("chapterTitle"))[0]
        if not (present(ar.get("body")) and present(chapter) and chapter != "None" and present(title)):
            continue
        require(titles.get(chapter, title) == title, "Conflicting Arabic chapter titles")
        if not fits(title, 512):
            omitted[chapter] = "title-exceeds-schema"
        else:
            if chapter in titles and chapter != current:
                omitted[chapter] = "noncontiguous-source-order"
            current = chapter
        titles[chapter] = title
    return omitted


def grade_attribution(entry):
    if "graded_by" not in entry:
        return "missing"
    if entry["graded_by"] is None:
        return "null"
    return "named" if present(entry["graded_by"]) else "blank"


def grade_counts(rows):
    counts = {}
    for row in rows:
        for item in row["hadith"]:
            for grade in item["grades"]:
                if present(grade.get("grade")):
                    counts.setdefault(item["lang"], Counter())[grade_attribution(grade)] += 1
    return counts


def named_grades(grades):
    named = [grade for grade in grades if present(grade.get("grade")) and present(grade.get("graded_by"))]
    qualified = [grade for grade in named if fits(grade["grade"], 128) and fits(grade["graded_by"], 256)]
    return named, qualified if len(qualified) <= 16 else []


def named_grade_coverage(rows):
    coverage = {}
    for row in rows:
        for item in row["hadith"]:
            counts = coverage.setdefault(item["lang"], Counter())
            named, qualified = named_grades(item["grades"])
            counts["passagesWithNamedAssertions"] += bool(named)
            counts["passagesWithUsableNamedAssertions"] += bool(qualified and item["readerTextSHA256"]
                                                                and row["canonicalId"])
            counts["assertionsOutsideSchemaBounds"] += len(named) - len(qualified)
    return coverage


def grade_source(entries, include_english):
    ar = entries["ar"].get("grades", [])
    if not include_english or any(present(grade.get("grade")) for grade in ar):
        return "ar", named_grades(ar)[1]
    en = entries.get("en", {})
    if not present(en.get("body")):
        return "ar", []
    _, grades = named_grades(en.get("grades", []))
    unique = {(g["graded_by"], g["grade"]): g for g in grades}
    return "en", list(unique.values())


def project(capture, name, url, *, include_english_grades=False, namespace="sunnah-com", render=reader_text):
    slug = capture["collection"]
    collection_scan = "collectionPages" in capture
    volume = {"id": "edition", "outline": [{"kind": "volume", "id": "edition", "title": name}], "passages": []}
    translations, evidence, catalogue, mismatches, seen = {}, [], [], [], set()
    for book, rows in checked_books(capture):
        number = book["bookNumber"]
        names = localized(book["book"])
        catalogue.append(book_evidence(book, names))
        title = render(names.get("ar", {}).get("name"))[0]
        require(not present(title) or fits(title, 512), "Book title exceeds schema bounds")
        book_id = "book-" + digest(encode(number))[:24]
        volume["outline"].append({"kind": "book", "id": book_id, "title": title if present(title) else number})
        if not collection_scan and book.get("numberOfHadith") != len(rows):
            mismatches.append({"bookNumber": number, "catalogue": book.get("numberOfHadith"), "api": len(rows)})
        chapters, omitted, last_english_urn = set(), chapter_omissions(rows, render), 0
        for record in rows:
            entries = inspect_record(record, seen)
            english_urn = entries.get("en", {}).get("urn")
            if english_urn is not None:
                require(english_urn > last_english_urn, "Invalid English URN order within book")
                last_english_urn = english_urn
            rendered = {lang: render(item.get("body")) for lang, item in entries.items()}
            for lang, (text, _) in rendered.items():
                require(not present(entries[lang].get("body")) or present(text), "Publisher body has no readable text")
            ar = entries.get("ar", {})
            canonical = f"{namespace}-{slug}-{ar['urn']}" if present(ar.get("body")) else None
            evidence.append({
                **allow_fields(record, bookNumber=(str,), chapterId=(str,), hadithNumber=(str,)),
                "canonicalId": canonical, "position": len(evidence) + 1,
                "hadith": [hadith_evidence(item, *rendered[lang]) for lang, item in entries.items()],
            })
            omission = omitted.get(record.get("chapterId"))
            if omission:
                evidence[-1]["chapterOmission"] = omission
            if not canonical:
                continue
            identity = {"canonicalId": canonical,
                        "printedNumbers": [{"scheme": namespace, "label": record["hadithNumber"]}]}
            source_locale, source_grades = grade_source(entries, include_english_grades)
            if source_locale == "en" and source_grades:
                evidence[-1]["gradeProjection"] = {"sourceLocale": "en", "sourceURN": english_urn}
            grade_url = (f"https://api.sunnah.com/v1/hadiths?collection={slug}&bookNumber={quote(number, safe='')}"
                         if collection_scan else f"{url}/books/{quote(number, safe='')}/hadiths")
            passage = {
                **identity, "sourceRecordId": str(ar["urn"]), "bookId": book_id, "text": rendered["ar"][0],
                "grades": [{"grade": "unknown", "authority": g["graded_by"], "label": g["grade"],
                            "sourceUrl": grade_url}
                           for g in source_grades],
            }
            chapter, heading = record.get("chapterId"), render(ar.get("chapterTitle"))[0]
            if not omission and present(chapter) and chapter != "None" and present(heading):
                chapter_id = "chapter-" + digest(encode([number, chapter]))[:24]
                passage["chapterId"] = chapter_id
                if chapter not in chapters:
                    chapters.add(chapter)
                    volume["outline"].append({"kind": "chapter", "id": chapter_id, "title": heading, "bookId": book_id})
            volume["passages"].append(passage)
            for lang, entry in entries.items():
                if lang != "ar" and present(entry.get("body")):
                    translations.setdefault(lang, []).append({
                        **identity, "sourceRecordId": str(entry["urn"]), "text": rendered[lang][0],
                    })
    require(volume["passages"], "No usable Arabic records")
    return volume, translations, evidence, catalogue, mismatches


def build(source, output, pin, name, min_app_version, *, include_english_grades=False):
    require(fits(name, 512), "Invalid collection title")
    raw = source.read_bytes()
    require(digest(raw) == pin, "Capture hash mismatch")
    capture = load_json(raw)
    slug = capture["collection"]
    require(isinstance(slug, str) and re.fullmatch(r"[a-z0-9][a-z0-9-]{0,30}", slug), "Invalid collection")
    url = f"https://api.sunnah.com/v1/collections/{slug}"
    projection = project(capture, name, url, include_english_grades=include_english_grades)
    metadata = {"bookMetadataSource": "passage-groups"} if "collectionPages" in capture else {}
    pages = len(capture.get("collectionPages", capture.get("pages", [])))
    return write_candidate(output, projection, slug, url, pin, name, min_app_version, pages,
                           metadata=metadata, include_english_grades=include_english_grades)


def write_candidate(output, projection, slug, url, pin, name, min_app_version, pages, *,
                    metadata=None, include_english_grades=False, namespace="sunnah-com", revision="v1"):
    volume, translations, evidence, catalogue, mismatches = projection
    source_metadata = metadata or {}

    def descriptor(lang):
        edition = f"{namespace}-{slug}-{lang.lower()}"
        return {
            "edition": {"editionId": edition, "publisher": "Sunnah.com", "sourceUrl": url,
                        "revision": revision + "-" + pin, "snapshotSHA256": pin},
            "license": {"sourceKey": edition, "sourceName": "Sunnah.com", "sourceUrl": url,
                        "terms": {"kind": "unverified"}},
        }

    with private_output(output) as directory:
        arabic = build_arabic({**descriptor("ar"), "volumes": [volume]}, directory / "ar",
                              collection_id=slug, collection_name=name, min_app_version=min_app_version)
        sha = digest(encode(arabic))
        content = arabic_content_digest(arabic)
        layers = {"ar": {"manifestSHA256": sha, "passages": arabic["passageCount"]}}
        for lang, rows in translations.items():
            pack = build_translation({**descriptor(lang), "locale": lang, "passages": rows,
                                      "arabicContentSHA256": content},
                                     directory / "ar" / f"{sha}.json", directory / lang)
            aliases = encode([
                {
                    "collectionId": slug, "canonicalId": row["canonicalId"], "arabicContentSHA256": content,
                    "address": {"kind": "edition", "collectionId": slug, "editionId": pack["edition"]["editionId"],
                                "snapshotSHA256": pin, "sourceRecordId": row["sourceRecordId"]},
                }
                for row in rows
            ])
            (directory / f"{lang}-alignment-candidates.json").write_bytes(aliases)
            layers[lang] = {"manifestSHA256": digest(encode(pack)), "passages": pack["passageCount"],
                            "alignmentSHA256": digest(aliases)}
        candidates = encode({**source_metadata, "snapshotSHA256": pin, "arabicContentSHA256": content, "collection": slug,
                             "books": catalogue, "rows": evidence})
        (directory / "mapping-candidates.json").write_bytes(candidates)
        omitted_chapters = {(row["bookNumber"], row["chapterId"]): row["chapterOmission"]
                            for row in evidence if "chapterOmission" in row}
        receipt = {
            "collection": slug, "snapshotSHA256": pin, "mappingSHA256": digest(candidates), "layers": layers,
            "catalogCompleteness": "unverified", **source_metadata,
            "books": len(catalogue), "pages": pages,
            "sourceRows": len(evidence),
            "missingArabic": len(evidence) - arabic["passageCount"], "bookCountDifferences": mismatches,
            "omittedOutlineChapters": Counter(omitted_chapters.values()),
            "omittedOutlineMemberships": sum("chapterOmission" in row and row["canonicalId"] is not None
                                             for row in evidence),
            "gradeAssertionCounts": grade_counts(evidence),
            "namedGradeCoverage": named_grade_coverage(evidence),
            "sameRecordEnglishGradesEnabled": include_english_grades,
            "rowsWithSameRecordEnglishGrades": sum("gradeProjection" in row for row in evidence),
            "arabicRowsWithAttributedGrades": sum(bool(p["grades"]) for p in volume["passages"]),
        }
        (directory / "receipt.json").write_bytes(encode(receipt))
    return receipt


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--sha256", required=True)
    parser.add_argument("--name", required=True)
    parser.add_argument("--min-app-version", required=True)
    parser.add_argument("--include-same-record-english-grades", action="store_true")
    args = parser.parse_args()
    print(encode(build(args.source, args.output, args.sha256, args.name, args.min_app_version,
                       include_english_grades=args.include_same_record_english_grades)).decode())
