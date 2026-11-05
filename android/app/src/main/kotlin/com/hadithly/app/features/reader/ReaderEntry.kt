package com.hadithly.app.features.reader

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.lerp
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.hideFromAccessibility
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModelStore
import androidx.lifecycle.ViewModelStoreOwner
import androidx.lifecycle.viewmodel.compose.LocalViewModelStoreOwner
import com.hadithly.app.core.theme.InterfaceMotion
import com.hadithly.app.core.theme.rememberMotionAllowed
import com.hadithly.app.features.main.ReaderOpenTarget

data class ReaderEntryOrigin(val bounds: Rect, val cornerRadius: Dp)

internal class ReaderCardOrigin(private val cornerRadius: Dp) {
    private var coordinates: LayoutCoordinates? = null
    val modifier = Modifier.onGloballyPositioned { coordinates = it }

    fun capture(): ReaderEntryOrigin? =
        coordinates?.takeIf { it.isAttached }?.boundsInRoot()
            ?.takeUnless { it.isEmpty }?.let { ReaderEntryOrigin(it, cornerRadius) }
}

@Composable
internal fun rememberReaderCardOrigin(cornerRadius: Dp = 16.dp): ReaderCardOrigin =
    remember(cornerRadius) { ReaderCardOrigin(cornerRadius) }

internal fun Modifier.readerEntryBackdrop(covered: Boolean): Modifier =
    if (covered) clearAndSetSemantics { hideFromAccessibility() } else this

@Composable
internal fun ReaderEntry(target: ReaderOpenTarget, onClose: () -> Unit, onOpenSaved: () -> Unit = {}) {
    key(target.instanceKey) {
        val owner = remember { object : ViewModelStoreOwner { override val viewModelStore = ViewModelStore() } }
        DisposableEffect(owner) { onDispose { owner.viewModelStore.clear() } }
        val motionAllowed = rememberMotionAllowed()
        val origin = target.entryOrigin
        val progress = remember { Animatable(0f) }
        LaunchedEffect(motionAllowed) {
            if (motionAllowed) {
                progress.animateTo(1f, tween(if (origin == null) InterfaceMotion.QUICK else InterfaceMotion.STEP))
            } else {
                progress.snapTo(1f)
            }
        }

        var position by remember { mutableStateOf(Offset.Zero) }
        val motion = if (!motionAllowed) {
            Modifier
        } else if (origin == null) {
            Modifier.graphicsLayer { alpha = progress.value }
        } else {
            Modifier.onGloballyPositioned { position = it.positionInRoot() }
                .graphicsLayer { alpha = (progress.value / 0.3f).coerceAtMost(1f) }
                .drawWithContent {
                    val fraction = progress.value
                    if (fraction == 1f) {
                        drawContent()
                    } else {
                        val full = Rect(Offset.Zero, size)
                        val frame = lerp(origin.bounds.translate(-position), full, fraction)
                        val corner = CornerRadius(origin.cornerRadius.toPx() * (1f - fraction))
                        val path = Path().apply { addRoundRect(RoundRect(frame, corner)) }
                        val offset = frame.center - full.center
                        clipPath(path) {
                            translate(offset.x, offset.y) { this@drawWithContent.drawContent() }
                        }
                    }
                }
        }
        Box(Modifier.fillMaxSize().then(motion).pointerInput(Unit) {
            // Keep taps in the reader's layer while its visible bounds are expanding.
            awaitPointerEventScope { while (true) awaitPointerEvent() }
        }) {
            CompositionLocalProvider(LocalViewModelStoreOwner provides owner) {
                ReaderScreen(
                    collectionSlug = target.slug,
                    collectionName = target.name,
                    openVolumeId = target.volumeId,
                    openHadithNumber = target.hadithNumber,
                    openPosition = target.position,
                    targetSource = target.source,
                    instanceKey = target.instanceKey,
                    onClose = onClose,
                    onOpenSaved = onOpenSaved,
                )
            }
        }
    }
}
