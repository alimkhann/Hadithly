package com.hadithly.app.features.reader

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ReaderSpeechTest {
    @Test
    fun longPassagePreservesSpacesDiacriticsAndSupplementaryCharacters() {
        val source = "  إِنَّمَا  الأَعْمَالُ\n".repeat(300) + "𐐀".repeat(3000)
        val parts = source.speechChunks(99)
        assertEquals(source, parts.joinToString(""))
        assertTrue(parts.all { it.length <= 99 && !it.last().isHighSurrogate() })
    }

    @Test
    fun explicitRegionRejectsOtherVoices() {
        val track = SpeechTrack("second", "en-GB", "edition", "publisher", "original")
        assertTrue(track.matches("en-GB"))
        assertFalse(track.matches("en-US"))
        assertFalse(track.matches("en"))
        assertFalse(track.matches("ar-SA"))
    }
}
