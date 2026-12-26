package com.hadithly.app

import com.hadithly.app.core.data.CollectionProgressSummary
import com.hadithly.app.core.data.HadithRef
import com.hadithly.app.core.data.ProgressEntry
import com.hadithly.app.core.data.ReadingPosition
import com.hadithly.app.core.data.UserLibraryModel.LoadState
import com.hadithly.app.core.offline.OfflineStore.LayeredLibraryAvailability
import com.hadithly.app.features.library.GuestLibraryPosition
import com.hadithly.app.features.library.LibraryEditionSource
import com.hadithly.app.features.library.libraryWorkCards
import com.hadithly.app.features.library.recentEdition
import com.hadithly.app.features.library.summaryFor
import java.io.File
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class LibraryEditionsTest {
    @Test
    fun progressFallbackUsesOnlyExactReadyPositionAndKeepsAuthoritativeNumbers() {
        val slug = "samt-bukhari"
        val other = "fawaz-ara-bukhari"
        val entry = ProgressEntry(
            slug,
            HadithRef("row", slug, "Collection", "2", "9", "", "", ""),
            ReadingPosition.legacy(slug, "9", "2", 1000.0),
            1000.0
        )
        assertEquals(null, summaryFor(slug, null, emptyList(), LoadState.Loading))
        assertEquals(null, summaryFor(slug, null, emptyList(), LoadState.Failed))
        assertEquals("unopened", summaryFor(slug, null, emptyList(), LoadState.Ready)?.state)
        assertEquals("unopened", summaryFor(other, null, listOf(entry), LoadState.Ready)?.state)
        assertEquals(
            CollectionProgressSummary(slug, "in_progress"),
            summaryFor(slug, null, listOf(entry), LoadState.Ready)
        )
        assertEquals(
            "stale",
            summaryFor(slug, null, listOf(entry.copy(hadith = null)), LoadState.Ready)?.state
        )
        assertEquals(
            "in_progress",
            summaryFor(
                slug,
                null,
                emptyList(),
                LoadState.Ready,
                GuestLibraryPosition(true, 2000)
            )?.state
        )
        assertEquals(
            "stale",
            summaryFor(
                slug,
                null,
                emptyList(),
                LoadState.Ready,
                GuestLibraryPosition(false, 2000)
            )?.state
        )
        val legacyUnavailable = CollectionProgressSummary(slug, "unavailable")
        assertEquals(
            "in_progress",
            summaryFor(slug, legacyUnavailable, listOf(entry), LoadState.Ready)?.state
        )
        assertEquals(
            "unopened",
            summaryFor(slug, legacyUnavailable, emptyList(), LoadState.Ready)?.state
        )
        assertEquals(
            legacyUnavailable,
            summaryFor(slug, legacyUnavailable, emptyList(), LoadState.Failed)
        )
        val authoritative = CollectionProgressSummary(slug, "completed", 40.0, 40.0)
        assertEquals(authoritative, summaryFor(slug, authoritative, emptyList(), LoadState.Failed))
    }

    @Test
    fun authoritativeCatalogNeverInventsUnavailableStandardRoutesAndMatchesCanonicalArtwork() {
        val admitted = listOf(
            "fawaz-ara-abudawud",
            "fawaz-ara-muslim",
            "bukhari",
            "fawaz-ara-bukhari"
        )
            .map { it to it }
        val rows = com.hadithly.app.features.library.readerCatalogRows(admitted, true)
        assertEquals(
            listOf("bukhari", "fawaz-ara-bukhari", "fawaz-ara-muslim", "fawaz-ara-abudawud"),
            rows.map { it.first }
        )
        val groups = libraryWorkCards(rows)
        assertEquals(listOf("bukhari", "muslim", "abu-dawood"), groups.map { it.tag })
        val muslim = groups.single { it.tag == "muslim" }
        assertEquals("fawaz-ara-muslim", muslim.defaultEdition.slug)
        assertEquals(
            2,
            com.hadithly.app.features.library.libraryCoverPosition(muslim.defaultEdition.slug)
        )
        assertTrue(
            groups.flatMap { it.editions }.none {
                it.slug == "muslim" ||
                    it.slug == "mishkat-al-masabih"
            }
        )
        assertEquals(
            listOf("fawaz-ara-bukhari", "fawaz-ara-muslim", "fawaz-ara-abudawud"),
            com.hadithly.app.features.today.availableHomeStartCollections(rows).map { it.second }
        )
        assertTrue(com.hadithly.app.features.library.readerCatalogRows(emptyList(), true).isEmpty())
        assertEquals(
            7,
            com.hadithly.app.features.library.readerCatalogRows(emptyList(), false).size
        )
    }

    @Test
    fun authoredCoverAliasesShareTheSameFrontAndNeverUseCatalogPosition() {
        val fixture = generateSequence(File(".").canonicalFile) { it.parentFile }
            .map { File(it, "shared/book-jackets/catalog.json") }.first { it.isFile }
        val catalog = com.hadithly.app.features.library.CatalogBookArtwork.parse(fixture.readText())
        val malik = requireNotNull(catalog["samt-muwatta-malik"])
        assertEquals("muwatta-malik", malik.key)
        assertEquals(malik, catalog["fawaz-ara-malik"])
        assertTrue(File(fixture.parentFile, requireNotNull(malik.coverPath)).isFile)
        assertTrue(File(fixture.parentFile, requireNotNull(malik.texturePath)).isFile)
        assertEquals("muslim", catalog["fawaz-ara-muslim"]?.key)
        assertEquals(false, catalog["fawaz-ara-muslim"]?.generated)
        assertEquals(null, catalog["unknown-unmapped-book"])
    }

    @Test
    fun captionShowsOnlyVerifiedLanguageAndDoesNotMistakePreferenceForAvailability() {
        assertEquals("ar", LayeredLibraryAvailability("ru", 5758, null, false).displayLocale)
        assertEquals("ar", LayeredLibraryAvailability("ru", null, null, false).displayLocale)
        assertEquals("ar", LayeredLibraryAvailability("kk", 42, 0, false).displayLocale)
        assertEquals("ar", LayeredLibraryAvailability("kk", 42, 43, false).displayLocale)
        assertEquals("ru", LayeredLibraryAvailability("ru", 7565, 7477, true).displayLocale)
        assertEquals("kk", LayeredLibraryAvailability("kk", 42, 41, false).displayLocale)
        assertEquals("ar", LayeredLibraryAvailability("ar", 42, null, true).displayLocale)
    }

    @Test
    fun freshTapUsesTheHighestVerifiedCanonicalCountThenFraction() {
        val stock = "bukhari"
        val russian = "fawaz-ara-bukhari"
        val later = "samt-bukhari"
        fun count(translated: Int, total: Int) =
            LayeredLibraryAvailability("ru", total, translated, false)
        val coverage = mapOf(
            stock to count(8, 42),
            russian to count(9, 38),
            later to count(18, 30),
            "unrelated" to count(1, 1)
        )
        for (slugs in listOf(listOf(stock, russian, later), listOf(later, stock, russian))) {
            val work = libraryWorkCards(slugs.map { it to it }).single()
            assertTrue(work.mayHaveUnloadedEditions(catalogIncomplete = true))
            val recent = work.editions.single { it.slug == stock }
            assertEquals(russian, work.offlineFallback(recent) { it == russian }.slug)
            assertEquals(recent, work.offlineFallback(recent) { true })
            assertEquals(recent, work.offlineFallback(recent) { false })
            assertEquals(later, work.freshEdition(recent, coverage::get).slug)
            assertEquals(recent, work.freshEdition(recent) { count(8, 42) })
            assertEquals(recent, work.freshEdition(recent) { null })
            for (invalid in listOf(count(9, 8), count(0, 0), count(-1, 30), count(1, 131073))) {
                val invalidCoverage = mapOf(later to invalid)
                assertEquals(recent, work.freshEdition(recent, invalidCoverage::get))
            }
            val close = mapOf(stock to count(131070, 131071), later to count(131071, 131072))
            assertEquals(later, work.freshEdition(recent, close::get).slug)
            val differentSizes = mapOf(stock to count(600, 3_000), later to count(500, 750))
            assertEquals(stock, work.freshEdition(recent, differentSizes::get).slug)
            val tied = mapOf(stock to count(600, 3_000), later to count(600, 750))
            assertEquals(later, work.freshEdition(recent, tied::get).slug)
            assertEquals(
                russian,
                work.freshEdition(recent) { if (it == russian) count(7477, 7565) else null }.slug
            )
        }
    }

    @Test
    fun aReceiptPinsItsOwnEditionAndCannotMoveToAnotherWork() {
        val standard = "bukhari"
        val fawaz = "fawaz-ara-bukhari"
        val work = libraryWorkCards(listOf(standard to "Bukhari", fawaz to "Fawaz")).single()
        fun entry(slug: String, at: Double, anchor: String = slug) = ProgressEntry(
            slug,
            HadithRef("row-$slug", slug, "Collection", "2", "9", "", "", ""),
            ReadingPosition.legacy(anchor, "9", "2", at),
            at
        )
        val selected = recentEdition(
            work,
            listOf(
                entry(standard, 1_000.0),
                entry(fawaz, 2_000.0),
                entry("muslim", 3_000.0),
                entry(standard, 4_000.0, "muslim")
            )
        )
        assertEquals(fawaz, selected?.slug)
    }

    @Test
    fun exactEnglishDisplayTitlesPreservePublisherNamesAndRoutes() {
        val fixture = generateSequence(File(".").canonicalFile) { it.parentFile }
            .map { it.resolve("testdata/collection-display-titles.json") }
            .first { it.isFile }
        val titles = Json.parseToJsonElement(fixture.readText()).jsonObject
        val original = "اسم المجموعة"
        for ((title, aliases) in titles) {
            for (alias in aliases.jsonArray) {
                val slug = alias.jsonPrimitive.content
                val card = libraryWorkCards(listOf(slug to original)).single()
                assertEquals(title, card.title)
                assertEquals(slug, card.editions.single().slug)
                assertEquals(original, card.editions.single().name)
            }
        }
        assertEquals(
            original,
            libraryWorkCards(listOf("samt-nasaikubra-future" to original)).single().title
        )
        val cards = libraryWorkCards(
            listOf(
                "samt-nasai" to original,
                "samt-nasaikubra" to original,
                "samt-bayhaqi" to original
            )
        )
        assertEquals(3, cards.size)
        assertEquals(3, cards.map { it.title }.distinct().size)
    }

    @Test
    fun englishDisplayReferenceOnlyReplacesAnExactCollectionTitle() {
        val original = "صحيح البخاري"
        fun display(slug: String, reference: String) =
            com.hadithly.app.features.library.collectionDisplayReference(slug, original, reference)
        assertEquals("Sahih al-Bukhari · 73", display("fawaz-ara-bukhari", original + " · 73"))
        assertEquals("Sahih al-Bukhari", display("fawaz-ara-bukhari", original))
        assertEquals("Sahih al-Bukhari", display("fawaz-ara-bukhari", ""))
        assertEquals(original + " note", display("fawaz-ara-bukhari", original + " note"))
        assertEquals("Edition citation: 73", display("fawaz-ara-bukhari", "Edition citation: 73"))
        assertEquals(original + " · 73", display("unknown", original + " · 73"))
    }

    @Test
    fun officialSunnahComEditionCollapsesOnlyAtWorkLevelAndNeverOverwritesItsProviderRoute() {
        val admitted = listOf(
            "bukhari", "sunnah-com-bukhari", "fawaz-ara-bukhari",
            "sunnah-com-nasai", "samt-nasaikubra", "sunnah-com-forty",
            "sunnah-com-nawawi40", "fawaz-ara-nawawi", "sunnah-com-qudsi40", "fawaz-ara-qudsi",
            "sunnah-com-riyadussalihin", "sunnah-com-unknown"
        ).map { it to it }
        val cards = libraryWorkCards(admitted)
        val bukhari = cards.single { it.tag == "bukhari" }
        assertEquals(
            setOf("bukhari", "sunnah-com-bukhari", "fawaz-ara-bukhari"),
            bukhari.editions.map {
                it.slug
            }.toSet()
        )
        assertEquals(
            LibraryEditionSource.SUNNAH_COM,
            bukhari.editions.single {
                it.slug ==
                    "sunnah-com-bukhari"
            }.source
        )
        assertEquals(
            LibraryEditionSource.STANDARD,
            bukhari.editions.single {
                it.slug == "bukhari"
            }.source
        )
        assertEquals("fawaz-ara-bukhari", bukhari.defaultEdition.slug)
        assertEquals(
            "sunnah-com-bukhari",
            bukhari.readingEdition("ru", "sunnah-com-bukhari", null) {
                false
            }.slug
        )
        assertEquals(
            "sunnah-com-nasai",
            cards.single {
                it.tag == "sunan-nasai"
            }.editions.single().slug
        )
        assertEquals(
            "samt-nasaikubra",
            cards.single {
                it.tag == "samt-nasaikubra"
            }.editions.single().slug
        )
        assertEquals(2, cards.single { it.tag == "fawaz-ara-nawawi" }.editions.size)
        assertEquals(1, cards.single { it.tag == "sunnah-com-forty" }.editions.size)
        assertEquals(1, cards.single { it.tag == "sunnah-com-qudsi40" }.editions.size)
        assertEquals(
            "Riyad as-Salihin",
            cards.single {
                it.tag == "sunnah-com-riyadussalihin"
            }.title
        )
        assertEquals(null, cards.single { it.tag == "sunnah-com-unknown" }.editions.single().source)
        assertTrue(com.hadithly.app.features.library.readerCatalogRows(emptyList(), true).isEmpty())
    }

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
    fun muslimCatalogPagesRemainOneExactWorkWithoutInventingUnadmittedEditions() {
        val first = listOf(
            "fawaz-ara-muslim" to "Sahih Muslim",
            "fawaz-ara-muslim1" to "Sahih Muslim"
        )
        assertTrue(
            libraryWorkCards(first).single().mayHaveUnloadedEditions(catalogIncomplete = true)
        )
        val admitted = first + listOf(
            "muslim" to "Sahih Muslim",
            "samt-muslim" to "Sahih Muslim",
            "sunnah-com-muslim" to "Sahih Muslim"
        )
        val group = libraryWorkCards(admitted).single()
        assertEquals("muslim", group.key)
        assertEquals(admitted.map { it.first }.toSet(), group.editions.map { it.slug }.toSet())
        assertTrue(group.editions.none { it.slug == "mhashim6-muslim" })
        assertFalse(group.mayHaveUnloadedEditions(catalogIncomplete = false))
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
