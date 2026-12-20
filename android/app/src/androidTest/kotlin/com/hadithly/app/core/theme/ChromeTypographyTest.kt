package com.hadithly.app.core.theme

import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import android.graphics.Typeface
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.Typography
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFontFamilyResolver
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontSynthesis
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.test.platform.app.InstrumentationRegistry
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.preferences.TranslationFont
import com.hadithly.app.features.main.HadithlyBottomNavigation
import com.hadithly.app.features.main.RootTabHeading
import com.hadithly.app.features.settings.PreferenceChoice
import java.io.File
import java.util.Locale
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class ChromeTypographyTest {
    @get:Rule val compose = createComposeRule()

    @Test fun latinChromeUsesSoraAndPreservesMaterialSizeWeightAndLeading() {
        val defaults = Typography()
        val typography = chromeTypography(Locale.US)
        val family = typography.bodyLarge.fontFamily
        assertNotEquals(defaults.bodyLarge.fontFamily, family)
        assertEquals(
            defaults.headlineLarge,
            typography.headlineLarge.copy(fontFamily = defaults.headlineLarge.fontFamily)
        )
        assertEquals(
            defaults.bodyMedium,
            typography.bodyMedium.copy(fontFamily = defaults.bodyMedium.fontFamily)
        )
        assertEquals(
            defaults.labelSmall,
            typography.labelSmall.copy(fontFamily = defaults.labelSmall.fontFamily)
        )
        assertEquals(family, typography.displayLarge.fontFamily)
        assertEquals(family, typography.titleSmall.fontFamily)
        assertEquals(family, typography.labelLarge.fontFamily)
    }

    @Test fun nonLatinUiKeepsItsPlatformFamily() {
        val defaults = Typography()
        for (tag in listOf("ar", "ur", "ru", "kk", "ky", "hi", "bn", "ja", "zh-Hans", "uz-Cyrl")) {
            assertEquals(tag, defaults, chromeTypography(Locale.forLanguageTag(tag)))
        }
        for (tag in listOf("en", "fr", "id", "tr", "uz-Latn")) {
            assertNotEquals(tag, defaults, chromeTypography(Locale.forLanguageTag(tag)))
        }
    }

    @Test fun latinFacesResolveAllWeightsAndKeepMixedScriptFallback() {
        val weights =
            listOf(FontWeight.Normal, FontWeight.Medium, FontWeight.SemiBold, FontWeight.Bold)
        var faces = emptyList<Typeface>()
        compose.setContent {
            val family = chromeTypography(Locale.US).bodyLarge.fontFamily
            val resolver = LocalFontFamilyResolver.current
            val resolved = weights.map {
                resolver.resolve(
                    family,
                    fontWeight = it,
                    fontSynthesis = FontSynthesis.None
                ).value as Typeface
            }
            SideEffect { faces = resolved }
        }
        compose.runOnIdle {
            assertEquals(weights.size, faces.distinct().size)
            val inkByWeight = faces.map { face ->
                val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
                    typeface = face
                    textSize = 52f
                }
                for (glyph in listOf("H", "Ә", "ح", "書")) {
                    assertTrue(glyph, paint.hasGlyph(glyph))
                }
                val bitmap = Bitmap.createBitmap(440, 72, Bitmap.Config.ARGB_8888)
                try {
                    Canvas(bitmap).drawText("Hadithly Library", 12f, 56f, paint)
                    val pixels = IntArray(bitmap.width * bitmap.height)
                    bitmap.getPixels(pixels, 0, bitmap.width, 0, 0, bitmap.width, bitmap.height)
                    pixels.sumOf { it ushr 24 }
                } finally {
                    bitmap.recycle()
                }
            }
            assertTrue(inkByWeight.toString(), inkByWeight.zipWithNext().all { (a, b) -> a < b })
        }
    }

    @Test fun realSettingsTitlesTabsAndDialogsUseTheChromeFont() {
        val sampleFont = TranslationTypefaces.forFont(TranslationFont.LITERATA)
        compose.setContent {
            LocalizedPreview(ReaderTheme.LIGHT, "en") {
                val colors = LocalHadithlyColors.current
                var dialogOpen by remember { mutableStateOf(false) }
                Surface(color = colors.background) {
                    Column {
                        Column(
                            Modifier.fillMaxWidth().padding(20.dp).testTag("sora.chrome.proof")
                        ) {
                            RootTabHeading("Settings")
                            Text("Translation Font", style = ChromeType.section)
                            PreferenceChoice(
                                "Literata",
                                true,
                                "sora.font.literata",
                                sampleFontFamily = sampleFont,
                                sample = "Aa"
                            ) {}
                            PreferenceChoice(
                                "Monospace",
                                false,
                                "sora.font.monospace",
                                sampleFontFamily = FontFamily.Monospace,
                                sample = "Aa"
                            ) {}
                        }
                        HadithlyBottomNavigation(selected = 0, onSelect = {})
                        TextButton(onClick = { dialogOpen = true }) { Text("Open dialog") }
                    }
                }
                if (dialogOpen) {
                    AlertDialog(
                        onDismissRequest = { dialogOpen = false },
                        title = { Text("Dialog title") },
                        text = { Text("Dialog message") },
                        confirmButton = {
                            TextButton(onClick = { dialogOpen = false }) { Text("Done") }
                        }
                    )
                }
            }
        }
        val chrome = chromeTypography(Locale.US).bodyLarge.fontFamily
        assertNotEquals(sampleFont, chrome)
        assertEquals(
            chrome,
            compose.onNodeWithText("Literata", useUnmergedTree = true).renderedFont()
        )
        assertEquals(
            chrome,
            compose.onNodeWithText("Monospace", useUnmergedTree = true).renderedFont()
        )
        assertEquals(
            chrome,
            compose.onNodeWithTag("tabs.today.label", useUnmergedTree = true).renderedFont()
        )
        assertEquals(
            chrome,
            compose.onNodeWithText("Settings", useUnmergedTree = true).renderedFont()
        )
        val image = compose.onNodeWithTag("sora.chrome.proof").captureToImage().asAndroidBitmap()
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        File(context.cacheDir, "sora-chrome-proof.png").outputStream().use {
            assertTrue(image.compress(Bitmap.CompressFormat.PNG, 100, it))
        }
        compose.onNodeWithText("Open dialog").performClick()
        assertEquals(
            chrome,
            compose.onNodeWithText("Dialog title", useUnmergedTree = true).renderedFont()
        )
        assertEquals(
            chrome,
            compose.onNodeWithText("Dialog message", useUnmergedTree = true).renderedFont()
        )
    }

    private fun SemanticsNodeInteraction.renderedFont(): FontFamily? {
        val layouts = mutableListOf<TextLayoutResult>()
        performSemanticsAction(SemanticsActions.GetTextLayoutResult) { it(layouts) }
        return layouts.single().layoutInput.style.fontFamily
    }

    @Test fun largeArabicChromeWrapsWithoutLosingText() {
        val title = "متابعة القراءة من حيث توقفت"
        var layout: TextLayoutResult? = null
        compose.setContent {
            val configuration = Configuration(LocalConfiguration.current).apply {
                setLocale(Locale.forLanguageTag("ar"))
            }
            CompositionLocalProvider(
                LocalConfiguration provides configuration,
                LocalLayoutDirection provides LayoutDirection.Rtl,
                LocalDensity provides Density(LocalDensity.current.density, 2f)
            ) {
                HadithlyTheme {
                    Box(Modifier.width(176.dp)) {
                        Text(title, style = MaterialTheme.typography.titleLarge, onTextLayout = {
                            layout =
                                it
                        })
                    }
                }
            }
        }
        compose.onNodeWithText(title).assertIsDisplayed()
        compose.runOnIdle {
            val measured = checkNotNull(layout)
            assertTrue(measured.lineCount > 1)
            assertFalse(measured.hasVisualOverflow)
        }
    }
}
