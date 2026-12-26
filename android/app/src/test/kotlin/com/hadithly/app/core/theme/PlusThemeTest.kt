package com.hadithly.app.core.theme

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class PlusThemeTest {
    @Test fun eachSceneHasDistinctReadableAccent() {
        val dark = Color(0xFF191919).luminance()
        val light = Color(0xFFF0F1F4).luminance()
        val scenes = WadiScene.entries
        assertEquals(scenes.size, scenes.map { plusThemeAccent(it, true) }.toSet().size)
        assertEquals(scenes.size, scenes.map { plusThemeAccent(it, false) }.toSet().size)
        for (scene in scenes) {
            val darkContrast = (plusThemeAccent(scene, true).luminance() + .05f) / (dark + .05f)
            val lightContrast = (light + .05f) / (plusThemeAccent(scene, false).luminance() + .05f)
            assertTrue("${scene.name} dark contrast $darkContrast", darkContrast >= 4.5f)
            assertTrue("${scene.name} light contrast $lightContrast", lightContrast >= 4.5f)
        }
    }
}
