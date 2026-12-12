#!/usr/bin/env python3
"""Exercise the incremental token lint's policy on each surface."""
import re
import unittest
from contextlib import redirect_stdout
from io import StringIO
from pathlib import Path
from runpy import run_path

lint = run_path(str(Path(__file__).with_name("check-design-tokens.py")))
additions = lint["additions"]
scan = lint["scan"]
palette = run_path(str(Path(__file__).with_name("check-native-palette.py")))


class TokenLintTests(unittest.TestCase):
    def test_new_css_literals_fail_in_every_category(self):
        raw = """
        .item { color: #a31; font-weight: 650; font-size: 13px; padding: 0 5px;
                border-radius: 7px; box-shadow: 0 2px 3px var(--shadow-ink); }
        """
        self.assertEqual(len(list(additions("site/styles.css", "", raw))), 6)

    def test_named_recipes_and_native_keywords_pass(self):
        named = """
        :root { --control-ink: #a31; --space-xs: 4px; --corner: 8px; --text: .8rem; }
        .item { color: var(--control-ink); font-size: var(--text); padding: 0 var(--space-xs);
                gap: calc(2 * var(--space-xs)); border-radius: var(--corner); box-shadow: none; }
        @media (forced-colors: active) { .item:focus-visible { outline-color: ButtonText; } }
        """
        self.assertFalse(scan("site/styles.css", named))

    def test_old_value_passes_but_copied_use_fails(self):
        base = ".old { color: #a31; }"
        edited = ".old {\n color: #a31; } .new { color: #a31; }"
        self.assertEqual(list(additions("site/styles.css", base, edited)), [(2, "color: #a31")])

    def test_css_ignores_assets_comments_and_html_data(self):
        source = '.art { background: url("/assets/black.jpg"); /* color: #fff */ }'
        self.assertFalse(scan("site/styles.css", source))
        self.assertFalse(scan("site/assets/render.css", ".art { color: black; }"))
        self.assertFalse(scan("site/index.html", '<p data-style="sample">Example</p>'))
        self.assertTrue(scan("site/index.html", '<p style="color: white">Example</p>'))

    def test_named_color_and_inline_stylesheet_fail(self):
        self.assertTrue(scan("site/styles.css", ".note { color: tomato; }"))
        self.assertFalse(scan("site/styles.css", ".note { color: CanvasText; }"))
        self.assertTrue(scan("site/index.html", "<style>.note { color: red; }</style>"))

    def test_native_palette_is_an_owner_and_feature_uses_it(self):
        for theme, feature, source in (
            ("ios/Hadithly/Core/Theme/Theme.swift", "ios/Hadithly/Features/Reader/View.swift", 'Color(hex: "F59E0B")'),
            ("android/app/src/main/kotlin/app/core/theme/Theme.kt", "android/app/src/main/kotlin/app/Foo.kt",
             "Color(0xFF_F59E0B)"),
        ):
            with self.subTest(feature=feature):
                self.assertFalse(scan(theme, source))
                self.assertFalse(scan(feature, "// " + source))
                self.assertEqual(len(scan(feature, source)), 1)
                self.assertFalse(scan(feature, "palette.bookmark"))

    def test_native_hex_with_hash_is_still_a_literal(self):
        path = "ios/Hadithly/Features/Today/View.swift"
        self.assertEqual(scan(path, 'Color(hex: "#F59E0B")'), scan(path, 'Color(hex: "F59E0B")'))


class PaletteLintTests(unittest.TestCase):
    def setUp(self):
        self.swift = palette["SWIFT"].read_text()
        self.kotlin = palette["KOTLIN"].read_text()
        self.swift_roles = palette["swift_palettes"](self.swift)

    def test_reader_presets_pass(self):
        with redirect_stdout(StringIO()):
            palette["check"](self.swift_roles, palette["kotlin_palettes"](self.kotlin))

    def test_android_dark_default_drift_fails(self):
        kotlin = self.kotlin.replace("val background: Color = ThemeColors.Background", "val background: Color = ThemeColors.Surface", 1)
        self.assertNotEqual(kotlin, self.kotlin)
        with redirect_stdout(StringIO()), self.assertRaisesRegex(ValueError, "original/dark.background"):
            palette["check"](self.swift_roles, palette["kotlin_palettes"](kotlin))

    def test_android_branch_inversion_fails(self):
        kotlin, count = re.subn(r"(ReaderPreset\.QUIET\s*->\s*if\s*\()\s*dark\s*(\))", r"\1!dark\2", self.kotlin)
        self.assertEqual(count, 1)
        with self.assertRaisesRegex(ValueError, "Android quiet/false resolves the opposite appearance"):
            palette["kotlin_palettes"](kotlin)

    def test_android_block_cannot_return_an_unchecked_palette(self):
        kotlin, count = re.subn(
            r"(ReaderPreset\.SERENE[\s\S]+?0xFFB9C4D6\s*,\s*false\s*,?\s*\))",
            r"\1\n            palette(0xFFEDF0F7, 0xFFEDF0F7, 0xFFD3DAE9, 0xFF273247, 0xFF515F77, 0xFFB9C4D6, false)",
            self.kotlin,
        )
        self.assertEqual(count, 1)
        with self.assertRaisesRegex(ValueError, "Android serene must resolve a single palette"):
            palette["kotlin_palettes"](kotlin)

    def test_equal_but_insufficient_text_contrast_fails(self):
        swift_roles = {appearance: dict(roles) for appearance, roles in self.swift_roles.items()}
        kotlin_roles = palette["kotlin_palettes"](self.kotlin)
        for roles in (swift_roles, kotlin_roles):
            roles["quiet", False]["textSecondary"] = "536A5D"
        with redirect_stdout(StringIO()), self.assertRaisesRegex(ValueError, "quiet/light.textSecondary/surfaceElevated"):
            palette["check"](swift_roles, kotlin_roles)



if __name__ == "__main__":
    unittest.main()
