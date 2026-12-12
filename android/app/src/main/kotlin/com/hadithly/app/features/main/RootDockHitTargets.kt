package com.hadithly.app.features.main

import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.util.VelocityTracker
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
        onTrack: (Float) -> Unit,
        onRelease: (Int, Float) -> Unit,
        onCommit: (Int) -> Unit
    ): Modifier = onPlaced {
        dock = it
    }.pointerInput(this@RootDockHitTargets, columns, cornerRadius) {
        val radiusPx = cornerRadius.toPx()
        awaitEachGesture {
            val down = awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
            // Start only on a measured tab. Outside gutters still belong to content.
            val startTab = tabAt(down.position, radiusPx) ?: return@awaitEachGesture
            val velocity = VelocityTracker()
            velocity.addPosition(down.uptimeMillis, down.position)
            val grabOffset = if (startTab == selected()) {
                (boundsFor(startTab)?.center?.x ?: down.position.x) - down.position.x
            } else {
                0f
            }
            var claimed = false
            var dragging = false
            var releaseTab = selected()
            var releaseVelocity = 0f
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
                    velocity.addPosition(change.uptimeMillis, change.position)
                    if (!change.pressed) {
                        if (claimed) change.consume()
                        if (dragging) {
                            releaseTab = tabAt(change.position, radiusPx) ?: selected()
                            releaseVelocity = velocity.calculateVelocity().x
                            if (releaseTab != selected()) onCommit(releaseTab)
                        }
                        break
                    }

                    val delta = change.position - down.position
                    if (!claimed && delta.getDistance() > viewConfiguration.touchSlop) {
                        claimed = true
                        // One row is horizontally scrubbed; two rows also allow vertical moves.
                        dragging = columns < cells.size || abs(delta.x) >= abs(delta.y)
                    }
                    if (claimed) {
                        // Cancel the child press before its Material tap finishes.
                        change.consume()
                        if (dragging) {
                            onPreview(tabAt(change.position, radiusPx))
                            if (columns == cells.size) onTrack(change.position.x + grabOffset)
                        }
                    }
                }
            } finally {
                if (dragging) {
                    if (columns == cells.size) onRelease(releaseTab, releaseVelocity)
                    onPreview(null)
                }
            }
        }
    }

    fun boundsFor(index: Int): Rect? {
        val parent = dock?.takeIf { it.isAttached } ?: return null
        val cell = cells.getOrNull(index)?.takeIf { it.isAttached } ?: return null
        return parent.localBoundingBoxOf(cell, clipBounds = true)
    }

    fun dockWidth(): Int = dock?.takeIf { it.isAttached }?.size?.width ?: 0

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
