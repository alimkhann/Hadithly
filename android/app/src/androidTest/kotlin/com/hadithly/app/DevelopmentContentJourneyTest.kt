package com.hadithly.app

import android.os.SystemClock
import android.util.Log
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasAnyDescendant
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDisplayed
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performImeAction
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToKey
import androidx.compose.ui.test.performScrollToNode
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeLeft
import androidx.compose.ui.test.swipeUp
import androidx.lifecycle.viewModelScope
import androidx.test.platform.app.InstrumentationRegistry
import com.clerk.api.Clerk
import com.hadithly.app.core.data.ReaderTargetSource
import com.hadithly.app.core.offline.DevelopmentContent
import com.hadithly.app.core.offline.LayeredContent
import com.hadithly.app.core.offline.LayeredContentClient
import com.hadithly.app.core.offline.LayeredInstallation
import com.hadithly.app.core.offline.LayeredReaderSession
import com.hadithly.app.core.offline.LayeredReadingTranslation
import com.hadithly.app.core.offline.OfflineCollectionStatus
import com.hadithly.app.core.offline.OfflineDownloadState
import com.hadithly.app.core.offline.OfflineEnqueueResult
import com.hadithly.app.core.offline.OfflineManifest
import com.hadithly.app.core.offline.OfflineManifestsResponse
import com.hadithly.app.core.offline.OfflineModels
import com.hadithly.app.core.offline.OfflineStore
import com.hadithly.app.core.offline.PublishedContentCatalog
import com.hadithly.app.core.offline.PublishedContentCollection
import com.hadithly.app.core.offline.PublishedContentProvider
import com.hadithly.app.core.preferences.ReaderPageTransition
import com.hadithly.app.core.preferences.ReaderPageTurn
import com.hadithly.app.core.preferences.ReadingDirection
import com.hadithly.app.core.session.currentLibrarySession
import com.hadithly.app.features.reader.ReaderViewModel
import java.io.File
import java.io.RandomAccessFile
import java.net.URL
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Assume.assumeTrue
import org.junit.Rule
import org.junit.Test

@OptIn(ExperimentalTestApi::class)
class DevelopmentContentJourneyTest {
    @get:Rule val compose = createAndroidComposeRule<MainActivity>()

    private val h1751 = "7fffad46-0f3b-4b48-a5df-a2dfe734cf9b"
    private val h4303 = "98b6b607-66fb-4548-b2d5-905fa0d4e6dc"
    private val h3061 = "b31425e3-e5df-5e55-8bbd-8d54db8cd597"
    private val h2936 = "426c998a-702f-5c5b-9c1f-5c512f6d80d2"
    private val firstFawazNawawi =
        "fawaz-f2011baad31204d71bdd30dab48cbb6fb2819634f8721e9d40bb6aa1452ada1d"

    /** Opt-in only on a disposable, unsigned-in emulator using the authorized
     * private corpus profile. No synthetic fixture, remote provider, or AI request.
     * Keep verified downloads in that disposable emulator for operator inspection. */
    @Test fun ownerPrivateMuslimDownloadsExactFawazRussianAndSamtArabic() {
        assumeTrue(
            InstrumentationRegistry.getArguments().getString("ownerPrivateOfflineMuslim") == "1"
        )
        check(BuildConfig.DEBUG && !BuildConfig.AUTOMATION)
        check(BuildConfig.LOCAL_QA_KEY.matches(Regex("[0-9a-f]{64}")))
        val client = checkNotNull(LayeredContentClient.local(BuildConfig.CONVEX_URL))
        val app = compose.activity.application as HadithlyApplication
        compose.waitUntil(30_000) { Clerk.isInitialized.value }
        check(currentLibrarySession() == null && Clerk.session == null && Clerk.user == null) {
            "Use a disposable confirmed guest emulator"
        }
        val fawaz = "fawaz-ara-muslim"
        val samt = "samt-muslim"
        // Verify exact metadata and locate a real translated canonical row via
        // index receipts only, before installing. Never log passage text.
        val selected = runBlocking {
            val arabicRussian = checkNotNull(client.selection(fawaz, "ru"))
            val russian = checkNotNull(arabicRussian.translation)
            assertEquals(7344, arabicRussian.arabic.manifest.passageCount)
            assertEquals(2668, russian.manifest.passageCount)
            assertEquals("ru", russian.manifest.locale)
            val arabicOnly = checkNotNull(client.selection(samt, "ru"))
            assertEquals(7733, arabicOnly.arabic.manifest.passageCount)
            assertTrue(arabicOnly.translation == null)
            val packedShard = russian.manifest.shards.first()
            val sourceShard = arabicRussian.arabic.manifest.shards.single {
                it.index.sha256 == packedShard.arabicIndexSHA256
            }
            val selectedRow = LayeredContent.index(
                client.artifact(packedShard.index, arabicRussian.arabic.access, russian.access),
                packedShard
            ).first()
            val sourceRow = LayeredContent.index(
                client.artifact(
                    sourceShard.index,
                    arabicRussian.arabic.access,
                    arabicRussian.arabic.access
                ),
                sourceShard
            ).indexOfFirst { it.canonicalId == selectedRow.canonicalId }
            check(sourceRow >= 0)
            val earlier = arabicRussian.arabic.manifest.shards
                .takeWhile {
                    it != sourceShard
                }.filter { it.volumeId == sourceShard.volumeId }.sumOf { it.count }
            Triple(
                arabicRussian,
                arabicOnly,
                Triple(sourceShard.volumeId, earlier + sourceRow, selectedRow.canonicalId)
            )
        }
        val oldPrefs = app.preferences.preferences.value
        val oldOnboarded = app.settings.onboardingCompleted.value
        try {
            prepare(app)
            compose.runOnIdle {
                app.preferences.setTranslationLocale("ru")
                app.preferences.setVisibility(arabic = true, translation = true)
            }
            compose.waitUntil(30_000) { app.offline.curatedCollections().any { it.first == fawaz } }
            // Ensure the source selector includes the third-page Samt variant.
            runBlocking {
                withContext(Dispatchers.Main.immediate) {
                    repeat(8) {
                        app.offline.layeredCursor?.let {
                            app.offline.loadMoreLayeredCollections(it)
                        }
                    }
                }
            }
            compose.waitUntil(20_000) { app.offline.curatedCollections().any { it.first == samt } }
            check(
                app.offline.layeredStatus(fawaz) !is OfflineCollectionStatus.Active &&
                    app.offline.layeredStatus(samt) !is OfflineCollectionStatus.Active
            ) {
                "Use a fresh disposable QA app; do not overwrite existing downloads"
            }
            compose.onNodeWithTag("today.settings").performClick()
            compose.onNodeWithTag("profile.settings").performScrollTo().performClick()
            compose.onNodeWithTag("settings.row.offlineStorage").performScrollTo().performClick()

            val variants = listOf(fawaz, "muslim", "fawaz-ara-muslim1", samt, "sunnah-com-muslim")
            var current: String? = null
            for (attempt in 0..25) {
                current = variants.firstOrNull {
                    compose.onAllNodesWithTag(
                        "settings.offline.$it.row"
                    ).fetchSemanticsNodes().isNotEmpty()
                }
                if (current != null) break
                compose.onRoot().performTouchInput { swipeUp() }
            }
            var visible = checkNotNull(current)
            fun selectEdition(exact: String) {
                if (visible != exact) {
                    val menu = "settings.offline.$visible.more"
                    reveal(menu, maximumSwipes = 25)
                    compose.onNodeWithTag(menu).performScrollTo().performClick()
                    val choice = "settings.offline.edition.$exact"
                    waitFor(choice)
                    compose.onNodeWithTag(choice).performClick()
                    visible = exact
                }
                waitFor("settings.offline.$exact.row")
            }
            selectEdition(fawaz)
            val downloadRussian = "settings.offline.$fawaz.download"
            reveal(downloadRussian)
            compose.onNodeWithTag(downloadRussian).performScrollTo().performClick()
            compose.waitUntil(150_000) {
                app.offline.layeredStatus(fawaz) is OfflineCollectionStatus.Active &&
                    app.offline.hasLayeredTranslation(fawaz, "ru")
            }
            val localCoverage = checkNotNull(app.offline.layeredLibraryAvailability(fawaz, "ru"))
            assertEquals(7344, localCoverage.arabicCount)
            assertEquals(2668, localCoverage.translatedCount)
            assertTrue(localCoverage.availableOffline)

            selectEdition(samt)
            val downloadArabic = "settings.offline.$samt.download"
            reveal(downloadArabic)
            compose.onNodeWithTag(downloadArabic).performScrollTo().performClick()
            compose.waitUntil(150_000) {
                app.offline.layeredStatus(samt) is OfflineCollectionStatus.Active
            }
            assertEquals(7733, app.offline.layeredLibraryAvailability(samt, "ar")?.arabicCount)
            assertTrue(app.offline.layeredLibraryAvailability(samt, "ar")?.availableOffline == true)
            assertTrue(!app.offline.hasLayeredTranslation(samt, "ru"))

            // Open the actual installed receipt in offline-only mode. This
            // bypasses automatic AI and does not change the user's reading position.
            runBlocking {
                withContext(Dispatchers.Main.immediate) {
                    val reader =
                        checkNotNull(app.offline.openLayeredReader(fawaz, "ru", offlineOnly = true))
                    assertEquals(fawaz, reader.referenceCollectionId)
                    assertEquals(
                        selected.first.arabic.access.manifestSHA256,
                        reader.referenceDigest
                    )
                    val (volume, page, canonical) = selected.third
                    val passage = reader.page(volume, page).items.single()
                    assertEquals(canonical, passage.canonicalId)
                    assertTrue(passage.arabicText.isNotBlank())
                    val translation = reader.readingTranslation(
                        passage,
                        "ru",
                        expected = selected.first.translation!!.access.manifestSHA256,
                        networkAvailable = false
                    )
                    check(translation is LayeredReadingTranslation.Available)
                    assertEquals(
                        selected.first.translation!!.access.manifestSHA256,
                        translation.option.manifestDigest
                    )
                    assertTrue(translation.text.translation.isNotBlank())

                    val arabic =
                        checkNotNull(app.offline.openLayeredReader(samt, "ar", offlineOnly = true))
                    assertEquals(
                        selected.second.arabic.access.manifestSHA256,
                        arabic.referenceDigest
                    )
                    val row = arabic.page(
                        selected.second.arabic.manifest.shards.first().volumeId,
                        0
                    ).items.single()
                    assertEquals(samt, row.collectionSlug)
                    assertTrue(row.arabicText.isNotBlank())
                }
            }
        } finally {
            compose.runOnIdle {
                app.preferences.setUILocale(oldPrefs.uiLocale)
                app.preferences.setTranslationLocale(oldPrefs.translationLocale)
                app.preferences.setVisibility(
                    arabic = oldPrefs.arabicVisible,
                    translation = oldPrefs.translationVisible
                )
                app.settings.setOnboardingCompleted(oldOnboarded)
            }
        }
    }

