package com.hadithly.app.features.reader

import android.speech.tts.Voice
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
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
import androidx.compose.material.icons.filled.SkipNext
import androidx.compose.material.icons.filled.SkipPrevious
import androidx.compose.material.icons.filled.Translate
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
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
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
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.hadithly.app.R
import com.hadithly.app.core.data.ReaderHadith
import com.hadithly.app.core.preferences.ReaderPreferences
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.theme.ChromeOpacity
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.Spacing
import com.hadithly.app.core.theme.wadiGlass
import com.hadithly.app.core.theme.rememberReaderSheetSurface
import com.hadithly.app.features.reader.ReaderSpeaker.State
import kotlinx.coroutines.delay

@Composable
internal fun rememberReaderSpeaker(): ReaderSpeaker {
    val context = LocalContext.current.applicationContext
    val speaker = remember(context) { ReaderSpeaker(context) }
    LifecycleResumeEffect(speaker) {
        speaker.open()
        onPauseOrDispose { speaker.close() }
    }
    return speaker
}

@Composable
internal fun ReaderSpeechDock(
    model: ReaderViewModel,
    state: ReaderViewModel.ReaderState,
    preferences: ReaderPreferences,
    page: ReaderViewModel.PreparedPage?,
    previous: ReaderViewModel.PreparedPage?,
    next: ReaderViewModel.PreparedPage?,
    speaker: ReaderSpeaker
) {
    val rows = page?.window?.rows ?: page?.page?.items.orEmpty()
    val index = rows.indexOfFirst { it.internalId == state.speechPassage }
    val row = rows.getOrNull(index)
    if (row == null) {
        LaunchedEffect(state.speechPassage) { model.selectSpeech(null) }
        return
    }
    val search = state.searchSelection?.takeIf { it.canonicalId == row.canonicalId }
    val sourceTracks = speechTracks(
        row,
        publishedArabicVisible(
            row.provider == "layered",
            state.language,
            preferences.arabicVisible
        ) ||
            search?.locale == "ar",
        preferences.translationVisible || (search != null && search.locale != "ar"),
        translationLocaleForSearch(state.language, search?.locale),
        (state.translations[row.internalId] as? TranslationUiState.Loaded)?.translation,
        state.publishedPassages[row.internalId]
    )
    if (sourceTracks.isEmpty()) {
        LaunchedEffect(row.internalId) { model.selectSpeech(null) }
        return
    }
    val binding = listOf(
        state.selectedVolumeId,
        state.pageIndex,
        state.language,
        state.readingProfile,
        sourceTracks
    )
    val original = remember(row.internalId) { binding }
    if (original != binding) {
        LaunchedEffect(row.internalId) { model.selectSpeech(null) }
        return
    }
    val before =
        rows.getOrNull(index - 1) ?: (previous?.window?.rows ?: previous?.page?.items)?.lastOrNull()
    val after =
        rows.getOrNull(index + 1) ?: (next?.window?.rows ?: next?.page?.items)?.firstOrNull()
    fun move(target: ReaderHadith, neighbor: ReaderViewModel.PreparedPage?) {
        if (target in rows || neighbor != null && model.commitPreparedNeighbor(neighbor)) {
            model.selectSpeech(target.internalId)
        } else {
            model.selectSpeech(null)
        }
    }
    ReaderSpeechSheet(
        row.readingReference,
        sourceTracks,
        speaker = speaker,
        translationUnavailable = preferences.translationVisible && state.language != "ar" &&
            sourceTracks.none { it.locale != "ar" },
        previous = before?.let { { move(it, previous) } },
        next = after?.let { { move(it, next) } },
        highlight = model::highlightSpeech
    ) { model.selectSpeech(null) }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun ReaderSpeechSheet(
    reference: String,
    sourceTracks: List<SpeechTrack>,
    speaker: ReaderSpeaker,
    translationUnavailable: Boolean,
    previous: (() -> Unit)? = null,
    next: (() -> Unit)? = null,
    highlight: (String?) -> Unit = {},
    dismiss: () -> Unit
) {
    val session by com.clerk.api.Clerk.sessionFlow.collectAsStateWithLifecycle()
    val account = Triple(session?.id, session?.user?.id, session?.status)
    val initial = remember { account }
    if (initial != account) {
        LaunchedEffect(account) { dismiss() }
        return
    }
    val voiceTags = remember(speaker.voices) {
        speaker.voices.map { it.locale.toLanguageTag() }.toSet()
    }
    val tracks = sourceTracks.playableWith(voiceTags)
    var expanded by remember(sourceTracks) { mutableStateOf(true) }
    var speed by remember { mutableStateOf(1f) }
    var index by remember(tracks) { mutableStateOf(0) }
    val choices = remember { mutableStateMapOf<String, String>() }
    var advance by remember { mutableStateOf(false) }
    val colors = LocalHadithlyColors.current
    val track = tracks.getOrNull(index)
    val active = speaker.state in setOf(State.Playing, State.Paused, State.Preparing)
    fun matching(item: SpeechTrack) =
        item.matchingVoices(speaker.voices) { it.locale.toLanguageTag() }
    fun selected(item: SpeechTrack) =
        matching(item).singleOrNull { it.name == choices[item.locale] }
    fun close() {
        speaker.stop()
        highlight(null)
        dismiss()
    }
    fun play(position: Int) {
        val item = tracks.getOrNull(position) ?: return
        index = position
        val voice = selected(item)
        if (voice == null) {
            speaker.stop()
            expanded = true
            highlight(null)
            return
        }
        speaker.play(item, voice, speed)
        expanded = speaker.state != State.Preparing
    }
    fun step(action: (() -> Unit)?) {
        advance = speaker.state == State.Playing
        speaker.stop()
        highlight(null)
        expanded = true
        action?.invoke()
    }
    DisposableEffect(speaker, sourceTracks) {
        onDispose { speaker.stop() }
    }
    LifecycleEventEffect(Lifecycle.Event.ON_PAUSE) { close() }
    LaunchedEffect(tracks, speaker.voices) {
        for (item in tracks) {
            matching(item).firstOrNull()?.let { choices.putIfAbsent(item.locale, it.name) }
        }
        if (advance && tracks.isNotEmpty() && tracks.all { selected(it) != null }) {
            play(0)
        }
        advance = false
    }
    LaunchedEffect(sourceTracks) {
        val expiry = sourceTracks.minOfOrNull { it.expires } ?: return@LaunchedEffect
        if (expiry.isFinite()) {
            delay(expiry.toLong() - System.currentTimeMillis())
            close()
        }
    }
    LaunchedEffect(speaker.state, tracks) {
        when (speaker.state) {
            State.Finished -> if (index + 1 < tracks.size) play(index + 1) else close()
            State.Playing, State.Paused -> highlight(track?.passage)
            State.Failed -> {
                highlight(null)
                expanded = true
            }
            State.Idle -> {
                highlight(null)
                if (!expanded) close()
            }
            else -> Unit
        }
    }
    var progress by remember(tracks, index) { mutableStateOf(0f) }
    LaunchedEffect(speaker.state, tracks, index) {
        do {
            progress = speaker.progress()
            delay(250)
        } while (speaker.state == State.Playing)
    }
    if (active && !expanded) {
        ReaderSpeechCompactDock(
            reference, tracks, index, progress, speaker.state,
            expand = { expanded = true },
            translate = { play(1) },
            toggle = speaker::toggle,
            close = ::close
        )
    }
    if (!expanded) return
    ModalBottomSheet(
        onDismissRequest = { if (active) expanded = false else close() },
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = Color.Transparent,
        dragHandle = null,
        contentColor = colors.textPrimary
    ) {
        Column(
            Modifier.padding(Spacing.md).fillMaxWidth()
                .clip(ChromeShapes.panel)
                .background(rememberReaderSheetSurface(), ChromeShapes.panel)
                .border(.7.dp, colors.textPrimary.copy(alpha = .16f), ChromeShapes.panel)
                .verticalScroll(rememberScrollState()).padding(Spacing.lg),
            verticalArrangement = Arrangement.spacedBy(Spacing.md)
        ) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                val collapse = nativeText("Hide reader controls")
                Text(
                    reference,
                    Modifier.weight(1f).clickable(enabled = active, onClickLabel = collapse) {
                        expanded = false
                    },
                    style = ChromeType.title
                )
                IconButton(onClick = ::close, modifier = Modifier.wadiGlass(ChromeShapes.pill)) {
                    Icon(Icons.Filled.Close, stringResource(R.string.speech_close))
                }
            }
            if (tracks.isNotEmpty()) {
                Timeline(tracks, index, progress, null, {}, { play(1) }, Modifier.fillMaxWidth())
            }
            Row(
                Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceEvenly,
                verticalAlignment = Alignment.CenterVertically
            ) {
                IconButton(onClick = { step(previous) }, enabled = previous != null) {
                    Icon(Icons.Filled.SkipPrevious, stringResource(R.string.speech_previous))
                }
                if (active) {
                    Transport(speaker.state, speaker::toggle)
                } else {
                    IconButton(
                        onClick = { play(index) },
                        enabled = track != null && selected(track) != null,
                        modifier = Modifier.size(56.dp).wadiGlass(ChromeShapes.pill)
                    ) {
                        Icon(
                            Icons.Filled.PlayArrow,
                            stringResource(R.string.speech_play),
                            Modifier.size(32.dp)
                        )
                    }
                }
                IconButton(onClick = { step(next) }, enabled = next != null) {
                    Icon(Icons.Filled.SkipNext, stringResource(R.string.speech_next))
                }
            }
            if (translationUnavailable) {
                Text(stringResource(R.string.speech_untranslated))
            }
            for (item in sourceTracks) {
                val voices = matching(item)
                val title: (Voice) -> String = {
                    if (item.locale.equals(
                            "es-419",
                            true
                        )
                    ) {
                        "${it.name} · ${it.locale.toLanguageTag()}"
                    } else {
                        it.name
                    }
                }
                val status = when {
                    speaker.state == State.Loading -> nativeText("Loading…")
                    voices.isEmpty() -> stringResource(R.string.speech_missing)
                    else -> selected(item)?.let(title) ?: stringResource(R.string.speech_choose)
                }
                SpeechChoice(
                    item.locale + " · " + item.label + "\n" + status,
                    !active && voices.isNotEmpty(),
                    voices,
                    title,
                    modifier = Modifier.testTag("reader.voice." + item.locale),
                    voiceRow = true
                ) { choices[item.locale] = it.name }
            }
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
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
            if (speaker.state == State.Failed) Text(stringResource(R.string.speech_failed))
            Text(
                stringResource(R.string.speech_disclaimer),
                Modifier.fillMaxWidth(),
                color = colors.textSecondary,
                style = ChromeType.caption,
                textAlign = TextAlign.Center
            )
        }
    }
}

