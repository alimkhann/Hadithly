package com.hadithly.app.features.onboarding

internal class FirstReadingSelection(
    preferredLanguage: String,
    arabicVisible: Boolean,
    translationVisible: Boolean
) {
    val locale = if (translationVisible) preferredLanguage else "ar"
    val showsArabic = locale == "ar" || arabicVisible
    val showsTranslation = locale != "ar"
}
