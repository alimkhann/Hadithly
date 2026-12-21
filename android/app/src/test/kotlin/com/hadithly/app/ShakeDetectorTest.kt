package com.hadithly.app

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ShakeDetectorTest {
    @Test fun onlyShakeRequestsWindowCapture() {
        val manual = FeedbackAttachment<String>(FeedbackEntry.Settings)
        assertFalse(manual.capturesWindow)
        assertTrue(manual.image == null)
        assertTrue(FeedbackAttachment<String>(FeedbackEntry.Shake).capturesWindow)
    }

    @Test fun selectionCannotCrossDraftOrRemoval() {
        val first = FeedbackAttachment<String>(FeedbackEntry.Settings)
        val old = first.begin()
        first.clear()
        first.finish(old, "late")
        assertTrue(first.image == null)
        val reopened = FeedbackAttachment<String>(FeedbackEntry.Settings)
        val current = reopened.begin()
        reopened.finish(old, "previous draft")
        assertTrue(reopened.image == null)
        reopened.finish(current, "chosen")
        assertTrue(reopened.image == "chosen")
        reopened.clear()
        reopened.finish(current, "removed")
        assertTrue(reopened.image == null)
        reopened.finish(reopened.begin(), null)
        assertTrue(reopened.failed)
        reopened.clear()
        assertFalse(reopened.failed)
    }

    @Test fun samplingBoundsBothAxesAndRejectsInvalidDimensions() {
        for ((width, height) in listOf(2048 to 2048, 4097 to 2300, 1170 to 2532)) {
            val sample = feedbackSampleSize(width, height)
            assertTrue(maxOf(width, height) <= 2048 * sample)
        }
        assertTrue(runCatching { feedbackSampleSize(0, 200) }.isFailure)
        assertTrue(runCatching { feedbackSampleSize(Int.MAX_VALUE, 12) }.isFailure)
    }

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
