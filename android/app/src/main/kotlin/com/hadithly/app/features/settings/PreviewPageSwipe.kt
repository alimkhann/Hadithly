package com.hadithly.app.features.settings

import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.awaitHorizontalTouchSlopOrCancellation
import androidx.compose.foundation.gestures.horizontalDrag
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.systemGestures
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import kotlin.math.abs

internal fun previewSwipeStep(delta: Float, minimum: Float, rtl: Boolean): Int = when {
    abs(delta) < minimum -> 0
    (delta < 0f) != rtl -> 1
    else -> -1
}

/** Auxiliary swipe surface around a pager. Pager owns its own gestures, and
 * only a completed horizontal drag outside system-back edges changes page. */
@Composable
internal fun Modifier.previewPageSwipe(
    enabled: Boolean = true,
    ignoreVerticalRange: ClosedFloatingPointRange<Float>? = null,
    onStep: (Int) -> Unit
): Modifier {
    val currentStep by rememberUpdatedState(onStep)
    val density = LocalDensity.current
    val direction = LocalLayoutDirection.current
    val system = WindowInsets.systemGestures
    val minimumEdge = with(density) { 24.dp.toPx() }
    val left = maxOf(minimumEdge, system.getLeft(density, direction).toFloat())
    val right = maxOf(minimumEdge, system.getRight(density, direction).toFloat())
    val threshold = with(density) { 18.dp.toPx() }
    return pointerInput(enabled, left, right, threshold, direction, ignoreVerticalRange) {
        if (!enabled) return@pointerInput
        awaitEachGesture {
            val down = awaitFirstDown(requireUnconsumed = false)
            if (down.position.x < left || down.position.x > size.width - right ||
                ignoreVerticalRange?.contains(down.position.y) == true
            ) {
                return@awaitEachGesture
            }
            var delta = 0f
            val horizontal = awaitHorizontalTouchSlopOrCancellation(down.id) { change, beyondSlop ->
                delta = beyondSlop
                change.consume()
            } ?: return@awaitEachGesture
            val completed = horizontalDrag(horizontal.id) { change ->
                delta += change.positionChange().x
                change.consume()
            }
            if (completed) {
                val step = previewSwipeStep(delta, threshold, direction == LayoutDirection.Rtl)
                if (step != 0) currentStep(step)
            }
        }
    }
}
