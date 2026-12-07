import unittest
from io import BytesIO
from zipfile import ZipFile

from ingest_mhashim import project


class VocalizedArabicTests(unittest.TestCase):
    def project(self, csv):
        member = "source/book/vocalized.csv"
        buffer = BytesIO()
        with ZipFile(buffer, "w") as archive:
            archive.writestr(member, csv)
        with ZipFile(buffer) as archive:
            return project(archive, member, "mhashim6-example", "Example", {
                "version": "pinned", "sha256": "0" * 64,
            })

    def test_headerless_rows_retain_source_order_and_vocalization(self):
        edition, commentary = self.project('\ufeff9," نَصٌّ، الأوّل ",شرح\r\n2,النَّصُّ الثاني,\r\n')
        volume = edition["volumes"][0]
        self.assertEqual([passage["sourceRecordId"] for passage in volume["passages"]], ["9", "2"])
        self.assertEqual(volume["passages"][0]["text"], " نَصٌّ، الأوّل ")
        self.assertEqual([heading["kind"] for heading in volume["outline"]], ["volume", "book"])
        self.assertEqual(edition["license"]["terms"], {"kind": "unverified"})
        self.assertEqual(commentary, 1)

    def test_changed_csv_shape_fails(self):
        with self.assertRaisesRegex(ValueError, "Inconsistent column count"):
            self.project("1,نص\n2,نص,شرح\n")
        with self.assertRaisesRegex(ValueError, "Missing numbered Arabic passage"):
            self.project("1,   \n")


if __name__ == "__main__":
    unittest.main()
