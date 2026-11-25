package com.hadithly.app.core.theme

import com.hadithly.app.core.preferences.ReaderAppearance
import com.hadithly.app.core.preferences.ReaderPreset
import com.hadithly.app.core.preferences.ReaderStyle
import com.hadithly.app.core.preferences.ReaderTheme
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class ReaderSurroundingsTest {
    @Test fun lightSensorUsesHysteresis() {
        assertTrue(surroundingsDark(10f, null))
        assertTrue(surroundingsDark(30f, true))
        assertFalse(surroundingsDark(45f, true))
        assertFalse(surroundingsDark(30f, false))
        assertTrue(surroundingsDark(15f, false))
        assertTrue(surroundingsDark(Float.NaN, true))
    }

    @Test fun styleFallsBackToDeviceWhenSensorIsUnavailable() {
        val style = ReaderStyle(ReaderPreset.PAPER, ReaderAppearance.SURROUNDINGS, ReaderTheme.PAPER)
        val missing = ReaderSurroundings()
        assertEquals(ReaderPalettes.paper, ReaderPalettes.resolved(style, ReaderTheme.PAPER, false, missing))
        val darkFallback = ReaderPalettes.resolved(style, ReaderTheme.PAPER, true, missing)
        assertNotEquals(ReaderPalettes.paper.background, darkFallback.background)
        assertEquals(darkFallback, ReaderPalettes.resolved(style, ReaderTheme.PAPER, false, ReaderSurroundings(dark = true, available = true)))
    }
}
