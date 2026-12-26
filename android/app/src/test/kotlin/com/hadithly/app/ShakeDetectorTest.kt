package com.hadithly.app

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ShakeDetectorTest {
    @Test fun generalFeedbackIsTextOnlyAndBounded() {
        assertFalse(FeedbackAttachment<String>(FeedbackEntry.Manual).capturesWindow)
        assertEquals("Idea\n\nMessage", manualFeedbackMessage(" Idea ", " Message "))
        assertNull(manualFeedbackMessage("", "Message"))
        assertNull(manualFeedbackMessage("A\nB", "Message"))
        assertNull(manualFeedbackMessage("a".repeat(121), "Message"))
        assertEquals(2000, manualFeedbackMessage("a", "b".repeat(1997))?.length)
        assertNull(manualFeedbackMessage("a", "b".repeat(1998)))
        assertEquals("A\n\nB\r\nC\tD", manualFeedbackMessage("A", "B\r\nC\tD"))
        assertNull(manualFeedbackMessage("A", "B\u000bC"))
        assertNull(manualFeedbackMessage("A", "B\u000b"))
        assertNull(manualFeedbackMessage("A", "B\u007f"))
        assertNull(manualFeedbackMessage("A\t", "B"))
        assertNull(manualFeedbackMessage("A\uD800", "B"))
        assertNull(manualFeedbackMessage("A", "B\uDC00"))
        assertNull(manualFeedbackMessage("A", "B\uD800C"))
        assertEquals("😀\n\n😀", manualFeedbackMessage("😀", "😀"))
    }

    @Test fun onlyShakeRequestsWindowCapture() {
        val manual = FeedbackAttachment<String>(FeedbackEntry.Settings)
        assertFalse(manual.capturesWindow)
        assertTrue(manual.items.isEmpty())
        assertTrue(FeedbackAttachment<String>(FeedbackEntry.Shake).capturesWindow)
    }

    @Test fun selectionCannotCrossDraftOrRemoval() {
        val first = FeedbackAttachment<String>(FeedbackEntry.Settings)
        val old = first.begin()
        first.clear()
        first.finish(old, "late")
        assertTrue(first.items.isEmpty())
        val reopened = FeedbackAttachment<String>(FeedbackEntry.Settings)
        val current = reopened.begin()
        reopened.finish(old, "previous draft")
        assertTrue(reopened.items.isEmpty())
        reopened.finish(current, "chosen")
        assertTrue(reopened.items == listOf("chosen"))
        reopened.clear()
        reopened.finish(current, "removed")
        assertTrue(reopened.items.isEmpty())
        reopened.finish(reopened.begin(), null)
        assertTrue(reopened.failed)
        reopened.clear()
        assertFalse(reopened.failed)
    }

    @Test fun lateSelectionsAreDiscardedAndCancellationPreservesExistingMedia() {
        val discarded = mutableListOf<String>()
        val draft = FeedbackAttachment(FeedbackEntry.Settings, discarded::add)
        draft.finish(draft.begin(), "first")
        val cancelled = draft.begin()
        draft.cancel(cancelled)
        assertTrue(draft.items == listOf("first"))
        draft.finish(cancelled, "late")
        assertTrue(discarded == listOf("late"))
        draft.finish(draft.begin(), "second")
        assertTrue(draft.items == listOf("first", "second"))
        draft.clear()
        assertTrue(discarded == listOf("late", "first", "second"))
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
        org.junit.Assert.assertEquals(
            2000,
            appendDictation("x".repeat(1995), "another word").length
        )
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
