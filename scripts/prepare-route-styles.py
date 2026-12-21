#!/usr/bin/env python3
"""Carry the visible stylesheet set forward when staging the new page routes."""

import argparse
import hashlib
import re
from pathlib import Path

# Paired styles from the verified #241 release snapshot.
BASELINE_SHA256 = {
    "scene.css": "7bbf74f14229005aceaf8dbdbee3280d278b1b4d20262d16e806d2387f40d84f",
    "join-motion.css": "7e52a8d4eee995ab283bf4202d2ff428f08192faf307505392a480ad6eefd308",
    "documents.css": "863aa6907db23ea01bd4ab9e54a70ba77ea6c294a1a8422c6cbed0f19ec61f05",
    "studio.css": "f45fa6a67ab4740e27abd018618062f75433bd501e7a96de3b77f8351b578fc7",
    "glass.css": "086246192f4dbc16e411afdc45a10c6eb86acfcc873e6eb5b81348ab955237a0",
}

DOCUMENT = ":is(main:where(:not(:has(> .legal-route))), :where(.legal-card))"
PRELOADER = re.compile(r"(?m)^\.home-preloader\b[^{}]*\{[^{}]*\}\s*")
REDUCED_PRELOADER = re.compile(r"@media\s*\(\s*prefers-reduced-motion\s*:\s*reduce\s*\)\s*\{\s*\.home-preloader\s*\{[^{}]*\}\s*\}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("previous_site", type=Path)
    parser.add_argument("candidate_site", type=Path)
    args = parser.parse_args()
    before = args.previous_site.resolve(strict=True)
    target = args.candidate_site.resolve(strict=True)
    if before == target:
        parser.error("Use a distinct staging directory")
    baseline = {}
    for filename, expected in BASELINE_SHA256.items():
        raw = (before / filename).read_bytes()
        if hashlib.sha256(raw).hexdigest() != expected:
            parser.error(f"{filename} does not match the paired #241 release styles")
        baseline[filename] = raw.decode("utf-8")

    for filename, css in baseline.items():
        css = re.sub(r"(?<=\.document-body)\s+main\b", f" {DOCUMENT}", css)
        css = re.sub(r"(\.legal-document(?:\:not\(\.credits-document\))?|\.credits-document)\s+main\b",
                     r"\1 .legal-card", css)
        if filename == "glass.css":
            css = REDUCED_PRELOADER.sub("", PRELOADER.sub("", css))
            css = css.replace(
                "background:linear-gradient(148deg,#151516a1,#101011af);box-shadow:0 12px 42px #0003",
                "background:var(--panel-glass-fill);box-shadow:var(--panel-glass-shadow)",
            )
            css = css.replace(
                f".sheet,.document-body {DOCUMENT}{{border-color:#ffffff20}}",
                f".sheet,.document-body {DOCUMENT}{{border-color:var(--panel-glass-rim)}}",
            )
        (target / filename).write_text(css)


if __name__ == "__main__":
    main()
