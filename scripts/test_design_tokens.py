#!/usr/bin/env python3
"""Exercise the incremental token lint's policy on each surface."""
import unittest
from pathlib import Path
from runpy import run_path

lint = run_path(str(Path(__file__).with_name("check-design-tokens.py")))
additions = lint["additions"]
scan = lint["scan"]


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


if __name__ == "__main__":
    unittest.main()
