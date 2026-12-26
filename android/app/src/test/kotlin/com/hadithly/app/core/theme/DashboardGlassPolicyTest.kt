package com.hadithly.app.core.theme

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.graphics.luminance
import com.hadithly.app.core.preferences.ReaderAppearance
import com.hadithly.app.core.preferences.ReaderPreset
import com.hadithly.app.core.preferences.ReaderStyle
import com.hadithly.app.core.preferences.ReaderTheme
import kotlin.math.abs
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class DashboardGlassPolicyTest {
    @Test
    fun quietCardPreservesEveryIntentionalReaderPaletteAndLimitsSceneColor() {
        for (preset in ReaderPreset.entries) {
            for (appearance in listOf(ReaderAppearance.LIGHT, ReaderAppearance.DARK)) {
                val palette = ReaderPalettes.resolved(
                    ReaderStyle(preset, appearance, ReaderTheme.SYSTEM),
                    ReaderTheme.SYSTEM,
                    false,
                    ReaderSurroundings()
                )
                assertEquals(palette.surface, dashboardCardTint(palette, opaque = true))
                val tint = dashboardCardTint(palette, opaque = false)
                assertEquals(.94f, tint.alpha, .01f)
                val warm = tint.compositeOver(Color(0xFFFF6200))
                val cool = tint.compositeOver(Color(0xFF005AFF))
                for (delta in listOf(
                    warm.red - cool.red,
                    warm.green - cool.green,
                    warm.blue - cool.blue
                )) {
                    assertTrue("Scene overwhelmed ${preset.name}: $delta", abs(delta) <= .07f)
                }
                for (canvas in listOf(Color.White, Color.Black, warm, cool)) {
                    val surface = tint.compositeOver(canvas)
                    val low = minOf(palette.textPrimary.luminance(), surface.luminance())
                    val high = maxOf(palette.textPrimary.luminance(), surface.luminance())
                    assertTrue(
                        "Unreadable ${preset.name} ${appearance.name}",
                        (high + .05f) / (low + .05f) >= 4.5f
                    )
                }
            }
        }
    }

    @Test
    fun smallGlassTransmitsLightWithoutMakingLightAppearanceOrDimmedChromeUnreadable() {
        val dark = floatingGlassTintAlpha(true, strength = .74f, dim = 0f)
        val dimmed = floatingGlassTintAlpha(true, strength = .74f, dim = 1f)
        assertTrue(dark in .25f..0.35f)
        assertTrue(dimmed > dark)
        val light = floatingGlassTintAlpha(false, strength = .74f, dim = 0f)
        assertTrue(light >= .56f)
        val scene = Color(0xFF6B6B6B)
        val peakHighlight = floatingGlassHighlightAlpha(dark = true, dim = 0f) * 1.15f
        val reflected = Color.White.copy(alpha = peakHighlight).compositeOver(
            ReaderPalettes.dark.surface.copy(alpha = dark).compositeOver(scene)
        )
        assertTrue(
            "Floating chrome should remain near actual scene luminance",
            reflected.luminance() > scene.luminance() * .8f
        )
        val contrast =
            (ReaderPalettes.dark.textPrimary.luminance() + .05f) / (reflected.luminance() + .05f)
        assertTrue("Controls need readable primary ink", contrast >= 4.5f)
    }

    @Test
    fun glassDesaturatesSceneWithoutTintingNeutralOrDiscardingItsLuminance() {
        for (dark in listOf(true, false)) {
            val matrix = glassFrostMatrix(dark, .52f, .82f)
            fun output(channel: Int, rgb: List<Float>): Float {
                val i = 5 * channel
                return (0..2).sumOf { (matrix[i + it] * rgb[it]).toDouble() }.toFloat() +
                    matrix[i + 4]
            }
            val warm = listOf(180f, 90f, 40f)
            assertEquals((180f - 40f) * .52f * .82f, output(0, warm) - output(2, warm), .01f)
            val gray = listOf(95f, 95f, 95f)
            assertEquals(output(0, gray), output(2, gray), .01f)
            assertEquals(
                82f,
                output(1, listOf(145f, 145f, 145f)) -
                    output(1, listOf(45f, 45f, 45f)),
                .01f
            )
        }
    }
}
