package com.hadithly.app.features.reader

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.Handler
import android.os.Looper
import android.speech.tts.TextToSpeech
import android.speech.tts.UtteranceProgressListener
import android.speech.tts.Voice
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.core.content.ContextCompat
import com.hadithly.app.core.data.ReaderHadith
import com.hadithly.app.core.data.ReaderTranslation
import com.hadithly.app.core.offline.LayeredReadingTranslation
import java.io.File
import java.io.FileInputStream

internal data class SpeechTrack(
    val passage: String,
    val locale: String,
    val edition: String,
    val label: String,
    val text: String,
    val expires: Double = Double.POSITIVE_INFINITY
) {
    fun matches(tag: String) = tag.equals(locale, true) ||
        ('-' !in locale && tag.startsWith("$locale-", true)) || isSpanishVoiceFallback(tag)

    fun <T> matchingVoices(voices: List<T>, tag: (T) -> String): List<T> =
        voices.filter { matches(tag(it)) }.sortedBy { isSpanishVoiceFallback(tag(it)) }

    private fun isSpanishVoiceFallback(tag: String) =
        locale.equals("es-419", true) && tag.equals("es-MX", true)
}

internal fun List<SpeechTrack>.playableWith(voiceTags: Set<String>): List<SpeechTrack> =
    filter { track -> voiceTags.any(track::matches) }

internal fun speechTracks(
    row: ReaderHadith,
    arabic: Boolean,
    translated: Boolean,
    language: String,
    loaded: ReaderTranslation?,
    publication: LayeredPublishedPassage?
) = buildList {
    if (arabic && row.arabicText.isNotBlank()) {
        add(
            SpeechTrack(
                row.internalId,
                "ar",
                row.layeredArabicIndexSHA256 ?: row.provider,
                row.layeredArabicEdition?.publisher ?: row.collectionName,
                row.arabicText
            )
        )
    }
    if (!translated || language == "ar") return@buildList
    val primary = publication?.primary as? LayeredReadingTranslation.Available
    if (primary != null && primary.option.locale == language && publication.locale == language &&
        primary.text.translation.isNotBlank() && primary.expiresAt > System.currentTimeMillis()
    ) {
        add(
            SpeechTrack(
                row.internalId,
                language,
                primary.option.manifestDigest,
                primary.option.label,
                primary.text.translation,
                primary.expiresAt
            )
        )
    } else if (row.provider != "layered" && row.sourceEditions != null) {
        val edition = row.sourceEditions[language]?.firstOrNull()
        if (edition != null && edition.rights.display && edition.rights.offline &&
            !edition.text.isNullOrBlank()
        ) {
            add(
                SpeechTrack(
                    row.internalId,
                    language,
                    edition.source.snapshotSHA256,
                    edition.source.label,
                    edition.text
                )
            )
        }
    } else if (row.provider != "layered" && loaded?.source == "official") {
        if (loaded.translation.isNotBlank()) {
            add(
                SpeechTrack(
                    row.internalId,
                    language,
                    loaded.translationId,
                    loaded.sourceLabel,
                    loaded.translation
                )
            )
        }
    } else if (row.provider != "layered" && language == "en") {
        row.englishText?.takeIf { it.isNotBlank() }?.let {
            add(SpeechTrack(row.internalId, language, row.provider, row.collectionName, it))
        }
    }
}

internal fun SpeechTrack.speechChunks(limit: Int): List<String> = buildList {
    require(limit >= 2)
    var start = 0
    while (start < text.length) {
        var end = minOf(text.length, start + limit)
        if (end < text.length) {
            val space = text.lastIndexOfAny(charArrayOf(' ', '\n', '\t'), end - 1)
            if (space > start) end = space + 1
            if (text[end].isLowSurrogate()) end--
        }
        add(text.substring(start, end))
        start = end
    }
}

internal fun <T> speechVoiceOrder(
    quality: (T) -> Int,
    latency: (T) -> Int,
    name: (T) -> String
): Comparator<T> = compareByDescending(quality).thenBy(latency).thenBy(name)

internal class ReaderSpeaker(private val context: Context) {
    enum class State { Loading, Idle, Preparing, Playing, Paused, Finished, Failed }

    var state by mutableStateOf(State.Loading)
        private set
    var voices by mutableStateOf(emptyList<Voice>())
        private set

    private val directory = File(context.cacheDir, "reader-speech")
    private val handler = Handler(Looper.getMainLooper())
    private val audio = context.getSystemService(AudioManager::class.java)
    private val attributes = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build()
    private var focus: AudioFocusRequest? = null
    private var player: MediaPlayer? = null
    private var expires = Double.POSITIVE_INFINITY
    private var completed = 0
    private var chunkLength = 0
    private var total = 0

    fun progress(): Float {
        if (total == 0) return 0f
        val media = player
        val fraction = if (state == State.Preparing || media == null) {
            0f
        } else {
            media.currentPosition.toFloat() / media.duration.coerceAtLeast(1)
        }
        return ((completed + fraction * chunkLength) / total).coerceIn(0f, 1f)
    }

