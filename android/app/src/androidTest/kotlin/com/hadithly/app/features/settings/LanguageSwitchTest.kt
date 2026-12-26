package com.hadithly.app.features.settings

import androidx.compose.ui.test.*
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import com.hadithly.app.HadithlyApplication
import com.hadithly.app.MainActivity
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class LanguageSwitchTest {
    @get:Rule val compose = createAndroidComposeRule<MainActivity>()

    @Test fun liveLocaleSwitchUpdatesLabelsAndDirectionWithoutChangingTranslation() {
        val app = compose.activity.application as HadithlyApplication
        assertTrue("This regression must run as a guest", !app.isSignedIn())
        val original = app.preferences.preferences.value
        val onboarded = app.settings.onboardingCompleted.value
        try {
            compose.runOnIdle {
                app.settings.setOnboardingCompleted(true)
                app.preferences.setUILocale("en")
            }
            compose.onNodeWithTag("today.settings").performClick()
            compose.onNodeWithTag("profile.settings").performScrollTo().performClick()
            compose.onNodeWithTag("settings.row.hadithTranslation").performClick()
            compose.onNodeWithTag("settings.language.search").performTextInput("zzz")
            compose.onNodeWithTag("settings.language.search.empty").assertIsDisplayed()
            compose.onNodeWithTag("settings.language.search.clear").performClick()
            compose.onNodeWithTag("settings.language.en").assertExists()
            assertTrue(
                app.preferences.preferences.value.translationLocale == original.translationLocale
            )
            compose.runOnUiThread { compose.activity.onBackPressedDispatcher.onBackPressed() }
            compose.onNodeWithTag("settings.row.appLanguage").performClick()
            compose.onNodeWithTag("settings.uiLanguage.search").performTextInput("arabic")
            compose.onNodeWithTag("settings.uiLanguage.en").assertDoesNotExist()
            assertTrue(app.preferences.preferences.value.uiLocale == "en")
            compose.onNodeWithTag("settings.uiLanguage.ar").performClick()
            compose.waitForIdle()
            assertTrue(
                "selected locale: ${app.preferences.preferences.value.uiLocale}",
                app.preferences.preferences.value.uiLocale == "ar"
            )
            val arabicBack = compose.onNodeWithTag("settings.destination.back").fetchSemanticsNode().boundsInRoot
            assertTrue(arabicBack.center.x > compose.onRoot().fetchSemanticsNode().boundsInRoot.center.x)
            compose.onNodeWithText("لغة التطبيق").assertIsDisplayed()
            compose.runOnUiThread { compose.activity.onBackPressedDispatcher.onBackPressed() }
            compose.onNodeWithTag("settings.row.appLanguage").assertExists().performClick()
            compose.onNodeWithTag("settings.uiLanguage.en").performClick()
            compose.runOnUiThread { compose.activity.onBackPressedDispatcher.onBackPressed() }
            compose.onNodeWithTag("settings.row.appLanguage").assertExists()
            val englishBack = compose.onNodeWithTag("profile.settings.back").fetchSemanticsNode().boundsInRoot
            assertTrue(englishBack.center.x < compose.onRoot().fetchSemanticsNode().boundsInRoot.center.x)
            capture("english-return")
            compose.activityRule.scenario.recreate()
            compose.onNodeWithTag("today.settings").performClick()
            compose.onNodeWithTag("profile.settings").performScrollTo().performClick()
            compose.onNodeWithTag("settings.row.appLanguage").assertExists()
            val restartedBack = compose.onNodeWithTag("profile.settings.back").fetchSemanticsNode().boundsInRoot
            assertTrue(restartedBack.center.x < compose.onRoot().fetchSemanticsNode().boundsInRoot.center.x)
            capture("english-recreated")
            assertTrue(app.preferences.preferences.value.translationLocale == original.translationLocale)
        } finally {
            compose.runOnIdle {
                app.preferences.setUILocale(original.uiLocale)
                app.settings.setOnboardingCompleted(onboarded)
            }
        }
    }

    private fun capture(name: String) {
        val instrumentation = androidx.test.platform.app.InstrumentationRegistry.getInstrumentation()
        val file = java.io.File(instrumentation.targetContext.getExternalFilesDir(null), "a5-language-$name.png")
        java.io.FileOutputStream(file).use { compose.onRoot().captureToImage().asAndroidBitmap().compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it) }
        val transfer = instrumentation.uiAutomation.executeShellCommand("cp ${file.absolutePath} /data/local/tmp/${file.name}")
        java.io.FileInputStream(transfer.fileDescriptor).use { it.readBytes() }
        transfer.close()
    }
}
