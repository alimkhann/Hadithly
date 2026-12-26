package com.hadithly.app.features.onboarding

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ModernOnboardingResumeTest {
    @Test fun preservesLegacyProgressWithoutChoosingGoalForReader() {
        assertEquals(PreviewChapter.Welcome, resumedOnboardingChapter(null))
        assertEquals(PreviewChapter.Language, resumedOnboardingChapter(null, legacyStep = 1))
        assertEquals(PreviewChapter.Reading, resumedOnboardingChapter(null, legacyStep = 2))
        assertEquals(PreviewChapter.Theme, resumedOnboardingChapter(null, legacyChapter = "Theme"))
        assertEquals(PreviewChapter.Daily, resumedOnboardingChapter(null, legacyChapter = "Goal"))
        assertEquals(
            PreviewChapter.Reminder,
            resumedOnboardingChapter(null, legacyChapter = "Reminder")
        )
        assertEquals(PreviewChapter.Account, resumedOnboardingChapter(null, legacyStep = 3))
        assertEquals(
            PreviewChapter.Weekly,
            resumedOnboardingChapter("Weekly", legacyChapter = "Goal")
        )
    }

    @Test fun tracksTenModernRoutesAndMigratesOnlyVisitedLegacyViews() {
        assertEquals(
            listOf(
                "Welcome", "Language", "Intent", "Source", "Theme", "Reading",
                "Daily", "Weekly", "Reminder", "Account"
            ),
            PreviewChapter.entries.map { it.name }
        )
        assertEquals(
            setOf(PreviewChapter.Welcome, PreviewChapter.Language, PreviewChapter.Daily),
            migrateLegacyOnboardingViews(1 or 2 or 16)
        )
        assertFalse(migrateLegacyOnboardingViews(127).contains(PreviewChapter.Weekly))
        assertFalse(migrateLegacyOnboardingViews(127).contains(PreviewChapter.Source))
    }

    @Test fun requestCompletionRequiresExplicitServerResult() {
        assertTrue(PreviewLanguageRequests.requestResult("accepted").complete)
        assertTrue(PreviewLanguageRequests.requestResult("duplicate").complete)
        assertTrue(PreviewLanguageRequests.requestResult("onboardingComplete").complete)
        for (status in listOf(null, "offered", "disabled", "invalid", "limited", "unexpected")) {
            assertFalse(PreviewLanguageRequests.requestResult(status).complete)
        }
    }
}
