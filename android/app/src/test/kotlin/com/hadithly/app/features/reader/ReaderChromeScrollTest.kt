package com.hadithly.app.features.reader

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ReaderChromeScrollTest {
    @Test fun consumesDirectionalDistanceBeforeChangingChrome() {
        val scroll = ReaderChromeScroll()
        assertNull(scroll.observe(-18f, true))
        assertNull(scroll.observe(3f, true))
        assertNull(scroll.observe(-18f, true))
        assertEquals(false, scroll.observe(-15f, true))
        assertNull(scroll.observe(-90f, false))
        assertNull(scroll.observe(14f, false))
        assertEquals(true, scroll.observe(18f, false))
    }

    @Test fun bounceHorizontalAndNewGestureCannotCarryThreshold() {
        val scroll = ReaderChromeScroll()
        assertNull(scroll.observe(0f, true))
        assertNull(scroll.observe(Float.NaN, true))
        assertNull(scroll.observe(-25f, true))
        scroll.reset()
        assertNull(scroll.observe(-25f, true))
        assertNull(scroll.observe(0f, true))
        assertEquals(false, scroll.observe(-8f, true))
    }
}
