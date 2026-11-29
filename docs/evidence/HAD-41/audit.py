"""Measure public snapshots. The output contains aggregate counts and IDs, never passages."""

import argparse
from collections import Counter, defaultdict
import csv
from decimal import Decimal
from hashlib import sha256
import json
from pathlib import Path
import re
import sqlite3
import tempfile
import unicodedata
from zipfile import ZipFile

FAWAZ_REV = "df57907be35291c91ad6a6691180e22ca9920784"
LOCALES = dict(zip("ara ben eng fra ind rus tam tur urd".split(), "ar bn en fr id ru ta tr ur".split()))
SLUGS = {
    "abudawud": "abu-dawood", "ibnmajah": "ibn-majah", "muslim": "muslim",
    "nasai": "sunan-nasai", "tirmidhi": "tirmidhi", "bukhari": "bukhari",
}
ARABIC_BOOKS = {
    "bukhari": r"البخاري", "muslim": r"مسلم",
    "abu-dawood": r"أب[وي] داو[و]?د", "tirmidhi": r"الترمذي",
    "sunan-nasai": r"النسائي", "ibn-majah": r"ابن ماج[هة]",
    "ahmad": r"أحمد", "malik": r"(?:مالك|الموطأ)",
    "mishkat-al-masabih": r"مشكاة المصابيح",
}
RIGHTS = {
    "sunnah-now": {
        "local_evaluation": "provider_invites", "native_display": "unverified_by_edition",
        "public_web": "reference_only_in_hadithly", "offline_redistribution": "unverified_by_edition",
        "format_change": "unverified_for_redistribution", "adaptation": "unverified",
        "ai_input": "unverified", "terms": "https://db.sunnah.now/",
    },
    "fawaz": {
        "local_evaluation": "maintainer_invites", "native_display": "unverified_by_edition",
        "public_web": "unverified_by_edition", "offline_redistribution": "unverified_by_edition",
        "format_change": "unverified_for_redistribution", "adaptation": "unverified",
        "ai_input": "unverified", "terms": f"https://github.com/fawazahmed0/hadith-api/blob/{FAWAZ_REV}/LICENSE",
    },
    "hadeethenc": {
        "local_evaluation": "publisher_permits", "native_display": "publisher_permits_with_conditions",
        "commercial_app_integration": "publisher_permits_with_conditions",
        "digital_pack_paywall": "pricing_scope_unresolved",
        "public_web": "publisher_permits_with_conditions", "offline_redistribution": "publisher_permits_with_conditions",
        "format_change": "publisher_permits_unchanged_text", "adaptation": "independent_work_only_under_hub_policy",
        "ai_input": "search_rag_assistants_under_hub_policy_training_unverified",
        "terms": "https://hadeethenc.com/en/home",
        "developer_policy": "https://github.com/IslamHouse-API/multilingual-quran-hadith-islamic-content-database-api-hub/blob/2d8afef6ad3b994f2e21f06671497157b0b8cf1e/README.md",
    },
}


def read_json(path):
    return json.loads(path.read_text(), parse_float=Decimal)


def file_receipt(path, url):
    with path.open("rb") as raw:
        digest = sha256()
        for block in iter(lambda: raw.read(1024 * 1024), b""):
            digest.update(block)
    return {"file": path.name, "url": url, "bytes": path.stat().st_size, "sha256": digest.hexdigest()}


def normalized_text(text):
    text = unicodedata.normalize("NFKC", text).casefold()
    return " ".join(re.findall(r"[^\W_]+", text, re.UNICODE))


def arabic_key(text):
    # Comparison only. Preserve the licensed display fields byte for byte.
    text = "".join(
        char for char in unicodedata.normalize("NFKC", text)
        if not unicodedata.category(char).startswith("M") and char not in "ـ۞۩"
    )
    text = text.translate(str.maketrans("أإآٱى", "ااااي"))
    return normalized_text(text)


