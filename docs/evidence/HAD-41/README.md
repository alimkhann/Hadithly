# Hadith source audit

Measured on November 29, 2026. [Coverage matrix and source checksums](coverage.json) records the inspected files, nonempty passage counts, duplicate counts, numbering comparisons, and published reuse terms. [Audit script](audit.py) regenerates the matrix from the downloaded snapshots. The corpus files stay outside this repository.

## Coverage measured from records

| Source | Scope | Nonempty passage fields | Downloaded bytes |
| --- | --- | --- | --- |
| Sunnah.now v0.1.1 | Seven collection archives, 40,414 rows | 40,412 Arabic, 34,102 English, 33,133 Urdu, 7,277 Albanian | 137,327,078 ZIP bytes |
| Fawaz Ahmed, commit `df57907` | Ten collections, 74 edition files, 36,512 rows across the ten main Arabic editions | Nine languages including Arabic. Bukhari has 7,580 English and 7,502 Russian fields. Muslim has 7,360 English and 2,719 Russian. | 311,092,110 minified edition JSON bytes |
| HadeethEnc official exports | One curated encyclopedia, 72 locale exports | 3,582 Arabic entries and 67,031 translation fields across 71 locales. English has 2,328 and Russian has 2,249. | 74,521,215 ZIP bytes for all SQLite exports. The Arabic, English and Russian CSV exports were downloaded separately. |

