package com.hadithly.app.features.main

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.theme.LocalWadiFixtures
import com.hadithly.app.core.theme.LocalizedPreview
import com.hadithly.app.features.library.LibraryEdition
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

        compose.onNodeWithTag("today.library.bukhari").performScrollTo().performClick()
        compose.waitUntil(5_000) { entered.isCompleted }
        compose.onNodeWithTag("today.settings").performScrollTo().performClick()
        compose.onNodeWithTag("settings.root.back").assertIsDisplayed()
        compose.waitUntil(5_000) { finished.isCompleted }

        release.complete(Unit)
        compose.waitForIdle()
        assertFalse(resolved.isCompleted)
        compose.onNodeWithTag("settings.root.back").assertIsDisplayed()
    }
}
