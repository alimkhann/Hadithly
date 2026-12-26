package com.hadithly.app

import com.hadithly.app.core.data.AuthenticityClaim
import com.hadithly.app.core.data.ReaderHadith
import com.hadithly.app.core.offline.ContentReleaseEdition
import com.hadithly.app.core.offline.DevelopmentContentChunk
import com.hadithly.app.core.offline.DevelopmentContentIndex
import com.hadithly.app.core.offline.DevelopmentContentLocale
import com.hadithly.app.core.offline.DevelopmentPackRecord
import com.hadithly.app.core.offline.InstalledContentAccess
import com.hadithly.app.core.offline.InstalledTranslationOverlay
import com.hadithly.app.core.offline.OfflineAuthenticity
import com.hadithly.app.core.offline.OfflineBaseDump
import com.hadithly.app.core.offline.OfflineCollectionRecord
import com.hadithly.app.core.offline.OfflineCollectionStatus
import com.hadithly.app.core.offline.OfflineDownloadRecord
import com.hadithly.app.core.offline.OfflineDownloadState
import com.hadithly.app.core.offline.OfflineDownloadTransport
import com.hadithly.app.core.offline.OfflineDumpHadith
import com.hadithly.app.core.offline.OfflineDumps
import com.hadithly.app.core.offline.OfflineEnqueueResult
import com.hadithly.app.core.offline.OfflineLicenseRecord
import com.hadithly.app.core.offline.OfflineLicenseTerms
import com.hadithly.app.core.offline.OfflineManifest
import com.hadithly.app.core.offline.OfflineManifestsResponse
import com.hadithly.app.core.offline.OfflineModels
import com.hadithly.app.core.offline.OfflinePackEntry
import com.hadithly.app.core.offline.OfflineRegistry
import com.hadithly.app.core.offline.OfflineStore
import com.hadithly.app.core.offline.OfflineTranslationOverlayResponse
import com.hadithly.app.core.offline.OfflineTranslationPack
import com.hadithly.app.core.offline.PublishedContentCatalog
import com.hadithly.app.core.offline.PublishedContentCollection
import com.hadithly.app.core.offline.PublishedContentProvider
import com.sun.management.ThreadMXBean
import java.io.File
import java.lang.management.ManagementFactory
import java.nio.file.Files
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.flowOf
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test

/**
 * O2 gate: fault-injection tests proving interruption or corruption never
 * replaces usable data. Every test drives the real OfflineStore against a
 * temporary directory with a fake transport and fake manifests. Mirrors the
 * iOS `OfflineStoreTests`.
 */
class OfflineStoreTest {

    @Test fun measureUnchangedHadeethEncPublishedManifest() = runBlocking {
        val input = System.getenv("HAD73_PUBLISHED_MANIFEST")
        assumeTrue("Requires the prepared real HadeethEnc receipt", input != null)
        val payload = File(checkNotNull(input)).readText()
        val wire = Json { ignoreUnknownKeys = true }
        val parsed = wire.decodeFromString(OfflineManifest.serializer(), payload)
        assertEquals("hadeethenc-pilot", parsed.collectionSlug)
        assertEquals(3581, parsed.chunks.size)
        val owner = "had73-fixture-owner"
        val installed = parsed.copy(
            restrictedToAccount = true,
            protectedAccountSubject = owner,
            offlineAccessUntil = (System.currentTimeMillis() + 300_000).toDouble()
        )
        val directory = Files.createTempDirectory("published-manifest").toFile()
        tempDirs.add(directory)
        val slug = installed.collectionSlug
        val collection = File(directory, slug).apply { mkdir() }
        File(collection, "published-manifest.json").writeText(
            Json.encodeToString(OfflineManifest.serializer(), installed)
        )
        var account = owner
        var response: OfflineManifest? = installed.copy(chunks = emptyList())
        val store = OfflineStore(
            root = directory,
            publishedContentProvider = PublishedContentProvider(
                catalog = { PublishedContentCatalog(emptyList(), null) },
                manifest = { response },
                installedAccess = { _, _ -> flowOf(null) },
                accountSubject = { account }
            )
        )
        assertEquals(installed, store.publishedReaderManifest(slug))
        repeat(100) { store.refreshPublishedManifest(slug) }
        val allocations = ManagementFactory.getThreadMXBean() as ThreadMXBean
        assertTrue(
            "The pinned JVM must expose allocations",
            allocations.isThreadAllocatedMemoryEnabled
        )
        val thread = Thread.currentThread().threadId()
        val allocatedBefore = allocations.getThreadAllocatedBytes(thread)
        val durations = List(600) {
            val before = System.nanoTime()
            store.refreshPublishedManifest(slug)
            System.nanoTime() - before
        }
        val allocated = allocations.getThreadAllocatedBytes(thread) - allocatedBefore
        val bytesPerRefresh = allocated / durations.size
        val sorted = durations.sorted()
        println(
            "HAD73_PUBLISHED rows=${installed.chunks.size} p50Ns=${sorted[299]} " +
                "p95Ns=${sorted[569]} bytesPerRefresh=$bytesPerRefresh"
        )
        assertTrue(
            "Unchanged manifest allocated $bytesPerRefresh bytes",
            bytesPerRefresh < 8 * 1024
        )
        account = "had73-other-owner"
        assertNull(store.publishedReaderManifest(slug))
        account = owner
        assertEquals(installed, store.publishedReaderManifest(slug))
        response = null
        assertNull(store.publishedReaderManifest(slug))
    }

