package com.hadithly.app.features.library

private const val MIN_COMPACT_CARD_WIDTH_DP = 132f
private const val COMPACT_REFLOW_FONT_SCALE = 1.25f

internal fun compactLibraryGridColumns(twoColumnCardWidthDp: Float, fontScale: Float): Int {
    val textRoom = (fontScale / COMPACT_REFLOW_FONT_SCALE).coerceAtLeast(1f)
    return if (twoColumnCardWidthDp >= MIN_COMPACT_CARD_WIDTH_DP * textRoom) 2 else 1
}
