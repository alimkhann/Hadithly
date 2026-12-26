package com.hadithly.app.core.theme

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class SettingsTopScrollEdgeTest {
    @Test
    fun featherIsReversibleBoundedAndAbsentAtRest() {
        assertEquals(0f, settingsScrollEdgeAlpha(0f, 24f, true), 0f)
        assertEquals(0f, settingsScrollEdgeAlpha(-10f, 24f, true), 0f)
        val first = settingsScrollEdgeAlpha(6f, 24f, true)
        val middle = settingsScrollEdgeAlpha(12f, 24f, true)
        val full = settingsScrollEdgeAlpha(24f, 24f, true)
        assertTrue(first > 0f && first < middle && middle < full)
        assertEquals(.11f, middle, .0001f)
        assertEquals(.22f, full, .0001f)
        assertEquals(full, settingsScrollEdgeAlpha(10000f, 24f, true), .0001f)
        assertEquals(first, settingsScrollEdgeAlpha(6f, 24f, true), .0001f)
    }

    @Test
    fun reducedMotionNeverMovesTheEdgeAndInvalidGeometryStaysClear() {
        assertEquals(0f, settingsScrollEdgeAlpha(0f, 24f, false), 0f)
        assertEquals(.22f, settingsScrollEdgeAlpha(1f, 24f, false), .0001f)
        assertEquals(0f, settingsScrollEdgeAlpha(Float.NaN, 24f, true), 0f)
        assertEquals(0f, settingsScrollEdgeAlpha(24f, 0f, true), 0f)
    }
}
