package com.hadithly.app.features.onboarding

import android.app.ActivityManager
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.graphics.Matrix
import android.graphics.SurfaceTexture
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaPlayer
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.view.Surface
import android.view.TextureView
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.hadithly.app.core.theme.LocalAppScenery
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.LocalWadiScene
import com.hadithly.app.core.theme.WadiBackdropProfile
import com.hadithly.app.core.theme.WadiScene
import com.hadithly.app.core.theme.rememberMotionAllowed
import java.io.File

/**
 * Animated layer over WadiBackdrop. Use only bundled shared media in shipping builds;
 * an explicit owner preview can override it with private local media. No download or
 * temporary extraction; the static scene remains until the first decoded frame.
 */
@Composable
internal fun PreviewAnimatedBackdrop(
    visible: Boolean,
    sound: Boolean,
    ownerPreview: Boolean,
    modifier: Modifier = Modifier
) {
    val context = LocalContext.current
    val scene = LocalWadiScene.current
    val scenery = LocalAppScenery.current
    val background = LocalHadithlyColors.current.background
    val motion = rememberMotionAllowed()
    val power = context.getSystemService(PowerManager::class.java)
    val lowMemory = remember(context) {
        context.getSystemService(ActivityManager::class.java)?.isLowRamDevice == true
    }
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    var resumed by remember(lifecycle) {
        mutableStateOf(lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED))
    }
    var lowPower by remember(power) { mutableStateOf(power?.isPowerSaveMode == true) }
    DisposableEffect(context, lifecycle, power) {
        val observer = LifecycleEventObserver { _, _ ->
            resumed = lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)
        }
        val powerReceiver = object : BroadcastReceiver() {
            override fun onReceive(c: Context?, intent: Intent?) {
                lowPower =
                    power?.isPowerSaveMode == true
            }
        }
        lifecycle.addObserver(observer)
        if (Build.VERSION.SDK_INT >= 33) {
            context.registerReceiver(
                powerReceiver,
                IntentFilter(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED),
                Context.RECEIVER_NOT_EXPORTED
            )
        } else {
            @Suppress("DEPRECATION")
            context.registerReceiver(
                powerReceiver,
                IntentFilter(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED)
            )
        }
        onDispose {
            lifecycle.removeObserver(observer)
            context.unregisterReceiver(powerReceiver)
        }
    }

    val file = remember(context, scene, ownerPreview) {
        onboardingMedia(context, scene.previewMovieName(), ownerPreview)
    }
    val eligible = motion && !lowMemory && !lowPower && scenery.visible && file != null
    var ready by remember(scene) { mutableStateOf(false) }
    val alpha by animateFloatAsState(
        if (visible && eligible && ready) 1f else 0f,
        animationSpec = tween(if (motion) 480 else 0),
        label = "scenic playback reveal"
    )

    val audio = remember(context, ownerPreview) {
        PreviewAmbientPlayer(
            context,
            onboardingMedia(context, "hadithly-ambiment.m4a", ownerPreview)
        )
    }
    DisposableEffect(audio) { onDispose { audio.close() } }
    LaunchedEffect(visible, eligible, resumed, sound) {
        audio.setActive(visible && eligible && resumed && sound, immediate = !resumed || !motion)
    }

    if (eligible && file != null) {
        // Keep the entire veil on the same alpha as the actual decoded video.
        // Otherwise the fallback still would flash darker while media prepares.
        val veil = remember(background, scenery.dim) {
            Brush.verticalGradient(
                *WadiBackdropProfile.Welcome.stops.map { (at, strength) ->
                    at to
                        background.copy(alpha = 1f - strength * (1f - scenery.dim.coerceIn(0f, 1f)))
                }.toTypedArray()
            )
        }
        Box(modifier.fillMaxSize().graphicsLayer { this.alpha = alpha }) {
            AndroidView(
                factory = { PreviewScenicView(it) },
                update = { view ->
                    view.readiness = { ready = it }
                    view.configure(file, visible && resumed)
                },
                onRelease = { it.close() },
                modifier = Modifier.fillMaxSize()
            )
            Box(Modifier.fillMaxSize().background(veil))
        }
    } else {
        LaunchedEffect(scene, eligible) { ready = false }
    }
}

private fun WadiScene.previewMovieName() = when (this) {
    WadiScene.WADI_RUM -> "WadiRum.mp4"
    WadiScene.ERG_CHEBBI -> "ErgChebbi.mp4"
    WadiScene.AL_AHSA -> "AlAhsa.mp4"
    WadiScene.PETRA -> "Petra.mp4"
    WadiScene.SINAI -> "Sinai.mp4"
    WadiScene.MUSANDAM -> "Musandam.mp4"
}