    @Test fun rendersPreparedFawazEdition() = measureRenderedArabicEdition(
        "fawaz-ara-nawawi",
        42,
        firstFawazNawawi
    )

    @Test fun rendersPreparedSamtEdition() = measureRenderedArabicEdition(
        "samt-ibnabishaybah",
        40_757,
        "692e6bad-32ee-5b9a-b632-f30a2359e175"
    )

    private fun measureRenderedArabicEdition(
        slug: String,
        expectedCount: Int,
        firstIdentity: String
    ) {
        assumeTrue(BuildConfig.CONVEX_URL == "http://127.0.0.1:18762")
        val app = compose.activity.application as HadithlyApplication
        val client = checkNotNull(LayeredContentClient.local(BuildConfig.CONVEX_URL))
        prepare(app)
        compose.runOnIdle {
            app.preferences.setTranslationLocale("ar")
            app.preferences.setReadingDirection(ReadingDirection.LTR)
            app.preferences.setVisibility(arabic = true)
            app.readerExperience.setPageTransition(ReaderPageTransition.SLIDE)
        }
        val referenceRoot = java.nio.file.Files.createTempDirectory(
            app.cacheDir.toPath(),
            "render-expected"
        ).toFile()
        val fragments = try {
            runBlocking {
                val selection = checkNotNull(client.selection(slug, "ar"))
                assertEquals(expectedCount, selection.arabic.manifest.passageCount)
                val reader = LayeredReaderSession(
                    selection,
                    LayeredInstallation(referenceRoot, "0.1.0"),
                    client,
                    "0.1.0"
                )
                val volume = selection.arabic.manifest.shards.first().volumeId
                (0..10).map { index ->
                    val passage = reader.page(volume, index).items.single()
                    if (index == 0) assertEquals(firstIdentity, passage.canonicalId)
                    val text = passage.arabicText.trim()
                    text.drop(text.length / 2).take(35)
                }
            }
        } finally {
            referenceRoot.deleteRecursively()
        }
        check(fragments.distinct().size == fragments.size)
        fun rendered(index: Int) {
            val node = hasTestTag("reader.arabic") and hasText(fragments[index], substring = true)
            compose.waitUntil(20_000) {
                val renderedNodes = compose.onAllNodes(node, useUnmergedTree = true)
                renderedNodes.fetchSemanticsNodes().isNotEmpty() &&
                    compose.onNode(node, useUnmergedTree = true).isDisplayed()
            }
        }
        compose.waitUntil(15_000) { app.offline.curatedCollections().any { it.first == slug } }
        compose.onNodeWithTag("tabs.library").performClick()
        waitFor("library.layoutToggle")
        val tag = "library.collection.$slug"
        reveal(tag, maximumSwipes = 16)
        val started = SystemClock.elapsedRealtime()
        compose.onNodeWithTag(tag).performClick()
        rendered(0)
        val openMs = SystemClock.elapsedRealtime() - started
        val beforePss = android.os.Debug.getPss()
        val turns = (1..10).map { index ->
            val turn = SystemClock.elapsedRealtime()
            compose.onRoot().performTouchInput { swipeLeft() }
            rendered(index)
            SystemClock.elapsedRealtime() - turn
        }.sorted()
        val afterPss = android.os.Debug.getPss()
        Log.i(
            "HAD73_RENDER",
            "edition=$slug openMs=$openMs turnP50Ms=${turns[4]} turnP95Ms=${turns[9]} " +
                "pssBeforeKiB=$beforePss pssAfterKiB=$afterPss"
        )
    }

    @Test fun layeredLibraryOpensReaderAndReviewedReference() {
        assumeTrue(
            "Requires the isolated schema 3 fixture",
            BuildConfig.CONVEX_URL == "http://127.0.0.1:18740"
        )
        val app = compose.activity.application as HadithlyApplication
        prepare(app)
        compose.runOnIdle { app.preferences.setReadingDirection(ReadingDirection.LTR) }
        compose.onNodeWithTag("tabs.library").performClick()
        var began = 0L
        openLibraryCollection(app, "synthetic-corpus") { began = SystemClock.elapsedRealtime() }
        waitForSyntheticPassage(1)
        Log.i("HAD66_UI", "android coldReaderMs=${SystemClock.elapsedRealtime() - began}")
        val turns = (2..11).map { passage ->
            val start = SystemClock.elapsedRealtime()
            compose.onRoot().performTouchInput { swipeLeft() }
            waitForSyntheticPassage(passage)
            SystemClock.elapsedRealtime() - start
        }.sorted()
        Log.i("HAD66_UI", "android renderedTurnP50Ms=${turns[4]} renderedTurnP95Ms=${turns[9]}")
        openReaderMenu()
        compose.onNodeWithTag("reader.menu.contents").performClick()
        waitFor("reader.contents.jump")
        compose.onNodeWithTag("reader.contents.jump").performTextReplacement("7")
        compose.onNodeWithTag("reader.contents.go").performClick()
        waitForSyntheticPassage(3640)
        waitFor("reader.hadithLabel")
        compose.onNodeWithTag("reader.hadithLabel").performClick()
        waitFor("reader.arabicEdition")
    }

