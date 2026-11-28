# Hadithly native design contract

Apply this contract to SwiftUI and Compose changes. Read the Linear issue for
the flow's current requirements and [the architecture map](docs/ARCHITECTURE.md)
for state ownership.

## Reading and navigation

- Give the hadith and its translation the most space. Use a quiet, readable
  hierarchy with clear provenance, availability, and actionable recovery.
- Preserve signed-out reading. Ask for an account, upgrade, or permission where
  the person can understand its purpose. Preserve cancellation and return to
  the originating position.
- Use the platform's navigation, safe areas, focus, and controls. Keep actions
  and outcomes consistent across iOS and Android. Use stable native Material 3
  components in Compose, including Expressive components where they improve
  the interaction. Keep platform-specific layout within the same flow.
- Adapt to available width. Use compact navigation and one legible reading
  column in narrow windows. In wider windows give supporting navigation its
  own space when useful. Preserve selection, open sheets, and the semantic
  reading position across resize, rotation, and fold/unfold.

## Spacing

- Use the [spacing guide](docs/SPACING.md) for shared tokens and tab heading layout.
  Align headings and content to a common leading edge. Use space to show which
  items belong together.

## Type, color, and feedback

- Use native text styles for chrome. Let accessibility text sizes reflow
  controls. Match real content in fixtures, including long bilingual text.
- Keep Arabic and translation styles independently adjustable. Preserve Arabic
  joining and right-to-left layout. Test directional actions and mixed scripts
  with the interface and reading directions varied independently.
- Reuse semantic colors and the existing palettes in
  [iOS Theme](ios/Hadithly/Core/Theme/Theme.swift),
  [iOS ReaderPalette](ios/Hadithly/Core/Theme/ReaderPalette.swift), and
  [Android Theme](android/app/src/main/kotlin/com/hadithly/app/core/theme/Theme.kt).
  Check contrast in light and dark, including Paper and preview states. Keep
  app and Reader appearance independent.
- Use motion to show a change of state, preserve orientation, or track a
  gesture. Make motion interruptible and give Reduce Motion equivalent
  behavior. Reserve native haptics for deliberate actions or meaningful
  boundaries. Gesture updates, decorative motion, and background state
  changes stay silent.
- Labels and actions must work with VoiceOver or TalkBack and without color,
  motion, or haptics. Keep focus and touch targets stable during transitions.

## Prototype and verify

- Capture or mock one flow with synthetic content. Save decisions and approved
  design references on the issue. Update this contract if a change introduces
  a reusable rule. A Figma prototype can establish the intended interaction.
- Check rendered SwiftUI and Compose states before sign-off. Cover compact and
  wide widths, light and dark, RTL, large text, and Reduce Motion where they
  affect the flow. Report simulator, device, language and spoken
  accessibility evidence separately.