    @Test fun sharedOverlayReplacementAndWithdrawalSurviveReopen() = runBlocking {
        val slug = "synthetic-overlay"
        val id = "abcdef12-3456-7890-abcd-1234567890ab"
        val arabic = "نص تجريبي"
        val digest = "d".repeat(64)
        val base = "od2:$digest"
        val deadline = System.currentTimeMillis() + 180_000
        val origin = "https://example.invalid"
        val root = Files.createTempDirectory("shared-overlay").toFile().also(tempDirs::add)
        val directory = File(root, "$slug/base/${OfflineModels.directoryName(base)}").apply {
            mkdirs()
        }
        val manifest = OfflineManifest(
            format = OfflineDumps.MANIFEST_FORMAT,
            schemaVersion = 2.0,
            kind = "base",
            collectionSlug = slug,
            contentVersion = base,
            byteSize = 100.0,
            sha256 = digest,
            minAppVersion = "0.1.0",
            generatedAt = 1.0,
            license = license.copy(terms = license.terms.copy(permitsRedistribution = true)),
            downloadUrl = "$origin/pack-$digest.json",
            compatiblePacks = emptyList(),
            index = DevelopmentContentIndex(digest, 30.0, 1.0, "$origin/index-$digest.json"),
            locales = listOf(DevelopmentContentLocale("ar", "v1", 1.0)),
            offlineAccessUntil = deadline.toDouble(),
            editions = listOf(ContentReleaseEdition("ar", "ar", "v1", digest, 1.0)),
            chunks = listOf(
                DevelopmentContentChunk(
                    "1",
                    id,
                    30.0,
                    digest,
                    "$origin/chunk-$digest.json",
                    packRecord = DevelopmentPackRecord(1, 30, digest)
                )
            )
        )
        File(
            directory,
            "manifest.json"
        ).writeText(Json.encodeToString(OfflineManifest.serializer(), manifest))
        File(root, "registry.json").writeText(
            Json.encodeToString(
                OfflineRegistry.serializer(),
                OfflineRegistry(
                    collections = mapOf(slug to OfflineCollectionRecord(activeBase = base))
                )
            )
        )
        val original = ReaderHadith(
            _id = id,
            provider = "local_dump",
            canonicalId = id,
            providerHadithId = "1",
            collectionSlug = slug,
            arabicText = arabic,
            referenceDisplay = "Fixture 1",
            collectionName = "Fixture",
            authenticity = AuthenticityClaim(
                kind = "unverified",
                claimScope = "none",
                sourceLabel = "Fixture",
                sourceName = "Fixture",
                sourceUrl = origin,
                verificationMethod = "unavailable"
            )
        )

        fun ready(
            revision: String,
            kind: String,
            content: String
        ): OfflineTranslationOverlayResponse {
            val payload = Json.encodeToString(
                InstalledTranslationOverlay.serializer(),
                InstalledTranslationOverlay(
                    1,
                    slug,
                    base,
                    "ru",
                    (deadline - 60_000).toDouble(),
                    listOf(
                        InstalledTranslationOverlay.Translation(
                            id,
                            revision,
                            OfflineDumps.sha256Hex(arabic.encodeToByteArray()),
                            kind,
                            content
                        )
                    )
                )
            )
            return OfflineTranslationOverlayResponse(
                "ready",
                OfflineDumps.sha256Hex(payload.encodeToByteArray()),
                payload
            )
        }

        val knownVersions = mutableListOf<String?>()
        val replies = ArrayDeque<OfflineTranslationOverlayResponse>()
        val provider = PublishedContentProvider(
            catalog = { PublishedContentCatalog(emptyList(), null) },
            manifest = { null },
            installedAccess = { _, _ -> flowOf(null) },
            translationOverlay = { _, _, _, known ->
                knownVersions.add(known)
                replies.removeFirstOrNull() ?: throw java.io.IOException("Fixture offline")
            }
        )
        fun open(): OfflineStore = OfflineStore(root = root, publishedContentProvider = provider)

        suspend fun current(store: OfflineStore) = store.installedSharedTranslations(
            requireNotNull(store.installedCuratedManifest(slug)),
            "ru",
            listOf(original)
        )[id]?.translation

        val store = open()
        val initial = ready("first", "gemini_ai", "Первый текст.")
        val corrected = ready("second", "community", "Исправленный текст.")
        replies.addAll(listOf(initial, OfflineTranslationOverlayResponse("unchanged")))
        assertEquals("ready", store.syncTranslationOverlay(slug, "ru"))
        assertEquals("first", current(open())?.revisionId)
        assertEquals("unchanged", store.syncTranslationOverlay(slug, "ru"))
        val disconnected = runCatching {
            store.syncTranslationOverlay(slug, "ru")
        }.exceptionOrNull()
        assertTrue(disconnected is java.io.IOException)
        assertEquals("first", current(open())?.revisionId)

        replies.add(OfflineTranslationOverlayResponse("changed"))
        val interrupted = runCatching { store.syncTranslationOverlay(slug, "ru") }.exceptionOrNull()
        assertTrue(interrupted is java.io.IOException)
        assertNull(current(open()))
        replies.addAll(
            listOf(
                initial,
                OfflineTranslationOverlayResponse("changed"),
                corrected,
                OfflineTranslationOverlayResponse("absent")
            )
        )
        assertEquals("ready", store.syncTranslationOverlay(slug, "ru"))
        assertEquals("ready", store.syncTranslationOverlay(slug, "ru"))
        assertEquals("second", current(open())?.revisionId)
        assertEquals("Исправленный текст.", current(open())?.content)
        assertEquals("community", current(open())?.kind)
        assertEquals("absent", open().syncTranslationOverlay(slug, "ru"))
        assertNull(current(open()))
        assertEquals(
            listOf(
                null,
                initial.version,
                initial.version,
                initial.version,
                null,
                null,
                initial.version,
                null,
                corrected.version
            ),
            knownVersions
        )
    }

    private val tempDirs = mutableListOf<File>()

    @After
    fun tearDown() {
        tempDirs.forEach { it.deleteRecursively() }
        tempDirs.clear()
    }

    private val license = OfflineLicenseRecord(
        sourceKey = "sunnah_now",
        sourceName = "Sunnah.now",
        sourceUrl = "https://sunnah.now",
        terms = OfflineLicenseTerms(
            kind = "verified",
            licenseName = "Sunnah.now early-access data grant",
            licenseUrl = "https://github.com/sunnah-now/database",
            permitsDisplay = true,
            permitsRedistribution = false,
            permitsOfflineDistribution = true,
            verifiedAt = 1700000000000.0,
        ),
    )

    private fun hadith(id: String, tag: String) = OfflineDumpHadith(
        canonicalId = "sunnah_now:bukhari:$id",
        provider = "sunnah_now",
        collectionSlug = "bukhari",
        providerHadithId = id,
        volumeId = "2",
        arabicText = "نص $id · $tag",
        referenceDisplay = "Sahih al-Bukhari · Hadith $id",
        collectionName = "Sahih al-Bukhari",
        authenticity = OfflineAuthenticity(
            kind = "collection_scope",
            normalizedGrade = "sahih",
            claimScope = "collection",
            sourceLabel = "Documented Sahih collection",
            sourceName = "Sunnah.now",
            sourceUrl = "https://sunnah.now",
            verificationMethod = "manual_collection_mapping",
        ),
    )

    private val json = Json { ignoreUnknownKeys = true }

    private fun baseBytes(
        versionHex: String,
        ids: List<String>,
        generatedAt: Double = 1700000000000.0,
        slug: String = "bukhari",
    ): ByteArray {
        val name = if (slug == "bukhari") "Sahih al-Bukhari" else slug
        val dump = OfflineBaseDump(
            format = OfflineDumps.BASE_FORMAT,
            schemaVersion = 1.0,
            collectionSlug = slug,
            collectionName = name,
            contentVersion = "od1:$versionHex",
            generatedAt = generatedAt,
            license = license,
            hadiths = ids.map {
                hadith(it, versionHex.take(4)).copy(
                    canonicalId = "sunnah_now:$slug:$it",
                    collectionSlug = slug,
                    collectionName = name,
                    referenceDisplay = "$name · Hadith $it",
                )
            },
        )
        return json.encodeToString(OfflineBaseDump.serializer(), dump).toByteArray(Charsets.UTF_8)
    }

