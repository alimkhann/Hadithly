# Reader entry verification

November 28, 2026. Tests use iPhone 18 Pro on iOS 27 and `emulator-5554`
on Android 16, with synthetic content and no live deployment credentials.
The [architecture map](ARCHITECTURE.md) links the production callers.

- Each platform resolves a fresh collection or a saved reading position in
  one Reader entry module. Today and Library call that resolver. Android's
  Today shelf now resumes a saved position, matching Library and iOS.
- The Continue rail keeps its existing legacy exact-reference fallback.
  Saved and canonical link targets retain their own source. A canonical link
  lets the Reader model infer the volume. iOS retains the source cover zoom
  and Android retains the reader-scoped ViewModel store and origin animation.
- The entry fixtures exercise those target constructors, their native
  presentation and model, and explicit Close to the same source. Their page
  transport is local. OS link association and live delivery remain open.

## Baseline

iOS reproduced semantic Continue and vertical scrolling without a page turn.
The opening Retry fixture stopped at the equal-width assertion on iOS 27.
Android passed semantic Continue and first-page failure with Retry and Close.

## Entry results

- Both native entry journeys opened a fresh collection, reopened with a saved
  position, then exercised Continue, Saved, and a parsed canonical link.
  Each asserted the expected hadith and returned to its own source on Close.
- Both native outline and first-page Retry fixtures recovered the original
  target. The iOS controls now use the same localized label width for Close
  and Retry. Both iOS recovery tests passed their existing size checks.
- Android Back left Reader open while Back and drag dismissed its child sheet.
  The accessible Close action then exited. The iOS canonical-volume and
  Continue widget unit tests also passed.
- The lint runner now requests fixed Git diff prefixes. The local Git setting
  previously labelled working paths with `w/`, skipping edited tracked lines.
