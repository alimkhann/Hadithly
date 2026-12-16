"""Project publisher HTML fragments into native reader text without rendering links."""

import re
from html import unescape
from html.parser import HTMLParser
from urllib.parse import urlsplit

from ingest import digest
from ingest_layered import require

BLOCKS = {"p", "div"}
INLINE = {"a", "span", "i", "b", "em", "strong", "sup", "sub"}
MARKUP = re.compile(r"<(?:/?[a-zA-Z]|[!?])|&(?:#[0-9]+|#[xX][0-9a-fA-F]+|[a-zA-Z][a-zA-Z0-9]*);")
HTML_SPACE = re.compile(r"[\t\r\n\f ]+")


def safe_reference(href):
    if not href:
        return {}
    try:
        url = urlsplit(href)
        if not re.search(r"[\x00-\x20\x7f]", href) and (
            (url.scheme.lower() in {"http", "https"} and url.hostname and not url.username and not url.password)
            or (not url.scheme and not url.netloc and href.startswith(("/", "#")) and not href.startswith("//"))
        ):
            return {"href": href}
    except ValueError:
        pass
    return {"hrefSHA256": digest(href.encode())}


def plain(parts):
    return "\n".join(line.strip(" ") for line in "".join(parts).split("\n")).strip(" \n")


class PublisherFragment(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=False)
        self.parts, self.stack, self.references = [], [], []
        self.anchor = None

    def emit(self, value):
        self.parts.append(value)
        if self.anchor:
            self.anchor[1].append(value)

    def handle_starttag(self, tag, attrs):
        require(tag in BLOCKS | INLINE | {"br"}, "Unsupported publisher HTML tag")
        if tag == "br":
            self.emit("\n")
            return
        if tag in BLOCKS and self.parts and not self.parts[-1].endswith("\n"):
            self.emit("\n\n")
        if tag == "a":
            require(self.anchor is None, "Nested publisher links")
            self.anchor = (dict(attrs).get("href"), [])
        self.stack.append(tag)

    def handle_startendtag(self, tag, attrs):
        if tag == "br":
            self.handle_starttag(tag, attrs)
        else:
            self.handle_starttag(tag, attrs)
            self.handle_endtag(tag)

    def handle_endtag(self, tag):
        require(bool(self.stack) and self.stack[-1] == tag, "Unbalanced publisher HTML")
        self.stack.pop()
        if tag in BLOCKS:
            self.emit("\n\n")
        if tag == "a":
            href, parts = self.anchor
            self.references.append({"label": plain(parts), **safe_reference(href)})
            self.anchor = None

    def handle_data(self, value):
        require(not re.search(r"<(?:/?[a-zA-Z]|[!?])", value), "Malformed publisher HTML")
        value = HTML_SPACE.sub(" ", value)
        if not (value == " " and (not self.parts or self.parts[-1].endswith("\n"))):
            self.emit(value)

    def handle_entityref(self, name):
        self.emit(unescape(f"&{name};"))

    def handle_charref(self, name):
        value = unescape(f"&#{name};")
        require("\ufffd" not in value and value, "Invalid publisher HTML numeric entity")
        self.emit(value)

    def handle_decl(self, decl):
        raise ValueError("Unsupported publisher HTML declaration")

    unknown_decl = handle_decl
    handle_pi = handle_decl


def reader_text(body):
    if not isinstance(body, str) or not MARKUP.search(body):
        return body, []
    without_comments = re.sub(r"<!--.*?-->", "", body, flags=re.DOTALL)
    require(not re.search(r"<!|<(?:/?[a-zA-Z]|[!?])[^<>]*\Z", without_comments),
            "Malformed publisher HTML")
    fragment = PublisherFragment()
    fragment.feed(body)
    fragment.close()
    require(not fragment.stack and fragment.anchor is None, "Incomplete publisher HTML")
    return plain(fragment.parts), fragment.references
