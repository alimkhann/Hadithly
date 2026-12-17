package com.hadithly.app

import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.test.platform.app.InstrumentationRegistry
import com.hadithly.app.core.theme.HadithlyTheme
import com.hadithly.app.features.onboarding.orderedLanguages
import org.junit.Rule
import org.junit.Test
import org.junit.Assert.*
import org.junit.Assume.assumeTrue
import java.io.File

class OnboardingLA2Test {
    @get:Rule val compose = createAndroidComposeRule<MainActivity>()
    @Test fun languageRoundTripRestoresEnglishRowAndBackAlignment() {
        val app = compose.activity.application as HadithlyApplication
        val prefs = compose.activity.getSharedPreferences("onboarding", 0)
        val old = prefs.all
        val original = app.preferences.preferences.value
        val completed = app.settings.onboardingCompleted.value
        try {
            compose.runOnIdle {
                prefs.edit().clear().commit()
                app.preferences.setUILocale("en")
                app.preferences.setTranslationLocale("ru")
                app.settings.setOnboardingCompleted(false)
            }
            compose.onNodeWithTag("onboarding.getStarted").performClick()
            val englishX = compose.onNodeWithText("English", useUnmergedTree = true).fetchSemanticsNode().boundsInRoot.left
            val backX = compose.onNodeWithTag("onboarding.back").fetchSemanticsNode().boundsInRoot.center.x
            val center = compose.onRoot().fetchSemanticsNode().boundsInRoot.center.x
            compose.onNodeWithTag("onboarding.language.search").performTextInput("Қаз")
            compose.onNodeWithTag("onboarding.language.kk").assertIsDisplayed()
            compose.onNodeWithTag("onboarding.dial").assertDoesNotExist()
            assertEquals("en", app.preferences.preferences.value.uiLocale)
            compose.onNodeWithTag("onboarding.language.kk").performClick()
            compose.onNodeWithTag("onboarding.language.search").assertIsDisplayed()
            assertEquals("kk", app.preferences.preferences.value.uiLocale)
            assertEquals("ru", app.preferences.preferences.value.translationLocale)
            compose.onNodeWithTag("onboarding.language.search").performTextInput("en")
            compose.onNodeWithTag("onboarding.language.en").performClick()
            val options = orderedLanguages()
            val usesDial = compose.onNodeWithTag("onboarding.dial").isDisplayed()
            val picker = compose.onNodeWithTag(
                if (usesDial) "onboarding.dial" else "onboarding.language.list"
            )
            val start = if (usesDial) options.size else 0
            for (name in listOf("العربية", "اردو")) {
                val target = options.indexOfFirst { it.second == name }
                picker.performScrollToIndex(start + target)
                compose.onNodeWithText(name).performClick()
                assertTrue(
                    compose.onNodeWithTag(
                        "onboarding.back"
                    ).fetchSemanticsNode().boundsInRoot.center.x >
                        center
                )
                picker.performScrollToIndex(
                    start + options.indexOfFirst {
                        it.first == "en"
                    }
                )
                compose.onNodeWithText("English").performClick()
                assertEquals(englishX, compose.onNodeWithText("English", useUnmergedTree = true).fetchSemanticsNode().boundsInRoot.left, 1f)
                assertEquals(backX, compose.onNodeWithTag("onboarding.back").fetchSemanticsNode().boundsInRoot.center.x, 1f)
            }
        } finally {
            compose.runOnIdle {
                app.preferences.setUILocale(original.uiLocale)
                app.preferences.setTranslationLocale(original.translationLocale)
                app.settings.setOnboardingCompleted(completed)
                val edit = prefs.edit().clear()
                old.forEach { (key, value) -> when (value) { is Int -> edit.putInt(key, value); is String -> edit.putString(key, value); is Boolean -> edit.putBoolean(key, value) } }
                edit.commit()
            }
        }
    }

