package com.hadithly.app

import com.hadithly.app.core.preferences.LanguageSearchIndex
import java.util.Locale
import org.junit.Assert.assertEquals
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Test

class LanguageSearchIndexTest {
    private val ranked = listOf(
        "kk" to "Қазақша",
        "ru" to "Русский",
        "en" to "English",
        "fr" to "Français",
        "pt-BR" to "Português",
        "tr" to "Türkçe",
        "uz" to "Oʻzbek"
    )
    private val index = LanguageSearchIndex(ranked, Locale.FRENCH)

    @Test fun emptyRestoresTheOriginalOrderAndUnknownDoesNotFallBackToEnglish() {
        assertSame(ranked, index.matching("  "))
        assertTrue(index.matching("zzz").isEmpty())
        assertEquals(listOf("en", "tr"), index.matching("ish").map { it.first })
    }

    @Test fun aliasesRespectNativeNamesUiLocaleEnglishAndLanguageTags() {
        for ((term, code) in listOf(
            "Қаз" to "kk", "РУС" to "ru", "anglais" to "en", "Kazakh" to "kk",
            "francais" to "fr", "pt_BR" to "pt-BR", "pt" to "pt-BR",
            "Turkce" to "tr", "O'zbek" to "uz"
        )) {
            assertEquals(term, code, index.matching(term).single().first)
        }
    }
}