    @Test fun layeredOfflineStorageOpensDirectlyAndInstallsSelectedLanguages() {
        assumeTrue(
            "Requires the isolated schema 3 fixture",
            BuildConfig.CONVEX_URL == "http://127.0.0.1:18740"
        )
        val app = compose.activity.application as HadithlyApplication
        prepare(app)
        compose.onNodeWithTag("tabs.today").performClick()
        compose.onNodeWithTag("today.settings").performClick()
        val offlineStorage = "settings.row.offlineStorage"
        reveal(offlineStorage)
        compose.onNodeWithTag(offlineStorage).performScrollTo().performClick()

        val slug = "synthetic-corpus"
        val translation = "settings.offline.$slug.translation"
        reveal(translation, maximumSwipes = 32)
        compose.onNodeWithTag(translation).performScrollTo().performClick()
        compose.waitUntil(30_000) {
            app.offline.hasLayeredTranslation(slug, "en") &&
                app.offline.layeredStatus(slug) is OfflineCollectionStatus.Active
        }
        val initial = app.offline.layeredStatus(slug) as OfflineCollectionStatus.Active

        compose.runOnIdle { app.preferences.setTranslationLocale("ru") }
        compose.waitUntil(20_000) {
            val row = hasTestTag(translation) and hasText("Download translation")
            compose.onAllNodes(row).fetchSemanticsNodes().isNotEmpty()
        }
        compose.onNodeWithTag(translation).performScrollTo().performClick()
        compose.waitUntil(30_000) {
            app.offline.hasLayeredTranslation(slug, "ru") &&
                app.offline.layeredStatus(slug) is OfflineCollectionStatus.Active
        }
        assertEquals(initial, app.offline.layeredStatus(slug))
    }

    private fun waitForSyntheticPassage(number: Int) {
        val token = (number * 0x9e3779b1L) and 0xffffffffL
        val rendered = hasTestTag("reader.arabic") and hasText(token.toString(), substring = true)
        compose.waitUntil(20_000) {
            val nodes = compose.onAllNodes(rendered, useUnmergedTree = true).fetchSemanticsNodes()
            nodes.isNotEmpty() &&
                compose.onNode(rendered, useUnmergedTree = true).isDisplayed()
        }
    }

    @Test fun pinnedHadeethEncContentsFindsAnExactPublisherReference() {
        assumeTrue(BuildConfig.CONVEX_URL == "http://127.0.0.1:18782")
        val app = compose.activity.application as HadithlyApplication
        val collection = "hadeethenc-pilot"
        prepare(app)
        assertEquals(OfflineCollectionStatus.NotInstalled, app.offline.layeredStatus(collection))
        compose.onNodeWithTag("tabs.library").performClick()
        openLibraryCollection(app, collection)
        waitFor("reader.arabic")
        openReaderMenu()
        compose.onNodeWithTag("reader.menu.contents").performClick()
        val field = "reader.contents.jump"
        val go = "reader.contents.go"
        waitFor(field)
        for (input in listOf("category-88:4303", "2")) {
            compose.onNodeWithTag(field).performTextReplacement(input)
            compose.onNodeWithTag(go).performClick()
            compose.waitUntil(20_000) {
                compose.onAllNodesWithText(
                    "This number has no reviewed link. Choose a section in Contents."
                ).fetchSemanticsNodes().isNotEmpty()
            }
        }
        compose.onNodeWithTag(field).performTextReplacement("4303")
        compose.onNodeWithTag(go).performClick()
        val reference = passageHeader(h4303)
        compose.waitUntil(25_000) {
            compose.onAllNodesWithTag(field).fetchSemanticsNodes().isEmpty() &&
                compose.onAllNodes(
                    reference,
                    useUnmergedTree = true
                ).fetchSemanticsNodes().isNotEmpty()
        }
        assertEquals(OfflineCollectionStatus.NotInstalled, app.offline.layeredStatus(collection))
        assertEdition(h4303, "HadeethEnc.com")
    }

    @Test fun pinnedVocalizedArabicReaderAndOfflineInstall() {
        assumeTrue(BuildConfig.CONVEX_URL == "http://127.0.0.1:18778")
        val app = compose.activity.application as HadithlyApplication
        prepare(app)
        val collection = "mhashim6-darimi"
        assertEquals(OfflineCollectionStatus.NotInstalled, app.offline.layeredStatus(collection))
        compose.onNodeWithTag("tabs.library").performClick()
        compose.waitUntil(20_000) {
            app.offline.curatedCollections().any { it.first == collection }
        }
        openLibraryCollection(app, collection)
        waitFor("reader.arabic")
        val opening = "$collection-1"
        val vowelMark = Regex("[\\u064B-\\u0652]")
        compose.waitUntil(15_000) {
            compose.onAllNodes(passageItem(opening, "reader.arabic"), useUnmergedTree = true)
                .fetchSemanticsNodes().any { node ->
                    node.config.getOrNull(SemanticsProperties.Text)
                        .orEmpty().any { vowelMark.containsMatchIn(it.text) }
                }
        }
        val openingNumber =
            passageHeader(opening) and hasContentDescription("· 1,", substring = true)
        compose.onNode(openingNumber, useUnmergedTree = true).performClick()
        waitFor("reader.arabicEdition")
        val publisher =
            hasTestTag("reader.arabicEdition") and
                hasText("mhashim6 Open Hadith Data", substring = true)
        assertTrue(compose.onNode(publisher, useUnmergedTree = true).isDisplayed())
        compose.runOnIdle { compose.activity.onBackPressedDispatcher.onBackPressed() }
        openReaderMenu()
        compose.onNodeWithContentDescription("Back").performClick()
        compose.onNodeWithTag("tabs.today").performClick()
        compose.onNodeWithTag("today.settings").performClick()
        val storage = "settings.row.offlineStorage"
        reveal(storage)
        compose.onNodeWithTag(storage).performScrollTo().performClick()
        val download = "settings.offline.$collection.download"
        reveal(download, maximumSwipes = 32)
        compose.onNodeWithTag(download).performScrollTo().performClick()
        compose.waitUntil(90_000) {
            app.offline.layeredStatus(collection) is OfflineCollectionStatus.Active
        }
    }

    @Test fun topicOpensNawawiWithoutSubmitting() {
        assumeTrue(InstrumentationRegistry.getArguments().getString("had72Topics") == "1")
        assumeTrue(BuildConfig.CONVEX_URL == "http://127.0.0.1:18770")
        openSearch("fawaz-ara-nawawi")
        val id = "fawaz-19066ebdd2e4ef1bb6e42e44f2557baca720701e41eefcb2d7d4d884e11e8a42"
        val tag = "reader.search.result.$id"
        compose.onNodeWithTag("reader.search.field").performClick().performTextReplacement("Anger")
        waitFor(tag)
        compose.onNodeWithText("By meaning").assertDoesNotExist()
        compose.onNode(hasTestTag(tag) and hasText("AI topics · Anger"))
            .assertIsDisplayed().performClick()
        waitForPassage(id)
        compose.onNode(passageHeader(id), useUnmergedTree = true).performClick()
        waitFor("reader.sourceSheet.topics")
        compose.onNode(hasTestTag("reader.sourceSheet.topics") and hasText("AI topics · Anger"))
            .assertIsDisplayed()
    }

    @Test fun submittedMeaningOpensNawawi() {
        assumeTrue(BuildConfig.CONVEX_URL == "http://127.0.0.1:18770")
        openMeaningResult(
            "fawaz-ara-nawawi",
            "fawaz-19066ebdd2e4ef1bb6e42e44f2557baca720701e41eefcb2d7d4d884e11e8a42",
            "what advice about anger did the Prophet keep giving?",
            "Fawaz Hadith API"
        )
    }

    @Test fun submittedMeaningOpensSamtSecondVolume() {
        assumeTrue(BuildConfig.CONVEX_URL == "http://127.0.0.1:18770")
        openMeaningResult(
            "samt-muwatta-malik",
            "ec38dd9f-2aa9-5903-8936-7739ddb3d422",
            "man using his shoe to give a thirsty dog water",
            "open-hadith-data by samt-qa"
        )
    }

    private fun openSearch(slug: String) {
        val app = compose.activity.application as HadithlyApplication
        prepare(app)
        compose.onNodeWithTag("tabs.library").performClick()
        if (slug == "samt-muwatta-malik") {
            openSamtMeaningEdition(app)
        } else {
            openLibraryCollection(app, slug)
        }
        waitFor("reader.arabic")
        openReaderMenu()
        compose.onNodeWithTag("reader.menu.search").performClick()
        waitFor("reader.search.field")
    }

