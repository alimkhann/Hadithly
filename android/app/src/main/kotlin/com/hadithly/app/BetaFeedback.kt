package com.hadithly.app

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
import androidx.core.view.drawToBitmap
import androidx.lifecycle.compose.LifecycleResumeEffect
import com.hadithly.app.features.settings.SettingsLinks
import java.io.File
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

internal class ShakeDetector {
    private var lastPeak = -1L
    private var peaks = 0
    private var resting = true

    fun shake(timeMs: Long, accelerationSquared: Float): Boolean {
        if (accelerationSquared < 225f) resting = true
        if (!resting || accelerationSquared < 625f) return false
        resting = false
        if (lastPeak >= 0 && timeMs - lastPeak < 80) return false
        if (timeMs - lastPeak > 450) peaks = 0
        lastPeak = timeMs
        if (++peaks < 3) return false
        peaks = 0
        return true
    }
}

private class FeedbackControls(context: Context, val open: () -> Unit) {
    private val prefs = context.getSharedPreferences("feedback", Context.MODE_PRIVATE)
    var enabled by mutableStateOf(prefs.getBoolean("shake", true))
        private set

    @Composable
    fun Toggle() {
        ListItem(
            headlineContent = { Text(stringResource(R.string.beta_shake)) },
            trailingContent = {
                Switch(enabled, onCheckedChange = {
                    enabled = it
                    prefs.edit().putBoolean("shake", it).apply()
                })
            },
            modifier = Modifier.clip(MaterialTheme.shapes.extraLarge),
            colors = ListItemDefaults.colors(containerColor = MaterialTheme.colorScheme.surfaceContainerHigh),
        )
    }
}

private val LocalFeedback = staticCompositionLocalOf<FeedbackControls?> { null }

@Composable
internal fun BetaFeedbackSettings() {
    val controls = LocalFeedback.current ?: return
    controls.Toggle()
    TextButton(onClick = controls.open) { Text(stringResource(R.string.beta_send)) }
}

@Composable
internal fun BetaFeedbackHost(active: Boolean, content: @Composable () -> Unit) {
    if (!BuildConfig.BETA_FEEDBACK) {
        content()
        return
    }
    val view = LocalView.current
    val context = LocalContext.current
    LaunchedEffect(context) {
        withContext(Dispatchers.IO) {
            val expires = System.currentTimeMillis() - attachmentLifetime
            File(context.cacheDir, "feedback").listFiles()?.filter { it.lastModified() < expires }?.forEach { it.delete() }
        }
    }
    var showing by remember { mutableStateOf(false) }
    var screenshot by remember { mutableStateOf<Bitmap?>(null) }
    val controls = remember(view) {
        FeedbackControls(context) {
            if (!showing && view.hasWindowFocus()) {
                screenshot = runCatching { view.drawToBitmap() }.getOrNull()
                showing = true
            }
        }
    }
    CompositionLocalProvider(LocalFeedback provides controls, content = content)
    if (active && controls.enabled && !showing) {
        LifecycleResumeEffect(view) {
            val sensors = context.getSystemService(SensorManager::class.java)
            val detector = ShakeDetector()
            val listener = object : SensorEventListener {
                override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
                override fun onSensorChanged(event: SensorEvent) {
                    val (x, y, z) = event.values
                    if (detector.shake(event.timestamp / 1_000_000, x*x + y*y + z*z)) controls.open()
                }
            }
            sensors.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)?.let {
                sensors.registerListener(listener, it, SensorManager.SENSOR_DELAY_GAME)
            }
            onPauseOrDispose { sensors.unregisterListener(listener) }
        }
    }
    if (showing) {
        FeedbackSheet(controls, screenshot, remove = { screenshot = null }, close = {
            showing = false
            screenshot = null
        })
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun FeedbackSheet(controls: FeedbackControls, screenshot: Bitmap?, remove: () -> Unit, close: () -> Unit) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var text by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var failed by remember { mutableStateOf(false) }
    ModalBottomSheet(onDismissRequest = close, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)) {
        Column(
            Modifier.verticalScroll(rememberScrollState()).padding(20.dp).imePadding(),
            verticalArrangement = Arrangement.spacedBy(16.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                Text(stringResource(R.string.beta_send), Modifier.padding(horizontal = 48.dp), style = MaterialTheme.typography.titleLarge)
                FilledTonalIconButton(close, Modifier.align(Alignment.CenterEnd)) {
                    Icon(Icons.Default.Close, stringResource(android.R.string.cancel))
                }
            }
            Surface(shape = MaterialTheme.shapes.extraLarge, color = MaterialTheme.colorScheme.surfaceContainerHigh) {
                Column(Modifier.fillMaxWidth().padding(12.dp)) {
                    if (screenshot != null) {
                        Box {
                            Image(screenshot.asImageBitmap(), null, Modifier.size(112.dp).clip(MaterialTheme.shapes.large),
                                alignment = Alignment.TopCenter, contentScale = ContentScale.Crop)
                            FilledTonalIconButton(remove, Modifier.align(Alignment.TopEnd), enabled = !busy) {
                                Icon(Icons.Default.Close, stringResource(R.string.beta_remove))
                            }
                        }
                    }
                    TextField(text, { text = it.take(1000) }, Modifier.fillMaxWidth(), enabled = !busy,
                        placeholder = { Text(stringResource(R.string.beta_description)) }, minLines = 3, maxLines = 7)
                }
            }
            controls.Toggle()
            Button(onClick = {
                busy = true
                scope.launch {
                    failed = !shareDraft(context, text.trim(), screenshot)
                    busy = false
                }
            }, enabled = text.isNotBlank() && !busy, modifier = Modifier.fillMaxWidth().heightIn(min = 52.dp)) {
                Text(stringResource(R.string.beta_share_draft))
            }
            if (failed) Text(stringResource(R.string.beta_failed), color = MaterialTheme.colorScheme.error)
            Text(stringResource(R.string.beta_privacy), style = MaterialTheme.typography.bodySmall)
            Text(SettingsLinks.SUPPORT_EMAIL, style = MaterialTheme.typography.bodyMedium)
        }
    }
}

private const val attachmentLifetime = 10 * 60 * 1000L

private suspend fun shareDraft(context: Context, text: String, screenshot: Bitmap?): Boolean {
    val intent = Intent(Intent.ACTION_SEND).apply {
        type = "text/plain"
        putExtra(Intent.EXTRA_EMAIL, arrayOf(SettingsLinks.SUPPORT_EMAIL))
        putExtra(Intent.EXTRA_SUBJECT, "Hadithly beta feedback")
        putExtra(Intent.EXTRA_TEXT, "$text\n\nHadithly ${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})")
    }
    return try {
        if (screenshot != null) {
            val file = withContext(Dispatchers.IO) {
                val directory = File(context.cacheDir, "feedback").apply { mkdirs() }
                val image = File.createTempFile("report", ".png", directory)
                android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({ image.delete() }, attachmentLifetime)
                image.outputStream().use {
                    if (!screenshot.compress(Bitmap.CompressFormat.PNG, 100, it)) throw java.io.IOException()
                }
                image
            }
            val uri = FileProvider.getUriForFile(context, "${context.packageName}.feedback", file)
            intent.type = "image/png"
            intent.putExtra(Intent.EXTRA_STREAM, uri)
            intent.addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        context.startActivity(Intent.createChooser(intent, null))
        true
    } catch (_: java.io.IOException) {
        false
    } catch (_: android.content.ActivityNotFoundException) {
        false
    }
}
