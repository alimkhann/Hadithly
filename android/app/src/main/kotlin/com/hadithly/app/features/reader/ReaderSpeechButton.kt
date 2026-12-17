package com.hadithly.app.features.reader

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.VolumeUp
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.features.reader.ReaderSpeaker.State
import kotlinx.coroutines.delay

@Composable
internal fun ReaderSpeechButton(
    reference: String,
    tracks: List<SpeechTrack>,
    page: Int?,
    language: String
) {
    var open by remember(tracks, page, language) { mutableStateOf(false) }
    IconButton(onClick = {
        open = true
    }, enabled = page != null, modifier = Modifier.testTag("reader.speech")) {
        Icon(Icons.Filled.VolumeUp, nativeText("Read aloud"))
    }
    if (!open) return
    val session by com.clerk.api.Clerk.sessionFlow.collectAsStateWithLifecycle()
    val account = session?.id to session?.user?.id
    val initial = remember { account }
    if (initial != account) {
        LaunchedEffect(account) { open = false }
        return
    }
    key(tracks, page, language) {
        SpeechDialog(reference, tracks) { open = false }
    }
}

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
    AlertDialog(
        onDismissRequest = dismiss,
        title = { Text(reference) },
        text = {
            Column(Modifier.verticalScroll(rememberScrollState())) {
                Text(nativeText("Synthetic speech. Pronunciation may be inaccurate."))
                SpeechChoice(track.locale + " · " + track.label, !active, tracks, {
                    it.locale +
                        " · " +
                        it.label
                }) {
                    track = it
                }
                if (voices.isNotEmpty()) {
                    SpeechChoice(voice?.name ?: nativeText("Choose a voice"), !active, voices, {
                        it.name
                    }) {
                        voiceName = it.name
                    }
                    SpeechChoice(
                        nativeText(
                            "Speed"
                        ) + " · $speed×",
                        !active,
                        listOf(0.75f, 1f, 1.25f, 1.5f),
                        {
                            "$it×"
                        }
                    ) {
                        speed = it
                    }
                }
                val status = when {
                    speaker.state == State.Loading -> nativeText("Loading…")
                    speaker.state == State.Failed -> nativeText(
                        "Playback unavailable. Check the voice and audio output."
                    )
                    voices.isEmpty() -> nativeText(
                        "No installed offline voice. Check text-to-speech settings."
                    )
                    speaker.state == State.Preparing -> nativeText("Preparing speech…")
                    else -> null
                }
                if (status !=
                    null
                ) {
                    Text(status, Modifier.semantics { liveRegion = LiveRegionMode.Polite })
                }
                if (active) {
                    if (speaker.state != State.Preparing) {
                        TextButton(onClick = speaker::toggle) {
                            Text(
                                if (speaker.state ==
                                    State.Paused
                                ) {
                                    nativeText("Resume")
                                } else {
                                    nativeText("Pause")
                                }
                            )
                        }
                    }
                    TextButton(onClick = { speaker.stop() }) { Text(nativeText("Stop")) }
                } else {
                    TextButton(
                        onClick = {
                            voice?.let { speaker.play(track, it, speed) }
                        },
                        enabled =
                        voice != null
                    ) {
                        Text(nativeText("Play"))
                    }
                }
            }
        },
        confirmButton = { TextButton(onClick = dismiss) { Text(nativeText("Done")) } }
    )
}

@Composable
private fun <T> SpeechChoice(
    label: String,
    enabled: Boolean,
    options: List<T>,
    title: (T) -> String,
    select: (T) -> Unit
) {
    var expanded by remember { mutableStateOf(false) }
    Column {
        TextButton(onClick = {
            expanded = true
        }, enabled = enabled, modifier = Modifier.fillMaxWidth()) {
            Text(label)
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
