package com.hadithly.app.core.theme

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.graphics.luminance
import com.hadithly.app.core.preferences.ReaderAppearance
import com.hadithly.app.core.preferences.ReaderPreset
import com.hadithly.app.core.preferences.ReaderStyle
import com.hadithly.app.core.preferences.ReaderTheme
import org.junit.Assert.assertTrue
import org.junit.Test

class SemanticInkTest {
    @Test
    fun readerSheetsErrorTextAndSavedMarkersContrastInEveryPalette() {
        for (preset in ReaderPreset.entries) {
            for (appearance in listOf(ReaderAppearance.LIGHT, ReaderAppearance.DARK)) {
                val palette = ReaderPalettes.resolved(
                    ReaderStyle(preset, appearance, ReaderTheme.SYSTEM),
                    ReaderTheme.SYSTEM,
                    systemDark = false,
                    surroundings = ReaderSurroundings()
                )
                val sheet = palette.readerSheetSurface(blurred = true)
                for (underlay in listOf(Color.White, Color.Black, ThemeColors.Brand)) {
                    val panel = sheet.compositeOver(underlay)
                    assertContrast(palette.textPrimary, panel, 4.5)
                    assertContrast(palette.textSecondary, panel, 4.5)
                }
                assertTrue(palette.readerSheetSurface(blurred = false) == palette.background)
                val accessibleSheet = palette.readerSheetSurface(
                    blurred = true,
                    highContrast = true
                )
                assertTrue(accessibleSheet == palette.background)
                val track = palette.toggleTrack()
                assertContrast(Color.White, track, 3.0)
                val material = nativeColorScheme(palette, appearance == ReaderAppearance.DARK)
                assertContrast(material.onError, material.error, 4.5)
                assertContrast(material.onErrorContainer, material.errorContainer, 4.5)
                for (surface in listOf(
                    palette.background,
                    palette.surface,
                    palette.surfaceElevated
                )) {
                    assertContrast(track, surface, 3.0)
                    val error = SemanticInk.error.on(surface)
                    val banner = error.copy(alpha = ChromeOpacity.ERROR_FILL).compositeOver(surface)
                    assertContrast(error, banner, 4.5)
                    assertContrast(palette.destructive, surface, 4.5)
                    assertContrast(palette.bookmark, surface, 3.0)
                    assertContrast(palette.favorite, surface, 3.0)
                }
            }
        }
    }

    @Test
    fun sharedSheetGlassUsesPaletteNotArtificialSceneTintAndKeepsInkLegible() {
        for (palette in listOf(ReaderPalettes.dark, ReaderPalettes.light, ReaderPalettes.paper)) {
            val neutral = palette.sheetGlassSurface(blurred = true)
            assertTrue(palette.readerSheetSurface(blurred = true).alpha > 0.9f)
            for (underlay in listOf(Color.White, Color.Black)) {
                val panel = neutral.compositeOver(underlay)
                assertContrast(palette.textPrimary, panel, 4.5)
                assertContrast(palette.textSecondary, panel, 4.5)
            }
            assertTrue(palette.sheetGlassSurface(blurred = false).alpha == 1f)
            assertTrue(
                palette.sheetGlassSurface(blurred = true, highContrast = true) == palette.background
            )
        }
    }

    private fun assertContrast(ink: Color, surface: Color, minimum: Double) {
        val limits = listOf(ink.luminance(), surface.luminance()).sorted()
        val ratio = (limits.last() + 0.05) / (limits.first() + 0.05)
        assertTrue("$ink on $surface: $ratio < $minimum", ratio >= minimum)
    }
}
