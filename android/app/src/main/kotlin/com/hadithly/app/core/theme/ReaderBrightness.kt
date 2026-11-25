package com.hadithly.app.core.theme

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.provider.Settings
import android.view.Window
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.window.DialogWindowProvider
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import kotlin.math.abs

internal interface BrightnessWindow {
    fun read(): Float
    fun write(value: Float)
}

private class AndroidBrightnessWindow(private val window: Window) : BrightnessWindow {
    override fun read(): Float = window.attributes.screenBrightness
    override fun write(value: Float) {
        window.attributes = window.attributes.apply { screenBrightness = value }
    }
}

@Stable
internal class ReaderBrightnessSession(
    private val window: BrightnessWindow,
    private val systemBrightness: () -> Float,
) {
    var value by mutableFloatStateOf(initialValue())
        private set
    private var baseline: Float? = null
    private var lastWritten: Float? = null
    private var desired: Float? = null
    private var suspendedBaseline: Float? = null
    private var suspendedSystem: Float? = null
    private var dialog: Dialog? = null

    private data class Dialog(val window: BrightnessWindow, var baseline: Float, var lastWritten: Float? = null)

    private fun initialValue(): Float = (window.read().takeIf { it >= 0f } ?: systemBrightness()).coerceIn(0.05f, 1f)

    fun resume() {
        if (baseline != null) return
        val current = window.read()
        val system = systemBrightness()
        baseline = current
        val target = desired
        if (target != null && same(current, suspendedBaseline) && same(system, suspendedSystem)) {
            apply(target)
        } else {
            desired = null
            value = (current.takeIf { it >= 0f } ?: system).coerceIn(0.05f, 1f)
        }
        suspendedBaseline = null
        suspendedSystem = null
    }

    fun set(newValue: Float) {
        if (baseline == null) return
        val current = window.read()
        if (!same(current, lastWritten ?: baseline)) {
            baseline = current
            lastWritten = null
        }
        val brightness = newValue.coerceIn(0.05f, 1f)
        desired = brightness
        apply(brightness)
    }

    fun attachDialog(window: BrightnessWindow) {
        detachDialog()
        val attached = Dialog(window, window.read())
        dialog = attached
        if (baseline != null) desired?.let { writeDialog(attached, it) }
    }

    fun detachDialog() {
        dialog?.let { attached ->
            if (attached.lastWritten != null && same(attached.window.read(), attached.lastWritten)) {
                attached.window.write(attached.baseline)
            }
        }
        dialog = null
    }

    fun suspend() {
        val original = baseline ?: return
        val current = window.read()
        if (lastWritten != null && same(current, lastWritten)) {
            window.write(original)
            suspendedBaseline = original
        } else {
            desired = null
            suspendedBaseline = current
        }
        suspendedSystem = systemBrightness()
        dialog?.let { attached ->
            if (attached.lastWritten != null && same(attached.window.read(), attached.lastWritten)) {
                attached.window.write(attached.baseline)
            }
            attached.lastWritten = null
        }
        baseline = null
        lastWritten = null
    }

    fun finish() {
        suspend()
        detachDialog()
        desired = null
        suspendedBaseline = null
        suspendedSystem = null
    }

    private fun apply(brightness: Float) {
        value = brightness
        lastWritten = brightness
        window.write(brightness)
        dialog?.let { writeDialog(it, brightness) }
    }

    private fun writeDialog(dialog: Dialog, brightness: Float) {
        val current = dialog.window.read()
        if (!same(current, dialog.lastWritten ?: dialog.baseline)) dialog.baseline = current
        dialog.lastWritten = brightness
        dialog.window.write(brightness)
    }

    private fun same(a: Float, b: Float?): Boolean = b != null && abs(a - b) < 0.005f
}

internal val LocalReaderBrightness = staticCompositionLocalOf<ReaderBrightnessSession?> { null }

@Composable
internal fun rememberReaderBrightness(): ReaderBrightnessSession? {
    val context = LocalContext.current
    val activity = remember(context) {
        generateSequence(context) { (it as? ContextWrapper)?.baseContext }.filterIsInstance<Activity>().firstOrNull()
    }
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val session = remember(activity) {
        activity?.let {
            ReaderBrightnessSession(AndroidBrightnessWindow(it.window)) {
                Settings.System.getInt(it.contentResolver, Settings.System.SCREEN_BRIGHTNESS, 128) / 255f
            }
        }
    }
    DisposableEffect(session, lifecycle) {
        val observer = LifecycleEventObserver { _, _ ->
            if (lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)) session?.resume() else session?.suspend()
        }
        lifecycle.addObserver(observer)
        if (lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)) session?.resume()
        onDispose {
            lifecycle.removeObserver(observer)
            session?.finish()
        }
    }
    return session
}

@Composable
internal fun AttachReaderBrightnessToDialog(session: ReaderBrightnessSession?) {
    val view = LocalView.current
    val window = (view.parent as? DialogWindowProvider)?.window
    DisposableEffect(session, window) {
        if (session != null && window != null) session.attachDialog(AndroidBrightnessWindow(window))
        onDispose { if (window != null) session?.detachDialog() }
    }
}