def text_stats(rows, graded, arabic=False):
    texts = [text for _, text in rows if text.strip()]
    ids = [identifier for identifier, text in rows if text.strip()]
    key = arabic_key if arabic else normalized_text
    normalized = [value for text in texts if (value := key(text))]
    return {
        "rows": len(rows), "unique_ids": len({identifier for identifier, _ in rows}),
        "nonempty": len(texts), "unique_nonempty_ids": len(set(ids)),
        "raw_duplicate_text_extra_rows": len(texts) - len(set(texts)),
        "normalized_duplicate_text_extra_rows": len(normalized) - len(set(normalized)),
        "nonempty_with_no_normalized_tokens": len(texts) - len(normalized),
        "nonempty_at_most_40_characters": sum(len(text.strip()) <= 40 for text in texts),
        "nonempty_with_explicit_grade": sum(identifier in graded for identifier in set(ids)),
    }


def layer(row, locale):
    return row.get("language", {}).get(locale, {}).get("text") or ""


def chapter_title(row, locale):
    return layer(row["metadata"]["chapter"], locale)


def flat_sunnah(path):
    with ZipFile(path) as archive:
        member = f"{path.stem}/hadith.json"
        return json.loads(archive.read(member), parse_float=Decimal), archive.getinfo(member).file_size


def sunnah_results(raw, matrix, receipts):
    indexed = {}
    structure = {}
    for path in sorted((raw / "sunnah").glob("*.zip")):
        collection = "muslim" if path.stem == "sahih-muslim" else path.stem
        rows, flat_bytes = flat_sunnah(path)
        indexed[collection] = {str(row["id"]): row for row in rows}
        locales = sorted({locale for row in rows for locale in row["language"]})
        for raw_locale in sorted(set(locales) | {"ar", "en", "al", "ur", "kk"}):
            locale = "sq" if raw_locale == "al" else raw_locale
            matrix.append({
                "source": "sunnah-now", "version": "v0.1.1", "collection": collection, "locale": locale,
                "source_locale": raw_locale, "coverage": "collection_export" if raw_locale in locales else "locale_not_in_export",
                "translation_attribution": "edition_and_translator_unverified" if locale != "ar" else "original_arabic",
                "artifact": path.name, "archive_bytes": path.stat().st_size, "record_file_bytes": flat_bytes,
                **text_stats([(str(row["id"]), layer(row, raw_locale)) for row in rows] if raw_locale in locales else [], set(), locale == "ar"),
            })
        by_volume = defaultdict(list)
        chapter_groups = defaultdict(set)
        chapter_names = defaultdict(set)
        for row in rows:
            volume = row["metadata"]["volume"]["id"]
            chapter = row["metadata"]["chapter"]["id"]
            by_volume[volume].append(row["id"])
            chapter_groups[chapter].add(volume)
            chapter_names[(volume, chapter)].add((chapter_title(row, "ar"), chapter_title(row, "en")))
        structure[collection] = {
            "row_count": len(rows), "input_row_and_metadata_fields": [
                list(fields) for fields in sorted({
                    (tuple(sorted(row)), tuple(sorted(row["metadata"]))) for row in rows
                })
            ],
            "first_volume_rows": len(by_volume[min(by_volume)]),
            "volume_counts": {key: len(ids) for key, ids in sorted(by_volume.items())},
            "unique_volume_chapter_pairs": len(chapter_names),
            "unique_bare_chapter_ids": len(chapter_groups),
            "bare_chapter_ids_in_multiple_volumes": sum(len(v) > 1 for v in chapter_groups.values()),
            "volume_chapter_pairs_with_title_variants": sum(len(names) > 1 for names in chapter_names.values()),
            "empty_chapter_en_rows": sum(not chapter_title(row, "en").strip() for row in rows),
            "empty_chapter_en_pairs_all_rows": sum(all(not en.strip() for _, en in names) for names in chapter_names.values()),
            "empty_arabic_ids": [str(row["id"]) for row in rows if not layer(row, "ar").strip()],
            "empty_english_ids": [str(row["id"]) for row in rows if not layer(row, "en").strip()] if "en" in locales else None,
            "zero_id": "0" in indexed[collection],
            "dotted_ids": sum("." in str(row["id"]) for row in rows),
            "int_min": min(row["id"] for row in rows), "int_max": max(row["id"] for row in rows),
        }
        ints = sorted(int(key) for key in indexed[collection] if re.fullmatch(r"\d+", key))
        gaps = [(left + 1, right - 1) for left, right in zip(ints, ints[1:]) if right > left + 1]
        structure[collection]["internal_integer_gap_ranges"] = gaps
        structure[collection]["internal_integer_gap_count"] = sum(right - left + 1 for left, right in gaps)
        if collection == "bukhari":
            with ZipFile(path) as archive:
                chapter_dump = json.loads(archive.read("bukhari/chapter.json"))
            structure[collection]["chapter_dump_entries"] = len(chapter_dump)
            structure[collection]["chapter_dump_chapter_2_volumes"] = sorted({
                row["metadata"]["volume"]["id"] for chapter in chapter_dump if chapter["id"] == 2
                for row in chapter["hadiths"]
            })
            structure[collection]["chapter_2_last_loader_volume"] = max(chapter_groups[2])
        receipts.append(file_receipt(path, f"https://github.com/sunnah-now/database/releases/download/v0.1.1/{path.name}"))
    return indexed, structure


