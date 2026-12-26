package com.hadithly.app.features.saved

import android.content.ContextWrapper
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.SemanticsNodeInteraction
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.unit.sp
import androidx.test.core.app.ApplicationProvider
import com.hadithly.app.HadithlyApplication
import com.hadithly.app.core.data.GuestBookmarkDraft
import com.hadithly.app.core.data.GuestDataStore
import com.hadithly.app.core.data.UserLibraryModel
import com.hadithly.app.core.preferences.ArabicFont
import com.hadithly.app.core.preferences.ReaderPreferences
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.theme.ArabicTypefaces
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.ReaderPalettes
import java.io.File
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.longClick
import androidx.compose.ui.res.stringResource
import com.hadithly.app.R
import com.hadithly.app.core.data.SavedFolder
import com.hadithly.app.core.data.HadithRef
import com.hadithly.app.core.data.SavedItemEntry
import com.hadithly.app.core.theme.HadithlyTheme
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test

class SavedItemRowTest {
    @get:Rule val compose = createComposeRule()

    @Test fun menuAddsIndependentFacetsWithoutNavigatingAndExplicitlyOpensExactReference() {
        val ref =
            HadithRef(
                "menu-fixture",
                "bukhari",
                "Bukhari",
                "1",
                "57",
                "Arabic",
                "English",
                "Bukhari 57"
            )
        val item = SavedItemEntry("menu-fixture", 1.0, 2.0, noteContent = "My note", hadith = ref)
        var addedBookmark: HadithRef? = null
        var addedFavorite: HadithRef? = null
        var opened: HadithRef? = null
        compose.setContent {
            HadithlyTheme {
                SharedSavedItemRow(
                    item, emptyList(), false, {
                        opened = it
                    }, { _, _, _ -> }, {}, {}, {}, {
                        opened =
                            it
                    },
                    actionScope = "menu-owner", isActionCurrent = { it == "menu-owner" },
                    onAddBookmark = { addedBookmark = it }, onAddFavorite = { addedFavorite = it },
                    onSaveNote = { _, _ -> true }
                )
            }
        }
        compose.onNodeWithTag("saved.actions.menu-fixture").performClick()
        com.hadithly.app.captureAcceptance("saved-actions")
        compose.onNodeWithTag("saved.menu.bookmark").performClick()
        assertEquals(ref, addedBookmark)
        assertEquals(null, opened)
        compose.onNodeWithTag("saved.actions.menu-fixture").performClick()
        compose.onNodeWithTag("saved.menu.favorite").performClick()
        assertEquals(ref, addedFavorite)
        assertEquals(null, opened)
        compose.onNodeWithTag("saved.actions.menu-fixture").performClick()
        compose.onNodeWithTag("saved.menu.note").assertIsDisplayed()
        compose.onNodeWithTag("saved.menu.open").performClick()
        assertEquals(ref, opened)
    }

    @Test fun copiedTextOmitsInvisibleFieldsAndPreservesVisibleAiAttribution() {
        val ref =
            HadithRef("copy", "bukhari", "Bukhari", "1", "57", "Arabic", "English", "Bukhari 57")
        assertEquals(
            "Arabic\n\nBukhari 57",
            savedCopyText(ref, "Arabic", null, "Publisher", true, "AI translation")
        )
        assertEquals(
            "Translated\n\nBukhari 57 · Publisher · AI translation",
            savedCopyText(ref, null, "Translated", "Publisher", true, "AI translation")
        )
    }

    @Test fun readerAndSavedPreviewUseTheSameTranslationFont() {
        val ref = HadithRef("font-fixture", "bukhari", "Bukhari", "1", "7", "Arabic", "Saved English text", "Bukhari 7")
        val item = SavedItemEntry("font-fixture", 1.0, 2.0, bookmarkCreatedAt = 1.0, hadith = ref)
        val font = com.hadithly.app.core.preferences.TranslationFont.LITERATA
        compose.setContent {
            HadithlyTheme {
                Column {
                    com.hadithly.app.features.reader.TranslationText("Reader English text", 18f, font = font)
                    SharedSavedItemRow(item, emptyList(), true, {}, { _, _, _ -> }, {}, {}, {}, {},
                        preferences = ReaderPreferences(arabicVisible = false, translationFont = font))
                }
            }
        }
        compose.onNodeWithTag("saved.preview.font-fixture").performClick()
        val expected = com.hadithly.app.core.theme.TranslationTypefaces.forFont(font)
        assertEquals(expected, compose.onNodeWithText("Reader English text").textLayout().layoutInput.style.fontFamily)
        assertEquals(expected, compose.onNodeWithText("Saved English text").textLayout().layoutInput.style.fontFamily)
    }

