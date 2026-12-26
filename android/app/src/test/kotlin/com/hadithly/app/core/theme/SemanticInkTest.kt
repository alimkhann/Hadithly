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
                for (underlay in listOf(Color.White, Color.Black)) {
                    val panel = sheet.compositeOver(underlay)
                    assertContrast(palette.textPrimary, panel, 4.5)
                    assertContrast(palette.textSecondary, panel, 4.5)
                }
                assertTrue(palette.readerSheetSurface(blurred = false).alpha == 1f)
                val material = nativeColorScheme(palette, appearance == ReaderAppearance.DARK)
                assertContrast(material.onError, material.error, 4.5)
                assertContrast(material.onErrorContainer, material.errorContainer, 4.5)
                for (surface in listOf(
                    palette.background,
                    palette.surface,
                    palette.surfaceElevated
                )) {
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
    fun sharedSheetGlassFollowsEnabledSceneAndKeepsInkLegible() {
        for (palette in listOf(ReaderPalettes.dark, ReaderPalettes.light, ReaderPalettes.paper)) {
            val neutral = palette.sheetGlassSurface(Scenery(visible = false), blurred = true)
            val warm = palette.sheetGlassSurface(Scenery(WadiScene.WADI_RUM), blurred = true)
            assertTrue(neutral != warm)
            assertTrue(warm.alpha <= 1f)
            for (scene in WadiScene.entries) {
                for (underlay in listOf(Color.White, Color.Black)) {
                    val tinted = palette.sheetGlassSurface(Scenery(scene), blurred = true).compositeOver(underlay)
                    assertContrast(palette.textPrimary, tinted, 4.5)
                    assertContrast(palette.textSecondary, tinted, 4.5)
                }
            }
            assertTrue(palette.sheetGlassSurface(Scenery(), blurred = false).alpha == 1f)
            assertTrue(palette.sheetGlassSurface(Scenery(), blurred = true, highContrast = true) == palette.background)
        }
    }

    private fun assertContrast(ink: Color, surface: Color, minimum: Double) {
        val limits = listOf(ink.luminance(), surface.luminance()).sorted()
        val ratio = (limits.last() + 0.05) / (limits.first() + 0.05)
        assertTrue("$ink on $surface: $ratio < $minimum", ratio >= minimum)
    }
}
