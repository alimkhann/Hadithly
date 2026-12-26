# Private Fawaz preview in Hadithly

Run the **HadithlyFawazPreview** scheme for the owner-private iOS build. It opens the usual Hadithly tabs and uses the existing Library covers, Reader, Contents, page turns, and reading settings. The preview has its own bundle ID (`com.hadithly.fawaz-preview`) and container. Its Today shelf and Library read the local catalog. Account sign-in, Daily Hadith delivery, Saved writes, Continue, and translation requests are unavailable in this build.

## Prepare the local file

From the repository root, run Python 3.12. Set `RAW_FAWAZ` to the existing owner-controlled `HAD-41/raw/fawaz` folder and `PRIVATE_OUTPUT` to a local folder outside the checkout. The builder checks the byte lengths and hashes of `editions.json` and all 74 minified edition files against the HAD-41 audit before importing. Keep the database and any passage screenshots in owner-controlled local storage.

```sh
python3 ios/FawazPreview/Tools/make_preview.py \
  "$RAW_FAWAZ" "$PRIVATE_OUTPUT/Fawaz.fawazpreview"
shasum -a 256 "$PRIVATE_OUTPUT/Fawaz.fawazpreview"
```

The pinned snapshot has 10 collections, 74 editions, nine languages and 323,347 edition rows. The file is about 305 MiB. Import keeps an installed copy alongside the incoming copy. Replacing an import temporarily needs space for one more copy.

## Read in the preview

1. Open `ios/Hadithly.xcodeproj` and select **HadithlyFawazPreview**. Build and run **Debug** on the retained iPhone simulator or the owner's provisioned iPhone. Use the separate preview bundle ID on a physical device. Regenerate the project from `ios/project.yml` with XcodeGen after project or source-list changes.
2. In the preview, wait for **Import from Files** in Library. In Files, copy the local database into **On My iPhone → Hadithly Preview** or the equivalent **On My iPad** location. Finder File Sharing over a local connection can place the file there. On the simulator, copy the file into `Documents` in the path printed by `xcrun simctl get_app_container <simulator-id> com.hadithly.fawaz-preview data`.
3. Tap **Import from Files** and choose the file. Tap a Library cover to open the existing Reader. In its bottom menu, use **Settings → Translation → Translation Language** to choose an edition available for that collection. Use the same menu's **Contents** to open a source book or enter a Fawaz passage number. For edition credits, coverage and a choice of Arabic editions, open **Fawaz editions and coverage** in Library.
4. Relaunch to reopen the imported catalog. To remove the installed copy, use **Settings → Private Fawaz catalog → Remove imported copy**. To clear both copies from the device, also delete the incoming file from Files. The original on your Mac can be imported again later.

Fawaz groups passages by book or section and supplies within-book numbers. The pinned files contain no separate chapter layer. The preview opens at the first source passage. It preserves the source groups, dotted passage IDs, edition-specific Arabic numbers, and translation-only rows. Book 0 keeps its source label. For example, Muslim labels Book 0 “Introduction,” while Bukhari leaves it untitled. Fawaz and Sunnah.now numbers are separate. For example, HAD-41 identified Fawaz Bukhari #1028 as a match candidate for Sunnah.now #1000. [HAD-41 numbering comparison](evidence/HAD-41/README.md#numbering-and-provenance)

Coverage counts entries with non-whitespace text, including short lines and cross-references. Credits are as supplied and can name the original compiler. Russian Bukhari has 7,502 populated entries out of 7,590 and Russian Muslim has 2,719 out of 7,563. Blanks remain visible as missing text. [HAD-57 corpus audit](evidence/HAD-57/README.md)

## Local file and Android handoff

The [preview builder](../ios/FawazPreview/Tools/make_preview.py) defines version 1 of the SQLite interchange. The preview uses the `FWAZ` application ID, the pinned revision, and collection, edition, book and passage tables. On import the app checks the catalog, integrity, and book references before replacing the installed copy. Its Files folder is excluded from backup before import starts. The installed copy has Complete file protection. The Reader reads from SQLite without invoking the shared content registry, grant system or analytics, and the preview omits passage copy, share and report actions.

Android can read the same file in a separate Debug app that uses its native tab shell, catalog and Reader. Android work still needs an application ID, local import and removal, Reader adapters, and device verification. Keep the Android preview independent of the shared catalog contracts.

