package com.hadithly.app.core.theme

import androidx.annotation.DrawableRes
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.res.imageResource
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import com.hadithly.app.R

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

@Composable
fun Modifier.insetPanel(selected: Boolean = false): Modifier {
    val colors = LocalHadithlyColors.current
    val edge = Brush.verticalGradient(
        listOf(
            colors.textPrimary.copy(alpha = if (selected) .6f else .14f),
            colors.textPrimary.copy(alpha = if (selected) .35f else .04f)
        )
    )
    return clip(ChromeShapes.panel)
        .background(if (selected) colors.surfaceElevated else colors.surface)
        .border(1.dp, edge, ChromeShapes.panel)
}

@Composable
fun PrimaryAction(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    busy: Boolean = false
) {
    val colors = LocalHadithlyColors.current
    val interactions =
        remember { androidx.compose.foundation.interaction.MutableInteractionSource() }
    val pressed by interactions.collectIsPressedAsState()
    val motion = rememberMotionAllowed()
    val scale by androidx.compose.animation.core.animateFloatAsState(
        if (pressed && motion) .984f else 1f,
        animationSpec = tween(140),
        label = "button press"
    )
    val surface = if (enabled || busy) colors.interactive else colors.surfaceElevated
    val ink = if (enabled || busy) colors.onInteractive else colors.textSecondary
    val shade = Brush.verticalGradient(
        listOf(
            androidx.compose.ui.graphics.lerp(surface, Color.White, .12f),
            surface,
            androidx.compose.ui.graphics.lerp(surface, Color.Black, if (pressed) .04f else .12f)
        )
    )
    val edge = Brush.verticalGradient(
        listOf(Color.White.copy(alpha = .3f), Color.Black.copy(alpha = .12f))
    )
    androidx.compose.material3.Button(
        onClick = onClick,
        enabled = enabled && !busy,
        interactionSource = interactions,
        shape = ChromeShapes.control,
        colors = androidx.compose.material3.ButtonDefaults.buttonColors(
            containerColor = Color.Transparent,
            contentColor = ink,
            disabledContainerColor = Color.Transparent,
            disabledContentColor = ink
        ),
        modifier = modifier.fillMaxWidth().heightIn(min = 54.dp).graphicsLayer {
            scaleX = scale
            scaleY = scale
            shadowElevation = if (pressed) 1.dp.toPx() else 3.dp.toPx()
            shape = ChromeShapes.control
        }.background(shade, ChromeShapes.control).border(1.dp, edge, ChromeShapes.control)
    ) {
        if (busy) {
            androidx.compose.material3.CircularProgressIndicator(
                Modifier.size(22.dp),
                color = ink,
                strokeWidth = 2.dp
            )
        } else {
            androidx.compose.material3.Text(
                text,
                style = androidx.compose.material3.MaterialTheme.typography.titleMedium,
                color = ink
            )
        }
    }
}
