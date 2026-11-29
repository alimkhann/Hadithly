"""Audit pinned research inputs and write aggregate evidence without passage text."""

import argparse
import csv
import importlib.util
import json
import re
import tarfile
import unicodedata
import zlib
from collections import Counter, defaultdict
from dataclasses import dataclass, field
from functools import lru_cache
from hashlib import sha256
from pathlib import Path
from zipfile import ZipFile, is_zipfile

from baseline import BASELINE_DIR, SOURCES, had41, verify_inputs
from baseline import records as baseline_records

ROOT = Path(__file__).resolve().parent
RIGHTS = (
    "native_display", "public_web", "commercial_display", "offline_redistribution",
    "adaptation", "ai_assist", "ai_training",
)
SCOPES = {"full-book", "partial", "curated", "abridged", "metadata", "sample", "unknown"}
ALIASES = {
    "abudawud": "abu-dawood", "abudood": "abu-dawood", "abu-dawud": "abu-dawood",
    "abu-daud": "abu-dawood", "abudaud": "abu-dawood", "nasai": "sunan-nasai",
    "ibnmajah": "ibn-majah", "ibnmaja": "ibn-majah", "ibn-maja": "ibn-majah",
    "mishkat": "mishkat-al-masabih", "muwatta": "malik",
    "riyadh": "riyadussalihin", "riyad": "riyadussalihin", "riyadh-al-salihin": "riyadussalihin",
    "riyad-as-salihin": "riyadussalihin", "riyadussaliheen": "riyadussalihin",
    "aladab_almufrad": "adabmufrad", "adab-al-mufrad": "adabmufrad",
    "bulugh-al-maram": "bulugh", "nawawi40": "nawawi-forty",
    "forty-nawawi": "nawawi-forty", "nawawi": "nawawi-forty",
    "bulugh_almaram": "bulugh", "hadeethenc": "curated-encyclopedia",
    "ibn_majah": "ibn-majah", "mishkat_almasabih": "mishkat-al-masabih",
    "riyad_assalihin": "riyadussalihin", "riyadhussalihin": "riyadussalihin",
}
HAS_ARABIC = re.compile(r"[\u0620-\u064a\u066e-\u06d3\u06fa-\u06fc]")
HAS_MARK = re.compile(r"[\u064b-\u065f\u0670]")
HAS_CONTROL = re.compile(r"[\x00-\x08\x0b\x0c\x0e-\x1f\u202a-\u202e\u2066-\u2069]")
CHECKS = (
    "nonempty", "with_comparison_key", "short_40_or_less", "placeholder_like",
    "flagged_machine_translation", "replacement_character", "control_character",
    "arabic_script", "arabic_diacritics", "translation_equals_paired_arabic",
    "known_translation_and_comparable_arabic", "known_translation_with_same_arabic",
    "known_translation_with_different_arabic",
    "non_decimal_display_id", "missing_display_id", "with_chapter", "with_narrator",
    "with_reference", "with_grade", "with_translator", "with_commentary", "with_matn",
)
PLACEHOLDER = re.compile(
    r"^(?:[\[<(]\s*)?(?:n/?a|none|null|no translation|translation (?:not available|missing)|"
    r"not translated|not available|coming soon|[-—…]+)(?:\s*[\])>])?[.!]?$", re.IGNORECASE
)
ARABIC_FOLDS = str.maketrans("أإآٱى", "ااااي", "ـ۞۩")
ARABIC_FOLDS.update({
    code: None for code in range(0x110000) if unicodedata.category(chr(code)).startswith("M")
})


def canonical_collection(value):
    key = value.strip().lower()
    return ALIASES.get(key, key)


def digest(value):
    return sha256(value.encode("utf-8")).digest()[:16]


def translation_key(text):
    return " ".join(unicodedata.normalize("NFC", text).casefold().split())


def text_key(text, locale):
    return arabic_key(text) if locale == "ar" else translation_key(text)


@lru_cache(maxsize=32768)
def arabic_key(text):
    # Apply the HAD-41 comparison rules without a Python loop over each passage.
    comparison = unicodedata.normalize("NFKC", text).translate(ARABIC_FOLDS)
    return had41.normalized_text(comparison)


def load_json(path):
    return json.loads(path.read_text(encoding="utf-8"))


