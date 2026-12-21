package com.hadithly.app

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.speech.RecognizerIntent
import android.view.PixelCopy
import androidx.activity.compose.LocalActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.MicNone
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalIconButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import androidx.core.content.FileProvider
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
            supportingContent = { Text(stringResource(R.string.beta_hint)) },
            trailingContent = {
                val ink = MaterialTheme.colorScheme.onSurface
                Switch(
                    checked = enabled,
                    onCheckedChange = null,
                    colors = SwitchDefaults.colors(
                        uncheckedThumbColor = ink,
                        uncheckedTrackColor = ink.copy(alpha = 0.15f),
                        uncheckedBorderColor = ink.copy(alpha = 0.65f)
                    )
                )
            },
            modifier = Modifier.clip(MaterialTheme.shapes.extraLarge)
                .toggleable(value = enabled, role = Role.Switch) {
                    enabled = it
                    prefs.edit().putBoolean("shake", it).apply()
                },
            colors = ListItemDefaults.colors(
                containerColor = MaterialTheme.colorScheme.surfaceContainerHigh
            )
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
            val expires = System.currentTimeMillis() - ATTACHMENT_LIFETIME
            File(context.cacheDir, "feedback").listFiles()?.filter {
                it.lastModified() < expires
            }?.forEach { it.delete() }
        }
    }
    var showing by remember { mutableStateOf(false) }
    var screenshot by remember { mutableStateOf<Bitmap?>(null) }
    val window = LocalActivity.current?.window
    var capturing by remember { mutableStateOf(false) }
    val controls = remember(view, window) {
        FeedbackControls(context) {
            if (!showing && !capturing && view.hasWindowFocus()) {
                if (window == null || view.width == 0 || view.height == 0) {
                    showing = true
                } else {
                    capturing = true
                    val image = Bitmap.createBitmap(
                        view.width,
                        view.height,
                        Bitmap.Config.ARGB_8888
                    )
                    try {
                        PixelCopy.request(window, image, { status ->
                            capturing = false
                            if (view.hasWindowFocus()) {
                                screenshot = image.takeIf { status == PixelCopy.SUCCESS }
                                showing = true
                            }
                        }, view.handler)
                    } catch (_: IllegalArgumentException) {
                        capturing = false
                        showing = true
                    }
                }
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
                    if (detector.shake(
                            event.timestamp / 1_000_000,
                            x * x + y * y + z * z
                        )
                    ) {
                        controls.open()
                    }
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
private fun FeedbackSheet(
    controls: FeedbackControls,
    screenshot: Bitmap?,
    remove: () -> Unit,
    close: () -> Unit
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var text by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var voiceUnavailable by remember { mutableStateOf(false) }
    val dictate =
        rememberLauncherForActivityResult(
            ActivityResultContracts.StartActivityForResult()
        ) { result ->
            if (result.resultCode == android.app.Activity.RESULT_OK) {
                val words = result.data?.getStringArrayListExtra(
                    RecognizerIntent.EXTRA_RESULTS
                )?.firstOrNull()
                if (!words.isNullOrBlank()) {
                    text = appendDictation(text, words)
                } else {
                    voiceUnavailable = true
                }
            }
        }
    var confirmVoice by remember { mutableStateOf(false) }
    if (confirmVoice) {
        AlertDialog(
            onDismissRequest = { confirmVoice = false },
            title = { Text(stringResource(R.string.beta_dictate)) },
            text = { Text(stringResource(R.string.beta_voice_privacy)) },
            dismissButton = {
                TextButton(onClick = { confirmVoice = false }) {
                    Text(stringResource(android.R.string.cancel))
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    confirmVoice = false
                    voiceUnavailable = false
                    val speech = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
                        putExtra(
                            RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                            RecognizerIntent.LANGUAGE_MODEL_FREE_FORM
                        )
                        putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
                    }
                    try {
                        dictate.launch(speech)
                    } catch (_: android.content.ActivityNotFoundException) {
                        voiceUnavailable = true
                    } catch (_: SecurityException) {
                        voiceUnavailable = true
                    }
                }) { Text(stringResource(R.string.beta_dictate)) }
            }
        )
    }
    var failed by remember { mutableStateOf(false) }
    ModalBottomSheet(
        onDismissRequest = close,
        dragHandle = null,
        containerColor = MaterialTheme.colorScheme.surface,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    ) {
        Column(
            Modifier.verticalScroll(
                rememberScrollState()
            ).padding(horizontal = 24.dp, vertical = 12.dp).imePadding(),
            verticalArrangement = Arrangement.spacedBy(20.dp),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                Text(
                    stringResource(R.string.beta_send),
                    Modifier.padding(horizontal = 48.dp),
                    style = MaterialTheme.typography.titleMedium
                )
                FilledTonalIconButton(close, Modifier.align(Alignment.CenterEnd)) {
                    Icon(Icons.Default.Close, stringResource(android.R.string.cancel))
                }
            }
            Surface(
                shape = RoundedCornerShape(28.dp),
                color = MaterialTheme.colorScheme.surfaceContainerHigh
            ) {
                Column(
                    Modifier.fillMaxWidth().padding(14.dp),
                    verticalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    if (screenshot != null) {
                        Box {
                            Image(
                                screenshot.asImageBitmap(),
                                null,
                                Modifier.size(114.dp).clip(MaterialTheme.shapes.large),
                                alignment = Alignment.TopCenter,
                                contentScale = ContentScale.Crop
                            )
                            FilledTonalIconButton(
                                remove,
                                Modifier.align(Alignment.TopEnd),
                                enabled = !busy
                            ) {
                                Icon(Icons.Default.Close, stringResource(R.string.beta_remove))
                            }
                        }
                    }
                    val color = MaterialTheme.colorScheme.onSurface
                    Row(verticalAlignment = Alignment.Bottom) {
                        BasicTextField(
                            value = text,
                            onValueChange = { text = it.take(1000) },
                            modifier = Modifier.weight(1f),
                            enabled = !busy,
                            cursorBrush = SolidColor(color),
                            textStyle = MaterialTheme.typography.bodyLarge.copy(color = color),
                            minLines = 2,
                            maxLines = 7,
                            decorationBox = { field ->
                                Box {
                                    if (text.isEmpty()) {
                                        Text(
                                            stringResource(R.string.beta_description),
                                            color = MaterialTheme.colorScheme.onSurfaceVariant
                                        )
                                    }
                                    field()
                                }
                            }
                        )
                        IconButton(onClick = {
                            confirmVoice = true
                        }, enabled = !busy && text.length < 1000) {
                            Icon(Icons.Default.MicNone, stringResource(R.string.beta_dictate))
                        }
                    }
                    if (voiceUnavailable) {
                        Text(
                            stringResource(R.string.beta_unavailable),
                            style = MaterialTheme.typography.bodySmall
                        )
                    }
                }
            }
            controls.Toggle()
            Button(
                onClick = {
                    busy = true
                    scope.launch {
                        failed = !shareDraft(context, text.trim(), screenshot)
                        busy = false
                    }
                },
                colors = ButtonDefaults.buttonColors(
                    containerColor = MaterialTheme.colorScheme.onSurface,
                    contentColor = MaterialTheme.colorScheme.surface,
                    disabledContainerColor = MaterialTheme.colorScheme.onSurface.copy(
                        alpha = 0.68f
                    ),
                    disabledContentColor = MaterialTheme.colorScheme.surface
                ),
                enabled = text.isNotBlank() && !busy,
                modifier = Modifier.fillMaxWidth().heightIn(
                    min = 48.dp
                )
            ) {
                Text(stringResource(R.string.beta_share_draft))
            }
            if (failed) {
                Text(
                    stringResource(R.string.beta_failed),
                    color = MaterialTheme.colorScheme.error
                )
            }
            val links = LocalUriHandler.current
            Column(horizontalAlignment = Alignment.CenterHorizontally) {
                Text(
                    stringResource(R.string.beta_privacy),
                    textAlign = TextAlign.Center,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant
                )
                Text(
                    stringResource(R.string.beta_support),
                    modifier = Modifier.clickable {
                        links.openUri(SettingsLinks.SUPPORT)
                    }.padding(8.dp),
                    textDecoration = TextDecoration.Underline,
                    style = MaterialTheme.typography.bodySmall
                )
            }
        }
    }
}

