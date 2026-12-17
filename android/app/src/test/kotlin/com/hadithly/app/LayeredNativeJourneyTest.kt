package com.hadithly.app

import com.hadithly.app.core.links.CanonicalHadithLink
import com.hadithly.app.core.links.CanonicalHadithUrl
import com.hadithly.app.core.offline.LayeredContentClient
import com.hadithly.app.core.offline.LayeredInstallation
import com.hadithly.app.core.offline.LayeredInstalledAccess
import com.hadithly.app.core.offline.LayeredReaderSession
import com.hadithly.app.core.offline.OfflineCollectionStatus
import com.hadithly.app.core.offline.OfflineStore
import com.hadithly.app.core.offline.isLayeredNetworkUnavailable
import com.hadithly.app.features.reader.ReaderOpenTarget
import com.hadithly.app.features.reader.savedReference
import com.sun.net.httpserver.HttpServer
import java.io.IOException
import java.net.InetSocketAddress
import java.net.URI
import java.nio.file.Files
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import kotlin.system.measureTimeMillis
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Test

class LayeredNativeJourneyTest {
    @Test
    fun onlineAuthorizationDenialIsNotAnOfflineTransportFailure() = runBlocking {
        val status = AtomicInteger(403)
        val releaseStalledResponse = CountDownLatch(1)
        val server = HttpServer.create(InetSocketAddress("127.0.0.1", 0), 0)
        server.createContext("/api/query") { exchange ->
            try {
                exchange.requestBody.close()
                val code = status.get()
                if (code == 200) releaseStalledResponse.await(10, TimeUnit.SECONDS)
                exchange.sendResponseHeaders(code, -1)
            } finally {
                exchange.close()
            }
        }
        server.start()

        val client =
            checkNotNull(LayeredContentClient.local("http://127.0.0.1:${server.address.port}"))
        val digest = "a".repeat(64)
        try {
            assertNull(client.check(digest, null))
            status.set(401)
            val rejectedCredential = runCatching { client.check(digest, null) }.exceptionOrNull()
            assertTrue(rejectedCredential is IOException)
            assertFalse(isLayeredNetworkUnavailable(rejectedCredential))
            status.set(500)
            val onlineFailure = runCatching { client.check(digest, null) }.exceptionOrNull()
            assertTrue(onlineFailure is IOException)
            assertFalse(isLayeredNetworkUnavailable(onlineFailure))
            status.set(200)
            val timeoutFailure = runCatching { client.check(digest, null) }.exceptionOrNull()
            assertTrue(isLayeredNetworkUnavailable(timeoutFailure))
        } finally {
            releaseStalledResponse.countDown()
            server.stop(0)
        }
        val offlineFailure = runCatching { client.check(digest, null) }.exceptionOrNull()
        assertTrue(isLayeredNetworkUnavailable(offlineFailure))
    }

    @Test
    fun findsLayeredCatalogWhenTheLegacyManifestIsUnavailable() = runBlocking {
        val origin = System.getenv("HAD66_NATIVE_TEST_URL")
        assumeTrue("Requires the isolated schema 3 fixture", origin != null)
        val root = Files.createTempDirectory("had66-native-catalog").toFile()
        try {
            val store = OfflineStore(
                root,
                manifestProvider = { throw IOException("Legacy manifest unavailable") },
                layeredLocalApi = origin
            )
            store.refresh("en")
            assertTrue(store.isLayeredCollection("synthetic-corpus"))
        } finally {
            root.deleteRecursively()
        }
    }

    @Test
    fun reopensARealSamtCanonicalPositionWithoutNetwork() = runBlocking {
        assumeTrue(
            "Requires the pinned local Samt Muwatta edition",
            System.getenv("HAD66_REAL_SAMT") == "1"
        )
        val client = checkNotNull(LayeredContentClient.local("http://127.0.0.1:18756"))
        val disconnected = checkNotNull(LayeredContentClient.local("http://127.0.0.1:65534"))
        val root = Files.createTempDirectory("samt-canonical-replay").toFile()
        try {
            val selection = checkNotNull(client.selection("samt-muwatta-malik", "ar"))
            assertEquals(1903, selection.arabic.manifest.passageCount)
            val installation = LayeredInstallation(root, "0.1.0")
            installation.install(
                selection,
                "ar",
                client::artifact,
                client::check,
                client::reviewedAliases
            )
            val initial = LayeredReaderSession(selection, installation, client, "0.1.0")
            val read = initial.page("volume-2", 1).items.single()
            assertNull(read.layeredLegacyAnchor)

            val reopened = LayeredReaderSession(
                selection,
                LayeredInstallation(root, "0.1.0"),
                disconnected,
                "0.1.0",
                source = LayeredReaderSession.Source.OFFLINE_RECEIPT
            )
            val address = mapOf("canonicalId" to read.canonicalId)
            val target = reopened.location(address, volumeHint = read.volumeId)
            assertNotNull(target)
            val volume = checkNotNull(target).volumeId
            assertEquals("volume-2", volume)
            assertEquals(
                read.canonicalId,
                reopened.page(volume, 0, target).items.single().canonicalId
            )
            assertNull(
                reopened.location(
                    address + ("canonicalId" to "unknown-canonical-id"),
                    volumeHint = volume
                )
            )
        } finally {
            root.deleteRecursively()
        }
    }