    @Test fun readerAndSavedPreviewUseJustifiedTranslation() {
        val ref = HadithRef("justify-fixture", "bukhari", "Bukhari", "1", "7", "Arabic", "Saved English text", "Bukhari 7")
        val item = SavedItemEntry("justify-fixture", 1.0, 2.0, bookmarkCreatedAt = 1.0, hadith = ref)
        val typography = com.hadithly.app.core.preferences.ReaderTypography(translationJustified = true)
        compose.setContent {
            HadithlyTheme {
                Column {
                    com.hadithly.app.features.reader.TranslationText("Reader English text", 18f, justified = true)
                    SharedSavedItemRow(item, emptyList(), true, {}, { _, _, _ -> }, {}, {}, {}, {},
                        preferences = ReaderPreferences(arabicVisible = false, typography = typography))
                }
            }
        }
        compose.onNodeWithTag("saved.preview.justify-fixture").performClick()
        assertEquals(androidx.compose.ui.text.style.TextAlign.Justify, compose.onNodeWithText("Reader English text").textLayout().layoutInput.style.textAlign)
        assertEquals(androidx.compose.ui.text.style.TextAlign.Justify, compose.onNodeWithText("Saved English text").textLayout().layoutInput.style.textAlign)
    }

    @Test fun readerAndSavedPreviewUseJustifiedArabic() {
        val ref = HadithRef("arabic-justify", "bukhari", "Bukhari", "1", "7", "نص محفوظ", "Translation", "Bukhari 7")
        val item = SavedItemEntry("arabic-justify", 1.0, 2.0, bookmarkCreatedAt = 1.0, hadith = ref)
        val typography = com.hadithly.app.core.preferences.ReaderTypography(arabicJustified = true, arabicWordSpacing = 24)
        compose.setContent {
            HadithlyTheme {
                Column {
                    com.hadithly.app.features.reader.ReaderArabicText("نص القارئ", 26f, ArabicFont.SYSTEM, justified = true, wordSpacing = 24)
                    SharedSavedItemRow(item, emptyList(), true, {}, { _, _, _ -> }, {}, {}, {}, {},
                        preferences = ReaderPreferences(translationVisible = false, typography = typography))
                }
            }
        }
        compose.onNodeWithTag("saved.preview.arabic-justify").performClick()
        assertEquals(androidx.compose.ui.text.style.TextAlign.Justify, compose.onNodeWithText("نص القارئ").textLayout().layoutInput.style.textAlign)
        assertEquals(androidx.compose.ui.text.style.TextAlign.Justify, compose.onNodeWithText("نص محفوظ").textLayout().layoutInput.style.textAlign)
        val readerSpaces = compose.onNodeWithText("نص القارئ").textLayout().layoutInput.text.spanStyles
        val savedSpaces = compose.onNodeWithText("نص محفوظ").textLayout().layoutInput.text.spanStyles
        assertEquals(1, readerSpaces.size)
        assertEquals(readerSpaces.single().item.letterSpacing, savedSpaces.single().item.letterSpacing)
    }

    @Test fun readerAndSavedPreviewUseMatchingSpacingAndIgnoreLegacyArabicBold() {
        val ref = HadithRef("style-fixture", "bukhari", "Bukhari", "1", "7", "نص محفوظ", "Saved English text", "Bukhari 7")
        val item = SavedItemEntry("style-fixture", 1.0, 2.0, bookmarkCreatedAt = 1.0, hadith = ref)
        val typography = com.hadithly.app.core.preferences.ReaderTypography(arabicBold = true, arabicSpacing = 20, translationBold = true, translationSpacing = -20)
        compose.setContent {
            HadithlyTheme {
                Column {
                    com.hadithly.app.features.reader.ReaderArabicText("نص القارئ", 26f, ArabicFont.SYSTEM, spacing = 20)
                    com.hadithly.app.features.reader.TranslationText("Reader English text", 16f, bold = true, spacing = -20)
                    SharedSavedItemRow(item, emptyList(), true, {}, { _, _, _ -> }, {}, {}, {}, {},
                        preferences = ReaderPreferences(typography = typography))
                }
            }
        }
        compose.onNodeWithTag("saved.preview.style-fixture").performClick()
        val readerArabic = compose.onNodeWithText("نص القارئ").textLayout().layoutInput.style
        val savedArabic = compose.onNodeWithText("نص محفوظ").textLayout().layoutInput.style
        val readerTranslation = compose.onNodeWithText("Reader English text").textLayout().layoutInput.style
        val savedTranslation = compose.onNodeWithText("Saved English text").textLayout().layoutInput.style
        assertEquals(androidx.compose.ui.text.font.FontWeight.Medium, savedArabic.fontWeight)
        assertEquals(readerArabic.lineHeight, savedArabic.lineHeight)
        assertEquals(androidx.compose.ui.text.font.FontWeight.Bold, savedTranslation.fontWeight)
        assertEquals(readerTranslation.lineHeight, savedTranslation.lineHeight)
    }

