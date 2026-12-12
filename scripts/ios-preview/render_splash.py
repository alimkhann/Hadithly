#!/usr/bin/env python3
import argparse
import hashlib
import json
import re
import subprocess
import sys
import tempfile
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
IOS = REPO / "ios/Hadithly"
ASSETS = IOS / "Resources/Assets.xcassets"
SPLASH = IOS / "App/ScenicLaunch.swift"
PREFS = IOS / "Core/Preferences/ReaderPreferences.swift"
PALETTE = IOS / "Core/Theme/ReaderPalette.swift"
HOST = HERE / "SplashHost.swift"
SCENES = ("original", "paper", "quiet", "classic", "bold", "serene")


def between(source, start, stop):
    offset = source.index(start)
    return source[offset:source.index(stop, offset + len(start))].rstrip()


def make_swift():
    launch = between(SPLASH.read_text(), "private struct LaunchArtwork", "\nextension ReaderPreset {")
    launch = re.sub(r'\bImage\((?="|scene\s*==)', 'assetImage(', launch)
    if launch.count("assetImage(") != 4:
        raise ValueError("The production splash image calls changed. Update the asset bridge before rendering.")
    presets = between(PREFS.read_text(), "    var sceneName: String {", "    func sceneTheme(")
    colors = between(PALETTE.read_text(), "struct ReaderPalette:", "    static func resolvedApp(") + "\n}"
    cases = ", ".join(SCENES)
    return f"{HOST.read_text()}\n\nenum ReaderPreset: String, CaseIterable {{\n    case {cases}\n{presets}\n}}\n\n{colors}\n\n{launch}\n"


def assets_in_use():
    scene_assets = between(PREFS.read_text(), "    var sceneAsset: String {", "    func sceneTheme(")
    names = re.findall(r'"([^"]+)"', scene_assets)
    for name in names + ["RedEarthLaunch", "ScenicDrift", "HadithlyWordmark"]:
        dataset = ASSETS / f"{name}.imageset"
        contents = dataset / "Contents.json"
        yield contents
        for entry in json.loads(contents.read_text())["images"]:
            if "filename" in entry:
                yield dataset / entry["filename"]


def render(out, scratch, scene, phase, size):
    generated = make_swift()
    signature = hashlib.sha256(generated.encode()).hexdigest()
    binary, stamp = scratch / "splash", scratch / "signature"
    if not binary.exists() or not stamp.exists() or stamp.read_text() != signature:
        source = scratch / "main.swift"
        source.write_text(generated)
        subprocess.run(["xcrun", "--sdk", "macosx", "swiftc", str(source), "-o", str(binary)], check=True)
        stamp.write_text(signature)
    subprocess.run([str(binary), str(ASSETS), str(out), scene, str(phase), str(size[0]), str(size[1])], check=True)
    print(out, flush=True)


def main():
    p = argparse.ArgumentParser(description="Render Hadithly splash artwork from current SwiftUI source, without an app build or simulator.")
    p.add_argument("--output", type=Path, default=Path(tempfile.gettempdir()) / "hadithly-splash-preview.png")
    p.add_argument("--scene", choices=("all", *SCENES), default="all")
    p.add_argument("--phase", type=float, default=0.82)
    p.add_argument("--size", nargs=2, type=int, default=(198, 430), metavar=("WIDTH", "HEIGHT"))
    p.add_argument("--watch", action="store_true", help="Re-render after a source or image edit. Ctrl-C to stop.")
    a = p.parse_args()
    if sys.platform != "darwin":
        p.error("The renderer uses macOS SwiftUI and AppKit.")
    if not 0 <= a.phase <= 1 or any(not 64 <= dim <= 2000 for dim in a.size):
        p.error("Phase must be 0–1; width and height must each be 64–2000.")
    out = a.output.expanduser().resolve()
    with tempfile.TemporaryDirectory(prefix="hadithly-splash-preview-") as scratch:
        previous = None
        while True:
            try:
                inputs = [SPLASH, PREFS, PALETTE, HOST, *assets_in_use()]
                fingerprint = tuple((path, path.stat().st_mtime_ns) for path in inputs)
                if fingerprint != previous:
                    previous = fingerprint
                    render(out, Path(scratch), a.scene, a.phase, a.size)
            except (OSError, ValueError, subprocess.CalledProcessError) as error:
                print(error, file=sys.stderr, flush=True)
                if not a.watch:
                    return 1
            if not a.watch:
                return 0
            time.sleep(0.8)


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        sys.exit(0)
