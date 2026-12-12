package com.hadithly.app.core.theme

import android.graphics.BitmapFactory
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.widthIn
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.hadithly.app.R
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlin.math.sin
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext

private const val OPENING_MS = 2650
private const val RETURN_MS = 800

private val WadiScene.macro: Int
    get() = when (this) {
        WadiScene.WADI_RUM -> R.drawable.wadi_earth
        WadiScene.ERG_CHEBBI -> R.drawable.splash_erg_chebbi
        WadiScene.AL_AHSA -> R.drawable.splash_al_ahsa
        WadiScene.PETRA -> R.drawable.splash_petra
        WadiScene.SINAI -> R.drawable.splash_sinai
        WadiScene.MUSANDAM -> R.drawable.splash_musandam
    }

@Composable
internal fun WadiLaunch(skip: Boolean) {
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    var launch by remember { mutableIntStateOf(1) }
    var finished by remember { mutableIntStateOf(0) }
    val scene = LocalWadiScene.current
    val motion = rememberMotionAllowed()
    val context = LocalContext.current.applicationContext
    DisposableEffect(lifecycle) {
        var stopped = false
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_STOP) stopped = true
            if (event == Lifecycle.Event.ON_START && stopped) {
                stopped = false
                launch++
            }
        }
        lifecycle.addObserver(observer)
        onDispose { lifecycle.removeObserver(observer) }
    }
    if (skip || launch == finished) return
    val colors = LocalHadithlyColors.current
    val showPhoto = LocalAppScenery.current.visible
    val image by produceState<ImageBitmap?>(null, scene, context, showPhoto) {
        if (!showPhoto) return@produceState
        value = withContext(Dispatchers.Default) {
            BitmapFactory.decodeResource(context.resources, scene.macro).asImageBitmap()
        }
    }
    val drift by produceState<ImageBitmap?>(null, scene, motion, showPhoto) {
        if (!motion || !showPhoto || scene == WadiScene.AL_AHSA) return@produceState
        value = withContext(Dispatchers.Default) {
            BitmapFactory.decodeResource(context.resources, R.drawable.scenic_drift).asImageBitmap()
        }
    }
    val duration = if (launch == 1) OPENING_MS else RETURN_MS
    val phase = remember(launch) { Animatable(1f - duration.toFloat() / OPENING_MS) }
    LaunchedEffect(launch, motion) {
        if (motion) {
            phase.animateTo(1f, tween(duration, easing = LinearEasing))
        } else {
            phase.snapTo(.66f)
            delay(220)
        }
        finished = launch
    }
    Box(
        Modifier.fillMaxSize().graphicsLayer {
            clip = true
            alpha = 1f - phase.value.ramp(.85f, 1f)
        }.background(colors.background)
            .pointerInput(launch) { detectTapGestures { finished = launch } },
        contentAlignment = Alignment.Center
    ) {
        if (showPhoto) {
            image?.let { texture ->
                Image(
                    texture,
                    null,
                    contentScale = ContentScale.Crop,
                    modifier = Modifier.matchParentSize().graphicsLayer {
                        val t = phase.value
                        scaleX = 1.04f + .022f * (1f - t)
                        scaleY = scaleX
                        translationX = size.width * (t.breeze() - .5f) * .025f
                        translationY = size.height * (.5f - t) * .016f
                    }
                )
            }
            if (motion) {
                Box(
                    Modifier.matchParentSize().atmosphere(scene, drift, colors.textPrimary) {
                        phase.value
                    }
                )
            }
            Box(
                Modifier.matchParentSize().background(
                    Brush.verticalGradient(
                        listOf(
                            Color.Black.copy(alpha = .06f),
                            Color.Black.copy(alpha = .31f),
                            Color.Black.copy(alpha = .10f)
                        )
                    )
                )
            )
        }
        Image(
            painterResource(R.drawable.wadi_wordmark),
            contentDescription = null,
            colorFilter = ColorFilter.tint(colors.textPrimary),
            modifier = Modifier.widthIn(max = 592.dp).fillMaxWidth(.54f)
                .aspectRatio(420f / 115f)
                .graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }
                .drawWithCache {
                    val veil = Brush.horizontalGradient(
                        listOf(Color.White, Color.Transparent),
                        endX = size.width * 1.2f
                    )
                    onDrawWithContent {
                        drawContent()
                        val edge = 2.2f * phase.value.ramp(.095f, .455f)
                        if (edge < 2.2f) {
                            val left = size.width * (edge - 1.2f)
                            translate(left) {
                                drawRect(
                                    veil,
                                    topLeft = Offset(-left, 0f),
                                    size = size,
                                    blendMode = BlendMode.DstIn
                                )
                            }
                        }
                    }
                }
        )
    }
}

