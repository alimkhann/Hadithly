package com.hadithly.app.features.onboarding

import java.util.Locale
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PreviewLanguagePolicyTest {
    @Test fun centralAsianCountryOverridesAndWebsiteVariants() {
        for ((country, main) in mapOf(
            "KZ" to "kk",
            "KG" to "ky",
            "UZ" to "uz",
            "TJ" to "tg",
            "TM" to "tk"
        )) {
            assertEquals(
                listOf(main, "ru", "en"),
                PreviewLanguagePolicy.suggestions(listOf("en-US"), country)
            )
        }
        assertEquals(
            listOf("fr", "de", "en"),
            PreviewLanguagePolicy.suggestions(listOf("fr-FR"), "DE")
        )
        assertEquals("es", PreviewLanguagePolicy.preferred(listOf("es-ES")))
        assertEquals("es-419", PreviewLanguagePolicy.preferred(listOf("es-MX")))
        assertEquals("pt-PT", PreviewLanguagePolicy.preferred(listOf("pt")))
        assertEquals("pt-BR", PreviewLanguagePolicy.preferred(listOf("pt-BR")))
        assertEquals("yue-Hant", PreviewLanguagePolicy.preferred(listOf("zh-Hant-HK")))
    }

    @Test fun releasedPickersKeepWebsitePinnedOrderWithoutWideningAvailability() {
        val available = com.hadithly.app.core.data.SupportedLanguages.all.map { it.first }.toSet()
        for (country in listOf("KZ", "KG", "UZ", "TJ", "TM", "US", "HK")) {
            val hints = PreviewLanguagePolicy.suggestions(listOf("en-US"), country)
            val order = PreviewLanguagePolicy.releasedOrder(hints).map { it.first }
            assertEquals(available, order.toSet())
            assertEquals(
                hints.filter {
                    it in available
                },
                order.take(hints.count { it in available })
            )
        }
    }

    @Test fun catalogSearchUsesNativeEnglishAndCountryAliasesAndKeepsPinnedOrder() {
        val options = PreviewLanguagePolicy.ordered(listOf("kk", "ru", "en"))
        assertEquals(28, options.size)
        assertEquals(listOf("kk", "ru", "en"), options.take(3).map { it.code })
        assertEquals(
            "yue-Hant",
            PreviewLanguagePolicy.matching("Cantonese", options, Locale.ENGLISH).single().code
        )
        assertEquals(
            "yue-Hant",
            PreviewLanguagePolicy.matching("澳門", options, Locale.ENGLISH).single().code
        )
        assertEquals(
            "kk",
            PreviewLanguagePolicy.matching("Қаз", options, Locale.ENGLISH).single().code
        )
        assertTrue(
            PreviewLanguagePolicy.matching("unfindable-xyz", options, Locale.ENGLISH).isEmpty()
        )
    }

    @Test fun requestDictionaryRejectsAlreadyOfferedAndSupportsRealLanguages() {
        assertEquals(601, PreviewLanguagePolicy.requestCodes.size)
        assertTrue("tt" in PreviewLanguagePolicy.requestCodes)
        assertEquals("tt", PreviewLanguagePolicy.requestOptions("tt", Locale.ENGLISH).first().code)
        assertTrue(
            PreviewLanguagePolicy.requestOptions("Tatar", Locale.ENGLISH).any {
                it.code ==
                    "tt"
            }
        )
        assertFalse(
            PreviewLanguagePolicy.requestOptions("", Locale.ENGLISH).any {
                it.code in
                    setOf("en", "es", "pt", "tg", "yue")
            }
        )
    }

    @Test fun hostedLanguageRequestsRequireExplicitTrustedOrigin() {
        val valid = "https://deployment.convex.cloud"
        assertTrue(PreviewLanguageRequests.hostedAvailable(valid, true))
        assertFalse(PreviewLanguageRequests.hostedAvailable(valid, false))
        for (invalid in listOf(
            "",
            "http://deployment.convex.cloud",
            "https://deployment.convex.cloud.evil.example",
            "https://example.invalid",
            "https://deployment.convex.cloud:443",
            "https://deployment.convex.cloud/path",
            "https://user@deployment.convex.cloud",
            "https://deployment.convex.cloud?x=1"
        )) {
            assertFalse(invalid, PreviewLanguageRequests.hostedAvailable(invalid, true))
        }
    }

    @Test fun selectedLanguageHasMatchedNativeCopy() {
        assertEquals("Поиск", PreviewOnboardingCopy.get("Search", "ru"))
        assertEquals("Іздеу", PreviewOnboardingCopy.get("Search", "kk"))
        assertEquals("Buscar", PreviewOnboardingCopy.get("Search", "es-419"))
    }
}
