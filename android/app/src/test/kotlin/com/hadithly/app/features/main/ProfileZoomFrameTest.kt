package com.hadithly.app.features.main

import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class ProfileZoomFrameTest {
    @Test fun matchesActualAvatarAtStartAndFullViewportAtEnd() {
        val viewport = Size(1080f, 2400f)
        val source = Rect(902f, 168f, 1034f, 300f)
        val start = profileZoomFrame(source, viewport, 0f, 66f)
        val end = profileZoomFrame(source, viewport, 1f, 66f)
        assertEquals(source, start.bounds)
        assertEquals(132f / 1080f, start.scale, .0001f)
        assertEquals(66f, start.radius, .0001f)
        assertEquals(Rect(0f, 0f, 1080f, 2400f), end.bounds)
        assertEquals(1f, end.scale, .0001f)
        assertEquals(0f, end.radius, .0001f)
        val mid = profileZoomFrame(source, viewport, .5f, 66f)
        assertEquals(mid.bounds.width / viewport.width, mid.scale, .0001f)
        assertTrue(mid.bounds.height <= viewport.height * mid.scale)
    }

    @Test fun respectsMirroredAnchorAndClampsStaleOrientation() {
        val viewport = Size(1080f, 2400f)
        val rtl = Rect(46f, 168f, 178f, 300f)
        assertEquals(rtl, profileZoomFrame(rtl, viewport, 0f, 66f).bounds)
        val resized = profileZoomFrame(
            Rect(900f, 100f, 1032f, 232f),
            Size(600f, 500f),
            0f,
            66f
        ).bounds
        assertTrue(resized.left >= 0 && resized.right <= 600f)
        assertTrue(resized.top >= 0 && resized.bottom <= 500f)
    }
}
