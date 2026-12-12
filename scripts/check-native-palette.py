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


def required_match(pattern, source, name):
    match = re.search(pattern, source, re.S)
    if not match:
        raise ValueError(f"Cannot read {name}; update the source check with the palette structure")
    return match


def swift_palettes(source):
    base = {}
    for name in ("light", "dark", "paper"):
        block = required_match(rf"static let {name} = ReaderPalette\((.*?)\n    \)", source, f"iOS {name}")[1]
        appearance = required_match(r"\bisDark:\s*(true|false)\b", block, f"iOS {name} appearance")[1]
        base[name] = (appearance == "true", literals(block, r'(\w+): Color\(hex: "([a-fA-F0-9]{6})"\)'))
    rows = {}
    for preset, appearance, expression in re.findall(
        r"case\s+\(\.(\w+),\s*(true|false)\):\s*(\.\w+|presetPalette\([^()]*\))", source,
    ):
        dark = appearance == "true"
        if expression.startswith("."):
            actual_dark, roles = base[expression[1:]]
        else:
            actual_dark = required_match(r"\bdark:\s*(true|false)\b", expression, f"iOS {preset} appearance")[1] == "true"
            roles = colors(re.findall(r'"([a-fA-F0-9]{6})"', expression))
        if dark != actual_dark:
            raise ValueError(f"iOS {preset}/{appearance} resolves the opposite appearance")
        rows[preset, dark] = roles
    return rows


def kotlin_palettes(source):
    base = {}
    for name in ("light", "paper"):
        block = required_match(rf"val {name} = HadithlyColors\((.*?)\n    \)", source, f"Android {name}")[1]
        base[name] = literals(block, r"(\w+) = Color\(0xFF([a-fA-F0-9]{6})\)")
    theme = required_match(r"object ThemeColors\s*\{(.*?)\n\}", source, "Android ThemeColors")[1]
    defaults = required_match(r"data class HadithlyColors\((.*?)\n\)", source, "Android color defaults")[1]
    validate_default = dict(re.findall(r"val (\w+): Color = ThemeColors\.(\w+)", defaults))
    base["dark"] = literals(
        theme, r"val (\w+) = Color\(0xFF([a-fA-F0-9]{6})\)", (validate_default[role] for role in ROLES),
    )
    required_match(r"\bval dark\s*=\s*HadithlyColors\(\s*\)", source, "Android dark defaults binding")
    expression = r"palette\([^()]*\)|(?:this\.)?(?:light|dark|paper)"
    branch = rf"(\{{[^{{}}]*\}}|{expression})"
    case_end = r"(?=\s*(?:\}|(?:\w+\.)*ReaderPreset\.\w+\s*->))"
    rows = {}
    for preset, condition, first, second in re.findall(
        rf"ReaderPreset\.(\w+)\s*->\s*if\s*\(\s*(!?dark)\s*\)\s*{branch}\s*else\s*{branch}{case_end}", source,
    ):
        for dark, expr in ((condition == "dark", first), (condition != "dark", second)):
            expr = expr.removeprefix("{").removesuffix("}").strip()
            if not re.fullmatch(expression, expr, re.S):
                raise ValueError(f"Android {preset.lower()} must resolve a single palette per appearance")
            if expr.startswith("palette"):
                actual_dark = required_match(r"\b(true|false)\s*,?\s*\)$", expr, f"Android {preset} appearance")[1] == "true"
                roles = colors(re.findall(r"0xFF([a-fA-F0-9]{6})", expr))
            else:
                name = expr.removeprefix("this.")
                actual_dark, roles = name == "dark", base[name]
            if dark != actual_dark:
                raise ValueError(f"Android {preset.lower()}/{str(dark).lower()} resolves the opposite appearance")
            rows[preset.lower(), dark] = roles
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
