package com.hadithly.app.features.reader

import androidx.compose.ui.geometry.Offset
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs

class ReaderCurlMeshTest {
    @Test fun fingerCorrectionSettlesContinuouslyInBothDirections() {
        assertEquals(35f, curlDragMagnitude(100f, .33f, true, 35f, true, null), .001f)
        assertEquals(35f, curlDragMagnitude(100f, .33f, true, 35f, false, .33f), .001f)
        assertEquals(0f, curlDragMagnitude(100f, 0f, true, 35f, false, .33f), .001f)
        assertEquals(100f, curlDragMagnitude(100f, 1f, true, 35f, false, .33f), .001f)
        assertEquals(65f, curlDragMagnitude(100f, .67f, false, -35f, true, null), .001f)
        assertEquals(65f, curlDragMagnitude(100f, .67f, false, -35f, false, -.33f), .001f)
        assertEquals(0f, curlDragMagnitude(100f, 0f, false, -35f, false, -.33f), .001f)
        assertEquals(100f, curlDragMagnitude(100f, 1f, false, -35f, false, -.33f), .001f)
    }

    @Test fun verticalFingerDisplacementSettlesContinuouslyInBothDirections() {
        for ((movingForward, release, amount) in listOf(Triple(true, .33f, .33f), Triple(false, -.33f, .67f))) {
            assertEquals(-24f, curlDragVertical(-24f, amount, movingForward, true, null), .001f)
            assertEquals(-24f, curlDragVertical(-24f, amount, movingForward, false, release), .001f)
            assertEquals(0f, curlDragVertical(-24f, 0f, movingForward, false, release), .001f)
            assertEquals(0f, curlDragVertical(-24f, 1f, movingForward, false, release), .001f)
            assertEquals(-12f, curlDragVertical(-24f, amount / 2f, movingForward, false, release), .001f)
            assertEquals(-12f, curlDragVertical(-24f, (1f + amount) / 2f, movingForward, false, release), .001f)
        }
    }

    @Test fun liftedCornerTracksTheDraggedEdge() {
        for (start in listOf(Offset(100f, 0f), Offset(100f, 200f), Offset(0f, 0f), Offset(0f, 200f))) {
            for (magnitude in listOf(8f, 40f, 90f)) {
                val drag = Offset(if (start.x == 0f) magnitude else -magnitude, if (start.y == 0f) magnitude * .25f else -magnitude * .25f)
                val actual = projectCurlBackPoint(start, 100f, 200f, start, drag)
                assertEquals(start.x + drag.x, actual.x, .01f)
                assertEquals(start.y + drag.y, actual.y, .01f)
            }
        }
    }

    @Test fun cornerCurlTapersAndMirrorsAcrossThePage() {
        fun mesh(startY: Float) = FloatArray(33 * 25 * 2).also {
            fillCurlVertices(it, 100f, 200f, Offset(100f, startY), Offset(-50f, 0f))
        }
        fun x(vertices: FloatArray, row: Int) = vertices[(row * 33 + 28) * 2]
        val top = mesh(0f)
        val bottom = mesh(200f)
        val middle = mesh(100f)
        assertTrue("A corner fold must vary along the page", abs(x(top, 0) - x(top, 24)) > 1f)
        assertEquals(x(top, 0), x(bottom, 24), 0.01f)
        assertEquals(x(top, 24), x(bottom, 0), 0.01f)
        assertEquals(x(middle, 0), x(middle, 24), 0.01f)
    }

    @Test fun frontFacingMeshDoesNotFoldBackOverItself() {
        for ((start, drag) in listOf(Offset(100f, 100f) to Offset(-50f, 0f), Offset(0f, 100f) to Offset(50f, 0f))) {
            val vertices = FloatArray(33 * 25 * 2)
            fillCurlVertices(vertices, 100f, 200f, start, drag)
            val row = 12 * 33 * 2
            for (column in 1..32) {
                val previous = vertices[row + (column - 1) * 2]
                val current = vertices[row + column * 2]
                assertTrue("Front-facing mesh must not reverse direction", current + 0.01f >= previous)
            }
            assertTrue(vertices.all { it.isFinite() })
        }
    }

    @Test fun diagonalCornerCurlKeepsFrontMeshOriented() {
        val gestures = buildList {
            for (x in listOf(0f, 100f)) for (y in listOf(0f, 40f, 100f, 160f, 200f)) {
                for (distance in listOf(5f, 20f, 40f, 90f)) for (slope in listOf(-.6f, 0f, .6f)) {
                    add(Offset(x, y) to Offset(if (x == 0f) distance else -distance, distance * slope))
                }
            }
        }
        for ((start, drag) in gestures) {
            val vertices = FloatArray(33 * 25 * 2)
            fillCurlVertices(vertices, 100f, 200f, start, drag)
            fun point(row: Int, column: Int): Offset {
                val index = (row * 33 + column) * 2
                return Offset(vertices[index], vertices[index + 1])
            }
            fun area(a: Offset, b: Offset, c: Offset) =
                (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
            for (row in 0 until 24) for (column in 0 until 32) {
                val a = point(row, column)
                val b = point(row, column + 1)
                val c = point(row + 1, column)
                val d = point(row + 1, column + 1)
                for (value in listOf(area(a, b, c), area(b, d, c))) {
                    assertTrue("Front mesh must not turn inside out: $value at $start $drag row=$row column=$column", value >= -0.01f)
                }
            }
        }
    }
}
