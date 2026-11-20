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
import com.hadithly.app.core.theme.HadithlyTheme
import com.hadithly.app.core.theme.ReaderPalettes
import com.hadithly.app.core.theme.paletteSwitchColors
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class ReaderPreferenceContentTest {
    @get:Rule val compose = createComposeRule()

    @Test fun quickSizeUpdatesVisibleLayersTogether() {
        val context = androidx.test.core.app.ApplicationProvider.getApplicationContext<android.content.Context>()
        val shared = context.getSharedPreferences("quick-size-test", android.content.Context.MODE_PRIVATE)
        shared.edit().clear().commit()
        val store = com.hadithly.app.core.preferences.PreferencesStore(shared, preferredLanguages = listOf("en"))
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
            compose.runOnIdle {
                org.junit.Assert.assertEquals(30f, store.preferences.value.arabicFontSize)
                org.junit.Assert.assertEquals(18f, store.preferences.value.translationFontSize)
                org.junit.Assert.assertEquals(1, updates)
                store.setVisibility(arabic = false)
            }
            compose.onNodeWithTag("reader.quickSize.smaller").performClick()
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
        assertTrue(dark.textSecondary.toArgb() in pixels(toggle))
        assertTrue(dark.background.toArgb() in pixels(toggle))
        val disabled = compose.onNodeWithTag("disabledSwitch").assert(role).assertIsNotEnabled().assertIsOn()
        assertTrue(dark.textSecondary.toArgb() !in pixels(disabled))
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
        compose.setContent {
            var preferences by remember { mutableStateOf(ReaderPreferences(appTheme = ReaderTheme.DARK)) }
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
                compose.onNodeWithTag("reader.pageTransition.slide").performClick()
            } finally { compose.runOnUiThread { experience.setPageTransition(original) } }
            compose.onNodeWithTag("reader.settings.customization").performScrollTo().performClick()
        }
        compose.onNodeWithTag("$prefix.visibility.arabic")
            .assert(SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.Switch))
            .assertIsOn().performScrollTo().performClick().assertIsOff()
        compose.onNodeWithTag("$prefix.visibility.translation").performClick().assertIsOn()
        capture("$prefix-root")
        compose.onNodeWithTag("$prefix.settings.arabic").performScrollTo().performClick()
        compose.onNodeWithTag("$prefix.settings.back").assertIsDisplayed()
        compose.onNodeWithTag("$prefix.arabicSize.larger").performClick()
        capture("$prefix-arabic")
        compose.onNodeWithText("30", substring = true).assertIsDisplayed()
        compose.onNodeWithTag("$prefix.font.amiri").performClick().assertIsSelected()
        compose.onNodeWithTag("$prefix.settings.back").performClick()
        compose.onNodeWithText("Amiri · 30 pt").assertIsDisplayed()
        compose.onNodeWithTag("$prefix.settings.translation").performClick()
        capture("$prefix-languages")
        compose.onNodeWithTag("$prefix.translationSize.larger").performClick()
        compose.onNodeWithText("18", substring = true).assertIsDisplayed()
        val beforeFont = if (prefix == "reader" && fontScale < 1.3f) compose.onNodeWithTag("$prefix.translationPreview").captureToImage().asAndroidBitmap() else null
        compose.onNodeWithTag("$prefix.translationFont.literata").performScrollTo().performClick().assertIsSelected()
        if (beforeFont != null) {
            val afterFont = compose.onNodeWithTag("$prefix.translationPreview").captureToImage().asAndroidBitmap()
            assertTrue("The translation preview changes with its font", !beforeFont.sameAs(afterFont))
        }
        compose.onNodeWithTag("$prefix.language.ar").performScrollTo().performClick().assertIsSelected()
        compose.onNodeWithTag("$prefix.translationPreview").assertTextEquals(com.hadithly.app.features.onboarding.PreparedTranslationExample.translations.getValue("ar"))
        if (prefix == "reader" && fontScale < 1.3f) capture("reader-arabic-translation")
        compose.onNodeWithTag("$prefix.language.ru").performScrollTo().performClick().assertIsSelected()
        val translationPreview = compose.onNodeWithTag("$prefix.translationPreview")
        if (prefix == "reader" && fontScale < 1.3f) translationPreview.assertIsDisplayed() else translationPreview.performScrollTo()
        translationPreview.assertTextEquals(com.hadithly.app.features.onboarding.PreparedTranslationExample.translations.getValue("ru"))
        compose.onNodeWithTag("$prefix.settings.back").performClick()
        compose.onNodeWithText("RU · 18 pt").assertIsDisplayed()
        if (prefix == "reader") {
            compose.onNodeWithTag("reader.settings.back").performClick()
            compose.onNodeWithTag("reader.quickTheme.paper").performScrollTo().performClick().assertIsSelected()
        } else {
            compose.onNodeWithTag("$prefix.settings.appearance").performClick()
            compose.onNodeWithTag("$prefix.theme.paper").performClick().assertIsSelected()
        }
        capture("$prefix-paper")
        val rendered = compose.onRoot().captureToImage().asAndroidBitmap()
        val pixel = rendered.getPixel(10, rendered.height / 2)
        org.junit.Assert.assertTrue("Paper must render a light background", android.graphics.Color.red(pixel) > 220)
        org.junit.Assert.assertTrue("Paper must retain its warm tint", android.graphics.Color.red(pixel) - android.graphics.Color.blue(pixel) > 10)
    }
}
