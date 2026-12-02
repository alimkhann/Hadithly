# Private Fawaz Preview

Fawaz Preview is a separate iOS Debug app (`com.hadithly.fawaz-preview`). It reads the pinned Fawaz snapshot on the owner's device. The preview uses a local Files folder and a separate app container. Its only dependencies are Apple's SDKs, SQLite, and Hadithly's Reader typography. Use the normal Hadithly app for the public Library and account features.

## Prepare a local file

Use Python 3.12 from the repository root. The HAD-41 audit contains the byte lengths and hashes for `editions.json` and 74 minified edition files. The builder checks all 75 files before reading them. `RAW_FAWAZ` is the owner's existing `HAD-41/raw/fawaz` folder. `PRIVATE_OUTPUT` is an existing owner-controlled folder outside the checkout. Keep the database and any screenshots showing passages away from Git, shared drives, cloud imports and CI.

```sh
python3 ios/FawazPreview/Tools/make_preview.py \
  "$RAW_FAWAZ" "$PRIVATE_OUTPUT/Fawaz.fawazpreview"
shasum -a 256 "$PRIVATE_OUTPUT/Fawaz.fawazpreview"
```

The pinned snapshot contains 10 collections, 74 editions, nine languages and 323,347 edition rows. The database is about 305 MiB. Leave room on the device for the incoming file and an installed copy. Replacing an import also uses temporary space for the candidate.

## Open the preview on iOS

1. Run `xcodegen generate --spec ios/FawazPreview/project.yml` if the source list or project spec changed. Open the **FawazPreview** scheme in the generated project. Run **Debug** on the selected iPhone simulator or owner iPhone. The project uses its own bundle ID and has no widget or app group. A device build needs the owner's Apple Development signing.
2. Open **Fawaz Preview** and wait for **Import from Files**. In Files, copy the local file into **On My iPhone → Fawaz Preview** (or the corresponding **On My iPad** location). Finder File Sharing over a local connection can place the file in the same folder. For the simulator, copy it from the Mac to `Documents` in the path printed by `xcrun simctl get_app_container <simulator-id> com.hadithly.fawaz-preview data`.
3. In Fawaz Preview, tap **Import from Files**, then tap the file. Open a collection, choose an Arabic edition and an optional translation, then tap **Read**. Use the top-right **Contents** button to choose a book, browse its entries or find a Fawaz passage number. The bottom controls step through Fawaz numbers in source order.
4. Relaunch the app to reopen the imported catalog. To clear the installed database, use **Manage catalog → Remove imported copy**. To clear both copies from the device, also delete the incoming file in Files. Keep the original on the Mac for a later import.

The source groups passages by book/section, supplies a number within the book, and sometimes supplies a distinct Arabic number. It provides no separate chapter layer in this snapshot. **Contents** follows the supplied groups and exact membership, including the introduction and dotted IDs. All selected-layer rows are reachable, including translation entries with no corresponding Arabic row. Where the selected Fawaz editions share a number, the builder requires their provided reference to agree. Fawaz and Sunnah.now numbers are separate. For example, the HAD-41 comparison found Fawaz Bukhari #1028 as a match candidate for Sunnah.now #1000. The preview stores and displays Fawaz numbers only. [HAD-41 comparison](evidence/HAD-41/README.md#numbering-and-provenance)

Edition details show the catalog credit and source when supplied. Credits can refer to the original compiler. Coverage counts entries with non-whitespace text, including source cross-references and short entries. It does not measure editorial or religious completeness. Russian Bukhari has 7,502 populated entries out of 7,590 and Russian Muslim has 2,719 out of 7,563. [HAD-57 corpus audit](evidence/HAD-57/README.md)

## Local file and Android handoff

The [owner preview builder](../ios/FawazPreview/Tools/make_preview.py) defines the version 1 SQLite file. It uses the `FWAZ` application ID, an exact source revision, and collection, edition, book and passage tables. The importer verifies the version, snapshot, catalog shape and database consistency before atomically replacing the installed copy. The incoming folder and installed database are excluded from backup. The installed copy uses iOS Complete file protection. Passage text stays in the preview container and Reader view. The preview has no network clients, telemetry, sharing, canonical crosswalk, Saved, Continue, AI translation or synchronization.

The same file can be read by an isolated Android Debug application using its local document and file APIs. Android work still needs a development-only application ID, safe local import and removal, Arabic and translation typography, contents navigation, and device verification. The private format is independent of the shared corpus schema, grants and registry.

## Repeat the synthetic checks

Run `python3 -B ios/FawazPreview/Tools/test_preview.py`. To run the separate UI test, generate `Synthetic.fawazpreview` with `python3 -B ios/FawazPreview/Tools/test_preview.py --make-fixture "$PRIVATE_OUTPUT/Synthetic.fawazpreview"`. Generate `Broken.fawazpreview` with the same script using `--make-broken-fixture` to exercise failed replacement. Install the Debug app on the retained simulator, place both fixtures in the preview app's Documents folder as above, and run `FawazPreviewUITests` in the **FawazPreview** scheme. Start with an empty preview catalog. The test imports, traverses a dotted number and a translation-only entry, checks missing layers, relaunches, removes and reimports. A synthetic file is accepted only in the simulator.
