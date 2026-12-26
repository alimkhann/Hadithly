package com.hadithly.app

import com.hadithly.app.core.data.HadithRef
import com.hadithly.app.core.data.ProgressEntry
import com.hadithly.app.core.data.ReadingPosition
import com.hadithly.app.core.data.ReaderTargetSource
import com.hadithly.app.core.offline.GuestLayeredContinue
import com.hadithly.app.features.reader.ReaderOpenTarget
import com.hadithly.app.features.widgets.continueWidgetTarget
import org.junit.Assert.assertEquals
import org.junit.Test

class ContinueWidgetRouteTest {
    @Test fun `generic widget request uses current library position`() {
        val position = ReadingPosition.legacy("bukhari", "57", "2", 1_000.0)!!
        val entry = ProgressEntry(
            collectionSlug = "bukhari",
            hadith = HadithRef("local-only", "bukhari", "Sahih al-Bukhari", "2", "57", "", "", "Bukhari · Hadith 57"),
            position = position, updatedAt = 1_000.0,
        )
        val target = continueWidgetTarget(listOf(entry))
        assertEquals(ReaderTargetSource.CONTINUE_READING, target?.source)
        assertEquals("57", target?.position?.anchor?.providerHadithId)
        assertEquals(position.normalizedOffset, target?.position?.normalizedOffset)
    }

    @Test fun `generic widget request does nothing without current progress`() {
        assertEquals(null, continueWidgetTarget(emptyList()))
    }

    @Test fun `generic widget request prefers the newest synced position`() {
        fun entry(number: String, updatedAt: Double) = ProgressEntry(
            collectionSlug = "bukhari",
            hadith = HadithRef("local-$number", "bukhari", "Sahih al-Bukhari", "2", number, "", "", "Bukhari · Hadith $number"),
            position = ReadingPosition.legacy("bukhari", number, "2", updatedAt)!!,
            updatedAt = updatedAt,
        )
        val target = continueWidgetTarget(listOf(entry("21", 1_000.0), entry("57", 2_000.0)))
        assertEquals("57", target?.position?.anchor?.providerHadithId)
    }

    @Test
    fun widgetKeepsTheNewestVerifiedGuestEditionAndItsOffset() {
        val position = guestReceipt()
        val guest = ReaderOpenTarget.guestResume(position, "Fawaz Bukhari", 4)
        assertEquals(guest, continueWidgetTarget(emptyList(), guest))
        val newer = ProgressEntry(
            "bukhari",
            HadithRef("saved", "bukhari", "Bukhari", "2", "9", "", "", "Bukhari · 9"),
            ReadingPosition.legacy("bukhari", "9", "2", 3_000.0),
            3_000.0
        )
        assertEquals(newer.position, continueWidgetTarget(listOf(newer), guest)?.position)
        assertEquals(guest, continueWidgetTarget(listOf(newer.copy(updatedAt = 1_000.0)), guest))
    }

    @Test
    fun libraryDoesNotMoveGuestProgressToAnotherEditionOfTheSameWork() {
        val receipt = guestReceipt()
        val guest = ReaderOpenTarget.guestResume(receipt, "Fawaz Bukhari", 4)
        val fawaz = ReaderOpenTarget.collection(
            receipt.collectionId,
            "Fawaz Bukhari",
            emptyList(),
            null,
            guest
        )
        assertEquals(receipt, fawaz.guestPosition)
        assertEquals(4L, fawaz.guestEpoch)
        val standard = ReaderOpenTarget.collection("bukhari", "Bukhari", emptyList(), null, guest)
        assertEquals(ReaderTargetSource.COLLECTION, standard.source)
        assertEquals(null, standard.guestPosition)
    }

    @Test
    fun collectionAndContinueRejectForeignEditionOrProviderProgress() {
        val exact = ReadingPosition.legacy("bukhari", "57", "2", 1_000.0)!!
        val foreign = ReadingPosition.legacy("muslim", "57", "2", 1_000.0)!!
        fun entry(refCollection: String, position: ReadingPosition, provider: String) =
            ProgressEntry(
                collectionSlug = "bukhari",
                hadith = HadithRef(
                    "local", refCollection, "Source", "2", "57", "", null, "57", provider
                ),
                position = position,
                updatedAt = 1_000.0
            )
        val valid = entry("bukhari", exact, "sunnah_now")
        assertEquals(
            exact,
            ReaderOpenTarget.collection("bukhari", "Bukhari", listOf(valid), null).position
        )
        assertEquals(exact, continueWidgetTarget(listOf(valid))?.position)
        for (invalid in listOf(
            entry("muslim", exact, "sunnah_now"),
            entry("bukhari", foreign, "sunnah_now"),
            entry("bukhari", exact, "sunnah_com")
        )) {
            val target = ReaderOpenTarget.collection("bukhari", "Bukhari", listOf(invalid), null)
            assertEquals("bukhari", target.slug)
            assertEquals(ReaderTargetSource.COLLECTION, target.source)
            assertEquals(null, target.position)
            assertEquals(null, target.hadithNumber)
            assertEquals(null, continueWidgetTarget(listOf(invalid)))
        }
    }

    @Test
    fun resumeRoutesByAnchorRatherThanPrintedReferenceLabel() {
        val position = ReadingPosition.legacy("bukhari", "57", "2", 1_000.0)!!
        val ref = HadithRef(
            "source-ref", "bukhari", "Bukhari", "1", "812", "", null,
            "Bukhari 812", "sunnah_now"
        )
        val entry = ProgressEntry("bukhari", ref, position, 1_000.0)
        val target = continueWidgetTarget(listOf(entry))
        assertEquals("57", target?.hadithNumber)
        assertEquals("2", target?.volumeId)
        assertEquals(position, target?.position)
    }

    @Test
    fun savedRouteRetainsProviderAndCanonicalReference() {
        val ref = HadithRef(
            "exact-saved", "sunnah-com-bukhari", "Bukhari", "2", "57", "", null, "57", "sunnah_com"
        )
        val target = ReaderOpenTarget.saved(ref, null)
        assertEquals(ref.collectionSlug, target.slug)
        assertEquals(ref.hadithId, target.savedHadithId)
        assertEquals("sunnah_com", target.savedReferenceProvider)
    }

    private fun guestReceipt() = GuestLayeredContinue(
        collectionId = "fawaz-ara-bukhari",
        editionId = "fawaz-arabic",
        manifestSHA256 = "a".repeat(64),
        canonicalId = "fawaz-9",
        volumeId = "volume-2",
        indexSHA256 = "b".repeat(64),
        normalizedOffset = 0.375,
        updatedAt = 2_000,
        arabicContentSHA256 = "c".repeat(64),
        readingLanguage = "ar",
        showsArabic = true,
        translation = null
    )
}
