package com.hadithly.app.core.theme

import android.graphics.BitmapFactory
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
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
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.hadithly.app.R
import kotlin.math.sin
import kotlin.random.Random
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.withContext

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
    val photo = if (scene == WadiScene.WADI_RUM) R.drawable.wadi_earth else scene.photo
    val image by produceState<ImageBitmap?>(null, photo, context) {
        value = withContext(Dispatchers.Default) {
            BitmapFactory.decodeResource(context.resources, photo).asImageBitmap()
        }
    }
    val phase = remember(launch) { Animatable(0f) }
    LaunchedEffect(launch, motion) {
        if (motion) phase.animateTo(1f, tween(1180, easing = LinearEasing)) else delay(260)
        finished = launch
    }
    Box(
        Modifier.fillMaxSize().graphicsLayer {
            alpha = (1f - (phase.value - .79f) / .21f).coerceIn(0f, 1f)
        }.background(Color(0xFF732610)),
        contentAlignment = Alignment.Center
    ) {
        image?.let { texture ->
            Image(
                texture,
                null,
                contentScale = ContentScale.Crop,
                modifier = Modifier.matchParentSize().graphicsLayer {
                    scaleX = 1.045f
                    scaleY = scaleX
                    translationX = -size.width * .02f * phase.value
                }.drawWithCache {
                    val random = Random(94)
                    val grains = FloatArray(220 * 4) { random.nextFloat() }
                    val tint = if (scene == WadiScene.WADI_RUM) .06f else .36f
                    onDrawWithContent {
                        drawContent()
                        drawRect(Color.Black, alpha = tint)
                        if (motion) {
                            val t = phase.value
                            for (i in grains.indices step 4) {
                                val depth = grains[i + 2]
                                val x = (grains[i] + t * (.12f + depth * .29f)) % 1f
                                val y =
                                    grains[i + 1] - t * .025f +
                                        .012f * sin(x * 10f + grains[i + 3] * 6f)
                                val point = Offset(x * size.width, y * size.height)
                                drawLine(
                                    Color.White,
                                    point,
                                    point +
                                        Offset((.45f + depth * 1.75f).dp.toPx(), -.12f.dp.toPx()),
                                    (.25f + .5f * depth).dp.toPx(),
                                    alpha = (.09f + .18f * depth) * sin(t * Math.PI).toFloat()
                                )
                            }
                        }
                    }
                }
            )
        }
        Image(
            painterResource(R.drawable.wadi_wordmark),
            contentDescription = null,
            colorFilter = ColorFilter.tint(Color(0xFFFFF7EA)),
            modifier = Modifier.widthIn(max = 625.dp).fillMaxWidth(.52f)
                .aspectRatio(420f / 115f)
                .graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }
                .drawWithCache {
                    val ramp = Brush.horizontalGradient(
                        listOf(Color.White, Color.Transparent),
                        startX = 0f,
                        endX =
                        size.width * .21f
                    )
                    onDrawWithContent {
                        drawContent()
                        if (motion && phase.value < .63f) {
                            val start = size.width * ((phase.value / .63f) * 1.21f - .21f)
                            drawRect(
                                Color.Transparent,
                                topLeft = Offset(start + size.width * .21f, 0f),
                                blendMode = BlendMode.Clear
                            )
                            withTransform({
                                translate(start, 0f)
                            }) {
                                drawRect(
                                    ramp,
                                    size = size.copy(width = size.width * .21f),
                                    blendMode = BlendMode.DstIn
                                )
                            }
                        }
                    }
                }
        )
    }
}
