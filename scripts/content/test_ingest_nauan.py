import runpy
import tempfile
import unittest
from pathlib import Path
from xml.etree import ElementTree
from zipfile import ZipFile

EXTRACT = runpy.run_path(
    str(Path(__file__).resolve().parents[2] / "docs/evidence/HAD-57/extract_regional.py")
)
WORD = EXTRACT["WORD"]
WORD_NS = WORD.removeprefix("{").removesuffix("}")


class NauanSourcePreservationTests(unittest.TestCase):
    def test_splits_book_titles_from_the_preceding_exact_passage(self):
        paragraphs = [
            "1. Бірінші мәтін",
            "Автордың дерегі.",
            "АЛЛАҺТАН ДҰҒА ЖАСАП",
            "СҰРАУ ЖАЙЛЫ КІТАП",
            "138ТАРАУ",
            "2. Екінші мәтін",
            "ПАЙҒАМБАРҒА, оған Аллаһтың игілігі мен сәлемі болсын, ИГІЛІК ТІЛЕУ ЖАЙЛЫ КІТАП.",
            "3 ТАРАУ",
        ]
        paragraphs.extend(f"{label}. Нөмірленген мәтін" for label in range(3, 1888))
        paragraphs.extend(f"{label}. Қайталанған нөмір" for label in range(1, 6))
        paragraphs.append("1896. Соңғы мәтін")
        paragraphs.append("Қорытынды")
        first, second, third, *_ = EXTRACT["riyadh_spans"](paragraphs)
        self.assertEqual((first[1], first[3]), ("1", 2))
        self.assertEqual((second[1], second[3], second[4]), ("2", 6, "138ТАРАУ"))
        self.assertEqual((third[1], third[4]), ("3", "3 ТАРАУ"))

    def test_inline_layout_keeps_text_order_without_importing_tab_stops(self):
        xml = f"""<w:document xmlns:w="{WORD_NS}"><w:body><w:p>
        <w:pPr><w:tabs><w:tab w:val="left" w:pos="1000"/></w:tabs></w:pPr>
        <w:r><w:t>Бірінші</w:t><w:tab/><w:t>екінші</w:t><w:br/><w:t>үшінші</w:t></w:r>
        </w:p></w:body></w:document>"""
        with tempfile.TemporaryDirectory() as directory:
            path = Path(directory) / "source.docx"
            with ZipFile(path, "w") as docx:
                docx.writestr("word/document.xml", xml)
            self.assertEqual(list(EXTRACT["word_paragraphs"](path)), ["Бірінші\tекінші\nүшінші"])
        hard_break = ElementTree.Element(WORD + "br", {WORD + "type": "page"})
        self.assertEqual(EXTRACT["word_inline_layout"](hard_break), "")


if __name__ == "__main__":
    unittest.main()
