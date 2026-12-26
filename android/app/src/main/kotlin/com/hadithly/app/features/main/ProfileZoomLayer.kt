package com.hadithly.app.features.main

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.LifecycleOwner
import androidx.lifecycle.LifecycleRegistry
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.hadithly.app.features.reader.ReaderEntryOrigin
import com.hadithly.app.features.reader.readerEntryBackdrop
import kotlin.math.min
import kotlin.math.sin

/** The page keeps its measured layout and aspect ratio throughout the matched zoom. */
internal data class ProfileZoomFrame(val bounds: Rect, val scale: Float, val radius: Float)

internal fun profileZoomFrame(
    source: Rect,
    viewport: Size,
    progress: Float,
    cornerRadius: Float
): ProfileZoomFrame {
    val f = progress.coerceIn(0f, 1f)
    fun mix(a: Float, b: Float) = a + (b - a) * f
    // Layout can change while the profile is open. Keep a fallback source
    // inside the current viewport if the avatar is not yet remeasured.
    val safeWidth = source.width.coerceIn(1f, viewport.width.coerceAtLeast(1f))
    val safeHeight = source.height.coerceIn(1f, viewport.height.coerceAtLeast(1f))
    val left = source.left.coerceIn(0f, (viewport.width - safeWidth).coerceAtLeast(0f))
    val top = source.top.coerceIn(0f, (viewport.height - safeHeight).coerceAtLeast(0f))
    val frame = Rect(
        mix(left, 0f),
        mix(top, 0f),
        mix(left + safeWidth, viewport.width),
        mix(top + safeHeight, viewport.height)
    )
    val scale = (frame.width / viewport.width.coerceAtLeast(1f)).coerceIn(.001f, 1f)
    // Maintain the rounded, physical card silhouette during the middle of
    // the zoom, then merge it into the full viewport near the end.
    val final = ((f - .78f) / .22f).coerceIn(0f, 1f)
    val rounded =
        cornerRadius * (1f + .55f * sin(f * kotlin.math.PI).toFloat()) *
            (1f - final * final * (3f - 2f * final))
    val corner = min(rounded, min(frame.width, frame.height) / 2f).coerceAtLeast(0f)
    return ProfileZoomFrame(frame, scale, if (f >= 1f) 0f else corner)
}

@Composable
internal fun ProfileZoomLayer(
    origin: ReaderEntryOrigin?,
    progress: () -> Float,
    motion: Boolean,
    acceptingInput: Boolean,
    coveredByReader: Boolean,
    content: @Composable () -> Unit
) {
    var root by remember { mutableStateOf(Offset.Zero) }
    Box(
        Modifier.fillMaxSize().drawWithContent {
            if (motion && progress() < 1f) drawRect(Color.Black.copy(alpha = .12f * progress()))
            drawContent()
        }
    ) {
        val transition = when {
            !motion -> Modifier
            origin == null -> Modifier.graphicsLayer { alpha = progress() }
            else -> Modifier.onGloballyPositioned { root = it.positionInRoot() }
                .graphicsLayer { alpha = (progress() / .22f).coerceIn(0f, 1f) }
                .drawWithContent {
                    val f = progress()
                    if (f >= 1f || size.width <= 0f || size.height <= 0f) {
                        drawContent()
                    } else {
                        val frame =
                            profileZoomFrame(
                                origin.bounds.translate(-root),
                                size,
                                f,
                                origin.cornerRadius.toPx()
                            )
                        val clip = Path().apply {
                            addRoundRect(RoundRect(frame.bounds, CornerRadius(frame.radius)))
                        }
                        clipPath(clip) {
                            translate(frame.bounds.left, frame.bounds.top) {
                                scale(frame.scale, frame.scale, pivot = Offset.Zero) {
                                    this@drawWithContent.drawContent()
                                }
                            }
                        }
                    }
                }
        }
        Box(
            Modifier.fillMaxSize().then(transition)
                .readerEntryBackdrop(coveredByReader || !acceptingInput)
                .then(
                    if (acceptingInput) {
                        Modifier
                    } else {
                        Modifier.pointerInput(Unit) {
                            awaitPointerEventScope {
                                while (true) {
                                    awaitPointerEvent(PointerEventPass.Initial).changes.forEach {
                                        it.consume()
                                    }
                                }
                            }
                        }
                    }
                )
        ) { content() }
    }
}

/** Retain Home's measured scroll/content, but pause its lifecycle-scoped flows
 * and animation clocks whenever the actual Profile route covers it. */
@Composable
internal fun ProfileCoveredHomeLifecycle(visible: Boolean, content: @Composable () -> Unit) {
    val parent = LocalLifecycleOwner.current
    val child = remember(parent) {
        object : LifecycleOwner {
            val registry = LifecycleRegistry(this).apply { currentState = Lifecycle.State.CREATED }
            override val lifecycle: Lifecycle get() = registry
        }
    }
    val latestVisible by androidx.compose.runtime.rememberUpdatedState(visible)
    fun sync() {
        val parentState = parent.lifecycle.currentState
        if (child.registry.currentState == Lifecycle.State.DESTROYED) return
        val target = when {
            parentState == Lifecycle.State.DESTROYED -> Lifecycle.State.DESTROYED
            !latestVisible || parentState < Lifecycle.State.CREATED -> Lifecycle.State.CREATED
            else -> parentState
        }
        if (child.registry.currentState != target) child.registry.currentState = target
    }
    DisposableEffect(parent, child) {
        val observer = LifecycleEventObserver { _, _ -> sync() }
        parent.lifecycle.addObserver(observer)
        sync()
        onDispose {
            parent.lifecycle.removeObserver(observer)
            if (child.registry.currentState !=
                Lifecycle.State.DESTROYED
            ) {
                child.registry.currentState = Lifecycle.State.DESTROYED
            }
        }
    }
    SideEffect { sync() }
    CompositionLocalProvider(LocalLifecycleOwner provides child, content = content)
}
