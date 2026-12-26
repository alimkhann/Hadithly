package com.hadithly.app.features.settings

import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import com.hadithly.app.captureAcceptance
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.theme.LocalizedPreview
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test

class LanguageSelectionAcceptanceTest {
    @get:Rule val compose = createComposeRule()

    @Test fun actualSettingsPickerReopensOnCurrentLanguageWithoutWritingPreference() {
        val route = mutableIntStateOf(0)
        var selected = "bn"
        var writes = 0
        compose.setContent {
            LocalizedPreview(ReaderTheme.DARK, "en") {
                key(route.intValue) {
                    LanguageList(selected, "settings.language", "Hadith translation") { selection ->
                        selected = selection
                        writes++
                        route.intValue++
                    }
                }
            }
        }
        compose.onNodeWithTag("settings.language.bn").assertIsDisplayed().assertIsSelected()
        compose.runOnIdle { assertEquals(0, writes) }
        captureAcceptance("language-selected")
        compose.runOnIdle { route.intValue++ }
        compose.onNodeWithTag("settings.language.bn").assertIsDisplayed().assertIsSelected()
        compose.runOnIdle { assertEquals(0, writes) }
        compose.onNodeWithTag("settings.language.kk").performScrollTo().performClick()
        compose.onNodeWithTag("settings.language.kk").assertIsDisplayed().assertIsSelected()
        compose.runOnIdle {
            assertEquals(1, writes)
            assertEquals("kk", selected)
        }
    }
}
