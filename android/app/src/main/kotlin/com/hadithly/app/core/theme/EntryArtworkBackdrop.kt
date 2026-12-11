package com.hadithly.app.core.theme

import androidx.annotation.DrawableRes
import androidx.compose.animation.core.LinearEasing
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.res.imageResource
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import com.hadithly.app.R
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

@Composable
fun EntryArtworkBackdrop(modifier: Modifier = Modifier) {
    val colors = LocalHadithlyColors.current
    Box(
        modifier.fillMaxSize().background(colors.background).drawBehind {
            drawRect(
                Brush.radialGradient(
                    listOf(colors.textPrimary.copy(alpha = .09f), Color.Transparent),
                    center = Offset(size.width * .5f, 0f),
                    radius = 360.dp.toPx()
                )
            )
        }
    )
}

@Composable
fun EntryObject(@DrawableRes resource: Int, height: Dp) {
    val motion = rememberMotionAllowed()
    val entrance = remember { Animatable(if (motion) 0f else 1f) }
    LaunchedEffect(motion) {
        if (motion) entrance.animateTo(1f, tween(360)) else entrance.snapTo(1f)
    }
    Image(
        painterResource(resource),
        contentDescription = null,
        modifier = Modifier.fillMaxWidth().height(height).graphicsLayer {
            alpha = entrance.value
            scaleX = .92f + .08f * entrance.value
            scaleY = scaleX
        }
    )
}

@Composable
fun OpeningBook(modifier: Modifier = Modifier) {
    val motion = rememberMotionAllowed()
    val atlas = ImageBitmap.imageResource(R.drawable.entry_account)
    val tile = IntSize(atlas.width / 6, atlas.height / 6)
    val frame = remember { Animatable(if (motion) 0f else 35f) }
    LaunchedEffect(motion) {
        if (motion) frame.animateTo(35f, tween(1460, easing = LinearEasing)) else frame.snapTo(35f)
    }
    Canvas(modifier.aspectRatio(1.6f)) {
        val index = frame.value.toInt().coerceIn(0, 35)
        drawImage(
            image = atlas,
            srcOffset = IntOffset(index % 6 * tile.width, index / 6 * tile.height),
            srcSize = tile,
            dstSize = IntSize(size.width.toInt(), size.height.toInt())
        )
    }
}
