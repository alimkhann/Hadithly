# Reader Contents, search, and opening recovery

November 5, 2026. Debug builds on the iPhone 18 Pro simulator with iOS 27.0
and `emulator-5554` with Android 16. Checks use local fixtures and the
production reader screens. The Contents fixtures use Arabic UI and long
bilingual labels. Opening and search checks use English UI and default type.

## Contents and search

- Volume and chapter labels use the physical left edge in Arabic UI, with
  an inset for chapters. The iOS screenshot shows the mixed-script wrapping
  and the Arabic subtitle. Android additionally checks line positions and
  bidirectional text runs in the rendered Compose layout.
- The search sheet stores the submitted query with its returned rows.
  Highlighting covers every literal, case-insensitive occurrence in a snippet.
  A row without a literal occurrence still appears. The fixture uses repeated
  phrases and a query containing a literal plus sign.
- The rendered Android spans and iOS attributed runs use reader palette
  colors. Text contrast against the highlight fill exceeds 4.5:1 in Light,
  Paper, and Dark on both platforms. A native search on each app opens hadith
  58 from a reader on hadith 57.

## Opening recovery

The outline request and the first page request independently failed with an
injected disconnected transport on each app. Both pre-change screens showed
the error with no Close button. With the actions in place, Close returns to the
same source while the injected failure persists. After restoring the transport,
Retry requests the original outline and target again, then opens Bukhari 57
on page 3 with the supplied position at fraction 0.4.

These checks use simulated transport failures. Physical devices and live
connection recovery were outside this run. In-reader page-turn recovery
has separate coverage.

Logs and iOS screenshots are under
`/Users/alim/Developer/Artifacts/Hadithly/reader-contents-20261105`.
