package com.hadithly.app.features.saved

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.DeviceConfigurationOverride
import androidx.compose.ui.test.FontScale
import androidx.compose.ui.test.ForcedSize
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.click
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.then
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.theme.LocalizedPreview
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test

class SavedFolderDialogTest {
    @get:Rule val compose = createComposeRule()

    @Test
    fun shortArabicCardScrollsToFieldWithoutHidingActions() {
        var submitted: String? = null
        var dismissals = 0
        compose.setContent {
            DeviceConfigurationOverride(
                DeviceConfigurationOverride.ForcedSize(DpSize(420.dp, 168.dp)) then
                    DeviceConfigurationOverride.FontScale(2f)
            ) {
                LocalizedPreview(ReaderTheme.DARK, "ar") {
                    var draft by remember { mutableStateOf("") }
                    SavedFolderDialogCard(
                        draft = draft,
                        onDraftChange = { draft = it },
                        onDismiss = { dismissals++ },
                        onCreate = { submitted = draft }
                    )
                }
            }
        }

        val field = compose.onNodeWithTag("saved.folder.name")
        field.performScrollTo().assertIsDisplayed().performClick()
        field.assertIsFocused().performTextInput("Synthetic folder")
        field.assertTextContains("Synthetic folder")
        compose.onNodeWithTag("saved.folder.cancel").assertIsDisplayed().performTouchInput {
            click()
        }
        field.assertTextContains("Synthetic folder")
        compose.onNodeWithTag("saved.folder.confirm").assertIsDisplayed().performTouchInput {
            click()
        }
        compose.runOnIdle {
            assertEquals("Synthetic folder", submitted)
            assertEquals(1, dismissals)
        }
    }
}
