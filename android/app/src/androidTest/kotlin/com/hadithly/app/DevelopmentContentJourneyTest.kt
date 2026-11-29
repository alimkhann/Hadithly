package com.hadithly.app

import androidx.compose.ui.test.ExperimentalTestApi
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasScrollToIndexAction
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onAllNodesWithContentDescription
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToIndex
import androidx.compose.ui.test.performTextReplacement
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeUp
import com.hadithly.app.core.offline.DevelopmentContent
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
        android.util.Log.i("HadithlyCatalogTest", "HAD58_ANDROID_READY_FOR_WITHDRAWAL")
        compose.waitUntil(100_000) {
            compose.onAllNodesWithTag(
                "reader.hadithLabel",
                useUnmergedTree = true
            ).fetchSemanticsNodes().isEmpty()
        }
    }

    @Test fun contentsJumpsToUncachedEntry() {
        assumeTrue(DevelopmentContent.isLocalBackend(BuildConfig.CONVEX_URL))
        openReader()
        waitFor("reader.hadithLabel")
        openReaderMenu()
        compose.onNodeWithTag("reader.menu.contents").performClick()
        val app = compose.activity.application as HadithlyApplication
        val target = app.offline.developmentManifest?.chunks?.getOrNull(128)?.number ?: "4560"
        compose.onNodeWithTag("reader.contents.jump").performTextReplacement(target)
        compose.onNodeWithTag("reader.contents.go").performClick()
        val reference = hasContentDescription(target, substring = true)
        val exact = hasTestTag("reader.hadithLabel") and reference
        compose.waitUntil(15_000) { compose.onAllNodes(exact).fetchSemanticsNodes().isNotEmpty() }
    }

    @Test fun permanentDownload() {
        assumeTrue(DevelopmentContent.isLocalBackend(BuildConfig.CONVEX_URL))
        val app = compose.activity.application as HadithlyApplication
        prepare(app)
        compose.onNodeWithTag("tabs.settings").performClick()
        reveal("settings.row.offlineStorage")
        compose.onNodeWithTag("settings.row.offlineStorage").performScrollTo().performClick()
        val active = app.offline.recordFor(DevelopmentContent.SLUG).activeBase
        val action = if (active == null) "download" else "update"
        val control = "settings.offline.${DevelopmentContent.SLUG}.$action"
        reveal(control)
        compose.onNodeWithTag(control).performScrollTo().performClick()
        compose.waitUntil(25_000) {
            val installed = app.offline.recordFor(DevelopmentContent.SLUG).activeBase
            installed != null && installed != active
        }
        compose.runOnIdle {
            assertEquals(
                app.offline.curatedManifest(DevelopmentContent.SLUG)?.contentVersion,
                app.offline.recordFor(DevelopmentContent.SLUG).activeBase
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
        compose.waitUntil(15_000) { app.offline.curatedCollections().any { it.first == slug } }
        compose.onNode(
            hasScrollToIndexAction()
        ).performScrollToIndex(com.hadithly.app.core.data.Collections.all.size + extraIndex)
        waitFor("library.collection.$slug")
        compose.onNodeWithTag("library.collection.$slug").performClick()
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