## Repeat the synthetic checks

Run `python3 -B ios/FawazPreview/Tools/test_preview.py`. Use `--make-fixture "$PRIVATE_OUTPUT/Synthetic.fawazpreview"` to build the synthetic catalog and `--make-broken-fixture "$PRIVATE_OUTPUT/Broken.fawazpreview"` to build a synthetic invalid replacement. Install **HadithlyFawazPreview** on the retained simulator, put both files in the preview app's Documents folder, and run the UI test in the scheme. Start with no imported preview catalog. The test uses the existing tabs, Reader, translation setting and Contents. The app accepts synthetic data only in the simulator.

## Prepare the ordinary Library integration

Run [the Fawaz adapter](../scripts/content/ingest_fawaz.py) against the same
pinned raw export and a new private output directory.

```sh
python3 -B scripts/content/ingest_fawaz.py "$RAW_FAWAZ" "$PRIVATE_OUTPUT/layered"
```

The adapter records the complete edition inventory, source section labels,
credits, and snapshot hashes. It builds schema 3 Arabic layers in the shared
format. Passage order follows each pinned Arabic edition within its volume.
Each source book appears once in Contents. Blank and malformed records remain
in the upstream snapshot. The inventory counts blanks and records the exact
IDs of rows with null or replacement characters. Each Arabic edition keeps its own collection
identity until an explicit edition selection is approved for the ordinary
Library. Untitled sections get a numbered display label and retain their
empty source title in the inventory.

To build a translation layer, pass `--review "$REVIEW_JSON"`. Use the keys
`arabicEdition`, `translationEdition`, `arabicSnapshotSHA256`,
`translationSnapshotSHA256` and `matches`. Each match specifies an
`arabicSourceRecordId` and `translationSourceRecordId`. Supply an explicit
review against both pinned snapshots. Keep unmatched rows unavailable. The
inventory lists reviewed pairs skipped because one of their source rows was
quarantined. If a review has no eligible pairs, the inventory records zero
coverage and the builder omits the translation manifest.

Use [the shared backend workflow](HAD-66_LAYERED_BACKEND.md) for registry
and app acceptance. The generated editions carry an unverified distribution
record. An ordinary Library release still needs exact edition scope, reviewed
translation identity, and both native clients' Library, Reader, Contents,
search, and offline acceptance. The standalone preview remains an owner-local
tool while that integration proceeds.

## Why normal Reader coverage differs from the preview

The pinned preview source has 74 editions across ten works and nine total
languages (Arabic, Bengali, English, French, Indonesian, Russian, Tamil,
Turkish, Urdu). The same language is not necessarily present for every work.
The owner-local ordinary catalog observed on December 26 contains 20 distinct
Fawaz Arabic projections. Its reviewed translation layers are Russian Abu
Dawud (4,591/5,261), Russian Bukhari (7,477/7,565), Russian Muslim
(2,668/7,344), and the separately attributed Rowad Kazakh Nawawi 42/42.
No Fawaz English translation layer is active. These are authorized local
metadata counts, not a public release or a measurement of upstream source
coverage.

The original [HAD-41 inventory](evidence/HAD-41/README.md) records 7,580
nonempty English Bukhari IDs, 7,360 Muslim, and 5,272 Abu Dawud. These
counts cannot be copied into the ordinary app: Arabic variants have their
own numbering and source order, some rows are quarantined, and a source
translation may have rows absent from the chosen Arabic reference.

The next local staging work is to recover the existing pinned private
artifact archive (no new download), match its file digests to HAD-41, and
create one reviewed translation alignment per exact Arabic/translation
snapshot. Prioritize English for the three works above, then the other
actually present languages with applicable source/translator terms. Review
source sections and record identity; do not infer a match solely from an
ordinal or a same-looking printed number. Keep unmatched or quarantined
rows absent. Run `ingest_fawaz.py --review` with the reviewed pair to emit
the exact schema 3 pack and verify its membership against the existing
Arabic content digest. Then stage that immutable manifest only under its
applicable reviewed grant and choose a locale pointer for the intended
local audience. Existing offline/Reader references retain their exact
editions. Manifest visibility and external activation remain separate gates.
The earlier owner-confirmed source permissions are not proof of alignment
or that a prepared pack is currently staged.
