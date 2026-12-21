package com.hadithly.app

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ShakeDetectorTest {
    @Test fun dictationPreservesTypedText() {
        org.junit.Assert.assertEquals("Test пример", appendDictation("Test", " пример "))
        org.junit.Assert.assertEquals("abc\nسلام", appendDictation("abc\n", "سلام"))
        org.junit.Assert.assertEquals(1000, appendDictation("x".repeat(995), "another word").length)
    }

    @Test fun requiresThreeDistinctPeaksInQuickSuccession() {
        val detector = ShakeDetector()
        fun peak(time: Long): Boolean {
            assertFalse(detector.shake(time - 20, 96f))
            return detector.shake(time, 900f)
        }
        assertFalse(peak(100))
        assertFalse(detector.shake(240, 950f))
        assertFalse(peak(310))
        assertFalse(peak(1000))
        assertFalse(peak(1140))
        assertTrue(peak(1300))
    }
}
