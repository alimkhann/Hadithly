package com.hadithly.app.core.theme

import android.app.ActivityManager
import android.app.UiModeManager
import android.os.Build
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
    if (lowRam || !view.isHardwareAccelerated) return null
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

internal fun HadithlyColors.readerSheetSurface(blurred: Boolean): Color =
    if (blurred) background.copy(alpha = .93f) else background

@Composable
internal fun rememberReaderSheetSurface(): Color {
    val backdrop = LocalReaderSheetBackdrop.current
    if (backdrop != null) {
        DisposableEffect(backdrop) {
            backdrop.present()
            onDispose { backdrop.dismiss() }
        }
    }
    return LocalHadithlyColors.current.readerSheetSurface(blurred = backdrop != null)
}
