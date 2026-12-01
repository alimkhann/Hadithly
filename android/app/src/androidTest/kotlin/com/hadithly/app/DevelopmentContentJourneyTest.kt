package com.hadithly.app

import android.os.SystemClock
import android.util.Log
import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToIndexAction
import androidx.compose.ui.test.hasTestTag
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
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToIndex
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeUp
import androidx.lifecycle.viewModelScope
import com.hadithly.app.core.data.ReaderTargetSource
import com.hadithly.app.core.offline.DevelopmentContent
import com.hadithly.app.features.reader.ReaderViewModel
import kotlinx.coroutines.cancel
import org.junit.Assert.assertEquals
import org.junit.Assume.assumeTrue
import org.junit.Rule
import org.junit.Test

@OptIn(ExperimentalTestApi::class)
class DevelopmentContentJourneyTest {
    @get:Rule val compose = createAndroidComposeRule<MainActivity>()

    @Test fun coldReaderAndLanguageSwitch() {
        assumeTrue(DevelopmentContent.isLocalBackend(BuildConfig.CONVEX_URL))
        openReader()
        waitFor("reader.publisherEdition")
        assertEdition("HadeethEnc.com v1.25.0")
        openReaderMenu()
        compose.onNodeWithTag("reader.menu.settings").performClick()
        compose.onNodeWithTag("reader.settings.translation").performScrollTo().performClick()
        compose.onNodeWithTag("reader.translationLanguages").performScrollTo().performClick()
        compose.onNodeWithTag("reader.language.ru").performScrollTo().performClick()
        compose.onNodeWithTag("reader.settings.close").performClick()
        assertEdition("HadeethEnc.com v2.25.0")
    }

    @Test fun trialLocalesRenderAndRemainSparse() {
        assumeTrue(DevelopmentContent.isLocalBackend(BuildConfig.CONVEX_URL))
        openReader()
        val app = compose.activity.application as HadithlyApplication
        val locales = app.offline.developmentManifest?.locales.orEmpty().map { it.locale }
        assumeTrue(locales.containsAll(listOf("ja", "ur", "zh")))
        waitFor("reader.hadithLabel")
        jumpTo("3061")
        for ((locale, edition) in listOf(
            "ja" to "v1.8.0",
            "ur" to "v1.36.0",
            "zh" to "v1.16.0"
        )) {
            openReaderMenu()
            compose.onNodeWithTag("reader.menu.settings").performClick()
            compose.onNodeWithTag("reader.settings.translation").performScrollTo().performClick()
            compose.onNodeWithTag("reader.translationLanguages").performScrollTo().performClick()
            compose.onNodeWithTag("reader.language.$locale").performScrollTo().performClick()
            compose.onNodeWithTag("reader.settings.close").performClick()
            assertEdition("HadeethEnc.com $edition")
        }
        jumpTo("2936")
        compose.waitUntil(15_000) {
            compose.onAllNodesWithText("No translation yet").fetchSemanticsNodes().isNotEmpty()
        }
    }

    private fun jumpTo(target: String) {
        openReaderMenu()
        compose.onNodeWithTag("reader.menu.contents").performClick()
        compose.onNodeWithTag("reader.contents.jump").performTextReplacement(target)
        compose.onNodeWithTag("reader.contents.go").performClick()
        val exact =
            hasTestTag("reader.hadithLabel") and hasContentDescription(target, substring = true)
        compose.waitUntil(15_000) { compose.onAllNodes(exact).fetchSemanticsNodes().isNotEmpty() }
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
        assertEquals(1, compose.onAllNodesWithText("AI translation").fetchSemanticsNodes().size)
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
        openReader(application, "synthetic-catalog-fixture", 1)
        waitFor("reader.hadithLabel")
    }

    @Test fun publishedWithdrawalRemovesVisiblePassage() {
        assumeTrue(
            "Requires the isolated two-collection fixture",
            BuildConfig.CONVEX_URL.endsWith(":3266")
        )
        val application = compose.activity.application as HadithlyApplication
        openReader(application, "synthetic-catalog-fixture", 1)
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
            openLibraryCollection(app, collection, 0) {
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

    private fun installCollection(
        app: HadithlyApplication,
        slug: String,
        profile: Boolean = false
    ) {
        prepare(app)
        compose.onNodeWithTag("tabs.settings").performClick()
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
    }

    private fun openReader(
        app: HadithlyApplication = compose.activity.application as HadithlyApplication,
        slug: String = DevelopmentContent.SLUG,
        extraIndex: Int = 0
    ) {
        prepare(app)
        compose.onNodeWithTag("tabs.library").performClick()
        openLibraryCollection(app, slug, extraIndex)
    }

    private fun openLibraryCollection(
        app: HadithlyApplication,
        slug: String,
        extraIndex: Int,
        beforeTap: () -> Unit = {}
    ) {
        compose.waitUntil(15_000) { app.offline.curatedCollections().any { it.first == slug } }
        val tag = "library.collection.$slug"
        if (compose.onAllNodesWithTag(tag).fetchSemanticsNodes().isEmpty()) {
            compose.onNode(hasScrollToIndexAction())
                .performScrollToIndex(com.hadithly.app.core.data.Collections.all.size + extraIndex)
        }
        waitFor(tag)
        beforeTap()
        compose.onNodeWithTag(tag).performClick()
    }

    private fun openReaderMenu() {
        val menu = "Open reader menu"
        if (compose.onAllNodesWithContentDescription(menu).fetchSemanticsNodes().isEmpty()) {
            compose.onNodeWithTag("reader.pageViewport").performTouchInput { click(center) }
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

    private fun reveal(tag: String) {
        repeat(8) {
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

    private fun assertEdition(label: String) {
        compose.waitUntil(15_000) {
            compose.onAllNodesWithTag(
                "reader.publisherEdition",
                useUnmergedTree = true
            ).fetchSemanticsNodes().any {
                it.config[androidx.compose.ui.semantics.SemanticsProperties.Text].any { text ->
                    text.text ==
                        label
                }
            }
        }
    }
}