    @Test fun unavailableReadingLanguageCanRecoverWithoutChangingAppLanguage() {
        val target = InstrumentationRegistry.getInstrumentation().targetContext
        val automation = target.classLoader.loadClass("com.hadithly.app.BuildConfig")
            .getField("AUTOMATION").getBoolean(null)
        if (InstrumentationRegistry.getArguments().getString("requireWadiFixtures") == "1") {
            assertTrue(
                "Install the automation APK before running the requested Wadi fixture",
                automation
            )
        }
        assumeTrue(automation)
        val activity = compose.activity
        val app = activity.application as HadithlyApplication
        val prefs = activity.getSharedPreferences("onboarding", 0)
        val old = prefs.all
        val original = app.preferences.preferences.value
        val completed = app.settings.onboardingCompleted.value
        val fixtureExtra = activity.intent.getBooleanExtra("wadiFixtures", false)
        fun awaitTag(tag: String) {
            compose.waitUntil(5_000) {
                compose.onAllNodesWithTag(tag).fetchSemanticsNodes().isNotEmpty()
            }
        }

        try {
            compose.runOnIdle {
                activity.intent.putExtra("wadiFixtures", true)
                app.settings.setOnboardingCompleted(true)
                prefs.edit().putString("chapter", "Reading").commit()
                app.preferences.setUILocale("fr")
                app.preferences.setTranslationLocale("ru")
                app.preferences.setVisibility(arabic = true, translation = true)
            }
            compose.runOnIdle { app.settings.setOnboardingCompleted(false) }
            awaitTag("onboarding.readingUnavailable")
            compose.onNodeWithTag("onboarding.readingUnavailable")
                .performScrollTo().assertIsDisplayed()
            compose.onNodeWithTag("onboarding.visibility.translation")
                .performScrollTo().performClick()
            awaitTag("hadith.text.arabic")
            compose.onNodeWithTag("hadith.text.arabic").performScrollTo().assertIsDisplayed()
            compose.onNodeWithTag("hadith.text.translation").assertDoesNotExist()
            assertEquals("ru", app.preferences.preferences.value.translationLocale)

            compose.onNodeWithTag("onboarding.visibility.translation")
                .performScrollTo().performClick()
            awaitTag("onboarding.chooseReadingLanguage")
            compose.onNodeWithTag("onboarding.chooseReadingLanguage")
                .performScrollTo().performClick()
            compose.onNodeWithTag("onboarding.language.en").performScrollTo().performClick()
            awaitTag("hadith.text.translation")
            compose.onNodeWithTag("hadith.text.translation").performScrollTo().assertIsDisplayed()
            assertEquals("en", app.preferences.preferences.value.translationLocale)
            assertEquals("fr", app.preferences.preferences.value.uiLocale)
        } finally {
            compose.runOnIdle {
                activity.intent.putExtra("wadiFixtures", fixtureExtra)
                app.preferences.setUILocale(original.uiLocale)
                app.preferences.setTranslationLocale(original.translationLocale)
                app.preferences.setVisibility(
                    arabic = original.arabicVisible,
                    translation = original.translationVisible
                )
                val edit = prefs.edit().clear()
                old.forEach { (key, value) ->
                    when (value) {
                        is Int -> edit.putInt(key, value)
                        is String -> edit.putString(key, value)
                        is Boolean -> edit.putBoolean(key, value)
                    }
                }
                edit.commit()
                app.settings.setOnboardingCompleted(completed)
            }
        }
    }

