package com.hadithly.app.features.main

import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.onPlaced
import androidx.compose.ui.unit.Dp
import kotlin.math.abs
import kotlin.math.min

/** Store coordinates, not snapshot state, and read actual hit regions only on pointer events. */
internal class RootDockHitTargets(count: Int) {
    private var dock: LayoutCoordinates? = null
    private val cells = arrayOfNulls<LayoutCoordinates>(count)

    fun Modifier.recordTab(index: Int): Modifier = onPlaced { cells[index] = it }

    fun Modifier.rootTabDrag(
        columns: Int,
        cornerRadius: Dp,
        selected: () -> Int,
        onPreview: (Int?) -> Unit,
        onCommit: (Int) -> Unit
    ): Modifier = onPlaced {
        dock = it
    }.pointerInput(this@RootDockHitTargets, columns, cornerRadius) {
        val radiusPx = cornerRadius.toPx()
        awaitEachGesture {
            val down = awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
            // Start only on a measured tab. Outside gutters still belong to content.
            if (tabAt(down.position, radiusPx) == null) return@awaitEachGesture
            var claimed = false
            var dragging = false
            try {
                while (true) {
                    val event = awaitPointerEvent(PointerEventPass.Initial)
                    val change = event.changes.firstOrNull { it.id == down.id } ?: break
                    if (change.isConsumed) break
                    if (event.changes.any { it.id != down.id && it.pressed }) {
                        // A second pointer cancels both scrubbing and the pending tap.
                        change.consume()
                        break
                    }
                    if (!change.pressed) {
                        if (claimed) change.consume()
                        if (dragging) {
                            tabAt(change.position, radiusPx)?.takeIf {
                                it != selected()
                            }?.let(onCommit)
                        }
                        break
                    }

                    val delta = change.position - down.position
                    if (!claimed && delta.getDistance() > viewConfiguration.touchSlop) {
                        claimed = true
                        // One row is horizontally scrubbed; two rows also allow vertical moves.
                        dragging = columns == 2 || abs(delta.x) >= abs(delta.y)
                    }
                    if (claimed) {
                        // Cancel the child press before its Material tap finishes.
                        change.consume()
                        if (dragging) onPreview(tabAt(change.position, radiusPx))
                    }
                }
            } finally {
                if (dragging) onPreview(null)
            }
        }
    }

    private fun tabAt(position: Offset, radiusPx: Float): Int? {
        val parent = dock?.takeIf { it.isAttached } ?: return null
        if (position.x < 0 || position.y < 0 ||
            position.x >= parent.size.width || position.y >= parent.size.height
        ) {
            return null
        }
        // Reject the transparent corners of the same shaped shelf, not just its bounding box.
        val radius = min(radiusPx, min(parent.size.width, parent.size.height) / 2f)
        val dx = (radius - min(position.x, parent.size.width - position.x)).coerceAtLeast(0f)
        val dy = (radius - min(position.y, parent.size.height - position.y)).coerceAtLeast(0f)
        if (dx * dx + dy * dy > radius * radius) return null
        return cells.indexOfFirst { cell ->
            cell != null && cell.isAttached &&
                parent.localBoundingBoxOf(cell, clipBounds = true).contains(position)
        }.takeIf { it >= 0 }
    }
}
