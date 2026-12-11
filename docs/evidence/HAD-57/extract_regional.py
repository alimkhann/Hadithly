"""Read the pinned Kazakh editions at their publisher-numbered headings."""
import re
from html import unescape
from pathlib import Path
from xml.etree import ElementTree
from zipfile import ZipFile

WORD = "{http://schemas.openxmlformats.org/wordprocessingml/2006/main}"
RIYADH_LABEL = re.compile(r"^\s*(\d{1,4})(?:[.]\s*|\s+(?=Хабар\s+бойынша,))(?=\S)")
RIYADH_CHAPTER = re.compile(r"^\s*\d{1,3}\s*ТАРАУ\s*$")
RIYADH_BOOK_END = re.compile(r"(?:^|\s)КІТА(?:П|Б[ЫІ])(?:\s*\([^()]+\))?\.?$")
RIYADH_TITLE_BLESSING = ", оған Аллаһтың игілігі мен сәлемі болсын,"

HTML_BLOCK = re.compile(
    r'<(h[12]|p)\b[^>]+id="p(\d+)"[^>]*>(.*?)</\1>', re.DOTALL
)
NAWAWI_URL = "https://l.islamhouse.com/kk/books/2830506"
NAWAWI_25_TITLE_LENGTH = 27


def visible_text(markup):
    text = unescape(re.sub(r"<[^>]*>", "", markup))
    return re.sub(r"[\t\n\r\f ]+", " ", text).strip()


def nawawi_records(root):
    markup = (root / "raw/nawawi.html").read_text(encoding="utf-8")
    headings = {}
    bodies = {}
    current_number = None
    for tag, element_id, html in HTML_BLOCK.findall(markup):
        element_id = int(element_id)
        if tag == "h1" and element_id in range(2, 101, 2):
            current_number = element_id // 2
            headings[current_number] = {"label": visible_text(html)}
            bodies[current_number] = []
        if current_number is None:
            continue
        if tag == "h2" and element_id == current_number * 2 + 1:
            heading = visible_text(html)
            # The publisher's HTML places the whole #25 body inside its subtitle.
            if current_number == 25:
                if len(heading) <= NAWAWI_25_TITLE_LENGTH:
                    raise ValueError("Unexpected heading for hadith 25")
                heading, body = heading[:NAWAWI_25_TITLE_LENGTH], heading[NAWAWI_25_TITLE_LENGTH:]
                bodies[current_number].append(body.strip())
            headings[current_number]["chapter"] = heading
        if tag == "p" and 103 <= element_id <= 191:
            bodies[current_number].append(visible_text(html))

    if list(headings) != list(range(1, 51)):
        raise ValueError("Expected one heading for each of the 50 printed ordinals")
    for number, heading in headings.items():
        primary, *repeated = bodies[number]
        if not primary or any(part not in primary for part in repeated):
            raise ValueError(f"Incomplete or overlapping text for hadith {number}")
        yield {
            "source": "islamhouse-rowad",
            "collection": "nawawi" if number <= 42 else "nawawi-forty-extension",
            "edition": "rowad-kk-2020-html",
            "locale": "kk",
            "id": str(number),
            "text": primary,
            "chapter": heading["chapter"],
            "membership_label": heading["label"],
            "source_anchor": f"{NAWAWI_URL}#t{number * 2}",
            "translator": "Rowad Translation Center",
            "scope": "curated",
            "version": "publisher item 2830506, 2020-10-19 HTML",
        }


def word_inline_layout(node):
    if node.tag == WORD + "tab" and not node.attrib:
        return "\t"
    if node.tag == WORD + "br" and node.get(WORD + "type") in (None, "textWrapping"):
        return "\n"
    return ""


def word_paragraphs(path):
    with ZipFile(path) as archive:
        document = ElementTree.fromstring(archive.read("word/document.xml"))
    for paragraph in document.findall(f"./{WORD}body/{WORD}p"):
        yield "".join(
            (node.text or "") if node.tag == WORD + "t" else word_inline_layout(node)
            for node in paragraph.iter()
        ).strip()


