package com.hadithly.app

import com.hadithly.app.core.data.AuthenticityClaim
import com.hadithly.app.core.data.ReaderHadith
import com.hadithly.app.core.data.ReaderTranslation
import com.hadithly.app.core.offline.LayeredPassage
import com.hadithly.app.core.offline.LayeredPassage.PrintedNumber
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Test

class LayeredReadingReferenceTest {
    @Test
    fun readingReferenceUsesOnePublisherNumberWithoutChangingFullCitationOrIdentity() {
        val number = passage(
            PrintedNumber("fawaz-arabic", "8"),
            PrintedNumber("fawaz-book-2", "1"),
            PrintedNumber("fawaz", "8"),
            PrintedNumber("fawaz", "8"),
        ).primaryPrintedNumber
        val hadith = hadith(number)
        assertEquals("Bukhari · 8", hadith.readingReference)
        assertEquals("Bukhari · 8 / 8 / 1", hadith.referenceDisplay)
        assertEquals("bukhari-passage-8", hadith.canonicalId)
        assertEquals("bukhari-passage-8", hadith.providerHadithId)
        assertEquals(hadith.referenceDisplay, hadith.copy(provider = "sunnah_now").readingReference)
    }

    @Test
    fun missingOrConflictingPrimaryEvidenceDoesNotUseAnAliasOrGuessAnId() {
        assertNull(passage(PrintedNumber("fawaz-book-2", "1")).primaryPrintedNumber)
        assertNull(passage(PrintedNumber("fawaz", "8"), PrintedNumber("fawaz", "9")).primaryPrintedNumber)
        assertNull(passage(PrintedNumber("fawaz", "8"), PrintedNumber("sunnah-now", "8")).primaryPrintedNumber)
        assertEquals("Bukhari", hadith(null).readingReference)
    }

    @Test
    fun oneNumberIsPresentationOnlyAndDoesNotChangeTheWireOrCitation() {
        val hadith = hadith("8")
        val translation = ReaderTranslation(
            translationId = "source-record",
            translation = "Translation",
            source = "official",
            sourceLabel = "Publisher",
            layeredOriginalReference = "8 / 8 / 1",
            layeredPrimaryNumber = "8",
        )
        val hadithJson = Json.encodeToString(hadith)
        val translationJson = Json.encodeToString(translation)
        assertFalse(hadithJson.contains("layeredPrimaryNumber"))
        assertFalse(translationJson.contains("layeredPrimaryNumber"))
        assertEquals(hadith.referenceDisplay, Json.decodeFromString<ReaderHadith>(hadithJson).referenceDisplay)
        assertEquals("8 / 8 / 1", Json.decodeFromString<ReaderTranslation>(translationJson).layeredOriginalReference)
    }

    private fun passage(vararg numbers: PrintedNumber) =
        LayeredPassage("bukhari-passage-8", "record-8", "Text", numbers.toList())

    private fun hadith(primary: String?) = ReaderHadith(
        _id = "test-id",
        provider = "layered",
        canonicalId = "bukhari-passage-8",
        providerHadithId = "bukhari-passage-8",
        collectionSlug = "bukhari",
        arabicText = "Text",
        referenceDisplay = "Bukhari · 8 / 8 / 1",
        collectionName = "Bukhari",
        authenticity = AuthenticityClaim("unverified", null, "none", "", "", "", "unavailable"),
        layeredPrimaryNumber = primary,
    )
}