def load_module(path):
    spec = importlib.util.spec_from_file_location(f"extract_{path.stem}", path)
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


def receipt(folder, item, previous):
    path = (folder / item["path"]).resolve()
    if not path.is_relative_to(folder.resolve()):
        raise ValueError(f"Artifact escapes its input directory: {item['path']}")
    if not item["url"].startswith("https://") or not item["version"]:
        raise ValueError(f"Missing pinned source information for {path.name}")

    hasher = sha256()
    uncompressed = None
    compressed = None
    archive = is_zipfile(path) if path.suffix.lower() in {".zip", ".docx"} else False
    raw = path.suffix.lower() in {".csv", ".tsv", ".json", ".jsonl", ".db", ".sqlite", ".sql"}
    # Already compressed formats retain their delivered byte size.
    compressor = zlib.compressobj(1, wbits=31) if raw and previous is None else None
    if compressor:
        compressed = 0
    with path.open("rb") as file:
        for block in iter(lambda: file.read(1024 * 1024), b""):
            hasher.update(block)
            if compressor:
                compressed += len(compressor.compress(block))
    if compressor:
        compressed += len(compressor.flush())
    if archive:
        with ZipFile(path) as zipped:
            uncompressed = sum(member.file_size for member in zipped.infolist())
    elif path.name.endswith(".tar.gz"):
        if previous:
            uncompressed = previous["uncompressed_bytes"]
        else:
            with tarfile.open(path, "r|gz") as archived:
                uncompressed = sum(member.size for member in archived if member.isfile())
    elif raw:
        uncompressed = path.stat().st_size

    checksum = hasher.hexdigest()
    if previous:
        compressed = previous.get("gzip_level_1_bytes")
    result = {
        **item,
        "bytes": path.stat().st_size,
        "sha256": checksum,
        "uncompressed_bytes": uncompressed,
        "gzip_level_1_bytes": compressed,
    }
    if previous and result != previous:
        raise ValueError(f"Pinned artifact differs: {path}")
    if item.get("publisher_sha256", item.get("sha256", checksum)) != checksum:
        raise ValueError(f"Publisher checksum differs: {path}")
    return result


class BaselineIndex:
    def __init__(self, rows):
        self.words = defaultdict(set)
        self.cells = set()
        self.locales = set()
        self.arabic_ids = defaultdict(dict)
        self.anchors = defaultdict(lambda: defaultdict(list))
        self.adjacent_arabic = defaultdict(lambda: defaultdict(list))
        self.translated_arabic = defaultdict(set)
        self.translation_to_arabic = defaultdict(lambda: defaultdict(set))
        self.raw_at_display_id = defaultdict(lambda: defaultdict(set))
        previous = {}
        for row in rows:
            collection = canonical_collection(row["collection"])
            locale = row["locale"]
            source = row["source"]
            identifier = row["id"]
            text = row["text"]
            self.raw_at_display_id[source, collection, locale][identifier].add(digest(text))
            if not text.strip():
                continue
            normalized = text_key(text, locale)
            if not normalized:
                continue
            self.words[source, collection, locale].add(digest(normalized))
            self.cells.add((collection, locale))
            self.locales.add(locale)
            if locale == "ar" and row.get("crosswalk_edition", True):
                key = digest(normalized)
                self.arabic_ids[source, collection][identifier] = key
                self.anchors[source, collection][key].append(identifier)
                if pair := previous.get((source, collection)):
                    previous_id, previous_text = pair
                    joined = digest(f"{previous_text} {normalized}")
                    self.adjacent_arabic[source, collection][joined].append((previous_id, identifier))
                previous[source, collection] = identifier, normalized
            elif locale != "ar" and row.get("arabic"):
                normalized_arabic = arabic_key(row["arabic"])
                if normalized_arabic:
                    key = digest(normalized_arabic)
                    self.translated_arabic[collection, locale].add(key)
                    self.translation_to_arabic[collection, locale][digest(normalized)].add(key)


def audit_id(row):
    # A source can publish the same display ID in separate sections.
    return str(row.get("record_id", row["id"]))


def is_machine_labeled(row):
    return row.get("translation_kind") in {"machine", "ai", "ai-assisted"} or bool(
        re.search(r"\[(?:ai[- ]translation|machine translation)\]", row["text"], re.IGNORECASE)
    )


