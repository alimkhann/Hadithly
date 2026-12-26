package com.hadithly.app.features.reader

import com.hadithly.app.core.data.AuthenticityClaim
import com.hadithly.app.core.data.ReaderHadith
import com.hadithly.app.core.data.ReaderPageResult
import com.hadithly.app.core.data.ReaderTranslation
import com.hadithly.app.core.data.ReadingPositionAnchor
import com.hadithly.app.core.data.SupportedLanguages
import com.hadithly.app.core.offline.LayeredEdition
import com.hadithly.app.core.offline.LayeredPublisherDetails
import com.hadithly.app.core.offline.LayeredReadingTranslation
import com.hadithly.app.core.offline.LayeredTranslationOption
import com.hadithly.app.core.preferences.ReaderPreferences
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ReaderPassageWindowTest {
    private val edition =
        LayeredEdition("source", "Publisher", "https://example.org", "1", "a".repeat(64))

    private fun page(number: Int, anchor: ReadingPositionAnchor? = null): ReaderPageResult {
        val row = ReaderHadith(
            _id = "record-$number",
            provider = "layered",
            canonicalId = "passage-$number",
            providerHadithId = "passage-$number",
            collectionSlug = "work",
            volumeId = "volume",
            arabicText = "نص",
            referenceDisplay = "#$number",
            collectionName = "Work",
            authenticity = AuthenticityClaim("unverified", null, "none", "", "", "", "unavailable"),
            layeredArabicIndexSHA256 = number.toString(16).padStart(64, '0'),
            layeredArabicEdition = edition,
            layeredLegacyAnchor = anchor
        )
        return ReaderPageResult(
            items = listOf(row),
            page = number.toDouble(),
            pageSize = 1.0,
            totalPages = 10.0,
            hasMore = number < 10,
            contentVersion = "cv1:layered:" + "b".repeat(64),
            paginationVersion = 3.0,
            pageKey = "pg1:layered:" + number.toString(16).padStart(64, 'c')
        )
    }

    @Test
    fun shortFirstPassageFillsUnusedSpaceBeforeRestoringScroll() {
        val corner = 63
        val passage = 1687
        val footer = 158
        val bottomPadding = 210
        val end = corner + passage + footer + bottomPadding
        val viewportEnd = 2400 - 221

        assertEquals(406, readerLandingPadding(corner + 282, viewportEnd, end))
        assertEquals(620, readerLandingPadding(corner + 496, viewportEnd, end))
        assertEquals(0, readerLandingPadding(0, viewportEnd, end))
        assertEquals(0, readerLandingPadding(-3, viewportEnd, end))
        assertEquals(12, readerLandingPadding(12, viewportEnd, viewportEnd))
        assertEquals(12, readerLandingPadding(12, viewportEnd, end + 300))
        assertEquals(12, readerLandingPadding(12, viewportEnd, null))
    }

    @Test
    fun adjacentShardsKeepIndividualPagesAndOnlyReviewedAliases() {
        val anchor = ReadingPositionAnchor("sunnah_now", "legacy-work", "27")
        val first = page(4)
        val next = page(5, anchor)
        val start = requireNotNull(ReaderPassageWindow.startingAt(first))
        val expanded = requireNotNull(start.appending(next))
        assertEquals(first.items, start.rows)
        assertEquals(first, expanded.origin)
        assertEquals(first, expanded.pageFor(expanded.rows.first()))
        assertNull(expanded.rows.first().layeredLegacyAnchor)
        assertEquals(next, expanded.pageFor(expanded.rows.last()))
        assertEquals(next, expanded.pageFor(anchor))
        assertEquals(next, expanded.pageFor(ReadingPositionAnchor("layered", "work", "passage-5")))
        assertNull(expanded.pageFor(anchor.copy(collectionSlug = "other")))
        assertNull(expanded.pageFor(next.items.single().copy(layeredLegacyAnchor = null)))
        assertNull(expanded.appending(page(6, anchor)))
    }

    @Test
    fun staleOrInconsistentPagesNeverJoinTheWindow() {
        val first = page(1)
        val window = requireNotNull(ReaderPassageWindow.startingAt(first))
        val second = page(2)
        val row = second.items.single()
        val revised = row.copy(layeredArabicEdition = edition.copy(revision = "2"))
        val invalid = listOf(
            page(3),
            second.copy(page = 2.5),
            second.copy(totalPages = 11.0),
            second.copy(hasMore = false),
            second.copy(contentVersion = "cv1:layered:" + "d".repeat(64)),
            second.copy(pageKey = first.pageKey),
            second.copy(paginationVersion = 4.0),
            second.copy(items = first.items + row),
            second.copy(items = listOf(row.copy(_id = first.items.single()._id))),
            second.copy(items = listOf(first.items.single().copy(_id = row._id))),
            second.copy(items = listOf(row.copy(volumeId = "other"))),
            second.copy(items = listOf(row.copy(collectionSlug = "different"))),
            second.copy(items = listOf(revised)),
            second.copy(items = listOf(row.copy(providerHadithId = "unrelated"))),
            second.copy(items = listOf(row.copy(layeredArabicIndexSHA256 = null)))
        )
        invalid.forEach { assertNull(window.appending(it)) }
        assertNull(ReaderPassageWindow.startingAt(first.copy(pageKey = "legacy")))
        assertNull(ReaderPassageWindow.startingAt(ReaderPageResult()))
    }

    @Test
    fun demandStopsAtTheVolumeEndOrTwentyRows() {
        val last = requireNotNull(ReaderPassageWindow.startingAt(page(10)))
        assertNull(last.nextIndex)
        assertNull(last.appending(page(11)))
        fun longVolume(number: Int) = page(number).copy(totalPages = 30.0, hasMore = number < 30)
        var window = requireNotNull(ReaderPassageWindow.startingAt(longVolume(2)))
        for (number in 3..21) {
            assertEquals(number - 1, window.nextIndex)
            window = requireNotNull(window.appending(longVolume(number)))
        }
        assertEquals(20, window.rows.size)
        assertNull(window.nextIndex)
        assertNull(window.appending(longVolume(22)))
    }

    @Test
    fun passageGroupsUseABoundedTotalHeightInsteadOfRejectingLongRows() {
        val layout = ReaderPassageWindow.Layout(360, 720, "bilingual")
        assertTrue(layout.hasRoom(firstHeight = 400, contentHeight = 4319))
        assertFalse(layout.hasRoom(firstHeight = 400, contentHeight = 4320))
        assertTrue(layout.hasRoom(firstHeight = 1500, contentHeight = 1600))
        assertTrue(layout.accepts(1500, 1600))
        assertFalse(layout.accepts(2721, 1600))
        assertFalse(layout.accepts(0, 1600))
        assertTrue(layout.accepts(2720, 1600))
        assertFalse(layout.copy(width = 0).hasRoom(400, 800))
    }

    @Test
    fun previousReturnsToKnownGroupAndNeverExpandsAcrossTheNextLanding() {
        val turns = ReaderPassageWindow.Turns()
        val first = requireNotNull(ReaderPassageWindow.startingAt(page(1)))
        val two = requireNotNull(first.appending(page(2)))
        val three = requireNotNull(ReaderPassageWindow.startingAt(page(3)))
        turns.record(two, 2)
        assertEquals(0, turns.previous(2))
        turns.record(three, 0)
        assertTrue(turns.allows(first))
        assertFalse(turns.allows(two))
        turns.clear()
        assertEquals(1, turns.previous(2))
        assertTrue(turns.allows(two))
        turns.record(three, 1)
        assertFalse(turns.allows(requireNotNull(ReaderPassageWindow.startingAt(page(2)))))
    }

    @Test
    fun returningToAGroupKeepsTheThirdRowAndOffsetWithoutChangingItsCanonicalPage() {
        val turns = ReaderPassageWindow.Turns()
        var first = requireNotNull(ReaderPassageWindow.startingAt(page(1)))
        for (number in 2..4) first = requireNotNull(first.appending(page(number)))
        val next = requireNotNull(ReaderPassageWindow.startingAt(page(5)))
        val saved = ReaderVerticalLandingRequest(
            -7,
            ReaderVerticalLandingPage("volume", 2),
            ReaderVerticalLanding.Semantic("passage-3", 0.35)
        )
        turns.record(first, 4)
        val previous = turns.previous(4)
        assertEquals(0, previous)
        val group = requireNotNull(turns.returningTo(page(previous + 1)))
        turns.record(next, previous)
        val restored = saved.copy(page = ReaderVerticalLandingPage("volume", previous))
        assertTrue(turns.accepts(restored, saved))
        assertEquals(page(3), group.pageFor(group.rows[2]))
        assertFalse(turns.accepts(restored.copy(landing = ReaderVerticalLanding.Header), saved))
        assertNull(turns.returningTo(page(1).copy(contentVersion = "changed")))
        turns.clear()
        assertNull(turns.returningTo(page(1)))
        assertFalse(turns.accepts(restored, saved))
    }

    @Test
    fun speechFollowsVisibleChannelsForEveryReaderLanguage() {
        val row = page(2).items.single().copy(provider = "sunnah_now")
        for ((locale, _) in SupportedLanguages.all) {
            val text =
                ReaderTranslation(
                    locale,
                    "  Exact $locale\n",
                    source = "official",
                    sourceLabel = "Test"
                )
            val original = speechTracks(row, true, false, locale, text, null)
            assertEquals(listOf("ar"), original.map { it.locale })
            val both = speechTracks(row, true, true, locale, text, null)
            assertEquals(
                if (locale ==
                    "ar"
                ) {
                    listOf("ar")
                } else {
                    listOf("ar", locale)
                },
                both.map { it.locale }
            )
            if (locale != "ar") {
                val only = speechTracks(row, false, true, locale, text, null).single()
                assertEquals(text.translation, only.text)
                assertEquals(locale, only.edition)
            }
        }
    }

    @Test
    fun speechUsesOnlyTheChosenRowAndItsUnexpiredMainEdition() {
        val first = requireNotNull(ReaderPassageWindow.startingAt(page(1)))
        val target = requireNotNull(first.appending(page(2))).rows.last()
        val option = LayeredTranslationOption("en", "c".repeat(64), "Publisher", "en", "1")
        val text = ReaderTranslation("t", "  Exact\n", source = "publisher", sourceLabel = "P")
        val primary = LayeredReadingTranslation.Available(text, option, 1e15)
        val block = LayeredPublishedPassage("en", primary, "fr", null, false, false)
        val tracks = speechTracks(target, true, true, "en", null, block)
        assertEquals(listOf("ar", "en"), tracks.map { it.locale })
        assertTrue(tracks.all { it.passage == "passage-2" })
        assertEquals(target.arabicText, tracks.first().text)
        assertEquals(option.manifestDigest, tracks.last().edition)
        assertEquals(text.translation, tracks.last().text)
        assertTrue(speechTracks(target, false, true, "fr", text, block).isEmpty())
        val expired = block.copy(primary = primary.copy(expiresAt = 1.0))
        assertTrue(speechTracks(target, false, true, "en", text, expired).isEmpty())
        assertTrue(speechTracks(target, false, false, "en", text, block).isEmpty())
    }

    @Test
    fun inlineExplanationUsesOnlyTheDisplayedOfficialEditionAndItsAttribution() {
        val url = "https://example.test/en/900000002"
        val details = LayeredPublisherDetails(
            title = "Unrelated label",
            explanation = "Exact alternate explanation",
            gradeLabel = "Not explanation text",
            attribution = "Alternate editor",
            sourceUrl = url,
            categories = emptyList()
        )
        val text = ReaderTranslation(
            "alternate:fixture:900000002",
            "Selected translation",
            source = "official",
            sourceLabel = "Publisher",
            sourceReferenceUrl = url,
            layeredPublisherDetails = details
        )
        val available = LayeredReadingTranslation.Available(
            text,
            LayeredTranslationOption("en", "a".repeat(64), "Publisher", "alternate", "fixture"),
            2000.0
        )
        assertEquals(
            "Exact alternate explanation",
            available.publisherExplanation(translationLocaleForSearch("en", "ar"), 1000)
        )
        assertEquals(
            available.publisherExplanation("en", 1000),
            available.publisherExplanation(translationLocaleForSearch("ru", "en"), 1000)
        )
        assertNull(available.publisherExplanation(translationLocaleForSearch("en", "ru"), 1000))
        assertNull(available.publisherExplanation(translationLocaleForSearch("ar", "ar"), 1000))
        val editionCitation = "https://example.test/alternate-edition"
        val withEditionCitation = text.copy(
            sourceReferenceUrl = editionCitation,
            layeredPublisherDetails = details.copy(sourceUrl = null)
        )
        assertEquals(
            available.publisherExplanation("en", 1000),
            available.copy(text = withEditionCitation).publisherExplanation("en", 1000)
        )
        assertNull(
            available.copy(text = text.copy(sourceReferenceUrl = editionCitation))
                .publisherExplanation("en", 1000)
        )
        assertNull(
            available.copy(
                text = withEditionCitation.copy(sourceReferenceUrl = "http://example.test/edition")
            ).publisherExplanation("en", 1000)
        )
        assertNull(available.publisherExplanation("ru", 1000))
        assertNull(available.publisherExplanation("en", 2000))
        assertNull(
            available.copy(text = text.copy(source = "gemini_ai")).publisherExplanation("en", 1000)
        )
        assertNull(
            available.copy(
                text = text.copy(sourceReferenceUrl = null)
            ).publisherExplanation("en", 1000)
        )
        assertNull(
            available.copy(
                text = text.copy(layeredPublisherDetails = null)
            ).publisherExplanation("en", 1000)
        )
        assertNull(
            available.copy(
                text = text.copy(layeredPublisherDetails = details.copy(explanation = " "))
            )
                .publisherExplanation("en", 1000)
        )
        val default = ReaderPreferences()
        assertTrue(default.showPublisherExplanations)
        assertEquals(
            default.copy(showPublisherExplanations = false).layoutProjection +
                "|publisher-explanations",
            default.layoutProjection
        )
    }

    @Test
    fun curlPreviewRetainsOnlyPublishedBlocksForTheReturningWindow() {
        val turns = ReaderPassageWindow.Turns()
        val first = requireNotNull(ReaderPassageWindow.startingAt(page(1)))
        val group = requireNotNull(first.appending(page(2)))
        val option = LayeredTranslationOption("en", "c".repeat(64), "Publisher", "en", "1")
        val available = LayeredReadingTranslation.Available(
            ReaderTranslation("t", "Published", source = "publisher", sourceLabel = "Publisher"),
            option,
            1e15
        )
        val block = LayeredPublishedPassage("en", available, null, null, false, false)
        val groupBlocks = group.rows.associate { it.internalId to block }
        turns.record(group, 2, groupBlocks + ("other" to block))
        val preview = turns.preview(requireNotNull(turns.returningTo(page(1))))
        assertEquals(groupBlocks, preview)
        assertEquals(
            available.text,
            preview.loadedTexts()[group.rows.last().internalId]?.translation
        )
        assertTrue(turns.preview(first).isEmpty())
        turns.discardTranslations()
        assertTrue(turns.preview(group).isEmpty())
        val personal = block.copy(
            privateResult = PrivateReadingResult("user", "id", "ref", "1", "en", "result", 1e15)
        )
        turns.record(group, 2, groupBlocks + (group.rows.first().internalId to personal))
        assertTrue(turns.preview(group).isEmpty())
    }
}
