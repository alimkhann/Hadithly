package com.hadithly.app.core.widgets

import com.hadithly.app.core.data.ReaderEntryPassage
import com.hadithly.app.features.settings.isContinueGalleryExample
import org.junit.Assert.*
import org.junit.Test

class ContinueGalleryExampleTest {
    private val snapshot = DailyWidgetSnapshot(
        collectionSlug = "bukhari", providerHadithId = "1", reference = "Bukhari 1",
        text = "test-only source text", arabicText = "test-only Arabic text", locale = "en",
        isAI = false, sourceScope = "test-only source scope", localDate = "2026-12-26",
        timezone = "UTC", isOffline = false, updatedAt = 1,
        readerTarget = ReaderEntryPassage.legacyDaily("bukhari", "1")
    )

    @Test fun sampleRequiresExactCanonicalPublicTargetAndVisibleText() {
        assertTrue(snapshot.isContinueGalleryExample())
        assertFalse(snapshot.copy(readerTarget = null).isContinueGalleryExample())
        assertFalse(snapshot.copy(providerHadithId = "2").isContinueGalleryExample())
        assertFalse(snapshot.copy(sourceScope = "").isContinueGalleryExample())
        assertFalse(snapshot.copy(arabicVisible = false, translationVisible = false).isContinueGalleryExample())
        assertFalse(snapshot.copy(arabicVisible = false, text = "").isContinueGalleryExample())
    }
}