private val SpeechTouchTarget = 48.dp

@Composable
internal fun ReaderSpeechCompactDock(
    reference: String,
    tracks: List<SpeechTrack>,
    index: Int,
    progress: Float,
    state: State,
    expand: () -> Unit,
    translate: () -> Unit,
    toggle: () -> Unit,
    close: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    BoxWithConstraints(Modifier.fillMaxWidth().testTag("reader.speech.compact")) {
        val segmentWidth =
            if (tracks.size > 1) SpeechTouchTarget + Spacing.xs else 0.dp
        val inlineWidth = SpeechTouchTarget * 3 + Spacing.md + segmentWidth
        val wraps = maxWidth < inlineWidth
        val shape = if (wraps) ChromeShapes.panel else ChromeShapes.pill
        val surface = Modifier.fillMaxWidth().wadiGlass(shape, strength = 1.28f)
        val buttons: @Composable () -> Unit = {
            Transport(state, toggle, Modifier.size(SpeechTouchTarget))
            IconButton(onClick = close, modifier = Modifier.size(SpeechTouchTarget)) {
                Icon(
                    Icons.Filled.Close,
                    stringResource(R.string.speech_close),
                    tint = colors.textPrimary
                )
            }
        }
        if (wraps) {
            Column(surface.padding(top = Spacing.sm)) {
                Timeline(
                    tracks,
                    index,
                    progress,
                    reference,
                    expand,
                    translate,
                    Modifier.fillMaxWidth().padding(horizontal = Spacing.xs)
                )
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.Center) {
                    buttons()
                }
            }
        } else {
            Row(surface.heightIn(min = 52.dp), verticalAlignment = Alignment.CenterVertically) {
                Timeline(
                    tracks,
                    index,
                    progress,
                    reference,
                    expand,
                    translate,
                    Modifier.weight(1f).padding(start = Spacing.md)
                )
                buttons()
            }
        }
        Spacer(
            Modifier.align(Alignment.TopCenter).padding(top = 4.dp).size(32.dp, 4.dp)
                .background(colors.textSecondary, ChromeShapes.pill)
        )
    }
}

