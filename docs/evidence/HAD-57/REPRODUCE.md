# Reproduce the HAD-57 source audit

Use Python 3.12, curl and DuckDB 1.4.4. DuckDB reads QuranLab Parquet files. Poppler's `pdftotext` recreates the al-Qasim PDF layout snapshot when that derivative is missing. Use a directory outside the repository with at least 10 GB free for the snapshots and temporary files. The audit reads the files locally and writes counts, source references, and hashes.

The [HAD-57 handoff](https://linear.app/hadithly/issue/HAD-57) records the owner snapshot location. Rebuild older inputs with the [HAD-41 instructions](../HAD-41/README.md#reproduce-the-audit). Use the archived file with the recorded hash if a rolling URL has changed.

From the repository root, set the two input paths.

```sh
had57_raw=/path/outside/repository/HAD-57
had41_raw=/path/outside/repository/HAD-41/raw
audit=docs/evidence/HAD-57
mkdir -p "$had57_raw/baseline"
export TMPDIR="$had57_raw/baseline"
```

Restore the public input files. The downloader uses [coverage.json](coverage.json) as the receipt ledger. It reuses matching files. A changed or unavailable live snapshot requires the archived bytes, which are kept apart from Git. Rerun with `--source NAME` to select a single provider. The commands need no API keys or paid services.

```sh
python3 -B "$audit/download.py" "$had57_raw"
```

Convert the Parquet files under the books artifact directory.

```sh
python3 -m pip --disable-pip-version-check --no-cache-dir \
  install --target "$had57_raw/books/work/python" duckdb==1.4.4
PYTHONPATH="$had57_raw/books/work/python" \
  python3 -B "$audit/convert_quranlab.py" "$had57_raw/books"
```

Run the complete audit and compare the exported language grid. The replay validates all HAD-41 source receipts and all HAD-57 artifacts before comparing aggregates. It reads several gigabytes and may take a few minutes.

```sh
python3 -B "$audit/audit.py" "$had57_raw" "$had41_raw" "$had57_raw/replay" \
  --verify "$audit/coverage.json"
cmp "$audit/coverage.json" "$had57_raw/replay/coverage.json"
cmp "$audit/language-collection.csv" "$had57_raw/replay/language-collection.csv"
python3 -B "$audit/test_audit.py"
```

## Fields

- `sources` records access attempts, maintenance observations, upstream links, source-level rights, and more specific edition or locale rights. Terms and confidence descriptions refer to the captured material and proposed use. A software or adapter license applies to its stated scope.
- `coverage` contains one row per source, collection, edition, and locale. `full-book` means a source edition spans the work or its catalogue, with observed gaps still reflected in the counts. `curated` describes editorial selections and anthologies, even where the whole selected edition is present. `metadata` covers text in research/annotation corpora. `sample` covers non-exhaustive retrieval. `partial` also covers editions with an unresolved boundary or incomplete alignment.
- `dataset_details` records source-specific measured and declared information. For example, source catalogue card totals, indexed page counts, and actual narration fields are different measurements. An absent passage count for a sampled or blocked source gives no estimate of its total corpus.
- `candidate_summary` reports raw nonempty fields and set-based marginal figures. It compares within a collection and locale using a manual alias map. Related titles that have different publication or collection identities keep distinct keys. Unresolved library aliases can leave apparent extra coverage in the research-only metadata corpora.
- `language-collection.csv` uses the best measured edition count per collection, locale, and scope. It preserves the curated attribution subset as a separate column. The best count neither adds conflicting editions nor claims coverage for a known translation in another book. Always use the edition row for packaging.
- Each artifact receipt gives download bytes and SHA-256. Uncompressed size for ZIP, DOCX, and tar.gz sums the archived files. Parquet and PDF have their own internal encodings. For raw database, SQL, CSV, TSV, JSON, or JSONL files, `gzip_level_1_bytes` is an observed local compressed size, separate from network bytes. Replays verify pinned raw bytes and reuse the recorded compression and tar expansion sizes.

## Passage comparison

The audit keeps raw text in memory to measure nonempty fields and exact duplicate text. The report includes no passage text or per-passage hashes. Arabic comparison uses HAD-41's normalized Arabic function. Translation comparison uses Unicode NFC, case-folding, and whitespace folding. Source-specific adapters can remove display tags or line escapes in a separate comparison field. Diacritic counts and control-character checks refer to the original field. Some control marks are intentional. Nonempty fields can be short references, residual tags, or other placeholders. Machine markers give a lower bound on expressly labeled generated fields.

The overlap counts are candidates within a collection and locale. A signature differs when the text, chain, segmentation, or formatting exceeds the normalizer's rules. Known shared lineage still applies when exact-copy detection misses an edited field. The matrix keeps explicit upstream claims and exact numbers side by side. It performs pairwise overlaps and counts signatures absent from the HAD-41 baseline union and signatures absent from all other audited inputs. Neither value is a count of unique narrations or licensed passages.

The Arabic crosswalk uses Sunnah.now's seven snapshots, the primary Fawaz Arabic edition for each book, and HadeethEnc's current Arabic records. It preserves raw IDs, detects ambiguous identical text, and probes exact joins of adjacent Arabic records. Use joins as examples to review, since some split editions repeat or omit part of the chain. A translation is compared with Arabic only where there is an explicit association within its source. The current Fawaz export comparison uses its primary Arabic edition at the same source ID; this gives an edition-level probe. TOON translation rows deliberately carry no paired Arabic for this audit. Conflicting matches remain pending. The [HAD-41 replay](../HAD-41/README.md#reproduce-the-audit) checks the existing Hadithly link, Saved key, and reading anchor behavior.
