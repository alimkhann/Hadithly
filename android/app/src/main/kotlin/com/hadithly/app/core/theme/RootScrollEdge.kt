package com.hadithly.app.core.theme

import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.BlurEffect
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.layer.CompositingStrategy
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.rememberGraphicsLayer
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import kotlin.math.ceil

/**
 * Scroll the foreground behind the status area without painting a dark bar over the scenery.
 * Reuse the dock's existing foreground recording; only three short edge strips are filtered
 * or composited. The rest of the viewport is drawn sharp, once, and remains interactive.
 */
@Composable
internal fun Modifier.rootTabScrollEdge(source: DockBackdrop?, topInset: Dp): Modifier {
    if (topInset <= 0.dp) return dockBackdropLayer(source)
    if (source == null) {
        // The same low-RAM, power-save, SDK and contrast policies as the floating dock:
        // preserve legibility without allocating a full-screen layer or changing the backdrop.
        return drawWithContent {
            clipRect(top = topInset.toPx().coerceAtMost(size.height)) {
                this@drawWithContent.drawContent()
            }
        }
    }
    val filtered = rememberGraphicsLayer()
    val softEdge = rememberGraphicsLayer()
    val sharpEdge = rememberGraphicsLayer()
    return onGloballyPositioned { source.position = it.positionInRoot() }.drawWithCache {
        val inset = topInset.toPx().coerceIn(0f, size.height)
        val band = (inset + 14.dp.toPx()).coerceAtMost(size.height)
        val radius = 7.dp.toPx()
        val width = ceil(size.width).toInt().coerceAtLeast(1)
        val strip = IntSize(width, ceil(band).toInt().coerceAtLeast(1))
        val sampleStrip = IntSize(width, ceil(band + radius * 2).toInt().coerceAtLeast(1))
        val statusEnd = if (band > 0f) inset / band else 1f
        // The crisp foreground returns at the edge; a soft ghost of the scrolling
        // content is visible in between, never a dark or tinted rectangle.
        val softMask = Brush.verticalGradient(
            0f to Color.Transparent,
            statusEnd * .40f to Color.Black.copy(alpha = .26f),
            statusEnd to Color.Black.copy(alpha = .46f),
            1f to Color.Transparent,
            startY = 0f,
            endY = band
        )
        val sharpMask = Brush.verticalGradient(
            0f to Color.Transparent,
            statusEnd * .55f to Color.Transparent,
            statusEnd to Color.Black.copy(alpha = .28f),
            1f to Color.Black,
            startY = 0f,
            endY = band
        )
        filtered.renderEffect = BlurEffect(radius, radius, TileMode.Clamp)
        filtered.clip = true
        softEdge.compositingStrategy = CompositingStrategy.Offscreen
        softEdge.clip = true
        sharpEdge.compositingStrategy = CompositingStrategy.Offscreen
        sharpEdge.clip = true
        onDrawWithContent {
            source.layer.record { this@onDrawWithContent.drawContent() }
            clipRect(top = band) { drawLayer(source.layer) }
            if (band > 0f && size.width > 0f) {
                filtered.record(size = sampleStrip) { drawLayer(source.layer) }
                softEdge.record(size = strip) {
                    drawLayer(filtered)
                    drawRect(softMask, blendMode = BlendMode.DstIn)
                }
                sharpEdge.record(size = strip) {
                    drawLayer(source.layer)
                    drawRect(sharpMask, blendMode = BlendMode.DstIn)
                }
                clipRect(bottom = band) {
                    drawLayer(softEdge)
                    drawLayer(sharpEdge)
                }
            }
        }
    }
}

/** Feather only the scrolling body when content has passed its top edge. The panel's
 * actual material remains visible; the fixed header and footer are outside this layer. */