def fawaz_results(raw, matrix, receipts):
    indexed = {}
    grades = {}
    catalog = raw / "fawaz" / "editions.json"
    base = f"https://raw.githubusercontent.com/fawazahmed0/hadith-api/{FAWAZ_REV}"
    receipts.append(file_receipt(catalog, f"{base}/editions.json"))
    for book, definition in read_json(catalog).items():
        collection = SLUGS.get(book, book)
        for edition in definition["collection"]:
            name = edition["name"]
            path = raw / "fawaz" / "editions" / f"{name}.min.json"
            if not path.exists():
                raise ValueError(f"Missing declared Fawaz edition {name}")
            receipts.append(file_receipt(path, f"{base}/editions/{path.name}"))
            rows = read_json(path)["hadiths"]
            locale = LOCALES[name.split("-")[0]]
            index = {str(row["hadithnumber"]): row for row in rows}
            if len(index) != len(rows):
                raise ValueError(f"Repeated Fawaz ID in {name}")
            indexed[name] = index
            graded = {str(row["hadithnumber"]) for row in rows if any(
                (grade.get("grade") or "").strip() for grade in row["grades"]
            )}
            attribution = edition["author"]
            matrix.append({
                "source": "fawaz", "version": FAWAZ_REV, "collection": collection, "locale": locale,
                "edition": name, "coverage": "collection_edition_export",
                "translation_attribution": attribution if attribution != "Unknown" else "unverified",
                "attribution_role": "catalog_author_role_varies",
                "edition_source": edition["source"] or None, "edition_notes": edition["comments"] or None,
                "artifact": path.name, "record_file_bytes": path.stat().st_size,
                **text_stats([(str(row["hadithnumber"]), row["text"] or "") for row in rows], graded, locale == "ar"),
            })
            if name == f"ara-{book}":
                named = Counter(grade["name"] for row in rows for grade in row["grades"] if (grade["grade"] or "").strip())
                grades[collection] = {
                    "rows_with_grade": len(graded), "grader_counts": dict(named),
                    "rows_with_distinct_raw_grade_labels": sum(len({
                        grade["grade"] for grade in row["grades"] if (grade["grade"] or "").strip()
                    }) > 1 for row in rows),
                    "dotted_hadith_ids": sum("." in key for key in index),
                    "rows_with_arabic_number": sum(row.get("arabicnumber") is not None for row in rows),
                }
    return indexed, grades


def load_hadeethenc(archive_path):
    with ZipFile(archive_path) as archive, tempfile.TemporaryDirectory() as temporary:
        locale = archive_path.name.split(".")[0]
        member = f"{locale}.sqlite"
        target = Path(temporary) / member
        target.write_bytes(archive.read(member))
        with sqlite3.connect(f"{target.as_uri()}?mode=ro", uri=True) as db:
            db.row_factory = sqlite3.Row
            rows = [dict(row) for row in db.execute("SELECT * FROM hadeeths")]
            category_count = db.execute("SELECT count(*) FROM categories").fetchone()[0]
        return rows, category_count, target.stat().st_size