    private var output: FileInputStream? = null
    private var token: String? = null
    private var request = 0L
    private val unplugged = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.action == AudioManager.ACTION_AUDIO_BECOMING_NOISY) stop()
        }
    }
    private var engine: TextToSpeech? = null
    private var engineGeneration = 0L
    private val inventoryHandler = Handler(Looper.getMainLooper())
    private var cleanedCache = false

    fun open() {
        if (engine != null) return
        val generation = ++engineGeneration
        state = State.Loading
        ContextCompat.registerReceiver(
            context,
            unplugged,
            IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY),
            ContextCompat.RECEIVER_NOT_EXPORTED
        )
        inventoryHandler.postDelayed({
            if (generation == engineGeneration && state == State.Loading) {
                engineGeneration++
                state = State.Failed
            }
        }, 10_000)
        engine = TextToSpeech(context) { status ->
            inventoryHandler.post {
                if (generation != engineGeneration) return@post
                inventoryHandler.removeCallbacksAndMessages(null)
                val tts = engine ?: return@post
                if (status == TextToSpeech.SUCCESS) {
                    voices = installed(tts).sortedWith(
                        speechVoiceOrder(quality = {
                            it.quality
                        }, latency = { it.latency }, name = { it.name })
                    )
                    state = State.Idle
                } else {
                    state = State.Failed
                }
            }
        }
    }

    private fun installed(tts: TextToSpeech) = tts.voices.orEmpty().filter {
        !it.isNetworkConnectionRequired && !it.name.endsWith("-language") &&
            TextToSpeech.Engine.KEY_FEATURE_NOT_INSTALLED !in it.features.orEmpty()
    }

    fun play(track: SpeechTrack, voice: Voice, speed: Float) {
        stop()
        val tts = engine ?: return
        if (track.text.isBlank() || track.expires <= System.currentTimeMillis()) {
            return stop(State.Failed)
        }
        expires = track.expires
        completed = 0
        total = track.text.length
        val chunks = track.speechChunks(TextToSpeech.getMaxSpeechInputLength()).iterator()
        val session = request
        val lease = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
            .setAudioAttributes(attributes).setWillPauseWhenDucked(true)
            .setOnAudioFocusChangeListener({ change ->
                if (request == session && change != AudioManager.AUDIOFOCUS_GAIN) stop()
            }, handler).build()
        if (voice !in installed(tts) || !track.matches(voice.locale.toLanguageTag()) ||
            tts.setVoice(voice) != TextToSpeech.SUCCESS ||
            tts.setSpeechRate(speed) != TextToSpeech.SUCCESS ||
            audio.requestAudioFocus(lease) != AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        ) {
            return stop(State.Failed)
        }
        focus = lease
        if (!cleanedCache) {
            cleanedCache = true
            directory.listFiles()?.filter { it.name.endsWith(".wav") }?.forEach { it.delete() }
        }

        fun next() {
            if (session != request) return
            if (!chunks.hasNext()) return stop(State.Finished)
            if (track.expires <= System.currentTimeMillis() || tts.voice != voice ||
                voice !in installed(tts)
            ) {
                return stop(State.Failed)
            }
            state = State.Preparing
            runCatching {
                check(directory.isDirectory || directory.mkdir())
                val file = File.createTempFile("speech", ".wav", directory)
                try {
                    token = file.name
                    output = file.inputStream()
                    val chunk = chunks.next()
                    chunkLength = chunk.length
                    check(
                        tts.synthesizeToFile(chunk, null, file, file.name) ==
                            TextToSpeech.SUCCESS
                    )
                    handler.postDelayed({
                        if (session == request && token == file.name) stop(State.Failed)
                    }, 60_000)
                } finally {
                    check(file.delete())
                }
            }.onFailure { stop(State.Failed) }
        }

        tts.setOnUtteranceProgressListener(object : UtteranceProgressListener() {
            override fun onStart(id: String) = Unit
            override fun onStop(id: String, interrupted: Boolean) = failed(id)
            override fun onError(id: String) = failed(id)
            private fun failed(id: String) {
                handler.post {
                    if (session == request && token == id) stop(State.Failed)
                }
            }
            override fun onDone(id: String) {
                handler.post {
                    val file = output?.takeIf { token == id && request == session } ?: return@post
                    runCatching {
                        check(tts.voice == voice && track.expires > System.currentTimeMillis())
                        val media = MediaPlayer()
                        player = media
                        media.setAudioAttributes(attributes)
                        file.use { media.setDataSource(it.fd) }
                        output = null
                        media.setOnErrorListener { failed, _, _ ->
                            if (player === failed) stop(State.Failed)
                            true
                        }
                        media.setOnCompletionListener {
                            if (player === it) {
                                player = null
                                it.release()
                                completed += chunkLength
                                next()
                            }
                        }
                        media.setOnPreparedListener {
                            if (player === it && session == request) {
                                token = null
                                start(it)
                            }
                        }
                        media.prepareAsync()
                    }.onFailure { stop(State.Failed) }
                }
            }
        })
        next()
    }

    private fun start(media: MediaPlayer) {
        runCatching {
            check(expires > System.currentTimeMillis())
            media.start()
            state = State.Playing
        }.onFailure { stop(State.Failed) }
    }

    fun toggle() {
        val media = player ?: return
        when (state) {
            State.Playing -> runCatching {
                media.pause()
                state = State.Paused
            }.onFailure { stop(State.Failed) }
            State.Paused -> start(media)
            else -> Unit
        }
    }

    fun stop(next: State = State.Idle) {
        total = 0
        request++
        handler.removeCallbacksAndMessages(null)
        engine?.stop()
        player?.release()
        player = null
        token = null
        output?.close()
        output = null
        focus?.let { audio.abandonAudioFocusRequest(it) }
        focus = null
        if (state != State.Loading) state = next
    }

    fun close() {
        val tts = engine ?: return
        engineGeneration++
        inventoryHandler.removeCallbacksAndMessages(null)
        stop()
        voices = emptyList()
        context.unregisterReceiver(unplugged)
        engine = null
        tts.shutdown()
    }
}
