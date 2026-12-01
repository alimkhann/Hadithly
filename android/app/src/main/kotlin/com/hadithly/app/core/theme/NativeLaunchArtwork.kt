package com.hadithly.app.core.theme

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearOutSlowInEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.MotionDurationScale
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.dp
import com.hadithly.app.R
import kotlin.math.roundToInt

@Composable
internal fun BoxScope.NativeLaunchArtwork(study: NativeLaunchStudy) {
    // Existing labels and controls take priority when they use more of the view.
    val canShowArtwork = LocalDensity.current.fontScale <= 1.5f
    val opacity = remember { Animatable(0f) }
    var visible by remember { mutableStateOf(false) }
    LaunchedEffect(study) {
        val scale = coroutineContext[MotionDurationScale]?.scaleFactor ?: 1f
        if (scale == 0f || !canShowArtwork) return@LaunchedEffect
        // Keep an optional accent short even if the system requests slower animations.
        val cap = scale.coerceAtLeast(1f)
        visible = true
        opacity.animateTo(0.34f, tween((140 / cap).roundToInt(), easing = LinearOutSlowInEasing))
        opacity.animateTo(0f, tween((300 / cap).roundToInt(), easing = FastOutSlowInEasing))
        visible = false
    }

    if (visible && canShowArtwork) {
        val drawable = when (study) {
            NativeLaunchStudy.QUIET_FOLD -> R.drawable.launch_quiet_fold
            NativeLaunchStudy.CONTOUR_POOL -> R.drawable.launch_contour_pool
            NativeLaunchStudy.SPLIT_LIGHT -> R.drawable.launch_split_light
        }
        Box(
            modifier = Modifier.matchParentSize().safeDrawingPadding(),
            contentAlignment = Alignment.TopEnd,
        ) {
            Image(
                painter = painterResource(drawable),
                contentDescription = null,
                colorFilter = ColorFilter.tint(LocalHadithlyColors.current.interactive),
                modifier = Modifier
                    .padding(top = 4.dp, end = 8.dp)
                    .size(112.dp)
                    .graphicsLayer { alpha = opacity.value },
            )
        }
    }
}