    @Test fun readerAndSavedPreviewApplyMarginsIndependently() {
        val ref = HadithRef("margin-fixture", "bukhari", "Bukhari", "1", "7", "نص محفوظ", "Saved English text", "Bukhari 7")
        val item = SavedItemEntry("margin-fixture", 1.0, 2.0, bookmarkCreatedAt = 1.0, hadith = ref)
        var typography by mutableStateOf(com.hadithly.app.core.preferences.ReaderTypography())
        compose.setContent {
            HadithlyTheme {
                Column {
                    com.hadithly.app.features.reader.ReaderArabicText("نص القارئ", 26f, ArabicFont.SYSTEM, margin = typography.arabicMargin)
                    com.hadithly.app.features.reader.TranslationText("Reader English text", 16f, margin = typography.translationMargin)
                    SharedSavedItemRow(item, emptyList(), true, {}, { _, _, _ -> }, {}, {}, {}, {},
                        preferences = ReaderPreferences(typography = typography))
                }
            }
        }
        compose.onNodeWithTag("saved.preview.margin-fixture").performClick()
        fun width(text: String) = compose.onNodeWithText(text).textLayout().layoutInput.constraints.maxWidth
        val readerArabic = width("نص القارئ")
        val savedArabic = width("نص محفوظ")
        val savedTranslation = width("Saved English text")
        compose.runOnIdle { typography = typography.copy(arabicMargin = 16) }
        assertEquals(readerArabic - width("نص القارئ"), savedArabic - width("نص محفوظ"))
        assertEquals(savedTranslation, width("Saved English text"))
        val readerTranslation = width("Reader English text")
        compose.runOnIdle { typography = typography.copy(translationMargin = 12) }
        assertEquals(readerTranslation - width("Reader English text"), savedTranslation - width("Saved English text"))
        org.junit.Assert.assertTrue("Both margins must reduce available width", savedArabic > width("نص محفوظ") && savedTranslation > width("Saved English text"))
    }

    @Test fun guestPreviewLoadsBothTextsWithoutNavigating() {
        val ref = HadithRef("guest", "bukhari", "Bukhari", "1", "57", "", null, "Guest reference")
        val item = SavedItemEntry("guest", 1.0, 2.0, bookmarkCreatedAt = 1.0, noteContent = "Private note", hadith = ref)
        var opens = 0
        var loads = 0
        compose.setContent {
            HadithlyTheme {
                SharedSavedItemRow(item, emptyList(), true, { opens++ }, { _, _, _ -> }, {}, {}, {}, {}, {
                    loads++
                    it.copy(arabicText = "Loaded Arabic", englishText = "Loaded English")
                })
            }
        }
        compose.onNodeWithTag("saved.preview.guest").performClick()
        compose.onNodeWithText("Loaded Arabic").assertIsDisplayed()
        compose.onNodeWithText("Loaded English").assertIsDisplayed()
        compose.onNodeWithText("Private note").assertIsDisplayed()
        assertEquals(1, loads)
        assertEquals(0, opens)
        compose.onNodeWithTag("saved.preview.guest").performClick()
        compose.onNodeWithText("Loaded English").assertDoesNotExist()
        compose.onNodeWithTag("saved.preview.guest").performClick()
        assertEquals(1, loads)
    }