@dataclass
class Edition:
    source: str
    collection: str
    edition: str
    locale: str
    compare_arabic: bool = True
    scopes: set = field(default_factory=set)
    versions: set = field(default_factory=set)
    ids: Counter = field(default_factory=Counter)
    display_ids: Counter = field(default_factory=Counter)
    nonempty_ids: set = field(default_factory=set)
    raw_texts: set = field(default_factory=set)
    texts: set = field(default_factory=set)
    counts: Counter = field(default_factory=Counter)
    baseline_id_stats: Counter = field(default_factory=Counter)
    arabic: dict = field(default_factory=dict)
    arabic_counts: Counter = field(default_factory=Counter)
    examples: dict = field(default_factory=dict)
    previous_arabic: tuple | None = None
    joins: dict = field(default_factory=dict)
    translators: set = field(default_factory=set)
    upstreams: set = field(default_factory=set)

    def add(self, row, translation_baseline, baseline_ids=()):
        text = row["text"]
        identifier = audit_id(row)
        display = str(row["id"])
        self.ids[identifier] += 1
        self.display_ids[display] += 1
        scope = row.get("scope", "unknown")
        if scope not in SCOPES:
            raise ValueError(f"Invalid scope {scope!r} in {self.source} {self.edition}")
        self.scopes.add(scope)
        if row.get("version"):
            self.versions.add(str(row["version"]))
        if row.get("translator"):
            self.translators.add(row["translator"])
        if row.get("upstream"):
            self.upstreams.add(row["upstream"])
        if self.ids[identifier] > 1:
            self.examples.setdefault("duplicate_source_id", display)
        if not display.isdecimal():
            self.counts["non_decimal_display_id"] += 1
            self.examples.setdefault("non_decimal_display_id", display)
        self.counts["missing_display_id"] += not display.strip()
        if not text.strip():
            self.examples.setdefault("blank", display)
            return

        self.counts["nonempty"] += 1
        self.nonempty_ids.add(identifier)
        raw_key = digest(text)
        self.raw_texts.add(raw_key)
        for source, index in baseline_ids:
            if raw_values := index.get(display):
                self.baseline_id_stats[source, "shared_display_id"] += 1
                self.baseline_id_stats[source, "exact_text_at_display_id"] += raw_key in raw_values
        normalized = text_key(row.get("comparison_text", text), self.locale)
        text_digest = digest(normalized) if normalized else None
        if text_digest:
            self.counts["with_comparison_key"] += 1
            if text_digest in self.texts:
                self.examples.setdefault("duplicate_comparison_text", display)
            self.texts.add(text_digest)
        else:
            self.examples.setdefault("no_comparison_key", display)
        checks = {
            "short_40_or_less": len(text.strip()) <= 40,
            "placeholder_like": bool(PLACEHOLDER.fullmatch(text.strip())),
            "flagged_machine_translation": is_machine_labeled(row),
            "replacement_character": "\ufffd" in text,
            "control_character": bool(HAS_CONTROL.search(text)),
            "arabic_script": bool(HAS_ARABIC.search(text)),
            "arabic_diacritics": bool(HAS_MARK.search(text)),
            **{f"with_{key}": bool(row.get(key)) for key in (
                "chapter", "narrator", "reference", "grade", "translator", "commentary", "matn"
            )},
        }
        for key, found in checks.items():
            self.counts[key] += found
        if self.locale == "ar" and not self.compare_arabic:
            return
        arabic = row.get("comparison_arabic", row.get("arabic"))
        arabic_normalized = normalized if self.locale == "ar" else arabic_key(arabic or "")
        if arabic_normalized:
            arabic_digest = digest(arabic_normalized)
            # Record IDs remain disambiguated even when display references collide.
            self.arabic[identifier] = (display, arabic_digest)
            self.arabic_counts[arabic_digest] += 1
            if self.locale != "ar":
                if checks["arabic_script"] and arabic_key(text) == arabic_normalized:
                    self.counts["translation_equals_paired_arabic"] += 1
                if prior_arabic := translation_baseline.get(text_digest):
                    self.counts["known_translation_and_comparable_arabic"] += 1
                    verdict = "same" if arabic_digest in prior_arabic else "different"
                    self.counts[f"known_translation_with_{verdict}_arabic"] += 1
            if self.locale == "ar":
                if self.previous_arabic:
                    previous_id, previous_text = self.previous_arabic
                    key = digest(f"{previous_text} {arabic_normalized}")
                    self.joins[key] = previous_id, display
                self.previous_arabic = display, arabic_normalized

    def mapping(self, baseline, source):
        target = baseline.anchors[source, self.collection]
        candidates = baseline.arabic_ids[source, self.collection]
        counts = Counter()
        examples = defaultdict(list)
        if not candidates:
            return None
        existing_translations = baseline.translated_arabic[self.collection, self.locale]
        adjacent_arabic = baseline.adjacent_arabic[source, self.collection]
        for identifier, (display, key) in self.arabic.items():
            references = target.get(key, [])
            if display in candidates:
                counts["same_display_id"] += 1
                counts["same_display_id_and_arabic"] += candidates[display] == key
            if not references:
                counts["no_exact_arabic_candidate"] += 1
                if pairs := adjacent_arabic.get(key):
                    counts["candidate_equals_join_of_two_baseline_rows"] += 1
                    examples["candidate_equals_join_of_two_baseline_rows"].append({
                        "candidate_id": display, "baseline_ids": list(pairs[0]),
                    })
                continue
            if len(references) > 1 or self.arabic_counts[key] > 1 or self.ids[identifier] > 1:
                status = "ambiguous_exact_candidate"
            elif display == references[0]:
                status = "unique_same_display_id"
            else:
                status = "unique_different_display_id"
            counts[status] += 1
            if status.startswith("unique") and self.locale != "ar" and key not in existing_translations:
                counts["unique_candidate_without_baseline_translation_on_same_arabic"] += 1
            if status != "unique_same_display_id" and len(examples[status]) < 4:
                examples[status].append({"candidate_id": display, "baseline_ids": references[:8]})
        for key, pair in self.joins.items():
            if references := target.get(key):
                counts["two_candidate_rows_join_to_one_baseline_text"] += 1
                examples["two_candidate_rows_join_to_one_baseline_text"].append({
                    "candidate_ids": list(pair), "baseline_ids": references[:8],
                })
        return {"counts": dict(counts), "examples": {key: rows[:4] for key, rows in examples.items()}}

    def result(self, baseline, rights):
        matches = {
            source: self.texts & baseline.words.get((source, self.collection, self.locale), set())
            for source in SOURCES
        }
        mappings = {
            source: mapping for source in SOURCES
            if self.arabic and (mapping := self.mapping(baseline, source)) is not None
        }
        unique = self.texts - set().union(*matches.values())
        # Gaps in pure integer labels are structural signals. They are not missing narrations.
        digits = {int(value) for value in self.display_ids if re.fullmatch(r"[0-9]{1,12}", value)}
        numeric_span = max(digits) - min(digits) + 1 if digits else 0
        return {
            "source": self.source, "collection": self.collection, "edition": self.edition,
            "locale": self.locale, "scopes": sorted(self.scopes), "versions": sorted(self.versions),
            "translation_credits": sorted(self.translators),
            "declared_upstreams": sorted(self.upstreams),
            "rights": rights,
            "rows": sum(self.ids.values()), "unique_source_ids": len(self.ids),
            "empty_fields": sum(self.ids.values()) - self.counts["nonempty"],
            "id_collision_extra_rows": sum(self.ids.values()) - len(self.ids),
            "display_id_collision_extra_rows": sum(self.display_ids.values()) - len(self.display_ids),
            "integer_label_gaps": numeric_span - len(digits) if len(digits) == len(self.display_ids) else None,
            "unique_nonempty_ids": len(self.nonempty_ids),
            "raw_duplicate_text_extra_rows": self.counts["nonempty"] - len(self.raw_texts),
            "comparison_duplicate_text_extra_rows": self.counts["with_comparison_key"] - len(self.texts),
            "distinct_comparison_texts": len(self.texts),
            "with_paired_arabic": len(self.arabic) if self.locale != "ar" else None,
            "baseline_text_matches": {source: len(values) for source, values in matches.items()},
            "baseline_display_id_matches": {
                source: {
                    field: self.baseline_id_stats[source, field]
                    for field in ("shared_display_id", "exact_text_at_display_id")
                }
                for source in SOURCES if (source, self.collection, self.locale) in baseline.raw_at_display_id
            },
            "distinct_texts_absent_from_baselines_same_collection_locale": len(unique),
            "arabic_crosswalk_candidates": mappings,
            "examples": self.examples,
            **{key: self.counts[key] for key in CHECKS},
        }


