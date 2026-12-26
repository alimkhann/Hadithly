package com.hadithly.app.features.onboarding

/** Preserve the user's progress through an older incomplete onboarding. An old combined
 * goal is resumed at Daily, so no weekly goal is silently opted into. */
internal fun resumedOnboardingChapter(
    savedRoute: String?,
    legacyChapter: String? = null,
    legacyStep: Int = 0
): PreviewChapter {
    PreviewChapter.entries.firstOrNull { it.name == savedRoute }?.let { return it }
    return when (
        legacyChapter ?: when (legacyStep) {
            1 -> "Language"
            2 -> "Reading"
            3 -> "Account"
            else -> "Welcome"
        }
    ) {
        "Language" -> PreviewChapter.Language
        "Theme" -> PreviewChapter.Theme
        "Reading" -> PreviewChapter.Reading
        "Goal" -> PreviewChapter.Daily
        "Reminder" -> PreviewChapter.Reminder
        "Account" -> PreviewChapter.Account
        else -> PreviewChapter.Welcome
    }
}

internal fun migrateLegacyOnboardingViews(mask: Int): Set<PreviewChapter> = listOf(
    PreviewChapter.Welcome,
    PreviewChapter.Language,
    PreviewChapter.Theme,
    PreviewChapter.Reading,
    PreviewChapter.Daily,
    PreviewChapter.Reminder,
    PreviewChapter.Account
)
    .mapIndexedNotNull { index, chapter -> chapter.takeIf { (mask and (1 shl index)) != 0 } }
    .toSet()
