package com.hadithly.app.core.theme

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance

/** Calendar milestone ink is independent of the reading goal's completion state. */
internal object CalendarMilestoneColors {
    private val onDark = Color(0xFFE9C58B)
    private val onLight = Color(0xFF8C5D24)

    fun accent(surface: Color): Color = if (surface.luminance() < .5f) onDark else onLight
}

/** Shared handset illustration materials for Appearance and notification previews. */
internal object HandsetPreviewColors {
    val frameGradient = listOf(
        Color(0xFF85898E),
        Color(0xFF3B3E43),
        Color(0xFF74787C),
        Color(0xFF36383B)
    )
    val sideButton = Color(0xFF777B80)
    val batteryInk = Color(0xFF222222)
    val notificationSurface = Color(0xFF222328)
    val launcherFallback = Color(0xFF9D270D)
}

internal object PaywallMaterialColors {
    val panel = Color(0xFF191919)
    val mutedInk = Color(0xFFB5B5B5)
    val allowanceEmpty = Color(0xFF424242)
    val allowanceFilled = Color(0xFFE0E0E0)
    val unselectedPlanGradient = listOf(Color(0xFF2A2A2A), panel, Color(0xFF141414))
    val unselectedPlanBorder = Color(0xFF313131)
    val unselectedRadioBorder = Color(0xFF676767)

    fun accent(scene: WadiScene): Color = when (scene) {
        WadiScene.WADI_RUM -> Color(0xFF9C5036)
        WadiScene.ERG_CHEBBI -> Color(0xFF7D5729)
        WadiScene.AL_AHSA -> Color(0xFF306343)
        WadiScene.PETRA -> Color(0xFF964754)
        WadiScene.SINAI -> Color(0xFF575E75)
        WadiScene.MUSANDAM -> Color(0xFF1F6166)
    }
}

/** Premium metal artwork. The banner and plate retain their distinct light recipes. */
internal object PlusMaterialColors {
    val plateRibbonDefault = Color(0xFF94361F)
    val bannerInk = Color(0xFF2C1909)
    val bannerMetalGradient = listOf(
        Color(0xFFF9E1A1),
        Color(0xFFE5B44D),
        Color(0xFFB9822C),
        Color(0xFFF4D37B)
    )
    val bannerRimShadow = Color(0xFF855719)
    val bannerGroundReflection = Color(0xFF8F531B)
    val bannerChevron = Color(0xFFFFE7B0)
}

internal data class WidgetScenicMaterial(val top: Color, val bottom: Color, val accent: Color)

internal object ReadingWidgetMaterialColors {
    val lightBackground = Color(0xFFF1F0ED)
    val lightForeground = Color(0xFF181818)
    val lightSecondary = Color(0xFF686866)
    val goldOnDark = Color(0xFFEBBA6B)
    val goldOnLight = Color(0xFF915C1F)
    val tealOnDark = Color(0xFF6EC0B5)
    val tealOnLight = Color(0xFF246B66)
    val scenicForeground = Color(0xFFFFF7EA)
    val scenicSecondary = Color(0xFFE0D1C4)

    val wadiRum = WidgetScenicMaterial(Color(0xFF221510), Color(0xFF6D2C1D), Color(0xFFF6AA86))
    val ergChebbi = WidgetScenicMaterial(Color(0xFF21170D), Color(0xFF64451E), Color(0xFFF2CC81))
    val alAhsa = WidgetScenicMaterial(Color(0xFF121D16), Color(0xFF28583C), Color(0xFF93D4A0))
    val petra = WidgetScenicMaterial(Color(0xFF22141C), Color(0xFF643044), Color(0xFFF4A9BF))
    val sinai = WidgetScenicMaterial(Color(0xFF131B29), Color(0xFF343F60), Color(0xFFB4C7F0))
    val musandam = WidgetScenicMaterial(Color(0xFF102124), Color(0xFF22575D), Color(0xFF8FDEE1))
}