def normalize_source(source):
    return {
        **source,
        "rights": {
            **dict.fromkeys(RIGHTS, "unknown"),
            **source.get("rights", {}),
        },
    }


def collect_sources(raw, groups, prior, baseline):
    sources = {}
    editions = {}
    details = {}
    edition_baselines = {}
    mapped_collections = {collection for (_, collection), values in baseline.arabic_ids.items() if values}
    old_artifacts = {
        (source["id"], item["path"]): item
        for source in prior.get("sources", [])
        for item in source["artifacts"]
    }
    for group in groups:
        print(f"Measuring {group} snapshots.", flush=True)
        folder = raw / group
        manifest = load_json(ROOT / f"{group}.json")
        allowed = set()
        for source in manifest["sources"]:
            name = source["id"]
            if name in sources:
                raise ValueError(f"Repeated source: {name}")
            allowed.add(name)
            inputs = [
                receipt(folder, item, old_artifacts.get((name, item["path"])))
                for item in source.get("artifacts", [])
            ]
            if prior and any((name, item["path"]) not in old_artifacts for item in inputs):
                raise ValueError(f"Unpinned input for {name}")
            sources[name] = normalize_source({**source, "group": group, "artifacts": inputs})

        adapter = load_module(ROOT / f"extract_{group}.py")
        if hasattr(adapter, "details"):
            details.update(adapter.details(folder))
        for row in adapter.records(folder):
            if row["source"] not in allowed:
                raise ValueError(f"Record from undeclared source: {row['source']}")
            key = (
                row["source"], canonical_collection(row["collection"]),
                row["edition"], row["locale"].replace("_", "-"),
            )
            if key not in editions:
                editions[key] = Edition(*key, compare_arabic=key[1] in mapped_collections)
                edition_baselines[key] = [
                    (label, index) for label in SOURCES
                    if (index := baseline.raw_at_display_id.get((label, key[1], key[3])))
                ]
            editions[key].add(
                row, baseline.translation_to_arabic.get((key[1], key[3]), {}), edition_baselines[key]
            )
    return sources, editions, details


