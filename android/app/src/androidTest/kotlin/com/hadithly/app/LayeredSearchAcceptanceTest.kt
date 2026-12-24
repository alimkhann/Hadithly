package com.hadithly.app

import android.database.sqlite.SQLiteDatabase
import android.os.SystemClock
import android.util.Log
import androidx.test.platform.app.InstrumentationRegistry
import com.hadithly.app.core.offline.LayeredContent
import com.hadithly.app.core.offline.LayeredContentClient
import com.hadithly.app.core.offline.LayeredInstallation
import com.hadithly.app.core.offline.LayeredInstalledAccess
import com.hadithly.app.core.offline.LayeredReaderSession
import com.hadithly.app.core.offline.LayeredSearchIndex
import java.io.File
import java.io.IOException
import java.io.RandomAccessFile
import java.nio.file.Files
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Assume.assumeTrue
import org.junit.Test

class LayeredSearchAcceptanceTest {
    @Test fun searchUsesVerifiedPublisherNumbersEvenWhenMatchingBookLocalAliases() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val file = File.createTempFile("portable", ".sqlite", context.cacheDir)
        try {
            SQLiteDatabase.openDatabase(file.path, null, SQLiteDatabase.OPEN_READWRITE).use { db ->
                db.execSQL("CREATE TABLE passages (ordinal INTEGER PRIMARY KEY, canonicalId TEXT)")
                db.execSQL("CREATE TABLE aliases (scheme TEXT, label TEXT, ordinal INTEGER)")
                db.execSQL("CREATE VIRTUAL TABLE lexical USING fts4(tokens, characters)")
                db.execSQL("INSERT INTO passages VALUES (1, 'first'), (2, 'second'), (3, 'third')")
                db.execSQL(
                    "INSERT INTO aliases VALUES ('fawaz-book-10', '108', 1), " +
                        "('fawaz', '713', 1), ('fawaz-arabic', '713', 1), " +
                        "('fawaz', '108', 2), ('fawaz', '109', 2), ('fawaz-book-1', '108', 3)"
                )
                db.execSQL("INSERT INTO lexical(docid, tokens) VALUES (1, 'example')")
                db.version = 3
            }
            LayeredSearchIndex(file).use { index ->
                assertFalse(index.matches("old"))
                val first = listOf("first" to "713")
                assertEquals(first, index.portableMatches("713", "ru", 25))
                assertEquals(first, index.portableMatches("fawaz-book-10:108", "ru", 25))
                assertEquals(first, index.portableMatches("example", "ru", 25))
                assertEquals(first, index.portableMatches("108", "ru", 1))
                assertEquals(
                    first + listOf("second" to "", "third" to ""),
                    index.portableMatches("108", "ru", 25, referencesOnly = true)
                )
            }
        } finally {
            SQLiteDatabase.deleteDatabase(file)
        }
    }

    @Test fun arabicPrintedDigitsKeepLiteralMatchesAndSearchOnlyTheSameIndex() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        for (portable in listOf(false, true)) {
            val file = File.createTempFile("digits", ".sqlite", context.cacheDir)
            try {
                SQLiteDatabase.openDatabase(
                    file.path,
                    null,
                    SQLiteDatabase.OPEN_READWRITE
                ).use { db ->
                    if (portable) {
                        db.execSQL(
                            "CREATE TABLE passages (ordinal INTEGER PRIMARY KEY, canonicalId TEXT)"
                        )
                        db.execSQL(
                            "CREATE TABLE aliases (scheme TEXT, label TEXT, ordinal INTEGER)"
                        )
                        db.execSQL(
                            "INSERT INTO passages VALUES (1,'literal'), (2,'ascii'), (3,'first'), (4,'second'), (5,'decoy')"
                        )
                    } else {
                        db.execSQL(
                            "CREATE TABLE passages (ordinal INTEGER PRIMARY KEY, id TEXT, " +
                                "shard INTEGER, row INTEGER, " +
                                "reference TEXT, preview TEXT)"
                        )
                        db.execSQL(
                            "CREATE TABLE aliases (printed INTEGER, label TEXT, ordinal INTEGER)"
                        )
                        db.execSQL(
                            "INSERT INTO passages VALUES (1,'literal',0,0,'',''), " +
                                "(2,'ascii',0,1,'',''), " +
                                "(3,'first',0,2,'',''), (4,'second',0,3,'',''), (5,'decoy',0,4,'','')"
                        )
                    }
                    val first = if (portable) "'first-scheme'" else "1"
                    val second = if (portable) "'second-scheme'" else "1"
                    db.execSQL(
                        "INSERT INTO aliases VALUES ($first,'٠٠٥.١a',1), ($first,'005.1a',2), " +
                            "($first,'037',3), ($second,'037',4), ($first,'other 005',5), ($first,'037-4',5)"
                    )
                    if (portable) {
                        db.execSQL(
                            "CREATE VIRTUAL TABLE lexical USING fts4(tokens, characters, tokenize=unicode61)"
                        )
                        db.execSQL("INSERT INTO lexical(docid, tokens) VALUES (5, '٠٣٨')")
                    } else {
                        db.execSQL(
                            "INSERT INTO aliases SELECT 0, label, ordinal FROM aliases WHERE printed = 1"
                        )
                    }
                }
                LayeredSearchIndex(file).use { index ->
                    fun ids(text: String): List<String> = if (portable) {
                        index.portableMatches(text, "ar", 2, referencesOnly = true).map { it.first }
                    } else {
                        index.exact(text, 2, referencesOnly = true).map { it.id }
                    }
                    assertEquals(listOf("literal"), ids("٠٠٥.١a"))
                    assertEquals(listOf("ascii"), ids("۰۰۵.۱a"))
                    assertEquals(listOf("ascii"), ids("005.1a"))
                    assertEquals(listOf("first", "second"), ids("٠٣٧"))
                    for (miss in listOf(
                        "٥.١a",
                        "۰۰۵.۱A",
                        "other ٠٠٥",
                        "٠٣٧-٤",
                        "first-scheme:٠٣٧"
                    )) {
                        assertEquals(miss, emptyList<String>(), ids(miss))
                    }
                    fun ordinary(
                        text: String,
                        locale: String = "ar",
                        fold: Boolean = true
                    ): List<String> = if (portable) {
                        index.portableMatches(
                            text,
                            locale,
                            8,
                            foldPrintedDigits = fold
                        ).map { it.first }
                    } else {
                        index.exact(text, 8, foldPrintedDigits = fold).map { it.id }
                    }

                    assertEquals(listOf("literal"), ordinary("٠٠٥.١a"))
                    assertEquals(listOf("ascii"), ordinary("۰۰۵.۱a"))
                    assertEquals(listOf("first", "second"), ordinary("٠٣٧"))
                    assertTrue(ordinary("۵.۱a").isEmpty())
                    assertTrue(ordinary("۰۰۵.۱A").isEmpty())
                    assertTrue(ordinary("first-scheme:٠٣٧").isEmpty())
                    assertTrue(ordinary("۰۰۵.۱a", fold = false).isEmpty())
                    if (portable) {
                        assertTrue(ordinary("۰۰۵.۱a", locale = "en").isEmpty())
                        assertEquals(listOf("decoy"), ordinary("٠٣٨"))
                        assertEquals(
                            listOf("first"),
                            index.portableMatches("first-scheme:037", "ar", 2).map { it.first }
                        )
                        assertTrue(
                            index.portableMatches(
                                "۰۰۵.۱a",
                                "en",
                                2,
                                referencesOnly = true
                            ).isEmpty()
                        )
                    }
                }
            } finally {
                SQLiteDatabase.deleteDatabase(file)
            }
        }
    }

    @Test fun pinnedSamtColdIndexLeavesReaderAndAccessResponsive(): Unit = runBlocking {
        assumeTrue(BuildConfig.CONVEX_URL == "http://127.0.0.1:18762")
        val slug = "samt-ibnabishaybah"
        val client = checkNotNull(LayeredContentClient.local(BuildConfig.CONVEX_URL))
        val offline = checkNotNull(LayeredContentClient.local("http://127.0.0.1:65534"))
        val selection = checkNotNull(client.selection(slug, "ar"))
        val access = selection.arabic.access
        assertEquals(40757, selection.arabic.manifest.passageCount)
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val root = Files.createTempDirectory(
            context.cacheDir.toPath(),
            "samt-search-contention"
        ).toFile()
        try {
            val installation = LayeredInstallation(root, "0.1.0")
            installation.install(
                selection,
                "ar",
                client::artifact,
                client::check,
                client::reviewedAliases
            )
            val reopened = LayeredInstallation(root, "0.1.0")
            val reader = LayeredReaderSession(
                selection,
                reopened,
                offline,
                "0.1.0",
                source = LayeredReaderSession.Source.OFFLINE_RECEIPT
            )
            val volume = "volume-2"
            val nextVolume = selection.arabic.manifest.shards.first {
                it.volumeId != volume
            }.volumeId
            val opening = reader.page(volume, 0)
            assertEquals("692e6bad-32ee-5b9a-b632-f30a2359e175", opening.items.single().canonicalId)
            fun building() = installedSearchIsBuilding(root, slug)
            val began = SystemClock.elapsedRealtimeNanos()
            val search = async { runCatching { reader.search("الله", "ar") } }
            withTimeout(15_000) { while (!building()) delay(5) }

            val pageStart = SystemClock.elapsedRealtimeNanos()
            assertEquals(2, reader.page(volume, 1).pageNumber)
            val pageTime = millisSince(pageStart)
            val stillBuildingAfterPage = building()
            val coldVolumeStart = SystemClock.elapsedRealtimeNanos()
            assertEquals(1, reader.page(nextVolume, 0).pageNumber)
            val coldVolumeTime = millisSince(coldVolumeStart)
            val stillBuildingAfterColdVolume = building()
            val refreshStart = SystemClock.elapsedRealtimeNanos()
            val refreshed = reopened.recordAuthorization(
                slug,
                "ar",
                access.manifestSHA256,
                null,
                LayeredInstalledAccess(access)
            )
            val refreshTime = millisSince(refreshStart)
            val stillBuildingAfterRefresh = building()
            assertEquals(access.manifestSHA256, refreshed?.arabic?.access?.manifestSHA256)
            val withdraw = SystemClock.elapsedRealtimeNanos()
            val revoked = reopened.recordAuthorization(
                slug,
                "ar",
                access.manifestSHA256,
                null,
                null
            )
            val withdrawalTime = millisSince(withdraw)
            assertNull(revoked)
            assertTrue(reopened.isDenied(access.manifestSHA256))
            assertTrue(runCatching { reader.page(volume, 2) }.isFailure)
            val result = search.await()
            Log.i(
                "HAD73_SEARCH",
                "android pageMs=$pageTime coldVolumeMs=$coldVolumeTime refreshMs=$refreshTime " +
                    "withdrawMs=$withdrawalTime totalSearchMs=${millisSince(began)} " +
                    "buildingAfterPage=$stillBuildingAfterPage " +
                    "buildingAfterRefresh=$stillBuildingAfterRefresh"
            )
            assertTrue("Cold indexing blocked a cached Reader page", stillBuildingAfterPage)
            assertTrue("Cold indexing blocked an uncached volume", stillBuildingAfterColdVolume)
            assertTrue("Cold indexing held the authorization refresh", stillBuildingAfterRefresh)
            assertTrue("Withdrawn search returned results", result.isFailure)
            assertFalse(building())
            assertFalse(File(root, "search-v1/$slug/${access.manifestSHA256}.sqlite").exists())
        } finally {
            root.deleteRecursively()
        }
    }

    @Test fun measureRepresentativeArabicReaderEditions(): Unit = runBlocking {
        assumeTrue(BuildConfig.CONVEX_URL == "http://127.0.0.1:18762")
        val client = checkNotNull(LayeredContentClient.local(BuildConfig.CONVEX_URL))
        val offline = checkNotNull(LayeredContentClient.local("http://127.0.0.1:65534"))
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        data class Edition(
            val slug: String,
            val count: Int,
            val first: String,
            val installedBytes: Long
        )
        val editions = listOf(
            Edition(
                "fawaz-ara-nawawi",
                42,
                "fawaz-f2011baad31204d71bdd30dab48cbb6fb2819634f8721e9d40bb6aa1452ada1d",
                63_223
            ),
            Edition("bukhari", 7_277, "sunnah-now-bukhari-1", 11_708_393),
            Edition("hadeethenc-pilot", 3_581, "7fffad46-0f3b-4b48-a5df-a2dfe734cf9b", 21_940_112),
            Edition(
                "samt-ibnabishaybah",
                40_757,
                "692e6bad-32ee-5b9a-b632-f30a2359e175",
                27_516_053
            )
        )
        for ((slug, count, exact, storageBudget) in editions) {
            val selection = checkNotNull(client.selection(slug, "ar"))
            val manifest = selection.arabic.manifest
            assertEquals(count, manifest.passageCount)
            val root = Files.createTempDirectory(context.cacheDir.toPath(), "reader-multi").toFile()
            try {
                val installation = LayeredInstallation(root, "0.1.0")
                val firstVolume = manifest.shards.first().volumeId
                val coldSamples = mutableListOf<Double>()
                val warmSamples = mutableListOf<Double>()
                repeat(5) {
                    val reader = LayeredReaderSession(selection, installation, client, "0.1.0")
                    val start = SystemClock.elapsedRealtimeNanos()
                    val outline = reader.outline().volumes
                    val page = reader.page(firstVolume, 0)
                    coldSamples += millisSince(start)
                    assertEquals(
                        listOf(firstVolume),
                        outline.filter { it.title.isNotEmpty() }.map { it.volumeId }
                    )
                    assertEquals(exact, page.items.single().canonicalId)
                    val warmStart = SystemClock.elapsedRealtimeNanos()
                    val same = reader.page(firstVolume, 0)
                    warmSamples += millisSince(warmStart)
                    assertEquals(exact, same.items.single().canonicalId)
                }
                val before = android.os.Debug.getPss()
                val installStart = SystemClock.elapsedRealtimeNanos()
                installation.install(
                    selection,
                    "ar",
                    client::artifact,
                    client::check,
                    client::reviewedAliases
                )
                val installMs = millisSince(installStart)
                val installedBytes = File(root, "objects").listFiles().orEmpty()
                    .sumOf { it.length() }
                assertTrue("$slug stored $installedBytes B", installedBytes in 1..storageBudget)
                val local = LayeredReaderSession(
                    selection,
                    LayeredInstallation(root, "0.1.0"),
                    offline,
                    "0.1.0",
                    source = LayeredReaderSession.Source.OFFLINE_RECEIPT
                )
                val offlineStart = SystemClock.elapsedRealtimeNanos()
                val outline = local.outline().volumes
                val first = local.page(firstVolume, 0)
                val offlineOpenMs = millisSince(offlineStart)
                assertEquals(exact, first.items.single().canonicalId)
                val turnVolume = outline.maxBy { it.hadithCount }
                val turns = (0 until minOf(100, turnVolume.hadithCount.toInt())).map { index ->
                    val start = SystemClock.elapsedRealtimeNanos()
                    val page = local.page(turnVolume.volumeId, index)
                    val time = millisSince(start)
                    assertEquals(index + 1, page.pageNumber)
                    time
                }.sorted()
                val searchStart = SystemClock.elapsedRealtimeNanos()
                val hits = local.search("الله", "ar")
                val buildMs = millisSince(searchStart)
                assertTrue(hits.isNotEmpty())
                val searchBytes = File(root, "search-v1/$slug").listFiles().orEmpty()
                    .sumOf { it.length() }
                assertTrue("$slug indexed $searchBytes B", searchBytes in 1..(32L * 1024 * 1024))
                val warm = (1..20).map {
                    val start = SystemClock.elapsedRealtimeNanos()
                    assertTrue(local.search("الله", "ar").isNotEmpty())
                    millisSince(start)
                }.sorted()
                val offlineP95 = turns[(turns.size * 95 + 99) / 100 - 1]
                Log.i(
                    "HAD73_CORPORA",
                    "edition=$slug count=$count first=$exact cold=$coldSamples warm=$warmSamples " +
                        "installMs=$installMs installBytes=$installedBytes " +
                        "offlineOpenMs=$offlineOpenMs turns=${turns.size} " +
                        "offlineP50=${turns[turns.size / 2]} offlineP95=$offlineP95 " +
                        "indexMs=$buildMs indexBytes=$searchBytes searchWarmP95=${warm[18]} " +
                        "androidPssBeforeKiB=$before androidPssAfterKiB=${android.os.Debug.getPss()}"
                )
            } finally {
                root.deleteRecursively()
            }
        }
    }

    @Test fun pinnedBukhariHostedSearchBeforeInstall(): Unit = runBlocking {
        assumeTrue(
            "Requires the isolated pinned Bukhari search registry",
            BuildConfig.CONVEX_URL == "http://127.0.0.1:18768"
        )
        val client = checkNotNull(LayeredContentClient.local(BuildConfig.CONVEX_URL))
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val root = Files.createTempDirectory(context.cacheDir.toPath(), "hosted-search").toFile()
        try {
            val edition = checkNotNull(client.selection("bukhari", "en"))
            val installation = LayeredInstallation(root, "0.1.0")
            val offline = checkNotNull(LayeredContentClient.local("http://127.0.0.1:65534"))
            val unavailable = LayeredReaderSession(edition, installation, offline, "0.1.0")
                .combinedSearchCoverage("en")
            assertTrue(unavailable.onlineUnavailable)
            assertFalse(unavailable.hasNoIndexes)
            val reader = LayeredReaderSession(edition, installation, client, "0.1.0")
            val coverage = reader.combinedSearchCoverage("en")
            assertFalse(coverage.onlineUnavailable)
            assertEquals(emptyList<String>(), coverage.downloaded)
            assertEquals(listOf("ar", "en"), coverage.online)
            val hit = reader.search("intentions", "en").first {
                it.canonicalId ==
                    "sunnah-now-bukhari-1"
            }
            assertEquals(edition.translation?.access?.manifestSHA256, hit.searchDigest)
            assertEquals("1", hit.referenceDisplay)
            val descriptor = client.searchIndexes(edition.arabic.access, null, "en").first {
                it.locale ==
                    "en"
            }
            val cache = File(root, "search-v1/_hosted/${descriptor.index.indexSHA256}.sqlite")
            val corrupt = cache.readBytes()
            corrupt[0] = (corrupt[0].toInt() xor 1).toByte()
            cache.writeBytes(corrupt)
            assertTrue(reader.search("intentions", "en").any { it.canonicalId == hit.canonicalId })
            assertEquals(descriptor.index.indexSHA256, LayeredContent.digest(cache.readBytes()))
            val location = checkNotNull(reader.searchLocation(hit, "en"))
            val passage = reader.page(location.volumeId, 0, location).items.single()
            assertEquals(hit.canonicalId, passage.canonicalId)
            assertTrue(
                checkNotNull(
                    reader.translation(passage, "en")
                ).translation.contains("intentions", ignoreCase = true)
            )
            assertNull(installation.active("bukhari", "en"))
        } finally {
            root.deleteRecursively()
        }
    }

    @Test fun pinnedBukhariReaderOpenAndDeferredContents(): Unit = runBlocking {
        assumeTrue(
            "Requires the owner-local pinned Sunnah.now registry",
            BuildConfig.CONVEX_URL == "http://127.0.0.1:18754"
        )
        val client = checkNotNull(LayeredContentClient.local(BuildConfig.CONVEX_URL))
        val selection = checkNotNull(client.selection("bukhari", "ar"))
        assertEquals(7277, selection.arabic.manifest.passageCount)
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val root = Files.createTempDirectory(
            context.cacheDir.toPath(),
            "layered-reader-open"
        ).toFile()
        try {
            val installation = LayeredInstallation(root, "0.1.0")
            repeat(5) { trial ->
                val reader = LayeredReaderSession(selection, installation, client, "0.1.0")
                val start = SystemClock.elapsedRealtimeNanos()
                val volumes = reader.outline().volumes
                val first = reader.page("volume-1", 0)
                val cold = millisSince(start)
                assertEquals("sunnah-now-bukhari-1", first.items.single().canonicalId)
                assertEquals(97, volumes.size)
                val titled = volumes.filter { it.title.isNotEmpty() }.map { it.volumeId }
                assertEquals(listOf("volume-1"), titled)

                val warmStart = SystemClock.elapsedRealtimeNanos()
                reader.outline()
                reader.page("volume-1", 0)
                val warm = millisSince(warmStart)

                val contentsStart = SystemClock.elapsedRealtimeNanos()
                val chapters = reader.contents("volume-2")
                val heading = chapters.first { it.firstProviderHadithId == "sunnah-now-bukhari-8" }
                val address = mapOf("canonicalId" to heading.firstProviderHadithId)
                val target = checkNotNull(reader.location(address))
                val jumped = reader.page("volume-2", 0, target)
                assertEquals("sunnah-now-bukhari-8", jumped.items.single().canonicalId)
                Log.i(
                    "HAD73_OUTLINE",
                    "android trial=${trial + 1} coldMs=$cold warmMs=$warm " +
                        "contentsJumpMs=${millisSince(contentsStart)}"
                )
            }

            // Only the opening volume's artifacts are available to this session.
            val objects = File(root, "objects").apply { mkdirs() }
            val base = selection.arabic
            val outline = checkNotNull(base.manifest.outline).first()
            val shard = base.manifest.shards.first()
            for (receipt in listOf(outline.`object`, shard.index, shard.pack)) {
                val bytes = client.artifact(receipt, base.access, base.access)
                File(objects, receipt.sha256).writeBytes(bytes)
            }
            val unavailable = checkNotNull(LayeredContentClient.local("http://127.0.0.1:65534"))
            val offline = LayeredReaderSession(
                selection,
                installation,
                unavailable,
                "0.1.0",
                source = LayeredReaderSession.Source.OFFLINE_RECEIPT
            )
            assertEquals(97, offline.outline().volumes.size)
            val first = offline.page("volume-1", 0).items.single()
            assertEquals("sunnah-now-bukhari-1", first.canonicalId)
        } finally {
            root.deleteRecursively()
        }
    }

    @Test fun nawawiTopicTracksInstalledAccess(): Unit = runBlocking {
        assumeTrue(InstrumentationRegistry.getArguments().getString("had72Topics") == "1")
        assumeTrue(BuildConfig.CONVEX_URL == "http://127.0.0.1:18770")
        val client = checkNotNull(LayeredContentClient.local(BuildConfig.CONVEX_URL))
        val offline = checkNotNull(LayeredContentClient.local("http://127.0.0.1:65534"))
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val root = Files.createTempDirectory(context.cacheDir.toPath(), "topics").toFile()
        try {
            val edition = checkNotNull(client.selection("fawaz-ara-nawawi", "ar"))
            val store = LayeredInstallation(root, "0.1.0")
            val hosted = LayeredReaderSession(edition, store, client, "0.1.0")
            assertTrue(hosted.search("Anger", "ar", referencesOnly = true).isEmpty())
            val remote = hosted.search("Anger", "ar").single()
            assertEquals("AI topics · Anger", remote.topicCaptions["en"])
            store.install(edition, "ar", client::artifact, client::check, client::reviewedAliases)
            val reopened = LayeredInstallation(root, "0.1.0")
            val reader = LayeredReaderSession(
                edition,
                reopened,
                offline,
                "0.1.0",
                source = LayeredReaderSession.Source.OFFLINE_RECEIPT
            )
            assertTrue(reader.search("Anger", "ar", referencesOnly = true).isEmpty())
            val hit = reader.search("Anger", "ar", networkAvailable = false).single()
            assertEquals(remote.canonicalId, hit.canonicalId)
            assertEquals(remote.topicCaptions, hit.topicCaptions)
            assertEquals(hit.canonicalId, reader.searchLocation(hit, "ar")?.canonicalId)
            reopened.markDenied(edition.arabic.access.manifestSHA256)
            assertNull(reader.searchLocation(hit, "ar"))
        } finally {
            root.deleteRecursively()
        }
    }

    @Test fun nawawiMeaningRequiresLiveAccessOnOpen(): Unit = runBlocking {
        assumeTrue(BuildConfig.CONVEX_URL == "http://127.0.0.1:18770")
        val client = checkNotNull(LayeredContentClient.local(BuildConfig.CONVEX_URL))
        val offline = checkNotNull(LayeredContentClient.local("http://127.0.0.1:65534"))
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val root = Files.createTempDirectory(context.cacheDir.toPath(), "meaning").toFile()
        try {
            val edition = checkNotNull(client.selection("fawaz-ara-nawawi", "ar"))
            val store = LayeredInstallation(root, "0.1.0")
            val reader = LayeredReaderSession(edition, store, client, "0.1.0")
            val exact = reader.search("16", "ar", referencesOnly = true)
            val query = "what advice about anger did the Prophet keep giving?"
            val hit = checkNotNull(reader.meaning(query, "en"))
            reader.search("absent phrase", "ar")
            val tracked = reader.visibleSearchDigests("ar")
            assertEquals(setOf(edition.arabic.access.manifestSHA256), tracked)
            assertEquals(exact.single().canonicalId, hit.canonicalId)
            assertEquals(hit.canonicalId, reader.searchLocation(hit, "ar")?.canonicalId)
            val disconnected = LayeredReaderSession(edition, store, offline, "0.1.0")
            assertNull(disconnected.searchLocation(hit, "ar"))
            store.markDenied(edition.arabic.access.manifestSHA256)
            assertNull(reader.searchLocation(hit, "ar"))
        } finally {
            root.deleteRecursively()
        }
    }

    @Test fun pinnedBukhariSearchAndIndependentWithdrawal(): Unit = runBlocking {
        assumeTrue(
            "Run against the owner-local pinned Sunnah.now registry",
            BuildConfig.CONVEX_URL in setOf("http://127.0.0.1:18754", "http://127.0.0.1:18756")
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
            val reader = LayeredReaderSession(
                selection,
                reopened,
                offline,
                "0.1.0",
                source = LayeredReaderSession.Source.OFFLINE_RECEIPT
            )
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
            val englishAnchor = checkNotNull(reader.searchLocation(englishHit, "en"))
            val englishPassage = reader.page(
                englishAnchor.volumeId,
                0,
                englishAnchor
            ).items.single()
            assertEquals(englishHit.canonicalId, englishPassage.canonicalId)
            val englishText = checkNotNull(reader.translation(englishPassage, "en"))
            assertTrue(englishText.translation.contains("intentions", ignoreCase = true))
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
            val arabicIndex = File(searchDirectory, "${base.manifestSHA256}.sqlite")
            SQLiteDatabase.openDatabase(arabicIndex.path, null, SQLiteDatabase.OPEN_READWRITE)
                .use {
                    it.execSQL("DROP TABLE aliases")
                    it.execSQL(
                        "CREATE TABLE aliases (label TEXT, ordinal INTEGER, " +
                            "PRIMARY KEY(label, ordinal)) WITHOUT ROWID"
                    )
                    it.version = 1
                }
            val printed = reader.search("6857", "ar", referencesOnly = true)
            assertEquals(hit.canonicalId, printed.single().canonicalId)
            SQLiteDatabase.openDatabase(arabicIndex.path, null, SQLiteDatabase.OPEN_READONLY)
                .use { assertEquals(4, it.version) }
            val translationIndex =
                File(searchDirectory, "${translation.access.manifestSHA256}.sqlite")
            translationIndex.writeText("Corrupt derived search database")
            val recovered = reader.search("intentions", "en")
            assertEquals(
                englishHit.canonicalId,
                recovered.first {
                    it.searchDigest == translation.access.manifestSHA256
                }.canonicalId
            )
            val renderedDigest = "f".repeat(64)
            val rendered = selection.copy(
                translation = translation.copy(
                    access = translation.access.copy(
                        manifestSHA256 = renderedDigest
                    )
                )
            )
            val renderedReader = LayeredReaderSession(rendered, reopened, client, "0.1.0")
            val denials = mutableListOf<LayeredReaderSession.Denial>()
            try {
                renderedReader.refreshAccess("en", check = { digest, pack ->
                    assertEquals(base.manifestSHA256, digest)
                    if (pack == renderedDigest) {
                        LayeredInstalledAccess(base, null)
                    } else {
                        assertEquals(translation.access.manifestSHA256, pack)
                        assertTrue(reopened.isDenied(renderedDigest))
                        throw CancellationException("Cancel the secondary authorization check")
                    }
                }) { denials.add(it) }
                fail("Expected the secondary check to be canceled")
            } catch (_: CancellationException) {
                assertEquals(listOf(LayeredReaderSession.Denial.TRANSLATION), denials)
            }
            assertEquals(listOf("ar", "en"), renderedReader.searchCoverage("en"))

            assertTrue(translationIndex.delete())
            val unusedIndex = File(root, "search-v1/unused/unused.sqlite")
            assertTrue(requireNotNull(unusedIndex.parentFile).mkdirs())
            RandomAccessFile(unusedIndex, "rw").use { it.setLength(94L * 1024 * 1024) }
            assertTrue(arabicIndex.setLastModified(1_000))
            assertTrue(unusedIndex.setLastModified(2_000))
            val rebuilding = async { reader.search("intentions", "en") }
            withTimeout(10_000) {
                while (!installedSearchIsBuilding(root, "bukhari")) delay(5)
            }
            assertTrue(arabicIndex.isFile)
            assertFalse(unusedIndex.exists())
            val installedReceipt = File(root, "bukhari.json")
            val originalReceipt = installedReceipt.readBytes()
            assertTrue(root.setWritable(false, true))
            try {
                try {
                    reopened.recordAuthorization(
                        "bukhari",
                        "en",
                        base.manifestSHA256,
                        translation.access.manifestSHA256,
                        LayeredInstalledAccess(base, null)
                    )
                    throw AssertionError("Expected the receipt replacement to fail")
                } catch (_: IOException) {
                    assertTrue(installedReceipt.readBytes().contentEquals(originalReceipt))
                }
                assertNull(reader.searchLocation(englishHit, "en"))
                assertEquals(listOf("ar"), reader.searchCoverage("en"))
            } finally {
                assertTrue(root.setWritable(true, true))
            }
            val retainedHits = rebuilding.await()
            assertTrue(retainedHits.all { it.searchDigest == base.manifestSHA256 })
            assertFalse(translationIndex.exists())
            assertFalse(installedSearchIsBuilding(root, "bukhari"))

            reopened.recordAuthorization(
                "bukhari",
                "en",
                base.manifestSHA256,
                translation.access.manifestSHA256,
                LayeredInstalledAccess(base, null)
            )
            assertNull(reader.searchLocation(englishHit, "en"))
            assertEquals(listOf("ar"), reader.searchCoverage("en"))
            assertFalse(translationIndex.exists())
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

    private fun installedSearchIsBuilding(root: File, collection: String): Boolean {
        val searchRoot = File(root, "search-v1")
        return File(searchRoot, "$collection/building").isFile ||
            searchRoot.listFiles().orEmpty().any {
                it.name.startsWith("installed-") && it.extension == "partial"
            }
    }

    private fun millisSince(start: Long): Double =
        (SystemClock.elapsedRealtimeNanos() - start) / 1_000_000.0
}
