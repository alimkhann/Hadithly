package com.hadithly.app

import com.hadithly.app.core.data.AuthenticityClaim
import com.hadithly.app.core.data.ReaderHadith
import com.hadithly.app.core.data.ReaderTranslation
import com.hadithly.app.core.offline.LayeredReadingTranslation
import com.hadithly.app.core.offline.LayeredTranslationOption
import com.hadithly.app.core.preferences.PublishedReadingSource
import com.hadithly.app.core.preferences.UnifiedReadingProfile
import com.hadithly.app.features.reader.LayeredPublishedPassage
import com.hadithly.app.features.reader.ReaderNeighborPublications
import com.hadithly.app.features.reader.publishedArabicVisible
import com.hadithly.app.features.reader.publishedTranslationRequested
import com.hadithly.app.features.reader.resolvePublishedReading
import java.io.File
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PublishedReadingPolicyTest {
    @Serializable
    private data class Vector(
        val name: String,
        val locale: String,
        val primary: String,
        val allowFallback: Boolean,
        val candidates: List<List<String>>,
        val reads: List<String>,
        val outcome: String
    )

    @Test
    fun pinnedEditionAndFallbackAreRetainedAcrossLanguageChanges() {
        val source = PublishedReadingSource("ru", "pinned")
        val pinned = UnifiedReadingProfile(preferredSource = source)
        val changed = pinned.forLanguage("en")
        assertEquals(null, changed.preferredFor("en"))
        assertTrue(changed.allowsResolution("en"))
        val restored = changed.forLanguage("ru")
        assertEquals(source, restored.preferredFor("ru"))
        assertFalse(restored.allowsResolution("ru"))
        val relaxed = pinned.copy(fillsMissing = true).forLanguage("en").forLanguage("ru")
        assertEquals(source, relaxed.preferredFor("ru"))
        assertTrue(relaxed.allowsResolution("ru"))
    }

    @Test
    fun arabicLocaleDoesNotRenderBlankWhenArabicWasHidden() {
        assertTrue(publishedArabicVisible(layered = true, locale = "ar", preference = false))
        assertFalse(publishedArabicVisible(layered = true, locale = "ru", preference = false))
    }

    @Test
    fun hiddenTranslationDoesNotFetchPrimaryOrComparisonUnlessExactPrimaryPinned() {
        assertFalse(publishedTranslationRequested("en", visible = false))
        assertFalse(publishedTranslationRequested("ru", visible = false))
        assertTrue(publishedTranslationRequested("en", visible = false, exactPin = true))
        assertTrue(publishedTranslationRequested("en", visible = true))
        assertFalse(publishedTranslationRequested("ar", visible = true, exactPin = true))
    }

    @Test
    fun neighborPublicationCacheIsBoundedAndRequiresExactRowScopeAndPermission() {
        val first = ReaderHadith(
            _id = "one", provider = "layered", canonicalId = "one", providerHadithId = "one",
            collectionSlug = "book", arabicText = "text", volumeId = "chapter",
            referenceDisplay = "1", collectionName = "Book",
            authenticity = AuthenticityClaim("unknown", null, "none", "Print", "Publisher", "", ""),
            layeredArabicIndexSHA256 = "index"
        )
        val second = first.copy(_id = "two", canonicalId = "two", providerHadithId = "two")
        val third = first.copy(_id = "three", canonicalId = "three", providerHadithId = "three")
        val option = LayeredTranslationOption("en", "digest", "Publisher", "Edition", "Revision")
        val block = LayeredPublishedPassage("en", option.outcome("ready"), null, null, false, false)
        val cache = ReaderNeighborPublications<String>()
        cache.remember("account+edition+profile", first, block)
        assertEquals(block, cache.read("account+edition+profile", first) { true })
        assertEquals(null, cache.read("other-account", first) { true })
        assertEquals(null, cache.read("account+edition+profile", first) { false })
        assertEquals(
            null,
            cache.read(
                "account+edition+profile",
                first.copy(layeredArabicIndexSHA256 = "changed")
            ) {
                true
            }
        )
        cache.remember("account+edition+profile", second, block)
        cache.remember("account+edition+profile", third, block)
        assertEquals(null, cache.read("account+edition+profile", first) { true })
        assertEquals(block, cache.read("account+edition+profile", second) { true })
        assertEquals(2, cache.authorizedBlocks("account+edition+profile") { true }.size)
        assertTrue(cache.authorizedBlocks("account+edition+profile") { false }.isEmpty())
        cache.remember("other-account", first, block.copy(primary = option.outcome("missingText")))
        assertEquals(null, cache.read("other-account", first) { true })
        assertEquals(null, cache.read("account+edition+profile", second) { true })
        val arabicOnly = block.copy(primary = null)
        cache.remember("other-account", first, arabicOnly)
        assertEquals(arabicOnly, cache.read("other-account", first) { true })
        cache.clear()
        assertEquals(null, cache.read("other-account", first) { true })
    }

    @Test
    fun automaticSelectionChecksAlternativesOnlyForAnExactOmission() = runBlocking {
        val first = LayeredTranslationOption("ru", "a", "Publisher", "A", "1")
        val alternate = first.copy(manifestDigest = "b", editionId = "B")
        var lookups = 0
        suspend fun resolve(state: String) = resolvePublishedReading(
            "ru",
            null,
            UnifiedReadingProfile().allowsResolution("ru"),
            {
                lookups++
                listOf(first, alternate)
            }
        ) { _, digest ->
            if (digest == null) first.outcome(state) else alternate.outcome("ready")
        }
        assertEquals(first, resolve("ready").option)
        assertEquals(0, lookups)
        val recovered = resolve("missingText")
        assertEquals(alternate, recovered.option)
        assertTrue(recovered.filledFromAlternative)
        assertEquals(1, lookups)
    }

    @Test
    fun usesSharedStrictAndFallbackContract() = runBlocking {
        val fixture = generateSequence(File(".").canonicalFile) { it.parentFile }
            .map { it.resolve("testdata/unified-reading-selection.json") }
            .first { it.isFile }
        val vectors = Json.decodeFromString<List<Vector>>(fixture.readText())
        assertTrue(vectors.size >= 7)
        for (vector in vectors) {
            val reads = mutableListOf<String>()
            val candidates = vector.candidates.associate { (locale, digest, state) ->
                digest to
                    (
                        LayeredTranslationOption(
                            locale,
                            digest,
                            "Publisher",
                            "Edition",
                            "Revision"
                        ) to
                            state
                        )
            }
            val options = candidates.values.map { it.first }
            val result =
                resolvePublishedReading(
                    vector.locale,
                    vector.primary,
                    vector.allowFallback,
                    { options }
                ) {
                        locale,
                        digest
                    ->
                    assertEquals(vector.name, vector.locale, locale)
                    reads.add(checkNotNull(digest))
                    val (option, state) = candidates.getValue(digest)
                    option.outcome(state)
                }
            assertEquals(vector.name, vector.reads, reads)
            val (option, _) = candidates.getValue(reads.last())
            val expectedOption = if (vector.outcome ==
                "missingText"
            ) {
                candidates.getValue(vector.primary).first
            } else {
                option
            }
            assertEquals(vector.name, expectedOption.outcome(vector.outcome), result.result)
        }
    }

    private fun LayeredTranslationOption.outcome(state: String): LayeredReadingTranslation =
        when (state) {
            "missingText" -> LayeredReadingTranslation.MissingText(this)
            "ready" -> LayeredReadingTranslation.Available(
                ReaderTranslation(
                    manifestDigest,
                    "Whole text",
                    source = "official",
                    sourceLabel = label,
                    cached = true
                ),
                this,
                100.0
            )
            "accessUnavailable" -> LayeredReadingTranslation.AccessUnavailable
            "notDownloaded" -> LayeredReadingTranslation.NotDownloaded
            "offline" -> LayeredReadingTranslation.Offline
            "unverifiedMapping" -> LayeredReadingTranslation.UnverifiedMapping
            else -> error("Unsupported conformance outcome: $state")
        }
}