def enc_book_refs(row):
    attribution = row.get("attribution") or ""
    result = {
        slug for slug, pattern in ARABIC_BOOKS.items() if re.search(pattern, attribution)
    }
    if "متفق عليه" in attribution:
        result.update(("bukhari", "muslim"))
    return result


def csv_details(path, index, receipts, url):
    receipts.append(file_receipt(path, url))
    with path.open(encoding="utf-8-sig", newline="") as file:
        metadata = next(csv.reader(file))[0]
        rows = {int(row["id"]): row for row in csv.DictReader(file)}
    # Publisher rearranges typography between some exports. Compare passage fields before binding versions.
    comparable = [(key, row, index[key]) for key, row in rows.items() if key in index]
    release = re.search(r"Last update: ([0-9 :\-]+) \((v[\d.]+)\)", metadata)
    comparison = {
        "rows": len(rows), "publisher_updated_at": release.group(1), "publisher_version": release.group(2),
        "sqlite_shared_ids": len(comparable),
    }
    for src_field, export_field in (("hadeeth", "hadith_text"), ("hadeeth_ar", "hadith_text_ar")):
        if not comparable or src_field not in comparable[0][2] or export_field not in comparable[0][1]:
            continue
        comparison[f"{src_field}_exact_field_equal"] = sum(
            row[export_field] == db[src_field] for _, row, db in comparable
        )
        comparison[f"{src_field}_normalized_equal"] = sum(
            (arabic_key if src_field == "hadeeth_ar" else normalized_text)(row[export_field] or "")
            == (arabic_key if src_field == "hadeeth_ar" else normalized_text)(db[src_field] or "")
            for _, row, db in comparable
        )
    return comparison


def enc_results(raw, matrix, receipts):
    root = raw / "hadeethenc"
    expected = (root / "locales.txt").read_text().split()
    advertised_csv = dict(line.split() for line in (root / "csv-urls.tsv").read_text().splitlines() if line.strip())
    arabic_rows, _, _ = load_hadeethenc(root / "ar.sqlite.zip")
    arabic = {row["id"]: row for row in arabic_rows if row["current"] == 1}
    books = {identifier: enc_book_refs(row) for identifier, row in arabic.items()}
    editions = {}
    indexed = {}
    downloads_missing = []
    for locale in expected:
        path = root / f"{locale}.sqlite.zip"
        if not path.exists():
            downloads_missing.append(locale)
            continue
        rows, categories, sqlite_bytes = load_hadeethenc(path)
        index = {row["id"]: row for row in rows if row.get("current", 1) == 1}
        if len(index) != sum(row.get("current", 1) == 1 for row in rows):
            raise ValueError(f"Duplicate active HadeethEnc IDs for {locale}")
        if locale in {"ar", "en", "ru"}:
            indexed[locale] = index
        url = f"https://hadeethenc.com/downloads/sqlite/{path.name}"
        receipt = file_receipt(path, url)
        receipts.append(receipt)
        csv_url = advertised_csv.get(locale)
        csv_path = root / csv_url.rsplit("/", 1)[-1] if csv_url else None
        version = f"sha256:{receipt['sha256']}"
        has_grade = {key for key, row in index.items() if (row["grade"] or "").strip()}
        for collection in ("curated-encyclopedia", *ARABIC_BOOKS):
            subset = index.items() if collection == "curated-encyclopedia" else (
                (key, row) for key, row in index.items() if collection in books.get(key, ())
            )
            matrix.append({
                "source": "hadeethenc", "version": version, "collection": collection, "locale": locale,
                "coverage": "curated" if collection == "curated-encyclopedia" else "curated_attributed_subset",
                "translation_attribution": "HadeethEnc.com (individual credit absent in SQLite)" if locale != "ar" else "HadeethEnc.com Arabic edition",
                "publisher_csv_url": csv_url, "artifact": path.name, "archive_bytes": receipt["bytes"],
                "record_file_bytes": sqlite_bytes,
                **text_stats([(str(key), row["hadeeth"] or "") for key, row in subset], {str(key) for key in has_grade}, locale == "ar"),
            })
        editions[locale] = {
            "raw_rows": len(rows), "active_rows": len(index), "categories": categories,
            "exact_arabic_text_matches_current": sum(
                row.get("hadeeth_ar") == arabic[key]["hadeeth"] for key, row in index.items() if key in arabic
            ) if locale != "ar" else None,
            "arabic_version_matches_current": sum(
                row.get("ar_version") == arabic[key]["version"] for key, row in index.items() if key in arabic
            ) if locale != "ar" else None,
            "missing_from_current_arabic": len(index.keys() - arabic.keys()),
            "named_collection_attribution": sum(bool(books.get(key)) for key in index),
        }
        if csv_path is not None and csv_path.exists():
            editions[locale]["csv_comparison"] = csv_details(csv_path, index, receipts, csv_url)
    return indexed, editions, expected, downloads_missing