    private fun manifest(
        versionHex: String,
        bytes: ByteArray,
        generatedAt: Double = 1700000000000.0,
        minAppVersion: String = "0.1.0",
        slug: String = "bukhari",
    ) = OfflineManifest(
        format = OfflineDumps.MANIFEST_FORMAT,
        schemaVersion = 1.0,
        kind = "base",
        collectionSlug = slug,
        contentVersion = "od1:$versionHex",
        byteSize = bytes.size.toDouble(),
        sha256 = OfflineDumps.sha256Hex(bytes),
        minAppVersion = minAppVersion,
        generatedAt = generatedAt,
        license = license,
        compatiblePacks = emptyList(),
        downloadUrl = "https://example.invalid/$slug.json",
    )

    private class FakeTransport : OfflineDownloadTransport {
        var handler: (String) -> ByteArray = { ByteArray(0) }
        var gate: CompletableDeferred<Unit>? = null
        override suspend fun downloadToFile(
            url: String,
            tmpFile: File,
            byteSize: Long,
            progress: (Double) -> Unit
        ) {
            gate?.await()
            tmpFile.writeBytes(handler(url))
            progress(1.0)
        }
    }

    private class FakeManifests(var bases: List<OfflineManifest>, var packs: List<OfflineManifest> = emptyList())

    private fun makeStore(
        transport: FakeTransport = FakeTransport(),
        server: FakeManifests,
        anchors: Set<String> = emptySet(),
        scope: kotlinx.coroutines.CoroutineScope,
    ): Pair<OfflineStore, File> {
        val root = Files.createTempDirectory("offline-test").toFile()
        tempDirs.add(root)
        val store = OfflineStore(
            root = root,
            transport = transport,
            appVersion = "0.1.0",
            manifestProvider = { OfflineManifestsResponse(server.bases, server.packs) },
            ioScope = scope,
        )
        store.setAnchorProvider("bukhari") { anchors }
        store.noteManifests(server.bases, server.packs)
        return store to root
    }

    private fun hex(char: Char) = char.toString().repeat(64)

    private suspend fun waitUntil(timeoutMs: Long = 10_000, condition: () -> Boolean) {
        withTimeout(timeoutMs) {
            while (!condition()) delay(25)
        }
    }

    // MARK: - Happy path

    @Test
    fun downloadVerifiesAndActivates() = runBlocking {
        val bytes = baseBytes(hex('a'), listOf("1", "2"))
        val server = FakeManifests(listOf(manifest(hex('a'), bytes)))
        val transport = FakeTransport()
        transport.handler = { bytes }
        val (store, _) = makeStore(transport, server, scope = this)

        assertEquals(OfflineEnqueueResult.Started, store.enqueue("bukhari", "base", null))
        waitUntil { store.recordFor("bukhari").activeBase != null }
        assertEquals("od1:${hex('a')}", store.recordFor("bukhari").activeBase)
        assertNotNull(store.loadActiveDump("bukhari"))
        val status = store.status("bukhari", null)
        assertTrue(status is OfflineCollectionStatus.Active)
        assertEquals("od1:${hex('a')}", (status as OfflineCollectionStatus.Active).version)
        assertEquals(OfflineEnqueueResult.AlreadyActive, store.enqueue("bukhari", "base", null))
    }

    // MARK: - Corruption never replaces usable data

    @Test
    fun corruptUpdateKeepsPreviousVersionActive() = runBlocking {
        val v1 = baseBytes(hex('a'), listOf("1", "2"))
        val server = FakeManifests(listOf(manifest(hex('a'), v1)))
        val transport = FakeTransport()
        transport.handler = { v1 }
        val (store, _) = makeStore(
            transport, server,
            anchors = setOf("sunnah_now:bukhari:1", "sunnah_now:bukhari:2"),
            scope = CoroutineScope(SupervisorJob() + Dispatchers.Default),
        )
        assertEquals(OfflineEnqueueResult.Started, store.enqueue("bukhari", "base", null))
        waitUntil { store.recordFor("bukhari").activeBase != null }
        assertEquals("od1:${hex('a')}", store.recordFor("bukhari").activeBase)

        // v2 arrives with one flipped byte: same size, wrong hash.
        val cleanV2 = baseBytes(hex('b'), listOf("1", "2"), generatedAt = 1700000100000.0)
        val corruptV2 = cleanV2.copyOf().also { it[it.size - 20] = (it[it.size - 20].toInt() xor 0xFF).toByte() }
        transport.handler = { corruptV2 }
        val m2 = manifest(hex('b'), cleanV2, generatedAt = 1700000100000.0)
        server.bases = listOf(m2)
        store.noteManifests(listOf(m2))
        assertEquals(OfflineEnqueueResult.Started, store.enqueue("bukhari", "base", null))
        waitUntil { store.recordFor("bukhari").download?.state == OfflineDownloadState.FAILED.wire }
        val status = store.status("bukhari", null)
        assertTrue(status is OfflineCollectionStatus.Failed)
        assertTrue((status as OfflineCollectionStatus.Failed).reason.contains("checksum"))
        // Previous version is still active and still reads.
        assertEquals("od1:${hex('a')}", store.recordFor("bukhari").activeBase)
        assertEquals(2, store.loadActiveDump("bukhari")?.hadiths?.size)
    }

    @Test
    fun downloadAndUpdateAllowSavedAnchorsOutsideInstalledCoverage() = runBlocking {
        val v1 = baseBytes(hex('a'), listOf("1"))
        val m1 = manifest(hex('a'), v1)
        val transport = FakeTransport()
        transport.handler = { v1 }
        val server = FakeManifests(listOf(m1))
        val (store, _) = makeStore(
            transport,
            server,
            anchors = setOf("sunnah_now:bukhari:1", "sunnah_now:bukhari:5"),
            scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        )
        assertEquals(OfflineEnqueueResult.Started, store.enqueue("bukhari", "base", null))
        waitUntil { store.recordFor("bukhari").activeBase == m1.contentVersion }

        val v2 = baseBytes(hex('b'), listOf("1", "2"), generatedAt = 1700000100000.0)
        val m2 = manifest(hex('b'), v2, generatedAt = 1700000100000.0)
        transport.handler = { v2 }
        server.bases = listOf(m2)
        store.noteManifests(listOf(m2))
        assertEquals(OfflineEnqueueResult.Started, store.enqueue("bukhari", "base", null))
        waitUntil { store.recordFor("bukhari").activeBase == m2.contentVersion }
        assertEquals(2, store.loadActiveDump("bukhari")?.hadiths?.size)

        assertTrue(store.rollback("bukhari", m1.contentVersion))
        assertEquals(m1.contentVersion, store.recordFor("bukhari").activeBase)
        val previousHadiths = store.loadActiveDump("bukhari")?.hadiths
        assertEquals(listOf("1"), previousHadiths?.map { it.providerHadithId })
    }

