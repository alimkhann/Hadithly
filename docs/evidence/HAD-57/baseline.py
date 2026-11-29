"""Read the previously audited snapshots using the HAD-41 parsers."""

import importlib.util
from pathlib import Path

BASELINE_DIR = Path(__file__).resolve().parent.parent / "HAD-41"
spec = importlib.util.spec_from_file_location("had41", BASELINE_DIR / "audit.py")
had41 = importlib.util.module_from_spec(spec)
spec.loader.exec_module(had41)
SOURCES = ("sunnah-now", "fawaz", "hadeethenc")


def records(root):
    for path in sorted((root / "sunnah").glob("*.zip")):
        rows, _ = had41.flat_sunnah(path)
        collection = "muslim" if path.stem == "sahih-muslim" else path.stem
        for row in rows:
            arabic = had41.layer(row, "ar")
            for code in sorted(row["language"]):
                locale = "sq" if code == "al" else code
                yield {
                    "source": "sunnah-now", "collection": collection, "edition": locale,
                    "locale": locale, "id": str(row["id"]), "text": had41.layer(row, code),
                    "arabic": arabic, "scope": "full-book", "version": "v0.1.1",
                }

    for book, definition in had41.read_json(root / "fawaz" / "editions.json").items():
        editions = root / "fawaz" / "editions"
        arabic_rows = had41.read_json(editions / f"ara-{book}.min.json")["hadiths"]
        arabic = {str(row["hadithnumber"]): row["text"] for row in arabic_rows}
        for edition in definition["collection"]:
            name = edition["name"]
            locale = had41.LOCALES[name.split("-")[0]]
            for row in had41.read_json(editions / f"{name}.min.json")["hadiths"]:
                identifier = str(row["hadithnumber"])
                yield {
                    "source": "fawaz", "collection": had41.SLUGS.get(book, book),
                    "edition": name, "locale": locale, "id": identifier,
                    "text": row["text"] or "", "arabic": arabic.get(identifier),
                    "scope": "full-book", "version": had41.FAWAZ_REV,
                    "crosswalk_edition": name == f"ara-{book}",
                }

    folder = root / "hadeethenc"
    for code in (folder / "locales.txt").read_text().split():
        rows, _, _ = had41.load_hadeethenc(folder / f"{code}.sqlite.zip")
        for row in rows:
            if row.get("current", 1) != 1:
                continue
            yield {
                "source": "hadeethenc", "collection": "curated-encyclopedia", "edition": code,
                "locale": code, "id": str(row["id"]), "text": row["hadeeth"] or "",
                "arabic": row.get("hadeeth_ar"), "scope": "curated",
            }


def verify_inputs(root, baseline):
    for artifact in baseline["source_artifacts"]:
        url = artifact["url"]
        folder = "sunnah" if "sunnah-now" in url else "hadeethenc"
        if "fawazahmed0" in url:
            folder = "fawaz/editions" if "/editions/" in url else "fawaz"
        path = root / folder / artifact["file"]
        actual = had41.file_receipt(path, url)
        if actual != artifact:
            raise ValueError(f"HAD-41 snapshot differs at {path}")