def summarize(sources, editions, result, baseline):
    results_by_source = defaultdict(list)
    languages = defaultdict(set)
    signatures = defaultdict(set)
    for row in result:
        results_by_source[row["source"]].append(row)
    for (source, collection, edition, locale), value in editions.items():
        if value.texts:
            languages[source].add((collection, locale))
            signatures[source, collection, locale].update(value.texts)

    for name, source in sorted(sources.items()):
        rows = results_by_source[name]
        cells = languages[name]
        marginal = 0
        exclusive = 0
        overlaps = Counter()
        for collection, locale in cells:
            current = signatures[name, collection, locale]
            previous = set().union(*(
                baseline.words.get((other, collection, locale), set()) for other in SOURCES
            ))
            marginal += len(current - previous)
            seen_in_other_candidates = set()
            for other in sources:
                if other != name and (collection, locale) in languages[other]:
                    shared = current & signatures[other, collection, locale]
                    if shared:
                        overlaps[other] += len(shared)
                        seen_in_other_candidates.update(shared)
            exclusive += len(current - previous - seen_in_other_candidates)
        yield {
            "source": name,
            "status": source["status"],
            "edition_locale_cells": len(rows),
            "rows": sum(row["rows"] for row in rows),
            "nonempty_fields": sum(row.get("nonempty", 0) for row in rows),
            "collections_with_text": len({collection for collection, _ in cells}),
            "locales_with_text": sorted({locale for _, locale in cells}),
            "locales_absent_from_all_baselines": sorted({locale for _, locale in cells} - baseline.locales),
            "new_collection_locale_cells": [list(cell) for cell in sorted(cells - baseline.cells)],
            "collection_locale_text_signatures_absent_from_baselines": marginal,
            "signatures_unique_among_audited_sources": exclusive,
            "overlap_with_candidates_same_collection_locale": dict(sorted(overlaps.items())),
            "artifact_bytes": sum(item["bytes"] for item in source["artifacts"]),
        }