A nonempty field contains text after trimming whitespace. A short cross-reference, bracketed placeholder, or narrator-only field can pass that test. The matrix therefore also counts short fields. It records exact and normalized duplicate-text extras within each edition. Repeated text can represent separately published narrations, so those rows retain their IDs. For HadeethEnc, collection figures count named attribution in the Arabic edition, including both Bukhari and Muslim for the conventional joint attribution. A record can count under several books. The attribution counts represent a curated subset and provide neither complete book coverage nor a crosswalk. The archive sizes compare different formats and contents. [Sunnah.now release](https://github.com/sunnah-now/database/releases/tag/v0.1.1) · [Fawaz catalog](https://github.com/fawazahmed0/hadith-api/blob/df57907be35291c91ad6a6691180e22ca9920784/editions.json) · [HadeethEnc downloads](https://hadeethenc.com/en/home)

## Sunnah.now content and lookup

- Bukhari has 7,277 IDs in a continuous range. Arabic is populated across the book. English #6857 is blank. The English text of Fawaz's Arabic match, #7126, is a cross-reference. 65 Bukhari rows across 30 chapter groups have empty English chapter titles. The importer falls back to the Arabic source title.
- The Bukhari dump contains 97 volumes and 3,512 volume-scoped chapter pairs. It uses 196 bare chapter numbers, 166 of which recur across volumes. The flat chapter dump groups Bukhari chapter #2 across 94 volumes. The published API loader resets each bare chapter key on each volume iteration. A replay of that keying rule against the published data leaves the last group, volume 96, under chapter #2. Hadithly groups the Contents by volume and chapter and its Reader requests the volume or book list.
- Muslim includes introductory ID #0 and has three absent integer IDs inside its range, #4678, #7016, and #7020. Hadithly's position and offline contracts accept #0 while its public link parser rejects it. Nasa'i has two empty Arabic fields and 29 empty English fields. Mishkat has 6,275 Arabic and Urdu fields and no nonempty English passage. Tirmidhi goes from #3955 to #19955. Both IDs exist and that jump alone establishes no missing passage count.
- The 40,414 flat records provide zero structured per-passage grades. Hadithly displays a documented collection claim for Bukhari and Muslim and an unverified claim for the other five collections. The collection mapping also applies to Muslim's introductory records. The provider's published single-record route parses IDs as integers, rejects #0 and looks up a key that omits the collection. These are findings from the published source. The deployed authenticated route remains to be verified. [API model](https://github.com/sunnah-now/api/blob/9e08bdaea3862d4c37f66c8ca33b8d2eb100e8a9/src/lib/models.ts) · [API loader](https://github.com/sunnah-now/api/blob/9e08bdaea3862d4c37f66c8ca33b8d2eb100e8a9/scripts/load-data.ts) · [Exact-record route](https://github.com/sunnah-now/api/blob/9e08bdaea3862d4c37f66c8ca33b8d2eb100e8a9/src/app/api/early-access/book/%5Bslug%5D/hadith/%5BhadithId%5D/route.ts)

## Numbering and provenance

| Collection | Same ID in Sunnah.now and Fawaz | Same ID and normalized full Arabic equal | Unique normalized Arabic matches at different IDs |
| --- | ---: | ---: | ---: |
| Bukhari | 7,277 | 272 | 6,690 |
| Muslim | 7,560 | 4,885 | 78 |
| Nasa'i | 5,758 | 243 | 4,427 |
| Abu Dawood | 5,266 | 3,736 | 15 |
| Tirmidhi | 3,941 | 1,653 | 6 |
| Ibn Majah | 4,332 | 3,256 | 0 |

The comparison uses full Arabic, with diacritics and punctuation removed for matching and several common letter forms folded. Wording and chain differences can defeat this exact comparison. A unique equal string provides a candidate. A reviewed mapping also needs edition citations and passage boundaries. Bukhari #57 aligns across the two dumps. Sunnah.now Bukhari #1000 aligns with Fawaz #1028, and Sunnah.now #7277 aligns with Fawaz and Sunnah.com #7563. Sunnah.now #1220 has two Fawaz candidates, #1258 and #1259, with the same normalized Arabic. HadeethEnc #1751 cites both those numbers in its Bukhari edition and Muslim #939. HadeethEnc #4560 cites Bukhari #1 and #6953 and Muslim #1907. Its English and Russian editions include a longer wording and a variant. Keep each external reference qualified by source, edition, collection, and raw number. [Sunnah.com #7563](https://sunnah.com/bukhari:7563) · [HadeethEnc #1751](https://hadeethenc.com/en/browse/hadith/1751) · [HadeethEnc #4560](https://hadeethenc.com/en/browse/hadith/4560)

Fawaz ships JSON plus a line-by-line source tree. The catalog credits Muhsin Khan for Bukhari English, Abdullah Nirsha and Daura.com editors for Bukhari Russian and Abdul Hamid Siddiqui for Muslim English. Many fields have unknown authorship. A (catalog author) field can also name the original compiler, so check the role. Abu Dawood, Nasa'i, Ibn Majah and Tirmidhi include multiple named graders and differing raw labels. Muslim and Bukhari have empty structured grade lists. The Fawaz Bukhari Arabic edition contains 26 dotted subreferences. The two sources have 8 and 311 normalized duplicate-text extras in Bukhari Arabic respectively. Keep the source's display text and grade wording, including whether a grade applies to a chain or an entire narration. [Fawaz provenance](https://github.com/fawazahmed0/hadith-api/blob/df57907be35291c91ad6a6691180e22ca9920784/References.md)

## HadeethEnc versions and terms

Arabic v1.8.0, English v1.25.0, and Russian v2.25.0 were bound by exact passage equality and IDs across each CSV and matching SQLite export. The 2,249 shared IDs yield 2,222 shared current Arabic revisions and 2,221 exact Arabic passage matches after the revision check. All three locale exports populate the grade field for every row. The Arabic export includes bibliographic references. The SQLite files credit the encyclopedia at edition level and lack a named translator field. Preserve named publisher and translator credits when available. The graph of category links and the official explanations, benefits, grade, citations and raw fields belong with the edition. Verify separate editorial entries by ID, even when their narration is similar.

HadeethEnc's download terms allow republication while preserving content and version information, crediting the publisher, forwarding corrections, adopting updates, and avoiding inappropriate advertising. Its publisher's developer policy expressly permits offline storage, apps and websites, commercial projects, and format conversion that preserves text and metadata. It covers search, indexing, retrieval-augmented generation, and AI assistants under its conditions. Track separate authority for training or other processing outside that scope. The pricing section discusses physical copies and objects to excessive pricing of content. A paid digital pack or a subscription paywall for the publisher's text needs a separate scope decision. The preferred path is a free, attributed pack in the app. [HadeethEnc terms](https://hadeethenc.com/en/home) · [Pinned publisher policy](https://github.com/IslamHouse-API/multilingual-quran-hadith-islamic-content-database-api-hub/blob/2d8afef6ad3b994f2e21f06671497157b0b8cf1e/README.md)

Sunnah.now explicitly offers offline-use dumps and publishes the API software under MIT. The publisher's invitation and software terms leave edition-level translation sublicensing open. Fawaz's [repository Unlicense](https://github.com/fawazahmed0/hadith-api/blob/df57907be35291c91ad6a6691180e22ca9920784/LICENSE) also needs to be read alongside individual third-party editions. This matrix describes the public terms for these snapshots. Private grants are tracked separately. [Sunnah.now downloads](https://db.sunnah.now/) · [Sunnah.now API license](https://docs.sunnah.now/)

## Reproduce the audit

Download the files named by `source_artifacts` in [coverage.json](coverage.json). The raw folder contains:

- `sunnah/` with the seven Sunnah.now ZIPs.
- `fawaz/editions.json` and `fawaz/editions/` with the 74 minified editions.
- `hadeethenc/` with the 72 SQLite ZIPs and the Arabic, English and Russian CSVs. Put the locale codes from `hadeethenc_catalog_locales` in `locales.txt`, one per line. Put each locale and its `publisher_csv_url` in `csv-urls.tsv`, separated by a tab. The SQLite URLs are rolling. Compare each checksum before calling a download the same snapshot.

Run from the repository root.

```sh
python3 docs/evidence/HAD-41/audit.py /path/to/raw /tmp/had41-coverage.json
cmp docs/evidence/HAD-41/coverage.json /tmp/had41-coverage.json
```

The [compatibility replay](compatibility-replay.ts) exercises the existing Contents builder, link resolver, Saved mutation and reading position after a changed layout. It uses an in-memory Convex test instance. It also checks that two locales can use a separate curated collection key in the pack shape and that the builder rejects them under Bukhari's key. The replay authorizes a synthetic test fixture only. It makes no calls to a deployed environment.

With the backend packages and generated Convex bindings available locally, extract the two Sunnah.now JSON files and the English and Russian HadeethEnc SQLite databases into their respective raw folders. Create `hadeethenc/replay-passages.json` under the raw folder. The file maps `en` and `ru` to arrays of `{id, text}` objects for IDs 1751, 4303, and 4560 in that order. Copy the replay to the test directory temporarily.

```sh
cp docs/evidence/HAD-41/compatibility-replay.ts backend/convex/had41-replay.test.ts
HAD41_RAW=/path/to/raw npm --prefix backend test -- convex/had41-replay.test.ts
rm backend/convex/had41-replay.test.ts
```
