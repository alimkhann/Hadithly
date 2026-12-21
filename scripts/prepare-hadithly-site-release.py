#!/usr/bin/env python3
"""Build an inert, hash-verified full website release from the committed source."""
import argparse
import hashlib
import io
import re
import shutil
import subprocess
import tarfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
WAITLIST_CONFIG_SHA = "a5e2ce2a0b7f30fb53fd7444e72dea33a6ed1a237ea3f6f669766540db441832"


SCENE_ENTRIES = ("index.html", "waitlist/index.html", "release-notes/index.html")
SCENE_STYLES = (
    "assets/fonts/scene-font-faces.css", "scene.css", "studio.css", "join-motion.css",
    "documents.css", "preloader.css", "glass.css", "glass-material.css", "route-motion.css",
)
STYLESHEET = re.compile(r'^([ \t]*)<link rel="stylesheet" href="/([^"?]+)(?:\?[^"]+)?">$', re.M)


def bundle_scene_styles(site):
    parts = [(site / path).read_text().rstrip() for path in SCENE_STYLES]
    for path, part in zip(SCENE_STYLES, parts):
        urls = re.findall(r"url\(\s*([^)]*?)\s*\)", part)
        if re.search(r"@(charset|import)\b", part) or any(
            not url.strip("'\"").startswith(("/", "data:", "https:")) for url in urls
        ):
            raise ValueError(f"Check stylesheet paths before bundling: {path}")
    content = "\n\n".join(parts) + "\n"
    digest = hashlib.sha256(content.encode()).hexdigest()[:16]
    target = f"assets/site-scene-{digest}.css"
    (site / target).write_text(content)
    for name in SCENE_ENTRIES:
        page = site / name
        html = page.read_text()
        paths = tuple(match[1] for match in STYLESHEET.findall(html))
        if paths != SCENE_STYLES:
            raise ValueError(f"Unexpected stylesheet order: {name}")
        first = STYLESHEET.search(html)
        html = html[:first.end()] + STYLESHEET.sub("", html[first.end():])
        html = STYLESHEET.sub(r'\1<link rel="stylesheet" href="/' + target + '">', html, count=1)
        page.write_text(html)


def assemble(previous, output):
    config = (previous / "waitlist-config.js").read_bytes()
    if hashlib.sha256(config).hexdigest() != WAITLIST_CONFIG_SHA:
        raise ValueError("Expected the verified public production waitlist configuration.")
    if output.exists():
        raise ValueError("Use a new isolated output directory.")
    tree = subprocess.check_output(["git", "archive", "HEAD", "site"], cwd=ROOT)
    output.mkdir()
    with tarfile.open(fileobj=io.BytesIO(tree)) as archive:
        archive.extractall(output, filter="data")
    site = output / "site"
    subprocess.run(
        ["python3", str(ROOT / "scripts/prepare-route-styles.py"), str(previous), str(site)], check=True
    )
    previews = site / "assets/app-preview"
    assembled = previews.with_name("app-preview-full")
    subprocess.run(
        ["python3", str(ROOT / "scripts/assemble-website-preview.py"),
         str(previous / "assets/app-preview"), str(assembled)], check=True
    )
    for artifact in assembled.iterdir():
        shutil.copyfile(artifact, previews / artifact.name)
    shutil.rmtree(assembled)
    entries = re.findall(r'"(/assets/[a-z0-9./-]+)": "([a-f0-9]{64})"',
                         (site / "public-media-index.js").read_text())
    if len(entries) != 71 or len(dict(entries)) != len(entries):
        raise ValueError("Unexpected public-media inventory.")
    for name, digest in entries:
        if hashlib.sha256((site / name.lstrip("/")).read_bytes()).hexdigest() != digest:
            raise ValueError(f"Media differs from public inventory: {name}")
    for name in ("index.html", "waitlist/index.html", "release-notes/index.html",
                 "credits/index.html", "privacy/index.html", "terms/index.html", "delete-account/index.html"):
        html = site / name
        text = html.read_text()
        if 'name="hadithly-public-media"' in text:
            raise ValueError(f"Expected an inactive source entry: {name}")
        html.write_text(text.replace('<head>', '<head>\n    <meta name="hadithly-public-media" content="r2-v1">', 1))
    share_path = "/assets/canyon/desktop.webp"
    share_url = f"https://assets.hadithly.app/v1/{dict(entries)[share_path]}{share_path}"
    for name in SCENE_ENTRIES:
        page = site / name
        html = page.read_text()
        expected = f'<meta property="og:image" content="https://hadithly.app{share_path}">'
        if html.count(expected) != 1:
            raise ValueError(f"Unexpected social preview image: {name}")
        page.write_text(html.replace(expected, f'<meta property="og:image" content="{share_url}">'))
    bundle_scene_styles(site)
    (site / "waitlist-config.js").write_bytes(config)
    print("Assembled the pinned stylesheet set, full preview and 71 matching media fallbacks. No upload or deployment.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("previous", type=Path, help="Previously verified full site directory")
    parser.add_argument("output", type=Path, help="New isolated output directory")
    args = parser.parse_args()
    assemble(args.previous.resolve(strict=True), args.output.resolve())


if __name__ == "__main__":
    main()
