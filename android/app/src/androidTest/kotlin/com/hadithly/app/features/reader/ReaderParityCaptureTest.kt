package com.hadithly.app.features.reader

import android.content.ContextWrapper
import android.graphics.Bitmap
import android.os.SystemClock
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.click
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTouchInput
import androidx.lifecycle.ViewModelStore
import androidx.lifecycle.ViewModelStoreOwner
import androidx.lifecycle.viewmodel.compose.LocalViewModelStoreOwner
import androidx.test.platform.app.InstrumentationRegistry
import com.hadithly.app.HadithlyApplication
import com.hadithly.app.core.data.AuthenticityClaim
import com.hadithly.app.core.data.CollectionOutlineResult
import com.hadithly.app.core.data.GuestDataStore
import com.hadithly.app.core.data.OutlineVolume
import com.hadithly.app.core.data.ReaderHadith
import com.hadithly.app.core.data.ReaderPageResult
import com.hadithly.app.core.data.ReaderTargetSource
import com.hadithly.app.core.data.UserLibraryModel
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.theme.LocalAppScenery
import com.hadithly.app.core.theme.LocalizedPreview
import com.hadithly.app.core.theme.Scenery
import com.hadithly.app.core.theme.WadiScene
import java.io.File
import kotlin.io.path.createTempDirectory
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class ReaderParityCaptureTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()

    @Test
    fun capturePaperReaderAndSettings() {
        val activity = compose.activity
        val app = activity.application as HadithlyApplication
        assertNull(com.clerk.api.Clerk.user)
        val original = app.preferences.preferences.value
        val directory = createTempDirectory(app.cacheDir.toPath(), "reader-parity-guest").toFile()
        val isolated = object : ContextWrapper(app) {
            override fun getFilesDir() = directory
        }
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
        val library = UserLibraryModel(GuestDataStore(isolated), scope)
        val owner = object : ViewModelStoreOwner {
            override val viewModelStore = ViewModelStore()
        }
        val page = ReaderPageResult(
            items = listOf(fixtureHadith()),
            page = 1.0,
            pageSize = 1.0,
            totalPages = 3.0,
            contentVersion = "cv1:contents-1",
            pageKey = "pg1:contents-1"
        )
        try {
            compose.runOnUiThread {
                app.preferences.adoptServer(
                    original.copy(
                        uiLocale = "en",
                        translationLocale = "en",
                        readerTheme = ReaderTheme.PAPER,
                        arabicVisible = true,
                        translationVisible = true,
                        updatedAt = app.preferences.preferences.value.updatedAt + 1
                    )
                )
                activity.enableEdgeToEdge()
                owner.viewModelStore.put(
                    "reader-47",
                    ReaderViewModel(
                        app, "bukhari", null, null, null, ReaderTargetSource.COLLECTION,
                        library = library,
                        outlineLoader = {
                            CollectionOutlineResult(
                                listOf(OutlineVolume("1", "Volume 1", hadithCount = 100.0))
                            )
                        },
                        pageLoader = { _, _, _ -> page }
                    )
                )
                activity.setContent {
                    CompositionLocalProvider(
                        LocalViewModelStoreOwner provides owner,
                        LocalAppScenery provides Scenery(WadiScene.SINAI)
                    ) {
                        LocalizedPreview(ReaderTheme.PAPER, "en") {
                            ReaderScreen(
                                collectionSlug = "bukhari",
                                collectionName = "Bukhari",
                                openVolumeId = null,
                                openHadithNumber = null,
                                openPosition = null,
                                targetSource = ReaderTargetSource.COLLECTION,
                                instanceKey = 47L,
                                onClose = {}
                            )
                        }
                    }
                }
            }
            compose.waitUntil(15_000) {
                runCatching {
                    compose.onNodeWithTag("reader.hadithLabel").fetchSemanticsNode()
                }.isSuccess
            }
            val menu = compose.onNodeWithContentDescription("Open reader menu")
            if (runCatching { menu.fetchSemanticsNode() }.isFailure) {
                compose.onRoot().performTouchInput { click(Offset(width / 2f, height * 0.74f)) }
            }
            menu.assertIsDisplayed()
            capture(app.cacheDir, "paper-reader")
            menu.performClick()
            compose.onNodeWithTag("reader.menu.translation").assertDoesNotExist()
            compose.onNodeWithTag("reader.menu.settings").assertIsDisplayed().performClick()
            compose.onNodeWithTag("reader.quickTheme.paper").assertDoesNotExist()
            compose.onNodeWithTag("reader.settings.title").assertIsDisplayed()
            compose.onNodeWithTag("reader.settings.close").assertIsDisplayed()
            capture(app.cacheDir, "paper-settings")
            val language = compose.onNodeWithTag("reader.translationLanguages")
            language.assertIsDisplayed().performClick()
            compose.onNodeWithTag("reader.language.en").assertIsDisplayed()
            compose.onNodeWithTag("reader.settings.back").performClick()
            compose.onNodeWithTag("reader.settings.close").performClick()
            menu.assertIsDisplayed()
        } finally {
            compose.runOnUiThread {
                owner.viewModelStore.clear()
                app.preferences.adoptServer(
                    original.copy(
                        updatedAt =
                        app.preferences.preferences.value.updatedAt + 1
                    )
                )
            }
            scope.cancel()
            directory.deleteRecursively()
        }
    }

    private fun capture(parent: File, state: String) {
        compose.waitForIdle()
        // Let the separate bottom-sheet window finish presenting before capturing the display.
        SystemClock.sleep(500)
        val bitmap =
            requireNotNull(
                InstrumentationRegistry.getInstrumentation().uiAutomation.takeScreenshot()
            )
        try {
            val output = File(parent, "reader-parity-captures").apply { mkdirs() }
            File(output, "$state.png").outputStream().use {
                assertTrue(bitmap.compress(Bitmap.CompressFormat.PNG, 100, it))
            }
        } finally {
            bitmap.recycle()
        }
    }

    private fun fixtureHadith() = ReaderHadith(
        _id = "fixture-1", provider = "sunnah_now", canonicalId = "sunnah_now:bukhari:1",
        providerHadithId = "1", collectionSlug = "bukhari", volumeId = "1",
        arabicText = "نص تجريبي %@", englishText = "Controlled original %@ text 1",
        referenceDisplay = "Original %@ 1", collectionName = "Original %@ مصدر",
        authenticity = AuthenticityClaim(
            kind = "unknown",
            normalizedGrade = "unknown",
            claimScope = "hadith",
            sourceLabel = "Original %@",
            sourceName = "Fixture",
            sourceUrl = "",
            verificationMethod = "fixture"
        )
    )
}
