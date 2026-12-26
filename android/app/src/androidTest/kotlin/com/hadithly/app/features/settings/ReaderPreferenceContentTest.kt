package com.hadithly.app.features.settings

import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.getOrNull
import androidx.compose.ui.unit.Density
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.collectAsState
import com.hadithly.app.core.theme.LocalHadithlyColors
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.v2.createComposeRule
import com.hadithly.app.core.preferences.ReaderPreferences
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.preferences.toWireMap
import com.hadithly.app.core.theme.HadithlyTheme
import com.hadithly.app.core.theme.ReaderPalettes
import com.hadithly.app.core.theme.ReaderSurroundings
import com.hadithly.app.core.theme.LocalReaderSurroundings
import com.hadithly.app.core.theme.nativeColorScheme
import com.hadithly.app.core.theme.paletteSwitchColors
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class ReaderPreferenceContentTest {
    @get:Rule val compose = createComposeRule()

    @Test
    fun readingLanguageUsesCurrentWorkWithoutScrolling() {
        var language by mutableStateOf("en")
        compose.setContent {
            com.hadithly.app.core.theme.LocalizedPreview(ReaderTheme.DARK, "ar") {
                com.hadithly.app.features.reader.SettingsSheet(
                    preferences = ReaderPreferences(uiLocale = "ar", translationLocale = "tr"),
                    language = language,
                    publishedLocales = listOf("ar", "en", "ru"),
                    onLanguage = { language = it },
                    onArabicFontSize = {},
                    onTheme = {},
                    onArabicFont = {},
                    onVisibility = { _, _ -> true },
                    onTranslationFontSize = {}
                )
            }
        }
        val picker = compose.onNodeWithTag("reader.translationLanguages")
        picker.assertIsDisplayed().assertTextContains("لغة القراءة")
            .assertTextContains("English").performClick()
        val search = compose.onNodeWithTag("reader.language.search")
        search.assertIsDisplayed().performTextInput("Turkish")
        compose.onNodeWithTag("reader.language.search.empty").assertIsDisplayed()
        compose.onNodeWithTag("reader.language.tr").assertDoesNotExist()
        search.performTextReplacement("Russian")
        compose.onNodeWithTag("reader.language.ru").performClick().assertDoesNotExist()
        picker.assertIsDisplayed().assertTextContains("لغة القراءة").assertTextContains("Русский")
        picker.performClick()
        compose.onNodeWithTag("reader.language.ru").assertIsDisplayed().assertIsSelected()
        compose.onNodeWithTag("reader.settings.back").performClick()
        picker.assertTextContains("Русский")
        compose.onNodeWithTag("reader.settings.translation").performScrollTo().assertIsDisplayed()
        compose.onNodeWithTag("reader.automaticTranslation").performScrollTo().assertIsDisplayed()
        compose.onNodeWithTag("reader.showPublisherExplanations")
            .performScrollTo().assertIsDisplayed()
        compose.onNodeWithTag("reader.settings.advanced").assertDoesNotExist()
    }

    @Test fun readerBrightnessSliderChangesWindowOverride() {
        var windowValue = -1f
        val window = object : com.hadithly.app.core.theme.BrightnessWindow {
            override fun read() = windowValue
            override fun write(value: Float) { windowValue = value }
        }
        val brightness = com.hadithly.app.core.theme.ReaderBrightnessSession(window) { 0.6f }
        brightness.resume()
        compose.setContent {
            HadithlyTheme {
                CompositionLocalProvider(com.hadithly.app.core.theme.LocalReaderBrightness provides brightness) {
                    ReaderPreferenceContent(
                        preferences = ReaderPreferences(), prefix = "reader", onLanguage = {},
                        onArabicFontSize = {}, onTranslationFontSize = {}, onTheme = {},
                        onArabicFont = {}, onVisibility = { _, _ -> },
                    )
                }
            }
        }
        compose.onNodeWithTag("reader.brightness").performSemanticsAction(SemanticsActions.SetProgress) { it(0.3f) }
        compose.runOnIdle { org.junit.Assert.assertEquals(0.3f, windowValue, 0.001f) }
        brightness.finish()
        org.junit.Assert.assertEquals(-1f, windowValue, 0.001f)
    }

    @Test fun quickSizeFeedbackAppearsAndExpires() {
        var preferences by mutableStateOf(ReaderPreferences())
        compose.setContent {
            HadithlyTheme {
                ReaderPreferenceContent(
                    preferences = preferences, prefix = "reader", onLanguage = {},
                    onArabicFontSize = {}, onTranslationFontSize = {}, onTheme = {},
                    onArabicFont = {}, onVisibility = { _, _ -> },
                    onStepVisibleTextSize = { preferences = preferences.copy(arabicFontSize = 30f, translationFontSize = 18f) },
                )
            }
        }
        compose.mainClock.autoAdvance = false
        compose.onNodeWithTag("reader.quickSize.larger").performClick()
        compose.mainClock.advanceTimeByFrame()
        val feedback = compose.onNodeWithTag("reader.quickSize.feedback")
        val center = feedback.fetchSemanticsNode().boundsInWindow.center
        compose.onNodeWithTag("reader.quickSize.smaller").performClick()
        compose.mainClock.advanceTimeByFrame()
        org.junit.Assert.assertEquals(center, feedback.fetchSemanticsNode().boundsInWindow.center)
        compose.runOnIdle {
            org.junit.Assert.assertEquals(30f, preferences.arabicFontSize)
            org.junit.Assert.assertEquals(18f, preferences.translationFontSize)
        }
        compose.mainClock.advanceTimeBy(2_100)
        compose.onNodeWithTag("reader.quickSize.feedback").assertDoesNotExist()
        compose.mainClock.autoAdvance = true
    }

    @Test fun quickSizeValueUsesArabicLabels() {
        compose.setContent {
            com.hadithly.app.core.theme.LocalizedPreview(ReaderTheme.DARK, "ar") {
                ReaderPreferenceContent(
                    preferences = ReaderPreferences(uiLocale = "ar"), prefix = "reader", onLanguage = {},
                    onArabicFontSize = {}, onTranslationFontSize = {}, onTheme = {}, onArabicFont = {},
                    onVisibility = { _, _ -> },
                )
            }
        }
        compose.onNodeWithTag("reader.quickSize.larger").assert(SemanticsMatcher("Arabic size labels") { node ->
            val value = node.config.getOrNull(SemanticsProperties.StateDescription).orEmpty()
            value.contains("الخط العربي") && value.contains("الترجمة")
        })
    }

    @Test fun translationDisclosuresUseArabicAtLargeText() {
        compose.setContent {
            com.hadithly.app.core.theme.LocalizedPreview(ReaderTheme.DARK, "ar") {
                CompositionLocalProvider(LocalDensity provides Density(LocalDensity.current.density, 2f)) {
                    ReaderPreferenceContent(
                        preferences = ReaderPreferences(uiLocale = "ar"), prefix = "reader", onLanguage = {},
                        onArabicFontSize = {}, onTranslationFontSize = {}, onTheme = {}, onArabicFont = {},
                        onVisibility = { _, _ -> },
                    )
                }
            }
        }

        compose.onNodeWithText("إظهار في الصفحة").performScrollTo().assertIsDisplayed()
        compose.onNodeWithTag("reader.settings.translation").performScrollTo().performClick()
        compose.onNodeWithText("تخصيص").assertExists()
        val collapsed = SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, "مطويّ")
        val expanded = SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, "موسّع")
        val button = SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.Button)
        val font = compose.onNodeWithTag("reader.translationFonts")
        font.performScrollTo().assert(button).assertTextContains("خط الترجمة").assert(collapsed).performClick().assert(expanded)
        compose.onNodeWithTag("reader.translationFont.monospace").performScrollTo()
            .assertIsDisplayed().assertTextContains("خط أحادي المسافة")
        val language = compose.onNodeWithTag("reader.translationLanguages")
        language.performScrollTo().assertTextContains("لغة القراءة").performClick()
        compose.onNodeWithTag("reader.language.search").assertIsDisplayed()
        capture("reader-translation-language-arabic")
    }

    @Test fun readerStyleSelectionPreservesLegacyAndFollowsServerChanges() {
        val context = androidx.test.core.app.ApplicationProvider.getApplicationContext<android.content.Context>()
        val shared = context.getSharedPreferences("reader-style-test", android.content.Context.MODE_PRIVATE)
        shared.edit().clear().commit()
        val store = com.hadithly.app.core.preferences.PreferencesStore(shared, preferredLanguages = listOf("en"))
        try {
            store.setReaderTheme(ReaderTheme.PAPER)
            store.setSeparateReaderTheme(true)
            store.setArabicFont(com.hadithly.app.core.preferences.ArabicFont.SYSTEM)
            val before = store.preferences.value
            org.junit.Assert.assertNull(before.readerStyle)
            store.setReaderAppearance(com.hadithly.app.core.preferences.ReaderAppearance.DARK)
            val styled = store.preferences.value
            org.junit.Assert.assertEquals(before.updatedAt, styled.updatedAt, 0.0)
            org.junit.Assert.assertEquals(before.arabicFont, styled.arabicFont)
            org.junit.Assert.assertEquals(com.hadithly.app.core.preferences.ReaderPreset.PAPER, styled.readerStyle?.preset)
            org.junit.Assert.assertEquals(ReaderPalettes.resolved(styled.readerStyle, ReaderTheme.PAPER, false, com.hadithly.app.core.theme.ReaderSurroundings()), ReaderPalettes.resolved(styled.readerStyle, ReaderTheme.PAPER, true, com.hadithly.app.core.theme.ReaderSurroundings()))
            org.junit.Assert.assertNotEquals(ReaderPalettes.paper.background, ReaderPalettes.resolved(styled.readerStyle, ReaderTheme.PAPER, false, com.hadithly.app.core.theme.ReaderSurroundings()).background)
            org.junit.Assert.assertEquals(styled.readerStyle, com.hadithly.app.core.preferences.PreferencesStore(shared, listOf("en")).preferences.value.readerStyle)
            store.setReaderPreset(com.hadithly.app.core.preferences.ReaderPreset.PAPER)
            org.junit.Assert.assertEquals(com.hadithly.app.core.preferences.ArabicFont.AMIRI, store.preferences.value.arabicFont)
            org.junit.Assert.assertEquals(com.hadithly.app.core.preferences.TranslationFont.LITERATA, store.preferences.value.translationFont)
            store.setReaderPreset(com.hadithly.app.core.preferences.ReaderPreset.QUIET)
            val selected = store.preferences.value
            org.junit.Assert.assertEquals(com.hadithly.app.core.preferences.ArabicFont.NOTO_NASKH_ARABIC, selected.arabicFont)
            org.junit.Assert.assertEquals(com.hadithly.app.core.preferences.TranslationFont.NOTO_SANS, selected.translationFont)
            store.setArabicFont(com.hadithly.app.core.preferences.ArabicFont.AMIRI)
            store.setTranslationFont(com.hadithly.app.core.preferences.TranslationFont.LITERATA)
            val customized = store.preferences.value
            store.setReaderPreset(com.hadithly.app.core.preferences.ReaderPreset.QUIET)
            org.junit.Assert.assertEquals(customized, store.preferences.value)
            shared.edit().putString(com.hadithly.app.core.preferences.PreferencesStore.READER_STYLE_KEY,
                """{"preset":"QUIET","appearance":"DARK","projectedTheme":"system"}""").commit()
            val olderStyle = com.hadithly.app.core.preferences.PreferencesStore(shared, listOf("en"))
            val beforeOldReselection = olderStyle.preferences.value
            olderStyle.setReaderPreset(com.hadithly.app.core.preferences.ReaderPreset.QUIET)
            org.junit.Assert.assertEquals(beforeOldReselection, olderStyle.preferences.value)
            store.setSeparateReaderTheme(false)
            store.setReaderPreset(com.hadithly.app.core.preferences.ReaderPreset.QUIET)
            org.junit.Assert.assertTrue(store.preferences.value.usesSeparateReaderTheme)
            org.junit.Assert.assertEquals(com.hadithly.app.core.preferences.ArabicFont.AMIRI, store.preferences.value.arabicFont)
            org.junit.Assert.assertEquals(com.hadithly.app.core.preferences.TranslationFont.LITERATA, store.preferences.value.translationFont)
            store.setReaderPreset(com.hadithly.app.core.preferences.ReaderPreset.CLASSIC)
            org.junit.Assert.assertEquals(com.hadithly.app.core.preferences.ArabicFont.SCHEHERAZADE_NEW, store.preferences.value.arabicFont)
            org.junit.Assert.assertEquals(com.hadithly.app.core.preferences.TranslationFont.LITERATA, store.preferences.value.translationFont)
            store.setArabicFont(com.hadithly.app.core.preferences.ArabicFont.AMIRI)
            store.setReaderAppearance(com.hadithly.app.core.preferences.ReaderAppearance.LIGHT)
            org.junit.Assert.assertEquals(com.hadithly.app.core.preferences.ArabicFont.AMIRI, store.preferences.value.arabicFont)
            val remote = store.preferences.value.copy(readerTheme = ReaderTheme.PAPER, updatedAt = System.currentTimeMillis().toDouble() + 60_000)
            store.adoptServer(remote)
            org.junit.Assert.assertNull(store.preferences.value.readerStyle)
        } finally { shared.edit().clear().commit() }
    }

    @Test fun reselectingThemePreservesCustomizedFont() {
        val context = androidx.test.core.app.ApplicationProvider.getApplicationContext<android.content.Context>()
        val shared = context.getSharedPreferences("reader-reselect-test", android.content.Context.MODE_PRIVATE)
        shared.edit().clear().commit()
        val store = com.hadithly.app.core.preferences.PreferencesStore(shared, preferredLanguages = listOf("en"))
        try {
            compose.setContent {
                val preferences by store.preferences.collectAsState()
                HadithlyTheme {
                    ReaderPreferenceContent(
                        preferences, "reader", onLanguage = {}, onArabicFontSize = {}, onTranslationFontSize = {},
                        onTheme = {}, onArabicFont = store::setArabicFont, onVisibility = { _, _ -> },
                        onReaderPreset = store::setReaderPreset,
                    )
                }
            }
            compose.runOnUiThread {
                store.setReaderPreset(com.hadithly.app.core.preferences.ReaderPreset.PAPER)
            }
            compose.onNodeWithTag("reader.settings.arabic").performScrollTo().performClick()
            compose.onNodeWithTag("reader.fonts").performScrollTo().performClick()
            compose.onNodeWithTag("reader.font.system").performScrollTo().performClick()
            compose.onNodeWithTag("reader.settings.back").performClick()
            compose.onNodeWithTag("reader.quickTheme.paper").assertDoesNotExist()
            compose.runOnUiThread {
                store.setReaderPreset(com.hadithly.app.core.preferences.ReaderPreset.PAPER)
            }
            compose.runOnIdle {
                org.junit.Assert.assertEquals(
                    com.hadithly.app.core.preferences.ArabicFont.SYSTEM,
                    store.preferences.value.arabicFont
                )
            }
            compose.runOnUiThread {
                store.setReaderPreset(com.hadithly.app.core.preferences.ReaderPreset.CLASSIC)
            }
            compose.runOnIdle {
                org.junit.Assert.assertEquals(
                    com.hadithly.app.core.preferences.ArabicFont.SCHEHERAZADE_NEW,
                    store.preferences.value.arabicFont
                )
            }
        } finally {
            shared.edit().clear().commit()
        }
    }

    @Test fun readerUsesStoredAppearanceWithoutDuplicateControls() {
        val preset = com.hadithly.app.core.preferences.ReaderPreset.PAPER
        var preferences by mutableStateOf(
            ReaderPreferences(
                readerStyle = com.hadithly.app.core.preferences.ReaderStyle(
                    preset,
                    com.hadithly.app.core.preferences.ReaderAppearance.DARK,
                    ReaderTheme.PAPER
                ),
                usesSeparateReaderTheme = true,
                readerTheme = ReaderTheme.PAPER
            )
        )
        val surroundings = ReaderSurroundings(available = false)
        compose.setContent {
            HadithlyTheme {
                val palette = ReaderPalettes.resolved(
                    preferences.readerStyle,
                    preferences.readerTheme,
                    false,
                    surroundings
                )
                CompositionLocalProvider(
                    LocalReaderSurroundings provides surroundings,
                    LocalHadithlyColors provides palette
                ) {
                    androidx.compose.material3.MaterialTheme(
                        colorScheme = nativeColorScheme(palette, true)
                    ) {
                        Surface(color = palette.background, modifier = Modifier.fillMaxSize()) {
                            ReaderPreferenceContent(
                                preferences,
                                "reader",
                                onLanguage = {},
                                onArabicFontSize = {},
                                onTranslationFontSize = {},
                                onTheme = {},
                                onArabicFont = {},
                                onVisibility = { _, _ -> }
                            )
                        }
                    }
                }
            }
        }
        compose.onNodeWithTag("reader.appearance").assertDoesNotExist()
        compose.onNodeWithTag("reader.quickTheme.paper").assertDoesNotExist()
        val darkPaper = ReaderPalettes.resolved(
            preferences.readerStyle,
            ReaderTheme.PAPER,
            false,
            surroundings
        )
        assertTrue(darkPaper.background.toArgb() in pixels(compose.onRoot()))
        capture("reader-paper-dark")
        compose.runOnUiThread {
            val serene = com.hadithly.app.core.preferences.ReaderPreset.SERENE
            preferences = preferences.copy(
                readerStyle = com.hadithly.app.core.preferences.ReaderStyle(
                    serene,
                    com.hadithly.app.core.preferences.ReaderAppearance.DARK,
                    serene.legacyTheme
                ),
                readerTheme = serene.legacyTheme
            )
        }
        compose.waitForIdle()
        val serene = ReaderPalettes.resolved(
            preferences.readerStyle,
            preferences.readerTheme,
            false,
            surroundings
        )
        assertTrue(serene.background.toArgb() in pixels(compose.onRoot()))
    }

    @Test fun resetRestoresPresetFontForEachTextLayer() {
        val preset = com.hadithly.app.core.preferences.ReaderPreset.PAPER
        var preferences by mutableStateOf(ReaderPreferences(
            readerStyle = com.hadithly.app.core.preferences.ReaderStyle(preset, com.hadithly.app.core.preferences.ReaderAppearance.LIGHT, ReaderTheme.PAPER),
            translationFont = com.hadithly.app.core.preferences.TranslationFont.NOTO_SANS,
        ))
        compose.setContent {
            HadithlyTheme {
                ReaderPreferenceContent(
                    preferences, "reader", onLanguage = {}, onArabicFontSize = {}, onTranslationFontSize = {},
                    onTheme = {}, onArabicFont = {}, onVisibility = { _, _ -> },
                    onArabicType = { font, _, _, _, _, _, _ -> preferences = preferences.copy(arabicFont = font) },
                    onTranslationType = { font, _, _, _, _, _, _, _ -> preferences = preferences.copy(translationFont = font) },
                )
            }
        }
        compose.onNodeWithTag("reader.settings.arabic").performScrollTo().performClick()
        compose.onNodeWithTag("reader.customize").performScrollTo().performClick()
        compose.onNodeWithTag("reader.customize.reset").performScrollTo().performClick()
        compose.onNodeWithTag("reader.customize.done").performClick()
        compose.runOnIdle {
            org.junit.Assert.assertEquals(preset.arabic, preferences.arabicFont)
            org.junit.Assert.assertEquals(com.hadithly.app.core.preferences.TranslationFont.NOTO_SANS, preferences.translationFont)
        }
        compose.onNodeWithTag("reader.customize").performScrollTo().performClick()
        compose.onNodeWithTag("reader.customize.reset").performScrollTo().assertIsNotEnabled()
        compose.onNodeWithTag("reader.customize.cancel").performClick()
        compose.onNodeWithTag("reader.settings.back").performClick()
        compose.onNodeWithTag("reader.settings.translation").performScrollTo().performClick()
        compose.onNodeWithTag("reader.customize").performScrollTo().performClick()
        val naturalPreview = pixels(compose.onNodeWithTag("reader.translationPreview"))
        compose.onNodeWithTag("reader.customize.justify").performScrollTo().performClick()
        assertTrue("Justification updates the live preview", !naturalPreview.contentEquals(pixels(compose.onNodeWithTag("reader.translationPreview"))))
        compose.onNodeWithTag("reader.customize.cancel").performClick()
        compose.runOnIdle { org.junit.Assert.assertEquals(false, preferences.typography.translationJustified) }
        compose.onNodeWithTag("reader.customize").performScrollTo().performClick()
        compose.onNodeWithTag("reader.customize.reset").performScrollTo().performClick()
        compose.onNodeWithTag("reader.customize.done").performClick()
        compose.runOnIdle {
            org.junit.Assert.assertEquals(preset.arabic, preferences.arabicFont)
            org.junit.Assert.assertEquals(preset.translation, preferences.translationFont)
        }
    }

    @Test fun customizeDraftCancelsAndResetsOnlyItsTextLayer() {
        var preferences by mutableStateOf(ReaderPreferences(
            arabicFont = com.hadithly.app.core.preferences.ArabicFont.AMIRI,
            arabicFontSize = 30f,
            translationFont = com.hadithly.app.core.preferences.TranslationFont.LITERATA,
            translationFontSize = 18f,
            typography = com.hadithly.app.core.preferences.ReaderTypography(translationBold = true, translationSpacing = -10, translationMargin = 12),
        ))
        compose.setContent {
            HadithlyTheme {
                ReaderPreferenceContent(
                    preferences = preferences, prefix = "reader",
                    onLanguage = { preferences = preferences.copy(translationLocale = it) },
                    onArabicFontSize = { preferences = preferences.copy(arabicFontSize = it) },
                    onTranslationFontSize = { preferences = preferences.copy(translationFontSize = it) },
                    onTheme = {}, onArabicFont = { preferences = preferences.copy(arabicFont = it) },
                    onTranslationFont = { preferences = preferences.copy(translationFont = it) },
                    onArabicType = { font, size, bold, spacing, margin, justified, wordSpacing -> preferences = preferences.copy(arabicFont = font, arabicFontSize = size, typography = preferences.typography.copy(arabicBold = bold, arabicSpacing = spacing, arabicMargin = margin, arabicJustified = justified, arabicWordSpacing = wordSpacing)) },
                    onTranslationType = { font, size, bold, spacing, margin, tracking, wordSpacing, justified -> preferences = preferences.copy(translationFont = font, translationFontSize = size, typography = preferences.typography.copy(translationBold = bold, translationSpacing = spacing, translationMargin = margin, translationTracking = tracking, translationWordSpacing = wordSpacing, translationJustified = justified)) },
                    onVisibility = { _, _ -> },
                )
            }
        }
        compose.onNodeWithTag("reader.settings.arabic").performScrollTo().performClick()
        compose.onNodeWithTag("reader.customize").performScrollTo().performClick()
        val originalPreview = pixels(compose.onNodeWithTag("reader.typePreview"))
        compose.onNodeWithTag("reader.customize.arabicSize.larger").performScrollTo().performClick()
        assertTrue("The draft updates the visible preview", !originalPreview.contentEquals(pixels(compose.onNodeWithTag("reader.typePreview"))))
        compose.onNodeWithTag("reader.customize.font.system").assertDoesNotExist()
        capture("customize-font-collapsed")
        compose.onNodeWithTag("reader.customize.fonts").performScrollTo().performClick()
        capture("customize-font-expanded")
        compose.onNodeWithTag("reader.customize.fonts").performClick()
        compose.onNodeWithTag("reader.customize.font.system").assertDoesNotExist()
        compose.onNodeWithTag("reader.customize.fonts").performClick()
        compose.onNodeWithTag("reader.customize.font.system").performScrollTo().performClick()
        val beforeStyle = pixels(compose.onNodeWithTag("reader.typePreview"))
        compose.onNodeWithTag("reader.customize.bold").assertDoesNotExist()
        compose.onNodeWithTag("reader.customize.spacing").performScrollTo().performSemanticsAction(androidx.compose.ui.semantics.SemanticsActions.SetProgress) { it(20f) }
        assertTrue("Line spacing updates the live preview", !beforeStyle.contentEquals(pixels(compose.onNodeWithTag("reader.typePreview"))))
        val beforeMargin = pixels(compose.onNodeWithTag("reader.typePreview"))
        compose.onNodeWithTag("reader.customize.margin").performScrollTo().performSemanticsAction(androidx.compose.ui.semantics.SemanticsActions.SetProgress) { it(16f) }
        assertTrue("Arabic margins update the live preview", !beforeMargin.contentEquals(pixels(compose.onNodeWithTag("reader.typePreview"))))
        val beforeWordSpacing = pixels(compose.onNodeWithTag("reader.typePreview"))
        compose.onNodeWithTag("reader.customize.wordSpacing").performScrollTo().performSemanticsAction(androidx.compose.ui.semantics.SemanticsActions.SetProgress) { it(2.4f) }
        assertTrue("Arabic word spacing updates the live preview", !beforeWordSpacing.contentEquals(pixels(compose.onNodeWithTag("reader.typePreview"))))
        val beforeJustification = pixels(compose.onNodeWithTag("reader.typePreview"))
        compose.onNodeWithTag("reader.customize.justify").performScrollTo().performClick()
        assertTrue("Arabic justification updates the live preview", !beforeJustification.contentEquals(pixels(compose.onNodeWithTag("reader.typePreview"))))
        compose.runOnIdle {
            org.junit.Assert.assertEquals(30f, preferences.arabicFontSize)
            org.junit.Assert.assertEquals(com.hadithly.app.core.preferences.ArabicFont.AMIRI, preferences.arabicFont)
            org.junit.Assert.assertEquals(false, preferences.typography.arabicBold)
            org.junit.Assert.assertEquals(0, preferences.typography.arabicSpacing)
            org.junit.Assert.assertEquals(0, preferences.typography.arabicMargin)
            org.junit.Assert.assertEquals(0, preferences.typography.arabicWordSpacing)
            org.junit.Assert.assertEquals(false, preferences.typography.arabicJustified)
        }
        compose.onNodeWithTag("reader.customize.cancel").performClick()
        compose.onNodeWithTag("reader.customize").performScrollTo().performClick()
        compose.onNodeWithTag("reader.customize.fonts").performScrollTo().performClick()
        compose.onNodeWithTag("reader.customize.font.amiri").performScrollTo().assertIsSelected()
        compose.onNodeWithTag("reader.customize.margin").performScrollTo().performSemanticsAction(androidx.compose.ui.semantics.SemanticsActions.SetProgress) { it(16f) }
        compose.onNodeWithTag("reader.customize.justify").performScrollTo().performClick()
        compose.onNodeWithTag("reader.customize.wordSpacing").performScrollTo().performSemanticsAction(androidx.compose.ui.semantics.SemanticsActions.SetProgress) { it(2.4f) }
        compose.onNodeWithTag("reader.customize.done").performClick()
        compose.runOnIdle {
            org.junit.Assert.assertEquals(24, preferences.typography.arabicWordSpacing)
            org.junit.Assert.assertEquals(16, preferences.typography.arabicMargin)
            org.junit.Assert.assertEquals(true, preferences.typography.arabicJustified)
            org.junit.Assert.assertEquals(12, preferences.typography.translationMargin)
        }
        compose.onNodeWithTag("reader.customize").performScrollTo().performClick()
        compose.onNodeWithTag("reader.customize.reset").performScrollTo().performClick()
        compose.onNodeWithTag("reader.customize.done").performClick()
        compose.runOnIdle {
            org.junit.Assert.assertEquals(24f, preferences.arabicFontSize)
            org.junit.Assert.assertEquals(com.hadithly.app.core.preferences.ArabicFont.SYSTEM, preferences.arabicFont)
            org.junit.Assert.assertEquals(18f, preferences.translationFontSize)
            org.junit.Assert.assertEquals(com.hadithly.app.core.preferences.TranslationFont.LITERATA, preferences.translationFont)
            org.junit.Assert.assertEquals(true, preferences.typography.translationBold)
            org.junit.Assert.assertEquals(-10, preferences.typography.translationSpacing)
            org.junit.Assert.assertEquals(0, preferences.typography.arabicMargin)
            org.junit.Assert.assertEquals(0, preferences.typography.arabicWordSpacing)
            org.junit.Assert.assertEquals(false, preferences.typography.arabicJustified)
            org.junit.Assert.assertEquals(12, preferences.typography.translationMargin)
        }
        compose.onNodeWithTag("reader.settings.back").performClick()
        compose.onNodeWithTag("reader.settings.translation").performScrollTo().performClick()
        compose.onNodeWithTag("reader.customize").performScrollTo().performClick()
        val wordPreview = pixels(compose.onNodeWithTag("reader.translationPreview"))
        compose.onNodeWithTag("reader.customize.wordSpacing").performScrollTo().performSemanticsAction(androidx.compose.ui.semantics.SemanticsActions.SetProgress) { it(4f) }
        compose.onNodeWithTag("reader.customize.wordSpacing").assert(SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, "4.0"))
        assertTrue("Word spacing updates the live preview", !wordPreview.contentEquals(pixels(compose.onNodeWithTag("reader.translationPreview"))))
        val trackingPreview = pixels(compose.onNodeWithTag("reader.translationPreview"))
        compose.onNodeWithTag("reader.customize.tracking").performScrollTo().performSemanticsAction(androidx.compose.ui.semantics.SemanticsActions.SetProgress) { it(1f) }
        compose.onNodeWithTag("reader.customize.tracking").assert(SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, "1.0"))
        assertTrue("Character spacing updates the live preview", !trackingPreview.contentEquals(pixels(compose.onNodeWithTag("reader.translationPreview"))))
        val marginPreview = pixels(compose.onNodeWithTag("reader.translationPreview"))
        compose.onNodeWithTag("reader.customize.margin").performScrollTo().performSemanticsAction(androidx.compose.ui.semantics.SemanticsActions.SetProgress) { it(16f) }
        assertTrue("Margins update the live preview", !marginPreview.contentEquals(pixels(compose.onNodeWithTag("reader.translationPreview"))))
        compose.onNodeWithTag("reader.customize.cancel").performClick()
        compose.runOnIdle { org.junit.Assert.assertEquals(12, preferences.typography.translationMargin); org.junit.Assert.assertEquals(0, preferences.typography.translationTracking); org.junit.Assert.assertEquals(0, preferences.typography.translationWordSpacing) }
        compose.onNodeWithTag("reader.customize").performScrollTo().performClick()
        compose.onNodeWithTag("reader.customize.margin").performScrollTo().performSemanticsAction(androidx.compose.ui.semantics.SemanticsActions.SetProgress) { it(16f) }
        compose.onNodeWithTag("reader.customize.tracking").performScrollTo().performSemanticsAction(androidx.compose.ui.semantics.SemanticsActions.SetProgress) { it(.8f) }
        compose.onNodeWithTag("reader.customize.wordSpacing").performScrollTo().performSemanticsAction(androidx.compose.ui.semantics.SemanticsActions.SetProgress) { it(2.4f) }
        compose.onNodeWithTag("reader.customize.justify").performScrollTo().performClick()
        compose.onNodeWithTag("reader.customize.translationSize.larger").performScrollTo().performClick()
        compose.onNodeWithTag("reader.customize.bold").performScrollTo().performClick()
        compose.onNodeWithTag("reader.customize.spacing").performScrollTo().performSemanticsAction(androidx.compose.ui.semantics.SemanticsActions.SetProgress) { it(30f) }
        compose.onNodeWithTag("reader.customize.done").performClick()
        compose.runOnIdle {
            org.junit.Assert.assertEquals(20f, preferences.translationFontSize)
            org.junit.Assert.assertEquals(false, preferences.typography.translationBold)
            org.junit.Assert.assertEquals(30, preferences.typography.translationSpacing)
            org.junit.Assert.assertEquals(16, preferences.typography.translationMargin)
            org.junit.Assert.assertEquals(8, preferences.typography.translationTracking)
            org.junit.Assert.assertEquals(24, preferences.typography.translationWordSpacing)
            org.junit.Assert.assertEquals(true, preferences.typography.translationJustified)
            org.junit.Assert.assertEquals(24f, preferences.arabicFontSize)
        }
        compose.onNodeWithTag("reader.customize").performScrollTo().performClick()
        compose.onNodeWithTag("reader.customize.reset").performScrollTo().performClick()
        compose.onNodeWithTag("reader.customize.done").performClick()
        compose.runOnIdle {
            org.junit.Assert.assertEquals(16f, preferences.translationFontSize)
            org.junit.Assert.assertEquals(com.hadithly.app.core.preferences.TranslationFont.SYSTEM, preferences.translationFont)
            org.junit.Assert.assertEquals(false, preferences.typography.translationBold)
            org.junit.Assert.assertEquals(0, preferences.typography.translationSpacing)
            org.junit.Assert.assertEquals(0, preferences.typography.translationMargin)
            org.junit.Assert.assertEquals(0, preferences.typography.translationTracking)
            org.junit.Assert.assertEquals(0, preferences.typography.translationWordSpacing)
            org.junit.Assert.assertEquals(false, preferences.typography.translationJustified)
            org.junit.Assert.assertEquals(24f, preferences.arabicFontSize)
        }
    }

    @Test fun customizeWorksWithLargeTextAndRtl() {
        var preferences by mutableStateOf(ReaderPreferences(translationLocale = "ar"))
        compose.setContent {
            val density = LocalDensity.current
            CompositionLocalProvider(
                LocalDensity provides Density(density.density, 2f),
                androidx.compose.ui.platform.LocalLayoutDirection provides androidx.compose.ui.unit.LayoutDirection.Rtl,
            ) {
                HadithlyTheme {
                    ReaderPreferenceContent(
                        preferences = preferences, prefix = "reader",
                        onLanguage = {}, onArabicFontSize = {}, onTranslationFontSize = {},
                        onTranslationFont = { preferences = preferences.copy(translationFont = it) },
                        onArabicType = { font, size, bold, spacing, margin, justified, wordSpacing -> preferences = preferences.copy(arabicFont = font, arabicFontSize = size, typography = preferences.typography.copy(arabicBold = bold, arabicSpacing = spacing, arabicMargin = margin, arabicJustified = justified, arabicWordSpacing = wordSpacing)) },
                        onTranslationType = { font, size, bold, spacing, margin, tracking, wordSpacing, justified -> preferences = preferences.copy(translationFont = font, translationFontSize = size, typography = preferences.typography.copy(translationBold = bold, translationSpacing = spacing, translationMargin = margin, translationTracking = tracking, translationWordSpacing = wordSpacing, translationJustified = justified)) },
                        onTheme = {}, onArabicFont = {}, onVisibility = { _, _ -> },
                    )
                }
            }
        }
        compose.onNodeWithTag("reader.settings.translation").performScrollTo().performClick()
        compose.onNodeWithTag("reader.customize").performScrollTo().performClick()
        compose.onNodeWithTag("reader.translationPreview").performScrollTo().assertIsDisplayed()
        compose.onNodeWithTag("reader.customize.fonts").performScrollTo().performClick()
        compose.onNodeWithTag("reader.customize.translationFont.literata").performScrollTo().performClick()
        compose.onNodeWithTag("reader.customize.tracking").performScrollTo().performSemanticsAction(androidx.compose.ui.semantics.SemanticsActions.SetProgress) { it(.8f) }
        compose.onNodeWithTag("reader.customize.wordSpacing").performScrollTo().performSemanticsAction(androidx.compose.ui.semantics.SemanticsActions.SetProgress) { it(2.4f) }
        compose.onNodeWithTag("reader.customize.justify").performScrollTo().performClick()
        capture("translation-word-spacing-rtl-large")
        compose.onNodeWithTag("reader.customize.done").performClick()
        compose.runOnIdle {
            org.junit.Assert.assertEquals(com.hadithly.app.core.preferences.TranslationFont.LITERATA, preferences.translationFont)
            org.junit.Assert.assertEquals(8, preferences.typography.translationTracking)
            org.junit.Assert.assertEquals(24, preferences.typography.translationWordSpacing)
            org.junit.Assert.assertEquals(true, preferences.typography.translationJustified)
        }
        compose.onNodeWithTag("reader.settings.back").performClick()
        compose.onNodeWithTag("reader.settings.arabic").performScrollTo().performClick()
        compose.onNodeWithTag("reader.customize").performScrollTo().performClick()
        compose.onNodeWithTag("reader.customize.margin").performScrollTo().performSemanticsAction(androidx.compose.ui.semantics.SemanticsActions.SetProgress) { it(24f) }
        compose.onNodeWithTag("reader.customize.justify").performScrollTo().performClick()
        capture("arabic-justified-rtl-large")
        compose.onNodeWithTag("reader.customize.done").performClick()
        compose.runOnIdle {
            org.junit.Assert.assertEquals(24, preferences.typography.arabicMargin)
            org.junit.Assert.assertEquals(true, preferences.typography.arabicJustified)
            org.junit.Assert.assertEquals(true, preferences.typography.translationJustified)
        }
    }

    @Test fun applyingTextTypePersistsOnceAndPreservesOtherLayer() {
        val context = androidx.test.core.app.ApplicationProvider.getApplicationContext<android.content.Context>()
        val shared = context.getSharedPreferences("reader-type-test", android.content.Context.MODE_PRIVATE)
        shared.edit().clear().commit()
        val store = com.hadithly.app.core.preferences.PreferencesStore(shared, preferredLanguages = listOf("en"))
        var updates = 0
        store.onPreferencesChanged = { updates++ }
        try {
            store.setArabicType(com.hadithly.app.core.preferences.ArabicFont.AMIRI, 30f, true, 20, 25)
            org.junit.Assert.assertEquals(1, updates)
            store.setTranslationType(com.hadithly.app.core.preferences.TranslationFont.LITERATA, 18f, true, -20, 25, 8, 24)
            org.junit.Assert.assertEquals(2, updates)
            shared.edit().putString(com.hadithly.app.core.preferences.PreferencesStore.TYPOGRAPHY_KEY,
                """{"arabicBold":true,"arabicSpacing":20,"translationBold":true,"translationSpacing":-20}""").commit()
            val saved = com.hadithly.app.core.preferences.PreferencesStore(shared, preferredLanguages = listOf("en")).preferences.value
            org.junit.Assert.assertEquals(com.hadithly.app.core.preferences.ArabicFont.AMIRI, saved.arabicFont)
            org.junit.Assert.assertEquals(30f, saved.arabicFontSize)
            org.junit.Assert.assertEquals(com.hadithly.app.core.preferences.TranslationFont.LITERATA, saved.translationFont)
            org.junit.Assert.assertEquals(18f, saved.translationFontSize)
            org.junit.Assert.assertEquals(com.hadithly.app.core.preferences.ReaderTypography(true, 20, true, -20, 24, 24, 8, 24), saved.typography)
        } finally { shared.edit().clear().commit() }
    }

    @Test fun localTypographySurvivesReloadServerAdoptionAndOldClientRewrite() {
        val context = androidx.test.core.app.ApplicationProvider.getApplicationContext<android.content.Context>()
        val shared = context.getSharedPreferences("reader-local-typography-test", android.content.Context.MODE_PRIVATE)
        shared.edit().clear().commit()
        val store = com.hadithly.app.core.preferences.PreferencesStore(shared, preferredLanguages = listOf("en"))
        var updates = 0
        store.onPreferencesChanged = { updates++ }
        try {
            val beforeTimestamp = store.preferences.value.updatedAt
            store.setArabicType(store.preferences.value.arabicFont, store.preferences.value.arabicFontSize, true, 20, justified = true, wordSpacing = 24)
            store.setTranslationType(store.preferences.value.translationFont, store.preferences.value.translationFontSize, true, -20, justified = true)
            store.setArabicType(store.preferences.value.arabicFont, store.preferences.value.arabicFontSize, justified = false)
            org.junit.Assert.assertEquals(true, store.preferences.value.typography.translationJustified)
            store.setArabicType(store.preferences.value.arabicFont, store.preferences.value.arabicFontSize, justified = true)
            org.junit.Assert.assertEquals(0, updates)
            org.junit.Assert.assertEquals(beforeTimestamp, store.preferences.value.updatedAt, 0.0)
            val server = ReaderPreferences(translationLocale = "ru", updatedAt = System.currentTimeMillis().toDouble() + 60_000)
            store.adoptServer(server)
            org.junit.Assert.assertEquals("ru", store.preferences.value.translationLocale)
            org.junit.Assert.assertEquals(true, store.preferences.value.typography.arabicBold)
            org.junit.Assert.assertEquals(true, store.preferences.value.typography.arabicJustified)
            org.junit.Assert.assertEquals(20, store.preferences.value.typography.arabicSpacing)
            org.junit.Assert.assertEquals(24, store.preferences.value.typography.arabicWordSpacing)
            org.junit.Assert.assertEquals(true, store.preferences.value.typography.translationBold)
            org.junit.Assert.assertEquals(true, store.preferences.value.typography.translationJustified)
            org.junit.Assert.assertEquals(-20, store.preferences.value.typography.translationSpacing)
            val oldClientJson = kotlinx.serialization.json.Json.encodeToString(ReaderPreferences.serializer(), server)
            shared.edit().putString(com.hadithly.app.core.preferences.PreferencesStore.STORE_KEY, oldClientJson).commit()
            val restored = com.hadithly.app.core.preferences.PreferencesStore(shared, preferredLanguages = listOf("en")).preferences.value
            org.junit.Assert.assertEquals(store.preferences.value.typography, restored.typography)
            org.junit.Assert.assertFalse(oldClientJson.contains("typography"))
        } finally { shared.edit().clear().commit() }
    }

    @Test fun quickSizeUpdatesVisibleLayersTogether() {
        val context = androidx.test.core.app.ApplicationProvider.getApplicationContext<android.content.Context>()
        val shared = context.getSharedPreferences("quick-size-test", android.content.Context.MODE_PRIVATE)
        shared.edit().clear().commit()
        val store = com.hadithly.app.core.preferences.PreferencesStore(shared, preferredLanguages = listOf("en"))
        store.setArabicFontSize(26f)
        var updates = 0
        store.onPreferencesChanged = { updates++ }
        try {
            compose.setContent {
                val preferences by store.preferences.collectAsState()
                HadithlyTheme {
                    ReaderPreferenceContent(
                        preferences = preferences, prefix = "reader",
                        onLanguage = {}, onArabicFontSize = {}, onTranslationFontSize = {},
                        onTheme = {}, onArabicFont = {}, onVisibility = { _, _ -> },
                        onStepVisibleTextSize = store::stepVisibleTextSize,
                    )
                }
            }
            compose.onNodeWithTag("reader.quickSize.larger").performClick()
            compose.onNodeWithTag("reader.quickSize.larger").assert(SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, "Arabic type: 30 pt, Translation: 18 pt"))
            compose.runOnIdle {
                org.junit.Assert.assertEquals(30f, store.preferences.value.arabicFontSize)
                org.junit.Assert.assertEquals(18f, store.preferences.value.translationFontSize)
                org.junit.Assert.assertEquals(1, updates)
                store.setVisibility(arabic = false)
            }
            compose.onNodeWithTag("reader.quickSize.smaller").performClick()
            compose.onNodeWithTag("reader.quickSize.smaller").assert(SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, "16 pt"))
            compose.runOnIdle {
                org.junit.Assert.assertEquals(30f, store.preferences.value.arabicFontSize)
                org.junit.Assert.assertEquals(16f, store.preferences.value.translationFontSize)
                store.setTranslationFontSize(22f)
            }
            compose.onNodeWithTag("reader.quickSize.larger").assertIsNotEnabled()
        } finally { shared.edit().clear().commit() }
    }

    @Test fun oldServerAdoptionPreservesLocalTranslationFont() {
        val context = androidx.test.core.app.ApplicationProvider.getApplicationContext<android.content.Context>()
        val shared = context.getSharedPreferences("font-adoption-test", android.content.Context.MODE_PRIVATE)
        shared.edit().clear().commit()
        val store = com.hadithly.app.core.preferences.PreferencesStore(shared, preferredLanguages = listOf("en"))
        store.setTranslationFont(com.hadithly.app.core.preferences.TranslationFont.LITERATA)
        val remote = ReaderPreferences(translationLocale = "ru", updatedAt = System.currentTimeMillis().toDouble() + 60_000)
        store.adoptServer(remote, preserveTranslationFont = true)
        org.junit.Assert.assertEquals(com.hadithly.app.core.preferences.TranslationFont.LITERATA, store.preferences.value.translationFont)
        org.junit.Assert.assertEquals("ru", store.preferences.value.translationLocale)
        val reloaded = com.hadithly.app.core.preferences.PreferencesStore(shared, preferredLanguages = listOf("en"))
        org.junit.Assert.assertEquals(com.hadithly.app.core.preferences.TranslationFont.LITERATA, reloaded.preferences.value.translationFont)
        store.adoptServer(remote.copy(translationFont = com.hadithly.app.core.preferences.TranslationFont.NOTO_SANS, updatedAt = remote.updatedAt + 1))
        org.junit.Assert.assertEquals(com.hadithly.app.core.preferences.TranslationFont.NOTO_SANS, store.preferences.value.translationFont)
        store.setTranslationFont(com.hadithly.app.core.preferences.TranslationFont.MONOSPACE)
        store.adoptServer(remote.copy(updatedAt = remote.updatedAt + 2))
        val deviceFont = com.hadithly.app.core.preferences.PreferencesStore(shared, preferredLanguages = listOf("en")).preferences.value
        org.junit.Assert.assertEquals(com.hadithly.app.core.preferences.TranslationFont.MONOSPACE, deviceFont.translationFont)
        org.junit.Assert.assertFalse(deviceFont.toWireMap(includeTranslationFont = true).containsKey("translationFont"))
        shared.edit().clear().commit()
    }

    @Test fun pageTransitionPersistsAndFallsBackToSlide() {
        val context = androidx.test.core.app.ApplicationProvider.getApplicationContext<android.content.Context>()
        val shared = context.getSharedPreferences("reader-transition-test", android.content.Context.MODE_PRIVATE)
        shared.edit().clear().commit()
        try {
            val preferences = com.hadithly.app.core.preferences.ReaderExperiencePreferences(shared)
            org.junit.Assert.assertEquals(com.hadithly.app.core.preferences.ReaderPageTransition.SLIDE, preferences.pageTransition.value)
            preferences.setPageTransition(com.hadithly.app.core.preferences.ReaderPageTransition.FAST_FADE)
            org.junit.Assert.assertEquals(com.hadithly.app.core.preferences.ReaderPageTransition.FAST_FADE, com.hadithly.app.core.preferences.ReaderExperiencePreferences(shared).pageTransition.value)
            preferences.setPageTransition(com.hadithly.app.core.preferences.ReaderPageTransition.CURL)
            org.junit.Assert.assertEquals(com.hadithly.app.core.preferences.ReaderPageTransition.CURL, com.hadithly.app.core.preferences.ReaderExperiencePreferences(shared).pageTransition.value)
            shared.edit().putString("reader.pageTransition", "unknown").commit()
            org.junit.Assert.assertEquals(com.hadithly.app.core.preferences.ReaderPageTransition.SLIDE, com.hadithly.app.core.preferences.ReaderExperiencePreferences(shared).pageTransition.value)
        } finally { shared.edit().clear().commit() }
    }

    @Test fun readerControlsPreserveSelectionsSizesAndLastVisibleLayer() = verifyControls("reader")

    @Test fun readerControlsRemainUsableAtLargeText() = verifyControls("reader", fontScale = 2f)

    @Test fun pageTurnMenuWorksInRtl() {
        val experience = com.hadithly.app.HadithlyApplication.instance().readerExperience
        val original = experience.pageTransition.value
        try {
            compose.setContent {
                val context = androidx.compose.ui.platform.LocalContext.current
                val config = android.content.res.Configuration(androidx.compose.ui.platform.LocalConfiguration.current).apply { setLocale(java.util.Locale("ar")) }
                CompositionLocalProvider(
                    androidx.compose.ui.platform.LocalConfiguration provides config,
                    androidx.compose.ui.platform.LocalResources provides context.createConfigurationContext(config).resources,
                    androidx.compose.ui.platform.LocalLayoutDirection provides androidx.compose.ui.unit.LayoutDirection.Rtl,
                ) {
                    HadithlyTheme {
                        ReaderPreferenceContent(
                            preferences = ReaderPreferences(), prefix = "reader",
                            onLanguage = {}, onArabicFontSize = {}, onTranslationFontSize = {},
                            onTheme = {}, onArabicFont = {}, onVisibility = { _, _ -> },
                        )
                    }
                }
            }
            compose.onNodeWithTag("reader.pageTransition").performClick()
            compose.onNodeWithTag("reader.pageTransition.fast-fade").performClick()
            compose.onNodeWithTag("reader.pageTransition").performClick()
            compose.onNodeWithTag("reader.pageTransition.fast-fade").assertIsSelected()
            val instrumentation = androidx.test.platform.app.InstrumentationRegistry.getInstrumentation()
            val file = java.io.File(instrumentation.targetContext.getExternalFilesDir(null), "reader-page-turn-rtl.png")
            file.outputStream().use { instrumentation.uiAutomation.takeScreenshot().compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it) }
            android.os.ParcelFileDescriptor.AutoCloseInputStream(
                instrumentation.uiAutomation.executeShellCommand("cp ${file.absolutePath} /sdcard/Pictures/Hadithly-reader-page-turn-rtl.png")
            ).use { it.readBytes() }
        } finally { compose.runOnUiThread { experience.setPageTransition(original) } }
    }

    @Test fun globalControlsPreserveSelectionsSizesAndLastVisibleLayer() = verifyControls("settings", fontScale = 2f)

    @Test fun darkSwitchUsesPaletteAndKeepsItsNativeRoleWhenDisabled() {
        compose.setContent {
            var checked by remember { mutableStateOf(false) }
            HadithlyTheme(theme = ReaderTheme.DARK) {
                Surface(modifier = Modifier.fillMaxSize(), color = LocalHadithlyColors.current.surface) {
                    Box(contentAlignment = Alignment.Center) {
                        Column {
                            Switch(checked, { checked = it }, Modifier.testTag("switch"), colors = paletteSwitchColors())
                            Switch(true, {}, Modifier.testTag("disabledSwitch"), enabled = false, colors = paletteSwitchColors())
                        }
                    }
                }
            }
        }
        val role = SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.Switch)
        val toggle = compose.onNodeWithTag("switch").assert(role).assertIsOff()
        val dark = ReaderPalettes.dark
        capture("dark-switch-off")
        assertTrue("Off switch uses the elevated surface", dark.surfaceElevated.toArgb() in pixels(toggle))
        toggle.performClick().assertIsOn()
        capture("dark-switch-on-disabled")
        assertTrue(android.graphics.Color.rgb(28, 166, 99) in pixels(toggle))
        assertTrue(android.graphics.Color.WHITE in pixels(toggle))
        val disabled = compose.onNodeWithTag(
            "disabledSwitch"
        ).assert(role).assertIsNotEnabled().assertIsOn()
        assertTrue(android.graphics.Color.rgb(28, 166, 99) !in pixels(disabled))
    }

    private fun pixels(node: SemanticsNodeInteraction): IntArray {
        val bitmap = node.captureToImage().asAndroidBitmap()
        return IntArray(bitmap.width * bitmap.height).apply {
            bitmap.getPixels(this, 0, bitmap.width, 0, 0, bitmap.width, bitmap.height)
        }
    }

    private fun capture(name: String) {
        compose.waitForIdle()
        val instrumentation = androidx.test.platform.app.InstrumentationRegistry.getInstrumentation()
        val file = java.io.File(instrumentation.targetContext.getExternalFilesDir(null), "$name.png")
        file.outputStream().use { compose.onRoot().captureToImage().asAndroidBitmap().compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it) }
        android.os.ParcelFileDescriptor.AutoCloseInputStream(
            instrumentation.uiAutomation.executeShellCommand("cp ${file.absolutePath} /sdcard/Pictures/Hadithly-$name.png")
        ).use { it.readBytes() }
    }

    private fun verifyControls(prefix: String, fontScale: Float = 1f) {
        var preferences by mutableStateOf(
            ReaderPreferences(appTheme = ReaderTheme.DARK, arabicFontSize = 26f)
        )
        compose.setContent {
            val baseContext = androidx.compose.ui.platform.LocalContext.current
            val config = android.content.res.Configuration(androidx.compose.ui.platform.LocalConfiguration.current).apply { setLocale(java.util.Locale.ENGLISH) }
            val resources = baseContext.createConfigurationContext(config).resources
            CompositionLocalProvider(androidx.compose.ui.platform.LocalConfiguration provides config,
                androidx.compose.ui.platform.LocalResources provides resources,
                androidx.compose.ui.platform.LocalLayoutDirection provides androidx.compose.ui.unit.LayoutDirection.Ltr) {
            HadithlyTheme(theme = if (preferences.usesSeparateReaderTheme) preferences.readerTheme else preferences.appTheme) {
                CompositionLocalProvider(LocalDensity provides Density(LocalDensity.current.density, fontScale)) {
                Surface(modifier = Modifier.fillMaxSize(), color = LocalHadithlyColors.current.background) {
                ReaderPreferenceContent(
                    preferences = preferences,
                    prefix = prefix,
                    onLanguage = { preferences = preferences.copy(translationLocale = it) },
                    onArabicFontSize = { preferences = preferences.copy(arabicFontSize = it) },
                    onTranslationFontSize = { preferences = preferences.copy(translationFontSize = it) },
                    onTranslationFont = { preferences = preferences.copy(translationFont = it) },
                    onTheme = { preferences = preferences.copy(readerTheme = it, usesSeparateReaderTheme = true) },
                    onArabicFont = { preferences = preferences.copy(arabicFont = it) },
                    onVisibility = { arabic, translation ->
                        val next = preferences.copy(arabicVisible = arabic ?: preferences.arabicVisible, translationVisible = translation ?: preferences.translationVisible)
                        if (next.arabicVisible || next.translationVisible) preferences = next
                    },
                    onDismiss = {},
                )
                }
                }
            }
            }
        }
        compose.onNodeWithTag("$prefix.settings.title").assertIsDisplayed()
        if (prefix == "reader") {
            if (fontScale == 1f) capture("reader-quick-settings")
            val experience = com.hadithly.app.HadithlyApplication.instance().readerExperience
            val original = experience.pageTransition.value
            try {
                compose.onNodeWithTag("reader.pageTransition").performScrollTo().performClick()
                compose.onNodeWithTag("reader.pageTransition.fast-fade").performClick()
                org.junit.Assert.assertEquals(com.hadithly.app.core.preferences.ReaderPageTransition.FAST_FADE, experience.pageTransition.value)
                compose.onNodeWithTag("reader.pageTransition").performClick()
                compose.onNodeWithTag("reader.pageTransition.fast-fade").assertIsSelected()
                compose.onNodeWithTag("reader.pageTransition.curl").performClick()
                org.junit.Assert.assertEquals(com.hadithly.app.core.preferences.ReaderPageTransition.CURL, experience.pageTransition.value)
                compose.onNodeWithTag("reader.pageTransition").performClick()
                compose.onNodeWithTag("reader.pageTransition.curl").assertIsSelected()
                if (fontScale == 1f) {
                    val instrumentation = androidx.test.platform.app.InstrumentationRegistry.getInstrumentation()
                    val file = java.io.File(instrumentation.targetContext.getExternalFilesDir(null), "reader-curl-menu.png")
                    file.outputStream().use { instrumentation.uiAutomation.takeScreenshot().compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it) }
                    android.os.ParcelFileDescriptor.AutoCloseInputStream(
                        instrumentation.uiAutomation.executeShellCommand("cp ${file.absolutePath} /sdcard/Pictures/Hadithly-reader-curl-menu.png")
                    ).use { it.readBytes() }
                }
                compose.onNodeWithTag("reader.pageTransition.slide").performClick()
            } finally { compose.runOnUiThread { experience.setPageTransition(original) } }
        }
        compose.onNodeWithTag("$prefix.visibility.arabic")
            .assert(SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.Switch))
            .assertIsOn().performScrollTo().performClick().assertIsOff()
        compose.onNodeWithTag("$prefix.visibility.translation").performClick().assertIsOn()
        capture("$prefix-root")
        compose.onNodeWithTag("$prefix.settings.arabic").performScrollTo().performClick()
        compose.onNodeWithTag("$prefix.settings.back").assertIsDisplayed()
        compose.onNodeWithTag("$prefix.arabicSize.larger").performScrollTo().performClick()
        capture("$prefix-arabic")
        compose.onNodeWithText("30", substring = true).assertIsDisplayed()
        compose.onNodeWithTag("$prefix.font.amiri").assertDoesNotExist()
        compose.onNodeWithTag("$prefix.fonts").performScrollTo().performClick()
        compose.onNodeWithTag("$prefix.font.amiri").performScrollTo().performClick().assertIsSelected()
        compose.onNodeWithTag("$prefix.settings.back").performClick()
        compose.onNodeWithText("Amiri · 30 pt").assertIsDisplayed()
        compose.onNodeWithTag("$prefix.settings.translation").performClick()
        capture("$prefix-languages")
        compose.onNodeWithTag("$prefix.translationSize.larger").performScrollTo().performClick()
        compose.onNodeWithText("18", substring = true).assertIsDisplayed()
        val beforeFont = if (prefix == "reader" && fontScale < 1.3f) compose.onNodeWithTag("$prefix.translationPreview").captureToImage().asAndroidBitmap() else null
        compose.onNodeWithTag("$prefix.translationFont.literata").assertDoesNotExist()
        compose.onNodeWithTag("$prefix.translationFonts").performScrollTo().performClick()
        compose.onNodeWithTag("$prefix.translationFont.literata").performScrollTo().performClick().assertIsSelected()
        if (beforeFont != null) {
            val afterFont = compose.onNodeWithTag("$prefix.translationPreview").captureToImage().asAndroidBitmap()
            assertTrue("The translation preview changes with its font", !beforeFont.sameAs(afterFont))
        }
        compose.onNodeWithTag("$prefix.language.ar").assertDoesNotExist()
        compose.onNodeWithTag("$prefix.translationLanguages").performScrollTo().performClick()
        compose.onNodeWithTag(
            "$prefix.language.list"
        ).performScrollToNode(hasTestTag("$prefix.language.ar"))
        compose.onNodeWithTag("$prefix.language.ar").performClick()
        compose.onNodeWithTag("$prefix.translationPreview").assertTextEquals(
            com.hadithly.app.features.onboarding.PreparedTranslationExample.translations.getValue(
                "ar"
            )
        )
        if (prefix == "reader" && fontScale < 1.3f) capture("reader-arabic-translation")
        compose.onNodeWithTag("$prefix.translationLanguages").performScrollTo().performClick()
        compose.onNodeWithTag(
            "$prefix.language.list"
        ).performScrollToNode(hasTestTag("$prefix.language.ru"))
        compose.onNodeWithTag("$prefix.language.ru").performClick()
        val translationPreview = compose.onNodeWithTag("$prefix.translationPreview")
        if (prefix == "reader" && fontScale < 1.3f) {
            translationPreview.assertIsDisplayed()
        } else {
            translationPreview.performScrollTo()
        }
        translationPreview.assertTextEquals(
            com.hadithly.app.features.onboarding.PreparedTranslationExample.translations.getValue(
                "ru"
            )
        )
        compose.onNodeWithTag("$prefix.settings.back").performClick()
        compose.onNodeWithTag("$prefix.settings.appearance").assertDoesNotExist()
        compose.onNodeWithTag("reader.quickTheme.paper").assertDoesNotExist()
        compose.runOnUiThread {
            preferences =
                preferences.copy(readerTheme = ReaderTheme.PAPER, usesSeparateReaderTheme = true)
        }
        compose.waitForIdle()

        capture("$prefix-paper")
        val rendered = compose.onRoot().captureToImage().asAndroidBitmap()
        val pixel = rendered.getPixel(10, rendered.height / 2)
        org.junit.Assert.assertTrue("Paper must render a light background", android.graphics.Color.red(pixel) > 220)
        org.junit.Assert.assertTrue("Paper must retain its warm tint", android.graphics.Color.red(pixel) - android.graphics.Color.blue(pixel) > 10)
    }
}
