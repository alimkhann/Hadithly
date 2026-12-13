package com.hadithly.app

import com.hadithly.app.features.library.LibraryEditionSource
import com.hadithly.app.features.library.libraryWorkCards
import java.io.File
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class LibraryEditionsTest {
    @Test
    fun verifiedNativeGroupsMatchSharedWorkCatalog() {
        val fixture = generateSequence(File(".").canonicalFile) { it.parentFile }
            .map { it.resolve("testdata/unified-reading-work-catalog.json") }
            .first { it.isFile }
        val works = Json.parseToJsonElement(fixture.readText()).jsonArray
        for (entry in works) {
            val work = entry.jsonObject
            val editions = work.getValue("editions").jsonArray.map { edition ->
                edition.jsonObject.getValue("slug").jsonPrimitive.content to
                    edition.jsonObject.getValue("source").jsonPrimitive.content
            }
            val card = libraryWorkCards(editions).single()
            assertEquals(work.getValue("workId").jsonPrimitive.content, card.tag)
            assertEquals(work.getValue("title").jsonPrimitive.content, card.title)
            assertEquals(editions.map { it.first }, card.editions.map { it.slug })
            val standardSources = card.editions.map { edition ->
                if (edition.source == LibraryEditionSource.FAWAZ_ALTERNATE) {
                    "fawazAlternate"
                } else {
                    edition.source?.name?.lowercase()
                }
            }
            assertEquals(editions.map { it.second }, standardSources)
            val preferred =
                work["preferredSlug"]?.jsonPrimitive?.contentOrNull ?: editions.first().first
            assertEquals(preferred, card.defaultEdition.slug)
        }
    }

    @Test
    fun sameWorkCollapsesWithoutChangingAnyEditionRoute() {
        val supplied = listOf(
            "bukhari" to "Sahih al-Bukhari",
            "muslim" to "Sahih Muslim",
            "samt-bukhari" to "Sahih al-Bukhari (Samt)",
            "fawaz-ara-bukhari1" to "Sahih al Bukhari",
            "fawaz-ara-bukhari" to "Sahih al Bukhari"
        )
        val cards = libraryWorkCards(supplied)
        assertEquals(listOf("bukhari", "muslim"), cards.map { it.key })
        val bukhari = cards.first()
        assertEquals("Sahih al-Bukhari", bukhari.title)
        assertEquals(
            listOf("bukhari", "samt-bukhari", "fawaz-ara-bukhari", "fawaz-ara-bukhari1"),
            bukhari.editions.map { it.slug }
        )
        assertEquals(
            listOf(
                LibraryEditionSource.STANDARD,
                LibraryEditionSource.SAMT,
                LibraryEditionSource.FAWAZ,
                LibraryEditionSource.FAWAZ_ALTERNATE
            ),
            bukhari.editions.map { it.source }
        )
        assertEquals("Sahih al Bukhari", bukhari.editions.last().name)
    }

    @Test
    fun noTitleOrPrefixJoinAndNoInventedOrDuplicateCatalogRows() {
        assertTrue(libraryWorkCards(emptyList()).isEmpty())
        val rows = listOf(
            "samt-muslim" to "Sahih Muslim",
            "hadeethenc-pilot" to "Sahih Muslim",
            "fawaz-ara-muslim2" to "Sahih Muslim",
            "fawaz-ara-muslim1" to "Sahih Muslim",
            "fawaz-ara-muslim1" to "New duplicate is ignored"
        )
        val cards = libraryWorkCards(rows)
        assertEquals(
            listOf("muslim", "hadeethenc-pilot", "fawaz-ara-muslim2"),
            cards.map {
                it.key
            }
        )
        assertEquals(
            rows.map {
                it.first
            }.toSet(),
            cards.flatMap { it.editions }.map { it.slug }.toSet()
        )
        assertEquals(
            listOf("samt-muslim", "fawaz-ara-muslim1"),
            cards.first().editions.map {
                it.slug
            }
        )
        assertEquals("Sahih Muslim", cards.first().editions.last().name)
        assertEquals("hadeethenc-pilot", cards[1].editions.single().slug)
        assertEquals("fawaz-ara-muslim2", cards[2].editions.single().slug)
    }

    @Test
    fun libraryDefaultsToAuthorizedOriginalFawazWithoutReplacingExactAlternatives() {
        val standard = "bukhari" to "Sahih al-Bukhari"
        val samt = "samt-bukhari" to "Sahih al-Bukhari (Samt)"
        val original = "fawaz-ara-bukhari" to "Sahih al Bukhari"
        val alternate = "fawaz-ara-bukhari1" to "Sahih al Bukhari"
        val card = libraryWorkCards(listOf(standard, samt, alternate, original)).single()
        fun opening(
            language: String,
            pin: String? = null,
            recent: String? = null,
            installed: String? = null
        ) = card.readingEdition(language, pin, recent) { it == installed }.slug

        assertEquals(standard.first, opening("en"))
        val offline = card.readingEdition("en", null, null, offlineBase = samt.first) { false }
        assertEquals(samt.first, offline.slug)
        val overridden = card.readingEdition("en", null, null, supportsStandard = false) { false }
        assertEquals(original.first, overridden.slug)
        val partial = libraryWorkCards(listOf(standard, samt)).single()
        val fallback = partial.readingEdition("en", null, null, supportsStandard = false) { false }
        assertEquals(samt.first, fallback.slug)
        assertEquals(original.first, opening("ru"))
        assertEquals(original.first, opening("ar"))
        assertEquals(original.first, opening("en", recent = original.first))
        assertEquals(standard.first, opening("ru", recent = standard.first))
        assertEquals(samt.first, opening("en", pin = samt.first, recent = standard.first))
        assertEquals(standard.first, opening("en", pin = "unverified"))
        assertEquals(samt.first, opening("ru", installed = samt.first))
        assertEquals(
            original.first,
            libraryWorkCards(
                listOf(standard, samt, alternate, original)
            ).single().defaultEdition.slug
        )
        assertEquals(
            standard.first,
            libraryWorkCards(listOf(standard, samt, alternate)).single().defaultEdition.slug
        )
        assertEquals(
            samt.first,
            libraryWorkCards(listOf(samt, alternate)).single().defaultEdition.slug
        )
        assertEquals(
            alternate.first,
            libraryWorkCards(listOf(alternate)).single().defaultEdition.slug
        )
        assertEquals(
            "hadeethenc-pilot",
            libraryWorkCards(listOf("hadeethenc-pilot" to "Pilot")).single().defaultEdition.slug
        )
    }

    @Test
    fun laterPageCanAddEditionToAnEarlierCardWithoutChangingItsKeyOrPosition() {
        val pageOne = listOf("bukhari" to "Sahih al-Bukhari", "mishkat-al-masabih" to "Mishkat")
        val previous = libraryWorkCards(pageOne)
        val continued = libraryWorkCards(pageOne + ("samt-bukhari" to "Sahih al-Bukhari (Samt)"))
        assertEquals(previous.map { it.key }, continued.map { it.key })
        assertEquals(previous.last(), continued.last())
        assertEquals(listOf("bukhari", "samt-bukhari"), continued.first().editions.map { it.slug })
    }
}
