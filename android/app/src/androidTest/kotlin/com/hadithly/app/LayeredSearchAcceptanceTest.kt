package com.hadithly.app

import android.os.SystemClock
import android.util.Log
import androidx.test.platform.app.InstrumentationRegistry
import com.hadithly.app.core.offline.LayeredContentClient
import com.hadithly.app.core.offline.LayeredInstallation
import com.hadithly.app.core.offline.LayeredInstalledAccess
import com.hadithly.app.core.offline.LayeredReaderSession
import java.io.File
import java.nio.file.Files
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assume.assumeTrue
import org.junit.Test

class LayeredSearchAcceptanceTest {
    @Test fun pinnedBukhariSearchAndIndependentWithdrawal(): Unit = runBlocking {
        assumeTrue(
            "Run against the owner-local pinned Sunnah.now registry on port 18754",
            BuildConfig.CONVEX_URL == "http://127.0.0.1:18754"
        )
        val client = checkNotNull(LayeredContentClient.local(BuildConfig.CONVEX_URL))
        val offline = checkNotNull(LayeredContentClient.local("http://127.0.0.1:65534"))
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val root = Files.createTempDirectory(context.cacheDir.toPath(), "layered-search").toFile()
        try {
            val selection = checkNotNull(client.selection("bukhari", "en"))
            val translation = checkNotNull(selection.translation)
            assertEquals(7277, selection.arabic.manifest.passageCount)
            assertEquals(7276, translation.manifest.passageCount)
            val base = selection.arabic.access
            val installation = LayeredInstallation(root, "0.1.0")
            val remote = LayeredReaderSession(selection, installation, client, "0.1.0")
            val cold = SystemClock.elapsedRealtimeNanos()
            val firstVolume = remote.outline().volumes.first { it.hadithCount > 100 }
            remote.page(firstVolume.volumeId, 0)
            val coldTime = millisSince(cold)
            assertEquals(emptyList<String>(), remote.searchCoverage("en"))

            val arabic = checkNotNull(client.selection("bukhari", "ar"))
            installation.install(
                arabic,
                "ar",
                client::artifact,
                client::check,
                client::reviewedAliases
            )
            assertEquals(listOf("ar"), remote.searchCoverage("en"))
            installation.install(
                selection,
                "en",
                { receipt, baseAccess, layer ->
                    assertNotEquals(base.manifestSHA256, layer.manifestSHA256)
                    client.artifact(receipt, baseAccess, layer)
                },
                client::check,
                client::reviewedAliases
            )
            val reopened = LayeredInstallation(root, "0.1.0")
            val reader =
                LayeredReaderSession(selection, reopened, offline, "0.1.0", installed = true)
            assertEquals(listOf("ar", "en"), reader.searchCoverage("en"))

            val reviewed = mapOf(
                "kind" to "legacy",
                "provider" to "sunnah_now",
                "collectionSlug" to "bukhari",
                "providerHadithId" to "1"
            )
            val linked = checkNotNull(reader.location(reviewed))
            assertEquals("sunnah-now-bukhari-1", linked.canonicalId)
            val savedHadithId = checkNotNull(linked.savedHadithId)
            assertEquals(savedHadithId, reader.page(linked.volumeId, 0, linked).items.single()._id)

            val build = SystemClock.elapsedRealtimeNanos()
            val hits = reader.search("6857", "en")
            val buildTime = millisSince(build)
            val hit = hits.first { it.searchDigest == base.manifestSHA256 }
            val anchor = checkNotNull(reader.searchLocation(hit, "en"))
            val exact = reader.page(anchor.volumeId, 0, anchor).items.single()
            assertEquals(hit.canonicalId, exact.canonicalId)
            assertNotEquals(firstVolume.volumeId, anchor.volumeId)
            assertNull(reader.translation(exact, "en"))
            assertFalse(reader.contents(anchor.volumeId).isEmpty())

            val english = reader.search("intentions", "en")
            val englishHit = english.first { it.searchDigest == translation.access.manifestSHA256 }
            val queries = (0 until 20).map { index ->
                val start = SystemClock.elapsedRealtimeNanos()
                assertFalse(
                    reader.search(
                        if (index % 2 ==
                            0
                        ) {
                            "intentions"
                        } else {
                            "6857"
                        },
                        "en"
                    ).isEmpty()
                )
                millisSince(start)
            }.sorted()
            val pages = (1..100).map { index ->
                val start = SystemClock.elapsedRealtimeNanos()
                reader.page(firstVolume.volumeId, index)
                millisSince(start)
            }.sorted()
            val searchDirectory = File(root, "search-v1/bukhari")
            val bytes = searchDirectory.listFiles().orEmpty().sumOf { it.length() }

            reopened.recordAuthorization(
                "bukhari",
                "en",
                base.manifestSHA256,
                translation.access.manifestSHA256,
                LayeredInstalledAccess(base, null)
            )
            assertNull(reader.searchLocation(englishHit, "en"))
            assertEquals(listOf("ar"), reader.searchCoverage("en"))
            assertFalse(
                File(searchDirectory, "${translation.access.manifestSHA256}.sqlite").exists()
            )
            assertEquals(hit.canonicalId, reader.search("6857", "en").first().canonicalId)

            Log.i(
                "HAD64_REAL",
                "android buildAndFirstQueryMs=$buildTime bytes=$bytes queryP50Ms=${queries[9]} " +
                    "queryP95Ms=${queries[18]} coldReaderMs=$coldTime " +
                    "offline100P50Ms=${pages[49]} offline100P95Ms=${pages[94]}"
            )
        } finally {
            root.deleteRecursively()
        }
    }

    private fun millisSince(start: Long): Double =
        (SystemClock.elapsedRealtimeNanos() - start) / 1_000_000.0
}
