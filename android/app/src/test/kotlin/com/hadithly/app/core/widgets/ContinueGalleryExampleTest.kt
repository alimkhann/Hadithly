package com.hadithly.app.core.widgets

import com.hadithly.app.core.data.ReaderEntryPassage
import com.hadithly.app.features.settings.isContinueGalleryExample
import com.hadithly.app.features.settings.widgetGalleryStage
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ContinueGalleryExampleTest {
    private val snapshot = DailyWidgetSnapshot(
        collectionSlug = "bukhari", providerHadithId = "1", reference = "Bukhari 1",
        text = "test-only source text", arabicText = "test-only Arabic text", locale = "en",
        isAI = false, sourceScope = "test-only source scope", localDate = "2026-12-26",
        timezone = "UTC", isOffline = false, updatedAt = 1,
        readerTarget = ReaderEntryPassage.legacyDaily("bukhari", "1")
    )

    @Test fun galleryStageSizesFollowWidgetAndAvailableWidth() {
        val small = widgetGalleryStage(320f, 1, false, false, 1f, false)
        val large = widgetGalleryStage(320f, 1, true, true, 1f, false)
        assertTrue(large.stageHeight > small.stageHeight)
        assertEquals(74f, small.stageHeight - small.cardHeight, .01f)
        assertTrue(
            widgetGalleryStage(320f, 1, false, false, 1.5f, true).stageHeight > small.stageHeight
        )
        val narrow = widgetGalleryStage(140f, 1, true, true, 1f, false)
        assertTrue(narrow.cardWidth <= 140f)
        assertEquals(1.15f, narrow.cardWidth / narrow.cardHeight, .01f)
    }

    @Test fun dailyAndExampleAttributionRequiresVisibleNonblankAIText() {
        assertFalse(snapshot.showsAITranslation)
        assertTrue(snapshot.copy(isAI = true).showsAITranslation)
        assertFalse(snapshot.copy(isAI = true, translationVisible = false).showsAITranslation)
        assertFalse(snapshot.copy(isAI = true, text = "  ").showsAITranslation)
    }

    @Test fun sampleRequiresExactCanonicalPublicTargetAndVisibleText() {
        assertTrue(snapshot.isContinueGalleryExample())
        assertFalse(snapshot.copy(readerTarget = null).isContinueGalleryExample())
        assertFalse(snapshot.copy(providerHadithId = "2").isContinueGalleryExample())
        assertFalse(snapshot.copy(sourceScope = "").isContinueGalleryExample())
        assertFalse(
            snapshot.copy(
                arabicVisible = false,
                translationVisible = false
            ).isContinueGalleryExample()
        )
        assertFalse(snapshot.copy(arabicVisible = false, text = "").isContinueGalleryExample())
    }
}