    private fun openMeaningResult(slug: String, id: String, query: String, publisher: String) {
        openSearch(slug)
        val field = compose.onNodeWithTag("reader.search.field")
        val tag = "reader.search.result.$id"
        compose.waitUntil(6_000) {
            compose.onAllNodesWithText("Online · By meaning").fetchSemanticsNodes().isNotEmpty()
        }
        field.performClick().performTextReplacement(query)
        field.performImeAction()
        field.performTextReplacement("")
        waitFor("reader.search.hint")
        field.performTextReplacement(query)
        waitFor("reader.search.empty")
        compose.onNodeWithTag(tag).assertDoesNotExist()
        field.performClick().performImeAction()
        waitFor(tag)
        compose.onNodeWithText("By meaning").assertIsDisplayed()
        compose.onNodeWithText(publisher).assertIsDisplayed()
        if (InstrumentationRegistry.getArguments().getString("had72Topics") == "1") {
            val topic = hasTestTag(tag) and hasText("AI topics · Anger")
            if (slug == "fawaz-ara-nawawi") {
                compose.onNode(topic).assertIsDisplayed()
            } else {
                compose.onNode(topic).assertDoesNotExist()
            }
        }
        compose.onNodeWithTag(tag).performClick()
        waitForPassage(id)
    }

    private fun waitForPassage(id: String) {
        compose.waitUntil(20_000) {
            compose.onAllNodesWithTag("reader.search.sheet").fetchSemanticsNodes().isEmpty() &&
                compose.onAllNodes(passageHeader(id), useUnmergedTree = true)
                    .fetchSemanticsNodes().isNotEmpty()
        }
    }

    private fun openSamtMeaningEdition(app: HadithlyApplication) {
        val slug = "samt-muwatta-malik"
        val tag = "library.collection.muwatta-malik"
        compose.waitUntil(15_000) { app.offline.curatedCollections().any { it.first == slug } }
        compose.waitForIdle()
        if (compose.onAllNodesWithTag(tag).fetchSemanticsNodes().isEmpty()) {
            compose.onNode(hasTestTag("library.grid") or hasTestTag("library.list"))
                .performScrollToKey("work:muwatta-malik")
        }
        waitFor(tag)
        val chooser = "library.editions.open.muwatta-malik"
        if (compose.onAllNodesWithTag(chooser).fetchSemanticsNodes().isNotEmpty()) {
            compose.onNodeWithTag(chooser).performClick()
            waitFor("library.edition.$slug")
            compose.onNodeWithTag("library.edition.$slug").performClick()
            compose.onNodeWithTag("library.editions.save").performClick()
            compose.onNodeWithTag(tag).performClick()
        } else {
            compose.onNodeWithTag(tag).performClick()
        }
    }

    @Test fun pinnedBukhariOnlineSearchOpensReaderBeforeInstall() {
        assumeTrue(BuildConfig.CONVEX_URL == "http://127.0.0.1:18768")
        val app = compose.activity.application as HadithlyApplication
        prepare(app)
        assertEquals(OfflineCollectionStatus.NotInstalled, app.offline.layeredStatus("bukhari"))
        assertTrue(!app.offline.hasLayeredTranslation("bukhari", "en"))
        compose.onNodeWithTag("tabs.library").performClick()
        openLibraryCollection(app, "bukhari")
        waitFor("reader.arabic")
        val landing = passageHeader("sunnah-now-bukhari-6857") and
            hasContentDescription("6857", substring = true)
        compose.onNode(landing, useUnmergedTree = true).assertDoesNotExist()
        openReaderMenu()
        compose.onNodeWithTag("reader.menu.search").performClick()
        waitFor("reader.search.field")
        compose.waitUntil(15_000) {
            compose.onAllNodesWithText(
                "Online",
                substring = true
            ).fetchSemanticsNodes().isNotEmpty()
        }
        compose.onNodeWithTag("reader.search.field").performTextReplacement("6857")
        val result = "reader.search.result.sunnah-now-bukhari-6857"
        compose.waitUntil(25_000) {
            compose.onAllNodesWithTag(result).fetchSemanticsNodes().isNotEmpty()
        }
        compose.onNodeWithTag(result).performClick()
        compose.waitUntil(20_000) {
            compose.onAllNodesWithTag("reader.search.sheet").fetchSemanticsNodes().isEmpty() &&
                compose.onAllNodes(
                    landing,
                    useUnmergedTree = true
                ).fetchSemanticsNodes().isNotEmpty()
        }
    }

    @Test fun pinnedRowadKazakhReaderAndOfflineInstall() {
        assumeTrue(BuildConfig.CONVEX_URL == "http://127.0.0.1:18748")
        val app = compose.activity.application as HadithlyApplication
        prepare(app)
        compose.runOnIdle { app.preferences.setTranslationLocale("kk") }
        val collection = "fawaz-ara-nawawi"
        compose.onNodeWithTag("tabs.library").performClick()
        openLibraryCollection(app, collection)
        waitFor("reader.arabic")
        assertEdition(firstFawazNawawi, "Rowad Translation Center")
        openReaderMenu()
        compose.onNodeWithContentDescription("Back").performClick()
        compose.onNodeWithTag("tabs.today").performClick()
        compose.onNodeWithTag("today.settings").performClick()
        val storage = "settings.row.offlineStorage"
        reveal(storage)
        compose.onNodeWithTag(storage).performScrollTo().performClick()
        val download = "settings.offline.$collection.translation"
        reveal(download)
        assertTrue(!app.offline.hasLayeredTranslation(collection, "kk"))
        compose.onNodeWithTag(download).performScrollTo().performClick()
        compose.waitUntil(75_000) {
            app.offline.hasLayeredTranslation(collection, "kk") &&
                app.offline.layeredStatus(collection) is OfflineCollectionStatus.Active
        }
    }

    @Test
    fun pinnedBukhariIntentionsHitRendersExactAttributedTranslation() {
        assumeTrue(BuildConfig.CONVEX_URL == "http://127.0.0.1:18754")
        val app = compose.activity.application as HadithlyApplication
        prepare(app)
        val client = checkNotNull(LayeredContentClient.local(BuildConfig.CONVEX_URL))
        val publisher = runBlocking {
            checkNotNull(client.selection("bukhari", "en")?.translation).manifest.edition.publisher
        }
        compose.onNodeWithTag("tabs.library").performClick()
        openLibraryCollection(app, "bukhari")
        waitFor("reader.arabic")
        jumpTo("6857", "sunnah-now-bukhari-6857")
        val opening = "reader.exactPassage.sunnah-now-bukhari-6857"
        waitFor(opening)
        openReaderMenu()
        compose.onNodeWithTag("reader.menu.search").performClick()
        waitFor("reader.search.field")
        compose.onNodeWithTag("reader.search.field").performTextReplacement("intentions")
        val hit = "reader.search.result.sunnah-now-bukhari-1"
        waitFor(hit)
        compose.onNodeWithTag(hit).performScrollTo().performClick()
        val first = "sunnah-now-bukhari-1"
        waitFor("reader.exactPassage.$first")
        val matched = passageItem(first, "reader.matchedTranslation")
        val translated = passageItem(first, "reader.publishedText") and
            hasText("intentions", substring = true, ignoreCase = true)
        compose.waitUntil(20_000) {
            listOf(matched, translated).all {
                compose.onAllNodes(it, useUnmergedTree = true).fetchSemanticsNodes().isNotEmpty()
            }
        }
        assertEdition(first, publisher)
        compose.onNodeWithTag("reader.search.sheet").assertDoesNotExist()
    }

