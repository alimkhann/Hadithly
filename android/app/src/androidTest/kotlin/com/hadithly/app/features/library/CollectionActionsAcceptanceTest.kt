package com.hadithly.app.features.library

import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTouchInput
import androidx.test.platform.app.InstrumentationRegistry
import com.hadithly.app.SameLanguageOfflineEditionsTest
import com.hadithly.app.captureAcceptance
import com.hadithly.app.core.offline.LayeredContent
import com.hadithly.app.core.offline.LayeredInstallation
import com.hadithly.app.core.offline.OfflineStore
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.theme.LocalizedPreview
import java.io.File
import java.nio.file.Files
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Rule
import org.junit.Test

class CollectionActionsAcceptanceTest {
    @get:Rule val compose = createComposeRule()

    @Test
    fun scopedCoverageAndDownloadsCancelWithoutDeletingSyntheticLayers() {
        val fixture = SameLanguageOfflineEditionsTest.Fixture()
        val slug = SameLanguageOfflineEditionsTest.Fixture.SLUG
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val root = Files.createTempDirectory(context.cacheDir.toPath(), "actions-ui").toFile()
        val endpoint = "http://127.0.0.1:65534"
        val installed =
            File(File(root, "layered"), LayeredContent.digest(endpoint.encodeToByteArray()))
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
        val store =
            OfflineStore(root, appVersion = "0.1.1", ioScope = scope, layeredLocalApi = endpoint)
        try {
            runBlocking {
                val installation = LayeredInstallation(installed, "0.1.1")
                fixture.install(installation, fixture.a1)
                fixture.install(installation, fixture.b1)
                store.updateLayeredInstallStatus(slug)
            }
            val identity = store.libraryDownloadIdentity(slug)
            assertNotNull(identity)
            assertEquals(3, identity?.size)
            compose.setContent {
                LocalizedPreview(ReaderTheme.DARK, "en") {
                    LibraryContent(
                        progress = emptyList(),
                        summaries = emptyMap(),
                        loading = false,
                        layout = LibraryLayout.LIST,
                        onLayoutChange = {},
                        readerRows = listOf(
                            slug to "Fixture collection",
                            "legacy-fixture" to "Legacy"
                        ),
                        coverageLanguage = "en",
                        coverageOwner = "qa-owner",
                        downloadStore = store,
                        downloadIsCurrent = { true },
                        coverageLoader = store::collectionTranslationCoverage,
                        onOpenCollection = { _, _, _ -> error("Unexpected reader navigation") }
                    )
                }
            }
            fun openActions(key: String) {
                compose.onNodeWithTag("library.collection.$key")
                    .performTouchInput { longClick(center) }
            }

            openActions(slug)
            compose.onNodeWithText("Translation coverage").assertIsDisplayed()
            compose.onNodeWithText("Manage downloads").assertIsDisplayed()
            captureAcceptance("collection-actions")
            compose.onNodeWithText("Translation coverage").performClick()
            compose.waitUntil(8_000) {
                compose.onAllNodesWithText(
                    "Installed editions only"
                ).fetchSemanticsNodes().isNotEmpty()
            }
            compose.onNodeWithText("English").assertIsDisplayed()
            compose.onNodeWithText("1/1").assertIsDisplayed()
            captureAcceptance("translation-coverage")
            compose.onNodeWithTag("library.coverage.close").performClick()
            compose.onNodeWithText("Translation coverage").assertDoesNotExist()

            openActions(slug)
            compose.onNodeWithText("Manage downloads").performClick()
            compose.onNodeWithText("Arabic").assertIsDisplayed()
            val removeEnglish = compose.onNodeWithContentDescription(
                "Remove, English, Fixture publisher-a"
            )
            removeEnglish.assertIsDisplayed()
            captureAcceptance("manage-downloads")
            removeEnglish.performClick()
            compose.onNodeWithText("Delete download").assertIsDisplayed()
            compose.onNodeWithText("Cancel").performClick()
            compose.onNodeWithContentDescription(
                "Remove, Arabic, Fixture collection"
            ).performClick()
            compose.onNodeWithText(
                "Removing Arabic also removes all downloaded translations for this edition."
            ).assertIsDisplayed()
            captureAcceptance("arabic-cancel-confirmation")
            compose.onNodeWithText("Cancel").performClick()
            compose.onNodeWithContentDescription("Close").performClick()
            compose.onNodeWithText("Manage downloads").assertDoesNotExist()
            compose.runOnIdle { assertEquals(identity, store.libraryDownloadIdentity(slug)) }

            openActions("legacy-fixture")
            compose.onNodeWithText("Translation coverage").assertDoesNotExist()
            compose.onNodeWithText("Manage downloads").assertIsDisplayed()
            captureAcceptance("legacy-actions")
        } finally {
            scope.cancel()
            root.deleteRecursively()
        }
    }
}