def riyadh_spans(paragraphs):
    matches = []
    for index, paragraph in enumerate(paragraphs):
        if match := RIYADH_LABEL.match(paragraph):
            matches.append((index, match.group(1), match.end()))
    if len(matches) != 1893 or len({label for _, label, _ in matches}) != 1888:
        raise ValueError("Unexpected count for the 2015 Riyadh edition")
    if matches[-1][1] != "1896":
        raise ValueError("Unexpected final Riyadh entry")

    book_starts = set()
    for index, paragraph in enumerate(paragraphs):
        title_words = paragraph.replace(RIYADH_TITLE_BLESSING, ",")
        if not RIYADH_BOOK_END.search(paragraph) or not title_words.isupper():
            continue
        start = index
        if index > 0:
            preceding = paragraphs[index - 1]
            if preceding.isupper() and not RIYADH_CHAPTER.fullmatch(preceding):
                start -= 1
        book_starts.add(start)

    chapter = ""
    previous_end = 0
    for position, (index, label, body_start) in enumerate(matches):
        for paragraph in paragraphs[previous_end:index]:
            if RIYADH_CHAPTER.fullmatch(paragraph):
                chapter = paragraph
        # The paragraph after the last narration begins the book's closing section.
        limit = matches[position + 1][0] if position + 1 < len(matches) else index + 2
        end = index + 1
        while end < limit:
            paragraph = paragraphs[end]
            if end in book_starts or RIYADH_CHAPTER.fullmatch(paragraph):
                break
            end += 1
        yield index, label, body_start, end, chapter
        previous_end = end


def riyadh_records(root):
    paragraphs = list(word_paragraphs(root / "raw/islamcontent-riyadh.docx"))
    for position, (index, label, body_start, end, chapter) in enumerate(riyadh_spans(paragraphs)):
        body = "\n".join(
            paragraph for paragraph in [paragraphs[index][body_start:], *paragraphs[index + 1:end]]
            if paragraph
        )
        if not body.strip():
            raise ValueError(f"Empty Riyadh entry at document paragraph {index}")
        yield {
            "source": "islamhouse-nauan-riyadh",
            "collection": "riyadh",
            "edition": "nauan-hazret-kk-2015",
            "locale": "kk",
            "id": label,
            "record_id": str(position + 1),
            "text": body,
            "chapter": chapter,
            "membership_sequence": position + 1,
            "source_paragraph": index + 1,
            "translator": "Nauan Hazret Central Mosque, Kokshetau (via Abdullah Nirsha's Russian)",
            "scope": "partial",
            "version": "IslamHouse item 2777936 / IslamContent item 499, 2015 DOCX",
        }


QASIM_HEADING = re.compile(r"[А-ЯӘІҢҒҮҰҚӨҺ ]+ ХАДИС")
QASIM_RUNNING_TITLE = re.compile(
    r"(?:Ән-Нәуәуидің қырық хадисы[ \t]+[0-9]+|[0-9]+[ \t]+Ән-Нәуәуидің қырық хадисы)"
)


def qasim_records(root):
    text = (root / "raw/qasim-publisher-view.txt").read_text(encoding="utf-8")
    blocks = []
    for page, content in enumerate(text.split("\f"), start=1):
        for line in content.splitlines():
            line = line.strip()
            if line == "Кітап мазмұны" or re.fullmatch(r"[0-9]+[ \t]+Кітап мазмұны", line):
                break
            if QASIM_HEADING.fullmatch(line):
                blocks.append({"label": line, "page": page, "lines": []})
            elif blocks and line and not QASIM_RUNNING_TITLE.fullmatch(line):
                blocks[-1]["lines"].append(line)
        else:
            continue
        break
    if len(blocks) != 50 or blocks[-1]["label"] != "ЕЛУІНШІ ХАДИС":
        raise ValueError("Unexpected count for the al-Qasim Kazakh Forty edition")
    for number, block in enumerate(blocks, start=1):
        body = "\n".join(block["lines"])
        if not body:
            raise ValueError(f"Empty al-Qasim entry {number}")
        yield {
            "source": "alqasim-forty-kk",
            "collection": "nawawi" if number <= 42 else "nawawi-forty-extension",
            "edition": "alqasim-kk-2025-pdf",
            "locale": "kk",
            "id": str(number),
            "text": body,
            "membership_label": block["label"],
            "source_anchor": f"https://a-alqasim.com/pdf-view/books/KK/kk_40nawaweih.pdf#page={block['page']}",
            "scope": "curated",
            "version": "Al-Qasim website PDF, IslamHouse catalog publication 2025-07-20",
        }


def records(root: Path):
    yield from nawawi_records(root)
    yield from riyadh_records(root)
    yield from qasim_records(root)
