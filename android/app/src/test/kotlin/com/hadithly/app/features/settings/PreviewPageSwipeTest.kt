package com.hadithly.app.features.settings

import org.junit.Assert.assertEquals
import org.junit.Test

class PreviewPageSwipeTest {
    @Test fun horizontalSwipesRespectDirectionAndThreshold() {
        assertEquals(0, previewSwipeStep(0f, 18f, false))
        assertEquals(0, previewSwipeStep(-17f, 18f, false))
        assertEquals(0, previewSwipeStep(17f, 18f, true))
        assertEquals(1, previewSwipeStep(-30f, 18f, false))
        assertEquals(-1, previewSwipeStep(30f, 18f, false))
        assertEquals(-1, previewSwipeStep(-30f, 18f, true))
        assertEquals(1, previewSwipeStep(30f, 18f, true))
    }

    @Test fun iconPagerLeavesGestureEdgesAndAUsableCenteredViewport() {
        assertEquals(20f, iconPagerEdgeInset(360f, 0f))
        assertEquals(24f, iconPagerEdgeInset(360f, 24f))
        assertEquals(43.2f, iconPagerEdgeInset(240f, 100f), .01f)
        val width = 360f
        val edge = iconPagerEdgeInset(width, 24f)
        assertEquals(width / 2, edge + (width - edge * 2) / 2)
    }
}
