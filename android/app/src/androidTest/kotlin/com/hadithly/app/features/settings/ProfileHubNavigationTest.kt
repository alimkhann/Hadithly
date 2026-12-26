package com.hadithly.app.features.settings

import android.graphics.Bitmap
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotDisplayed
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performImeAction
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToIndex
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipe
import androidx.compose.ui.test.swipeLeft
import androidx.compose.ui.test.swipeRight
import androidx.compose.ui.test.swipeUp
import androidx.test.platform.app.InstrumentationRegistry
import com.hadithly.app.HadithlyApplication
import com.hadithly.app.MainActivity
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class ProfileHubNavigationTest {
    @get:Rule val compose = createAndroidComposeRule<MainActivity>()

    @Test fun profileZoomReturnsToTheSameScrolledHomeAvatarWithoutDuplicateProfile() {
        val app = compose.activity.application as HadithlyApplication
        assertFalse(app.isSignedIn())
        val oldOnboarded = app.settings.onboardingCompleted.value
        val oldLocale = app.preferences.preferences.value.uiLocale
        try {
            compose.runOnIdle {
                app.settings.setOnboardingCompleted(true)
                app.preferences.setUILocale("en")
            }
            val avatar = compose.onNodeWithTag("today.settings")
            val top = avatar.fetchSemanticsNode().boundsInRoot.top
            compose.onNodeWithTag("tabs.viewport").performTouchInput {
                val start = Offset(width * .12f, height * .30f)
                swipe(start, start - Offset(0f, 76f), durationMillis = 450)
            }
            val before = avatar.fetchSemanticsNode().boundsInRoot
            assertTrue(before.top < top - 2f)
            avatar.performClick()
            compose.onNodeWithTag("settings.signin").assertIsDisplayed()
            compose.onNodeWithTag("settings.root.back").performClick()
            avatar.assertIsDisplayed()
            val after = avatar.fetchSemanticsNode().boundsInRoot
            assertEquals(before.top, after.top, 2f)
            assertEquals(before.left, after.left, 2f)
            compose.onNodeWithTag("settings.root.back").assertDoesNotExist()
            // Reopen through the same avatar and close using system Back.
            avatar.performClick()
            compose.onNodeWithTag("settings.signin").assertIsDisplayed()
            compose.runOnUiThread { compose.activity.onBackPressedDispatcher.onBackPressed() }
            avatar.assertIsDisplayed()
            assertEquals(before.top, avatar.fetchSemanticsNode().boundsInRoot.top, 2f)
            compose.onNodeWithTag("settings.root.back").assertDoesNotExist()
        } finally {
            compose.runOnIdle {
                app.settings.setOnboardingCompleted(oldOnboarded)
                app.preferences.setUILocale(oldLocale)
            }
        }
    }

    @Test fun profileScrollsUnderStatusEdgeAndKeepsCloseFixed() {
        val app = compose.activity.application as HadithlyApplication
        assertFalse(app.isSignedIn())
        val oldOnboarded = app.settings.onboardingCompleted.value
        val oldLocale = app.preferences.preferences.value.uiLocale
        try {
            compose.runOnIdle {
                app.settings.setOnboardingCompleted(true)
                app.preferences.setUILocale("en")
            }
            compose.onNodeWithTag("today.settings").performClick()
            val signIn = compose.onNodeWithTag("settings.signin").assertIsDisplayed()
            val close = compose.onNodeWithTag("settings.root.back").assertIsDisplayed()
            val signInTop = signIn.fetchSemanticsNode().boundsInRoot.top
            val closeFrame = close.fetchSemanticsNode().boundsInRoot
            capture("status-edge-at-rest")
            compose.onNodeWithTag("profile.hubScroll").performTouchInput { swipeUp() }
            val scrolledSignIn = compose.onAllNodesWithTag(
                "settings.signin"
            ).fetchSemanticsNodes().firstOrNull()
            assertTrue(scrolledSignIn == null || scrolledSignIn.boundsInRoot.top < signInTop - 2f)
            assertEquals(closeFrame, close.fetchSemanticsNode().boundsInRoot)
            capture("status-edge-scrolled")
            close.performClick()
            compose.onNodeWithTag("today.settings").assertIsDisplayed()
        } finally {
            compose.runOnIdle {
                app.settings.setOnboardingCompleted(oldOnboarded)
                app.preferences.setUILocale(oldLocale)
            }
        }
    }

    @Test fun guestProfileSeparatesSettingsAndWidgetGallery() {
        val app = compose.activity.application as HadithlyApplication
        assertFalse(app.isSignedIn())
        val oldOnboarded = app.settings.onboardingCompleted.value
        val oldHaptics = app.settings.hapticsEnabled.value
        val oldLabels = app.settings.showTabLabels.value
        val oldLocale = app.preferences.preferences.value.uiLocale
        try {
            compose.runOnUiThread {
                app.settings.setOnboardingCompleted(true)
                app.preferences.setUILocale("en")
            }
            compose.onNodeWithTag("today.settings").performClick()
            compose.onNodeWithTag("settings.signin").assertIsDisplayed()
            capture("profile")
            compose.onNodeWithTag("profile.goals").assertDoesNotExist()
            compose.onNodeWithTag("settings.row.activity").assertDoesNotExist()
            compose.onNodeWithTag("settings.row.subscription").performScrollTo().assertIsDisplayed()
            compose.onNodeWithTag("settings.row.notifications").assertDoesNotExist()
            compose.onNodeWithTag("profile.appIcon").performScrollTo().performClick()
            val icon = LauncherIconController(compose.activity).current()
            compose.onNodeWithTag("appIcon.carousel").assertIsDisplayed()
            if (icon != null) compose.onNodeWithTag("appIcon.apply").assertDoesNotExist()
            capture("icon")
            // Swipe the phone above the actual carousel; this used to be a dead region.
            compose.onNodeWithTag("appIcon.previewSwipe").performTouchInput {
                val y = height * .12f
                val left = Offset(width * .25f, y)
                val right = Offset(width * .75f, y)
                if (icon == LauncherIcon.entries.last()) swipe(left, right) else swipe(right, left)
            }
            compose.onNodeWithTag("appIcon.upgrade").assertIsDisplayed().assertIsEnabled()
            compose.onNodeWithTag("appIcon.apply").assertDoesNotExist()
            capture("icon-alternate")
            assertEquals(icon, LauncherIconController(compose.activity).current())
            compose.runOnUiThread { compose.activity.onBackPressedDispatcher.onBackPressed() }
            compose.onNodeWithTag("profile.widgets").performScrollTo().performClick()
            compose.onNodeWithTag("profile.widget.preview.0").assertIsDisplayed()
            capture("widgets")
            compose.onNodeWithTag("profile.widgets.close").performClick()
            compose.onNodeWithTag("profile.settings").performScrollTo().performClick()
            compose.onNodeWithTag("settings.row.appLanguage").performScrollTo().assertIsDisplayed()
            capture("settings")
            val heading = compose.onNodeWithTag("settings.pageHeading")
            heading.assertIsDisplayed()
            repeat(2) {
                compose.onNodeWithTag("settings.pageScroll").performTouchInput { swipeUp() }
            }
            heading.assertIsNotDisplayed()
            compose.onNodeWithTag("profile.settings.back").assertIsDisplayed()
            compose.onNodeWithTag("settings.row.offlineStorage").performScrollTo().performClick()
            heading.assertIsDisplayed()
            val offlineBack = compose.onNodeWithTag("settings.destination.back")
            val backBounds = offlineBack.fetchSemanticsNode().boundsInRoot
            compose.onNodeWithTag("settings.pageScroll").performScrollToIndex(1)
            heading.assertIsNotDisplayed()
            offlineBack.assertIsDisplayed()
            assertEquals(backBounds, offlineBack.fetchSemanticsNode().boundsInRoot)
            offlineBack.performClick()
            compose.onNodeWithTag("settings.row.notifications").performScrollTo().performClick()
            capture("notifications")
            compose.onNodeWithTag("settings.destination.back").performClick()
            compose.onNodeWithTag("settings.signout").assertDoesNotExist()
            compose.onNodeWithTag("settings.deleteAccount").assertDoesNotExist()
            compose.onNodeWithTag("settings.row.privacyAndData").performScrollTo().performClick()
            compose.onNodeWithTag("settings.privacy.reading").performScrollTo().performClick()
            compose.onNodeWithTag("activity.tracking").assertIsDisplayed()
            compose.onNodeWithTag("activity.basicSummary").assertDoesNotExist()
            compose.onNodeWithContentDescription("Done").performClick()
            compose.onNodeWithTag("settings.deletionInfo").assertDoesNotExist()
            compose.onNodeWithTag("settings.deleteAccount").assertDoesNotExist()
            compose.onNodeWithTag("settings.destination.back").performClick()
            compose.onNodeWithTag("settings.appearance.haptics").performScrollTo().performClick()
            compose.runOnIdle { assertEquals(!oldHaptics, app.settings.hapticsEnabled.value) }
            compose.onNodeWithTag(
                "settings.appearance.showTabLabels"
            ).performScrollTo().performClick()
            compose.runOnIdle { assertEquals(!oldLabels, app.settings.showTabLabels.value) }
            compose.onNodeWithTag("settings.row.appearance").assertDoesNotExist()
            compose.onNodeWithTag("profile.settings.back").performClick()
            compose.onNodeWithTag("settings.row.appearance").performScrollTo().performClick()
            capture("appearance")
            compose.onNodeWithTag("settings.destination.back").performClick()
            compose.onNodeWithTag("settings.root.back").assertIsDisplayed().performClick()
            compose.onNodeWithTag("today.settings").assertIsDisplayed()
        } finally {
            compose.runOnUiThread {
                app.settings.setOnboardingCompleted(oldOnboarded)
                app.settings.setHapticsEnabled(oldHaptics)
                app.settings.setShowTabLabels(oldLabels)
                app.preferences.setUILocale(oldLocale)
            }
        }
    }

    @Test fun homeGoalEditorUsesFloatingSheetAndCancels() {
        val app = compose.activity.application as HadithlyApplication
        assertFalse(app.isSignedIn())
        val oldOnboarded = app.settings.onboardingCompleted.value
        val oldLocale = app.preferences.preferences.value.uiLocale
        try {
            compose.runOnIdle {
                app.settings.setOnboardingCompleted(true)
                app.preferences.setUILocale("en")
            }
            compose.onNodeWithTag("today.editReadingGoal").performScrollTo().performClick()
            compose.onNodeWithTag("floatingSheet.surface").assertIsDisplayed()
            compose.onNodeWithTag("today.saveReadingGoal").assertIsDisplayed()
            capture("goal-editor")
            compose.onNodeWithContentDescription("Cancel").performClick()
            compose.onNodeWithTag("floatingSheet.surface").assertDoesNotExist()
        } finally {
            compose.runOnIdle {
                app.settings.setOnboardingCompleted(oldOnboarded)
                app.preferences.setUILocale(oldLocale)
            }
        }
    }

    @Test fun widgetGallerySwipesRealVariantsAndPremiumPreviewNeverWritesEntitlement() {
        val app = compose.activity.application as HadithlyApplication
        assertFalse(app.isSignedIn())
        val store = com.hadithly.app.core.widgets.WidgetSnapshotStore(compose.activity)
        val oldAppearance = store.readingAppearance()
        val oldOnboarded = app.settings.onboardingCompleted.value
        val oldLocale = app.preferences.preferences.value.uiLocale
        val preview = com.hadithly.app.features.activity.LocalReadingTrendPreview(compose.activity)
        val oldPreview = preview.read()
        try {
            compose.runOnIdle {
                app.settings.setOnboardingCompleted(true)
                app.preferences.setUILocale("en")
                preview.set(com.hadithly.app.features.activity.ReadingTrendPreview.PLUS)
            }
            compose.onNodeWithTag("today.settings").performClick()
            compose.onNodeWithTag("settings.row.activity").assertDoesNotExist()
            compose.onNodeWithTag("profile.widgets").performScrollTo().performClick()
            compose.onNodeWithTag("profile.widget.preview.0").assertIsDisplayed()
            capture("widget-0-scene")
            compose.onNodeWithTag("profile.widget.appearance.WadiRum").assertDoesNotExist()
            compose.onNodeWithTag("profile.widget.upgrade").assertDoesNotExist()
            compose.onNodeWithTag("profile.widget.pin").assertIsDisplayed()
            val carousel = compose.onNodeWithTag("profile.widgets.carousel")
            for (page in 1..10) {
                carousel.performTouchInput { swipeLeft() }
                compose.onNodeWithTag("profile.widget.preview.$page").assertIsDisplayed()
                if (page >= 2) {
                    compose.onNodeWithTag("profile.widget.upgrade").assertIsDisplayed()
                    compose.onNodeWithTag("profile.widget.pinStandard").assertDoesNotExist()
                } else {
                    compose.onNodeWithTag("profile.widget.pin").assertIsDisplayed()
                }
                if (page in setOf(1, 2, 3, 4, 5, 6, 7, 8, 9, 10)) capture("widget-$page-scene")
            }
            compose.onNodeWithTag("profile.widgets.close").performClick()
            compose.runOnIdle {
                assertEquals(oldAppearance, store.readingAppearance())
                assertFalse(app.purchases.state.value.hasProEntitlement)
            }
        } finally {
            compose.runOnIdle {
                preview.set(oldPreview)
                app.settings.setOnboardingCompleted(oldOnboarded)
                app.preferences.setUILocale(oldLocale)
            }
        }
    }

    @Test fun guestAiUsageAndExplicitLocalPreviewDoNotChangeEntitlement() {
        val app = compose.activity.application as HadithlyApplication
        assertFalse(app.isSignedIn())
        check(com.hadithly.app.features.activity.localReadingTrendPreviewAllowed)
        val preview = com.hadithly.app.features.activity.LocalReadingTrendPreview(compose.activity)
        val oldPreview = preview.read()
        val oldOnboarded = app.settings.onboardingCompleted.value
        val oldLocale = app.preferences.preferences.value.uiLocale
        try {
            compose.runOnIdle {
                preview.set(com.hadithly.app.features.activity.ReadingTrendPreview.ACCOUNT)
                app.settings.setOnboardingCompleted(true)
                app.preferences.setUILocale("en")
            }
            compose.onNodeWithTag("today.settings").performClick()
            val entry = compose.onNodeWithTag("profile.aiUsage")
            entry.performScrollTo().performClick()
            compose.onNodeWithTag("aiUsage.guest").assertIsDisplayed()
            compose.onNodeWithTag("aiUsage.signIn").assertIsDisplayed()
            compose.onNodeWithTag("aiUsage.remaining").assertDoesNotExist()
            capture("ai-usage-guest")
            compose.onNodeWithTag("aiUsage.close").performClick()
            fun select(plan: String) {
                compose.onNodeWithTag("profile.settings").performScrollTo().performClick()
                compose.onNodeWithTag("debug.readingPlan.$plan").performScrollTo().performClick()
                compose.onNodeWithTag("profile.settings.back").performClick()
                entry.performScrollTo().performClick()
                compose.onNodeWithTag("aiUsage.preview").assertIsDisplayed()
                compose.onNodeWithTag("aiUsage.upgrade").assertDoesNotExist()
            }
            select("FREE")
            compose.onNodeWithTag("aiUsage.remaining").assertTextContains("5")
            compose.onNodeWithTag("aiUsage.used").assertIsDisplayed()
            capture("ai-usage-preview-free")
            compose.onNodeWithTag("aiUsage.close").performClick()
            select("PLUS")
            compose.onNodeWithTag("aiUsage.remaining").assertTextContains("100")
            compose.onNodeWithTag("aiUsage.pending").assertIsDisplayed()
            capture("ai-usage-preview-plus")
            compose.onNodeWithTag("aiUsage.close").performClick()
            compose.runOnIdle { assertFalse(app.purchases.state.value.hasProEntitlement) }
        } finally {
            compose.runOnIdle {
                preview.set(oldPreview)
                app.settings.setOnboardingCompleted(oldOnboarded)
                app.preferences.setUILocale(oldLocale)
            }
        }
    }

    @Test fun guestFeedbackEditorOpensAndDiscardsWithoutSubmitting() {
        val app = compose.activity.application as HadithlyApplication
        assertFalse(app.isSignedIn())
        check(com.hadithly.app.configuredFeedbackDestination()?.localQaKey != null) {
            "Requires the local QA feedback configuration"
        }
        val oldOnboarded = app.settings.onboardingCompleted.value
        val oldLocale = app.preferences.preferences.value.uiLocale
        try {
            compose.runOnIdle {
                app.settings.setOnboardingCompleted(true)
                app.preferences.setUILocale("en")
            }
            compose.onNodeWithTag("today.settings").performClick()
            compose.onNodeWithTag("settings.help.contact").performScrollTo().performClick()
            compose.onNodeWithTag("settings.help.faq").assertDoesNotExist()
            compose.onNodeWithTag("settings.help.email").performScrollTo().assertIsDisplayed()
            compose.onNodeWithTag("settings.row.feedback").performScrollTo().performClick()
            val subject = compose.onNodeWithTag("feedback.manual.subject")
            val manualMessage = compose.onNodeWithTag("feedback.manual.message")
            val manualSend = compose.onNodeWithTag("feedback.manual.send")
            subject.assertIsDisplayed()
            manualSend.assertIsNotEnabled()
            subject.performTextInput("Local feedback draft")
            manualSend.assertIsNotEnabled()
            manualMessage.performClick().performTextInput("Never submitted")
            manualSend.assertIsEnabled()
            compose.onNodeWithTag("feedback.dictation").assertDoesNotExist()
            compose.onNodeWithTag("feedback.consent").assertDoesNotExist()
            compose.onNodeWithTag("feedback.manual.close").performClick()
            compose.onNodeWithTag("floatingSheet.surface").assertDoesNotExist()
            compose.onNodeWithTag("settings.help.translation").performScrollTo().performClick()
            compose.onNodeWithTag(
                "feedback.translation.collection"
            ).performTextInput("Sahih al-Bukhari")
            compose.onNodeWithTag("feedback.translation.number").performTextInput("1")
            compose.onNodeWithTag(
                "feedback.manual.message"
            ).performTextInput("Unsent translation concern")
            manualSend.assertIsEnabled()
            compose.onNodeWithTag("feedback.manual.close").performClick()
            compose.onNodeWithTag("floatingSheet.surface").assertDoesNotExist()
            val entry = compose.onNodeWithTag("settings.row.betaFeedback")
            entry.performScrollTo().performClick()
            compose.onNodeWithTag("floatingSheet.surface").assertIsDisplayed()
            val message = compose.onNodeWithTag("feedback.message")
            val submit = compose.onNodeWithTag("feedback.submit")
            compose.onNodeWithTag("settings.feedback.shake").performScrollTo().assertIsDisplayed()
            submit.assertIsNotEnabled()
            message.performClick().performTextInput("Unsent local QA draft")
            message.assertTextContains("Unsent local QA draft")
            submit.assertIsDisplayed().assertIsNotEnabled()
            capture("feedback-composer")
            // The privacy decision must remain inside the same sheet; never launch voice recognition.
            compose.onNodeWithTag("feedback.dictation").performScrollTo().performClick()
            compose.onNodeWithTag("feedback.dictation.confirm").assertIsDisplayed()
            compose.onNodeWithTag("floatingSheet.surface").assertIsDisplayed()
            compose.onNodeWithTag("feedback.dictation.cancel").performClick()
            message.assertTextContains("Unsent local QA draft")
            submit.assertIsNotEnabled()
            compose.onNodeWithTag("feedback.close").performClick()
            compose.onNodeWithTag("floatingSheet.surface").assertDoesNotExist()
            entry.performScrollTo().performClick()
            submit.assertIsNotEnabled()
            compose.onNodeWithTag("feedback.consent").performScrollTo().assertIsOff()
            compose.onNodeWithTag("feedback.close").performClick()
            compose.onNodeWithTag("floatingSheet.surface").assertDoesNotExist()
        } finally {
            compose.runOnIdle {
                app.settings.setOnboardingCompleted(oldOnboarded)
                app.preferences.setUILocale(oldLocale)
            }
        }
    }

    @Test fun signedInDeletionEntriesCancelWithoutEndingSession() {
        org.junit.Assume.assumeTrue(
            InstrumentationRegistry.getArguments().getString("deletionCancelOnly") == "1"
        )
        assertTrue(com.hadithly.app.BuildConfig.CLERK_PUBLISHABLE_KEY.startsWith("pk_test_"))
        compose.waitUntil(15_000) { com.clerk.api.Clerk.isInitialized.value }
        val owner = com.hadithly.app.core.session.currentLibrarySession()
        val email = com.clerk.api.Clerk.user?.primaryEmailAddress?.emailAddress
        check(owner != null && email?.endsWith("+clerk_test@example.com") == true) {
            "Requires an already signed-in disposable Development account"
        }
        fun cancelDeletion() {
            compose.onNodeWithTag("settings.deleteAccount").performScrollTo().performClick()
            compose.onNodeWithTag("settings.confirmDeletion").assertIsDisplayed()
            compose.onNodeWithTag("settings.cancelDeletion").performClick()
            compose.onNodeWithTag("settings.confirmDeletion").assertDoesNotExist()
            compose.runOnIdle {
                assertEquals(owner, com.hadithly.app.core.session.currentLibrarySession())
            }
        }
        compose.onNodeWithTag("today.settings").performClick()
        compose.onNodeWithTag("settings.row.profile").performScrollTo().performClick()
        compose.onNodeWithTag("settings.profile.nameField").assertExists().performImeAction()
        compose.onNodeWithTag("profile.settings").performScrollTo().performClick()
        cancelDeletion()
        compose.onNodeWithTag("settings.row.privacyAndData").performScrollTo().performClick()
        cancelDeletion()
        compose.onNodeWithTag("settings.export").assertExists()
    }

    private fun capture(name: String) {
        compose.waitForIdle()
        Thread.sleep(350)
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val file =
            File(instrumentation.targetContext.getExternalFilesDir(null), "profile-ahead-$name.png")
        instrumentation.uiAutomation.takeScreenshot().let { bitmap ->
            file.outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
            bitmap.recycle()
        }
    }
}