def language_matrix(path, result, historical):
    # The grid uses maximum nonempty fields per edition/source, never summed aliases.
    cells = defaultdict(lambda: defaultdict(int))
    for row in historical["coverage"]:
        if row["nonempty"]:
            key = canonical_collection(row["collection"]), row["locale"]
            label = "curated-attribution" if row["coverage"] == "curated_attributed_subset" else "baseline"
            cells[key][f"{label}_best_nonempty"] = max(cells[key][f"{label}_best_nonempty"], row["nonempty"])
    for row in result:
        key = row["collection"], row["locale"]
        for scope in row["scopes"]:
            label = f"{scope}_best_nonempty"
            cells[key][label] = max(cells[key][label], row.get("nonempty", 0))
    columns = ["baseline", "curated-attribution", *sorted(SCOPES)]
    with path.open("w", encoding="utf-8", newline="") as file:
        writer = csv.writer(file, lineterminator="\n")
        writer.writerow(["collection", "locale", *(f"{column}_best_nonempty" for column in columns)])
        for (collection, locale), values in sorted(cells.items()):
            writer.writerow([collection, locale, *(values.get(f"{column}_best_nonempty", "") for column in columns)])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("raw", type=Path)
    parser.add_argument("had41_raw", type=Path)
    parser.add_argument("output", type=Path)
    parser.add_argument("--groups", nargs="+", default=["books", "wrappers", "regional", "graph"])
    parser.add_argument("--verify", type=Path, help="Verify SHA-256 and compare totals against committed evidence")
    args = parser.parse_args()
    historical = load_json(BASELINE_DIR / "coverage.json")
    prior = load_json(args.verify) if args.verify else {}
    verify_inputs(args.had41_raw, historical)
    baseline = BaselineIndex(baseline_records(args.had41_raw))
    sources, editions, details = collect_sources(args.raw, args.groups, prior, baseline)
    rows = [
        value.result(baseline, {
            **sources[value.source]["rights"],
            **sources[value.source].get("edition_rights", {}).get(value.edition, {}),
            **sources[value.source].get("edition_rights", {}).get(f"{value.edition}|{value.locale}", {}),
        })
        for _, value in sorted(editions.items())
    ]
    result = {
        "schema_version": 1,
        "baseline": {
            "checkpoint": "eb79dec23e62e4c8ba5d087b18e30a3cc82d47f1",
            "matrix": "../HAD-41/coverage.json", "locales": sorted(baseline.locales),
            "edition_locale_rows": len(historical["coverage"]),
            "publication": {
                "sunnah-now": {
                    "scope": "Owner-confirmed Bukhari English pilot. Bind the exact edition and uses before export.",
                    "evidence": "https://linear.app/hadithly/issue/HAD-21",
                },
                "hadeethenc": {
                    "scope": "Publisher conditions on unchanged content, attribution, updates, and uses apply.",
                    "evidence": "https://hadeethenc.com/en/home",
                },
                "fawaz": {"scope": "Edition-level source authority unresolved. Research comparison."},
            },
        },
        "sources": [sources[name] for name in sorted(sources)],
        "candidate_summary": list(summarize(sources, editions, rows, baseline)),
        "dataset_details": details,
        "coverage": rows,
    }
    if prior and result != prior:
        raise ValueError("Audit did not reproduce the committed evidence")
    args.output.mkdir(parents=True, exist_ok=True)
    write_matrix(args.output / "coverage.json", result)
    language_matrix(args.output / "language-collection.csv", rows, historical)


def write_matrix(path, result):
    # Keep each edition on one line to limit checked-in evidence size.
    with path.open("w", encoding="utf-8") as file:
        metadata = {key: value for key, value in result.items() if key != "coverage"}
        file.write(json.dumps(metadata, ensure_ascii=False, indent=2, sort_keys=True)[:-2])
        file.write(',\n  "coverage": [\n')
        for index, row in enumerate(result["coverage"]):
            if index:
                file.write(",\n")
            file.write(f"    {json.dumps(row, ensure_ascii=False, sort_keys=True, separators=(',', ':'))}")
        file.write("\n  ]\n}\n")


if __name__ == "__main__":
    main()