    @Test fun pinnedBukhariSearchOpensTheExactDownloadedPassage() {
        assumeTrue(BuildConfig.CONVEX_URL == "http://127.0.0.1:18754")
        val app = compose.activity.application as HadithlyApplication
        prepare(app)
        compose.onNodeWithTag("tabs.today").performClick()
        compose.onNodeWithTag("today.settings").performClick()
        val offlineStorage = "settings.row.offlineStorage"
        reveal(offlineStorage)
        compose.onNodeWithTag(offlineStorage).performScrollTo().performClick()
        val translation = "settings.offline.bukhari.translation"
        reveal(translation)
        if (!app.offline.hasLayeredTranslation("bukhari", "en")) {
            compose.onNodeWithTag(translation).performScrollTo().performClick()
            compose.waitUntil(75_000) { app.offline.hasLayeredTranslation("bukhari", "en") }
        }
        leaveOfflineStorage()
        compose.onNodeWithTag("tabs.library").performClick()
        openLibraryCollection(app, "bukhari")
        waitFor("reader.arabic")
        openReaderMenu()
        compose.onNodeWithTag("reader.menu.search").performClick()
        waitFor("reader.search.field")
        compose.onNodeWithTag("reader.search.field").performTextReplacement("6857")
        val result = "reader.search.result.sunnah-now-bukhari-6857"
        compose.waitUntil(30_000) {
            compose.onAllNodesWithTag(result).fetchSemanticsNodes().isNotEmpty()
        }
        compose.onNodeWithTag(result).performClick()
        val landing = passageHeader("sunnah-now-bukhari-6857") and
            hasContentDescription("6857", substring = true)
        compose.waitUntil(20_000) {
            compose.onAllNodes(landing, useUnmergedTree = true).fetchSemanticsNodes().isNotEmpty()
        }
        for (locale in listOf("ar", "en")) {
            compose.runOnIdle { app.preferences.setTranslationLocale(locale) }
            compose.waitForIdle()
            compose.waitUntil(20_000) {
                compose.onAllNodes(landing, useUnmergedTree = true)
                    .fetchSemanticsNodes().isNotEmpty()
            }
        }
    }

    @Test fun pinnedBukhariPrefetchWarmsExactEdges() {
        assumeTrue(
            BuildConfig.CONVEX_URL in setOf("http://127.0.0.1:18754", "http://127.0.0.1:18762")
        )
        val app = compose.activity.application as HadithlyApplication
        val root = java.nio.file.Files.createTempDirectory(app.cacheDir.toPath(), "prefetch")
            .toFile()
        try {
            val store = OfflineStore(root, layeredLocalApi = BuildConfig.CONVEX_URL)
            runBlocking { store.refreshContentCatalog() }
            check(store.isLayeredCollection("bukhari"))
            for ((volume, expected) in listOf(
                "volume-1" to "sunnah-now-bukhari-1",
                "volume-92" to "sunnah-now-bukhari-6785"
            )) {
                lateinit var model: ReaderViewModel
                var started = 0L
                compose.runOnIdle {
                    started = System.currentTimeMillis()
                    model = ReaderViewModel(
                        app,
                        "bukhari",
                        volume,
                        null,
                        null,
                        ReaderTargetSource.COLLECTION,
                        offlineStore = store,
                        hasDefaultNetwork = { true }
                    )
                }
                try {
                    compose.waitUntil(10_000) {
                        model.currentPageHadiths().firstOrNull()?.canonicalId == expected
                    }
                    val foreground = System.currentTimeMillis()
                    SystemClock.sleep(1500)
                    val state = model.state.value
                    Log.i(
                        "HAD73_PREFETCH",
                        "volume=$volume started=$started foreground=$foreground " +
                            "finished=${System.currentTimeMillis()} " +
                            "adjacentCompletions=${state.preparedCacheRevision}"
                    )
                    assertEquals(expected, model.currentPageHadiths().first().canonicalId)
                    if (volume == "volume-1") {
                        assertEquals(0, state.preparedCacheRevision)
                        for (reference in 2..7) {
                            compose.waitUntil(10_000) {
                                compose.runOnIdle {
                                    val neighbor = model.preparedNeighbor(ReaderPageTurn.NEXT)
                                    neighbor?.page?.items?.firstOrNull()?.canonicalId ==
                                        "sunnah-now-bukhari-$reference"
                                }
                            }
                            compose.runOnIdle { model.onPageSettled(reference - 1) }
                            compose.waitUntil(10_000) {
                                model.currentPageHadiths().firstOrNull()?.canonicalId ==
                                    "sunnah-now-bukhari-$reference"
                            }
                        }
                        compose.waitUntil(10_000) {
                            compose.runOnIdle {
                                val neighbor = model.preparedNeighbor(ReaderPageTurn.NEXT)
                                neighbor?.page?.items?.firstOrNull()?.canonicalId ==
                                    "sunnah-now-bukhari-8"
                            }
                        }
                        compose.runOnIdle {
                            val next = checkNotNull(model.preparedNeighbor(ReaderPageTurn.NEXT))
                            check(model.commitPreparedNeighbor(next))
                            assertEquals(
                                "sunnah-now-bukhari-8",
                                model.currentPageHadiths().first().canonicalId
                            )
                            val previous = checkNotNull(
                                model.preparedNeighbor(ReaderPageTurn.PREVIOUS)
                            )
                            check(model.commitPreparedNeighbor(previous))
                            assertEquals(
                                "sunnah-now-bukhari-7",
                                model.currentPageHadiths().first().canonicalId
                            )
                        }
                    }
                } finally {
                    compose.runOnIdle {
                        model.closeReaderSession()
                        model.viewModelScope.cancel()
                    }
                }
            }
        } finally {
            root.deleteRecursively()
        }
    }

    @Test fun coldReaderAndLanguageSwitch() {
        assumeTrue(DevelopmentContent.isLocalBackend(BuildConfig.CONVEX_URL))
        openReader()
        assertEdition(h1751, "HadeethEnc.com v1.25.0")
        openReaderMenu()
        compose.onNodeWithTag("reader.menu.settings").performClick()
        compose.onNodeWithTag("reader.settings.translation").performScrollTo().performClick()
        compose.onNodeWithTag("reader.translationLanguages").performScrollTo().performClick()
        compose.onNodeWithTag(
            "reader.language.list"
        ).performScrollToNode(hasTestTag("reader.language.ru"))
        compose.onNodeWithTag("reader.language.ru").performClick()
        compose.onNodeWithTag("reader.settings.close").performClick()
        assertEdition(h1751, "HadeethEnc.com v2.25.0")
    }

    @Test
    fun unifiedReaderKeepsHadeethEncPositionAcrossCjkAndRtlSelectionsAtLargeText() {
        assumeTrue(
            "Requires the isolated six-locale HAD-91 HadeethEnc origin",
            BuildConfig.CONVEX_URL == "http://127.0.0.1:18758"
        )
        val app = compose.activity.application as HadithlyApplication
        val previousSize = app.preferences.preferences.value.translationFontSize
        try {
            compose.runOnIdle { app.preferences.setTranslationFontSize(22f) }
            openReader(app, "hadeethenc-pilot")
            jumpTo("3061", h3061)
            val variants = listOf(
                Triple("ja", "v1.8.0", Regex("[ぁ-んァ-ン]")),
                Triple("ur", "v1.36.0", Regex("[ٹڈڑںھہےۓ]")),
                Triple("zh", "v1.16.0", Regex("[\\p{IsHan}]"))
            )
            for ((locale, revision, script) in variants) {
                openReaderMenu()
                compose.onNodeWithTag("reader.menu.settings").performClick()
                compose.onNodeWithTag("reader.settings.translation")
                    .performScrollTo().performClick()
                compose.onNodeWithTag("reader.translationLanguages")
                    .performScrollTo().performClick()
                compose.onNodeWithTag(
                    "reader.language.list"
                ).performScrollToNode(hasTestTag("reader.language.$locale"))
                compose.onNodeWithTag("reader.language.$locale").performClick()
                compose.onNodeWithTag("reader.publishedSource").performClick()
                compose.onNodeWithText(
                    "HadeethEnc.com · hadeethenc-$locale · $revision"
                ).performClick()
                compose.onNodeWithTag("reader.settings.close").performClick()
                val translated = SemanticsMatcher("Published $locale script") { node ->
                    node.config.getOrNull(SemanticsProperties.Text)
                        ?.any { script.containsMatchIn(it.text) } == true
                }
                val scriptNodes = compose.onAllNodes(
                    passageItem(h3061, "reader.publishedText") and translated,
                    useUnmergedTree = true
                )
                compose.waitUntil(15_000) { scriptNodes.fetchSemanticsNodes().isNotEmpty() }
                assertEdition(h3061, "HadeethEnc.com", exact = false)
                compose.onNodeWithTag(
                    "reader.exactPassage.$h3061",
                    useUnmergedTree = true
                ).assertExists()
            }
            jumpTo("2936", h2936)
            val missing = passageItem(h2936, "reader.publishedAvailability") and
                hasText("The selected source has no translation for this passage.")
            val matches = compose.onAllNodes(missing, useUnmergedTree = true)
            compose.waitUntil(15_000) { matches.fetchSemanticsNodes().isNotEmpty() }
            compose.onNode(
                passageItem(h2936, "reader.publishedText"),
                useUnmergedTree = true
            ).assertDoesNotExist()
        } finally {
            compose.runOnIdle { app.preferences.setTranslationFontSize(previousSize) }
        }
    }

