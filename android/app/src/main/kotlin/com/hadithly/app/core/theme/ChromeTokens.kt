package com.hadithly.app.core.theme

import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
internal object ChromeShapes {
    val controlRadius = 14.dp
    val panelRadius = 20.dp
    val control = RoundedCornerShape(controlRadius)
    val panel = RoundedCornerShape(panelRadius)
    val pill = CircleShape
}

internal object ChromeElevation {
    val floating = 3.dp
}

internal object ChromeOpacity {
    const val GLASS = 0.96f
    const val GLASS_BORDER = 0.62f
    const val GLASS_CONTROL = 0.88f
    const val ERROR_FILL = 0.08f
}

internal object ChromeType {
    val rootHeading: TextStyle
        @Composable get() = MaterialTheme.typography.headlineLarge.copy(
            fontSize = 34.sp,
            lineHeight = 41.sp,
            fontWeight = FontWeight.Bold
        )
    val title: TextStyle
        @Composable get() = MaterialTheme.typography.titleLarge.copy(
            fontWeight = FontWeight.SemiBold
        )
    val section: TextStyle
        @Composable get() = MaterialTheme.typography.titleMedium.copy(
            fontWeight = FontWeight.SemiBold
        )
    val body: TextStyle
        @Composable get() = MaterialTheme.typography.bodyLarge
    val label: TextStyle
        @Composable get() = MaterialTheme.typography.bodyMedium
    val caption: TextStyle
        @Composable get() = MaterialTheme.typography.bodySmall
    val tabular: TextStyle
        @Composable get() = MaterialTheme.typography.bodyMedium.copy(fontFeatureSettings = "tnum")
}

internal class ContrastInk(darkSurface: Long, lightSurface: Long) {
    private val onDark = Color(darkSurface)
    private val onLight = Color(lightSurface)

    fun on(surface: Color): Color = if (surface.luminance() < 0.45f) onDark else onLight
}

internal object SemanticInk {
    val destructiveActionFill = Color(0xFFB91C1C)
    val error = ContrastInk(0xFFFCA5A5, 0xFF991B1B)
    val bookmark = ContrastInk(0xFFF59E0B, 0xFFB45309)
    val favorite = ContrastInk(0xFFF472B6, 0xFFBE185D)
    val sahih = ContrastInk(0xFF34D399, 0xFF15803D)
    val hasan = ContrastInk(0xFFFBBF24, 0xFFB45309)
    val daif = ContrastInk(0xFFF87171, 0xFFB91C1C)
    val unverified = ContrastInk(0xFF9CA3AF, 0xFF6B7280)
}