internal fun appendDictation(text: String, words: String): String {
    val separator = if (text.isEmpty() || text.last().isWhitespace()) "" else " "
    return (text + separator + words.trim()).take(1000)
}

private const val ATTACHMENT_LIFETIME = 10 * 60 * 1000L

private suspend fun shareDraft(context: Context, text: String, screenshot: Bitmap?): Boolean {
    val intent = Intent(Intent.ACTION_SEND).apply {
        type = "text/plain"
        putExtra(Intent.EXTRA_EMAIL, arrayOf(SettingsLinks.SUPPORT_EMAIL))
        putExtra(Intent.EXTRA_SUBJECT, "Hadithly beta feedback")
        putExtra(
            Intent.EXTRA_TEXT,
            "$text\n\nHadithly ${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})"
        )
    }
    return try {
        if (screenshot != null) {
            val file = withContext(Dispatchers.IO) {
                val directory = File(context.cacheDir, "feedback").apply { mkdirs() }
                val image = File.createTempFile("report", ".png", directory)
                android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({
                    image.delete()
                }, ATTACHMENT_LIFETIME)
                image.outputStream().use {
                    if (!screenshot.compress(
                            Bitmap.CompressFormat.PNG,
                            100,
                            it
                        )
                    ) {
                        throw java.io.IOException()
                    }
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