    @Test fun trialLocalesRenderAndRemainSparse() {
        assumeTrue(DevelopmentContent.isLocalBackend(BuildConfig.CONVEX_URL))
        openReader()
        val app = compose.activity.application as HadithlyApplication
        val locales = app.offline.developmentManifest?.locales.orEmpty().map { it.locale }
        assumeTrue(locales.containsAll(listOf("ja", "ur", "zh")))
        waitFor("reader.hadithLabel")
        jumpTo("3061", h3061)
        for ((locale, edition) in listOf(
            "ja" to "v1.8.0",
            "ur" to "v1.36.0",
            "zh" to "v1.16.0"
        )) {
            openReaderMenu()
            compose.onNodeWithTag("reader.menu.settings").performClick()
            compose.onNodeWithTag("reader.settings.translation").performScrollTo().performClick()
            compose.onNodeWithTag("reader.translationLanguages").performScrollTo().performClick()
            compose.onNodeWithTag(
                "reader.language.list"
            ).performScrollToNode(hasTestTag("reader.language.$locale"))
            compose.onNodeWithTag("reader.language.$locale").performClick()
            compose.onNodeWithTag("reader.settings.close").performClick()
            assertEdition(h3061, "HadeethEnc.com $edition")
        }
        jumpTo("2936", h2936)
        compose.waitUntil(15_000) {
            val missing = hasAnyAncestor(passageRow(h2936)) and (
                hasText("No translation yet") or
                    (
                        hasTestTag("reader.publishedAvailability") and
                            hasText("The selected source has no translation for this passage.")
                        )
                )
            compose.onAllNodes(missing, useUnmergedTree = true).fetchSemanticsNodes().isNotEmpty()
        }
    }

    private fun jumpTo(target: String, canonicalId: String? = null) {
        openReaderMenu()
        compose.onNodeWithTag("reader.menu.contents").performClick()
        compose.onNodeWithTag("reader.contents.jump").performTextReplacement(target)
        compose.onNodeWithTag("reader.contents.go").performClick()
        val exact = if (canonicalId == null) {
            hasTestTag("reader.hadithLabel") and hasContentDescription(target, substring = true)
        } else {
            passageHeader(canonicalId)
        }
        compose.waitUntil(15_000) {
            compose.onAllNodes(
                exact,
                useUnmergedTree = canonicalId != null
            ).fetchSemanticsNodes().isNotEmpty()
        }
    }

    @Test fun hostedReaderDisplaysApprovedSharedTranslation() {
        assumeTrue(
            "Requires the isolated HAD-43 resolver fixture",
            BuildConfig.CONVEX_URL == "http://127.0.0.1:3210"
        )
        openReader(slug = "synthetic-catalog-fixture")
        waitFor("reader.sharedTranslationSource")
        assertEquals(
            1,
            compose.onAllNodesWithText(
                "Synthetic shared translation for the v2 Reader."
            ).fetchSemanticsNodes().size
        )
        assertEquals(1, compose.onAllNodesWithText("Hadithly AI").fetchSemanticsNodes().size)
        assertEquals(
            0,
            compose.onAllNodesWithTag("reader.generateTranslation").fetchSemanticsNodes().size
        )
        compose.onNodeWithTag("reader.sharedTranslationSource", useUnmergedTree = true)
            .performTouchInput { longClick() }
        waitFor("reader.reportTranslation")
        compose.onNodeWithTag("reader.reportTranslation").performClick()
        waitFor("report.editor")
        compose.onNodeWithTag("report.editor")
            .performTextReplacement("Check the final clause of the source.")
        compose.onNodeWithTag("report.submit").performClick()
        waitFor("report.signIn")
        assertEquals(0, compose.onAllNodesWithTag("report.confirmation").fetchSemanticsNodes().size)
        compose.onNodeWithText("Cancel").performClick()

        compose.onNodeWithTag("reader.sharedTranslationSource", useUnmergedTree = true)
            .performTouchInput { longClick() }
        waitFor("reader.suggestTranslation")
        compose.onNodeWithTag("reader.suggestTranslation").performClick()
        waitFor("submission.signInRequired")
    }

