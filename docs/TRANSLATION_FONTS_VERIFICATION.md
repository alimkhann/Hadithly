# Translation typeface verification

The reader and Saved previews share the System, Literata, and Noto Sans
translation font selection. System remains the default for existing data.
The platform supplies fallback glyphs for scripts outside a bundled font.
The font selection changes the reader layout signature so restoring a saved
position uses its semantic anchor after reflow. System keeps the prior layout
signature. The fonts and their SIL Open Font License 1.1 notices are recorded
in [Font license records](FONT_LICENSES.md).

The local backend accepts an optional `translationFont` field and retains it
when an older client saves preferences without the field. The new clients only
send it after the current authenticated session receives the new backend's
`translationFontSupported` response. With an older backend, the choice remains
local and an older server response cannot overwrite it.
Backend changes have not been deployed. Cross-device font sync requires a
separately approved backend deployment and live verification. Existing clients
continue to omit the optional field.

The backend preference tests cover older-client saves, old version migration,
unknown valid font IDs, malformed IDs, and defaults. Android instrumented
Settings checks cover selected state, preview changes, and old-server adoption;
a reader and Saved fixture asserts both native text layouts use Literata. iOS
tests check registration of both fonts, old-server adoption, Settings selection,
and preview changes. Native reading-position tests check semantic restoration
when the typeface changes. An iOS reader fixture also changes the font while a
recent page is inactive and confirms its restored viewport fraction. These
checks do not establish physical-device,
spoken accessibility, native-language, or live cross-device sync acceptance.
