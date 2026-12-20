package com.hadithly.app.core.theme

import android.graphics.Bitmap
import android.os.SystemClock
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.test.platform.app.InstrumentationRegistry
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.features.library.LibraryContent
import com.hadithly.app.features.library.LibraryLayout
import com.hadithly.app.features.today.TodayScreen
import java.io.File
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class RootParityCaptureTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()

    @Test
    fun captureTodayAndLibrary() {
        val current = mutableStateOf("today-ready")
        val activity = compose.activity
        compose.runOnUiThread {
            activity.enableEdgeToEdge()
            activity.setContent {
                LocalizedPreview(ReaderTheme.DARK, "en") {
                    ProvideScenery(Scenery()) {
                        val screen = current.value
                        Box(Modifier.fillMaxSize()) {
                            WadiBackdrop(
                                profile = if (screen.startsWith(
                                        "library"
                                    )
                                ) {
                                    WadiBackdropProfile.Library
                                } else {
                                    WadiBackdropProfile.Home
                                }
                            )
                            Box(Modifier.fillMaxSize().statusBarsPadding()) {
                                key(screen) {
                                    when (screen) {
                                        "today-ready" -> TodayScreen({
                                        }, previewState = "ready", onOpenSettings = {})
                                        "today-empty" -> TodayScreen({
                                        }, previewState = "empty", onOpenSettings = {})
                                        else -> LibraryContent(
                                            progress = emptyList(),
                                            summaries = emptyMap(),
                                            loading = false,
                                            layout = when (screen) {
                                                "library-grid" -> LibraryLayout.GRID
                                                "library-shelf" -> LibraryLayout.SHELF
                                                else -> LibraryLayout.LIST
                                            },
                                            onLayoutChange = {},
                                            onOpenCollection = { _, _, _ -> }
                                        )
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        for ((screen, probe) in listOf(
            "today-ready" to "today.dailyCard",
            "today-empty" to null,
            "library-grid" to "library.collection.bukhari",
            "library-list" to "library.collection.bukhari",
            "library-shelf" to "library.shelf"
        )) {
            compose.runOnUiThread { current.value = screen }
            compose.waitForIdle()
            if (probe != null) compose.onNodeWithTag(probe).assertIsDisplayed()
            if (screen == "today-ready") {
                compose.onNodeWithTag("today.authenticity").assertIsDisplayed().performClick()
                compose.onNodeWithTag("today.sourceSheet").assertIsDisplayed()
                InstrumentationRegistry.getInstrumentation().sendKeyDownUpSync(
                    android.view.KeyEvent.KEYCODE_BACK
                )
                compose.onNodeWithTag("today.dailyCard").assertIsDisplayed()
            }
            SystemClock.sleep(600)
            val bitmap =
                requireNotNull(
                    InstrumentationRegistry.getInstrumentation().uiAutomation.takeScreenshot()
                )
            try {
                val directory = File(activity.cacheDir, "root-parity-captures").apply { mkdirs() }
                File(directory, "$screen.png").outputStream().use {
                    assertTrue(bitmap.compress(Bitmap.CompressFormat.PNG, 100, it))
                }
            } finally {
                bitmap.recycle()
            }
        }
    }
}