    @Test
    fun sharedPassageReopensOnlyWithTheInstalledReviewedAlias() = runBlocking {
        val origin = System.getenv("HAD66_NATIVE_TEST_URL")
        assumeTrue("Requires the isolated schema 3 fixture", origin != null)
        val client = checkNotNull(LayeredContentClient.local(checkNotNull(origin)))
        val root = Files.createTempDirectory("had96-share").toFile()
        try {
            val slug = "synthetic-corpus"
            val selection = checkNotNull(client.selection(slug, "ar"))
            LayeredInstallation(root, "0.1.0").install(
                selection,
                "ar",
                client::artifact,
                client::check,
                client::reviewedAliases
            )
            val reopened = LayeredInstallation(root, "0.1.0")
            val local = LayeredReaderSession(
                checkNotNull(reopened.active(slug, "ar")),
                reopened,
                checkNotNull(LayeredContentClient.local("http://127.0.0.1:65534")),
                "0.1.0",
                source = LayeredReaderSession.Source.OFFLINE_RECEIPT
            )
            local.outline()
            val firstOffline = local.page("volume-1", 0)
            val offlineOrdinary = local.page("volume-2", 0).items.single()
            assertNull(CanonicalHadithUrl.share(firstOffline.items.single().savedReference()))
            val saved = offlineOrdinary.savedReference()
            val share = URI(checkNotNull(CanonicalHadithUrl.share(saved)))
            assertEquals("/hadith/sunnah_now/$slug/7", share.path)
            val link = checkNotNull(CanonicalHadithLink.parse(share.scheme, share.host, share.path))
            val exact = checkNotNull(ReaderOpenTarget.link(link).exactPassage)
            val page = local.page("volume-2", 0)
            assertTrue(exact.matchesLanding(page, offlineOrdinary.canonicalId))
            val address = mapOf(
                "kind" to "legacy",
                "provider" to exact.reference.provider,
                "collectionSlug" to exact.reference.collectionSlug,
                "providerHadithId" to exact.reference.providerHadithId
            )
            assertEquals(offlineOrdinary.canonicalId, local.location(address)?.canonicalId)
            assertNull(local.location(address + ("provider" to "sunnah_com")))
        } finally {
            root.deleteRecursively()
        }
    }