    @Test
    fun coldOfflinePageRecoversVerifiedPreviousBase() = runBlocking {
        val v1 = hex('a')
        val v2 = hex('b')
        val newerTime = 1700000100000.0
        val first = baseBytes(v1, listOf("1"))
        val updated = baseBytes(v2, listOf("1"), generatedAt = newerTime)
        val m1 = manifest(v1, first)
        val m2 = manifest(v2, updated, generatedAt = newerTime)
        val transport = FakeTransport().apply { handler = { first } }
        val downloads = SupervisorJob()
        val server = FakeManifests(listOf(m1))
        val (store, root) = makeStore(
            transport,
            server,
            scope = CoroutineScope(downloads + Dispatchers.Default)
        )
        assertEquals(OfflineEnqueueResult.Started, store.enqueue("bukhari", "base", null))
        downloads.children.toList().forEach { it.join() }
        assertEquals(m1.contentVersion, store.recordFor("bukhari").activeBase)
        transport.handler = { updated }
        server.bases = listOf(m2)
        store.noteManifests(listOf(m2))
        assertEquals(OfflineEnqueueResult.Started, store.enqueue("bukhari", "base", null))
        downloads.children.toList().forEach { it.join() }
        assertEquals(m2.contentVersion, store.recordFor("bukhari").activeBase)
        downloads.cancel()

        val activeFile = File(root, "bukhari/base/od1-$v2/dump.json")
        activeFile.writeText(updated.decodeToString().replace(" · bbbb", " · cccc"))
        val reopened = OfflineStore(root = root, chunkDirectory = File(root, "empty-cache"))
        val item = reopened.offlinePage("bukhari", "2", 0, null, "1")?.items?.firstOrNull()
        assertEquals("sunnah_now:bukhari:1", item?.canonicalId)
        assertEquals("نص 1 · aaaa", item?.arabicText)
        assertEquals(m1.contentVersion, reopened.recordFor("bukhari").activeBase)
    }

    @Test
    fun coldOfflinePageRejectsMissingBaseReceipt() = assertColdOfflinePageRejectsBaseReceipt(null)

    @Test
    fun coldOfflinePageRejectsUnreadableBaseReceipt() = assertColdOfflinePageRejectsBaseReceipt("{")

    private fun assertColdOfflinePageRejectsBaseReceipt(replacement: String?) = runBlocking {
        val version = hex('a')
        val bytes = baseBytes(version, listOf("1"))
        val receipt = manifest(version, bytes)
        val transport = FakeTransport().apply { handler = { bytes } }
        val downloads = SupervisorJob()
        val (store, root) = makeStore(
            transport,
            FakeManifests(listOf(receipt)),
            scope = CoroutineScope(downloads + Dispatchers.Default)
        )
        try {
            assertEquals(OfflineEnqueueResult.Started, store.enqueue("bukhari", "base", null))
            downloads.children.toList().forEach { it.join() }
            assertEquals(receipt.contentVersion, store.recordFor("bukhari").activeBase)
            val coldStore = {
                OfflineStore(root = root, chunkDirectory = File(root, "empty-cache"))
            }
            assertEquals(
                "sunnah_now:bukhari:1",
                coldStore().offlinePage(
                    "bukhari",
                    "2",
                    0,
                    null,
                    "1"
                )?.items?.singleOrNull()?.canonicalId
            )
            val installedReceipt = File(root, "bukhari/base/od1-$version/manifest.json")
            if (replacement == null) {
                assertTrue(installedReceipt.delete())
            } else {
                installedReceipt.writeText(replacement)
            }
            assertNull(coldStore().offlinePage("bukhari", "2", 0, null, "1"))
        } finally {
            downloads.cancel()
        }
    }

    @Test
    fun replacementMissingSavedAnchorsIsRefused() = assertReplacementMissingSavedAnchorsIsRefused()

    @Test
    fun replacementMissingSavedAnchorsIsRefusedWhenInstalledBaseIsUnreadable() =
        assertReplacementMissingSavedAnchorsIsRefused("invalid dump".toByteArray())

    @Test
    fun replacementMissingSavedAnchorsIsRefusedWhenInstalledDigestDoesNotMatch() =
        assertReplacementMissingSavedAnchorsIsRefused(baseBytes(hex('a'), listOf("1", "3")))

    private fun assertReplacementMissingSavedAnchorsIsRefused(
        installedReplacement: ByteArray? = null
    ) = runBlocking {
        val v1 = baseBytes(hex('a'), listOf("1", "2"))
        val server = FakeManifests(listOf(manifest(hex('a'), v1)))
        val transport = FakeTransport()
        transport.handler = { v1 }
        val (store, root) = makeStore(
            transport, server,
            anchors = setOf("sunnah_now:bukhari:1", "sunnah_now:bukhari:2"),
            // Keep commands and download activation on one dispatcher, as in the app.
            scope = this
        )
        assertEquals(OfflineEnqueueResult.Started, store.enqueue("bukhari", "base", null))
        waitUntil { store.recordFor("bukhari").activeBase != null }

        if (installedReplacement != null) {
            val directory = OfflineModels.directoryName("od1:${hex('a')}")
            File(root, "bukhari/base/$directory/dump.json").writeBytes(installedReplacement)
        }

        // v2 is valid but drops hadith 2, which the user saved.
        val v2 = baseBytes(hex('c'), listOf("1", "3"), generatedAt = 1700000100000.0)
        transport.handler = { v2 }
        val m2 = manifest(hex('c'), v2, generatedAt = 1700000100000.0)
        server.bases = listOf(m2)
        store.noteManifests(listOf(m2))
        assertEquals(OfflineEnqueueResult.Started, store.enqueue("bukhari", "base", null))
        waitUntil {
            val record = store.recordFor("bukhari")
            val refused = record.download?.state == OfflineDownloadState.FAILED.wire
            refused || record.activeBase == m2.contentVersion
        }
        assertTrue(store.status("bukhari", null) is OfflineCollectionStatus.Failed)
        assertEquals("od1:${hex('a')}", store.recordFor("bukhari").activeBase)
        if (installedReplacement == null) {
            assertEquals(2, store.loadActiveDump("bukhari")?.hadiths?.size)
        }
    }

