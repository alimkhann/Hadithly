package com.hadithly.app.core.theme

import android.app.ActivityManager
import android.os.Build
import android.provider.Settings
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.BlurEffect
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.layer.GraphicsLayer
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.rememberGraphicsLayer
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import kotlin.math.ceil

internal class DockBackdrop(val layer: GraphicsLayer) {
    var position by mutableStateOf<Offset?>(null)
}

@Composable
internal fun rememberStrongGlassContrast(): Boolean {
    val context = LocalContext.current
    return remember(context) {
        Settings.Secure.getInt(context.contentResolver, "high_text_contrast_enabled", 0) == 1
    }
}

@Composable
internal fun rememberDockBackdrop(): DockBackdrop? {
    val context = LocalContext.current
    val lowRam = remember(context) {
        context.getSystemService(ActivityManager::class.java)?.isLowRamDevice == true
    }
    if (Build.VERSION.SDK_INT < 31 || !LocalView.current.isHardwareAccelerated ||
        rememberStrongGlassContrast() || lowRam
    ) {
        return null
    }
    val layer = rememberGraphicsLayer()
    return remember(layer) { DockBackdrop(layer) }
}

internal fun Modifier.dockBackdropLayer(sample: DockBackdrop?): Modifier {
    if (sample == null) return this
    return onGloballyPositioned { sample.position = it.positionInRoot() }.drawWithContent {
        sample.layer.record { this@drawWithContent.drawContent() }
        drawLayer(sample.layer)
    }
}

@Composable
internal fun Modifier.dockGlass(shape: Shape, source: DockBackdrop?): Modifier {
    val colors = LocalHadithlyColors.current
    val clipped = clip(shape)
    if (rememberStrongGlassContrast()) return clipped.background(colors.surfaceElevated)
    val dark = colors.background.luminance() < .5f
    val rim = remember(dark) {
        Brush.linearGradient(
            listOf(
                Color.White.copy(alpha = if (dark) .31f else .75f),
                Color.White.copy(alpha = if (dark) .07f else .28f),
                Color.White.copy(alpha = if (dark) .19f else .56f)
            )
        )
    }
    val sheen = remember(dark) {
        Brush.verticalGradient(
            0f to Color.White.copy(alpha = if (dark) .135f else .22f),
            .45f to Color.White.copy(alpha = if (dark) .055f else .11f),
            1f to Color.White.copy(alpha = if (dark) .085f else .16f)
        )
    }
    val tint = colors.surface.copy(
        alpha = if (source == null) {
            .88f
        } else if (dark) {
            .55f
        } else {
            .68f
        }
    )
    if (source == null) return clipped.background(tint).background(sheen).border(.65.dp, rim, shape)
    val filtered = rememberGraphicsLayer()
    var dockPosition by remember { mutableStateOf<Offset?>(null) }
    return clipped
        .onGloballyPositioned { dockPosition = it.positionInRoot() }
        .drawWithCache {
            val radius = 8.dp.toPx()
            val pad = ceil(radius * 2f).toInt()
            val extent = IntSize(
                ceil(size.width).toInt() + pad * 2,
                ceil(size.height).toInt() + pad * 2
            )
            filtered.renderEffect = BlurEffect(radius, radius, TileMode.Clamp)
            onDrawWithContent {
                val sourcePosition = source.position
                val targetPosition = dockPosition
                if (sourcePosition != null && targetPosition != null &&
                    source.layer.size.width > 0
                ) {
                    val delta = sourcePosition - targetPosition
                    filtered.record(size = extent) {
                        translate(left = delta.x + pad, top = delta.y + pad) {
                            drawLayer(source.layer)
                        }
                    }
                    translate(left = -pad.toFloat(), top = -pad.toFloat()) {
                        drawLayer(filtered)
                    }
                }
                drawRect(tint)
                drawRect(sheen)
                drawContent()
            }
        }
        .border(.65.dp, rim, shape)
}