    @Test
    fun readsInstallsAndReopensTheIsolatedSyntheticCorpus() = runBlocking {
        val origin = System.getenv("HAD66_NATIVE_TEST_URL")
        assumeTrue("Requires the isolated schema 3 fixture", origin != null)
        val client = checkNotNull(LayeredContentClient.local(checkNotNull(origin)))
        val root = Files.createTempDirectory("had66-native-android").toFile()
        try {
            val first = client.catalog(null)
            assertTrue(first.items.isEmpty())
            val second = client.catalog(checkNotNull(first.next))
            assertEquals(listOf("synthetic-corpus"), second.items.map { it.collectionId })
            val slug = second.items.single().collectionId
            val installation = LayeredInstallation(root, "0.1.0")
            val before = System.nanoTime()
            val english = checkNotNull(client.selection(slug, "en"))
            val session = LayeredReaderSession(english, installation, client, "0.1.0")
            assertEquals(
                listOf("volume-1", "volume-2"),
                session.outline().volumes.map {
                    it.volumeId
                }
            )
            val start = session.page("volume-1", 0)
            val coldMilliseconds = (System.nanoTime() - before) / 1_000_000
            assertEquals("hasan", start.items.single().authenticity.normalizedGrade)
            val secondRow = session.page("volume-1", 1).items.single()
            assertNull(secondRow.authenticity.normalizedGrade)
            assertEquals(start.items.single().referenceDisplay, secondRow.referenceDisplay)
            assertEquals(
                "Synthetic corpus",
                session.page("volume-1", 2).items.single().referenceDisplay
            )
            assertNull(session.translation(start.items.single(), "en"))
            assertTrue(
                checkNotNull(
                    session.translation(session.page("volume-1", 4).items.single(), "en")
                ).translation
                    .startsWith("Synthetic en")
            )
            val address = mapOf(
                "kind" to "legacy",
                "provider" to "sunnah_now",
                "collectionSlug" to slug,
                "providerHadithId" to "7"
            )
            val target = checkNotNull(client.locate(english.arabic.access.manifestSHA256, address))
            assertEquals("volume-2", target.volumeId)
            assertTrue(target.savedHadithId != null)
            assertEquals(
                target.canonicalId,
                session.page("volume-2", 0, target).items.single().canonicalId
            )
            val onlineContents = session.contents("volume-2")
            assertEquals(listOf(3638.0, 0.0, 3638.0), onlineContents.map { it.hadithCount })
            assertEquals(target.canonicalId, onlineContents.last().firstProviderHadithId)
            assertNull(start.items.single().layeredLegacyAnchor)

            assertNull(client.selection(slug, "en", "0".repeat(64)))
            val lowSpace =
                LayeredInstallation(root.resolve("low-space"), "0.1.0", availableBytes = { 1 })
            val lowSpaceError = runCatching {
                lowSpace.install(english, "en", { _, _, _ ->
                    error("Low-space install requested an artifact")
                }, client::check)
            }
            assertTrue(lowSpaceError.exceptionOrNull() is IOException)
            assertNull(lowSpace.active(slug, "en"))

            val downloaded = mutableListOf<String>()
            val installProgress = mutableListOf<OfflineCollectionStatus>()
            var downloadedBytes = 0L
            suspend fun installEnglish() = installation.install(english, "en", {
                    receipt,
                    base,
                    layer
                ->
                client.artifact(receipt, base, layer).also {
                    synchronized(downloaded) {
                        downloaded += layer.manifestSHA256
                        downloadedBytes += it.size
                    }
                }
            }, client::check, client::reviewedAliases, report = { installProgress.add(it) })
            val firstInstallTime = measureTimeMillis { installEnglish() }
            assertEquals(66, downloaded.size)
            val fractions = installProgress
                .filterIsInstance<OfflineCollectionStatus.Downloading>()
                .map { it.progress }
            assertEquals(downloaded.size + 1, fractions.size)
            assertEquals(0.0, fractions.first(), 0.0)
            assertEquals(1.0, fractions.last(), 0.0)
            assertTrue(fractions.zipWithNext().all { (before, after) -> after > before })
            assertEquals(OfflineCollectionStatus.Verifying, installProgress.last())
            val firstInstallBytes = downloadedBytes

            val russian = checkNotNull(client.selection(slug, "ru", english.arabicContentSHA256))
            val cancelled = runCatching {
                installation.install(russian, "ru", { _, _, _ ->
                    throw IOException("Fixture interruption")
                }, client::check)
            }
            assertTrue(cancelled.isFailure)
            assertEquals(
                english.translation?.access,
                installation.active(slug, "en")?.translation?.access
            )
            assertNull(installation.active(slug, "ru")?.translation)

            val corrupt = runCatching {
                installation.install(russian, "ru", { _, _, _ -> byteArrayOf(0) }, client::check)
            }
            assertTrue(corrupt.exceptionOrNull() is IllegalArgumentException)
            assertEquals(
                english.translation?.access,
                installation.active(slug, "en")?.translation?.access
            )

            val firstRussianShard = checkNotNull(russian.translation).manifest.shards.first()
            val retainedPack = root.resolve("objects/${firstRussianShard.pack.sha256}")
            assertFalse(retainedPack.exists())
            val interruptedIndex = runCatching {
                installation.install(russian, "ru", { receipt, base, layer ->
                    if (receipt == firstRussianShard.index) {
                        withTimeout(5_000) {
                            while (!retainedPack.isFile) delay(10)
                        }
                        throw IOException("Fixture interrupted the paired index")
                    }
                    assertEquals(firstRussianShard.pack, receipt)
                    client.artifact(receipt, base, layer)
                }, client::check)
            }
            assertEquals(
                "Fixture interrupted the paired index",
                interruptedIndex.exceptionOrNull()?.message
            )
            firstRussianShard.pack.verify(retainedPack.readBytes())
            assertEquals(
                english.translation?.access,
                installation.active(slug, "en")?.translation?.access
            )
            assertNull(installation.active(slug, "ru")?.translation)

            downloaded.clear()
            downloadedBytes = 0
            val russianInstallTime = measureTimeMillis {
                installation.install(russian, "ru", { receipt, base, layer ->
                    assertFalse(receipt == firstRussianShard.pack)
                    client.artifact(receipt, base, layer).also {
                        synchronized(downloaded) {
                            downloaded += layer.manifestSHA256
                            downloadedBytes += it.size
                        }
                    }
                }, client::check)
            }
            assertEquals(31, downloaded.size)
            assertFalse(downloaded.contains(english.arabic.access.manifestSHA256))
            val reopened = LayeredInstallation(root, "0.1.0")
            val disconnected = checkNotNull(LayeredContentClient.local("http://127.0.0.1:65534"))
            val installed = checkNotNull(reopened.active(slug, "ru"))
            val local = LayeredReaderSession(
                installed,
                reopened,
                disconnected,
                "0.1.0",
                source = LayeredReaderSession.Source.OFFLINE_RECEIPT
            )
            val offlineStarted = System.nanoTime()
            local.outline()
            val firstOffline = local.page("volume-1", 0)
            val offlineMilliseconds = (System.nanoTime() - offlineStarted) / 1_000_000
            assertEquals(start.items.single().canonicalId, firstOffline.items.single().canonicalId)
            val turns = (1..10).map { page ->
                measureTimeMillis { local.page("volume-1", page) }
            }.sorted()
            val contents = local.contents("volume-2")
            val offlineOrdinary = local.page("volume-2", 0).items.single()
            assertEquals(target.savedHadithId, offlineOrdinary._id)
            assertEquals(target.legacyAnchor, offlineOrdinary.layeredLegacyAnchor)
            assertEquals(onlineContents.map { it.hadithCount }, contents.map { it.hadithCount })
            assertEquals(
                listOf("Source book", "Empty chapter", "Chapter with records"),
                contents.map {
                    it.title
                }
            )
            assertEquals(0.0, contents[1].hadithCount, 0.0)
            assertEquals(target.canonicalId, contents.last().firstProviderHadithId)
            val linked = checkNotNull(local.location(address))
            assertEquals(
                target.canonicalId,
                local.page("volume-2", 0, linked).items.single().canonicalId
            )
            val canonical = session.location(mapOf("canonicalId" to target.canonicalId))
            assertEquals(target.savedHadithId, canonical?.savedHadithId)
            val ordinary = session.page("volume-2", 0).items.single()
            assertEquals(target.legacyAnchor, ordinary.layeredLegacyAnchor)
            assertTrue(
                checkNotNull(
                    local.translation(local.page("volume-1", 16).items.single(), "ru")
                ).translation
                    .startsWith("Synthetic ru")
            )
            val retained = root.walkTopDown().filter { it.isFile }.sumOf { it.length() }
            println(
                "HAD66_NATIVE android coldMs=$coldMilliseconds offlineMs=$offlineMilliseconds " +
                    "turnP50Ms=${turns[4]} turnP95Ms=${turns[9]} englishBytes=$firstInstallBytes " +
                    "englishRequests=66 " +
                    "englishInstallMs=$firstInstallTime russianBytes=$downloadedBytes " +
                    "russianRequests=32 " +
                    "russianInstallMs=$russianInstallTime retainedBytes=$retained"
            )
            val originalPack = checkNotNull(english.translation)
            val correctedAccess = originalPack.access.copy(manifestSHA256 = "1".repeat(64))
            val correctedArabic = english.arabic.access.copy(manifestSHA256 = "2".repeat(64))
            val corrected = english.copy(
                arabic = english.arabic.copy(access = correctedArabic),
                translation = originalPack.copy(access = correctedAccess)
            )
            reopened.install(corrected, "en", { _, _, _ ->
                error("The test correction reuses its unchanged artifacts")
            }, { _, _ ->
                LayeredInstalledAccess(correctedArabic, correctedAccess)
            })
            reopened.recordAuthorization(
                slug,
                "ru",
                english.arabic.access.manifestSHA256,
                russian.translation?.access?.manifestSHA256,
                LayeredInstalledAccess(english.arabic.access, null)
            )
            val filtered = reopened.active(slug, "ru")
            assertTrue(filtered != null)
            assertNull(filtered?.translation)
            assertTrue(reopened.rollback(slug, "en", check = client::check))
            val afterRollback = reopened.active(slug, "ru")
            assertTrue(afterRollback != null)
            assertNull(afterRollback?.translation)
            val denied = reopened.reauthorize(slug, "ru") { _, _ -> null }
            assertNull(denied)
            assertNull(reopened.active(slug, "en"))
        } finally {
            root.deleteRecursively()
        }
    }
}
