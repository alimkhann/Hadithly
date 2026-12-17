package com.hadithly.app.features.library

import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import com.hadithly.app.HadithlyApplication
import com.hadithly.app.MainActivity
import org.junit.Assert.assertFalse
import org.junit.Rule
import org.junit.Test

class LibraryTabPresentationTest {
    @get:Rule val compose = createAndroidComposeRule<MainActivity>()

    @Test fun libraryModesSurviveSwitchingTabs() {
        val app = compose.activity.application as HadithlyApplication
        val wasOnboarded = app.settings.onboardingCompleted.value
        val originalLocale = app.preferences.preferences.value.uiLocale
        compose.runOnIdle {
            app.settings.setOnboardingCompleted(true)
            app.preferences.setUILocale("en")
        }
        try {
            val library = compose.onNodeWithTag("tabs.library")
            val saved = compose.onNodeWithTag("tabs.saved")
            val toggle = compose.onNodeWithTag("library.layoutToggle")

            library.performClick().assertIsSelected()
            compose.onNodeWithContentDescription("Show Library list").assertIsDisplayed()
            toggle.performClick()
            compose.onNodeWithContentDescription("Show bookshelf").assertIsDisplayed()
            saved.performClick().assertIsSelected()
            library.performClick().assertIsSelected()
            compose.onNodeWithContentDescription("Show bookshelf").assertIsDisplayed()

            toggle.performClick()
            compose.onNodeWithTag("library.shelf").assertIsDisplayed()
            saved.performClick().assertIsSelected()
            library.performClick().assertIsSelected()
            compose.onNodeWithTag("library.shelf").assertIsDisplayed()
            toggle.performClick()
            compose.onNodeWithContentDescription("Show Library list").assertIsDisplayed()
        } finally {
            compose.runOnIdle {
                app.settings.setOnboardingCompleted(wasOnboarded)
                app.preferences.setUILocale(originalLocale)
            }
        }
    }

    @Test
    fun guestSavedLibraryActionReusesLibraryTabAndStaysOutOfNotes() {
        val app = compose.activity.application as HadithlyApplication
        val wasOnboarded = app.settings.onboardingCompleted.value
        compose.runOnIdle {
            assertFalse(app.isSignedIn())
            app.settings.setOnboardingCompleted(true)
            app.library.refresh()
        }
        try {
            val saved = compose.onNodeWithTag("tabs.saved")
            val library = compose.onNodeWithTag("tabs.library")
            val openLibrary = compose.onNodeWithTag("saved.openLibrary")
            saved.performClick().assertIsSelected()
            compose.waitUntil(10_000) {
                compose.onAllNodes(hasTestTag("saved.openLibrary"))
                    .fetchSemanticsNodes().size == 1
            }
            openLibrary.assertIsDisplayed().performClick()
            library.assertIsSelected()
            compose.onNodeWithTag("library.layoutToggle").assertIsDisplayed()

            saved.performClick().assertIsSelected()
            openLibrary.assertIsDisplayed()
            compose.onNodeWithTag("saved.filter.trigger").performClick()
            compose.onNodeWithTag("saved.filter.notes").performClick()
            openLibrary.assertDoesNotExist()
            saved.assertIsSelected()
            assertFalse(app.isSignedIn())
        } finally {
            compose.runOnIdle { app.settings.setOnboardingCompleted(wasOnboarded) }
        }
    }
}
