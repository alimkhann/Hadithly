package com.hadithly.app

import com.hadithly.app.core.data.ReaderEntryPassage
import com.hadithly.app.core.widgets.DailyWidgetSnapshot
import com.hadithly.app.features.widgets.dailyWidgetAction
import com.hadithly.app.features.widgets.dailyWidgetTapTarget
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Test

class DailyWidgetActionTest {
    @Test
    fun renderedActionNeverOpensAnotherDailyPassageOrEdition() {
        val displayed = snapshot()
        val newerPassage = snapshot(number = "10")
        val otherEdition = snapshot(provider = "sunnah_com")
        val displayedAction = checkNotNull(dailyWidgetAction(displayed))

        assertEquals(displayed.readerTarget, dailyWidgetTapTarget(displayedAction, displayed))
        for (different in listOf(newerPassage, otherEdition)) {
            val currentAction = checkNotNull(dailyWidgetAction(different))
            assertNotEquals(displayedAction, currentAction)
            assertNull(dailyWidgetTapTarget(displayedAction, different))
            assertEquals(different.readerTarget, dailyWidgetTapTarget(currentAction, different))
        }
    }

    @Test
    fun refreshesThatPreservePassageDoNotInvalidateTheTap() {
        val displayed = snapshot().copy(readerTarget = null)
        val refreshed = snapshot().copy(text = "Texte", locale = "fr", updatedAt = 2L)
        val displayedAction = checkNotNull(dailyWidgetAction(displayed))

        assertEquals(refreshed.readerTarget, dailyWidgetTapTarget(displayedAction, refreshed))
    }

    @Test
    fun obsoleteOrCorruptActionsDoNotOpenTheCurrentPassage() {
        val displayed = snapshot()
        val action = checkNotNull(dailyWidgetAction(displayed))
        val inconsistentCard = displayed.copy(providerHadithId = "10")
        val incorrectCanonicalId = displayed.copy(
            readerTarget = checkNotNull(displayed.readerTarget).copy(
                canonicalId = "sunnah_com:bukhari:9"
            )
        )

        assertNull(dailyWidgetTapTarget(null, displayed))
        assertNull(dailyWidgetTapTarget(action, null))
        assertNull(dailyWidgetTapTarget(action, inconsistentCard))
        assertNull(dailyWidgetAction(inconsistentCard))
        assertNull(dailyWidgetAction(incorrectCanonicalId))
    }

    private fun snapshot(number: String = "9", provider: String = "sunnah_now") =
        DailyWidgetSnapshot(
            collectionSlug = "bukhari",
            providerHadithId = number,
            reference = "Sahih al-Bukhari $number",
            text = "Translated text",
            locale = "en",
            isAI = false,
            sourceScope = "Standard",
            localDate = "2026-12-16",
            timezone = "UTC",
            isOffline = false,
            updatedAt = 1L,
            readerTarget = ReaderEntryPassage.daily(
                "bukhari",
                number,
                provider,
                "$provider:bukhari:$number"
            )
        )
}
