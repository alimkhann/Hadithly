package com.hadithly.app.features.today

import com.hadithly.app.core.data.CollectionProgressSummary
import com.hadithly.app.core.data.HadithRef
import com.hadithly.app.core.data.ProgressEntry
import com.hadithly.app.core.data.ReadingPosition
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class HomeContinueTest {
    @Test fun onlyTheNewestReadingIsShownAndFreshReadersHaveNothingToResume() {
        val first = entry("2", 4.0)
        val last = entry("5", 8.0)
        assertNull(lastHomeReadingEntry(emptyList()))
        assertEquals(last, lastHomeReadingEntry(listOf(first, last)))
    }

    @Test fun malformedNewerRowsDoNotMaskAPreciseReading() {
        val precise = entry("2", 4.0)
        val numberOnly = entry("5", 8.0).copy(position = null)
        val wrongAnchorWork = entry("6", 9.0).copy(
            position = ReadingPosition.legacy("muslim", "6", "volume", 9.0)
        )
        val wrongReferenceWork = entry("7", 10.0).let { entry ->
            entry.copy(hadith = entry.hadith?.copy(collectionSlug = "muslim"))
        }
        val malformed = listOf(numberOnly, wrongAnchorWork, wrongReferenceWork)
        assertNull(lastHomeReadingEntry(malformed))
        assertEquals(precise, lastHomeReadingEntry(malformed + precise))
    }

    @Test fun unavailableNewestReadingDoesNotSilentlyResumeAnOlderPassage() {
        val older = entry("2", 4.0)
        val tied = entry("3", 8.0)
        val unavailable = entry("5", 8.0).copy(hadith = null)
        assertEquals(unavailable, lastHomeReadingEntry(listOf(older, unavailable, tied)))
    }

    @Test fun historyGroupsEditionsByActualWorkAndKeepsOnlyThreeMostRecent() {
        val cards = listOf(
            HomeReadingCard("bukhari", "Bukhari", "bukhari", updatedAt = 8.0),
            HomeReadingCard("fawaz-ara-bukhari", "Bukhari", "fawaz", updatedAt = 12.0),
            HomeReadingCard("muslim", "Muslim", "muslim", updatedAt = 11.0),
            HomeReadingCard("abu-dawood", "Abu Dawud", "abu", updatedAt = 10.0),
            HomeReadingCard("tirmidhi", "Tirmidhi", "tirmidhi", updatedAt = 9.0)
        )
        assertEquals(
            listOf("fawaz-ara-bukhari", "muslim", "abu-dawood"),
            recentHomeReadingCards(cards).map { it.slug }
        )
        val unavailable = cards.first().copy(updatedAt = 12.0, unavailable = true)
        assertEquals(unavailable, recentHomeReadingCards(cards + unavailable).first())
        assertEquals(
            listOf("bukhari", "muslim", "abu-dawood"),
            homeStartCollections.map {
                it.first
            }
        )
    }

    @Test fun progressOnlyRendersWhenTheSummaryMatchesTheActualReadingAnchor() {
        val saved = entry("5", 8.0).copy(
            position = ReadingPosition.legacy("bukhari", "6", "volume", 8.0)
        )
        val summary = CollectionProgressSummary("bukhari", "in_progress", 10.0, 6.0)
        assertEquals(summary, homeReadingProgress(saved, summary))
        assertNull(homeReadingProgress(saved, null))
        assertNull(homeReadingProgress(saved, summary.copy(readOrdinal = 5.0)))
        assertNull(homeReadingProgress(saved, summary.copy(collectionSlug = "muslim")))
        assertNull(homeReadingProgress(saved, summary.copy(totalHadiths = 5.0)))
        assertNull(homeReadingProgress(saved, summary.copy(state = "unopened")))
        assertEquals(
            summary,
            homeReadingProgress(saved, summary.copy(state = "unopened", readOrdinal = null))
        )
        assertNull(homeReadingProgress(saved, summary.copy(totalHadiths = 10.5)))
        assertNull(homeReadingProgress(entry("6", 8.0, provider = "sunnah_com"), summary))
        assertNull(homeReadingProgress(entry("6.1", 8.0), summary))
        assertEquals(
            summary.copy(totalHadiths = 6.0),
            homeReadingProgress(saved, summary.copy(state = "completed", totalHadiths = 6.0))
        )
    }

    private fun entry(number: String, updatedAt: Double, provider: String = "sunnah_now") =
        ProgressEntry(
            collectionSlug = "bukhari",
            hadith = HadithRef(
                hadithId = "hadith-$number",
                collectionSlug = "bukhari",
                collectionName = "Sahih al-Bukhari",
                volumeId = "volume",
                hadithNumber = number,
                arabicText = "",
                englishText = null,
                referenceDisplay = "Sahih al-Bukhari $number",
                provider = provider
            ),
            position = ReadingPosition.legacy("bukhari", number, "volume", updatedAt, provider),
            updatedAt = updatedAt
        )
}