    @Test fun downloadedSharedTranslationResolvesFromTheInstalledBase() {
        assumeTrue(
            "Requires the isolated HAD-67 overlay fixture",
            BuildConfig.CONVEX_URL == "http://127.0.0.1:3210"
        )
        val app = compose.activity.application as HadithlyApplication
        val slug = "synthetic-catalog-fixture"
        installCollection(app, slug)
        val overlay = "settings.offline.$slug.downloadOverlay"
        reveal(overlay)
        compose.onNodeWithTag(overlay).performScrollTo().performClick()
        compose.waitUntil(15_000) {
            val version = app.offline.recordFor(slug).activeBase ?: return@waitUntil false
            val directory = java.io.File(
                app.filesDir,
                "offline/$slug/base/${com.hadithly.app.core.offline.OfflineModels.directoryName(
                    version
                )}"
            )
            directory.listFiles()?.any { it.name.startsWith("translation-overlay-") } == true
        }
        val model = compose.runOnIdle {
            ReaderViewModel(
                app = app,
                collectionSlug = slug,
                openVolumeId = "1",
                openHadithNumber = null,
                openPosition = null,
                targetSource = ReaderTargetSource.COLLECTION,
                hasDefaultNetwork = { false }
            )
        }
        try {
            compose.waitUntil(20_000) {
                model.state.value.curatedTranslations.values.any {
                    it.translation?.content == "Synthetic shared translation for the v2 Reader." &&
                        it.translation.kind == "gemini_ai"
                }
            }
            assertEquals(
                false,
                model.state.value.curatedTranslations.values.any {
                    it.generationAvailable
                }
            )
        } finally {
            compose.runOnIdle { model.viewModelScope.cancel() }
        }
    }

    @Test fun publishedCatalogOpensSyntheticCollection() {
        assumeTrue(
            "Requires the isolated two-collection fixture",
            BuildConfig.CONVEX_URL.endsWith(":3266")
        )
        val application = compose.activity.application as HadithlyApplication
        openReader(application, "synthetic-catalog-fixture")
        waitFor("reader.hadithLabel")
    }

    @Test fun publishedWithdrawalRemovesVisiblePassage() {
        assumeTrue(
            "Requires the isolated two-collection fixture",
            BuildConfig.CONVEX_URL.endsWith(":3266")
        )
        val application = compose.activity.application as HadithlyApplication
        openReader(application, "synthetic-catalog-fixture")
        waitFor("reader.hadithLabel")
        Log.i("HadithlyCatalogTest", "HAD58_ANDROID_READY_FOR_WITHDRAWAL")
        compose.waitUntil(100_000) {
            compose.onAllNodesWithTag(
                "reader.hadithLabel",
                useUnmergedTree = true
            ).fetchSemanticsNodes().isEmpty()
        }
    }

    @Test fun profilePublishedReaderAndInstall() {
        val port = BuildConfig.CONVEX_URL.substringAfterLast(':')
        assumeTrue("Requires the isolated release fixtures", port in setOf("3266", "3268"))
        val collection = if (port == "3268") {
            "synthetic-catalog-fixture"
        } else {
            DevelopmentContent.SLUG
        }
        val app = compose.activity.application as HadithlyApplication
        prepare(app)
        compose.onNodeWithTag("tabs.library").performClick()
        for (phase in listOf("cold", "warm")) {
            var started = 0L
            openLibraryCollection(app, collection) {
                started = SystemClock.elapsedRealtime()
            }
            waitFor("reader.arabic")
            recordProfile(phase, started, collection)
            val back = "Back"
            if (compose.onAllNodesWithContentDescription(back).fetchSemanticsNodes().isEmpty()) {
                compose.onNodeWithTag("reader.pageViewport").performTouchInput { click(center) }
            }
            compose.onNodeWithContentDescription(back).performClick()
            compose.waitUntil(10_000) {
                compose.onAllNodesWithTag(
                    "reader.arabic",
                    useUnmergedTree = true
                ).fetchSemanticsNodes().isEmpty()
            }
            waitFor("library.layoutToggle")
        }
        installCollection(app, collection, profile = true)
    }

    private fun recordProfile(phase: String, started: Long, collection: String) {
        val milliseconds = SystemClock.elapsedRealtime() - started
        Log.i("HadithlyCatalogTest", "HAD58_PROFILE android $collection $phase $milliseconds")
    }

    @Test fun contentsJumpsToUncachedEntry() {
        assumeTrue(DevelopmentContent.isLocalBackend(BuildConfig.CONVEX_URL))
        openReader()
        waitFor("reader.hadithLabel")
        val app = compose.activity.application as HadithlyApplication
        val target = if (BuildConfig.CONVEX_URL.endsWith(":3266")) {
            "66541"
        } else {
            app.offline.developmentManifest?.chunks?.getOrNull(128)?.number ?: "4560"
        }
        jumpTo(target)
    }

    @Test fun permanentDownload() {
        assumeTrue(DevelopmentContent.isLocalBackend(BuildConfig.CONVEX_URL))
        val app = compose.activity.application as HadithlyApplication
        installCollection(app, DevelopmentContent.SLUG)
    }

    @Test fun loopbackPackDownloadResumesAfterTruncatedResponse() {
        val origin = "http://127.0.0.1:8763"
        val json = Json { ignoreUnknownKeys = true }
        val initial = runCatching { URL("$origin/manifest/old").readText() }.getOrNull()
        assumeTrue("Requires the loopback pack fixture", initial != null)
        val previous = json.decodeFromString<OfflineManifest>(requireNotNull(initial))
        val next = json.decodeFromString<OfflineManifest>(URL("$origin/manifest/new").readText())
        val slug = previous.collectionSlug
        val root = File(compose.activity.cacheDir, java.util.UUID.randomUUID().toString())
        var manifest = previous
        fun reopen() = compose.runOnIdle {
            OfflineStore(root, manifestProvider = {
                OfflineManifestsResponse(listOf(manifest), emptyList())
            })
                .also { it.noteManifests(listOf(manifest)) }
        }
        try {
            val store = reopen()
            assertEquals(
                "The download size is invalid.",
                store.storageError(previous.copy(byteSize = Double.MAX_VALUE))
            )
            val lowSpaceError = store.storageError(previous.copy(byteSize = 1e15))
            assertTrue(lowSpaceError?.startsWith("Not enough storage:") == true)
            assertEquals(
                null,
                store.storageError(previous.copy(byteSize = 1e15), 999_999_999_999_000)
            )
            compose.runOnIdle { store.enqueue(slug, "base", null) }
            compose.waitUntil(15_000) {
                store.recordFor(slug).activeBase == previous.contentVersion
            }

            URL("$origin/mode/drop").readText()
            compose.runOnIdle {
                manifest = next
                store.noteManifests(listOf(next))
                store.enqueue(slug, "base", null)
            }
            compose.waitUntil(15_000) {
                store.recordFor(slug).download?.state ==
                    OfflineDownloadState.FAILED.wire
            }
            assertEquals(previous.contentVersion, store.recordFor(slug).activeBase)
            assertEquals(previous.contentVersion, store.loadActiveDump(slug)?.contentVersion)
            val directory =
                File(File(root, "$slug/base"), OfflineModels.directoryName(next.contentVersion))
            val retained = File(directory, "download.tmp").length()
            val failure = store.recordFor(slug).download?.reason
            val files = root.walkTopDown().filter(File::isFile).joinToString {
                "${it.name}=${it.length()}"
            }
            assertEquals(
                "Truncated transfer must keep the received bytes ($failure, $files)",
                14_295_690L,
                retained
            )

            URL("$origin/mode/upper-range").readText()
            val restarted = reopen()
            compose.runOnIdle { restarted.retry(slug) }
            compose.waitUntil(45_000) {
                restarted.recordFor(slug).activeBase == next.contentVersion
            }
            assertEquals(previous.contentVersion, restarted.recordFor(slug).previousBase)
            assertEquals(next.byteSize.toLong(), File(directory, "dump.json").length())

            val replacement = json.decodeFromString<OfflineManifest>(
                URL("$origin/manifest/next").readText()
            )
            val staged = File(
                File(directory.parentFile, OfflineModels.directoryName(replacement.contentVersion)),
                "download.tmp"
            )
            fun awaitFailure() {
                compose.waitUntil(30_000) {
                    restarted.recordFor(slug).download?.state == OfflineDownloadState.FAILED.wire
                }
            }
            fun retryIn(mode: String) {
                URL("$origin/mode/$mode").readText()
                compose.runOnIdle { restarted.retry(slug) }
            }
            URL("$origin/mode/drop").readText()
            compose.runOnIdle {
                manifest = replacement
                restarted.noteManifests(listOf(replacement))
                restarted.enqueue(slug, "base", null)
            }
            awaitFailure()
            assertEquals(14_295_690L, staged.length())
            for (mode in listOf("bad-range", "drop", "changed", "drop", "weak", "drop")) {
                retryIn(mode)
                awaitFailure()
                assertEquals(
                    if (mode == "drop") 14_295_690L else 0L,
                    staged.length()
                )
                assertEquals(next.contentVersion, restarted.recordFor(slug).activeBase)
            }
            RandomAccessFile(staged, "rw").use { it.write(0) }
            retryIn("normal")
            awaitFailure()
            compose.waitUntil(10_000) { !staged.exists() }
            assertEquals(0L, staged.length())
            assertEquals(next.contentVersion, restarted.loadActiveDump(slug)?.contentVersion)

            retryIn("slow")
            compose.waitUntil(10_000) { staged.length() >= 128 * 1024 }
            compose.runOnIdle { restarted.pause(slug) }
            assertEquals(
                OfflineDownloadState.PAUSED.wire,
                restarted.recordFor(slug).download?.state
            )
            assertTrue(staged.length() > 0)
            compose.runOnIdle { restarted.cancel(slug) }
            assertEquals(null, restarted.recordFor(slug).download)
            assertEquals(0L, staged.length())

            URL("$origin/mode/drop").readText()
            compose.runOnIdle { restarted.enqueue(slug, "base", null) }
            awaitFailure()
            assertEquals(14_295_690L, staged.length())
            retryIn("ignore")
            compose.waitUntil(45_000) {
                restarted.recordFor(slug).activeBase ==
                    replacement.contentVersion
            }
            assertEquals(replacement.contentVersion, restarted.loadActiveDump(slug)?.contentVersion)
            assertEquals(next.contentVersion, restarted.recordFor(slug).previousBase)
        } finally {
            root.deleteRecursively()
        }
    }

    @Test fun publishedRetryReloadsAuthorizedManifestAfterReopeningStore() {
        val body = runCatching {
            URL("http://127.0.0.1:8763/manifest/published").readText()
        }.getOrNull()
        assumeTrue("Requires the loopback published pack fixture", body != null)
        val manifest = Json {
            ignoreUnknownKeys = true
        }.decodeFromString<OfflineManifest>(requireNotNull(body))
        val slug = manifest.collectionSlug
        val collection = PublishedContentCollection(
            slug,
            manifest.collectionName ?: slug,
            manifest.contentVersion,
            requireNotNull(manifest.index).count,
            manifest.byteSize,
            requireNotNull(manifest.offlineAccessUntil),
            manifest.locales.orEmpty()
        )
        val provider = PublishedContentProvider(
            catalog = { PublishedContentCatalog(listOf(collection), null) },
            manifest = { manifest },
            installedAccess = { _, _ -> emptyFlow() }
        )
        val root = File(compose.activity.cacheDir, java.util.UUID.randomUUID().toString())
        fun reopen() = OfflineStore(root, publishedContentProvider = provider)
        try {
            val store = compose.runOnIdle { reopen() }
            runBlocking {
                store.refreshContentCatalog()
                store.refreshPublishedManifest(slug)
            }
            compose.runOnIdle {
                assertEquals(OfflineEnqueueResult.Started, store.enqueue(slug, "base", null))
                store.pause(slug)
            }
            val restarted = compose.runOnIdle { reopen() }
            assertEquals(null, restarted.baseManifest(slug))
            assertEquals(
                OfflineDownloadState.PAUSED.wire,
                restarted.recordFor(slug).download?.state
            )
            compose.runOnIdle { restarted.retry(slug) }
            compose.waitUntil(20_000) {
                restarted.recordFor(slug).activeBase ==
                    manifest.contentVersion
            }
        } finally {
            root.deleteRecursively()
        }
    }

    @Test fun packRetryAfterProcessStop() {
        val origin = "http://127.0.0.1:8763"
        val phase = runCatching { URL("$origin/restart-phase").readText() }.getOrNull()
        assumeTrue(
            "Requires the two-phase process restart fixture",
            phase == "start" || phase == "resume"
        )
        val json = Json { ignoreUnknownKeys = true }
        val manifest = json.decodeFromString<OfflineManifest>(
            URL("$origin/manifest/new").readText()
        )
        val slug = manifest.collectionSlug
        val root = File(compose.activity.cacheDir, "had63-process-restart")
        val store = compose.runOnIdle {
            OfflineStore(root, manifestProvider = {
                OfflineManifestsResponse(listOf(manifest), emptyList())
            })
                .also { it.noteManifests(listOf(manifest)) }
        }
        if (phase == "start") {
            compose.runOnIdle {
                assertEquals(OfflineEnqueueResult.Started, store.enqueue(slug, "base", null))
            }
            val key = OfflineModels.progressKey(slug, "base", null)
            compose.waitUntil(10_000) { (store.progress.value[key] ?: 0.0) >= 0.02 }
            assertEquals(
                OfflineDownloadState.DOWNLOADING.wire,
                store.recordFor(slug).download?.state
            )
            URL("$origin/restart-marker/android-${android.os.Process.myPid()}").readText()
            SystemClock.sleep(30_000)
            org.junit.Assert.fail("Terminate the app after the fixture receives its restart marker")
        } else {
            try {
                assertEquals(
                    OfflineDownloadState.PAUSED.wire,
                    store.recordFor(slug).download?.state
                )
                compose.runOnIdle { store.retry(slug) }
                compose.waitUntil(30_000) {
                    store.recordFor(slug).activeBase ==
                        manifest.contentVersion
                }
                assertEquals(manifest.contentVersion, store.loadActiveDump(slug)?.contentVersion)
                URL(
                    "$origin/restart-marker/android-resumed-${android.os.Process.myPid()}"
                ).readText()
            } finally {
                root.deleteRecursively()
            }
        }
    }

    private fun installCollection(
        app: HadithlyApplication,
        slug: String,
        profile: Boolean = false
    ) {
        prepare(app)
        compose.onNodeWithTag("tabs.today").performClick()
        compose.onNodeWithTag("today.settings").performClick()
        reveal("settings.row.offlineStorage")
        compose.onNodeWithTag("settings.row.offlineStorage").performScrollTo().performClick()
        val active = app.offline.recordFor(slug).activeBase
        val action = if (active == null) "download" else "update"
        val control = "settings.offline.$slug.$action"
        reveal(control)
        val button = compose.onNodeWithTag(control).performScrollTo()
        val start = SystemClock.elapsedRealtime()
        button.performClick()
        compose.waitUntil(25_000) {
            val installed = app.offline.recordFor(slug).activeBase
            installed != null && installed != active
        }
        if (profile) recordProfile("install", start, slug)
        compose.runOnIdle {
            assertEquals(
                app.offline.curatedManifest(slug)?.contentVersion,
                app.offline.recordFor(slug).activeBase
            )
        }
        leaveOfflineStorage()
    }

    private fun leaveOfflineStorage() {
        compose.onNodeWithContentDescription("Back").assertIsDisplayed().performClick()
        compose.onNodeWithTag("settings.root.back").performScrollTo().performClick()
    }

    private fun openReader(
        app: HadithlyApplication = compose.activity.application as HadithlyApplication,
        slug: String = DevelopmentContent.SLUG
    ) {
        prepare(app)
        compose.onNodeWithTag("tabs.library").performClick()
        openLibraryCollection(app, slug)
    }

    private fun openLibraryCollection(
        app: HadithlyApplication,
        slug: String,
        beforeTap: () -> Unit = {}
    ) {
        compose.waitUntil(15_000) { app.offline.curatedCollections().any { it.first == slug } }
        val tag = "library.collection.$slug"
        if (compose.onAllNodesWithTag(tag).fetchSemanticsNodes().isEmpty()) {
            compose.onNode(hasTestTag("library.grid") or hasTestTag("library.list"))
                .performScrollToKey(slug)
        }
        waitFor(tag)
        beforeTap()
        compose.onNodeWithTag(tag).performClick()
    }

    private fun openReaderMenu() {
        val menu = "Open reader menu"
        if (compose.onAllNodesWithContentDescription(menu).fetchSemanticsNodes().isEmpty()) {
            compose.onRoot().performTouchInput { click(center) }
        }
        compose.onNodeWithContentDescription(menu).performClick()
    }

    private fun prepare(app: HadithlyApplication) {
        compose.runOnIdle {
            app.settings.setOnboardingCompleted(true)
            app.preferences.setUILocale("en")
            app.preferences.setTranslationLocale("en")
        }
    }

    private fun reveal(tag: String, maximumSwipes: Int = 8) {
        repeat(maximumSwipes) {
            if (compose.onAllNodesWithTag(tag).fetchSemanticsNodes().isNotEmpty()) return
            compose.onRoot().performTouchInput { swipeUp() }
        }
        waitFor(tag)
    }

    private fun waitFor(tag: String) {
        compose.waitUntil(20_000) {
            compose.onAllNodesWithTag(
                tag,
                useUnmergedTree = true
            ).fetchSemanticsNodes().isNotEmpty()
        }
    }

    private fun passageRow(canonicalId: String) = hasTestTag("reader.hadithBlock") and
        hasAnyDescendant(hasTestTag("reader.exactPassage.$canonicalId"))

    private fun passageItem(canonicalId: String, tag: String) =
        hasTestTag(tag) and hasAnyAncestor(passageRow(canonicalId))

    private fun passageHeader(canonicalId: String) =
        passageItem(canonicalId, "reader.hadithLabel") and
            hasAnyDescendant(hasTestTag("reader.exactPassage.$canonicalId"))

    private fun assertEdition(canonicalId: String, label: String, exact: Boolean = true) {
        val publishedText = compose.onAllNodes(
            passageItem(canonicalId, "reader.publishedText"),
            useUnmergedTree = true
        )
        val legacyCredit = compose.onAllNodes(
            passageItem(canonicalId, "reader.publisherEdition"),
            useUnmergedTree = true
        )
        compose.waitUntil(15_000) {
            publishedText.fetchSemanticsNodes().isNotEmpty() ||
                legacyCredit.fetchSemanticsNodes().isNotEmpty()
        }
        val layered = publishedText.fetchSemanticsNodes().isNotEmpty()
        if (layered) {
            compose.onNode(
                passageHeader(canonicalId),
                useUnmergedTree = true
            ).performClick()
        }
        val credit = if (layered) {
            compose.onAllNodes(
                hasTestTag("translation.sources.official") and
                    hasAnyAncestor(hasTestTag("reader.sourceSheet")),
                useUnmergedTree = true
            )
        } else {
            legacyCredit
        }
        compose.waitUntil(15_000) {
            credit.fetchSemanticsNodes().any { node ->
                node.config.getOrNull(SemanticsProperties.Text)?.any { text ->
                    if (exact) text.text == label else text.text.contains(label)
                } == true
            }
        }
        if (layered) compose.onNodeWithTag("reader.sourceSheet.close").performClick()
    }
}