    @Test
    fun incompatiblePackIsRefused() = runBlocking {
        val v1 = baseBytes(hex('a'), listOf("1"))
        val server = FakeManifests(listOf(manifest(hex('a'), v1)))
        val transport = FakeTransport()
        transport.handler = { v1 }
        val (store, _) = makeStore(transport, server, scope = this)
        assertEquals(OfflineEnqueueResult.Started, store.enqueue("bukhari", "base", null))
        waitUntil { store.recordFor("bukhari").activeBase != null }

        val pack = OfflineTranslationPack(
            format = OfflineDumps.PACK_FORMAT,
            schemaVersion = 1.0,
            collectionSlug = "bukhari",
            language = "ur",
            baseContentVersion = "od1:${hex('b')}", // targets a base we do not have
            contentVersion = "od1:${hex('d')}",
            generatedAt = 1700000100000.0,
            license = license,
            entries = listOf(
                OfflinePackEntry("sunnah_now:bukhari:1", "ur", "ترجمہ", "official", "Sunnah.now"),
            ),
        )
        val packBytes = json.encodeToString(OfflineTranslationPack.serializer(), pack)
            .toByteArray(Charsets.UTF_8)
        val packManifest = OfflineManifest(
            format = OfflineDumps.MANIFEST_FORMAT,
            schemaVersion = 1.0,
            kind = "pack",
            collectionSlug = "bukhari",
            locale = "ur",
            contentVersion = "od1:${hex('d')}",
            baseContentVersion = "od1:${hex('b')}",
            byteSize = packBytes.size.toDouble(),
            sha256 = OfflineDumps.sha256Hex(packBytes),
            minAppVersion = "0.1.0",
            generatedAt = 1700000100000.0,
            license = license,
            compatiblePacks = emptyList(),
            downloadUrl = "https://example.invalid/pack.json",
        )
        transport.handler = { packBytes }
        server.packs = listOf(packManifest)
        store.noteManifests(server.bases, listOf(packManifest))
        assertEquals(OfflineEnqueueResult.Started, store.enqueue("bukhari", "pack", "ur"))
        waitUntil { store.recordFor("bukhari").download?.state == OfflineDownloadState.FAILED.wire }
        assertTrue(store.status("bukhari", "ur") is OfflineCollectionStatus.Failed)
        assertEquals("od1:${hex('a')}", store.recordFor("bukhari").activeBase)
        assertNull(store.recordFor("bukhari").activePacks["ur"])
    }

    @Test
    fun installedVersionOnePackCannotBypassRevocationIdentity() = runBlocking {
        val bytes = baseBytes(hex('a'), listOf("1"))
        val base = manifest(hex('a'), bytes)
        val transport = FakeTransport().apply { handler = { bytes } }
        val server = FakeManifests(listOf(base))
        val (store, _) = makeStore(transport, server, scope = this)
        assertEquals(OfflineEnqueueResult.Started, store.enqueue("bukhari", "base", null))
        waitUntil { store.recordFor("bukhari").activeBase != null }
        val pack = OfflineTranslationPack(OfflineDumps.PACK_FORMAT, 1.0, "bukhari", "ur", "od1:${hex('a')}", "od1:${hex('d')}", 1700000100000.0, license,
            listOf(OfflinePackEntry("sunnah_now:bukhari:1", "ur", "Unvalidated legacy community text", "community", "Community")))
        val packBytes = json.encodeToString(OfflineTranslationPack.serializer(), pack).toByteArray()
        val packManifest = OfflineManifest(OfflineDumps.MANIFEST_FORMAT, 1.0, "pack", "bukhari", "ur", "od1:${hex('d')}", "od1:${hex('a')}", packBytes.size.toDouble(), OfflineDumps.sha256Hex(packBytes), "0.1.0", 1700000100000.0, license, emptyList(), "https://example.invalid/pack.json")
        transport.handler = { packBytes }
        store.noteManifests(listOf(base), listOf(packManifest))
        assertEquals(OfflineEnqueueResult.Started, store.enqueue("bukhari", "pack", "ur"))
        waitUntil { store.recordFor("bukhari").activePacks["ur"] != null }
        assertNotNull(store.loadActivePack("bukhari", "ur"))
        assertNull(store.translation("sunnah_now:bukhari:1", "bukhari", "ur"))
        val reader = store.offlineHadith("sunnah_now:bukhari:1", "bukhari", "ur")
        assertNotNull(reader); assertTrue(reader!!.arabicText.isNotEmpty())
        assertFalse(reader.englishText == "Unvalidated legacy community text")
    }

    @Test
    fun twoCollectionsDownloadConcurrently() = runBlocking {
        // Regression: one shared run job meant starting a second collection
        // cancelled the first, so only one could download.
        val bytesBukhari = baseBytes(hex('a'), listOf("1"))
        val bytesMuslim = baseBytes(hex('a'), listOf("1"), slug = "muslim")
        val server = FakeManifests(
            listOf(
                manifest(hex('a'), bytesBukhari),
                manifest(hex('a'), bytesMuslim, slug = "muslim"),
            ),
        )
        val transport = FakeTransport()
        val gate = CompletableDeferred<Unit>()
        transport.gate = gate
        transport.handler = { url -> if (url.contains("muslim")) bytesMuslim else bytesBukhari }
        val (store, _) = makeStore(transport, server, scope = this)

        assertEquals(OfflineEnqueueResult.Started, store.enqueue("bukhari", "base", null))
        assertEquals(OfflineEnqueueResult.Started, store.enqueue("muslim", "base", null))
        waitUntil { store.recordFor("bukhari").download?.state == OfflineDownloadState.DOWNLOADING.wire }
        waitUntil { store.recordFor("muslim").download?.state == OfflineDownloadState.DOWNLOADING.wire }

        gate.complete(Unit)
        waitUntil { store.recordFor("bukhari").activeBase != null }
        waitUntil { store.recordFor("muslim").activeBase != null }
        assertEquals(1, store.loadActiveDump("bukhari")?.hadiths?.size)
        assertEquals(1, store.loadActiveDump("muslim")?.hadiths?.size)
    }

