package com.hadithly.app.features.reader

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.GraphicEq
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowRight
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Stop
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.hadithly.app.R
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.theme.ChromeOpacity
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.Spacing
import com.hadithly.app.core.theme.wadiGlass
import com.hadithly.app.features.reader.ReaderSpeaker.State
import kotlinx.coroutines.delay

@Composable
internal fun ReaderSpeechSheet(reference: String, tracks: List<SpeechTrack>, dismiss: () -> Unit) {
    val session by com.clerk.api.Clerk.sessionFlow.collectAsStateWithLifecycle()
    val account = Triple(session?.id, session?.user?.id, session?.status)
    val initial = remember { account }
    if (initial != account) {
        LaunchedEffect(account) { dismiss() }
        return
    }
    SpeechDialog(reference, tracks, dismiss)
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun SpeechDialog(reference: String, tracks: List<SpeechTrack>, dismiss: () -> Unit) {
    val context = LocalContext.current.applicationContext
    val speaker = remember { ReaderSpeaker(context) }
    DisposableEffect(speaker) {
        speaker.open()
        onDispose { speaker.close() }
    }
    LifecycleEventEffect(Lifecycle.Event.ON_PAUSE) {
        speaker.stop()
        dismiss()
    }
    var track by remember { mutableStateOf(tracks.first()) }
    var expanded by remember { mutableStateOf(false) }
    var speed by remember { mutableStateOf(1f) }
    var voiceName by remember(track) { mutableStateOf("") }
    val voices = speaker.voices.filter { track.matches(it.locale.toLanguageTag()) }
    val voice = voices.singleOrNull { it.name == voiceName }
    val active = speaker.state in setOf(State.Playing, State.Paused, State.Preparing)
    LaunchedEffect(track) {
        if (track.expires.isFinite()) {
            delay(track.expires.toLong() - System.currentTimeMillis())
            speaker.stop()
            dismiss()
        }
    }
    val compact = active && !expanded
    val colors = LocalHadithlyColors.current
    ModalBottomSheet(
        onDismissRequest = dismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = Color.Transparent,
        dragHandle = null,
        scrimColor = if (compact) {
            Color.Transparent
        } else {
            MaterialTheme.colorScheme.scrim.copy(
                alpha = 0.32f
            )
        },
        contentColor = colors.textPrimary
    ) {
        val shape = if (compact) ChromeShapes.pill else ChromeShapes.panel
        Column(
            Modifier.padding(Spacing.md).fillMaxWidth()
                .background(colors.background.copy(alpha = ChromeOpacity.GLASS_CONTROL), shape)
                .wadiGlass(shape, strength = 1.28f)
                .verticalScroll(rememberScrollState())
                .padding(
                    horizontal = Spacing.lg,
                    vertical = if (compact) Spacing.xs else Spacing.md
                ),
            verticalArrangement = Arrangement.spacedBy(Spacing.md)
        ) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                if (active) {
                    val action = if (expanded) {
                        nativeText("Hide reader controls")
                    } else {
                        nativeText("Show reader controls")
                    }
                    TextButton(
                        onClick = { expanded = !expanded },
                        modifier = Modifier.weight(1f).testTag("reader.speech.expand")
                            .semantics { onClick(label = action, action = null) }
                    ) {
                        Text(reference, Modifier.weight(1f), color = colors.textPrimary)
                        val arrow = if (expanded) {
                            Icons.Filled.KeyboardArrowDown
                        } else {
                            Icons.Filled.KeyboardArrowUp
                        }
                        Icon(arrow, contentDescription = null, tint = colors.textPrimary)
                    }
                } else {
                    Text(reference, Modifier.weight(1f), style = ChromeType.title)
                }
                if (compact) {
                    Transport(speaker)
                } else {
                    IconButton(
                        onClick = dismiss,
                        modifier = Modifier.wadiGlass(ChromeShapes.pill)
                    ) {
                        Icon(Icons.Filled.Close, nativeText("Done"))
                    }
                }
            }
            if (!compact) {
                var progress by remember { mutableStateOf(0f) }
                LaunchedEffect(speaker.state) {
                    progress = speaker.progress()
                    while (speaker.state == State.Playing) {
                        delay(250)
                        progress = speaker.progress()
                    }
                }
                LinearProgressIndicator(
                    progress = { progress },
                    color = colors.textPrimary,
                    trackColor = colors.divider,
                    modifier = Modifier.fillMaxWidth()
                )
                Row(
                    Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(
                        Spacing.xl,
                        Alignment.CenterHorizontally
                    )
                ) {
                    if (active) {
                        Transport(speaker)
                    } else {
                        IconButton(
                            onClick = {
                                expanded = false
                                voice?.let { speaker.play(track, it, speed) }
                            },
                            enabled = voice != null,
                            modifier = Modifier.size(56.dp).wadiGlass(ChromeShapes.pill)
                        ) {
                            Icon(
                                Icons.Filled.PlayArrow,
                                stringResource(R.string.speech_play),
                                Modifier.size(32.dp)
                            )
                        }
                    }
                }
                if (voices.isNotEmpty()) {
                    SpeechChoice(
                        voice?.name ?: stringResource(R.string.speech_choose),
                        !active,
                        voices,
                        { it.name },
                        voiceRow = true
                    ) { voiceName = it.name }
                }
                Row(
                    Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(Spacing.sm)
                ) {
                    SpeechChoice(
                        track.locale + " · " + track.label,
                        !active,
                        tracks,
                        { it.locale + " · " + it.label },
                        modifier = Modifier.weight(1f)
                    ) { track = it }
                    SpeechChoice(
                        stringResource(R.string.speech_speed) + " · $speed×",
                        !active,
                        listOf(0.75f, 1f, 1.25f, 1.5f),
                        {
                            "$it×"
                        },
                        modifier = Modifier.weight(1f)
                    ) { speed = it }
                }
                val status = when {
                    speaker.state == State.Loading -> nativeText("Loading…")
                    speaker.state == State.Failed -> stringResource(R.string.speech_failed)
                    voices.isEmpty() -> stringResource(R.string.speech_missing)
                    else -> null
                }
                if (status != null) {
                    Text(status, Modifier.semantics { liveRegion = LiveRegionMode.Polite })
                }
                Text(
                    stringResource(R.string.speech_disclaimer),
                    modifier = Modifier.fillMaxWidth(),
                    color = colors.textSecondary,
                    style = ChromeType.caption,
                    textAlign = TextAlign.Center
                )
            }
        }
    }
}

