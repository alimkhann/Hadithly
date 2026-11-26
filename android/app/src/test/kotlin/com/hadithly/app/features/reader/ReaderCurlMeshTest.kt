package com.hadithly.app.features.reader

import androidx.compose.ui.geometry.Offset
import org.junit.Assert.assertTrue
import org.junit.Test

class ReaderCurlMeshTest {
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
}