def compare_numbering(sunnah, fawaz):
    results = {}
    for book, collection in SLUGS.items():
        baseline = sunnah[collection]
        alternate = fawaz[f"ara-{book}"]
        shared = baseline.keys() & alternate.keys()
        verified_source_text = {
            key for key in shared if (left := arabic_key(layer(baseline[key], "ar")))
            and left == arabic_key(alternate[key]["text"] or "")
        }
        fawaz_by_text = defaultdict(list)
        sunnah_by_text = defaultdict(list)
        for key, row in alternate.items():
            if text := arabic_key(row["text"] or ""):
                fawaz_by_text[text].append(key)
        for key, row in baseline.items():
            if text := arabic_key(layer(row, "ar")):
                sunnah_by_text[text].append(key)
        unique_text = [
            (keys[0], fawaz_by_text[text][0]) for text, keys in sunnah_by_text.items()
            if len(keys) == len(fawaz_by_text[text]) == 1
        ]
        renamed = sorted((left, right) for left, right in unique_text if left != right)
        results[collection] = {
            "shared_id_count": len(shared), "shared_id_normalized_full_arabic_equal": len(verified_source_text),
            "baseline_ids_only": len(baseline.keys() - alternate.keys()),
            "fawaz_ids_only": len(alternate.keys() - baseline.keys()),
            "unique_normalized_arabic_matches": len(unique_text),
            "unique_normalized_matches_with_different_ids": len(renamed),
            "different_id_examples": renamed[:8],
        }
    return results


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("raw", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    matrix, receipts = [], []
    sunnah, structure = sunnah_results(args.raw, matrix, receipts)
    fawaz, grades = fawaz_results(args.raw, matrix, receipts)
    enc_data, enc, locales, missing = enc_results(args.raw, matrix, receipts)
    ar, en, ru = (enc_data[locale] for locale in ("ar", "en", "ru"))
    common = ar.keys() & en.keys() & ru.keys()
    same_revision = {key for key in common if en[key]["ar_version"] == ru[key]["ar_version"] == ar[key]["version"]}
    exact = {key for key in same_revision if en[key]["hadeeth_ar"] == ru[key]["hadeeth_ar"] == ar[key]["hadeeth"]}
    samples = [1751, 4303, 4560]
    assert set(samples) <= exact
    payload = {
        "snapshot_date_almaty": "2026-11-29",
        "permitted_use_by_source": RIGHTS,
        "coverage": matrix,
        "sunnah_now_structure": structure,
        "fawaz_grades_and_numbering": grades,
        "kazakh_export_advertised": {"sunnah-now": False, "fawaz": False, "hadeethenc": "kk" in locales},
        "hadeethenc_catalog_locales": locales,
        "hadeethenc_ar_en_ru_intersection": {
            "by_id": len(common), "with_matching_arabic_revision": len(same_revision),
            "with_matching_arabic_revision_and_exact_arabic_passage": len(exact),
            "sample_ids_matching_arabic_revision_and_exact_passage": samples,
        },
        "hadeethenc_unavailable_downloads": missing,
        "hadeethenc_locale_details": enc,
        "sunnah_now_fawaz_numbering": compare_numbering(sunnah, fawaz),
        "source_artifacts": receipts,
    }
    args.output.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n")


if __name__ == "__main__":
    main()