@Composable
private fun Timeline(
    tracks: List<SpeechTrack>,
    current: Int,
    progress: Float,
    reference: String?,
    expand: () -> Unit,
    translate: () -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = LocalHadithlyColors.current
    val compact = reference != null
    Row(modifier, horizontalArrangement = Arrangement.spacedBy(Spacing.xs)) {
        tracks.forEachIndexed { position, item ->
            val skip = position == 1 && current == 0
            val expandReference = compact && position == 0
            val code = item.locale.take(2).uppercase(java.util.Locale.ROOT)
            val locale = java.util.Locale.forLanguageTag(item.locale)
            val name = if (!compact) {
                locale.getDisplayName(locale)
            } else if (position ==
                0
            ) {
                reference.orEmpty()
            } else {
                code
            }
            val action = if (skip) {
                stringResource(
                    R.string.speech_skip
                )
            } else {
                nativeText("Show reader controls")
            }
            val segment = when {
                compact && position == 1 -> Modifier.width(SpeechTouchTarget)
                else -> Modifier.weight(1f)
            }
            val tag = when {
                skip -> "reader.speech.translation"
                expandReference -> "reader.speech.expand"
                else -> "reader.speech.segment.$position"
            }
            Column(
                segment.heightIn(min = SpeechTouchTarget).testTag(tag)
                    .then(
                        if (skip || expandReference) {
                            Modifier.clickable(
                                onClickLabel = action,
                                onClick = if (skip) translate else expand
                            )
                        } else {
                            Modifier
                        }
                    ),
                verticalArrangement = Arrangement.spacedBy(Spacing.xs, Alignment.CenterVertically)
            ) {
                Row(
                    Modifier.fillMaxWidth(),
                    horizontalArrangement = if (position ==
                        0
                    ) {
                        Arrangement.Start
                    } else {
                        Arrangement.End
                    },
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        name,
                        maxLines = 1,
                        style = ChromeType.caption,
                        color = if (skip) colors.interactive else colors.textPrimary
                    )
                    if (skip) {
                        Icon(
                            Icons.Filled.SkipNext,
                            null,
                            Modifier.size(14.dp),
                            tint = colors.interactive
                        )
                    }
                }
                val fill = when {
                    position < current -> 1f
                    position == current -> progress
                    else -> 0f
                }
                Box(
                    Modifier.fillMaxWidth().height(
                        3.dp
                    ).background(colors.divider, ChromeShapes.pill)
                ) {
                    if (fill >
                        0f
                    ) {
                        Spacer(
                            Modifier.fillMaxWidth(
                                fill
                            ).height(3.dp).background(colors.textPrimary, ChromeShapes.pill)
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun Transport(state: State, toggle: () -> Unit, modifier: Modifier = Modifier) {
    val colors = LocalHadithlyColors.current
    val paused = state == State.Paused
    IconButton(onClick = toggle, modifier = modifier, enabled = state != State.Preparing) {
        Icon(
            if (paused) Icons.Filled.PlayArrow else Icons.Filled.Pause,
            if (paused) nativeText("Resume") else nativeText("Pause"),
            Modifier.size(28.dp),
            tint = colors.textPrimary
        )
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