    @Test
    fun offlinePagesCarryLegacyWireValues() = runBlocking {
        // Regression (device crash in saveProgress): offline pages claimed
        // the dump's od1: version and an "offline-…" page key, which the R1
        // ReadingPosition require() rejects. Offline chunking is
        // approximate, so pages carry "legacy" and restoration resolves by
        // semantic anchor. Building the position exactly like saveProgress
        // does must not throw.
        val bytes = baseBytes(hex('a'), listOf("1", "2"))
        val server = FakeManifests(listOf(manifest(hex('a'), bytes)))
        val transport = FakeTransport()
        transport.handler = { bytes }
        val (store, _) = makeStore(transport, server, scope = this)
        assertEquals(OfflineEnqueueResult.Started, store.enqueue("bukhari", "base", null))
        waitUntil { store.recordFor("bukhari").activeBase != null }

        val page = store.offlinePage("bukhari", "2", 0, null)
        assertNotNull(page)
        assertEquals("legacy", page!!.contentVersion)
        assertEquals("legacy", page.pageKey)
        // Same construction as ReaderViewModel.saveProgress.
        val anchor = page.items.first()
        com.hadithly.app.core.data.ReadingPosition(
            anchor = com.hadithly.app.core.data.ReadingPositionAnchor(
                provider = anchor.provider,
                collectionSlug = anchor.collectionSlug,
                providerHadithId = anchor.providerHadithId,
            ),
            contentVersion = page.contentVersion,
            volumeId = anchor.volumeId ?: "2",
            chapterId = anchor.chapterId,
            pageKey = page.pageKey,
            displayPageIndex = 1.0,
            rawPageOffset = 0.0,
            normalizedOffset = 0.0,
            layoutSignature = "legacy",
            updatedAt = 1700000000000.0,
        )
        Unit
    }

    @Test
    fun offlineContentsAndPagingUseSourceChapterOrder() = runBlocking {
        val version = hex('a')
        val seed = json.decodeFromString(
            OfflineBaseDump.serializer(),
            baseBytes(version, listOf("135", "242")).decodeToString()
        )
        val dump = seed.copy(
            hadiths = listOf(
                seed.hadiths[0].copy(chapterId = "2", chapterName = "Second chapter"),
                seed.hadiths[1].copy(chapterId = "1", bookName = "باب أول")
            )
        )
        val bytes = json.encodeToString(OfflineBaseDump.serializer(), dump).toByteArray()
        val server = FakeManifests(listOf(manifest(version, bytes)))
        val transport = FakeTransport()
        transport.handler = { bytes }
        val (store, _) = makeStore(transport, server, scope = this)
        assertEquals(OfflineEnqueueResult.Started, store.enqueue("bukhari", "base", null))
        waitUntil { store.recordFor("bukhari").activeBase != null }

        val volume = store.offlineOutline("bukhari")?.volumes?.first()
        assertEquals(listOf("242", "135"), volume?.chapters?.map { it.firstProviderHadithId })
        assertEquals("باب أول", volume?.chapters?.first()?.title)
        val page = store.offlinePage("bukhari", "2", 0, null)
        assertEquals(listOf("242", "135"), page?.items?.map { it.providerHadithId })
    }

    @Test
    fun offlinePagePlanPreservesVolumesTargetsAndTracksActivationRollback() = runBlocking {
        val version = hex('a')
        val updatedVersion = hex('b')
        val now = 1700000100000.0
        val seed = json.decodeFromString(
            OfflineBaseDump.serializer(),
            baseBytes(version, listOf("2")).decodeToString()
        )
        val first = seed.copy(
            hadiths = listOf(
                hadith("2", "first").copy(chapterId = "2", arabicText = "ن".repeat(6000)),
                hadith("10", "first").copy(volumeId = null, chapterId = "1"),
                hadith("14.2", "first").copy(chapterId = "1"),
                hadith("3", "first").copy(chapterId = "2"),
                hadith("8", "first").copy(volumeId = "1", chapterId = null),
                hadith("14.10", "first").copy(chapterId = "1")
            )
        )
        val second = first.copy(
            contentVersion = "od1:$updatedVersion",
            generatedAt = now,
            hadiths = first.hadiths.map {
                if (it.providerHadithId == "3") hadith("4", "updated").copy(chapterId = "2") else it
            }
        )
        val oldBytes = json.encodeToString(OfflineBaseDump.serializer(), first).encodeToByteArray()
        val newBytes = json.encodeToString(OfflineBaseDump.serializer(), second).encodeToByteArray()
        val originalManifest = manifest(version, oldBytes)
        val newManifest = manifest(updatedVersion, newBytes, generatedAt = now)
        val server = FakeManifests(listOf(originalManifest))
        val transport = FakeTransport().apply { handler = { oldBytes } }
        val (store, root) = makeStore(transport, server, scope = this)
        assertEquals(OfflineEnqueueResult.Started, store.enqueue("bukhari", "base", null))
        waitUntil { store.recordFor("bukhari").activeBase == originalManifest.contentVersion }

        val opening = checkNotNull(store.offlinePage("bukhari", "2", 0, "en"))
        assertEquals(listOf("14.2", "14.10"), opening.items.map { it.providerHadithId })
        assertEquals(1.0, opening.page, 0.0)
        assertEquals(3.0, opening.totalPages, 0.0)
        assertEquals("legacy", opening.contentVersion)
        assertEquals("legacy", opening.pageKey)
        assertTrue(opening.hasMore)
        assertEquals(opening, store.offlinePage("bukhari", "2", -1, "ar"))
        assertEquals(opening, store.offlinePage("bukhari", "2", 2, "ru", targetHadith = "14.10"))

        val longPage = checkNotNull(store.offlinePage("bukhari", "2", 1, null))
        assertEquals(listOf("2"), longPage.items.map { it.providerHadithId })
        assertEquals(6000, longPage.items.single().arabicText.length)
        val last = checkNotNull(store.offlinePage("bukhari", "2", Int.MAX_VALUE, null))
        assertEquals(listOf("3"), last.items.map { it.providerHadithId })
        assertFalse(last.hasMore)
        assertNull(store.offlinePage("bukhari", "2", 0, null, targetHadith = "8"))
        assertNull(store.offlinePage("bukhari", "missing", 0, null))
        val firstVolume = checkNotNull(store.offlinePage("bukhari", "1", 0, null))
        assertEquals(listOf("8", "10"), firstVolume.items.map { it.providerHadithId })
        val allVolumes = checkNotNull(store.offlinePage("bukhari", null, 1, null))
        assertEquals(
            listOf("3", "8", "10", "14.2", "14.10"),
            allVolumes.items.map { it.providerHadithId }
        )
        val results = (0 until 48).map { index ->
            async(Dispatchers.Default) {
                when (index % 3) {
                    0 -> store.offlinePage("bukhari", "1", 0, "en")
                    1 -> store.offlinePage("bukhari", "2", 0, "ar")
                    else -> store.offlinePage("bukhari", null, 1, "ru")
                }
            }
        }.awaitAll()
        results.forEachIndexed { index, actual ->
            assertEquals(listOf(firstVolume, opening, allVolumes)[index % 3], actual)
        }
        assertEquals(opening, store.offlinePage("bukhari", "2", 0, "kk"))

        server.bases = listOf(newManifest)
        transport.handler = { newBytes }
        store.noteManifests(server.bases)
        assertEquals(OfflineEnqueueResult.Started, store.enqueue("bukhari", "base", null))
        waitUntil { store.recordFor("bukhari").activeBase == newManifest.contentVersion }
        assertNull(store.offlinePage("bukhari", "2", 0, null, targetHadith = "3"))
        assertEquals(
            listOf("4"),
            store.offlinePage(
                "bukhari",
                "2",
                0,
                "en",
                targetHadith = "4"
            )?.items?.map { it.providerHadithId }
        )

        assertTrue(store.rollback("bukhari", originalManifest.contentVersion))
        assertEquals(opening, store.offlinePage("bukhari", "2", 0, null))
        assertEquals(last, store.offlinePage("bukhari", "2", 0, null, targetHadith = "3"))
        assertNull(store.offlinePage("bukhari", "2", 0, null, targetHadith = "4"))
        val reopened = OfflineStore(
            root = root,
            transport = FakeTransport(),
            ioScope = this
        )
        assertEquals(last, reopened.offlinePage("bukhari", "2", 2, null))
        store.delete("bukhari")
        assertNull(store.offlinePage("bukhari", "2", 2, null))
    }

