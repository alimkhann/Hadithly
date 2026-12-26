package com.hadithly.app.features.activity

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ReadingTrendPreviewTest {
    @Test fun releaseCannotBeUnlockedByDebugPreference() {
        assertFalse(readingTrendVisible(true, false, false, ReadingTrendPreview.PLUS))
        assertTrue(readingTrendVisible(true, true, false, ReadingTrendPreview.FREE))
    }

    @Test fun localPreviewStillRequiresVerifiedActivityScope() {
        assertFalse(readingTrendVisible(false, true, true, ReadingTrendPreview.PLUS))
        assertTrue(readingTrendVisible(true, false, true, ReadingTrendPreview.PLUS))
        assertFalse(readingTrendVisible(true, true, true, ReadingTrendPreview.FREE))
        assertTrue(readingTrendVisible(true, true, true, ReadingTrendPreview.ACCOUNT))
        assertFalse(readingTrendVisible(true, false, true, ReadingTrendPreview.ACCOUNT))
    }
}
