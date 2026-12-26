package com.hadithly.app.core.theme

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp

/** Bright enough for a small glyph over dark scenery, darker against light UI. */
internal fun plusThemeAccent(scene: WadiScene, dark: Boolean): Color {
    val base = when (scene) {
        WadiScene.WADI_RUM -> Color(0xFFB65B3D)
        WadiScene.ERG_CHEBBI -> Color(0xFF946536)
        WadiScene.AL_AHSA -> Color(0xFF3D8153)
        WadiScene.PETRA -> Color(0xFFB3556A)
        WadiScene.SINAI -> Color(0xFF68789F)
        WadiScene.MUSANDAM -> Color(0xFF277D85)
    }
    return if (dark) lerp(base, Color.White, .47f) else lerp(base, Color.Black, .16f)
}