private sealed interface OnboardingMedia {
    fun setDataSource(context: Context, player: MediaPlayer)
    data class Local(val file: File) : OnboardingMedia {
        override fun setDataSource(context: Context, player: MediaPlayer) =
            player.setDataSource(file.absolutePath)
    }
    data class Bundled(val name: String) : OnboardingMedia {
        override fun setDataSource(context: Context, player: MediaPlayer) {
            context.assets.openFd(name).use { asset ->
                player.setDataSource(asset.fileDescriptor, asset.startOffset, asset.length)
            }
        }
    }
}

private fun onboardingMedia(
    context: Context,
    name: String,
    ownerPreview: Boolean
): OnboardingMedia? {
    if (ownerPreview && com.hadithly.app.BuildConfig.DEBUG &&
        !com.hadithly.app.BuildConfig.AUTOMATION
    ) {
        File(context.filesDir, "LivePreviewMedia/$name").takeIf { it.isFile }
            ?.let { return OnboardingMedia.Local(it) }
    }
    return runCatching {
        context.assets.openFd(name).use { OnboardingMedia.Bundled(name) }
    }.getOrNull()
}

/** TextureView participates in normal clipping and composition, unlike a separate SurfaceView window. */
private class PreviewScenicView(context: Context) :
    TextureView(context),
    TextureView.SurfaceTextureListener {
    var readiness: (Boolean) -> Unit = {}
    private var movie: OnboardingMedia? = null
    private var active = false
    private var player: MediaPlayer? = null
    private var surface: Surface? = null
    private var prepared = false
    private var shown = false
    private var videoWidth = 0
    private var videoHeight = 0

    init {
        isOpaque = false
        surfaceTextureListener = this
        isClickable = false
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
    }

    fun configure(file: OnboardingMedia, play: Boolean) {
        active = play
        if (movie != file) {
            movie = file
            releasePlayer()
            readiness(false)
            if (isAvailable) open()
        }
        if (prepared) setPlaying()
    }

    private fun open() {
        val file = movie ?: return
        val texture = surfaceTexture ?: return
        if (player != null) return
        runCatching {
            val renderingSurface = Surface(texture)
            surface = renderingSurface
            val next = MediaPlayer()
            player = next
            next.setSurface(renderingSurface)
            file.setDataSource(context, next)
            next.isLooping = true
            next.setVolume(0f, 0f)
            next.setOnPreparedListener {
                if (player !== next) return@setOnPreparedListener
                prepared = true
                videoWidth = next.videoWidth
                videoHeight = next.videoHeight
                centerCrop()
                setPlaying()
            }
            next.setOnVideoSizeChangedListener { _, w, h ->
                if (player === next) {
                    videoWidth = w
                    videoHeight = h
                    centerCrop()
                }
            }
            next.setOnInfoListener { _, what, _ ->
                if (player === next &&
                    what == MediaPlayer.MEDIA_INFO_VIDEO_RENDERING_START
                ) {
                    showFrame()
                }
                false
            }
            next.setOnErrorListener { _, _, _ ->
                if (player === next) {
                    releasePlayer()
                    readiness(false)
                }
                true
            }
            next.prepareAsync()
        }.onFailure {
            releasePlayer()
            readiness(false)
        }
    }

    private fun setPlaying() {
        val current = player ?: return
        runCatching {
            if (active) {
                if (!current.isPlaying) current.start()
            } else if (current.isPlaying) {
                current.pause()
            }
        }.onFailure {
            releasePlayer()
            readiness(false)
        }
    }

    private fun centerCrop() {
        if (videoWidth <= 0 || videoHeight <= 0 || width <= 0 || height <= 0) return
        val mediaRatio = videoWidth.toFloat() / videoHeight
        val viewportRatio = width.toFloat() / height
        val scaleX = maxOf(1f, mediaRatio / viewportRatio)
        val scaleY = maxOf(1f, viewportRatio / mediaRatio)
        setTransform(Matrix().apply { setScale(scaleX, scaleY, width / 2f, height / 2f) })
    }

    private fun showFrame() {
        if (!shown && prepared && active) {
            shown = true
            readiness(true)
        }
    }
    private fun releasePlayer() {
        player?.release()
        player = null
        surface?.release()
        surface = null
        prepared = false
        shown = false
        videoWidth = 0
        videoHeight = 0
    }

    fun close() {
        releasePlayer()
        surfaceTextureListener = null
        readiness = {}
    }

    override fun onSurfaceTextureAvailable(texture: SurfaceTexture, width: Int, height: Int) =
        open()
    override fun onSurfaceTextureSizeChanged(texture: SurfaceTexture, width: Int, height: Int) =
        centerCrop()
    override fun onSurfaceTextureDestroyed(texture: SurfaceTexture): Boolean {
        releasePlayer()
        readiness(false)
        return true
    }
    override fun onSurfaceTextureUpdated(texture: SurfaceTexture) = showFrame()
}