private fun Float.ramp(start: Float, end: Float): Float {
    val t = ((this - start) / (end - start)).coerceIn(0f, 1f)
    return t * t * (3f - 2f * t)
}

private fun Float.breeze() = this + .055f * sin(this * 2f * Math.PI.toFloat())

private fun Modifier.atmosphere(
    scene: WadiScene,
    drift: ImageBitmap?,
    tint: Color,
    phase: () -> Float
) = drawWithCache {
    val filter = ColorFilter.tint(tint)
    val shadow = listOf(Color.Transparent, Color.Black, Color.Transparent)
    onDrawBehind {
        val progress = phase()
        val breeze = progress.breeze()
        val sway = sin(progress * 4.1f - .4f)

        fun shade(x: Float, spread: Float, angle: Float, alpha: Float) {
            val axis = Offset(size.width * spread, size.height * spread * angle)
            val middle = Offset(size.width * x, center.y)
            drawRect(Brush.linearGradient(shadow, middle - axis, middle + axis), alpha = alpha)
        }

        fun stream(y: Float, height: Float, degrees: Float, distance: Float, alpha: Float) {
            if (drift == null) return
            val width = size.width * (1.48f + abs(distance))
            val depth = minOf(size.height, size.width * 1.7f) * height
            val pivot = Offset(center.x, size.height * y)
            val x = center.x - width / 2 + size.width * (breeze - .5f) * distance
            rotate(degrees, pivot) {
                translate(x, pivot.y - depth / 2) {
                    drawImage(
                        image = drift,
                        dstSize = IntSize(width.roundToInt(), depth.roundToInt()),
                        colorFilter = filter,
                        alpha = alpha * (.79f + .21f * sway)
                    )
                }
            }
        }

        when (scene) {
            WadiScene.WADI_RUM, WadiScene.ERG_CHEBBI -> {
                val earth = scene == WadiScene.WADI_RUM
                val slope = if (earth) 19f else -12f
                stream(if (earth) .09f else .33f, .14f, slope, .29f, .49f)
                stream(if (earth) .17f else .40f, .29f, slope - 5f, .16f, .29f)
                stream(.73f, .17f, -13f, .23f, .24f)
            }
            WadiScene.AL_AHSA -> {
                shade(.25f + .06f * sway, .13f, .34f, .22f)
                shade(.62f + .08f * sway, .21f, .42f, .30f)
            }
            WadiScene.PETRA, WadiScene.SINAI -> {
                val angle = if (scene == WadiScene.PETRA) .38f else -.24f
                shade(.17f + .34f * breeze, .45f, angle, .25f)
                stream(.28f, .36f, -23f, .11f, .19f)
            }
            WadiScene.MUSANDAM -> repeat(4) { index ->
                val wave = sin(progress * 5f + index * 1.9f)
                val distance = if (index % 2 == 0) .14f else -.09f
                stream(.20f + .19f * index + .012f * wave, .13f, 3f + wave * 2f, distance, .44f)
            }
        }
    }
}