    // MARK: - Interruption and process death

    @Test
    fun pauseThenRetryCompletesWithoutClobbering() = runBlocking {
        val bytes = baseBytes(hex('a'), listOf("1"))
        val server = FakeManifests(listOf(manifest(hex('a'), bytes)))
        val transport = FakeTransport()
        val gate = CompletableDeferred<Unit>()
        transport.gate = gate
        transport.handler = { bytes }
        val (store, _) = makeStore(transport, server, scope = this)

        assertEquals(OfflineEnqueueResult.Started, store.enqueue("bukhari", "base", null))
        waitUntil { store.recordFor("bukhari").download?.state == OfflineDownloadState.DOWNLOADING.wire }
        assertEquals(
            OfflineDownloadState.DOWNLOADING.wire,
            store.recordFor("bukhari").download?.state,
        )
        // Pause cancels the suspended run; an immediate retry must win over
        // the stale run's resume (the iOS-found generation-guard regression).
        store.pause("bukhari")
        assertEquals(
            OfflineDownloadState.PAUSED.wire,
            store.recordFor("bukhari").download?.state,
        )
        assertNull(store.recordFor("bukhari").activeBase)
        store.retry("bukhari")
        gate.complete(Unit)
        waitUntil { store.recordFor("bukhari").activeBase != null }
        assertEquals("od1:${hex('a')}", store.recordFor("bukhari").activeBase)
        assertEquals(1, store.loadActiveDump("bukhari")?.hadiths?.size)
    }

    @Test
    fun freshStoreOverSameRootKeepsActiveVersion() = runBlocking {
        val bytes = baseBytes(hex('a'), listOf("1"))
        val server = FakeManifests(listOf(manifest(hex('a'), bytes)))
        val transport = FakeTransport()
        transport.handler = { bytes }
        val (store, root) = makeStore(transport, server, scope = this)
        assertEquals(OfflineEnqueueResult.Started, store.enqueue("bukhari", "base", null))
        waitUntil { store.recordFor("bukhari").activeBase != null }
        assertEquals("od1:${hex('a')}", store.recordFor("bukhari").activeBase)

        // Simulate process death: a fresh store over the same root.
        val store2 = OfflineStore(
            root = root,
            transport = FakeTransport(),
            appVersion = "0.1.0",
            manifestProvider = { OfflineManifestsResponse(server.bases) },
            ioScope = CoroutineScope(SupervisorJob() + Dispatchers.Default),
        )
        assertEquals("od1:${hex('a')}", store2.recordFor("bukhari").activeBase)
        assertEquals(1, store2.loadActiveDump("bukhari")?.hadiths?.size)
    }

    // MARK: - Refusals

    @Test
    fun providerRollbackIsBlocked() = runBlocking {
        val v1 = baseBytes(hex('a'), listOf("1"), generatedAt = 1700000100000.0)
        val server = FakeManifests(listOf(manifest(hex('a'), v1, generatedAt = 1700000100000.0)))
        val transport = FakeTransport()
        transport.handler = { v1 }
        val (store, _) = makeStore(transport, server, scope = this)
        assertEquals(OfflineEnqueueResult.Started, store.enqueue("bukhari", "base", null))
        waitUntil { store.recordFor("bukhari").activeBase != null }

        val older = baseBytes(hex('d'), listOf("1"), generatedAt = 1700000000000.0)
        val mOld = manifest(hex('d'), older, generatedAt = 1700000000000.0)
        server.bases = listOf(mOld)
        store.noteManifests(listOf(mOld))
        val result = store.enqueue("bukhari", "base", null)
        assertTrue(result is OfflineEnqueueResult.Blocked)
        assertTrue((result as OfflineEnqueueResult.Blocked).reason.contains("older"))
        assertEquals(result, store.update("bukhari", null))
        assertNull(store.recordFor("bukhari").download)
    }

