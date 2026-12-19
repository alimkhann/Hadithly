#!/usr/bin/env python3
"""Assemble the exact authorized full phone walkthrough from a release asset folder."""

import argparse
import hashlib
import json
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
INVENTORY = ROOT / "docs/evidence/HAD-94-web-preview.json"


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="Authorized release's assets/app-preview folder")
    parser.add_argument("output", type=Path, help="New asset folder inside an isolated release package")
    args = parser.parse_args()

    if args.output.exists():
        parser.error("output must not exist")
    payload = {}
    for name, digest in json.loads(INVENTORY.read_text()).items():
        if not re.fullmatch(r"[a-z0-9][a-z0-9_.-]*\.(json|mp4|webp)", name):
            parser.error("invalid name in the pinned inventory")
        source = args.source / name
        if not source.is_file() or source.is_symlink():
            parser.error(f"missing pinned asset: {name}")
        contents = source.read_bytes()
        if hashlib.sha256(contents).hexdigest() != digest:
            parser.error(f"pinned asset differs: {name}")
        payload[name] = contents
    if not payload:
        parser.error("pinned inventory is empty")

    args.output.mkdir()
    for name, contents in payload.items():
        (args.output / name).write_bytes(contents)
    print(f"Verified and assembled {len(payload)} app-preview assets.")


if __name__ == "__main__":
    main()
