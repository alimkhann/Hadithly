package com.hadithly.app.features.settings

import com.hadithly.app.core.offline.LayeredTranslationOption
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class OfflineCollectionChoiceTest {
    private val english =
        LayeredTranslationOption("en", "a".repeat(64), "Sunnah.now", "en-edition", "1", 7561, true)
    private val russian =
        LayeredTranslationOption("ru", "b".repeat(64), "Fawaz", "ru-edition", "1", 2668, true)

    @Test fun unavailablePreferredLanguageNeverSelectsAnotherLocale() {
        assertNull(preferredOfflineTranslation(listOf(english), "ru"))
        assertNull(preferredOfflineTranslation(listOf(russian), "kk"))
        assertNull(preferredOfflineTranslation(emptyList(), "ru"))
        assertEquals(russian, preferredOfflineTranslation(listOf(russian), "ru"))
        assertNull(preferredOfflineTranslation(listOf(russian.copy(passageCount = 0)), "ru"))
    }

    @Test fun choicesRespectVerifiedDefaultAndReportPartialCount() {
        val alternative = russian.copy(
            manifestDigest = "c".repeat(64),
            isDefault = false,
            passageCount = 3000
        )
        assertEquals(
            2668,
            preferredOfflineTranslation(listOf(alternative, russian), "ru")?.passageCount
        )
        assertEquals(
            alternative,
            preferredOfflineTranslation(listOf(russian.copy(isDefault = false), alternative), "ru")
        )
    }
}
