# Hadithly corpus recommendation

November 29, 2026 · [HAD-57](https://linear.app/hadithly/issue/HAD-57)

Begin with **direct HadeethEnc translations, print-based Samt Arabic editions, and attributable regional translations**. Use **Sunnah.now for the existing Reader and the scoped Bukhari English pilot**. Use **Fawaz, official Sunnah.com references, and al-Jami** to validate editions, numbers, and scholarly metadata. Begin Kazakh development with Rowad's Nawawi edition and the Nauan Hazret Riyadh edition where the terms permit. Preserve the existing Reader identities as coverage grows.

| Role | First choice | Next choice |
| --- | --- | --- |
| Complete books in Arabic | Samt v0.1.0. The release has print provenance, correction history, alternate references, and separated annotation fields. Its plain Arabic needs a Reader quality check. | mhashim6 offers vocalized Arabic from nine books. Trace the Islam Ware digitization and record the commentary rights question before hosted use. Use Fawaz and Turath as witnesses. |
| Complete-book translations | The owner-confirmed Sunnah.now Bukhari English pilot, once HAD-17 binds the exact edition, entries, attribution, and granted uses. | Use Fawaz and HadithHub where their terms permit comparison and development. Start with editions with clear credits, aligned Arabic, and high coverage. Check exact edition rights before hosted use. |
| Curated multilingual content | Direct HadeethEnc exports. Begin with the pinned Arabic, English and Russian snapshots already selected for HAD-45. Keep the encyclopedia taxonomy, official explanations, and publisher corrections. | Rowad's Kazakh Nawawi and the Nauan Hazret Riyadh edition. Treat each as a separate edition. Record any unresolved display, commercial, or offline use in the release review. |
| Scholarly metadata | HadeethEnc's existing attributed citations and grade scope for its own entries. Use attributed Fawaz Sunan grades and official Sunnah.com references for comparison. | al-Jami for isnad, narrator, criticism, and route research. Verify the original digitization and right to reuse each metadata layer before any app-visible import. Sanadset and LK are secondary validation witnesses. |

The [coverage and rights matrix](coverage.json) records the measured editions, nonempty fields, file hashes, sizes, overlap, provenance and permitted-use evidence. The [language-by-collection grid](language-collection.csv) compares the best observed count per scope. The [provider notes](PROVIDERS.md) document upstream lineage and access limits. [Reproduce the audit](REPRODUCE.md) from the pinned artifacts. The earlier [HAD-41 audit](../HAD-41/README.md) retains the 829 baseline rows and existing-link replay.

The expanded audit accounts for 30 sources and wrappers, 202 artifact receipts, and 2,514 source-edition-locale rows. The inspected passage inputs contain 4,813,208 fields, with 4,717,638 nonempty. These totals include overlapping sources, alternate editions, Arabic, research corpora, preview records, and generated translations. The raw downloads total 4.06 GB and stay outside Git.

## Development and release

Prioritize implementation, corpus coverage, integrity, performance, and
usability. Extend coverage toward all usable collections, editions, and
languages. Reuse adapters and the existing evidence for HadeethEnc, Fawaz,
Samt, Sunnah.com, Sunnah.now, HadithHub, IslamHouse, Turath, mhashim6, and
the other audited sources. The measured priorities below are starting points.

1. Use public APIs, downloads, and source material within their applicable
   terms. Respect source restrictions, rate limits, and access controls.
   Use synthetic fixtures when source terms exclude the test use.
2. Preserve complete upstream snapshots where permitted. Keep original text,
   attribution, edition, numbering, provenance, and authenticity intact.
   Keep normalized search data separate. Mark failed alignments as missing
   and quarantine malformed or ambiguous entries without editing the source.
3. Continue permitted local ingestion, adapters, Reader integration, search,
   offline installer work, and synthetic tests when hosted rights are open.
   Record a source-specific open question once in the existing inventory.
   Link it from the [pre-launch review](../../OPEN_GATES.md#corpus-rights-review).
   Revisit the evidence when the intended use, source revision, or terms change.
4. Keep core reading and downloads free. Subscriptions cover additional
   features. Apply published terms when they cover the exact hosted or public
   operation. Seek an individual grant only for scope that remains unclear
   and is needed for release. Keep the affected delivery disabled until
   resolved. Honor any explicit redistribution or commercial-use restriction.
5. Complete ingestion, delivery, Library, Reader, Contents, search, offline
   downloads, updates, and rollback before launch. Verify them locally and on
   hosted pre-release targets within the existing budget. Use eligible private
   content or a synthetic equivalent when a source restricts the real operation.

## What the coverage changes

The baselines already supply broad curated translation coverage and much narrower full-book coverage.

- **Sunnah.now** has 40,414 rows across seven books. The archive contains 34,102 English, 33,133 Urdu, and 7,277 Albanian nonempty fields. Mishkat contributes 6,275 Arabic and Urdu fields and zero English fields. Its seven-book totals describe the snapshot. The owner grant applies to the specific Bukhari English pilot. [Pinned baseline](../HAD-41/README.md) · [HAD-21](https://linear.app/hadithly/issue/HAD-21)
- **Fawaz** is the strongest existing book-by-book comparison for Arabic, Bengali, English, French, Indonesian, Russian, Tamil, Turkish, and Urdu. Russian Bukhari has 7,502 nonempty fields and Russian Muslim has 2,719. A source catalog count can include alternate narrations, short references, and missing translations. Retain the attribution per edition and apply the source terms to each intended use. [Pinned edition catalog](https://github.com/fawazahmed0/hadith-api/blob/df57907be35291c91ad6a6691180e22ca9920784/editions.json)
- **HadeethEnc** supplies 72 locale exports including Arabic. The 3,582 Arabic and 67,031 translated fields belong to an encyclopedia with attributed citations across books. A language with curated Bukhari citations still needs its own complete-book translation. The pinned English and Russian exports share 2,221 entries with the pinned Arabic after revision and text checks. The current audited catalog has no Kazakh file. [Publisher downloads](https://hadeethenc.com/en/home) · [Measured baseline](../HAD-41/README.md#hadeethenc-versions-and-terms)

| Target | Candidate evidence | What to do |
| --- | --- | --- |
| Arabic titles outside the current seven-book Reader | Samt releases 27 print-based editions. mhashim6 has 26,363 Ahmad and 3,367 Darimi vocalized Arabic rows. HadithHub carries OpenITI editions of additional books. | Use a small Samt Arabic development slice to check display and alternate references. Its releases exclude modern vocalization and grading. Use a separate licensed vocalized edition when one is available. |
| Published Kazakh | Rowad's HTML has 50 numbered Kazakh entries. The 2015 Nauan Hazret Riyadh has 1,893 nonempty edition occurrences across 1,888 printed labels. | Verify parallel Arabic and separate the 42 core Nawawi entries from the eight extra entries. Record the hosted use needed for each edition. |
| Russian | HadithHub offers 6,921 Bukhari and 1,869 Muslim fields, with different named source sites. Fawaz already has broader Bukhari and Muslim research editions. | Trace the credited editions. Prioritize candidates with verifiable wording and provenance, then apply each edition's terms to the proposed release. |
| Bengali, Indonesian, Tamil | All 33,217 Bengali, 28,632 Indonesian, and 8,702 Tamil HadithHub fields find a Fawaz counterpart under the HAD-41 comparison normalization used in the source comparison. | Keep the original translation credits. Carry only unresolved release uses into the pre-launch review. |
| English and Urdu outside the six books | TOON has 320,775 and 346,190 nonempty fields, respectively. It combines providers, machine-marked text, and some documented wrong pairings. HadithHub Ahmad has 4,345 English fields against 27,647 Arabic. | Use TOON to identify publishers and potential targets. Use publisher rights and a row-level edition audit to choose an actual translation. |
| Additional languages | The public artifacts contain Kazakh volumes, explicit AI text, script variants such as romanized Urdu, and small Japanese and Simplified Chinese previews. HadeethEnc already covers most comparative locales. | Add Kazakh through a publisher. Treat romanized Urdu as a script layer. Report AI and paid-service previews separately from published translation coverage. |

Samt contributes 20 Arabic collection-locale cells outside the measured baseline. Its release has 251,348 records, including 21 blank passage fields. QuranLab's two added Arabic cells come from mhashim6. All 16 measured TOON locale codes except romanized Urdu already occur in the baseline union, although TOON places many of them in additional books. SunnahSource adds a Simplified Chinese locale tag in a three-item fixture. The HadeethEnc baseline already has Chinese. Kazakh is the verified additional published language in the inspected set.

The grid retains the best observed count per collection, locale, and scope. Its counts can represent several editions with different numbering and variant policies. Blank cells mean this audit has no inspected passage count for that cell. They leave room for stronger authorized sources. Explicit publisher claims and API totals appear in the provider notes and `dataset_details` in the matrix.

## Roadmap

| Priority | Work | Expected coverage | Rights and engineering gate |
| --- | --- | --- | --- |
| 1 | Finish the existing HAD-45 and HAD-17 slices. | Three intact HadeethEnc entries in Arabic, English and Russian. A separate Bukhari English pack scoped by the owner grant. | Bind each exact edition and use. Verify iOS and Android Reader, download, interrupted activation, and rollback. The Bukhari release remains under HAD-17. |
| 2 | Expand HadeethEnc directly, beginning with the Arabic, English, and Russian artifacts. | 2,221 already aligned Arabic, English, and Russian entries in the measured versions. Expand per locale toward the 72 audited editions as revision and provenance checks pass. | Preserve publisher text, credits, and updates. Apply the published terms to the exact pack selection. Keep core reading and downloads free. Hosted delivery retains its technical and production approval checks. Low to moderate adapter complexity. |
| 3 | Validate Kazakh Rowad, then Nauan Hazret Riyadh. | Up to 42 core Nawawi entries and eight separately tracked extension entries. Riyadh has up to 1,893 nonempty edition occurrences, with repeated and missing printed labels requiring an exception report. | Use publisher HTML or DOCX exports for permitted development. Validate edition membership and print references before pairing to Arabic. Resolve any uncovered hosted use at release. Moderate effort for Nawawi, higher for Riyadh paragraph and commentary boundaries. |
| 4 | Validate a complete-book Arabic source with a Samt six-book sample, then add new title coverage. | Begin with one pinned Arabic edition and stable references. The 27-book release is the upper bound of that candidate's Arabic scope. | Check exact release layer, attribution, display readability, edition and unvocalized text. Keep excluded modern materials out of the pack. Compare existing links, bookmarks, and Continue targets with the replay before migration. Moderate mapping complexity. |
| 5 | Integrate attributable complete-book translations in priority locales. | Begin with one book and locale beyond the Bukhari English pilot, then extend the adapter. Fawaz's Bukhari counts bound candidate size, with Russian at 7,502 fields and other editions in the grid. | Measure aligned usable text, variants and cross-references before any coverage claim. Use applicable terms for the exact snapshots and offline distribution, and resolve remaining scope at release. Moderate to high effort per edition. |
| 6 | Prototype scholarly graph assertions in development. | One book's chains and a bounded narrator sample. Use the audited al-Jami counts as a research ceiling. | Resolve upstream authority and named grading provenance. Preserve licensed types, spans, and text revision. Keep uncertain narrator and grade facts out of display. High integration complexity. |

The existing pilot work stays in [HAD-45](https://linear.app/hadithly/issue/HAD-45) and [HAD-17](https://linear.app/hadithly/issue/HAD-17). The next steps are tracked in [HadeethEnc expansion](https://linear.app/hadithly/issue/HAD-58), [Kazakh rights and membership](https://linear.app/hadithly/issue/HAD-60), [Samt development slice](https://linear.app/hadithly/issue/HAD-61), [complete-book translation rights](https://linear.app/hadithly/issue/HAD-59), and [al-Jami metadata validation](https://linear.app/hadithly/issue/HAD-62).

## Kazakh

The three measured Kazakh editions contain 1,993 nonempty occurrences and 1,984 distinct exact text blocks. Lead with the two IslamHouse editions. Rowad's compact Nawawi HTML gives the smallest validation case. A 2015 Riyadh DOCX from IslamContent gives a larger publisher-attributed edition and reliable entry detection. It credits Nauan Hazret Central Mosque in Kokshetau and a Russian intermediary credited to Abdullah Nirsha. Commercial authority for the translation and the intermediary remains open for release. Retain the electronic source, author, translator, publisher, intermediary, and print references. The al-Qasim edition gives a separate numbering witness for Ibn Rajab's entries, with its own rights reserved.

The local alternatives are Tanım's separately translated Riyadh, the 12-volume `Сүннет энциклопедиясы`, and Muftiyat's Bekbolat Berdimuratuly Nawawi. The 12-volume work is the strongest longer-term local partnership lead for curated coverage of all six canonical books. The distributor offers app-only access and gives no export or usable per-collection counts. The 2005 QMDB Bukhari PDFs conflict with the catalogue label and end in pilgrimage. The 2024 Qasiet Qaz al-Zubaydi abridgment has a separate ISBN. Maintain these as separate source records. Require the licensed publisher export before promising app coverage. [Kazakh source evidence](PROVIDERS.md#kazakh-and-regional-editions)

If an exact published translation is missing, keep the gap visible. HAD-43 owns the separate source-assisted AI evaluation. It needs verified permission for the Arabic input and any comparison sources, clear AI labeling, and specific review of disputed or generated output. An AI result carries no publisher credit or scholarly grade by inference. [HAD-43](https://linear.app/hadithly/issue/HAD-43)

## Requirements for HAD-45

1. Give canonical content an opaque Hadithly ID. Keep current URL, Saved and reading-anchor identities stable. Represent work, edition, membership and sequence separately. Edition membership can be sparse, noncontiguous, repeated, composite, or unnumbered.
2. Preserve raw identifiers as strings with source, edition, collection, reference scheme and scope. Retain printed number, page and volume, book-local number, legacy aliases, and source row key. Treat `0`, `2a`, `005.1`, and an unnumbered source record as different cases. One printed identifier can designate multiple rows.
3. Use a relation for crosswalks with explicit cardinality and evidence. Include exact-same, variant-of, split, combined, and unresolved states. Keep all ambiguous candidates pending. Reuse the HAD-41 Bukhari #57 known match, #1220 ambiguity, #7277 alternate number, and Muslim #0 edge cases in future migration tests. [HAD-41 replay](../HAD-41/compatibility-replay.ts)
4. Keep revisioned source Arabic, normalized search text, translation, narrator, explanation, and editorial notes separately attributable. Store locale and script, Arabic witness, translator or editor, relay edition, artifact hash, and processing method. Use independent revisions when translation and original change separately.
5. Keep grade assertions and narrator criticism distinct. Record source wording, named scholar or publisher, citation, edition, scope and target. Allow contradictory grades and chain-level grades. Bind any annotation offsets to the exact payload and coordinate convention. Retain narrator references that are missing or unconfirmed as such.
6. Bind rights to edition, content layer, intended use, version, and evidence. Keep publication decisions separate for native, web, commercial, redistribution, adaptation, search or AI use, and training. Preserve source text and verify downloadable digests and rollback. Prevent the pack builder from estimating rights or identity from matching numbers.
7. Validate structure across all records. Check parse counts, placeholder text, scripts, duplicates, Arabic presence and revision, references, attribution, sequence, and formatting preservation. Sample both normal and anomalous entries against the edition. Hold ambiguous content for targeted review without blocking the rest of the edition.

The measured Samt example makes the boundary problem concrete. Bukhari #402 has a normalized Arabic key equal to Sunnah.now #397 and #398 joined. Samt Bukhari #512 matches both Sunnah.now #503 and #970 as separate possibilities. The two Samt Muslim items printed as #4 have apparent matches to Sunnah.now #5 and #6. Those are candidates pending edition and boundary review. In Samt Muslim, 7,108 rows repeat a displayed number while all 7,733 source record IDs are distinct.

This research uses automated structural checks and targeted samples. It establishes the contents of pinned artifacts, distinguishes upstream origins, and produces candidate crosswalks. Translation quality, absence of interpretive errors, and definitive canonical alignment require evidence beyond text equality.
