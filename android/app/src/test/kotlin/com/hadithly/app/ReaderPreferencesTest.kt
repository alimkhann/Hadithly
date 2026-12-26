package com.hadithly.app

import com.hadithly.app.core.preferences.ArabicFont
import com.hadithly.app.core.preferences.PageDirection
import com.hadithly.app.core.preferences.PreferencesException
import com.hadithly.app.core.preferences.PreferencesStore
import com.hadithly.app.core.preferences.ReaderPreferences
import com.hadithly.app.core.preferences.ReaderPreferencesValidator
import com.hadithly.app.core.preferences.ReadingDirection
import com.hadithly.app.core.preferences.toWireMap
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class ReaderPreferencesTest {
    @org.junit.Test fun ownedPreferenceReadAcceptsIntegralConvexNumbersWithoutTruncatingVersions() {
        val decoder = kotlinx.serialization.json.Json { ignoreUnknownKeys = true }
        val integer = """{"readerPreferences":{"schemaVersion":2}}"""
        val decimal = """{"readerPreferences":{"schemaVersion":2.0}}"""
        val expected = decoder.decodeFromString<com.hadithly.app.core.data.UserPreferencesResult>(integer)
        org.junit.Assert.assertEquals(expected, decoder.decodeFromString<com.hadithly.app.core.data.UserPreferencesResult>(decimal))
        for (value in listOf("2.5", "2147483648.0", "-2147483649.0")) {
            org.junit.Assert.assertThrows(kotlinx.serialization.SerializationException::class.java) {
                decoder.decodeFromString<com.hadithly.app.core.data.UserPreferencesResult>("""{"readerPreferences":{"schemaVersion":$value}}""")
            }
        }
    }

    @Test
    fun automaticTranslationDisclosureStaysOnDevice() {
        val preferences = ReaderPreferences(automaticTranslationChoice = false)
        assertFalse("automaticTranslationChoice" in preferences.toWireMap())
        val payload = Json.encodeToString(ReaderPreferences.serializer(), preferences)
        assertFalse("automaticTranslationChoice" in payload)
        val decoded = Json.decodeFromString<ReaderPreferences>(payload)
        assertEquals(null, decoded.automaticTranslationChoice)
    }

    @Test
    fun automaticTranslationDefaultsOnlyForKnownAudienceAndPreservesExplicitChoice() {
        for (choice in listOf(null, false, true)) {
            assertEquals(null, PreferencesStore.effectiveAutomaticChoice(false, choice))
        }
        assertEquals(true, PreferencesStore.effectiveAutomaticChoice(true, null))
        assertEquals(true, PreferencesStore.effectiveAutomaticChoice(true, true))
        assertEquals(false, PreferencesStore.effectiveAutomaticChoice(true, false))
    }

    @Test
    fun `defaults match the contract`() {
        val preferences = ReaderPreferences()
        assertEquals("en", preferences.uiLocale)
        assertEquals("en", preferences.translationLocale)
        assertEquals(ReadingDirection.AUTO, preferences.readingDirection)
        assertTrue(preferences.arabicVisible)
        assertTrue(preferences.translationVisible)
        assertEquals(24f, preferences.arabicFontSize)
        assertEquals(2, preferences.schemaVersion)
    }

    @Test
    fun `Arabic typography preserves explicit sizes and uses compact leading`() {
        val stored = Json.decodeFromString<ReaderPreferences>("""{"arabicFontSize":26}""")
        assertEquals(26f, stored.arabicFontSize)
        val face = com.hadithly.app.core.theme.ArabicTypefaces
        assertEquals(36.48f, face.readerLineHeight(24f).value, 0.01f)
        assertEquals(38.976f, face.readerLineHeight(24f, 20).value, 0.01f)
        assertTrue(stored.layoutProjection.contains("readerArabicStyle=2"))
    }

    @Test
    fun `validated rejects the all-hidden visibility state`() {
        val hidden = ReaderPreferences(arabicVisible = false, translationVisible = false)
        val error = assertThrows(PreferencesException.AllHiddenVisibility::class.java) {
            ReaderPreferencesValidator.validated(hidden)
        }
        assertTrue(error.message.orEmpty().startsWith("VISIBILITY_ALL_HIDDEN"))
        // Either single layer alone remains valid.
        assertTrue(ReaderPreferences(arabicVisible = true, translationVisible = false).arabicVisible)
        ReaderPreferencesValidator.validated(ReaderPreferences(arabicVisible = false, translationVisible = true))
    }

    @Test
    fun `validated clamps the Arabic font size`() {
        assertEquals(18f, ReaderPreferencesValidator.validated(ReaderPreferences(arabicFontSize = 5f)).arabicFontSize)
        assertEquals(40f, ReaderPreferencesValidator.validated(ReaderPreferences(arabicFontSize = 90f)).arabicFontSize)
    }

    @Test
    fun `validated canonicalizes locales and rejects malformed ones`() {
        val validated = ReaderPreferencesValidator.validated(
            ReaderPreferences(uiLocale = "UR_PK", translationLocale = "es-419"),
        )
        assertEquals("ur-PK", validated.uiLocale)
        assertEquals("es-419", validated.translationLocale)
        assertThrows(PreferencesException.InvalidLocale::class.java) {
            ReaderPreferencesValidator.validated(ReaderPreferences(translationLocale = "???"))
        }
    }

    @Test
    fun `json round trip preserves every field`() {
        val preferences = ReaderPreferences(
            uiLocale = "ur-PK",
            translationLocale = "ar",
            readingDirection = ReadingDirection.RTL,
            appTheme = com.hadithly.app.core.preferences.ReaderTheme.PAPER,
            readerTheme = com.hadithly.app.core.preferences.ReaderTheme.DARK,
            usesSeparateReaderTheme = true,
            arabicFont = ArabicFont.AMIRI,
            arabicFontSize = 32f,
            arabicVisible = false,
            translationVisible = true,
            updatedAt = 1234.0,
        )
        val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }
        val encoded = json.encodeToString(preferences)
        assertEquals(preferences, json.decodeFromString<ReaderPreferences>(encoded))
        // Wire spellings must match the backend contract.
        assertTrue(encoded.contains(""""readingDirection":"rtl""""))
        assertTrue(encoded.contains(""""appTheme":"paper""""))
        assertTrue(encoded.contains(""""readerTheme":"dark""""))
        assertTrue(encoded.contains(""""arabicFont":"amiri""""))
    }

    @Test
    fun `wire encoding uses Double for every number`() {
        val wire = ReaderPreferences(updatedAt = 99.0).toWireMap()
        assertTrue(wire["schemaVersion"] is Double)
        assertTrue(wire["arabicFontSize"] is Double)
        assertTrue(wire["updatedAt"] is Double)
        assertEquals(2.0, wire["schemaVersion"])
        assertEquals(24.0, wire["arabicFontSize"])
        assertEquals("auto", wire["readingDirection"])
        assertEquals("system", wire["appTheme"])
        assertEquals("system", wire["readerTheme"])
        assertEquals("system", wire["arabicFont"])
    }

    @Test
    fun `direction metadata matrix`() {
        // Arabic-only reading auto-resolves RTL.
        val arabicOnly = ReaderPreferences(arabicVisible = true, translationVisible = false)
        assertEquals(
            PageDirection.RTL,
            ReaderPreferencesValidator.directionMetadata(arabicOnly).pageDirection,
        )
        // Translation-only follows the translation script.
        assertEquals(
            PageDirection.RTL,
            ReaderPreferencesValidator.directionMetadata(
                ReaderPreferences(arabicVisible = false, translationLocale = "ur"),
            ).pageDirection,
        )
        // Mixed pages follow the translation language; Arabic blocks stay RTL.
        val mixedEnglish = ReaderPreferences(translationLocale = "en")
        val mixedMetadata = ReaderPreferencesValidator.directionMetadata(mixedEnglish)
        assertEquals(PageDirection.LTR, mixedMetadata.pageDirection)
        assertTrue(mixedMetadata.arabicBlocksRtl)
        assertEquals(
            PageDirection.RTL,
            ReaderPreferencesValidator.directionMetadata(
                ReaderPreferences(translationLocale = "ar"),
            ).pageDirection,
        )
        // Explicit direction overrides auto.
        assertEquals(
            PageDirection.LTR,
            ReaderPreferencesValidator.directionMetadata(
                ReaderPreferences(translationLocale = "ar", readingDirection = ReadingDirection.LTR),
            ).pageDirection,
        )
    }

    @Test
    fun `decoding unknown font id falls back to system`() {
        val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }
        val newerBuild = """
            {
              "schemaVersion": 1,
              "uiLocale": "en",
              "translationLocale": "en",
              "readingDirection": "auto",
              "theme": "dark",
              "arabicFont": "some-future-naskh",
              "arabicFontSize": 30.0,
              "arabicVisible": true,
              "translationVisible": true,
              "updatedAt": 99.0
            }
        """.trimIndent()
        val decoded = PreferencesStore.migrate(newerBuild, null).preferences
        // A newer build's font id this build does not know falls back to the
        // system face instead of failing the decode, matching iOS.
        assertEquals(ArabicFont.SYSTEM, decoded.arabicFont)
        assertEquals(com.hadithly.app.core.preferences.ReaderTheme.DARK, decoded.appTheme)
        assertEquals(com.hadithly.app.core.preferences.ReaderTheme.DARK, decoded.readerTheme)
        assertEquals(99.0, decoded.updatedAt, 0.0)
    }
}
