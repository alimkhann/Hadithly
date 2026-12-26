package com.hadithly.app.core.theme

import android.app.ActivityManager
import android.app.UiModeManager
import android.os.Build
import android.os.PowerManager
import android.view.accessibility.AccessibilityManager
import androidx.annotation.RequiresApi
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.BlurEffect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.RenderEffect
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.dp

internal class ReaderSheetBackdrop(val frost: RenderEffect) {
    private var presentations by mutableIntStateOf(0)

    val effect: RenderEffect? get() = frost.takeIf { presentations > 0 }

    fun present() {
        presentations++
    }

    fun dismiss() {
        presentations--
    }
}

internal val LocalReaderSheetBackdrop = staticCompositionLocalOf<ReaderSheetBackdrop?> { null }

@Composable
internal fun rememberReaderSheetBackdrop(): ReaderSheetBackdrop? {
    if (Build.VERSION.SDK_INT < 31) return null
    val view = LocalView.current
    val lowRam = remember(view) {
        view.context.getSystemService(ActivityManager::class.java)?.isLowRamDevice == true
    }
    val lowPower = view.context.getSystemService(PowerManager::class.java)?.isPowerSaveMode == true
    if (lowRam || lowPower || !view.isHardwareAccelerated) return null
    if (Build.VERSION.SDK_INT >= 34 && increasedContrast()) return null
    if (Build.VERSION.SDK_INT >= 36 && highContrastText()) return null
    val radius = with(LocalDensity.current) { 16.dp.toPx() }
    return remember(radius) { ReaderSheetBackdrop(BlurEffect(radius, radius, TileMode.Clamp)) }
}

@RequiresApi(34)
@Composable
private fun increasedContrast(): Boolean {
    val context = LocalContext.current
    val manager = context.getSystemService(UiModeManager::class.java) ?: return true
    var contrast by remember(manager) { mutableStateOf(manager.contrast > 0f) }
    DisposableEffect(manager, context) {
        val listener = UiModeManager.ContrastChangeListener { contrast = it > 0f }
        manager.addContrastChangeListener(context.mainExecutor, listener)
        onDispose { manager.removeContrastChangeListener(listener) }
    }
    return contrast
}

@RequiresApi(36)
@Composable
private fun highContrastText(): Boolean {
    val context = LocalContext.current
    val manager = context.getSystemService(AccessibilityManager::class.java) ?: return true
    var enabled by remember(manager) { mutableStateOf(manager.isHighContrastTextEnabled) }
    DisposableEffect(manager, context) {
        val listener = AccessibilityManager.HighContrastTextStateChangeListener { enabled = it }
        manager.addHighContrastTextStateChangeListener(context.mainExecutor, listener)
        onDispose { manager.removeHighContrastTextStateChangeListener(listener) }
    }
    return enabled
}

/** Shared quiet glass for Reader and the app's floating sheets. The actual
 * underlying window supplies refraction/blur; this tint is deliberately restrained.
 * Contrast is checked even against a black or white backdrop, including secondary text. */
internal fun HadithlyColors.sheetGlassSurface(
    scenery: Scenery? = null, blurred: Boolean, highContrast: Boolean = false
): Color {
    if (highContrast) return background
    val dark = background.luminance() < .5f
    val neutral = lerp(background, surface, .42f)
    val pigment = scenery?.takeIf { it.visible }?.let {
        val amount = (if (dark) .105f else .045f) * (1f - .55f * it.dim.coerceIn(0f, 1f))
        lerp(neutral, plusThemeAccent(it.scene, dark), amount)
    } ?: neutral
    fun contrast(ink: Color, panel: Color): Float {
        val l1 = ink.luminance()
        val l2 = panel.luminance()
        return (maxOf(l1, l2) + .05f) / (minOf(l1, l2) + .05f)
    }
    fun legible(panel: Color): Boolean =
        contrast(textPrimary, panel) >= 4.5f && contrast(textSecondary, panel) >= 4.5f
    val base = pigment.takeIf(::legible) ?: neutral.takeIf(::legible) ?: background
    if (!blurred) return base
    // Do not force a fixed dark overlay across all palettes. Use the lightest
    // safe density, preserving readability when the underlying scenery moves.
    for (percent in 80..100 step 2) {
        val candidate = base.copy(alpha = percent / 100f)
        if (listOf(Color.Black, Color.White).all { legible(candidate.compositeOver(it)) }) return candidate
    }
    return background
}

internal fun HadithlyColors.readerSheetSurface(blurred: Boolean): Color =
    sheetGlassSurface(blurred = blurred)

@Composable
internal fun rememberReaderSheetSurface(): Color {
    val backdrop = LocalReaderSheetBackdrop.current
    if (backdrop != null) {
        DisposableEffect(backdrop) {
            backdrop.present()
            onDispose { backdrop.dismiss() }
        }
    }
    return LocalHadithlyColors.current.sheetGlassSurface(
        scenery = LocalScenery.current, blurred = backdrop != null,
        highContrast = rememberStrongGlassContrast()
    )
}
