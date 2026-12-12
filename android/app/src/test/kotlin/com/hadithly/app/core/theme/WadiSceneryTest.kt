package com.hadithly.app.core.theme

import androidx.compose.ui.graphics.luminance
import com.hadithly.app.core.preferences.ReaderPreset
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class WadiSceneryTest {
    @Test
    fun parallaxNeverShowsArtBeyondTheHeader() {
        assertEquals(1f, sceneryOpacity(-1f), 0f)
        assertEquals(1f, sceneryOpacity(0f), 0f)
        assertEquals(.5f, sceneryOpacity(.5f), 0f)
        assertEquals(0f, sceneryOpacity(1f), 0f)
        assertEquals(0f, sceneryOpacity(8f), 0f)
        val samples = (0..100).map { sceneryOpacity(it / 100f) }
        assertTrue(samples.zipWithNext().all { (left, right) -> left >= right })
    }

    @Test
    fun everyLandscapeResolvesToReadableDarkInk() {
        for (scene in WadiScene.entries) {
            val palette = ReaderPalettes.night(ReaderPreset.entries[scene.ordinal])
            val background = palette.background.luminance()
            assertTrue(background < .1f)
            assertTrue((palette.textPrimary.luminance() + .05f) / (background + .05f) >= 4.5f)
        }
    }
}
