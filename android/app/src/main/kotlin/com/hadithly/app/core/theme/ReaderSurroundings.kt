package com.hadithly.app.core.theme

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner

data class ReaderSurroundings(val dark: Boolean? = null, val available: Boolean = false, val managed: Boolean = false)

val LocalReaderSurroundings = staticCompositionLocalOf { ReaderSurroundings() }

internal fun surroundingsDark(lux: Float, previous: Boolean?): Boolean = when {
    !lux.isFinite() || lux < 0f -> previous ?: false
    previous == true -> lux < 45f
    previous == false -> lux <= 15f
    else -> lux < 30f
}

@Composable
fun rememberReaderSurroundings(enabled: Boolean): ReaderSurroundings {
    val context = LocalContext.current
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val manager = remember(context) { context.getSystemService(Context.SENSOR_SERVICE) as SensorManager }
    val sensor = remember(manager) { manager.getDefaultSensor(Sensor.TYPE_LIGHT) }
    var state by remember { mutableStateOf(ReaderSurroundings(available = sensor != null, managed = true)) }

    DisposableEffect(enabled, lifecycle, manager, sensor) {
        var registered = false
        state = ReaderSurroundings(available = sensor != null, managed = true)
        val listener = object : SensorEventListener {
            override fun onSensorChanged(event: SensorEvent) {
                val value = event.values.firstOrNull() ?: return
                if (value.isFinite() && value >= 0f) {
                    state = ReaderSurroundings(surroundingsDark(value, state.dark), available = true, managed = true)
                }
            }
            override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
        }
        fun updateRegistration() {
            val shouldRegister = enabled && sensor != null && lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)
            if (shouldRegister && !registered) {
                registered = manager.registerListener(listener, sensor, SensorManager.SENSOR_DELAY_NORMAL)
                if (!registered) state = ReaderSurroundings(managed = true)
            } else if (!shouldRegister && registered) {
                manager.unregisterListener(listener)
                registered = false
                state = ReaderSurroundings(available = sensor != null, managed = true)
            }
        }
        val observer = LifecycleEventObserver { _, _ -> updateRegistration() }
        lifecycle.addObserver(observer)
        updateRegistration()
        onDispose {
            lifecycle.removeObserver(observer)
            if (registered) manager.unregisterListener(listener)
        }
    }
    return state
}
