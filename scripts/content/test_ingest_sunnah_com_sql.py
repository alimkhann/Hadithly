import tempfile
import unittest
from pathlib import Path

from ingest_sunnah_com_sql import archive_projection, build


def source(number, book="1"):
    return {
        "collection": "tirmidhi", "bookNumber": book, "babID": "1.25", "hadithNumber": f"{number}a",
        "ourHadithNumber": str(number), "arabicURN": str(number + 100), "arabicBabNumber": "1",
        "arabicBabName": '<a href="#chapter">باب</a>', "arabicText": "<p>نص</p>", "arabicgrade1": None,
        "englishURN": str(number + 200), "englishBabNumber": "2", "englishBabName": "Chapter",
        "englishText": "<p>English &amp; text</p>", "englishgrade1": " Hasan ",
    }


class SQLImportTests(unittest.TestCase):
    def test_preserve_source_order_identity_translation_title_and_unattributed_label(self):
        rows = [source(4), source(7), source(3, "2")]
        volume, translations, evidence, _, _ = archive_projection(rows)
        actual = volume["passages"]
        self.assertEqual([row["canonicalId"] for row in actual],
                         ["sunnah-com-sql-tirmidhi-104", "sunnah-com-sql-tirmidhi-107", "sunnah-com-sql-tirmidhi-103"])
        self.assertEqual(actual[0]["printedNumbers"], [{"scheme": "sunnah-com-sql", "label": "4a"}])
        self.assertEqual(actual[0]["grades"], [])
        self.assertEqual(translations["en"][0]["sourceRecordId"], "204")
        self.assertEqual(translations["en"][0]["text"], "English & text")
        self.assertEqual(evidence[0]["sqlOurHadithNumber"], "4")
        self.assertEqual(evidence[0]["hadith"][0]["chapterTitle"], '<a href="#chapter">باب</a>')
        self.assertEqual(evidence[0]["hadith"][1]["grades"], [{"grade": " Hasan "}])

    def test_rejects_undemonstrated_order_or_identity_instead_of_sorting(self):
        for rows in ([source(2), source(1)], [source(1), source(1)],
                     [source(1), source(2, "2"), source(3)]):
            with self.assertRaisesRegex(ValueError, "insertion order"):
                archive_projection(rows)

    def test_wrong_gzip_never_creates_pack(self):
        with tempfile.TemporaryDirectory() as tmp:
            output = Path(tmp) / "out"
            fake = Path(tmp) / "fake.gz"
            fake.write_bytes(b"untrusted")
            with self.assertRaisesRegex(ValueError, "hash mismatch"):
                build(fake, output, "1.0.0")
            self.assertFalse(output.exists())

    def test_archive_recovers_only_inert_wrappers_and_optional_paragraph_boundaries(self):
        data = source(1)
        data["arabicBabName"] = '<c_q1>قوله</c_q1> <c_q8>باب</c_q8>'
        data["englishText"] = 'One</p><p>Two<p>Three'
        volume, translations, evidence, _, _ = archive_projection([data])
        self.assertEqual(translations["en"][0]["text"], "One\n\nTwo\n\nThree")
        self.assertEqual(evidence[0]["hadith"][0]["chapterTitle"], data["arabicBabName"])
        self.assertEqual(volume["outline"][2]["title"], "قوله باب")
        for unsupported in ("<script>hidden</script>", "<p><i>misnested</p></i>"):
            data["englishText"] = unsupported
            with self.assertRaises(ValueError):
                archive_projection([data])