    @Test
    fun protectedRollbackRetryKeepsTheExactSelectionAndRefreshesItsDeniedGrant() = runBlocking {
        val slug = "protected-fixture"
        val owner = "owner"
        val retained = "od2:${hex('a')}"
        val installed = "od2:${hex('b')}"
        val newer = "od2:${hex('c')}"
        val pack = hex('d')
        val index = hex('e')
        val expiresAt = (System.currentTimeMillis() + 180_000).toDouble()
        val origin = "https://content-dev.hadithly.app"
        val root = Files.createTempDirectory("retained-release").toFile().also(tempDirs::add)
        val cached = File(File(root, slug).apply { mkdir() }, "published-manifest.json")
        val download =
            OfflineDownloadRecord(
                "base",
                retained,
                state = "paused",
                updatedAt = 1.0,
                protectedAccountSubject = owner
            )
        val record = OfflineCollectionRecord(
            activeBase = installed,
            activeBaseGeneratedAt = 2.0,
            previousBase = retained,
            download = download
        )
        File(root, "registry.json").writeText(
            Json.encodeToString(
                OfflineRegistry.serializer(),
                OfflineRegistry(collections = mapOf(slug to record))
            )
        )
        val manifest = OfflineManifest(
            format = OfflineDumps.MANIFEST_FORMAT,
            schemaVersion = 2.0,
            kind = "base",
            collectionSlug = slug,
            contentVersion = retained,
            byteSize = 100.0,
            sha256 = pack,
            minAppVersion = "0.1.0",
            generatedAt = 1.0,
            license = license.copy(terms = license.terms.copy(permitsRedistribution = true)),
            downloadUrl = "$origin/pack-$pack.json", compatiblePacks = emptyList(),
            index = DevelopmentContentIndex(index, 30.0, 1.0, "$origin/index-$index.json"),
            locales = listOf(
                DevelopmentContentLocale("ar", "v1", 1.0)
            ),
            offlineAccessUntil = expiresAt,
            editions = listOf(ContentReleaseEdition("ar", "ar", "v1", pack, 1.0)),
            restrictedToAccount = true, protectedAccountSubject = owner,
            chunks = listOf(
                DevelopmentContentChunk(
                    "1",
                    "40fde642-c9f1-46c4-83e3-4d2469bde3a6",
                    30.0,
                    pack,
                    "$origin/chunk-$pack.json",
                    packRecord = DevelopmentPackRecord(1, 30, pack)
                )
            )
        )
        val checkedAccess = mutableListOf<String>()
        var tokenRequests = 0
        fun reopen(selection: OfflineManifest): OfflineStore {
            cached.writeText(Json.encodeToString(OfflineManifest.serializer(), selection))
            return OfflineStore(
                root = root,
                publishedContentProvider = PublishedContentProvider(
                    catalog = {
                        PublishedContentCatalog(
                            listOf(
                                PublishedContentCollection(
                                    slug,
                                    slug,
                                    retained,
                                    1.0,
                                    100.0,
                                    expiresAt,
                                    emptyList(),
                                    owner
                                )
                            ),
                            null
                        )
                    },
                    manifest = { selection.copy(chunks = emptyList()) },
                    installedAccess = { _, version ->
                        checkedAccess.add(version)
                        flowOf(InstalledContentAccess(index, pack, expiresAt))
                    },
                    accountSubject = { owner },
                    accountToken = {
                        tokenRequests++
                        null
                    }
                ),
                ioScope = this
            )
        }
        val moved = reopen(manifest.copy(contentVersion = newer, generatedAt = 3.0))
        moved.retry(slug)
        waitUntil { moved.recordFor(slug).download?.state == "failed" }
        assertEquals(retained, moved.recordFor(slug).download?.contentVersion)
        assertEquals(installed, moved.recordFor(slug).activeBase)
        assertEquals(0, tokenRequests)

        val denial =
            File(
                File(root, ".content-access/$slug").apply {
                    mkdirs()
                },
                OfflineModels.directoryName(retained)
            )
        denial.writeText("")
        val renewed = reopen(manifest)
        renewed.retry(slug)
        waitUntil { renewed.recordFor(slug).download?.state == "failed" }
        assertEquals(listOf(retained), checkedAccess)
        assertFalse(denial.exists())
        assertEquals(1, tokenRequests)
        assertEquals(installed, renewed.recordFor(slug).activeBase)

        renewed.cancel(slug)
        val settings = reopen(manifest.copy(contentVersion = installed, generatedAt = 2.0))
        settings.refreshContentCatalog()
        val update = OfflineCollectionStatus.Active(
            installed,
            updateAvailable = true,
            stalePack = false
        )
        assertEquals(update, settings.status(slug, null))
        assertTrue(settings.refreshPublishedManifest(slug))
        assertEquals(update.copy(updateAvailable = false), settings.status(slug, null))
        settings.refreshContentCatalog()
        assertEquals(update, settings.status(slug, null))
    }

    @Test
    fun appUpdateRequiredBlocksDownload() = runBlocking {
        val bytes = baseBytes(hex('a'), listOf("1"))
        val server = FakeManifests(
            listOf(manifest(hex('a'), bytes, minAppVersion = "99.0.0")),
        )
        val (store, _) = makeStore(transport = FakeTransport(), server = server, scope = this)
        val result = store.enqueue("bukhari", "base", null)
        assertTrue(result is OfflineEnqueueResult.Blocked)
        assertTrue((result as OfflineEnqueueResult.Blocked).reason.contains("Update Hadithly"))
        val status = store.status("bukhari", null)
        assertTrue(status is OfflineCollectionStatus.AppUpdateRequired)
        assertEquals("99.0.0", (status as OfflineCollectionStatus.AppUpdateRequired).minVersion)
    }

    @Test
    fun deleteRemovesFilesOnly() = runBlocking {
        val bytes = baseBytes(hex('a'), listOf("1"))
        val server = FakeManifests(listOf(manifest(hex('a'), bytes)))
        val transport = FakeTransport()
        transport.handler = { bytes }
        val (store, root) = makeStore(transport, server, scope = this)
        assertEquals(OfflineEnqueueResult.Started, store.enqueue("bukhari", "base", null))
        waitUntil { store.recordFor("bukhari").activeBase != null }

        store.delete("bukhari")
        assertNull(store.recordFor("bukhari").activeBase)
        assertFalse(File(root, "bukhari").exists())
        assertTrue(store.status("bukhari", null) is OfflineCollectionStatus.NotInstalled)
    }

    // MARK: - Pure domain

    @Test
    fun chunkingMirrorsServerPaging() {
        val rows = (1..11).map { "x".repeat(100) }
        val pages = OfflineModels.chunkHadiths(
            rows,
            arabicText = { it },
            englishText = { null },
            narrator = { null },
            narratorAr = { null },
        )
        assertEquals(2, pages.size)
        assertEquals(10, pages[0].size)
        assertEquals(1, pages[1].size)

        val long = listOf("y".repeat(5100), "z".repeat(200))
        assertEquals(
            2,
            OfflineModels.chunkHadiths(
                long,
                arabicText = { it },
                englishText = { null },
                narrator = { null },
                narratorAr = { null },
            ).size,
        )
    }

    @Test
    fun dottedIdOrder() {
        assertTrue(OfflineModels.compareProviderHadithIds("2", "10") < 0)
        assertTrue(OfflineModels.compareProviderHadithIds("4.5", "10") < 0)
        assertTrue(OfflineModels.compareProviderHadithIds("10", "4.5") > 0)
    }

    @Test
    fun corruptRegistryRebuildsFromDisk() = runBlocking {
        val bytes = baseBytes(hex('a'), listOf("1", "2"))
        val server = FakeManifests(listOf(manifest(hex('a'), bytes)))
        val transport = FakeTransport()
        transport.handler = { bytes }
        val (store, root) = makeStore(transport, server, scope = this)
        assertEquals(OfflineEnqueueResult.Started, store.enqueue("bukhari", "base", null))
        waitUntil { store.recordFor("bukhari").activeBase != null }

        File(root, "registry.json").writeText("corrupt")
        val rebuilt = OfflineStore(
            root = root,
            transport = FakeTransport(),
            appVersion = "0.1.0",
            manifestProvider = { OfflineManifestsResponse(server.bases) },
            ioScope = CoroutineScope(SupervisorJob() + Dispatchers.Default),
        )
        assertEquals("od1:${hex('a')}", rebuilt.recordFor("bukhari").activeBase)
    }
}