@Composable
internal fun Modifier.floatingSheetScrollEdge(
    scroll: androidx.compose.foundation.ScrollState,
    fallbackColor: Color? = null
): Modifier {
    val source =
        rememberDockBackdrop() ?: return if (fallbackColor == null) {
            this
        } else {
            drawWithCache {
                val band = 20.dp.toPx().coerceAtMost(size.height)
                val mask = Brush.verticalGradient(
                    0f to fallbackColor,
                    .45f to fallbackColor.copy(alpha = .56f),
                    1f to Color.Transparent,
                    startY = 0f,
                    endY = band.coerceAtLeast(1f)
                )
                onDrawWithContent {
                    drawContent()
                    if (scroll.canScrollBackward &&
                        band > 0f
                    ) {
                        clipRect(bottom = band) { drawRect(mask) }
                    }
                }
            }
        }
    val soft = rememberGraphicsLayer()
    val masked = rememberGraphicsLayer()
    val crisp = rememberGraphicsLayer()
    return drawWithCache {
        val radius = 6.dp.toPx()
        val band = 20.dp.toPx().coerceAtMost(size.height)
        val strip =
            IntSize(ceil(size.width).toInt().coerceAtLeast(1), ceil(band).toInt().coerceAtLeast(1))
        val expanded = IntSize(strip.width, ceil(band + radius * 2).toInt().coerceAtLeast(1))
        val softMask = Brush.verticalGradient(
            0f to Color.Transparent,
            .30f to Color.Black.copy(alpha = .50f),
            1f to Color.Transparent,
            startY = 0f,
            endY = band
        )
        val crispMask = Brush.verticalGradient(
            0f to Color.Transparent,
            .35f to Color.Black.copy(alpha = .20f),
            1f to Color.Black,
            startY = 0f,
            endY = band
        )
        soft.renderEffect = BlurEffect(radius, radius, TileMode.Clamp)
        soft.clip = true
        masked.compositingStrategy = CompositingStrategy.Offscreen
        crisp.compositingStrategy = CompositingStrategy.Offscreen
        masked.clip = true
        crisp.clip = true
        onDrawWithContent {
            if (!scroll.canScrollBackward || band <= 0f || size.width <= 0f) {
                drawContent()
            } else {
                // Clip each layer to the scrolling viewport. Do not alter layout or gestures.
                source.layer.record { this@onDrawWithContent.drawContent() }
                clipRect(top = band) { drawLayer(source.layer) }
                soft.record(size = expanded) { drawLayer(source.layer) }
                masked.record(size = strip) {
                    drawLayer(soft)
                    drawRect(softMask, blendMode = BlendMode.DstIn)
                }
                crisp.record(size = strip) {
                    drawLayer(source.layer)
                    drawRect(crispMask, blendMode = BlendMode.DstIn)
                }
                clipRect(bottom = band) {
                    drawLayer(masked)
                    drawLayer(crisp)
                }
            }
        }
    }
}

internal fun settingsScrollEdgeAlpha(
    offsetPixels: Float,
    featherPixels: Float,
    motion: Boolean
): Float {
    if (!offsetPixels.isFinite() || !featherPixels.isFinite() || offsetPixels <= 0f ||
        featherPixels <= 0f
    ) {
        return 0f
    }
    val progress = (offsetPixels / featherPixels).coerceIn(0f, 1f)
    return .22f * if (motion) progress * progress * (3f - 2f * progress) else 1f
}

@Composable
internal fun Modifier.settingsTopScrollEdge(offsetPixels: () -> Float): Modifier {
    val tint = LocalHadithlyColors.current.background
    val motion = rememberMotionAllowed()
    return drawWithCache {
        val band = 24.dp.toPx().coerceAtMost(size.height)
        val brush = Brush.verticalGradient(
            0f to tint,
            .35f to tint.copy(alpha = .60f),
            1f to Color.Transparent,
            startY = 0f,
            endY = band.coerceAtLeast(1f)
        )
        onDrawWithContent {
            drawContent()
            val alpha = settingsScrollEdgeAlpha(offsetPixels(), band, motion)
            if (alpha > 0f) clipRect(bottom = band) { drawRect(brush, alpha = alpha) }
        }
    }
}
