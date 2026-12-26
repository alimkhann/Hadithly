package com.hadithly.app.core.settings

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import java.util.UUID
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class OnboardingNotificationSettingsTest {
    @Test fun goalReminderDefaultsOnWithoutSavingOrOverridingOptOutOnOnboardingGrant() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val name = "goal-reminder-fixture-${UUID.randomUUID()}"
        val prefs = context.getSharedPreferences(name, Context.MODE_PRIVATE)
        try {
            val settings = AppSettings(prefs)
            assertTrue(settings.goalReminder.value.enabled)
            assertFalse(prefs.contains(GoalReminderPreferences.ENABLED))
            assertFalse(settings.goalReminder.value.smart)
            settings.setGoalReminder(
                GoalReminderPreferences(enabled = false, time = "18:15", smart = true)
            )
            settings.finishOnboarding()
            settings.consumeOnboardingNotificationPrompt(null)
            settings.recordOnboardingNotificationGrant()
            assertEquals(
                GoalReminderPreferences(enabled = false, time = "18:15", smart = true),
                AppSettings(prefs).goalReminder.value
            )
        } finally {
            prefs.edit().clear().commit()
            context.deleteSharedPreferences(name)
        }
    }

    @Test fun hapticPreferenceDefaultsOnAndGatesLiveFeedbackWithoutBypassingTheSystem() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val name = "haptic-fixture-${UUID.randomUUID()}"
        val prefs = context.getSharedPreferences(name, Context.MODE_PRIVATE)
        try {
            val settings = AppSettings(prefs)
            assertTrue(settings.hapticsEnabled.value)
            var dispatchCount = 0
            fun dispatch(): Boolean = AppHaptics.performIfEnabled(prefs) {
                dispatchCount++
                true
            }
            assertTrue(dispatch())
            settings.setHapticsEnabled(false)
            assertFalse(AppSettings(prefs).hapticsEnabled.value)
            assertFalse(dispatch())
            assertEquals(1, dispatchCount)
            settings.setHapticsEnabled(true)
            assertTrue(dispatch())
            assertEquals(2, dispatchCount)
            assertFalse(AppHaptics.performIfEnabled(prefs) { false })
            assertFalse(settings.showTabLabels.value)
        } finally {
            prefs.edit().clear().commit()
            context.deleteSharedPreferences(name)
        }
    }

    @Test fun tabLabelsDefaultOffAndPersistIndependentlyOfOnboarding() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val name = "tab-labels-fixture-${UUID.randomUUID()}"
        val prefs = context.getSharedPreferences(name, Context.MODE_PRIVATE)
        try {
            val settings = AppSettings(prefs)
            assertFalse(settings.showTabLabels.value)
            settings.setShowTabLabels(true)
            assertTrue(settings.showTabLabels.value)
            assertTrue(AppSettings(prefs).showTabLabels.value)
            assertFalse(AppSettings(prefs).onboardingCompleted.value)
            settings.setShowTabLabels(false)
            assertFalse(AppSettings(prefs).showTabLabels.value)
        } finally {
            prefs.edit().clear().commit()
            context.deleteSharedPreferences(name)
        }
    }

    @Test fun freshCompletionArmsOnceAndGuestGrantRemainsWithFirstAccount() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val name = "notification-fixture-${UUID.randomUUID()}"
        val prefs = context.getSharedPreferences(name, Context.MODE_PRIVATE)
        try {
            prefs.edit().putBoolean("onboarding.completed", true).commit()
            val existing = AppSettings(prefs)
            assertFalse(existing.onboardingNotificationPromptPending.value)
            prefs.edit().clear().commit()
            val fresh = AppSettings(prefs)
            fresh.finishOnboarding()
            assertTrue(AppSettings(prefs).onboardingNotificationPromptPending.value)
            fresh.consumeOnboardingNotificationPrompt(null)
            fresh.finishOnboarding()
            assertFalse(AppSettings(prefs).onboardingNotificationPromptPending.value)
            fresh.recordOnboardingNotificationGrant()
            assertFalse(AppSettings(prefs).onboardingNotificationPromptPending.value)
            assertTrue(AppSettings(prefs).claimOnboardingNotificationGrant("user-a"))
            assertFalse(AppSettings(prefs).claimOnboardingNotificationGrant("user-b"))
            assertTrue(AppSettings(prefs).claimOnboardingNotificationGrant("user-a"))
            fresh.clearOnboardingNotificationGrant()
            assertFalse(AppSettings(prefs).claimOnboardingNotificationGrant("user-a"))
            prefs.edit().clear().commit()
            val denied = AppSettings(prefs)
            denied.finishOnboarding()
            denied.consumeOnboardingNotificationPrompt(null)
            denied.clearOnboardingPromptOwner()
            assertFalse(AppSettings(prefs).onboardingNotificationPromptPending.value)
            assertFalse(AppSettings(prefs).claimOnboardingNotificationGrant("user-a"))
        } finally {
            prefs.edit().clear().commit()
            context.deleteSharedPreferences(name)
        }
    }

    @Test fun telemetryPromptIsOnlyArmedByGenuineCompletionAndConsumedOnce() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val prefs = context.getSharedPreferences(
            "telemetry-prompt-" + java.util.UUID.randomUUID(),
            Context.MODE_PRIVATE
        )
        try {
            val synthetic = AppSettings(prefs)
            synthetic.setOnboardingCompleted(true)
            assertFalse(synthetic.telemetryPromptPending.value)
            synthetic.setOnboardingCompleted(false)
            val fresh = AppSettings(prefs)
            fresh.finishOnboarding(promptPending = false, telemetryPending = true)
            assertTrue(AppSettings(prefs).telemetryPromptPending.value)
            assertTrue(fresh.consumeTelemetryPrompt())
            assertFalse(fresh.consumeTelemetryPrompt())
            assertFalse(AppSettings(prefs).telemetryPromptPending.value)
            fresh.setOnboardingCompleted(false)
            fresh.finishOnboarding(promptPending = false, telemetryPending = true)
            assertFalse(fresh.telemetryPromptPending.value)
        } finally {
            prefs.edit().clear().commit()
        }
    }
}
