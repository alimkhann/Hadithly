#!/usr/bin/env python3
"""Check native Reader palette parity and content contrast in both appearances."""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SWIFT = ROOT / "ios/Hadithly/Core/Theme/ReaderPalette.swift"
KOTLIN = ROOT / "android/app/src/main/kotlin/com/hadithly/app/core/theme/Theme.kt"
PRESETS = ("original", "paper", "quiet", "classic", "bold", "serene")
ROLES = ("background", "surface", "surfaceElevated", "textPrimary", "textSecondary", "divider")
SURFACES = ROLES[:3]
TEXT = ROLES[3:5]


def luminance(color):
    channels = [int(color[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    linear = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in channels]
    return sum(c * w for c, w in zip(linear, (0.2126, 0.7152, 0.0722), strict=True))


def contrast(first, second):
    lo, hi = sorted((luminance(first), luminance(second)))
    return (hi + 0.05) / (lo + 0.05)


def colors(values):
    return dict(zip(ROLES, (value.upper() for value in values), strict=True))


def literals(block, pattern, names=ROLES):
    values = dict(re.findall(pattern, block))
    return colors(values[name] for name in names)


def swift_palettes(source):
    rows = {}
    for name, preset, dark in (("light", "original", False), ("dark", "original", True), ("paper", "paper", False)):
        block = re.search(rf"static let {name} = ReaderPalette\((.*?)\n    \)", source, re.S)[1]
        rows[preset, dark] = literals(block, r'(\w+): Color\(hex: "([a-fA-F0-9]{6})"\)')
    for preset, appearance, arguments in re.findall(
        r"case \(\.(\w+), (true|false)\): presetPalette\(([^\n]+)\)", source,
    ):
        rows[preset, appearance == "true"] = colors(re.findall(r'"([a-fA-F0-9]{6})"', arguments))
    return rows


def kotlin_palettes(source):
    rows = {}
    for name, preset in (("light", "original"), ("paper", "paper")):
        block = re.search(rf"val {name} = HadithlyColors\((.*?)\n    \)", source, re.S)[1]
        rows[preset, False] = literals(block, r"(\w+) = Color\(0xFF([a-fA-F0-9]{6})\)")
    theme = re.search(r"object ThemeColors \{(.*?)\n\}", source, re.S)[1]
    names = ("Background", "Surface", "SurfaceElevated", "TextPrimary", "TextSecondary", "SurfaceElevated")
    rows["original", True] = literals(theme, r"val (\w+) = Color\(0xFF([a-fA-F0-9]{6})\)", names)
    for preset, choices in re.findall(r"ReaderPreset\.(\w+)\s*->\s*([^\n]+)", source):
        for arguments, dark in re.findall(r"\bpalette\(([^\n()]*)\b(true|false)\s*\)", choices):
            rows[preset.lower(), dark == "true"] = colors(re.findall(r"0xFF([a-fA-F0-9]{6})", arguments))
    return rows


def check(swift, kotlin):
    expected = {(preset, dark) for preset in PRESETS for dark in (False, True)}
    if set(swift) != expected or set(kotlin) != expected:
        raise ValueError(f"Expected 12 palettes; iOS: {sorted(swift)}; Android: {sorted(kotlin)}")
    for preset, dark in sorted(expected):
        name = f'{preset}/{"dark" if dark else "light"}'
        values = swift[preset, dark]
        for role, value in values.items():
            other = kotlin[preset, dark][role]
            if value != other:
                raise ValueError(f"{name}.{role}: iOS #{value} != Android #{other}")
        if len({values[surface] for surface in SURFACES}) != len(SURFACES):
            raise ValueError(f"{name}: canvas, surface and raised surface must be distinct")
        ratios = {f"{text}/{surface}": contrast(values[text], values[surface]) for text in TEXT for surface in SURFACES}
        minimum_role = min(ratios, key=ratios.__getitem__)
        minimum = ratios[minimum_role]
        if minimum < 4.5:
            raise ValueError(f"{name}.{minimum_role}: {minimum:.2f}:1 below 4.5:1")
        print(f"{name}: native roles match; minimum text contrast {minimum:.2f}:1")


if __name__ == "__main__":
    check(swift_palettes(SWIFT.read_text()), kotlin_palettes(KOTLIN.read_text()))
