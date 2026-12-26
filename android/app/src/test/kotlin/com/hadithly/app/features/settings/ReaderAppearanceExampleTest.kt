package com.hadithly.app.features.settings

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Test

class ReaderAppearanceExampleTest {
    // Synthetic parser inputs only; never bundled or rendered in the product.
    private val fixture = """
        {"canonicalId":"fawaz-fc6ca3ef2fb5a723054895cc3fad084a6ab4cffff26cf392963648c6c4ae088b","collectionSlug":"fawaz-ara-bukhari","hadithNumber":1,
        "arabic":"test-only","source":{"publisher":"Fawaz Hadith API","edition":"test-only","url":"https://example.invalid","licenseScope":"test-only"},
        "translations":{"en":{"kind":"source","text":"source-test","publisher":"Fawaz Hadith API","url":"https://example.invalid/fawaz"},
        "ru":{"kind":"source","text":"source-test","publisher":"Isnad.link (via Fawaz Hadith API)","url":"https://example.invalid/isnad"},
        "kk":{"kind":"ai","text":"AI-test"},"es":{"kind":"source","text":"missing-attribution"}}}
    """.trimIndent()

    @Test fun exactLocaleAndAttributionWithoutFallback() {
        val example = requireNotNull(ReaderAppearanceExample.parse(fixture))
        assertEquals("F", example.translation("en")?.sourceMarker)
        assertEquals("F", example.translation("ru")?.sourceMarker)
        assertEquals("AI", example.translation("kk")?.sourceMarker)
        assertNull(example.translation("es"))
        assertNull(example.translation("en-US"))
        assertNull(example.translation("pt-BR"))
    }

    @Test fun unrelatedOrWrongRecordIsNeverRendered() {
        assertNull(ReaderAppearanceExample.parse(fixture.replace("fawaz-ara-bukhari", "other")))
        assertNull(
            ReaderAppearanceExample.parse(
                fixture.replace("\"hadithNumber\":1", "\"hadithNumber\":2")
            )
        )
        assertNull(
            ReaderAppearanceExample.parse(
                fixture.replace(
                    "fawaz-fc6ca3ef2fb5a723054895cc3fad084a6ab4cffff26cf392963648c6c4ae088b",
                    "unverified-id"
                )
            )
        )
    }

    @Test fun ownerLocalAssetHasAllExactLocalesWhenPresent() {
        val file = java.io.File("src/debug/assets/reader_appearance_bukhari.json")
        org.junit.Assume.assumeTrue(
            "Owner-only QA asset not available in public source builds",
            file.isFile
        )
        val record = requireNotNull(ReaderAppearanceExample.parse(file.readText()))
        val expected =
            setOf(
                "ar", "bn", "de", "en", "es", "es-419", "fr", "hi", "id", "it", "ja", "kk",
                "ko",
                "ky",
                "ms",
                "nl",
                "pt-BR",
                "pt-PT",
                "ru",
                "sw",
                "tg",
                "tk",
                "tr",
                "uk",
                "ur",
                "uz",
                "yue-Hant",
                "zh-Hans"
            )
        assertEquals(expected, record.translations.keys)
        expected.forEach { assertNotNull(record.translation(it)) }
        assertEquals(8, record.translations.values.count { it.kind == "source" })
        assertEquals(20, record.translations.values.count { it.kind == "ai" })
        assertEquals("F", record.translation("ru")?.sourceMarker)
        assertEquals("AI", record.translation("kk")?.sourceMarker)
    }
}
