package com.hadithly.app.features.settings

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.v2.createComposeRule
import com.hadithly.app.core.preferences.ReaderPreferences
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.theme.HadithlyTheme
import org.junit.Rule
import org.junit.Test

class AppearanceOptionsTest {
    @get:Rule val compose = createComposeRule()

    @Test
    fun readerThemeChoicesAreASeparateConditionalGroup() {
        compose.setContent {
            var preferences by remember {
                mutableStateOf(
                    ReaderPreferences(
                        appTheme = ReaderTheme.LIGHT,
                        readerTheme = ReaderTheme.PAPER,
                        usesSeparateReaderTheme = false,
                    ),
                )
            }
            HadithlyTheme {
                AppearanceOptions(
                    preferences = preferences,
                    onSeparateReaderTheme = { preferences = preferences.copy(usesSeparateReaderTheme = it) },
                )
            }
        }

        compose.onNodeWithTag("settings.appearance.app").assertExists()
        compose.onNodeWithText("Light").assertDoesNotExist()
        compose.onNodeWithTag("settings.appearance.reader").assertDoesNotExist()
        val toggle = compose.onNodeWithTag("settings.appearance.separateReader")
        toggle.performScrollTo().performClick()
        compose.onNodeWithTag("settings.appearance.reader").performScrollTo().assertIsDisplayed()
        toggle.performScrollTo().performClick()
        compose.onNodeWithTag("settings.appearance.reader").assertDoesNotExist()
        compose.onNodeWithTag("settings.appearance.app").assertExists()
    }
}