    @Test fun realFlowLoadsDailyHadithAndOffersGuestAfterSignInEntry() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val prefs = context.getSharedPreferences("onboarding", 0)
        val old = prefs.all
        val app = context.applicationContext as HadithlyApplication
        val previouslyComplete = app.settings.onboardingCompleted.value
        try {
            prefs.edit().clear().commit()
            app.settings.setOnboardingCompleted(false)
            compose.waitForIdle()
            val welcomeCtaTop = compose.onNodeWithTag("onboarding.getStarted").fetchSemanticsNode().boundsInRoot.top
            compose.onNodeWithTag("onboarding.getStarted").assertIsDisplayed().performClick()
            val languageCtaTop = compose.onNodeWithTag("onboarding.continue").fetchSemanticsNode().boundsInRoot.top
            assertEquals(welcomeCtaTop, languageCtaTop, 1f)
            compose.onNodeWithTag("onboarding.continue").performClick()
            compose.onNodeWithTag("onboarding.scenery").assertIsDisplayed()
            compose.onNodeWithTag("onboarding.continue").performClick()
            compose.waitUntil(timeoutMillis = 30_000) {
                compose.onAllNodesWithTag("onboarding.dailyText").fetchSemanticsNodes().isNotEmpty() ||
                    compose.onAllNodesWithTag("onboarding.dailyRetry").fetchSemanticsNodes().isNotEmpty() ||
                    compose.onAllNodesWithTag("onboarding.readingUnavailable").fetchSemanticsNodes().isNotEmpty()
            }
            val dailyText = compose.onAllNodesWithTag("onboarding.dailyText").fetchSemanticsNodes().isNotEmpty()
            val demoCtaTop = compose.onNodeWithTag("onboarding.continue").fetchSemanticsNode().boundsInRoot.top
            assertEquals(languageCtaTop, demoCtaTop, 1f)
            if (dailyText) {
                compose.onNodeWithTag("onboarding.dailyText").assertIsDisplayed()
                if (compose.onAllNodesWithTag("hadith.text.translation").fetchSemanticsNodes().isNotEmpty()) {
                    compose.onNodeWithTag("hadith.text.translation").assertIsDisplayed()
                }
            }
            else if (compose.onAllNodesWithTag("onboarding.readingUnavailable").fetchSemanticsNodes().isNotEmpty()) compose.onNodeWithTag("onboarding.chooseReadingLanguage").assertIsDisplayed()
            else compose.onNodeWithTag("onboarding.dailyRetry").assertIsDisplayed()
            val directory = File(context.getExternalFilesDir(null), "LA2").apply { mkdirs() }
            compose.onRoot().captureToImage().asAndroidBitmap().let { bitmap ->
                val name = if (dailyText) "demo-daily-hadith.png" else "demo-unavailable-retry.png"
                File(directory, name).outputStream().use { bitmap.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it) }
            }
            compose.onNodeWithTag("onboarding.continue").performClick()
            compose.onNodeWithTag("onboarding.minutes").assertIsDisplayed()
            compose.onNodeWithTag("onboarding.continue").performClick()
            compose.onNodeWithTag("onboarding.allow").assertIsDisplayed()
            compose.onNodeWithTag("onboarding.notNow").performClick()
            compose.onNodeWithTag("onboarding.signIn").assertIsDisplayed().performClick()
            compose.onNodeWithTag("signin.close").performClick()
            compose.onNodeWithTag("onboarding.guest").assertIsDisplayed()
            compose.onRoot().captureToImage().asAndroidBitmap().let { bitmap -> File(directory, "account.png").outputStream().use { bitmap.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it) } }
            compose.onNodeWithTag("onboarding.guest").performClick()
            compose.runOnIdle {
                assertTrue(app.settings.onboardingCompleted.value)
                assertFalse(app.settings.onboardingNotificationPromptPending.value)
            }
            compose.waitUntil(timeoutMillis = 10_000) { compose.onAllNodesWithTag("tabs.library").fetchSemanticsNodes().isNotEmpty() }
            compose.onNodeWithTag("tabs.library").performClick()
            compose.onNodeWithTag("library.collection.bukhari").assertIsDisplayed()
        } finally {
            app.settings.setOnboardingCompleted(previouslyComplete)
            val edit = prefs.edit().clear()
            old.forEach { (key, value) -> when (value) { is Int -> edit.putInt(key, value); is String -> edit.putString(key, value); is Boolean -> edit.putBoolean(key, value) } }
            edit.commit()
        }
    }
}
