# Hadithly spacing

Use [the design contract](../DESIGN.md) for the rest of the native interface.
The spacing scale uses points in SwiftUI and dp in Compose. Reuse
[`Theme.Spacing`](../ios/Hadithly/Core/Theme/Theme.swift) on iOS and
[`Spacing`](../android/app/src/main/kotlin/com/hadithly/app/core/theme/Theme.kt)
on Android.

| Token | Size | Default use |
| --- | ---: | --- |
| `xs` | 4 | Related text, such as a label and its value |
| `sm` | 8 | Items within the same control or small group |
| `md` | 12 | Rows within a group |
| `lg` | 16 | Page gutters and the gap between a tab heading and its content |
| `xl` | 24 | Separate sections |
| `xxl` | 32 | Major breaks between groups |

These defaults describe custom layouts. Keep native control insets where the
platform supplies them. Give a gap one owner so container padding and stack
spacing do not both add to it.

The public site uses the same six steps in rem in
[`site/styles.css`](../site/styles.css). Use its fluid section gap for major
web sections, not a new number per page. Give fixed artwork geometry, minimum
touch targets, and Reader text controls their own names rather than folding
them into spacing.

## iPhone root tabs

- Start the heading row 16 points below the top safe area. Measure from the
  safe area so the spacing adapts across iPhones.
- Use `TabHeading` for Today, Library, Saved, and Settings. It uses the system
  large title, marks it as a heading, and expands beyond its 44-point minimum
  as text grows. Use leading and trailing alignment so the layout mirrors in RTL.
- Leave 16 points between the heading row and the first content group. Match
  the heading to the leading edge of that group. In Settings, the native List
  owns the gap after the title section.
- Align Library and Saved actions to the resting heading row. Give each action
  a 44-by-44-point target. Leave room for the heading and keep the target
  tappable as content scrolls or text grows.
- Keep the heading and its top inset in the scroll content. The root bar stays
  hidden. At rest the heading starts below the status bar, and during a scroll
  content extends behind the status bar and the native tab bar. Child screens
  keep their native title and Back controls. Check Settings by releasing a
  short scroll and returning from a scrolled subpage.

See [Apple's layout guidance](https://developer.apple.com/design/human-interface-guidelines/layout)
for safe areas, alignment, and Dynamic Type.
