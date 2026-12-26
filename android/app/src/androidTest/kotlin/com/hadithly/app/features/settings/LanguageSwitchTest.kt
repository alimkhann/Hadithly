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
            compose.runOnUiThread {
                app.settings.setOnboardingCompleted(true)
                app.preferences.setUILocale("en")
            }
            compose.onNodeWithTag("today.settings").performClick()
            compose.onNodeWithTag("profile.settings").performScrollTo().performClick()
            compose.onNodeWithTag("settings.row.hadithTranslation").performClick()
            compose.onNodeWithTag(
                "settings.language.search"
            ).performScrollTo().performTextInput("zzz")
            compose.onNodeWithTag("settings.language.search.empty").assertIsDisplayed()
            compose.onNodeWithTag("settings.language.search.clear").performClick()
            compose.onNodeWithTag("settings.language.en").assertExists()
            val otherLocale = if (original.translationLocale == "ru") "en" else "ru"
            val other = compose.onNodeWithTag("settings.language.$otherLocale")
            other.performScrollTo().assertIsNotSelected()
            other.performTouchInput { swipeUp() }
            other.assertIsNotSelected()
            assertTrue(
                app.preferences.preferences.value.translationLocale == original.translationLocale
            )
            compose.runOnUiThread { compose.activity.onBackPressedDispatcher.onBackPressed() }
            compose.onNodeWithTag("settings.row.appLanguage").performClick()
            compose.onNodeWithTag("settings.uiLanguage.search").performTextInput("arabic")
            compose.onNodeWithTag("settings.uiLanguage.en").assertDoesNotExist()
            assertTrue(app.preferences.preferences.value.uiLocale == "en")
            val arabic = compose.onNodeWithTag("settings.uiLanguage.ar")
            arabic.assertIsNotSelected()
            arabic.performTouchInput {
                down(center)
                cancel()
            }
            arabic.assertIsNotSelected()
            assertTrue(app.preferences.preferences.value.uiLocale == "en")
            arabic.performClick()
            compose.waitForIdle()
            assertTrue(
                "selected locale: ${app.preferences.preferences.value.uiLocale}",
                app.preferences.preferences.value.uiLocale == "ar"
            )
            val arabicBack = compose.onNodeWithTag(
                "settings.destination.back"
            ).fetchSemanticsNode().boundsInRoot
            assertTrue(
                arabicBack.center.x > compose.onRoot().fetchSemanticsNode().boundsInRoot.center.x
            )
            compose.onNodeWithText("لغة التطبيق").assertIsDisplayed()
            compose.runOnUiThread { compose.activity.onBackPressedDispatcher.onBackPressed() }
            compose.onNodeWithTag("settings.row.appLanguage").assertExists().performClick()
            compose.onNodeWithTag("settings.uiLanguage.en").performScrollTo().performClick()
            compose.runOnUiThread { compose.activity.onBackPressedDispatcher.onBackPressed() }
            compose.onNodeWithTag("settings.row.appLanguage").assertExists()
            val englishBack = compose.onNodeWithTag(
                "profile.settings.back"
            ).fetchSemanticsNode().boundsInRoot
            assertTrue(
                englishBack.center.x < compose.onRoot().fetchSemanticsNode().boundsInRoot.center.x
            )
            capture("english-return")
            compose.activityRule.scenario.recreate()
            // Profile visibility is intentionally saveable; Home is retained but hidden.
            // Close the restored Profile before exercising the actual Home action.
            val profileClose = hasTestTag("settings.root.back") and hasClickAction()
            compose.waitUntil(15_000) {
                compose.onAllNodes(
                    profileClose,
                    useUnmergedTree = true
                ).fetchSemanticsNodes().size ==
                    1
            }
            compose.onNode(profileClose, useUnmergedTree = true).assertIsDisplayed().performClick()
            val homeSettings = hasTestTag("today.settings") and hasClickAction()
            compose.waitUntil(15_000) {
                compose.onAllNodes(
                    profileClose,
                    useUnmergedTree = true
                ).fetchSemanticsNodes().isEmpty() &&
                    compose.onAllNodes(
                        homeSettings,
                        useUnmergedTree = true
                    ).fetchSemanticsNodes().size ==
                    1
            }
            compose.onNode(
                homeSettings,
                useUnmergedTree = true
            ).assertIsDisplayed().assertIsEnabled().performClick()
            compose.onNodeWithTag("profile.settings").performScrollTo().performClick()
            compose.onNodeWithTag("settings.row.appLanguage").assertExists()
            val restartedBack = compose.onNodeWithTag(
                "profile.settings.back"
            ).fetchSemanticsNode().boundsInRoot
            assertTrue(
                restartedBack.center.x < compose.onRoot().fetchSemanticsNode().boundsInRoot.center.x
            )
            capture("english-recreated")
            assertTrue(
                app.preferences.preferences.value.translationLocale == original.translationLocale
            )
        } finally {
            compose.runOnUiThread {
                app.preferences.setUILocale(original.uiLocale)
                app.settings.setOnboardingCompleted(onboarded)
            }
        }
    }

    @Test fun openingLanguageSettingsRevealsSavedSelectionWithoutChangingIt() {
        val app = compose.activity.application as HadithlyApplication
        assertTrue(!app.isSignedIn())
        val original = app.preferences.preferences.value
        val onboarded = app.settings.onboardingCompleted.value
        try {
            compose.runOnUiThread {
                app.settings.setOnboardingCompleted(true)
                app.preferences.setUILocale("en")
                app.preferences.setTranslationLocale("bn")
            }
            compose.onNodeWithTag("today.settings").performClick()
            compose.onNodeWithTag("profile.settings").performScrollTo().performClick()
            compose.onNodeWithTag("settings.row.hadithTranslation").performClick()
            compose.onNodeWithTag("settings.language.bn").assertIsDisplayed().assertIsSelected()
            compose.runOnIdle {
                assertTrue(app.preferences.preferences.value.translationLocale == "bn")
                assertTrue(app.preferences.preferences.value.uiLocale == "en")
            }
            capture("selected-on-open")
            compose.runOnUiThread { compose.activity.onBackPressedDispatcher.onBackPressed() }
            compose.onNodeWithTag("settings.row.hadithTranslation").performClick()
            compose.onNodeWithTag("settings.language.bn").assertIsDisplayed().assertIsSelected()
        } finally {
            compose.runOnUiThread {
                app.preferences.setUILocale(original.uiLocale)
                app.preferences.setTranslationLocale(original.translationLocale)
                app.settings.setOnboardingCompleted(onboarded)
            }
        }
    }

    private fun capture(name: String) {
        val instrumentation = androidx.test.platform.app.InstrumentationRegistry.getInstrumentation()
        val file = java.io.File(
            instrumentation.targetContext.getExternalFilesDir(null),
            "a5-language-$name.png"
        )
        java.io.FileOutputStream(file).use {
            compose.onRoot().captureToImage().asAndroidBitmap().compress(
                android.graphics.Bitmap.CompressFormat.PNG,
                100,
                it
            )
        }
        val transfer = instrumentation.uiAutomation.executeShellCommand(
            "cp ${file.absolutePath} /data/local/tmp/${file.name}"
        )
        java.io.FileInputStream(transfer.fileDescriptor).use { it.readBytes() }
        transfer.close()
    }
}
