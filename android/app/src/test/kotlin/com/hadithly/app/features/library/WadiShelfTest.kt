package com.hadithly.app.features.library

import kotlin.math.abs
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class WadiShelfTest {
    @Test
    fun hardbackUsesIndexedSolidsAndCurvedSpine() {
        val mesh = BookMesh()
        assertEquals(232, mesh.vertices.remaining() / 8)
        assertEquals(100, mesh.indices.remaining() / 3)
        while (mesh.indices.hasRemaining()) assertTrue(mesh.indices.get().toInt() in 0..231)
    }

    @Test
    fun catalogWrapDoesNotMoveTheScene() {
        for (step in -700..700) {
            val cursor = step / 100f
            for (book in -9..9) {
                val x = ShelfPose.center(book, cursor)
                assertEquals(x, ShelfPose.center(book + 7, cursor + 7), .0001f)
                assertEquals(ShelfPose.wrap(book, 7), ShelfPose.wrap(book + 7, 7))
                val next = ShelfPose.center(book + 1, cursor)
                val extents =
                    (ShelfPose.span(book - cursor) + ShelfPose.span(book + 1 - cursor)) * .5f
                assertTrue(abs(next - x - extents - ShelfPose.GAP) < .0001f)
            }
        }
    }

    @Test
    fun draggingPastAThirdOfABookNeverSnapsBack() {
        for (start in -14..14) {
            assertEquals(start + 1, ShelfPose.settle(start.toFloat(), start + .38f, -.3f))
            assertEquals(start - 1, ShelfPose.settle(start.toFloat(), start - .38f, .3f))
            assertEquals(start + 1, ShelfPose.settle(start.toFloat(), start + 1.28f, 0f))
        }
        assertEquals(6, ShelfPose.wrap(-1, 7))
        assertEquals(0, ShelfPose.wrap(7, 7))
    }
}
