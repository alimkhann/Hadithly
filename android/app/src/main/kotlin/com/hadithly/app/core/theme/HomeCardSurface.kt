package com.hadithly.app.core.theme

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.unit.dp

/** Card material follows the actual canvas; it never samples the raw scene behind it. */
internal fun dashboardCardTint(colors: HadithlyColors, opaque: Boolean): Color = if (opaque) {
    colors.surface
} else {
    lerp(
        colors.surface,
        colors.textPrimary,
        .038f
    ).copy(alpha = .94f)
}

internal fun Modifier.dashboardCardSurface(
    colors: HadithlyColors,
    opaque: Boolean,
    shape: Shape = ChromeShapes.panel
): Modifier = clip(shape)
    .background(dashboardCardTint(colors, opaque))
    .border(.65.dp, colors.textPrimary.copy(alpha = .09f), shape)

internal fun Modifier.homeCardSurface(colors: HadithlyColors, opaque: Boolean): Modifier =
    dashboardCardSurface(colors, opaque)
