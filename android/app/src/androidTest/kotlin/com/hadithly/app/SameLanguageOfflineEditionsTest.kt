package com.hadithly.app

import androidx.test.platform.app.InstrumentationRegistry
import com.hadithly.app.core.offline.AuthorizedLayer
import com.hadithly.app.core.offline.LayeredAccess
import com.hadithly.app.core.offline.LayeredArtifact
import com.hadithly.app.core.offline.LayeredContent
import com.hadithly.app.core.offline.LayeredContentClient
import com.hadithly.app.core.offline.LayeredEdition
import com.hadithly.app.core.offline.LayeredHeading
import com.hadithly.app.core.offline.LayeredIndexEntry
import com.hadithly.app.core.offline.LayeredInstallation
import com.hadithly.app.core.offline.LayeredInstalledAccess
import com.hadithly.app.core.offline.LayeredLicense
import com.hadithly.app.core.offline.LayeredManifest
import com.hadithly.app.core.offline.LayeredPassage
import com.hadithly.app.core.offline.LayeredReaderSession
import com.hadithly.app.core.offline.LayeredReadingTranslation
import com.hadithly.app.core.offline.LayeredSelection
import java.io.File
import java.io.IOException
import java.nio.file.Files
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.encodeToString
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class SameLanguageOfflineEditionsTest {
    @Test fun keepsExactInstalledPublishersAcrossSearchRollbackAndWithdrawal(): Unit = runBlocking {
        val fixture = Fixture()
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val directory = Files.createTempDirectory(context.cacheDir.toPath(), "same-locale").toFile()
        try {
            val initial = LayeredInstallation(directory, "0.1.1")
            fixture.install(initial, fixture.a1)
            fixture.install(initial, fixture.b1)
            fixture.writeLegacyRecord(directory)
            val migrated = LayeredInstallation(directory, "0.1.1")
            assertEquals(fixture.a1, migrated.active(Fixture.SLUG, "en")?.translation)
            assertEquals(
                listOf(fixture.a1),
                migrated.activeTranslations(Fixture.SLUG, fixture.arabic.access.manifestSHA256)
                    .map { it.layer }
            )
            assertTrue(
                migrated.rollback(
                    Fixture.SLUG,
                    "en",
                    "publisher-b",
                    fixture.b1.access.manifestSHA256,
                    check = fixture::check
                )
            )
            fixture.install(migrated, fixture.a2)
            fixture.install(migrated, fixture.b2)

            val reopened = LayeredInstallation(directory, "0.1.1")
            val client = checkNotNull(LayeredContentClient.local("http://127.0.0.1:65534"))
            val reader = LayeredReaderSession(
                checkNotNull(reopened.active(Fixture.SLUG, "en")),
                reopened,
                client,
                "0.1.1",
                source = LayeredReaderSession.Source.OFFLINE_RECEIPT
            )
            val a2 = fixture.a2.access.manifestSHA256
            val b2 = fixture.b2.access.manifestSHA256
            val a1 = fixture.a1.access.manifestSHA256
            val b1 = fixture.b1.access.manifestSHA256
            val choices = reader.translationChoices(networkAvailable = false).options
            assertEquals(setOf(a2, b2), choices.map { it.manifestDigest }.toSet())
            assertEquals(a2, choices.single { it.isDefault == true }.manifestDigest)

            val meaning = reader.search("намерение", "ar", networkAvailable = false).single()
            assertEquals(fixture.arabic.access.manifestSHA256, meaning.searchDigest)
            val target = checkNotNull(reader.searchLocation(meaning, "ar"))
            assertEquals(
                Fixture.PASSAGE,
                reader.page(target.volumeId, 0, target).items.single().canonicalId
            )
            assertTrue(reader.search("no intention", "ar", networkAvailable = false).isEmpty())
            val references = reader.search(
                "niyyah",
                "ar",
                referencesOnly = true,
                networkAvailable = false
            )
            assertTrue(references.isEmpty())
            val lexical = reader.search("بالنيات", "ar", networkAvailable = false).single()
            assertEquals(meaning.canonicalId, lexical.canonicalId)
            val defaultMiss = reader.search("bluequasar", "en", networkAvailable = false)
            assertTrue(defaultMiss.isEmpty())
            val exactHit = reader.search(
                "bluequasar",
                "en",
                networkAvailable = false,
                preferredDigest = b2
            ).single()
            assertEquals("713", exactHit.referenceDisplay)
            val localAlias = reader.search("108", "ar", networkAvailable = false).single()
            assertEquals("713", localAlias.referenceDisplay)
            assertEquals(exactHit.canonicalId, localAlias.canonicalId)
            val anchor = checkNotNull(reader.searchLocation(exactHit, "en"))
            val place = reader.page(anchor.volumeId, 0, anchor).items.single()
            assertEquals(Fixture.PASSAGE, place.canonicalId)
            assertEquals(b2, exactHit.searchDigest)
            assertEquals(fixture.b2.manifest.edition.publisher, exactHit.searchSource)
            val bIndex = File(directory, "search-v1/${Fixture.SLUG}/$b2.sqlite")
            assertTrue(bIndex.exists())
            File(bIndex.parentFile, "$a2.sqlite").copyTo(bIndex, overwrite = true)
            assertTrue(
                reader.search("amberquasar", "en", networkAvailable = false, preferredDigest = b2)
                    .isEmpty()
            )
            assertEquals(
                b2,
                reader.search("bluequasar", "en", networkAvailable = false, preferredDigest = b2)
                    .single().searchDigest
            )

            val stale = checkNotNull(place.layeredArabicEdition).copy(revision = "stale")
            for (other in listOf(
                place.copy(layeredArabicEdition = stale),
                place.copy(layeredArabicIndexSHA256 = "0".repeat(64)),
                place.copy(volumeId = "other-volume")
            )) {
                assertEquals(
                    LayeredReadingTranslation.UnverifiedMapping,
                    reader.readingTranslation(other, "en", b2, networkAvailable = false)
                )
            }

            suspend fun rendered(digest: String) =
                reader.readingTranslation(place, "en", digest, networkAvailable = false)
                    as? LayeredReadingTranslation.Available

            assertEquals("amberquasar", rendered(a2)?.text?.translation)
            assertEquals("redquasar", rendered(a1)?.text?.translation)
            assertEquals(
                a1,
                reader.search("redquasar", "en", networkAvailable = false, preferredDigest = a1)
                    .single().searchDigest
            )
            assertEquals("bluequasar", rendered(b2)?.text?.translation)
            assertEquals(fixture.b2.manifest.edition.publisher, rendered(b2)?.option?.publisher)
            assertTrue(
                reopened.rollback(Fixture.SLUG, "en", "publisher-a", a2, check = fixture::check)
            )
            assertEquals(fixture.a1, reopened.active(Fixture.SLUG, "en")?.translation)
            assertEquals(fixture.b2, reopened.active(Fixture.SLUG, "en", b2)?.translation)

            val base = fixture.arabic.access
            reopened.recordAuthorization(
                Fixture.SLUG,
                "en",
                base.manifestSHA256,
                a1,
                LayeredInstalledAccess(base)
            )
            assertNull(reopened.active(Fixture.SLUG, "en")?.translation)
            assertNotNull(reopened.active(Fixture.SLUG, "en", b2))
            assertEquals("bluequasar", rendered(b2)?.text?.translation)
            reopened.remove(Fixture.SLUG, "en", "publisher-a", a2)

            reopened.recordAuthorization(
                Fixture.SLUG,
                "en",
                base.manifestSHA256,
                b1,
                LayeredInstalledAccess(base)
            )
            assertFalse(
                reopened.rollback(Fixture.SLUG, "en", "publisher-b", b2, check = fixture::check)
            )
            assertTrue(bIndex.exists())
            val afterRemoval = LayeredInstallation(directory, "0.1.1")
            assertNotNull(afterRemoval.active(Fixture.SLUG, "ar"))
            assertNull(afterRemoval.active(Fixture.SLUG, "en", a2))
            val coldHits = afterRemoval.search(
                Fixture.SLUG,
                base.manifestSHA256,
                "en",
                "bluequasar",
                10,
                translationDigest = b2
            )
            assertEquals(b2, coldHits.single().searchDigest)
            reopened.recordAuthorization(Fixture.SLUG, "ar", base.manifestSHA256, null, null)
            assertNull(reader.searchLocation(meaning, "ar"))
            val revoked = runCatching { reader.search("niyyah", "ar", networkAvailable = false) }
            assertTrue(revoked.exceptionOrNull() is IOException)
        } finally {
            directory.deleteRecursively()
        }
    }

    internal class Fixture {
        private val objects = mutableMapOf<String, ByteArray>()
        private val contentDigest = LayeredContent.digest(
            "synthetic Arabic base".encodeToByteArray()
        )
        val arabic = layer("ar", "reference", "1", "الأعمال بالنيات")
        val a1 = layer("en", "publisher-a", "1", "redquasar")
        val a2 = layer("en", "publisher-a", "2", "amberquasar")
        val b1 = layer("en", "publisher-b", "1", "greenquasar")
        val b2 = layer("en", "publisher-b", "2", "bluequasar")

        private fun objectReceipt(bytes: ByteArray): LayeredArtifact {
            val digest = LayeredContent.digest(bytes)
            objects[digest] = bytes
            return LayeredArtifact(digest, bytes.size)
        }

        private fun layer(
            locale: String,
            id: String,
            revision: String,
            text: String
        ): AuthorizedLayer {
            val url = "https://example.invalid/$id"
            val base = locale == "ar"
            val row = LayeredPassage(
                PASSAGE,
                "$id-$revision",
                text,
                listOf(
                    LayeredPassage.PrintedNumber("fawaz-book-10", "108"),
                    LayeredPassage.PrintedNumber("fawaz", "713")
                ),
                bookId = if (base) "book-1" else null,
                grades = if (base) emptyList() else null
            )
            val bytes = LayeredContent.json.encodeToString(row).encodeToByteArray()
            val index =
                listOf(LayeredIndexEntry(PASSAGE, 1, bytes.size, LayeredContent.digest(bytes)))
            val headings = if (base) {
                val values = listOf(
                    LayeredHeading(LayeredHeading.Kind.VOLUME, "volume-1", "Fixture volume"),
                    LayeredHeading(LayeredHeading.Kind.BOOK, "book-1", "Fixture book")
                )
                listOf(
                    LayeredManifest.OutlineShard(
                        "volume-1",
                        values.size,
                        objectReceipt(
                            LayeredContent.json.encodeToString(values).encodeToByteArray()
                        )
                    )
                )
            } else {
                null
            }
            val compatibleIndex = if (base) null else arabic.manifest.shards.single().index.sha256
            val manifest = LayeredManifest(
                "hadithly-offline-manifest",
                3,
                if (base) "base" else "pack",
                SLUG,
                "Synthetic same-language fixture",
                LayeredEdition(id, "Fixture $id", url, revision, LayeredContent.digest(bytes)),
                locale,
                "0.1.0",
                1,
                LayeredLicense(
                    id,
                    "Fixture $id",
                    url,
                    LayeredLicense.Terms("verified", "Synthetic", url, true, true, true, 1.0)
                ),
                listOf(
                    LayeredManifest.PassageShard(
                        "volume-1",
                        1,
                        objectReceipt(
                            LayeredContent.json.encodeToString(index).encodeToByteArray()
                        ),
                        objectReceipt(byteArrayOf('['.code.toByte()) + bytes + ']'.code.toByte()),
                        firstPosition = if (base) 1 else null,
                        arabicIndexSHA256 = compatibleIndex
                    )
                ),
                headings,
                arabicContentSHA256 = if (base) null else contentDigest
            )
            val digest = LayeredContent.digest(
                LayeredContent.json.encodeToString(manifest).encodeToByteArray()
            )
            return AuthorizedLayer(
                manifest,
                LayeredAccess(
                    digest,
                    System.currentTimeMillis() + 300_000.0
                )
            )
        }

        suspend fun install(store: LayeredInstallation, pack: AuthorizedLayer) {
            store.install(
                LayeredSelection(arabic, contentDigest, pack, "/content/layered/"),
                "en",
                { receipt, _, _ -> objects.getValue(receipt.sha256) },
                ::check
            )
        }

        fun check(base: String, translation: String?): LayeredInstalledAccess? {
            if (base != arabic.access.manifestSHA256) return null
            val access = listOf(a1, a2, b1, b2).firstOrNull {
                it.access.manifestSHA256 == translation
            }?.access
            return LayeredInstalledAccess(arabic.access, access)
        }

        fun writeLegacyRecord(directory: File) {
            val base = LayeredContent.json.encodeToString(arabic)
            fun edition(pack: AuthorizedLayer): String {
                val layer = LayeredContent.json.encodeToString(pack)
                return """{"arabic":$base,"arabicContentSHA256":"$contentDigest",""" +
                    """"translations":{"en":$layer}}"""
            }
            File(directory, "$SLUG.json").writeText(
                """{"active":${edition(a1)},"previous":${edition(b1)}}"""
            )
        }

        companion object {
            const val SLUG = "same-language-fixture"
            const val PASSAGE = "synthetic-passage-1"
        }
    }
}
