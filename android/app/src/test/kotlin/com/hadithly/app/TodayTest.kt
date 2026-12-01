package com.hadithly.app

import com.hadithly.app.features.today.TodayContentPolicy
import com.hadithly.app.features.main.shouldRequestOnboardingNotifications
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class TodayTest {
    @Test fun `onboarding notifications wait for uncovered today`() {
        assertTrue(shouldRequestOnboardingNotifications(true, true, false))
        assertFalse(shouldRequestOnboardingNotifications(false, true, false))
        assertFalse(shouldRequestOnboardingNotifications(true, false, false))
        assertFalse(shouldRequestOnboardingNotifications(true, true, true))
    }

    @Test fun `legacy character heuristic classifies short strings`() {
        assertFalse(TodayContentPolicy.needsCollapsedPreview("نص قصير", "Short translation"))
    }

    @Test fun `legacy character heuristic classifies long strings`() {
        assertTrue(TodayContentPolicy.needsCollapsedPreview(
            "نص ".repeat(300),
            "translation ".repeat(300),
        ))
    }
}