/** One independent loop for the existing ambient track. No temporary or hosted file access. */
private class PreviewAmbientPlayer(
    private val context: Context,
    private val file: OnboardingMedia?
) {
    private val handler = Handler(Looper.getMainLooper())
    private val manager = context.getSystemService(AudioManager::class.java)
    private val attributes = AudioAttributes.Builder()
        .setUsage(AudioAttributes.USAGE_MEDIA)
        .setContentType(AudioAttributes.CONTENT_TYPE_MUSIC)
        .build()
    private var player: MediaPlayer? = null
    private var prepared = false
    private var wantsAudio = false
    private var focusHeld = false
    private var volume = 0f
    private var fadeGeneration = 0
    private val focusListener = AudioManager.OnAudioFocusChangeListener { change ->
        when (change) {
            AudioManager.AUDIOFOCUS_GAIN -> {
                focusHeld = true
                if (wantsAudio) begin()
            }
            AudioManager.AUDIOFOCUS_LOSS -> {
                focusHeld = false
                pauseImmediately()
            }
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                focusHeld = false
                pauseImmediately()
            }
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> fadeTo(.14f, 180, pause = false)
        }
    }
    private val focusRequest = if (Build.VERSION.SDK_INT >=
        26
    ) {
        AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK)
            .setAudioAttributes(attributes)
            .setOnAudioFocusChangeListener(focusListener, handler)
            .build()
    } else {
        null
    }

    fun setActive(active: Boolean, immediate: Boolean) {
        if (wantsAudio == active && active) return
        wantsAudio = active
        if (!active) {
            if (immediate) {
                pauseImmediately()
                abandonFocus()
            } else {
                fadeTo(0f, 420, pause = true)
            }
            return
        }
        if (file == null || !requestFocus()) return
        if (player == null) {
            prepare()
        } else if (prepared) {
            begin()
        }
    }

    private fun requestFocus(): Boolean {
        if (focusHeld) return true
        val result = if (focusRequest != null) {
            manager?.requestAudioFocus(focusRequest)
        } else {
            @Suppress("DEPRECATION")
            manager?.requestAudioFocus(
                focusListener,
                AudioManager.STREAM_MUSIC,
                AudioManager.AUDIOFOCUS_GAIN_TRANSIENT_MAY_DUCK
            )
        }
        focusHeld = result == AudioManager.AUDIOFOCUS_REQUEST_GRANTED
        return focusHeld
    }

    private fun prepare() {
        val source = file ?: return
        runCatching {
            val next = MediaPlayer()
            player = next
            next.setAudioAttributes(attributes)
            source.setDataSource(context, next)
            next.isLooping = true
            next.setVolume(0f, 0f)
            next.setOnPreparedListener {
                if (player !== next) return@setOnPreparedListener
                prepared = true
                if (wantsAudio && focusHeld) begin()
            }
            next.setOnErrorListener { _, _, _ ->
                close()
                true
            }
            next.prepareAsync()
        }.onFailure { close() }
    }

    private fun begin() {
        val current = player ?: return
        if (!prepared || !focusHeld || !wantsAudio) return
        runCatching {
            if (!current.isPlaying) current.start()
            fadeTo(.58f, 1950, pause = false)
        }.onFailure { close() }
    }

    private fun fadeTo(target: Float, millis: Int, pause: Boolean) {
        val generation = ++fadeGeneration
        val from = volume
        val start = android.os.SystemClock.uptimeMillis()
        val task = object : Runnable {
            override fun run() {
                if (fadeGeneration != generation) return
                val progress =
                    ((android.os.SystemClock.uptimeMillis() - start).toFloat() / millis).coerceIn(
                        0f,
                        1f
                    )
                volume = from + (target - from) * progress
                player?.let { runCatching { it.setVolume(volume, volume) } }
                if (progress < 1f) {
                    handler.postDelayed(this, 30)
                } else if (pause) {
                    pauseImmediately()
                    abandonFocus()
                }
            }
        }
        handler.post(task)
    }

    private fun pauseImmediately() {
        fadeGeneration++
        volume = 0f
        player?.let { current ->
            runCatching {
                current.setVolume(0f, 0f)
                if (prepared && current.isPlaying) current.pause()
            }
        }
    }

    private fun abandonFocus() {
        if (focusRequest != null) {
            manager?.abandonAudioFocusRequest(focusRequest)
        } else {
            @Suppress("DEPRECATION")
            manager?.abandonAudioFocus(focusListener)
        }
        focusHeld = false
    }

    fun close() {
        wantsAudio = false
        handler.removeCallbacksAndMessages(null)
        pauseImmediately()
        player?.release()
        player = null
        prepared = false
        abandonFocus()
    }
}