@Composable
private fun Transport(speaker: ReaderSpeaker) {
    if (speaker.state == State.Preparing) {
        Text(stringResource(R.string.speech_preparing))
    } else {
        IconButton(onClick = speaker::toggle) {
            val paused = speaker.state == State.Paused
            val icon = if (paused) Icons.Filled.PlayArrow else Icons.Filled.Pause
            Icon(
                icon,
                if (paused) nativeText("Resume") else nativeText("Pause"),
                Modifier.size(28.dp)
            )
        }
    }
    IconButton(onClick = { speaker.stop() }) {
        Icon(Icons.Filled.Stop, stringResource(R.string.speech_stop), Modifier.size(28.dp))
    }
}

@Composable
private fun <T> SpeechChoice(
    label: String,
    enabled: Boolean,
    options: List<T>,
    title: (T) -> String,
    modifier: Modifier = Modifier,
    voiceRow: Boolean = false,
    select: (T) -> Unit
) {
    var expanded by remember { mutableStateOf(false) }
    Column(modifier) {
        TextButton(onClick = {
            expanded = true
        }, enabled = enabled, modifier = Modifier.fillMaxWidth().wadiGlass(ChromeShapes.control)) {
            val tint = LocalHadithlyColors.current.textPrimary
            if (voiceRow) Icon(Icons.Filled.GraphicEq, null, tint = tint)
            Text(label, Modifier.padding(horizontal = Spacing.sm), color = tint)
            if (voiceRow) {
                Spacer(Modifier.weight(1f))
                if (enabled) Icon(Icons.Filled.KeyboardArrowRight, null, tint = tint)
            }
        }
        DropdownMenu(expanded = expanded, onDismissRequest = { expanded = false }) {
            options.forEach { item ->
                DropdownMenuItem(text = { Text(title(item)) }, onClick = {
                    expanded = false
                    select(item)
                })
            }
        }
    }
}
