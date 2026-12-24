package com.hadithly.app.features.reader

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ReaderSpeechTest {
    private fun passage(text: String) = SpeechTrack("row", "ar", "edition", "label", text)

    @Test
    fun longPassagePreservesSpacesDiacriticsAndSupplementaryCharacters() {
        val source = "  إِنَّمَا  الأَعْمَالُ\n".repeat(300) + "𐐀".repeat(3000)
        val parts = passage(source).speechChunks(99)
        assertEquals(source, parts.joinToString(""))
        assertTrue(parts.all { it.length <= 99 && !it.last().isHighSurrogate() })
    }

    @Test
    fun shortAndChunkedPassagesKeepTheirEnglishAndArabicEndings() {
        val endings = listOf("the yellow lantern", "المصباح الأصفر")
        for (ending in endings) {
            assertEquals(listOf(ending), passage(ending).speechChunks(99))
            val long = ("$ending. ").repeat(50) + ending
            val chunks = passage(long).speechChunks(99)
            assertTrue(chunks.size > 1)
            assertEquals(long, chunks.joinToString(""))
            assertTrue(chunks.last().endsWith(ending))
        }
    }

    @Test
    fun defaultVoiceOrderUsesQualityThenLatencyThenName() {
        data class Candidate(val name: String, val quality: Int, val latency: Int)
        val names = listOf(
            Candidate("a-default", 300, 100),
            Candidate("b-premium", 500, 300),
            Candidate("a-premium", 500, 300),
            Candidate("z-premium-fast", 500, 200)
        ).sortedWith(
            speechVoiceOrder(quality = { it.quality }, latency = { it.latency }, name = { it.name })
        ).map { it.name }
        assertEquals(listOf("z-premium-fast", "a-premium", "b-premium", "a-default"), names)
    }

    @Test
    fun synthesisPreservesTheExactArabicSourceAndHonorific() {
        val source = "  رَسُولُ اللَّهِ ﷺ\n"
        val track = SpeechTrack("second", "ar", "edition", "label", source)
        assertEquals(listOf(source), track.speechChunks(99))
        assertEquals(source, track.speechChunks(5).joinToString(""))
    }

    @Test
    fun latinAmericanSpanishUsesOnlyExactOrMexicanVoices() {
        val spanish = SpeechTrack("passage", "es-419", "edition", "publisher", "  La paz.\n")
        val tags = listOf("ES-mx", "es-ES", "es-AR", "es", "pt-BR")
        assertEquals(listOf("ES-mx"), spanish.matchingVoices(tags) { it })
        assertEquals(listOf("es-419", "ES-mx"), spanish.matchingVoices(tags + "es-419") { it })
        assertEquals("es-419", spanish.locale)
        assertEquals("edition", spanish.edition)
        assertEquals("  La paz.\n", spanish.speechChunks(99).single())
        val portuguese = spanish.copy(locale = "pt-BR")
        assertEquals(
            listOf("pt-BR"),
            portuguese.matchingVoices(tags + listOf("pt", "pt-PT")) {
                it
            }
        )
    }

    @Test
    fun playableQueueKeepsOnlyVisibleChannelsWithAnExactCompatibleVoice() {
        val arabic = SpeechTrack("row", "ar", "ar-edition", "Publisher", "النص")
        val spanish = SpeechTrack("row", "es-419", "es-edition", "Publisher", "Texto")
        val visible = listOf(arabic, spanish)
        assertEquals(emptyList<SpeechTrack>(), visible.playableWith(emptySet()))
        assertEquals(
            emptyList<SpeechTrack>(),
            listOf(spanish).playableWith(setOf("es-ES", "es", "ar-001"))
        )
        assertEquals(listOf(arabic), visible.playableWith(setOf("ar-001", "es-ES")))
        assertEquals(listOf(spanish), visible.playableWith(setOf("es-MX")))
        assertEquals(visible, visible.playableWith(setOf("ar-001", "es-419")))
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
