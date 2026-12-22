#!/usr/bin/env python3
"""Verify the assembled public website media and optionally enable the R2 origin."""

import argparse
import hashlib
import json
import re
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
PREVIEW = REPO / "docs/evidence/HAD-94-web-preview.json"
ORIGIN = "https://assets.hadithly.app"
TAG = '<meta name="hadithly-public-media" content="r2-v1">'
ROUTES = (
    "index.html", "waitlist/index.html", "release-notes/index.html",
    "terms/index.html", "privacy/index.html", "credits/index.html",
)
MEDIA_PATH = re.compile(r"/assets/(?:canyon|app-preview|handsets|audio)/[a-z0-9][a-z0-9_.-]*\.(?:mp4|webp|png|glb|m4a)")
HASH = re.compile(r"[a-f0-9]{64}")
INDEX_FORMAT = re.compile(r"export const publicAssetHashes=Object\.freeze\(Object\.assign\(Object\.create\(null\),(\{.*\})\)\);\n?", re.DOTALL)


def check_digest(site: Path, location: str, digest: str) -> int:
    asset = site / location
    if asset.is_symlink() or not asset.is_file() or not asset.resolve().is_relative_to(site):
        raise ValueError(f"Missing or unsafe media file: {location}")
    with asset.open("rb") as stream:
        actual = hashlib.file_digest(stream, "sha256").hexdigest()
    if not HASH.fullmatch(digest) or actual != digest:
        raise ValueError(f"Media differs from verified public bytes: {location}")
    return asset.stat().st_size


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("site", type=Path, help="Isolated assembled website directory")
    parser.add_argument("--enable", action="store_true", help="Enable the public CDN for this staged package")
    args = parser.parse_args()
    site = args.site.resolve(strict=True)
    try:
        index = INDEX_FORMAT.fullmatch((site / "public-media-index.js").read_text())
        if not index:
            raise ValueError("Expected a reviewed public-media index")
        objects = json.loads(index[1])
        if not objects or not all(MEDIA_PATH.fullmatch(path) for path in objects):
            raise ValueError("Index allows only public canyon, handset, preview and ambient media")
        total = sum(check_digest(site, path[1:], digest) for path, digest in objects.items())
        for filename, digest in json.loads(PREVIEW.read_text()).items():
            check_digest(site, f"assets/app-preview/{filename}", digest)
            filename_path = "/assets/app-preview/" + filename
            if not filename.endswith(".json") and objects.get(filename_path) != digest:
                raise ValueError(f"Public preview index does not match its verified pin: {filename}")
        for platform in ("iphone", "android"):
            manifest = json.loads((site / f"assets/app-preview/{platform}-manifest.json").read_text())
            if manifest.get("welcomeOnly") or len(manifest.get("states", {})) < 2:
                raise ValueError(f"Missing full {platform} preview")
        if args.enable:
            csp = [header["value"] for entry in json.loads((site / "vercel.json").read_text())["headers"]
                   for header in entry["headers"] if header["key"].lower() == "content-security-policy"]
            for directive in ("img-src", "media-src", "connect-src"):
                if not any(ORIGIN in part.split()[1:] for policy in csp for part in policy.split(";")
                           if part.split() and part.split()[0] == directive):
                    raise ValueError(f"Release policy does not allow {ORIGIN} in {directive}")
            updates = {}
            for name in ROUTES:
                path = site / name
                html = path.read_text()
                if html.count("<head>") != 1 or ("hadithly-public-media" in html and TAG not in html):
                    raise ValueError(f"Unexpected media config in {name}")
                if TAG not in html:
                    updates[path] = html.replace("<head>", "<head>\n  " + TAG, 1)
            for path, html in updates.items():
                path.write_text(html)
        print(f"Verified {len(objects)} public media objects ({total:,} bytes) and both full phone manifests.")
    except (OSError, ValueError) as error:
        parser.error(str(error))


if __name__ == "__main__":
    main()
