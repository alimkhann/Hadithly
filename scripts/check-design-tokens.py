#!/usr/bin/env python3
"""Reject new hard-coded values in Hadithly's shipping feature chrome."""
import argparse
import re
import subprocess
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
CSS_DECLARATION = re.compile(r"(?<=[{;])\s*([-\w]+)\s*:\s*([^;{}]*)")
CSS_TEXT = re.compile(r"font(?:-(?:family|size|weight))?$")
CSS_SPACE = re.compile(r"(?:scroll-)?(?:padding|margin)(?:-.*)?|(?:row-|column-)?gap|outline-offset")
CSS_RADIUS = re.compile(r"border-(?:[-\w]+-)?radius")
CSS_NUMBER = re.compile(r"(?<![\w.#-])-?(?:\d*\.?\d+)(?:r?em|px|[dsl]?v[wh]|ch|ex|%)(?![\w-])", re.I)
CSS_COLOR = re.compile(
    r"#[0-9a-f]{3,8}\b|\b(?:rgb|rgba|hsl|hsla|hwb|lab|lch|oklab|oklch|color)\s*\("
    r"|\b(?:white|black)\b",
    re.I,
)
CSS_URI_OR_STRING = re.compile(r"""url\([^)]*\)|"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*'""", re.I)
CSS_VAR = re.compile(r"var\(--[-\w]+\)")
NATIVE_COLOR = re.compile(
    r"\b(?:Color|UIColor)\s*\(\s*(?:hex\s*:\s*\"#?(?P<hex>[a-f\d]{3,8})\""
    r"|0x(?P<argb>[a-f\d_]{6,16})\b|(?P<rgb>red\s*[:=]\s*[\d.]+f?\s*,"
    r"\s*green\s*[:=]\s*[\d.]+f?\s*,\s*blue\s*[:=]\s*[\d.]+f?"
    r"(?:\s*,\s*(?:alpha|opacity)\s*[:=]\s*[\d.]+f?)?))",
    re.I,
)
COMMENTS_OR_STRINGS = re.compile(
    r"""(?P<string>"(?:\\.|[^"\\])*"|'(?:\\.|[^'\\])*')|/\*[\s\S]*?\*/|//[^\n]*""",
)
INLINE_STYLE = re.compile(r"""<[\w-]+\b[^<>]*\sstyle\s*=\s*(?:"([^"]*)"|'([^']*)')""", re.I)
STYLE_ELEMENT = re.compile(r"<style(?:\s[^>]*)?>(.*?)</style\s*>", re.I | re.S)
TEXT_KEYWORDS = {"inherit", "initial", "unset", "revert", "revert-layer"}
COLOR_KEYWORDS = TEXT_KEYWORDS | {
    "auto", "none", "transparent", "currentcolor", "accentcolor", "accentcolortext", "activetext",
    "buttonborder", "buttonface", "buttontext", "canvas", "canvastext", "field", "fieldtext",
    "graytext", "highlight", "highlighttext", "linktext", "mark", "marktext", "selecteditem",
    "selecteditemtext", "visitedtext",
}


def blank(value):
    return re.sub(r"[^\n]", " ", value)


def css_declarations(source):
    source = re.sub(r"/\*[\s\S]*?\*/", lambda match: blank(match[0]), source)
    findings = []
    for match in CSS_DECLARATION.finditer(source):
        prop, value = match[1].lower(), match[2].strip()
        if prop.startswith("--"):
            continue
        value = re.sub(r"\s+", " ", value.removesuffix("!important").strip())
        masked = CSS_VAR.sub("", value).strip()
        color_property = prop == "color" or prop.endswith("-color") or prop in {"fill", "stroke"}
        if (
            (CSS_TEXT.fullmatch(prop) and masked and masked not in TEXT_KEYWORDS)
            or ((CSS_SPACE.fullmatch(prop) or CSS_RADIUS.fullmatch(prop)) and CSS_NUMBER.search(masked))
            or (prop in {"box-shadow", "text-shadow"} and masked and masked not in TEXT_KEYWORDS | {"none"})
            or (color_property and re.fullmatch(r"[a-z]+", masked, re.I) and masked.lower() not in COLOR_KEYWORDS)
            or CSS_COLOR.search(CSS_URI_OR_STRING.sub("", masked))
        ):
            findings.append(((prop, value), source.count("\n", 0, match.start(1)) + 1))
    return findings


def native_literals(source):
    source = COMMENTS_OR_STRINGS.sub(lambda match: match[0] if match["string"] else blank(match[0]), source)
    return [
        (("native color", match.lastgroup, re.sub(r"[\s_]", "", match[match.lastgroup]).lower()),
         source.count("\n", 0, match.start()) + 1)
        for match in NATIVE_COLOR.finditer(source)
    ]


def scan(path, source):
    if path.startswith("site/") and not path.startswith("site/assets/"):
        if path.endswith(".css"):
            return css_declarations(source)
        if path.endswith(".html"):
            return [
                (("inline style", re.sub(r"\s+", " ", next(group for group in match.groups() if group))),
                 source.count("\n", 0, match.start()) + 1)
                for match in sorted(
                    (*INLINE_STYLE.finditer(source), *STYLE_ELEMENT.finditer(source)), key=lambda match: match.start(),
                )
                if any(match.groups())
            ]
    native = (
        path.startswith(("ios/Hadithly/", "ios/HadithlyWidgets/")) and path.endswith(".swift")
        or path.startswith("android/app/src/main/") and path.endswith(".kt")
    )
    if native and not any(owner in path for owner in ("/Core/Theme/", "/core/theme/", "/Fixtures/")):
        return native_literals(source)
    return []


def additions(path, before, after):
    allowed = Counter(finding for finding, _ in scan(path, before))
    for finding, line in scan(path, after):
        if allowed[finding] > 0:
            allowed[finding] -= 1
        else:
            yield line, ": ".join(finding)


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--base", required=True, help="Trusted base commit for grandfathered values")
    args = parser.parse_args()
    base = git("rev-parse", "--verify", "--end-of-options", f"{args.base}^{{commit}}").decode().strip()
    changed = git("diff", "--name-only", "--no-renames", "-z", base, "--", "ios", "android", "site")
    violations = 0
    for path in filter(None, changed.decode().split("\0")):
        file = ROOT / path
        if not file.is_file() or file.suffix not in {".swift", ".kt", ".css", ".html"}:
            continue
        original = subprocess.run(
            ["git", "show", f"{base}:{path}"], cwd=ROOT, capture_output=True, text=True, check=False,
        ).stdout
        for line, finding in additions(path, original, file.read_text()):
            print(f"{path}:{line}: use a named design token instead of {finding}")
            violations += 1
    if violations:
        print(f"{violations} new hard-coded design value(s). See DESIGN.md for token ownership.")
    else:
        print("Design-token lint passed: no new hard-coded feature paint or web styling values.")
    return bool(violations)


if __name__ == "__main__":
    raise SystemExit(main())
