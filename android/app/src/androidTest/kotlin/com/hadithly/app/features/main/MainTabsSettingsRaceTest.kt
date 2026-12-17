package com.hadithly.app.features.main

import android.view.KeyEvent
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.test.platform.app.InstrumentationRegistry
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.theme.LocalWadiFixtures
import com.hadithly.app.core.theme.LocalizedPreview
import com.hadithly.app.features.library.LibraryEdition
import com.hadithly.app.features.reader.ReaderOpenTarget
import kotlinx.coroutines.CompletableDeferred
import org.junit.Assert.assertFalse
import org.junit.Rule
import org.junit.Test

class MainTabsSettingsRaceTest {
    @get:Rule
    val compose = createComposeRule()

    @Test
    fun openingSettingsCancelsThePendingTodayCollection() {
        val entered = CompletableDeferred<Unit>()
        val release = CompletableDeferred<Unit>()
        val finished = CompletableDeferred<Unit>()
        val resolved = CompletableDeferred<Unit>()
        compose.setContent {
            LocalizedPreview(ReaderTheme.DARK) {
                CompositionLocalProvider(LocalWadiFixtures provides true) {
                    MainTabs(onShowSignIn = {}, resolveFresh = { slug, name ->
                        entered.complete(Unit)
                        try {
                            release.await()
                            resolved.complete(Unit)
                            LibraryEdition(slug, name)
                        } finally {
                            finished.complete(Unit)
                        }
                    })
                }
            }
        }

        compose.onNodeWithTag("today.library.shelf").performScrollTo()
        compose.onNodeWithTag("today.library.bukhari").assertIsDisplayed().performClick()
        compose.waitUntil(5_000) { entered.isCompleted }
        compose.onNodeWithTag("today.settings").performScrollTo().performClick()
        compose.onNodeWithTag("settings.root.back").assertIsDisplayed()
        compose.waitUntil(5_000) { finished.isCompleted }

        release.complete(Unit)
        compose.waitForIdle()
        assertFalse(resolved.isCompleted)
        compose.onNodeWithTag("settings.root.back").assertIsDisplayed()
    }

    @Test
    fun incomingReaderHidesSettingsAndBackRestoresIt() {
        val target = mutableStateOf<ReaderOpenTarget?>(null)
        compose.setContent {
            LocalizedPreview(ReaderTheme.DARK) {
                CompositionLocalProvider(LocalWadiFixtures provides true) {
                    MainTabs(onShowSignIn = {}, canonicalTarget = target.value)
                }
            }
        }
        val settingsBack = "settings.root.back"
        compose.onNodeWithTag("today.settings").performClick()
        compose.onNodeWithTag(settingsBack).assertIsDisplayed()

        compose.runOnIdle { target.value = ReaderOpenTarget("bukhari", "Bukhari") }
        compose.waitUntil(5_000) {
            compose.onAllNodesWithTag(settingsBack).fetchSemanticsNodes().isEmpty()
        }
        InstrumentationRegistry.getInstrumentation().sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
        compose.onNodeWithTag(settingsBack).assertIsDisplayed()
    }
}
