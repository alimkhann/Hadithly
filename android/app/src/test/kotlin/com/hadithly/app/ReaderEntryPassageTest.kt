package com.hadithly.app

import com.hadithly.app.core.data.AuthenticityClaim
import com.hadithly.app.core.data.CuratedTranslationState
import com.hadithly.app.core.data.FirstReadingDocument
import com.hadithly.app.core.data.FirstReadingText
import com.hadithly.app.core.data.FirstReadingTextKind
import com.hadithly.app.core.data.GuestBookmarkDraft
import com.hadithly.app.core.data.ReaderEntryPassage
import com.hadithly.app.core.data.ReaderHadith
import com.hadithly.app.core.data.ReaderPageResult
import com.hadithly.app.core.data.ReaderTargetSource
import com.hadithly.app.core.data.ReaderTranslation
import com.hadithly.app.core.data.ReadingPosition
import com.hadithly.app.core.data.ReadingPositionAnchor
import com.hadithly.app.core.data.SyncHadithSummary
import com.hadithly.app.core.data.matchesEntryPage
import com.hadithly.app.core.data.matchesSavedEntry
import com.hadithly.app.core.data.reference
import com.hadithly.app.core.data.toBookmark
import com.hadithly.app.core.data.toFavorite
import com.hadithly.app.core.data.toRef
import com.hadithly.app.core.links.CanonicalHadithLink
import com.hadithly.app.core.links.CanonicalHadithUrl
import com.hadithly.app.features.reader.ReaderCopyTranslation
import com.hadithly.app.features.reader.ReaderOpenTarget
import com.hadithly.app.features.reader.ReaderShare
import com.hadithly.app.features.reader.savedReference
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ReaderEntryPassageTest {
    private val expected = ReaderEntryPassage(
        "sunnah_now:bukhari:9",
        ReaderEntryPassage.ProviderReference("provider", "sunnah_now", "bukhari", "9")
    )
    private val claim = AuthenticityClaim(
        "unverified",
        null,
        "none",
        "No assessment supplied",
        "Fixture",
        "https://example.invalid",
        "unavailable"
    )
    private val original = ReaderHadith(
        _id = "saved-9",
        provider = "sunnah_now",
        canonicalId = "sunnah_now:bukhari:9",
        providerHadithId = "9",
        collectionSlug = "bukhari",
        arabicText = "نص",
        referenceDisplay = "Bukhari · 9",
        collectionName = "Bukhari",
        authenticity = claim
    )

    @Test
    fun savedEntryRejectsSameNumberFromAnotherCollectionOrProvider() {
        assertTrue(original.matchesSavedEntry("saved-9", "bukhari", "9", "sunnah_now"))
        assertFalse(original.matchesSavedEntry("saved-9", "muslim", "9", "sunnah_now"))
        assertFalse(original.matchesSavedEntry("saved-9", "bukhari", "9", "sunnah_com"))
        assertFalse(original.matchesSavedEntry("different-id", "bukhari", "9", null))
        val offline = original.copy(_id = original.canonicalId)
        assertTrue(offline.matchesSavedEntry("saved-9", "bukhari", "9", "sunnah_now"))
        assertFalse(offline.matchesSavedEntry("saved-9", "bukhari", "9", null))
    }

    @Test
    fun copyUsesVisibleTextWithItsActualSourceNotAnUnshownFallback() {
        val row = original.copy(englishText = "Published English")
        val ai =
            ReaderTranslation("ai", "Generated", source = "gemini_ai", sourceLabel = "Hadithly AI")
        fun visible(language: String, enabled: Boolean) = ReaderShare.visibleTranslation(
            row, language, enabled, null, ai, null, null, null, 1L, "Community", "Hadithly AI"
        )
        assertEquals(
            ReaderCopyTranslation("Published English", "Fixture", false),
            visible("en", true)
        )
        assertEquals(ReaderCopyTranslation("Generated", "Hadithly AI", true), visible("ru", true))
        assertNull(visible("ru", false))
        assertNull(visible("ar", true))
        val shared = CuratedTranslationState.Shared("r", "o", "ru", "community", "Shared text", 2.0)
        val curated = CuratedTranslationState("shared", shared)
        val exact = ReaderShare.visibleTranslation(
            row.copy(sourceEditions = emptyMap()), "ru", true,
            null, ai, curated, null, null, 1L, "Community", "Hadithly AI"
        )
        assertEquals(ReaderCopyTranslation("Shared text", "Community", false), exact)
        val expired = ReaderShare.visibleTranslation(
            row.copy(sourceEditions = emptyMap()), "ru", true,
            null, ai, curated, null, null, 3L, "Community", "Hadithly AI"
        )
        assertNull(expired)
        assertEquals(
            "— Book · Publisher",
            ReaderShare.formatCopyText(
                null,
                null,
                false,
                "Book",
                null,
                "Publisher",
                "Hadith",
                "AI translation"
            )
        )
    }

    @Test
    fun sharedSavedPassageCannotResolveToTheSameNumberFromAnotherSource() {
        val shared = original.copy(
            _id = "other",
            provider = "sunnah_com",
            canonicalId = "sunnah_com:bukhari:9",
            arabicText = "نص مختلف"
        )
        val saved = shared.savedReference()
        val url = requireNotNull(CanonicalHadithUrl.share(saved))
        assertEquals("https://hadithly.app/hadith/sunnah_com/bukhari/9", url)
        val draft = Json.encodeToString(saved.toBookmark(1.0))
        val restored = Json.decodeFromString<GuestBookmarkDraft>(draft)
        assertEquals(url, CanonicalHadithUrl.share(restored.toRef()))
        assertNull(CanonicalHadithUrl.share(restored.copy(collectionSlug = null).toRef()))
        assertEquals(url, CanonicalHadithUrl.share(saved.toFavorite(1.0).toRef()))
        val account = SyncHadithSummary(
            saved.hadithId,
            "9",
            "bukhari",
            "Bukhari",
            arabicText = shared.arabicText,
            referenceDisplay = saved.referenceDisplay,
            provider = "sunnah_com"
        )
        assertEquals(url, CanonicalHadithUrl.share(account.reference()))
        assertNull(CanonicalHadithUrl.share(account.copy(provider = null).reference()))
        assertNull(CanonicalHadithUrl.share(saved.copy(provider = "sunnah_com?pos=1")))
        val uri = java.net.URI(url)
        val link =
            requireNotNull(
                CanonicalHadithLink.parse(uri.scheme, uri.host, uri.path, uri.rawPath, uri.rawQuery)
            )
        val passage = requireNotNull(ReaderOpenTarget.link(link).exactPassage)
        assertFalse(passage.matches(original))
        assertTrue(passage.matches(shared))
        val page = ReaderPageResult(items = listOf(original, shared), page = 1.0)
        assertFalse(passage.matchesLanding(page, "9"))
        assertTrue(passage.matchesLanding(page.copy(items = listOf(shared)), "9"))
    }

    @Test
    fun firstReadingKeepsThePreviewIdentityWhenHandingOffToReader() {
        val reading = FirstReadingDocument(
            expected.canonicalId, "sunnah_now", "bukhari", "9", "Bukhari", "1", "Bukhari · 9",
            null, claim, original.arabicText,
            FirstReadingText(
                FirstReadingTextKind.TRANSLATION,
                "Fixture translation",
                "en",
                "Fixture",
                null,
                false,
                emptyList()
            )
        )
        val target = requireNotNull(ReaderOpenTarget.firstReading(reading, null))
        assertEquals(ReaderTargetSource.CANONICAL_LINK, target.source)
        assertEquals("1", target.volumeId)
        val passage = requireNotNull(target.exactPassage)
        assertEquals(expected, passage)
        val page = ReaderPageResult(items = listOf(original), page = 1.0)
        assertTrue(passage.matchesLanding(page, target.hadithNumber))
        val wrongProvider = original.copy(
            provider = "sunnah_com",
            canonicalId = "sunnah_com:bukhari:9"
        )
        assertFalse(
            passage.matchesLanding(page.copy(items = listOf(wrongProvider)), target.hadithNumber)
        )
        val layered = original.copy(
            provider = "layered",
            canonicalId = "fixture-canonical",
            providerHadithId = "fixture-canonical"
        )
        assertFalse(passage.matchesLanding(page.copy(items = listOf(layered)), layered.canonicalId))
        val reviewed = layered.copy(layeredLegacyAnchor = expected.reference.anchor)
        assertTrue(
            passage.matchesLanding(page.copy(items = listOf(reviewed)), reviewed.canonicalId)
        )
        assertNull(
            ReaderOpenTarget.firstReading(reading.copy(canonicalId = "sunnah_now:bukhari:8"), null)
        )
    }

    @Test
    fun sameNumberFromAnotherSourceIsNotTheDailyPassage() {
        assertTrue(expected.matches(original))
        assertFalse(expected.matches(original.copy(provider = "sunnah_com")))
        assertFalse(expected.matches(original.copy(canonicalId = "other", providerHadithId = "8")))
    }

    @Test
    fun mismatchedCanonicalIdentityCannotUseAnOtherwiseReviewedLayeredAlias() {
        val mismatched = expected.copy(canonicalId = "sunnah_now:bukhari:8")
        val reviewed = original.copy(
            provider = "layered",
            canonicalId = "sunnah-now-bukhari-9",
            layeredLegacyAnchor = expected.reference.anchor
        )
        assertNull(ReaderEntryPassage.daily("bukhari", "9", "sunnah_now", mismatched.canonicalId))
        assertFalse(mismatched.matches(reviewed))
    }

    @Test
    fun layeredPassageNeedsReviewedLegacyIdentityNotItsPrintedNumber() {
        val layered = original.copy(provider = "layered", canonicalId = "sunnah-now-bukhari-9")
        assertFalse(expected.matches(layered))
        assertNull(CanonicalHadithUrl.share(layered.savedReference()))
        val reviewed = layered.copy(layeredLegacyAnchor = expected.reference.anchor)
        assertEquals(
            "https://hadithly.app/hadith/sunnah_now/bukhari/9",
            CanonicalHadithUrl.share(reviewed.savedReference())
        )
        assertTrue(
            expected.matches(
                layered.copy(
                    layeredLegacyAnchor = ReadingPositionAnchor("sunnah_now", "bukhari", "9")
                )
            )
        )
        assertFalse(
            expected.matches(
                layered.copy(
                    layeredLegacyAnchor = ReadingPositionAnchor("sunnah_now", "bukhari", "8")
                )
            )
        )
    }

    @Test
    fun layeredContinueRejectsChangedReleaseAndSameNumberWithoutAnAlias() {
        val anchor = expected.reference.anchor
        val saved = ReadingPosition.legacy("bukhari", "9", "2", 1_000.0)!!.copy(
            contentVersion = "cv1:layered:original",
            pageKey = "pg1:layered:exact"
        )
        val exact = original.copy(
            provider = "layered",
            canonicalId = "sunnah-now-bukhari-9",
            layeredLegacyAnchor = anchor
        )
        val page = ReaderPageResult(
            items = listOf(exact),
            contentVersion = saved.contentVersion,
            pageKey = saved.pageKey
        )
        assertTrue(saved.matchesEntryPage(page))
        assertFalse(saved.matchesEntryPage(page.copy(contentVersion = "cv1:layered:new")))
        assertFalse(saved.matchesEntryPage(page.copy(pageKey = "pg1:layered:other")))
        assertFalse(saved.matchesEntryPage(page.copy(items = listOf(original))))
        assertFalse(
            saved.matchesEntryPage(
                page.copy(items = listOf(exact.copy(layeredLegacyAnchor = null)))
            )
        )
    }
}
