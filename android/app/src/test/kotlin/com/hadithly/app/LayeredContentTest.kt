package com.hadithly.app

import com.hadithly.app.core.data.ReadingPosition
import com.hadithly.app.core.data.ReadingPositionAnchor
import com.hadithly.app.core.offline.AuthorizedLayer
import com.hadithly.app.core.offline.GuestLayeredContinue
import com.hadithly.app.core.offline.InstalledPublisherTopics
import com.hadithly.app.core.offline.LayeredAccess
import com.hadithly.app.core.offline.LayeredArtifact
import com.hadithly.app.core.offline.LayeredCatalogPage
import com.hadithly.app.core.offline.LayeredContent
import com.hadithly.app.core.offline.LayeredContentClient
import com.hadithly.app.core.offline.LayeredHeading
import com.hadithly.app.core.offline.LayeredIndexEntry
import com.hadithly.app.core.offline.LayeredInstallation
import com.hadithly.app.core.offline.LayeredInstalledAccess
import com.hadithly.app.core.offline.LayeredManifest
import com.hadithly.app.core.offline.LayeredPassage
import com.hadithly.app.core.offline.LayeredPassageGrade
import com.hadithly.app.core.offline.LayeredPassageLocation
import com.hadithly.app.core.offline.LayeredReaderSession
import com.hadithly.app.core.offline.LayeredReadingTranslation
import com.hadithly.app.core.offline.LayeredSelection
import com.hadithly.app.core.offline.OfflineCollectionStatus
import com.hadithly.app.core.offline.OfflineEnqueueResult
import com.hadithly.app.core.offline.OfflineStore
import com.hadithly.app.core.offline.ReviewedTopicLanding
import com.hadithly.app.features.main.canOpenLibraryTopic
import com.sun.net.httpserver.HttpServer
import java.io.File
import java.net.BindException
import java.net.InetSocketAddress
import java.nio.file.Files
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicReference
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.test.resetMain
import kotlinx.coroutines.test.setMain
import kotlinx.serialization.encodeToString
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class LayeredContentTest {
    @Test
    fun classicEnglishCanAdoptOnlyTheSameAuthorizedTitleVariantWithoutExplicitPin() {
        fun hash(char: String) = char.repeat(64)
        val content = hash("1")
        val template = arabicManifest()
        val baseManifest = template.copy(
            collectionId = "bukhari",
            edition = template.edition.copy(
                editionId = "sunnah-now-bukhari-ar",
                publisher = "Sunnah.now",
                revision = "v0.1.1"
            )
        )
        val classicManifest = baseManifest.copy(
            kind = "pack",
            locale = "en",
            edition = baseManifest.edition.copy(editionId = "sunnah-now-bukhari-en"),
            arabicContentSHA256 = content,
            outline = null,
            passageOrder = null,
            shards = baseManifest.shards.map {
                it.copy(arabicIndexSHA256 = it.index.sha256, firstPosition = null)
            }
        )
        val outline = baseManifest.outline!!.first()
        val extendedManifest = classicManifest.copy(
            minAppVersion = "0.1.1",
            translatedOutline = listOf(
                LayeredManifest.TranslatedOutlineShard(
                    volumeId = outline.volumeId,
                    arabicOutlineSHA256 = outline.`object`.sha256,
                    count = 1,
                    `object` = LayeredArtifact(hash("2"), 1)
                )
            )
        )
        fun layer(manifest: LayeredManifest, digest: String, subject: String?) =
            AuthorizedLayer(manifest, LayeredAccess(hash(digest), 2_000.0, subject))
        val base = layer(baseManifest, "a", "owner")
        val classic = layer(classicManifest, "b", "owner")
        val extended = layer(extendedManifest, "c", "owner")
        val selected = LayeredSelection(base, content, classic, "/content/layered/")
        assertTrue(selected.canRefreshLocalTitleVariant("en", false))
        assertFalse(selected.canRefreshLocalTitleVariant("en", true))
        assertFalse(selected.canRefreshLocalTitleVariant("ru", false))
        val refreshed = requireNotNull(selected.adoptingLocalTitleVariant(extended))
        assertEquals(base.access.manifestSHA256, refreshed.arabic.access.manifestSHA256)
        assertEquals(extended.access.manifestSHA256, refreshed.translation?.access?.manifestSHA256)
        assertEquals(classic.access.manifestSHA256, selected.translation?.access?.manifestSHA256)
        assertFalse(refreshed.canRefreshLocalTitleVariant("en", false))
        assertNull(selected.adoptingLocalTitleVariant(classic))
        assertNull(selected.adoptingLocalTitleVariant(layer(extendedManifest, "c", "other")))
        val changed = extendedManifest.copy(
            shards = extendedManifest.shards.map { it.copy(pack = LayeredArtifact(hash("4"), 1)) }
        )
        assertNull(selected.adoptingLocalTitleVariant(layer(changed, "c", "owner")))
        val guest = LayeredSelection(
            layer(baseManifest, "a", null),
            content,
            layer(classicManifest, "b", null),
            selected.artifactPath
        )
        assertFalse(guest.canRefreshLocalTitleVariant("en", false))
        assertNull(guest.adoptingLocalTitleVariant(extended))
    }

    @Test
    fun wifiOnlyBlocksLayeredDownloadsWithoutAWifiConnection() = runBlocking {
        val root = Files.createTempDirectory("layered-wifi").toFile()
        val api = "http://127.0.0.1:65534"
        val slug = "source-order"
        try {
            val store = OfflineStore(root, ioScope = this, layeredLocalApi = api)
            assertEquals(
                OfflineEnqueueResult.Blocked("Wi-Fi only"),
                store.downloadLayered(slug, "en")
            )
            store.setWifiOnly(false)
            val reopened = OfflineStore(root, ioScope = this, layeredLocalApi = api)
            assertEquals(OfflineEnqueueResult.Started, reopened.downloadLayered(slug, "en"))
            reopened.pauseLayered(slug)
        } finally {
            root.deleteRecursively()
        }
    }

    @OptIn(ExperimentalCoroutinesApi::class)
    @Test
    fun wifiOnlyStopsBeforeFetchingArtifactsWhenWifiDropsDuringSelection() = runBlocking {
        val root = Files.createTempDirectory("layered-network-change").toFile()
        val connected = AtomicBoolean(true)
        val base = arabicManifest()
        val slug = base.collectionId
        val access = LayeredAccess("c".repeat(64), System.currentTimeMillis() + 60000.0)
        val selection = LayeredSelection(
            AuthorizedLayer(base, access),
            "b".repeat(64),
            artifactPath = "/content/layered/"
        )
        val value = LayeredContent.json.encodeToString(selection)
        val response = """{"status":"success","value":$value}""".encodeToByteArray()
        // The local delivery protocol uses the next port for the artifact server.
        // Reserve both so a missing Wi-Fi check would make an observable request.
        val (server, artifactServer) = (1..16).firstNotNullOfOrNull {
            val api = HttpServer.create(InetSocketAddress("127.0.0.1", 0), 0)
            val port = api.address.port
            if (port == 65535) {
                api.stop(0)
                null
            } else {
                try {
                    api to HttpServer.create(InetSocketAddress("127.0.0.1", port + 1), 0)
                } catch (_: BindException) {
                    api.stop(0)
                    null
                }
            }
        } ?: error("Could not reserve adjacent test ports")
        val selectionRequests = AtomicInteger()
        val artifactRequests = AtomicInteger()
        artifactServer.createContext("/") { exchange ->
            artifactRequests.incrementAndGet()
            exchange.sendResponseHeaders(500, -1)
            exchange.close()
        }
        server.createContext("/api/query") { exchange ->
            selectionRequests.incrementAndGet()
            exchange.requestBody.close()
            connected.set(false)
            exchange.sendResponseHeaders(200, response.size.toLong())
            exchange.responseBody.use { it.write(response) }
        }
        server.start()
        artifactServer.start()
        Dispatchers.setMain(Dispatchers.Unconfined)
        try {
            val store = coroutineScope {
                val downloads = OfflineStore(
                    root,
                    ioScope = this,
                    layeredLocalApi = "http://127.0.0.1:${server.address.port}",
                    isWifiConnected = connected::get
                )
                assertEquals(OfflineEnqueueResult.Started, downloads.downloadLayered(slug, null))
                downloads
            }
            assertNull(store.lastError)
            assertEquals(OfflineCollectionStatus.Failed("Wi-Fi only"), store.layeredStatus(slug))
            assertEquals(1, selectionRequests.get())
            assertEquals(0, artifactRequests.get())
            assertEquals(OfflineEnqueueResult.Blocked("Wi-Fi only"), store.retryLayered(slug))
            assertEquals(OfflineCollectionStatus.Failed("Wi-Fi only"), store.layeredStatus(slug))
            store.setWifiOnly(false)
            assertNull(store.lastError)
            store.discardLayeredAttempt(slug)
            assertEquals(OfflineCollectionStatus.NotInstalled, store.layeredStatus(slug))
            assertEquals(1, selectionRequests.get())
            assertEquals(0, artifactRequests.get())
        } finally {
            Dispatchers.resetMain()
            server.stop(0)
            artifactServer.stop(0)
            root.deleteRecursively()
        }
    }

    @Test
    fun translatedHeadingsAreASparseOrderedSubsetOfTheExactChapters() {
        val base = listOf(
            LayeredHeading(LayeredHeading.Kind.BOOK, "book", "Book"),
            LayeredHeading(LayeredHeading.Kind.CHAPTER, "first", "أ", "book"),
            LayeredHeading(LayeredHeading.Kind.CHAPTER, "last", "ب", "book")
        )
        fun titles(vararg ids: String): Map<String, String> {
            val bytes = ids.joinToString(",", "[", "]") {
                """{"headingId":"$it","title":" Exact "}"""
            }.encodeToByteArray()
            val shard = LayeredManifest.TranslatedOutlineShard(
                "v",
                "a".repeat(64),
                ids.size,
                receipt(bytes)
            )
            return LayeredContent.chapterTitles(bytes, shard, base)
        }
        assertEquals(mapOf("last" to " Exact "), titles("last"))
        assertThrows(IllegalArgumentException::class.java) { titles("first", "first") }
        assertThrows(IllegalArgumentException::class.java) { titles("last", "first") }
        assertThrows(IllegalArgumentException::class.java) { titles("book") }
        assertThrows(IllegalArgumentException::class.java) { titles("foreign") }
    }

    @Test
    fun readerKeepsLongPublisherAssessmentsWithoutNormalizingThem() {
        val label = "نص ".repeat(60)
        val source = "https://example.invalid/assessment"
        val row = """
            {"canonicalId":"sample","sourceRecordId":"1","text":"نص","bookId":"book",
             "grades":[],"printedNumbers":[],"publisherDetails":{"title":"","explanation":"",
             "gradeLabel":"$label","sourceUrl":"$source","attribution":"credit","categories":[]}}
        """.trimIndent()
        val passage = LayeredContent.json.decodeFromString<LayeredPassage>(row)
        val expected = LayeredPassageGrade("unknown", label, "Publisher", source)
        assertEquals(listOf(expected), passage.readerGrades("Publisher"))
        assertTrue(passage.grades?.isEmpty() == true)
        assertTrue(passage.readerGrades(" ").isEmpty())
        assertTrue(passage.copy(grades = null).readerGrades("Publisher").isEmpty())
        val existing = listOf(expected.copy(authority = "Named assessor"))
        assertEquals(existing, passage.copy(grades = existing).readerGrades("Publisher"))
        val invalidRows = listOf(
            row.replace(source, "http://example.invalid"),
            row.replace(label, " ")
        )
        for (invalid in invalidRows) {
            val decoded = LayeredContent.json.decodeFromString<LayeredPassage>(invalid)
            assertTrue(decoded.readerGrades("Publisher").isEmpty())
        }
    }

    @Test
    fun verifiedRangeSeparatesRepeatedAndUnnumberedPassages() {
        val repeated = """
            {"canonicalId":"passage-a","sourceRecordId":"edition-a","text":"ص",
              "bookId":"book-1","grades":[],"printedNumbers":[{"scheme":"print","label":"7"}]}
        """.trimIndent()
        val duplicate = repeated.replace("passage-a", "passage-b").replace("edition-a", "edition-b")
        val unnumbered = """
            {"canonicalId":"passage-c","sourceRecordId":"edition-c","text":"نص",
              "bookId":"book-1","grades":[],"printedNumbers":[],
              "publisherDetails":{"title":"العنوان","explanation":"شرح","gradeLabel":"صحيح",
              "attribution":"الناشر","sourceOrder":3,"hints":"[\"\\u5b66\\u3073\"]","wordMeanings":"[{\"word\":\"لفظ\",\"meaning\":\"معنى\"}]",
              "categories":[{"id":4,"title":"باب","parentId":2}]}}
        """.trimIndent()
        val rows = listOf(repeated, duplicate, unnumbered)
        val pack = rows.joinToString(",", "[", "]").encodeToByteArray()
        val index = indexData(rows)
        val shard = LayeredManifest.PassageShard(
            volumeId = "vol-2",
            count = 3,
            index = receipt(index),
            pack = receipt(pack),
            firstPosition = 1
        )

        val entries = LayeredContent.index(index, shard)
        val passages = entries.mapIndexed { position, entry ->
            LayeredContent.passage(pack, entry, endOfPack = position == 2, arabic = true)
        }
        assertEquals(listOf("passage-a", "passage-b", "passage-c"), passages.map { it.canonicalId })
        assertEquals(listOf("7", "7"), passages.flatMap { it.printedNumbers }.map { it.label })
        assertTrue(passages.all { it.grades?.isEmpty() == true })
        assertEquals(null, passages[0].publisherDetails)
        assertEquals(
            listOf("صحيح", "الناشر", "شرح", "学び", "لفظ — معنى"),
            passages[2].publisherDetails?.sourceLines
        )
        assertEquals(2, passages[2].publisherDetails?.categories?.first()?.parentId)
        assertThrows(IllegalArgumentException::class.java) {
            LayeredContent.index(index.copyOf(index.size - 1), shard)
        }

        val corrupt = pack.copyOf()
        val changedByte = entries[1].offset + 5
        corrupt[changedByte] = (corrupt[changedByte].toInt() xor 1).toByte()
        assertThrows(IllegalArgumentException::class.java) {
            LayeredContent.passage(corrupt, entries[1], endOfPack = false, arabic = true)
        }
    }

    @Test
    fun convexDecimalIntegersDecodeWithoutTruncation() {
        val digest = "a".repeat(64)
        val receipt = LayeredContent.json.decodeFromString<LayeredArtifact>(
            """{"sha256":"$digest","byteSize":117.0}"""
        )
        assertEquals(117, receipt.byteSize)
        assertThrows(IllegalArgumentException::class.java) {
            LayeredContent.json.decodeFromString<LayeredArtifact>(
                """{"sha256":"$digest","byteSize":117.1}"""
            )
        }
    }

    private fun arabicManifest(): LayeredManifest {
        val digest = "a".repeat(64)
        val artifact = """{"sha256":"$digest","byteSize":1}"""
        val payload = """
            {"format":"hadithly-offline-manifest","schemaVersion":3,"kind":"base",
              "collectionId":"source-order","collectionName":"Synthetic source order","locale":"ar",
              "edition":{"editionId":"sample","publisher":"Synthetic publisher","revision":"1",
                "sourceUrl":"https://example.invalid/edition","snapshotSHA256":"$digest"},
              "minAppVersion":"0.1.0","passageCount":3,"passageOrder":"source",
              "license":{"sourceKey":"synthetic","sourceName":"Synthetic publisher",
                "sourceUrl":"https://example.invalid/terms","terms":{"kind":"verified",
                  "licenseName":"Synthetic fixture","licenseUrl":"https://example.invalid/terms",
                  "permitsDisplay":true,"permitsRedistribution":true,
                  "permitsOfflineDistribution":true,"verifiedAt":1}},
              "outline":[{"volumeId":"volume-1","count":3,"object":$artifact}],
              "shards":[{"volumeId":"volume-1","count":3,"firstPosition":1,
                "index":$artifact,"pack":$artifact}]}
        """.trimIndent()

        return LayeredContent.json.decodeFromString<LayeredManifest>(payload)
    }

    @Test
    fun sourceOrderArabicManifestRetainsPublisherOrderDeclaration() {
        val manifest = arabicManifest()
        manifest.validate("source-order", "0.1.0")
        assertTrue(
            LayeredContent.json.encodeToString(manifest).contains("\"passageOrder\":\"source\"")
        )
    }

    @Test
    fun libraryAndSettingsFollowTheRequestedLanguageAcrossStatusRefreshes() = runBlocking {
        val root = Files.createTempDirectory("library-coverage").toFile()
        try {
            val api = "http://127.0.0.1:65534"
            val directory = File(root, "layered/" + LayeredContent.digest(api.encodeToByteArray()))
            directory.mkdirs()
            val base = arabicManifest()
            val slug = base.collectionId
            val digest = "b".repeat(64)
            val access = LayeredAccess("c".repeat(64), System.currentTimeMillis() + 60000.0)
            val arabic = LayeredContent.json.encodeToString(AuthorizedLayer(base, access))
            val shard = base.shards.single()
            val english = base.copy(
                kind = "pack",
                locale = "en",
                passageCount = 2,
                arabicContentSHA256 = digest,
                outline = null,
                passageOrder = null,
                shards = listOf(
                    shard.copy(
                        count = 2,
                        firstPosition = null,
                        arabicIndexSHA256 = shard.index.sha256
                    )
                )
            )
            val pack = AuthorizedLayer(english, access.copy(manifestSHA256 = "d".repeat(64)))
            val translated = LayeredContent.json.encodeToString(pack)
            val alternate = AuthorizedLayer(
                english.copy(
                    edition = english.edition.copy(editionId = "alternate"),
                    passageCount = 1,
                    shards = listOf(english.shards.single().copy(count = 1))
                ),
                access.copy(manifestSHA256 = "f".repeat(64))
            )
            val unsupported = pack.copy(
                manifest = english.copy(locale = "fr", minAppVersion = "99.0.0"),
                access = access.copy(manifestSHA256 = "1".repeat(64))
            )
            File(directory, "$slug.json").writeText(
                """{"active":{"arabic":$arabic,"arabicContentSHA256":"$digest",""" +
                    """"defaults":{"en":"en:sample","fr":"fr:sample"},""" +
                    """"translations":{"en:sample":$translated,""" +
                    """"fr:sample":${LayeredContent.json.encodeToString(unsupported)},""" +
                    """"en:alternate":${LayeredContent.json.encodeToString(alternate)}}}}"""
            )
            val store = OfflineStore(root, layeredLocalApi = api)
            store.updateLayeredInstallStatus(slug)
            fun coverage(locale: String, preferred: String? = null) =
                checkNotNull(store.layeredLibraryAvailability(slug, locale, preferred))

            assertTrue(coverage("ar").availableOffline)
            assertEquals(null, coverage("ru").translatedCount)
            assertFalse(coverage("ru").availableOffline)
            assertFalse(coverage("ru", pack.access.manifestSHA256).availableOffline)
            assertFalse(coverage("en", "e".repeat(64)).availableOffline)
            assertFalse(store.hasLayeredTranslation(slug, "fr"))
            assertTrue(store.hasLayeredTranslation(slug, "en"))
            assertEquals(2, coverage("en").translatedCount)
            assertTrue(coverage("en", pack.access.manifestSHA256).availableOffline)

            val reopened = OfflineStore(root, layeredLocalApi = api)
            reopened.refreshContentCatalog()
            assertEquals(2, reopened.layeredLibraryAvailability(slug, "en")?.translatedCount)
            assertFalse(reopened.hasLayeredTranslation(slug, "ru"))
            assertFalse(reopened.hasLayeredTranslation(slug, "fr"))
            val pinned = reopened.layeredLibraryAvailability(
                slug,
                "en",
                alternate.access.manifestSHA256
            )
            assertEquals(1, pinned?.translatedCount)
            reopened.updateLayeredInstallStatus(slug)
            assertFalse(reopened.hasLayeredTranslation(slug, "fr"))
            assertTrue(reopened.curatedCollections().any { it.first == slug })

            val newer = LayeredCatalogPage.Item(
                slug,
                base.collectionName,
                base.edition.editionId,
                "9".repeat(64),
                42,
                access.expiresAt
            )
            File(directory, "catalog").writeText(LayeredContent.json.encodeToString(listOf(newer)))
            val offline = OfflineStore(root, layeredLocalApi = api)
            offline.refreshContentCatalog()
            val status = offline.layeredStatus(slug) as OfflineCollectionStatus.Active
            assertTrue(status.updateAvailable)
            val retained = checkNotNull(offline.layeredLibraryAvailability(slug, "en"))
            assertEquals(3, retained.arabicCount)
            assertEquals(2, retained.translatedCount)
            assertTrue(retained.availableOffline)
        } finally {
            root.deleteRecursively()
        }
    }

    private data class GuestEdition(
        val directory: File,
        val objects: File,
        val original: LayeredManifest.PassageShard,
        val base: LayeredManifest,
        val digest: String,
        val translation: LayeredManifest,
        val access: LayeredAccess,
        val grant: LayeredAccess
    )

    private fun guestEdition(root: File, api: String, withTopics: Boolean = false): GuestEdition {
        val directory = File(root, "layered/" + LayeredContent.digest(api.encodeToByteArray()))
        val objects = File(directory, "objects").apply { mkdirs() }
        fun install(bytes: ByteArray) = receipt(bytes).also {
            File(objects, it.sha256).writeBytes(bytes)
        }

        fun shard(row: String, arabicIndex: String? = null) = LayeredManifest.PassageShard(
            "volume-1",
            1,
            install(indexData(listOf(row))),
            install("[$row]".encodeToByteArray()),
            firstPosition = if (arabicIndex == null) 1 else null,
            arabicIndexSHA256 = arabicIndex
        )

        fun notes(locale: String): String = if (!withTopics) {
            ""
        } else {
            """,
            "publisherDetails":{
                "title":"Fixture","explanation":"","gradeLabel":"","attribution":"",
                "sourceUrl":"https://hadeethenc.com/$locale/browse/hadith/7",
                "categories":[{"id":1,"title":"Same title","parentId":0},
                {"id":2,"title":"Same title","parentId":99}]
            }""".replace("\n", "")
        }
        val arNumber = if (withTopics) "7" else "a"
        val enNumber = if (withTopics) "7" else "t"
        val original = shard(
            """{"canonicalId":"passage-a","sourceRecordId":"$arNumber","text":"نص","bookId":"book","grades":[],"printedNumbers":[]${notes(
                "ar"
            )}}"""
        )
        val heading = install(
            """[{"kind":"volume","id":"volume-1","title":"Volume"}]""".encodeToByteArray()
        )
        val base = arabicManifest().copy(
            passageCount = 1,
            shards = listOf(original),
            outline = listOf(LayeredManifest.OutlineShard("volume-1", 1, heading))
        )
        val digest = "b".repeat(64)
        val translation = base.copy(
            kind = "pack",
            locale = "en",
            outline = null,
            passageOrder = null,
            arabicContentSHA256 = digest,
            shards = listOf(
                shard(
                    """{"canonicalId":"passage-a","sourceRecordId":"$enNumber","text":"Exact","printedNumbers":[]${notes(
                        "en"
                    )}}""",
                    original.index.sha256
                )
            )
        )
        val access = LayeredAccess("c".repeat(64), System.currentTimeMillis() + 60000.0)
        val grant = access.copy(manifestSHA256 = "d".repeat(64))
        return GuestEdition(directory, objects, original, base, digest, translation, access, grant)
    }

    @Test
    fun publisherTopicScopeRejectsExpiredAndChangedInstallAndMatchesOnlyExactLanding() =
        runBlocking {
            val root = Files.createTempDirectory("publisher-topics").toFile()
            try {
                val api = "http://127.0.0.1:65534"
                val (directory, _, shard, sampleBase, content, samplePack, grant, packGrant) =
                    guestEdition(root, api, withTopics = true)
                val edition = sampleBase.edition.copy(publisher = "HadeethEnc.com")
                val base = AuthorizedLayer(sampleBase.copy(edition = edition), grant)
                val pack = AuthorizedLayer(samplePack.copy(edition = edition), packGrant)
                val codec = LayeredContent.json
                val slug = sampleBase.collectionId
                val record = File(directory, "$slug.json")
                fun activate(layer: AuthorizedLayer = pack, preferred: AuthorizedLayer = layer) {
                    val arabic = codec.encodeToString(base)
                    val layers = codec.encodeToString(
                        listOf(layer, preferred).associateBy {
                            "en:${it.manifest.edition.editionId}"
                        }
                    )
                    val slot = "en:${preferred.manifest.edition.editionId}"
                    record.writeText(
                        """{"active":{"arabic":$arabic,"arabicContentSHA256":"$content",""" +
                            """"defaults":{"en":"$slot"},"translations":$layers}}"""
                    )
                }
                val scope = InstalledPublisherTopics.Scope(
                    slug,
                    grant.manifestSHA256,
                    "en",
                    packGrant.manifestSHA256,
                    "fixture-account-a"
                )
                val installation = LayeredInstallation(directory, "0.1.0")
                activate()
                val topics = checkNotNull(installation.installedPublisherTopics(scope)).topics
                assertEquals(listOf(1, 2), topics.map { it.category.id })
                assertEquals(listOf(0, 99), topics.map { it.category.parentId })
                assertTrue(
                    topics.all {
                        it.passages ==
                            listOf(InstalledPublisherTopics.Passage("passage-a", "7"))
                    }
                )
                val arScope = scope.copy(locale = "ar", topicDigest = grant.manifestSHA256)
                assertNull(arScope.requiredTranslationDigest)
                assertNull(installation.installedTopicSelection(arScope)?.translation)
                assertEquals(
                    listOf(1, 2),
                    installation.installedPublisherTopics(arScope)?.topics?.map {
                        it.category.id
                    }
                )
                val exact = checkNotNull(installation.installedTopicSelection(scope))
                assertEquals(
                    packGrant.manifestSHA256,
                    exact.translation?.access?.manifestSHA256
                )
                val replacement = pack.copy(
                    manifest = pack.manifest.copy(edition = edition.copy(editionId = "other")),
                    access = packGrant.copy(manifestSHA256 = "e".repeat(64))
                )
                activate(pack, replacement)
                val effectiveDigest = checkNotNull(
                    installation.active(slug, "en")?.translation
                ).access.manifestSHA256
                assertEquals(replacement.access.manifestSHA256, effectiveDigest)
                assertEquals(
                    packGrant.manifestSHA256,
                    installation.installedTopicSelection(scope)?.translation?.access?.manifestSHA256
                )
                assertFalse(scope == scope.copy(topicDigest = effectiveDigest))
                activate(pack.copy(access = pack.access.copy(expiresAt = 1.0)))
                assertNull(installation.installedPublisherTopics(scope))
                activate(pack.copy(access = pack.access.copy(manifestSHA256 = "e".repeat(64))))
                assertNull(installation.installedPublisherTopics(scope))
                assertFalse(scope == scope.copy(accountEpoch = "fixture-account-a-after-rebind"))
                assertFalse(scope == arScope)

                val localOnly = LayeredReaderSession(
                    exact,
                    installation,
                    checkNotNull(LayeredContentClient.local(api)),
                    "0.1.0",
                    source = LayeredReaderSession.Source.OFFLINE_RECEIPT,
                    installedTopic = true
                )
                assertNull(localOnly.location(mapOf("canonicalId" to "not-installed")))

                val passage =
                    LayeredPassageLocation("passage-a", 0, 0, shard.index.sha256, "volume-1")
                val landing = ReviewedTopicLanding(scope, passage)
                assertTrue(landing.matches(passage))
                assertFalse(landing.matches(passage.copy(canonicalId = "passage-b")))
                assertFalse(landing.matches(passage.copy(row = 1)))
                assertFalse(landing.matches(passage.copy(indexSHA256 = "f".repeat(64))))
                assertFalse(landing.matches(passage.copy(volumeId = "volume-2")))
                assertFalse(landing.matches(null))
            } finally {
                root.deleteRecursively()
            }
        }

    @Test
    fun publisherTopicCannotReplacePendingReaderOrSurviveLibraryDeparture() {
        assertTrue(canOpenLibraryTopic(1, true, false, false, false, false))
        assertFalse(canOpenLibraryTopic(1, true, false, false, false, true))
        assertFalse(canOpenLibraryTopic(1, true, false, false, false, false, sameTicket = false))
        assertFalse(canOpenLibraryTopic(1, true, false, false, true, false))
        assertFalse(canOpenLibraryTopic(1, true, false, true, false, false))
        assertFalse(canOpenLibraryTopic(1, true, true, false, false, false))
        assertFalse(canOpenLibraryTopic(1, false, false, false, false, false))
        assertFalse(canOpenLibraryTopic(0, true, false, false, false, false))
    }

    @Test
    fun savedPassageRequiresTheReviewedIdEvenWhenProvidersShareANumber() = runBlocking {
        val root = Files.createTempDirectory("saved-provider").toFile()
        try {
            val api = "http://127.0.0.1:65534"
            val (directory, _, original, base, digest, _, access) = guestEdition(root, api)
            val installation = LayeredInstallation(directory, "0.1.0")
            val reader = LayeredReaderSession(
                LayeredSelection(
                    AuthorizedLayer(base, access),
                    digest,
                    artifactPath = "/content/layered/"
                ),
                installation,
                checkNotNull(LayeredContentClient.local(api)),
                "0.1.0",
                LayeredReaderSession.Source.OFFLINE_RECEIPT
            )
            val anchor = ReadingPositionAnchor("sunnah_com", base.collectionId, "9")
            val saved = LayeredPassageLocation(
                "passage-a",
                0,
                0,
                original.index.sha256,
                "volume-1",
                "saved",
                anchor
            )
            val other = saved.copy(
                legacyAnchor = anchor.copy(provider = "sunnah_now"),
                savedHadithId = "different"
            )
            installation.saveAlias(other, access)
            assertNull(reader.savedLocation("saved", "9"))
            installation.saveAlias(saved, access)
            assertEquals(saved, reader.savedLocation("saved", "9"))
            assertEquals(other, reader.savedLocation("different", "9"))
            assertNull(reader.savedLocation("saved", "10"))
            installation.saveAlias(other.copy(savedHadithId = "saved"), access)
            assertNull(reader.savedLocation("saved", "9"))
        } finally {
            root.deleteRecursively()
        }
    }

    @Test
    fun recentReaderReopensOnlyTheReviewedGuestPageAndLosesAccessOnDenial() = runBlocking {
        val root = Files.createTempDirectory("recent-reader").toFile()
        try {
            val port = java.net.ServerSocket(0).use { it.localPort }
            val api = "http://127.0.0.1:$port"
            val fixture = guestEdition(root, api)
            val (directory, objects, original, base, digest, translation, access, grant) = fixture
            val installation = LayeredInstallation(directory, "0.1.0")
            val client = checkNotNull(LayeredContentClient.local(api))
            val selection = LayeredSelection(
                AuthorizedLayer(base, access),
                digest,
                AuthorizedLayer(translation, grant),
                "/content/layered/"
            )
            val reader = LayeredReaderSession(
                selection,
                installation,
                client,
                "0.1.0",
                recordsRecent = true
            )
            val anchor = ReadingPositionAnchor("sunnah_now", base.collectionId, "9")
            val location = LayeredPassageLocation(
                "passage-a",
                0,
                0,
                original.index.sha256,
                "volume-1",
                "reviewed",
                anchor
            )
            installation.saveAlias(location, access)
            val page = reader.page(location.volumeId, 0, location)
            val row = page.items.single()
            assertEquals("Exact", reader.translation(row, "en")?.translation)
            val position = ReadingPosition(
                anchor = anchor,
                contentVersion = page.contentVersion,
                volumeId = location.volumeId,
                pageKey = page.pageKey,
                displayPageIndex = 1.0,
                rawPageOffset = 0.0,
                normalizedOffset = 0.0,
                layoutSignature = "legacy",
                updatedAt = System.currentTimeMillis().toDouble()
            )
            suspend fun reopen(saved: ReadingPosition = position, locale: String = "en") =
                OfflineStore(root, layeredLocalApi = api).openRecentLayeredReader(
                    saved,
                    locale,
                    null
                )
            assertNull(reopen())
            reader.saveRecent(position, row, grant.manifestSHA256) { false }
            assertNull(reopen())
            reader.saveRecent(position, row, grant.manifestSHA256) { true }
            objects.deleteRecursively()
            assertNull(reopen(position.copy(pageKey = "legacy")))
            assertNull(reopen(position.copy(anchor = anchor.copy(providerHadithId = "8"))))
            assertNull(reopen(locale = "fr"))
            assertNull(
                OfflineStore(root, layeredLocalApi = api).openRecentLayeredReader(
                    position,
                    "en",
                    "e".repeat(64)
                )
            )
            val installed = File(directory, base.collectionId + ".json")
            val source = LayeredContent.json.encodeToString(selection.arabic)
            installed.writeText(
                """{"active":{"arabic":$source,"arabicContentSHA256":"$digest","translations":{}}}"""
            )
            assertNull(reopen())
            assertTrue(installed.delete())
            var guest = true
            val scoped = checkNotNull(
                OfflineStore(root, layeredLocalApi = api).openRecentLayeredReader(
                    position,
                    "en",
                    null
                ) { guest }
            )
            guest = false
            assertFalse(scoped.isCurrentAccount())
            val cold = checkNotNull(reopen())
            val exact = cold.location(
                mapOf(
                    "kind" to "legacy",
                    "provider" to anchor.provider,
                    "collectionSlug" to anchor.collectionSlug,
                    "providerHadithId" to "9"
                )
            )
            assertEquals(location, exact)
            val restored = cold.page(location.volumeId, 0, exact).items.single()
            assertEquals("نص", restored.arabicText)
            assertEquals(
                "Exact",
                (
                    cold.readingTranslation(restored, "en", networkAvailable = false)
                        as LayeredReadingTranslation.Available
                    ).text.translation
            )
            val file = File(directory, "recent-window-v1")
            val valid = file.readBytes()
            file.writeBytes(valid.clone().apply { this[lastIndex] = 0 })
            assertNull(reopen())
            file.writeBytes(valid)
            val expired =
                LayeredInstallation(directory, "0.1.0", now = { grant.expiresAt.toLong() })
            assertNull(expired.recentWindow())
            assertFalse(file.exists())
            file.writeBytes(valid)
            var refusal: LayeredReaderSession.Denial? = null
            cold.refreshAccess(
                "en",
                check = { _, _ -> LayeredInstalledAccess(access) },
                visibleDigests = emptySet()
            ) { refusal = it }
            assertEquals(LayeredReaderSession.Denial.TRANSLATION, refusal)
            assertFalse(file.exists())
            file.writeBytes(valid)
            reader.refreshAccess("en", check = { _, _ -> null }) { }
            assertFalse(file.exists())
            assertNull(reopen())
        } finally {
            root.deleteRecursively()
        }
    }

    @Test
    fun guestContinueReopensOnlyTheExactInstalledPassageAndTranslation() = runBlocking {
        val root = Files.createTempDirectory("guest-continue").toFile()
        val request = AtomicReference<String>()
        val response = AtomicReference<String>()
        val server = HttpServer.create(InetSocketAddress("127.0.0.1", 0), 0)
        server.createContext("/api/query") { exchange ->
            try {
                request.set(exchange.requestBody.bufferedReader().use { it.readText() })
                val bytes = response.get().encodeToByteArray()
                exchange.sendResponseHeaders(200, bytes.size.toLong())
                exchange.responseBody.use { it.write(bytes) }
            } finally {
                exchange.close()
            }
        }
        server.start()
        try {
            val api = "http://127.0.0.1:${server.address.port}"
            val fixture = guestEdition(root, api)
            val (directory, _, original, base, digest, translation, access, grant) = fixture
            fun activate(arabic: LayeredAccess = access, pack: LayeredAccess = grant) {
                val source = LayeredContent.json.encodeToString(AuthorizedLayer(base, arabic))
                val text = LayeredContent.json.encodeToString(AuthorizedLayer(translation, pack))
                File(directory, "${base.collectionId}.json").writeText(
                    """{"active":{"arabic":$source,"arabicContentSHA256":"$digest",""" +
                        """"defaults":{"en":"en:sample"},"translations":{"en:sample":$text}}}"""
                )
            }

            activate()
            val store = OfflineStore(root, layeredLocalApi = api)
            val pin = GuestLayeredContinue.GuestPublishedTranslation(
                "en",
                "sample",
                "1",
                grant.manifestSHA256,
                missingText = false
            )
            val target = GuestLayeredContinue(
                base.collectionId,
                "sample",
                access.manifestSHA256,
                "passage-a",
                "volume-1",
                original.index.sha256,
                0.43,
                100,
                digest,
                "en",
                true,
                pin
            )
            val session = checkNotNull(store.openGuestContinueReader(target, offlineOnly = true))
            val location = checkNotNull(session.guestContinueLocation(target))
            val row = session.page(location.volumeId, 0, location).items.single()
            assertEquals("نص", row.arabicText)
            val result = session.readingTranslation(
                row,
                "en",
                pin.manifestSHA256,
                networkAvailable = false,
                exactGuestReceipt = true
            )
            assertTrue(pin.matches(result))
            assertEquals("Exact", (result as LayeredReadingTranslation.Available).text.translation)
            assertEquals(
                target,
                session.guestContinuePosition(row, "en", true, result, 0.43, 100, null, false)
            )
            assertNull(session.guestContinueLocation(target.copy(indexSHA256 = "0".repeat(64))))
            val wrongBase = target.copy(arabicContentSHA256 = "1".repeat(64))
            assertNull(store.openGuestContinueReader(wrongBase, offlineOnly = true))
            val wrongRevision = target.copy(translation = pin.copy(revision = "2"))
            assertNull(store.openGuestContinueReader(wrongRevision, offlineOnly = true))
            activate(pack = grant.copy(manifestSHA256 = "e".repeat(64)))
            assertNull(store.openGuestContinueReader(target, offlineOnly = true))
            activate(pack = grant.copy(protectedAccountSubject = "another-reader"))
            assertNull(store.openGuestContinueReader(target, offlineOnly = true))
            activate(pack = grant.copy(expiresAt = 1.0))
            assertNull(store.openGuestContinueReader(target, offlineOnly = true))
            activate(arabic = access.copy(expiresAt = 1.0))
            assertNull(store.openGuestContinueReader(target, offlineOnly = true))

            activate()
            val accessJSON = LayeredContent.json.encodeToString(access)
            val grantJSON = LayeredContent.json.encodeToString(grant)
            val eligible = """{"arabic":$accessJSON,"translation":$grantJSON}"""
            response.set("""{"status":"success","value":$eligible}""")
            val onlineSession = checkNotNull(store.openGuestContinueReader(target))
            response.set("""{"status":"success","value":{"status":"unavailable"}}""")
            assertEquals(
                LayeredReadingTranslation.NoEligibleSource,
                onlineSession.readingTranslation(row, "fr", null, networkAvailable = true)
            )
            assertTrue(request.get().contains("getLayeredReadingTranslation"))
            val withdrawn = """{"arabic":$accessJSON,"translation":null}"""
            response.set("""{"status":"success","value":$withdrawn}""")
            assertNull(store.openGuestContinueReader(target))
            assertTrue(request.get().contains("getLayeredInstalledAccess"))
            assertTrue(request.get().contains(pin.manifestSHA256))
            val restarted = OfflineStore(root, layeredLocalApi = api)
            assertNull(restarted.openGuestContinueReader(target, offlineOnly = true))
            val arabicOnly = target.copy(translation = null)
            assertNotNull(restarted.openGuestContinueReader(arabicOnly, offlineOnly = true))
        } finally {
            server.stop(0)
            root.deleteRecursively()
        }
    }

    @Test
    fun offlineGrantDeadlineIsExclusive() {
        val access = LayeredAccess(manifestSHA256 = "a".repeat(64), expiresAt = 2000.0)
        assertTrue(access.allowsReading(1000L))
        assertFalse(access.allowsReading(2000L))
    }

    private fun indexData(rows: List<String>): ByteArray {
        var offset = 1
        val entries = rows.mapIndexed { index, row ->
            val bytes = row.encodeToByteArray()
            val entry = LayeredIndexEntry(
                listOf("passage-a", "passage-b", "passage-c")[index],
                offset,
                bytes.size,
                LayeredContent.digest(bytes)
            )
            offset += bytes.size + 1
            entry
        }
        return LayeredContent.json.encodeToString(entries).encodeToByteArray()
    }

    private fun receipt(bytes: ByteArray) =
        LayeredArtifact(LayeredContent.digest(bytes), bytes.size)
}