    @Test fun existingSavedPreviewUsesReaderPreferencesOnPaper() {
        val app = ApplicationProvider.getApplicationContext<HadithlyApplication>()
        val directory = File(app.cacheDir, "saved-preview-${System.nanoTime()}").apply { mkdirs() }
        val context = object : ContextWrapper(app) { override fun getFilesDir() = directory }
        val scope = CoroutineScope(Dispatchers.Main)
        val id = "sunnah_now:bukhari:7"
        try {
            runBlocking {
                GuestDataStore(context).addBookmark(GuestBookmarkDraft(id, 1.0, "Sahih al-Bukhari",
                    "Sahih al-Bukhari 7", "1", "7", "bukhari"))
            }
            val library = UserLibraryModel(GuestDataStore(context), scope)
            compose.runOnUiThread { library.refresh() }
            compose.waitUntil(5_000) { library.savedItems.value.any { it.hadithId == id } }
            val item = library.savedItems.value.single()
            var preferences by mutableStateOf(ReaderPreferences(
                appTheme = ReaderTheme.PAPER, readerTheme = ReaderTheme.DARK, usesSeparateReaderTheme = true,
                translationLocale = "ru", arabicFont = ArabicFont.AMIRI, arabicFontSize = 34f,
                translationFontSize = 22f, arabicVisible = false,
            ))
            val stored = runBlocking { withTimeout(15_000) { app.repository.savedPreviewTranslation(requireNotNull(item.hadith), "ru") } }
            val russian = requireNotNull(stored).translation
            val paper = ReaderPalettes.resolved(ReaderTheme.PAPER, false)
            compose.setContent {
                HadithlyTheme(preferences.appTheme) {
                    Column(Modifier.fillMaxSize().background(LocalHadithlyColors.current.background)
                        .statusBarsPadding().verticalScroll(rememberScrollState()).testTag("saved.fixture")) {
                        SharedSavedItemRow(item, emptyList(), false, {}, { _, _, _ -> }, {}, {}, {}, {},
                            app.repository::loadSavedPreview, preferences, app.repository::savedPreviewTranslation)
                    }
                }
            }
            val arabic = compose.onNodeWithTag("reader.arabic")
            val translation = compose.onNodeWithText(russian)
            compose.onNodeWithTag("saved.preview.$id").performClick()
            compose.waitUntil(15_000) { compose.onAllNodes(hasText(russian)).fetchSemanticsNodes().isNotEmpty() }
            arabic.assertDoesNotExist()
            val translationStyle = translation.textLayout().layoutInput.style
            assertEquals(22.sp, translationStyle.fontSize)
            assertEquals(paper.textPrimary.copy(alpha = 0.92f), translationStyle.color)
            val image = compose.onNodeWithTag("saved.fixture").captureToImage().asAndroidBitmap()
            assertEquals(paper.background.toArgb(), image.getPixel(1, 1))

            compose.runOnIdle { preferences = preferences.copy(arabicVisible = true, translationVisible = false) }
            translation.assertDoesNotExist()
            compose.waitUntil(15_000) { compose.onAllNodes(hasTestTag("reader.arabic")).fetchSemanticsNodes().isNotEmpty() }
            val arabicStyle = arabic.textLayout().layoutInput.style
            assertEquals(34.sp, arabicStyle.fontSize)
            assertEquals(ArabicTypefaces.amiri, arabicStyle.fontFamily)
            assertEquals(paper.textPrimary, arabicStyle.color)
        } finally {
            scope.cancel()
        }
    }

    private fun SemanticsNodeInteraction.textLayout(): TextLayoutResult {
        val results = mutableListOf<TextLayoutResult>()
        performSemanticsAction(SemanticsActions.GetTextLayoutResult) { it(results) }
        return results.single()
    }

    @Test fun moveRemainsAvailableOnlyThroughContextMenu() {
        val ref = HadithRef("move", "bukhari", "Bukhari", "1", "57", "Arabic", "English", "Move reference")
        val item = SavedItemEntry("move", 1.0, 2.0, bookmarkCreatedAt = 1.0, hadith = ref)
        var moved: String? = null
        var moveLabel = ""
        compose.setContent {
            moveLabel = stringResource(R.string.saved_move_folder)
            HadithlyTheme { SharedSavedItemRow(item, listOf(SavedFolder("folder", "Study", 1.0)), true, {}, { _, _, _ -> }, { moved = it }, {}, {}, {}) }
        }
        compose.onNodeWithContentDescription(moveLabel).assertDoesNotExist()
        compose.onNodeWithText("Move reference").performTouchInput { longClick() }
        compose.onNodeWithText(moveLabel).performClick()
        compose.onNodeWithText("Study").performClick()
        assertEquals("folder", moved)
    }

    @Test fun previewAndActionMenuDoNotNavigate() {
        val ref = HadithRef("hadith", "bukhari", "Bukhari", "1", "57", "Arabic preview", "English preview", "Bukhari 57")
        val item = SavedItemEntry("hadith", 1.0, 2.0, bookmarkCreatedAt = 1.0, hadith = ref)
        var opens = 0
        var removals = 0
        var removeBookmarkLabel = ""
        compose.setContent {
            removeBookmarkLabel = androidx.compose.ui.res.stringResource(com.hadithly.app.R.string.saved_remove_bookmark)
            HadithlyTheme { SharedSavedItemRow(item, emptyList(), true, { opens += 1 }, { _, _, _ -> removals += 1 }, {}, {}, {}, {}) }
        }

        compose.onNodeWithText("Arabic preview").assertDoesNotExist()
        compose.onNodeWithTag("saved.preview.hadith").performClick()
        compose.onNodeWithText("Arabic preview").assertIsDisplayed()
        assertEquals(0, opens)
        compose.onNodeWithTag("saved.actions.hadith").performClick()
        compose.onNodeWithText(removeBookmarkLabel).performClick()
        assertEquals(1, removals)
        assertEquals(0, opens)
        compose.onNodeWithText("Bukhari 57").performClick()
        assertEquals(1, opens)
    }
}
