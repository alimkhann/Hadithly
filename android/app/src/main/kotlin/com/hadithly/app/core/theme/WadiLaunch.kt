package com.hadithly.app.core.theme

import android.app.ActivityManager
import android.os.Build
import android.os.PowerManager
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.BlurEffect
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.clerk.api.Clerk
import java.util.concurrent.atomic.AtomicBoolean
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.withTimeoutOrNull

/** One claim for the lifetime of the actual process, not the activity or a tab. */
internal class ColdProcessLaunch {
    private val claimed = AtomicBoolean(false)
    fun claim(): Boolean = claimed.compareAndSet(false, true)

    companion object {
        const val MAX_WAIT_MS = 900L
        fun needsWordmark(cold: Boolean, skip: Boolean, localAuthReady: Boolean): Boolean =
            cold && !skip && !localAuthReady
    }
}

private fun launchRamp(value: Float): Float {
    val t = value.coerceIn(0f, 1f)
    return t * t * (3f - 2f * t)
}

/** Same left-to-right mask, white wordmark, soft entrance and exit as the first welcome. */
@Composable
internal fun LaunchWordmark(
    elapsedSeconds: () -> Float,
    modifier: Modifier = Modifier,
    animated: Boolean = true
) {
    BoxWithConstraints(modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        HadithlyWordmark(
            color = Color.White,
            contentDescription = null,
            modifier = Modifier.width(minOf(maxWidth * .52f, 225.dp))
                .graphicsLayer {
                    val t = elapsedSeconds()
                    val enter = if (animated) launchRamp(t / .64f) else 1f
                    val exit = if (animated) launchRamp((t - 1.78f) / .49f) else 0f
                    val softness = (1f - enter + exit).coerceAtLeast(0f)
                    alpha = enter * (1f - exit)
                    translationY = softness * 5.dp.toPx()
                    renderEffect = if (animated && Build.VERSION.SDK_INT >= 31 && softness > .05f) {
                        val blur = softness * 9.dp.toPx()
                        BlurEffect(blur, blur, TileMode.Decal)
                    } else {
                        null
                    }
                    compositingStrategy =
                        if (animated) CompositingStrategy.Offscreen else CompositingStrategy.Auto
                }
                .drawWithContent {
                    drawContent()
                    if (animated) {
                        val edge = 1.18f * launchRamp(elapsedSeconds() / 1.28f)
                        drawRect(
                            Brush.horizontalGradient(
                                listOf(Color.White, Color.Transparent),
                                startX = (edge - .18f) * size.width,
                                endX = edge * size.width
                            ),
                            blendMode = BlendMode.DstIn
                        )
                    }
                }
        )
    }
}

/** Only covers a still-initializing cold entry. Content is built underneath immediately;
 * an unresolved remote/auth state never keeps the user on the splash indefinitely. */
@Composable
internal fun WadiLaunch(cold: Boolean, skip: Boolean, content: @Composable () -> Unit) {
    var waiting by remember {
        mutableStateOf(ColdProcessLaunch.needsWordmark(cold, skip, Clerk.isInitialized.value))
    }
    val ready by Clerk.isInitialized.collectAsState()
    val context = LocalContext.current.applicationContext
    val motionAllowed = rememberMotionAllowed()
    val constrained = remember(context) {
        context.getSystemService(ActivityManager::class.java)?.isLowRamDevice == true ||
            context.getSystemService(PowerManager::class.java)?.isPowerSaveMode == true
    }
    val animated = motionAllowed && !constrained
    val phase = remember { Animatable(0f) }
    val fade = remember { Animatable(1f) }
    var fading by remember { mutableStateOf(false) }
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    DisposableEffect(lifecycle) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_STOP) waiting = false
        }
        lifecycle.addObserver(observer)
        onDispose { lifecycle.removeObserver(observer) }
    }
    LaunchedEffect(waiting, skip, ready) {
        if (!waiting) return@LaunchedEffect
        if (!skip && !ready) {
            withTimeoutOrNull(ColdProcessLaunch.MAX_WAIT_MS) { Clerk.isInitialized.first { it } }
        }
        waiting = false
    }
    // Animate only for the time genuinely spent waiting; never impose a minimum display time.
    LaunchedEffect(waiting, animated) {
        if (waiting && animated) {
            phase.animateTo(1.28f, tween(520, easing = LinearEasing))
        }
    }
    LaunchedEffect(waiting, animated) {
        if (waiting) {
            fading = true
        } else if (fading) {
            if (animated && !skip) fade.animateTo(0f, tween(120)) else fade.snapTo(0f)
            fading = false
        }
    }
    Box(Modifier.fillMaxSize()) {
        Box(
            Modifier.fillMaxSize().then(
                if (waiting) {
                    Modifier.clearAndSetSemantics {
                    }
                } else {
                    Modifier
                }
            )
        ) {
            content()
        }
        // A finished/ready entry is immediately interactive, even during the short visual exit.
        if (waiting || fading) {
            val inputBlock = if (waiting) {
                Modifier.pointerInput(Unit) {
                    awaitPointerEventScope {
                        while (true) awaitPointerEvent().changes.forEach { it.consume() }
                    }
                }
            } else {
                Modifier
            }
            Box(
                Modifier.fillMaxSize()
                    .graphicsLayer { alpha = fade.value }
                    .background(Color.Black)
                    .then(inputBlock)
                    .clearAndSetSemantics {}
                    .testTag("launch.wordmark")
            ) {
                LaunchWordmark({ phase.value }, animated = animated)
            }
        }
    }
}
