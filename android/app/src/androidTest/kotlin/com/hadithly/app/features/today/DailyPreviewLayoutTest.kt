package com.hadithly.app.features.today

import android.content.ContextWrapper
import android.content.Intent
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.core.content.IntentCompat
import androidx.test.platform.app.InstrumentationRegistry
import com.hadithly.app.HadithlyApplication
import com.hadithly.app.R
import com.hadithly.app.core.data.AuthenticityClaim
import com.hadithly.app.core.data.DailyHadith
import com.hadithly.app.core.data.DailyTranslation
import com.hadithly.app.core.preferences.ReaderPreferences
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.theme.HadithlyTheme
import com.hadithly.app.core.theme.LocalHadithlyColors
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class DailyPreviewLayoutTest {
    @get:Rule val compose = createComposeRule()

    @Test fun missingTranslationUsesReadableCopyOnlyWhenTranslationsAreShown() {
        val reading = fixture("نص قصير.", "Unused translation.").copy(translation = null)
        val preferences = mutableStateOf(ReaderPreferences(translationLocale = "ru"))
        val label = InstrumentationRegistry.getInstrumentation()
            .targetContext.getString(R.string.native_4a4cd514fe4b)
        compose.setContent { PreviewHost(reading, preferences.value) }

        compose.onNodeWithText(label).assertExists()

        compose.runOnIdle { preferences.value = preferences.value.copy(translationVisible = false) }
        compose.onNodeWithText(label).assertDoesNotExist()
    }

    @Test
    fun cardUsesOnlyTheVerifiedReadingReference() {
        val detailed = "Prepared example · 57 / 57 / 1"
        val compact = "Prepared example · 57"
        val reading = mutableStateOf(
            fixture("نص قصير.", "Short translation.").copy(
                referenceDisplay = detailed,
                readingReference = compact
            )
        )
        compose.setContent { PreviewHost(reading.value, ReaderPreferences()) }

        compose.onNodeWithText(compact).assertExists()
        compose.onNodeWithText(detailed).assertDoesNotExist()

        compose.runOnIdle { reading.value = reading.value.copy(readingReference = null) }
        compose.onNodeWithText("Prepared example").assertExists()
        compose.onNodeWithText(detailed).assertDoesNotExist()
    }

    @Test
    fun mismatchedDailyReferenceOffersNoShareAction() {
        val reading = fixture("نص قصير.", "Short translation.").copy(
            provider = "sunnah_now",
            canonicalId = "sunnah_com:bukhari:1",
            collectionSlug = "bukhari"
        )
        val resources = InstrumentationRegistry.getInstrumentation().targetContext.resources
        val shareLabel = resources.getString(R.string.native_29887a5ff984)
        compose.setContent { PreviewHost(reading, ReaderPreferences()) }

        val card = compose.onNodeWithTag("today.dailyCard")
        val actions = card.fetchSemanticsNode().config[SemanticsActions.CustomActions]
        assertFalse(actions.any { it.label == shareLabel })
        card.performTouchInput { longClick() }
        compose.onNodeWithText(resources.getString(R.string.native_e21f935f11d7)).assertExists()
        compose.onNodeWithText(shareLabel).assertDoesNotExist()
    }

    @Test
    fun verifiedDailyReferenceSharesOnlyTheExactSourceUrl() {
        val reading = fixture("نص قصير.", "Short translation.").copy(
            provider = "sunnah_now",
            canonicalId = "sunnah_now:bukhari:1",
            collectionSlug = "bukhari"
        )
        val resources = InstrumentationRegistry.getInstrumentation().targetContext.resources
        val shareLabel = resources.getString(R.string.native_29887a5ff984)
        var chooser: Intent? = null
        compose.setContent {
            val base = LocalContext.current
            val capture = object : ContextWrapper(base) {
                override fun startActivity(intent: Intent) {
                    chooser = intent
                }
            }
            CompositionLocalProvider(LocalContext provides capture) {
                PreviewHost(reading, ReaderPreferences())
            }
        }

        val card = compose.onNodeWithTag("today.dailyCard")
        val actions = card.fetchSemanticsNode().config[SemanticsActions.CustomActions]
        assertTrue(actions.any { it.label == shareLabel })
        card.performTouchInput { longClick() }
        compose.onNodeWithText(shareLabel).performClick()
        compose.runOnIdle {
            val request = requireNotNull(chooser)
            assertEquals(Intent.ACTION_CHOOSER, request.action)
            val send =
                requireNotNull(
                    IntentCompat.getParcelableExtra(
                        request,
                        Intent.EXTRA_INTENT,
                        Intent::class.java
                    )
                )
            assertEquals(Intent.ACTION_SEND, send.action)
            assertEquals("text/plain", send.type)
            assertEquals(
                "https://hadithly.app/hadith/sunnah_now/bukhari/1",
                send.getStringExtra(Intent.EXTRA_TEXT)
            )
        }
    }

    @Test fun hiddenLongLanguageDoesNotCreateDisclosure() {
        val reading = mutableStateOf(fixture("كلمة ".repeat(160), "Short translation."))
        val preferences = mutableStateOf(ReaderPreferences(arabicVisible = false))
        compose.setContent { PreviewHost(reading.value, preferences.value) }

        compose.onNodeWithTag("hadith.text.arabic", useUnmergedTree = true).assertDoesNotExist()
        compose.onNodeWithTag("today.expand").assertDoesNotExist()
        assertEquals("Short translation.", layout("translation").layoutInput.text.text)

        compose.runOnIdle {
            reading.value = fixture("نص قصير.", "Translation ".repeat(70))
            preferences.value = ReaderPreferences(translationVisible = false)
        }
        compose.onNodeWithTag(
            "hadith.text.translation",
            useUnmergedTree = true
        ).assertDoesNotExist()
        compose.onNodeWithTag("today.expand").assertDoesNotExist()
        assertEquals("نص قصير.", layout("arabic").layoutInput.text.text)
    }

    @Test fun translationAtSevenLinesFitsButAnEighthLineCanBeOpened() {
        val sevenLines = (1..7).joinToString("\n") { "Line $it" }
        val fullText = "$sevenLines\nLast line"
        val reading = mutableStateOf(fixture("نص قصير.", sevenLines))
        compose.setContent { PreviewHost(reading.value, ReaderPreferences(arabicVisible = false)) }

        assertEquals(7, layout("translation").lineCount)
        assertFalse(layout("translation").isLineEllipsized(6))
        compose.onNodeWithTag("today.expand").assertDoesNotExist()

        compose.runOnIdle { reading.value = fixture("نص قصير.", fullText) }
        assertEllipsizedThenExpanded("translation", fullText)
        compose.onNodeWithTag("hadith.text.arabic", useUnmergedTree = true).assertDoesNotExist()

        compose.runOnIdle { reading.value = fixture("نص قصير.", sevenLines) }
        compose.onNodeWithTag("today.expand").assertDoesNotExist()
    }

    @Test fun shortArabicTextWithEightActualLinesExpandsAtTwoXInRtl() {
        val fullText = (List(7) { "نص" } + "نهاية").joinToString("\n")
        compose.setContent {
            CompositionLocalProvider(
                LocalDensity provides Density(LocalDensity.current.density, 2f),
                LocalLayoutDirection provides LayoutDirection.Rtl
            ) {
                PreviewHost(
                    fixture(fullText, "Short translation."),
                    ReaderPreferences(translationVisible = false)
                )
            }
        }

        assertEllipsizedThenExpanded("arabic", fullText)
        compose.onNodeWithTag(
            "hadith.text.translation",
            useUnmergedTree = true
        ).assertDoesNotExist()
    }

    @Test fun widthChangeRecomputesOverflowForTheSameText() {
        val width = mutableStateOf(190.dp)
        val text = "A plain test. ".repeat(18).trim()
        val reading = fixture("نص قصير.", text)
        compose.setContent {
            PreviewHost(reading, ReaderPreferences(arabicVisible = false), width.value)
        }

        compose.onNodeWithTag("today.expand").assertExists()
        assertTrue(layout("translation").isLineEllipsized(6))

        compose.runOnIdle { width.value = 360.dp }
        compose.onNodeWithTag("today.expand").assertDoesNotExist()
        assertFalse(layout("translation").multiParagraph.didExceedMaxLines)

        compose.runOnIdle { width.value = 190.dp }
        compose.onNodeWithTag("today.expand").assertExists()
    }

    private fun assertEllipsizedThenExpanded(section: String, fullText: String) {
        val collapsed = layout(section)
        assertEquals(7, collapsed.lineCount)
        assertTrue(collapsed.isLineEllipsized(6))
        assertTrue(collapsed.getLineEnd(6, visibleEnd = true) < fullText.lastIndexOf('\n') + 1)

        compose.onNodeWithTag("today.expand").performScrollTo().performClick()

        val expanded = layout(section)
        assertTrue(expanded.lineCount > 7)
        assertFalse(expanded.multiParagraph.didExceedMaxLines)
        assertEquals(
            fullText.length,
            expanded.getLineEnd(expanded.lineCount - 1, visibleEnd = true)
        )

        compose.onNodeWithTag("today.expand").performScrollTo().performClick()
        assertTrue(layout(section).isLineEllipsized(6))
    }

    private fun layout(section: String): TextLayoutResult {
        val layouts = mutableListOf<TextLayoutResult>()
        compose.onNodeWithTag("hadith.text.$section", useUnmergedTree = true)
            .performSemanticsAction(SemanticsActions.GetTextLayoutResult) { it(layouts) }
        return layouts.single()
    }

    @Composable
    private fun PreviewHost(
        hadith: DailyHadith,
        preferences: ReaderPreferences,
        width: Dp = 250.dp
    ) {
        HadithlyTheme(ReaderTheme.LIGHT) {
            Column(
                Modifier.widthIn(
                    max = width
                ).heightIn(max = 500.dp).fillMaxHeight().verticalScroll(rememberScrollState())
            ) {
                DailyCard(
                    hadith = hadith,
                    preferences = preferences,
                    colors = LocalHadithlyColors.current,
                    offline = false,
                    library = HadithlyApplication.instance().library,
                    onOpenTarget = { error("The disclosure should not open Reader") }
                )
            }
        }
    }

    private fun fixture(arabic: String, translation: String) = DailyHadith(
        _id = "daily-layout-test",
        provider = "fixture",
        canonicalId = "fixture:daily:1",
        providerHadithId = "1",
        collectionSlug = "fixture",
        collectionName = "Prepared example",
        arabicText = arabic,
        translation = DailyTranslation(translation, "en", "fixture", "Prepared example", false),
        referenceDisplay = "Prepared example",
        authenticity = AuthenticityClaim(
            kind = "unknown",
            claimScope = "unknown",
            sourceLabel = "Prepared example",
            sourceName = "Fixture",
            sourceUrl = "",
            verificationMethod = "unverified"
        )
    )
}
