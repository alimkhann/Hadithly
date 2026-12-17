package com.hadithly.app.features.onboarding

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.Text
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.DeviceConfigurationOverride
import androidx.compose.ui.test.FontScale
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertTextEquals
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.unit.dp
import com.hadithly.app.core.preferences.LocaleFallback
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.theme.LocalizedPreview
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test

class OnboardingLanguageParityTest {
    @get:Rule val compose = createComposeRule()

    @Test
    fun swipeCommitsArabicOnceOnReleaseButCancellationDoesNotChangeLanguage() {
        val selected = mutableStateOf("en")
        val commits = mutableListOf<String>()
        val options = listOf("en" to "English", "ar" to "العربية", "fr" to "Français")
        compose.setContent {
            LocalizedPreview(ReaderTheme.DARK, selected.value) {
                Box(Modifier.fillMaxSize()) {
                    LanguageDial(options, selected.value) {
                        selected.value = it
                        commits += it
                    }
                    Text(
                        if (LocaleFallback.isRTL(selected.value)) "RTL" else "LTR",
                        Modifier.testTag("selected-direction")
                    )
                }
            }
        }
        val dial = compose.onNodeWithTag("onboarding.dial")
        val pitchPx = with(compose.density) { 64.dp.toPx() }
        dial.performTouchInput {
            down(center)
            moveTo(center - Offset(0f, pitchPx * .86f), delayMillis = 400)
        }
        compose.runOnIdle { assertEquals(emptyList<String>(), commits) }
        dial.performTouchInput { cancel() }
        compose.runOnIdle {
            assertEquals("en", selected.value)
            assertEquals(emptyList<String>(), commits)
        }
        dial.performTouchInput {
            down(center)
            for (distance in listOf(.45f, .9f, 1.25f)) {
                moveTo(center - Offset(0f, pitchPx * distance), delayMillis = 150)
            }
            advanceEventTime(200)
            up()
        }
        compose.waitUntil(timeoutMillis = 5_000) { selected.value == "ar" }
        compose.runOnIdle { assertEquals(listOf("ar"), commits) }
        compose.onNodeWithTag("selected-direction").assertTextEquals("RTL")
    }

    @Test
    fun largeTextUsesSearchableListInsteadOfDial() {
        val selected = mutableStateOf("en")
        compose.setContent {
            LocalizedPreview(ReaderTheme.DARK, "en") {
                DeviceConfigurationOverride(DeviceConfigurationOverride.FontScale(2f)) {
                    LanguagePickerScreen(selected.value) { selected.value = it }
                }
            }
        }
        compose.onNodeWithTag("onboarding.language.list").assertIsDisplayed()
        compose.onNodeWithTag("onboarding.dial").assertDoesNotExist()
        compose.onNodeWithTag("onboarding.language.search").performTextInput("Қаз")
        compose.onNodeWithTag("onboarding.language.kk").assertIsDisplayed().performClick()
        compose.runOnIdle { assertEquals("kk", selected.value) }
    }
}
