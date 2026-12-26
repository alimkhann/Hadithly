package com.hadithly.app.features.reader

import android.content.ContextWrapper
import android.content.Intent
import android.provider.Settings
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.UriHandler
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertHasClickAction
import androidx.compose.ui.test.assertHeightIsAtLeast
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertTextEquals
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.isEnabled
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.unit.dp
import androidx.test.platform.app.InstrumentationRegistry
import com.hadithly.app.core.data.AuthenticityClaim
import com.hadithly.app.core.data.ReaderHadith
import com.hadithly.app.core.data.ReaderTranslation
import com.hadithly.app.core.data.SavedItemEntry
import com.hadithly.app.core.data.TranslationAllowance
import com.hadithly.app.core.data.TranslationFailure
import com.hadithly.app.core.data.toBookmark
import com.hadithly.app.core.data.toRef
import com.hadithly.app.core.preferences.PageDirection
import com.hadithly.app.core.preferences.ReaderPageTurn
import com.hadithly.app.core.preferences.ReaderPagingPolicy
import com.hadithly.app.core.preferences.ReaderPreferences
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.theme.HadithlyTheme
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.LocalizedPreview
import com.hadithly.app.features.saved.SharedSavedItemRow
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

/**
 * R6A slice A on the hadithly emulator: the Sajda-quiet page. No dividers,
 * no overflow button, dim provider-number markers, grade dot plus compact
 * label, source sheet, volume corner/header, and the adjacent chevron
 * cluster — with the long-press menu and TalkBack actions intact.
 */
class ReaderR6AQuietTest {
    @get:Rule
    val compose = createComposeRule()

    private fun hadith(
        providerHadithId: String = "57",
        authenticity: AuthenticityClaim = AuthenticityClaim(
            kind = "source",
            normalizedGrade = "sahih",
            claimScope = "hadith",
            sourceLabel = "Sunnah.now",
            sourceName = "Sunnah.now",
            sourceUrl = "https://sunnah.now/bukhari:57",
            verificationMethod = "provider",
        ),
    ) = ReaderHadith(
        _id = "h-$providerHadithId",
        provider = "sunnah_now",
        canonicalId = "sunnah_now:bukhari:$providerHadithId",
        providerHadithId = providerHadithId,
        collectionSlug = "bukhari",
        arabicText = "حَدَّثَنَا",
        englishText = "He said:",
        narrator = "Narrated Abu Huraira:",
        narratorAr = "رواه أبو هريرة:",
        referenceDisplay = "Sahih al-Bukhari · Hadith $providerHadithId",
        collectionName = "Sahih al-Bukhari",
        chapterName = "Belief",
        authenticity = authenticity,
    )

    private class FakeDeps(
        override val isBookmarked: Boolean = false,
        override val isFavorite: Boolean = false,
    ) : HadithBlockDeps {
        var bookmarks = 0
        var favorites = 0
        override val hasNote = false
        override fun onToggleBookmark() {
            bookmarks += 1
        }
        override fun onToggleFavorite() {
            favorites += 1
        }
    }

    @Composable
    private fun block(
        hadith: ReaderHadith = hadith(),
        deps: HadithBlockDeps = FakeDeps(),
        translationState: TranslationUiState? = null,
        preferences: ReaderPreferences = ReaderPreferences(),
        onShowSource: () -> Unit = {},
        onOpenLayeredAi: (() -> Unit)? = null,
        onSpeech: (() -> Unit)? = null
    ) {
        HadithlyTheme {
            HadithBlock(
                hadith = hadith,
                translationState = translationState,
                language = "en",
                arabicFontSize = 26f,
                preferences = preferences,
                deps = deps,
                onTap = {},
                onRetry = {},
                onShowSource = onShowSource,
                onOpenLayeredAi = onOpenLayeredAi,
                onSpeech = onSpeech,
                onEditNote = {},
                onSuggest = {},
                onReport = {},
                onShowPaywall = {},
            )
        }
    }

    @Test
    fun sourceHeaderOnlyOpensFromVisibleLabel() {
        val opened = mutableStateOf(false)
        compose.setContent {
            HadithlyTheme { HadithHeader(hadith(), false, false, { opened.value = true }) }
        }
        val row = compose.onNodeWithTag("reader.hadithHeaderRow", useUnmergedTree = true)
        val label = compose.onNodeWithTag("reader.hadithLabel")
        val rowBounds = row.fetchSemanticsNode().boundsInRoot
        val labelBounds = label.fetchSemanticsNode().boundsInRoot
        assertTrue(labelBounds.width < rowBounds.width * .65f)
        row.performTouchInput {
            click(androidx.compose.ui.geometry.Offset(width * .90f, center.y))
        }
        compose.runOnIdle { assertFalse(opened.value) }
        label.performClick()
        compose.runOnIdle { assertTrue(opened.value) }
    }

    @Test
    fun provenanceStaysAtTrailingEdgeAndDoesNotOpenSource() {
        val opened = mutableStateOf(false)
        compose.setContent {
            HadithlyTheme {
                HadithHeader(
                    hadith(),
                    true,
                    true,
                    { opened.value = true },
                    provenance =
                    "SN" to "Sunnah.now"
                )
            }
        }
        val row = compose.onNodeWithTag("reader.hadithHeaderRow", useUnmergedTree = true)
        val label = compose.onNodeWithTag("reader.hadithLabel")
        val provenance = compose.onNodeWithTag(
            "reader.translationProvenance",
            useUnmergedTree = true
        )
        val rowBounds = row.fetchSemanticsNode().boundsInRoot
        val labelBounds = label.fetchSemanticsNode().boundsInRoot
        val markBounds = provenance.fetchSemanticsNode().boundsInRoot
        assertTrue(labelBounds.width < rowBounds.width * .65f)
        assertTrue(markBounds.left > labelBounds.right)
        assertTrue(kotlin.math.abs(markBounds.right - rowBounds.right) <= 2f)
        provenance.performTouchInput { click(center) }
        compose.runOnIdle { assertFalse(opened.value) }
        label.performClick()
        compose.runOnIdle { assertTrue(opened.value) }
    }

    @Test
    fun passageOffersSpeechOnlyForVisibleTextBeforeVoiceDiscovery() {
        val showArabic = mutableStateOf(false)
        var plays = 0
        compose.setContent {
            LocalizedPreview(ReaderTheme.DARK, "en") {
                block(
                    preferences = ReaderPreferences(
                        arabicVisible = showArabic.value,
                        translationVisible = false
                    ),
                    onSpeech = { plays++ }
                )
            }
        }
        val row = compose.onNodeWithTag("reader.hadithBlock")
        val play = compose.onNodeWithTag("reader.speech")
        play.assertDoesNotExist()
        row.performTouchInput { longClick() }
        compose.onNodeWithTag("reader.copy").assertIsDisplayed()
        play.assertDoesNotExist()

        compose.runOnIdle { showArabic.value = true }
        play.assertIsDisplayed().performClick()
        compose.runOnIdle { assertEquals(1, plays) }
    }

    @Test
    fun unavailableSpeechKeepsThePlayerClosableWithoutStarting() {
        var closed = false
        val source = SpeechTrack("row", "zz", "edition", "Publisher", "Text")
        compose.setContent {
            LocalizedPreview(ReaderTheme.DARK, "en") {
                ReaderSpeechSheet(
                    reference = "Hadith",
                    sourceTracks = listOf(source),
                    speaker = rememberReaderSpeaker(),
                    translationUnavailable = false,
                    dismiss = { closed = true }
                )
            }
        }
        val missing = compose.onAllNodesWithText("No offline voice", substring = true)
        compose.waitUntil(15_000) { missing.fetchSemanticsNodes().size == 1 }
        compose.onNode(hasContentDescription("Play")).assertIsNotEnabled()
        compose.onNode(hasContentDescription("Pause")).assertDoesNotExist()
        compose.onNode(hasContentDescription("Close player")).performClick()
        compose.runOnIdle { assertTrue(closed) }
    }

    @Test
    fun replacingPausedSpeechClearsThePreviousPlayer() {
        val text = "A long passage. ".repeat(30)
        val english = SpeechTrack("first", "en", "edition", "Publisher", text)
        val missing = SpeechTrack("first", "zz", "other", "Publisher", "Text")
        var sources by mutableStateOf(listOf(english, missing))
        lateinit var speaker: ReaderSpeaker
        compose.setContent {
            LocalizedPreview(ReaderTheme.DARK, "en") {
                speaker = rememberReaderSpeaker()
                ReaderSpeechSheet(
                    reference = sources.first().passage,
                    sourceTracks = sources,
                    speaker = speaker,
                    translationUnavailable = false,
                    dismiss = {}
                )
            }
        }
        val play = hasContentDescription("Play") and isEnabled()
        compose.waitUntil(15_000) { compose.onAllNodes(play).fetchSemanticsNodes().size == 1 }
        compose.onNodeWithText("No offline voice", substring = true).assertExists()
        compose.onNodeWithTag("reader.speech.translation").assertDoesNotExist()
        compose.onNode(play).performClick()
        compose.waitUntil(20_000) {
            compose.runOnIdle {
                speaker.state == ReaderSpeaker.State.Playing && speaker.progress() > 0.03f
            }
        }
        val pause = compose.onNode(hasContentDescription("Pause"))
        pause.performClick()
        val paused = compose.runOnIdle {
            assertEquals(ReaderSpeaker.State.Paused, speaker.state)
            speaker.progress()
        }
        compose.onNode(hasContentDescription("Resume")).performClick()
        compose.waitUntil(5_000) {
            compose.runOnIdle {
                assertEquals(ReaderSpeaker.State.Playing, speaker.state)
                val position = speaker.progress()
                assertTrue(position >= paused)
                position > paused
            }
        }
        pause.performClick()
        compose.runOnIdle {
            assertEquals(ReaderSpeaker.State.Paused, speaker.state)
            sources = listOf(missing.copy(passage = "next"))
        }
        compose.onNodeWithText("next").assertExists()
        compose.onNode(hasContentDescription("Play")).assertIsNotEnabled()
        compose.onNode(hasContentDescription("Resume")).assertDoesNotExist()
        compose.runOnIdle {
            assertEquals(ReaderSpeaker.State.Idle, speaker.state)
            assertEquals(0f, speaker.progress(), 0f)
        }
    }

    @Test fun translationFeedbackRecording() = checkTranslationFeedback(reducedMotion = false)
    @Test fun translationFeedbackWithAnimationsDisabled() = checkTranslationFeedback(reducedMotion = true)

    private fun checkTranslationFeedback(reducedMotion: Boolean) {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val resolver = instrumentation.targetContext.contentResolver
        val setting = Settings.Global.ANIMATOR_DURATION_SCALE
        val originalScale = Settings.Global.getString(resolver, setting)
        fun shell(command: String) {
            android.os.ParcelFileDescriptor.AutoCloseInputStream(instrumentation.uiAutomation.executeShellCommand(command)).use {
                it.readBytes()
            }
        }
        shell("settings put global $setting ${if (reducedMotion) 0 else 1}")
        try {
            val state = mutableStateOf<TranslationUiState>(TranslationUiState.Loading)
            val allowance = mutableStateOf<TranslationAllowance?>(null)
            val originalText = "إِنَّمَا الْأَعْمَالُ بِالنِّيَّاتِ"
            val complete = "Actions are judged by intentions, and each person will have what they intended."
            val row = hadith().copy(arabicText = originalText, narrator = null)
            val preferences = ReaderPreferences(arabicVisible = true, translationVisible = true, translationLocale = "ru", readerTheme = ReaderTheme.PAPER)
            var retries = 0
            var plans = 0
            compose.mainClock.autoAdvance = false
            compose.setContent {
                HadithlyTheme(ReaderTheme.PAPER) {
                    Surface(Modifier.fillMaxSize(), color = LocalHadithlyColors.current.background) {
                        Column(Modifier.statusBarsPadding().navigationBarsPadding().padding(horizontal = 24.dp, vertical = 48.dp)) {
                            HadithBlock(
                                hadith = row, translationState = state.value, allowance = allowance.value,
                                language = "ru", arabicFontSize = 26f, preferences = preferences, deps = FakeDeps(),
                                onTap = {}, onRetry = { retries++ }, onShowSource = {}, onEditNote = {},
                                onSuggest = {}, onReport = {}, onShowPaywall = { plans++ },
                            )
                        }
                    }
                }
            }
            val heading = compose.onNodeWithTag("reader.translationAnnouncement", useUnmergedTree = true)
            val retry = compose.onNodeWithTag("reader.retryTranslation", useUnmergedTree = true)
            fun assertStatus(title: String) {
                compose.onNodeWithText(originalText, useUnmergedTree = true).assertIsDisplayed()
                compose.onNodeWithText(title, useUnmergedTree = true).assertIsDisplayed()
                heading.assert(SemanticsMatcher.expectValue(SemanticsProperties.LiveRegion, LiveRegionMode.Polite))
            }
            fun holdForRecording() { if (!reducedMotion) Thread.sleep(3_000) }

            compose.mainClock.advanceTimeBy(300)
            assertStatus("Translating")
            val before = heading.captureToImage().asAndroidBitmap()
            compose.mainClock.advanceTimeBy(550)
            val after = heading.captureToImage().asAndroidBitmap()
            if (reducedMotion) assertTrue("The waiting mark stays still", before.sameAs(after))
            else {
                assertFalse("The waiting mark moves", before.sameAs(after))
                repeat(60) {
                    compose.mainClock.advanceTimeBy(48)
                    Thread.sleep(50)
                }
            }

            compose.mainClock.autoAdvance = true
            compose.runOnIdle { state.value = TranslationUiState.Loaded(ReaderTranslation("feedback", complete, source = "official", sourceLabel = "Fixture")) }
            compose.onNodeWithText(complete, useUnmergedTree = true).assertIsDisplayed()
            compose.onNodeWithText(originalText, useUnmergedTree = true).assertIsDisplayed()
            heading.assert(SemanticsMatcher.expectValue(SemanticsProperties.ContentDescription, listOf("Translation ready")))
            heading.assert(SemanticsMatcher.expectValue(SemanticsProperties.LiveRegion, LiveRegionMode.Polite))
            holdForRecording()

            compose.runOnIdle { state.value = TranslationUiState.Failed(TranslationFailure.Failed("Fixture failure")) }
            assertStatus("Translation couldn’t finish")
            retry.assertIsEnabled().performClick()
            compose.runOnIdle { assertEquals(1, retries) }
            holdForRecording()

            val retryAt = System.currentTimeMillis() + 60_000
            compose.runOnIdle { state.value = TranslationUiState.Failed(TranslationFailure.Failed("AI_RATE_LIMITED retryAt: $retryAt")) }
            assertStatus("Translation temporarily unavailable")
            compose.onNodeWithTag("reader.translationRetryAt", useUnmergedTree = true).assertIsDisplayed()
            retry.assertIsNotEnabled()
            holdForRecording()

            compose.runOnIdle {
                allowance.value = TranslationAllowance(5.0, 0.0, retryAt.toDouble() + 86_400_000)
                state.value = TranslationUiState.Failed(TranslationFailure.QuotaExceeded)
            }
            assertStatus("Translation allowance used")
            compose.onNodeWithTag("reader.translationRetryAt", useUnmergedTree = true).assertIsDisplayed()
            compose.onNodeWithTag("reader.quotaPaywall", useUnmergedTree = true).assertIsDisplayed().performClick()
            compose.runOnIdle { assertEquals(1, plans) }
            holdForRecording()
        } finally {
            if (originalScale == null) shell("settings delete global $setting")
            else shell("settings put global $setting $originalScale")
        }
    }

    @Test fun translationSizeChangesActualReaderText() {
        val size = androidx.compose.runtime.mutableStateOf(14f)
        val opaque = "Controlled original %@ text 57"
        compose.setContent { block(hadith = hadith().copy(englishText = opaque), preferences = ReaderPreferences(arabicVisible = false, translationFontSize = size.value)) }
        val text = compose.onNodeWithText(opaque, useUnmergedTree = true)
        val narrator = compose.onNodeWithTag("reader.narrator", useUnmergedTree = true)
        fun narratorFontSize(): Float {
            val layouts = mutableListOf<androidx.compose.ui.text.TextLayoutResult>()
            narrator.performSemanticsAction(androidx.compose.ui.semantics.SemanticsActions.GetTextLayoutResult) { it(layouts) }
            return layouts.single().layoutInput.style.fontSize.value
        }
        val small = text.fetchSemanticsNode().boundsInRoot.height
        val smallNarrator = narratorFontSize()
        compose.runOnIdle { size.value = 22f }
        compose.waitForIdle()
        assertTrue("Actual reader translation ignores selected type size: $small / ${text.fetchSemanticsNode().boundsInRoot.height}", text.fetchSemanticsNode().boundsInRoot.height > small + 2f)
        assertTrue(narratorFontSize() > smallNarrator)
        text.assertTextEquals(opaque)
    }

    @Test fun translationSourcesShareTheHadithHeaderSheet() {
        val translation = com.hadithly.app.core.data.ReaderTranslation("prepared-sources", "Prepared sourced translation", source = "gemini_ai", sourceLabel = "AI translation", citations = listOf(com.hadithly.app.core.data.ReaderCitation("https://example.org/reference", "Prepared reference", "example.org")))
        val open = androidx.compose.runtime.mutableStateOf(false)
        compose.setContent {
            HadithlyTheme {
                if (open.value) HadithSourceSheet(hadith(), translation)
                else block(translationState = TranslationUiState.Loaded(translation), onShowSource = { open.value = true })
            }
        }
        compose.onNodeWithText("Prepared sourced translation").assertIsDisplayed()
        compose.onNodeWithText("AI").assertDoesNotExist()
        compose.onNodeWithTag("reader.hadithLabel").performClick()
        compose.onNodeWithTag("reader.sourceSheet").assertIsDisplayed()
        compose.onNodeWithText("Prepared reference").assertIsDisplayed()
        compose.onNodeWithText("Prepared reference").assertHasClickAction()
        compose.onNodeWithTag("translation.sources.ai").assertIsDisplayed()
        val context = androidx.test.platform.app.InstrumentationRegistry.getInstrumentation().targetContext
        java.io.File(context.cacheDir, "a3-reader-sources.png").outputStream().use {
            compose.onNodeWithTag("reader.sourceSheet").captureToImage().asAndroidBitmap().compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it)
        }
    }

    @Test fun translationWithoutCitationsDoesNotClaimExternalGrounding() {
        val translation = com.hadithly.app.core.data.ReaderTranslation("uncited", "Prepared uncited translation", source = "gemini_ai", sourceLabel = "AI translation", aiModel = "Prepared model", sourceReferenceUrl = "https://example.org/original")
        var opened: String? = null
        var noSources = ""
        var reference = ""
        val handler = object : UriHandler { override fun openUri(uri: String) { opened = uri } }
        compose.setContent {
            noSources = com.hadithly.app.core.preferences.nativeText("No external sources were cited for this translation.")
            reference = com.hadithly.app.core.preferences.nativeText("Reference: %1\$s", "https://example.org/original")
            CompositionLocalProvider(LocalUriHandler provides handler) { HadithlyTheme { TranslationSourceDetails(translation) } }
        }
        compose.onNodeWithText(noSources).assertIsDisplayed()
        compose.onNodeWithText(reference).assertHasClickAction()
        compose.onNodeWithText("grounded in cited sources", substring = true).assertDoesNotExist()
        compose.onNodeWithTag("translation.sources.ai").assertIsDisplayed()
        compose.onNodeWithText(reference).performClick()
        assertEquals("https://example.org/original", opened)
    }

    @Test
    fun quietBlockHasNoOverflowOrLegacyLines() {
        compose.setContent { block() }

        compose.onNodeWithTag("reader.moreActions").assertDoesNotExist()
        compose.onNodeWithTag("reader.reference").assertDoesNotExist()
        compose.onNodeWithTag("reader.authenticity").assertDoesNotExist()
        compose.onNodeWithText("Hadith 57", substring = true).assertDoesNotExist()
        // The dim bare-number marker and the bottom compact label are gone:
        // one top header per hadith, no duplication.
        compose.onNodeWithTag("reader.hadithMarker").assertDoesNotExist()
    }

    @Test
    fun headerShowsBracketedLabelAtTop() {
        compose.setContent { block() }

        compose.onNodeWithTag("reader.hadithLabel").assertIsDisplayed()
        compose.onNodeWithText("Bukhari – 57").assertIsDisplayed()
    }

    @Test
    fun headerTapOpensSource() {
        var opened = 0
        compose.setContent { block(onShowSource = { opened += 1 }) }

        // One header per hadith: no bare-number marker, no grade-dot marker
        // tag — the dot is an untagged part of the header tap target.
        compose.onNodeWithTag("reader.gradeDot", useUnmergedTree = true).assertDoesNotExist()
        compose.onNodeWithTag("reader.hadithMarker", useUnmergedTree = true).assertDoesNotExist()
        compose.onNodeWithTag("reader.hadithLabel").assertIsDisplayed()
        compose.onNodeWithText("Bukhari – 57").assertIsDisplayed()
        compose.onNodeWithTag("reader.hadithLabel").performClick()
        compose.runOnIdle { assertEquals(1, opened) }
    }

    @Test
    fun narratorShowsAtLeadingEdgeWhenTranslationVisible() {
        compose.setContent { block() }

        // Plain-text children merge into the block's clickable node, so
        // assert them in the unmerged tree.
        compose.onNodeWithTag("reader.narrator", useUnmergedTree = true).assertIsDisplayed()
        compose.onNodeWithText("Narrated Abu Huraira:").assertIsDisplayed()
    }

    @Test
    fun narratorShowsAboveArabicWhenTranslationLayerHidden() {
        compose.setContent {
            block(preferences = ReaderPreferences(translationVisible = false))
        }

        // Arabic-only mode shows the provider's Arabic narrator line.
        compose.onNodeWithTag("reader.narrator", useUnmergedTree = true).assertIsDisplayed()
        compose.onNodeWithText("رواه أبو هريرة:").assertIsDisplayed()
        compose.onNodeWithText("Narrated Abu Huraira:").assertDoesNotExist()
        compose.onNodeWithTag("reader.arabic", useUnmergedTree = true).assertIsDisplayed()
    }

    @Test
    fun arabicOnlyNarratorHidesWhenAbsent() {
        compose.setContent {
            block(
                hadith = hadith().copy(narratorAr = null),
                preferences = ReaderPreferences(translationVisible = false),
            )
        }

        // Missing narratorAr stays hidden in Arabic-only mode.
        compose.onNodeWithTag("reader.narrator", useUnmergedTree = true).assertDoesNotExist()
        compose.onNodeWithTag("reader.arabic", useUnmergedTree = true).assertIsDisplayed()
    }

    @Test
    fun savedBookmarkMiniMarkAppearsWhenBookmarked() {
        compose.setContent { block(deps = FakeDeps(isBookmarked = true)) }

        compose.onNodeWithTag("reader.savedBookmark", useUnmergedTree = true).assertIsDisplayed()
        compose.onNodeWithTag("reader.savedFavorite", useUnmergedTree = true).assertDoesNotExist()
    }

    @Test
    fun savedFavoriteMiniMarkAppearsWhenFavorited() {
        compose.setContent { block(deps = FakeDeps(isFavorite = true)) }

        compose.onNodeWithTag("reader.savedFavorite", useUnmergedTree = true).assertIsDisplayed()
        compose.onNodeWithTag("reader.savedBookmark", useUnmergedTree = true).assertDoesNotExist()
    }

    @Test
    fun noMiniMarksOrNoteIconWhenUnsaved() {
        compose.setContent { block() }

        compose.onNodeWithTag("reader.savedBookmark", useUnmergedTree = true).assertDoesNotExist()
        compose.onNodeWithTag("reader.savedFavorite", useUnmergedTree = true).assertDoesNotExist()
    }

    @Test
    fun layeredAssessmentsRenderTheirAuthorityAndNeverReplaceMissingWithLegacyClaims() {
        val first = com.hadithly.app.core.offline.LayeredPassageGrade(
            "unknown",
            "Original label A",
            "Test authority A",
            "https://example.org/assessment-a"
        )
        val second = first.copy(
            label = "Original label B",
            authority = "Test authority B",
            sourceUrl = "https://example.org/assessment-b"
        )
        val grades = mutableStateOf(listOf(first))
        val showingSource = mutableStateOf(false)
        compose.setContent {
            val passage = hadith().copy(provider = "layered", layeredGrades = grades.value)
            HadithlyTheme {
                if (showingSource.value) {
                    HadithSourceSheet(hadith = passage)
                } else {
                    HadithHeader(passage, false, false, { showingSource.value = true })
                }
            }
        }

        val header = compose.onNodeWithTag("reader.hadithLabel")
        compose.onNodeWithText("Test authority A: Original label A", useUnmergedTree = true)
            .assertDoesNotExist()
        header.assert(hasContentDescription("Test authority A: Original label A", substring = true))
        compose.runOnIdle { grades.value = emptyList() }
        compose.onNodeWithText(
            "No assessment supplied",
            useUnmergedTree = true
        ).assertDoesNotExist()
        header.assert(hasContentDescription("No assessment supplied", substring = true))
        compose.runOnIdle { grades.value = listOf(first, second) }
        compose.onNodeWithText("Multiple assessments", useUnmergedTree = true).assertDoesNotExist()
        header.assert(
            hasContentDescription("Multiple assessments", substring = true)
        ).performClick()
        for (index in 0..1) {
            compose.onNodeWithTag(
                "reader.sourceSheet.grade.$index",
                useUnmergedTree = true
            ).assertIsDisplayed()
        }
        compose.onNodeWithText("Test authority A", useUnmergedTree = true).assertIsDisplayed()
        compose.onNodeWithText("Original label B", useUnmergedTree = true).assertIsDisplayed()

        compose.runOnIdle { grades.value = emptyList() }
        compose.onNodeWithTag("reader.sourceSheet.noAssessment", useUnmergedTree = true)
            .assertTextEquals("No assessment supplied").assertIsDisplayed()
        compose.onNodeWithText("Sahih hadith · Sunnah.now", useUnmergedTree = true)
            .assertDoesNotExist()
    }

    @Test
    fun publishedTranslationKeepsItsCreditInSourcesAndComparisonKeepsItsCitation() {
        val passage = hadith().copy(provider = "layered", layeredGrades = emptyList())
        val primary = ReaderTranslation(
            translationId = "primary",
            translation = "Primary translated text",
            source = "official",
            sourceLabel = "Primary publisher",
            layeredOriginalReference = "711 / 12"
        )
        val secondary = primary.copy(
            translationId = "comparison",
            translation = "Comparison translated text",
            sourceLabel = "Comparison publisher",
            layeredOriginalReference = "50 / 24"
        )
        fun available(text: ReaderTranslation, locale: String) =
            com.hadithly.app.core.offline.LayeredReadingTranslation.Available(
                text,
                com.hadithly.app.core.offline.LayeredTranslationOption(
                    locale,
                    "a".repeat(64),
                    text.sourceLabel,
                    text.translationId,
                    "1"
                ),
                Double.MAX_VALUE
            )
        val sources = mutableStateOf(false)
        compose.setContent {
            HadithlyTheme {
                if (sources.value) {
                    HadithSourceSheet(hadith = passage, translation = primary)
                } else {
                    Column {
                        HadithHeader(passage, false, false, { sources.value = true })
                        TranslationSection(
                            hadith = passage,
                            translationState = null,
                            language = "ru",
                            onRetry = {},
                            onShowPaywall = {},
                            publishedPassage = LayeredPublishedPassage(
                                "ru",
                                available(primary, "ru"),
                                "en",
                                available(secondary, "en"),
                                selectedBySearch = false,
                                filledFromAlternative = false
                            )
                        )
                    }
                }
            }
        }

        compose.onNodeWithTag("reader.publishedText", useUnmergedTree = true).assertIsDisplayed()
        compose.onNodeWithText("Primary publisher", useUnmergedTree = true).assertDoesNotExist()
        compose.onNodeWithText("711", useUnmergedTree = true).assertDoesNotExist()
        compose.onNodeWithTag("reader.comparisonPublisher", useUnmergedTree = true)
            .assertTextEquals("Comparison publisher")
        compose.onNodeWithText("50 / 24", useUnmergedTree = true).assertIsDisplayed()

        compose.onNodeWithTag("reader.hadithLabel").performClick()
        compose.onNodeWithTag(
            "reader.sourceSheet.noAssessment",
            useUnmergedTree = true
        ).assertIsDisplayed()
        compose.onNodeWithTag("translation.sources.official", useUnmergedTree = true)
            .assertTextEquals("Primary publisher")
        compose.onNodeWithText("711 / 12", useUnmergedTree = true).assertExists()
    }

    @Test
    fun sourceSheetShowsNameScopeAndUrl() {
        compose.setContent {
            HadithlyTheme { HadithSourceSheet(hadith = hadith()) }
        }

        compose.onNodeWithTag("reader.sourceSheet").assertIsDisplayed()
        compose.onNodeWithText("Sunnah.now").assertIsDisplayed()
        compose.onNodeWithText("Sahih hadith · Sunnah.now").assertIsDisplayed()
        compose.onNodeWithText("https://sunnah.now/bukhari:57").assertIsDisplayed()
    }

    @Test
    fun sourceSheetOmitsMissingUrl() {
        val noUrl = hadith().copy(
            authenticity = hadith().authenticity.copy(sourceUrl = ""),
        )
        compose.setContent {
            HadithlyTheme { HadithSourceSheet(hadith = noUrl) }
        }

        compose.onNodeWithTag("reader.sourceSheet").assertIsDisplayed()
        compose.onNodeWithText("https://", substring = true).assertDoesNotExist()
    }

    @Test
    fun volumeCornerShowsTitleOnly() {
        compose.setContent {
            HadithlyTheme {
                VolumeCornerLabel(title = "Volume 2", range = null)
            }
        }
        compose.onNodeWithTag("reader.volumeCorner").assertIsDisplayed()
        compose.onNodeWithText("Volume 2").assertIsDisplayed()
    }

    @Test
    fun volumeCornerAppendsCachedRange() {
        compose.setContent {
            HadithlyTheme {
                VolumeCornerLabel(title = "Volume 2", range = "58" to "101")
            }
        }
        compose.onNodeWithText("Volume 2: 58–101").assertIsDisplayed()
    }

    @Test fun volumeCountsAndLanguageTotalsRenderInEveryLocale() {
        var locale by androidx.compose.runtime.mutableStateOf("en")
        compose.setContent {
            androidx.compose.runtime.key(locale) {
                val context = androidx.compose.ui.platform.LocalContext.current
                val config = android.content.res.Configuration(androidx.compose.ui.platform.LocalConfiguration.current).apply { setLocale(java.util.Locale.forLanguageTag(locale)) }
                val resources = context.createConfigurationContext(config).resources
                androidx.compose.runtime.CompositionLocalProvider(
                    androidx.compose.ui.platform.LocalConfiguration provides config,
                    androidx.compose.ui.platform.LocalResources provides resources,
                    androidx.compose.ui.platform.LocalLayoutDirection provides if (com.hadithly.app.core.preferences.LocaleFallback.isRTL(locale)) androidx.compose.ui.unit.LayoutDirection.Rtl else androidx.compose.ui.unit.LayoutDirection.Ltr,
                ) {
                    HadithlyTheme {
                        androidx.compose.foundation.layout.Column(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding().padding(16.dp)) {
                            VolumeStartHeader(title = "Prepared volume", hadithCount = 3)
                            androidx.compose.material3.Text(androidx.compose.ui.res.pluralStringResource(com.hadithly.app.R.plurals.settings_languages_available, 15, 15))
                        }
                    }
                }
            }
        }
        for ((tag, countTemplate, languagesTemplate) in listOf(
            Triple("en", "%d hadiths", "%d languages available"),
            Triple("ar", "%d أحاديث", "%d لغة متاحة"),
            Triple("ru", "%d хадиса", "%d языков доступно"),
            Triple("kk", "%d хадис", "%d тіл қолжетімді"),
            Triple("ky", "%d хадис", "%d тил жеткиликтүү"),
            Triple("uz", "%d hadis", "%d ta til mavjud"),
            Triple("tr", "%d hadis", "%d dil kullanılabilir"),
            Triple("id", "%d hadis", "%d bahasa tersedia"),
            Triple("ur", "%d احادیث", "%d زبانیں دستیاب ہیں"),
            Triple("fr", "%d hadiths", "%d langues disponibles"),
            Triple("es-419", "%d hadices", "%d idiomas disponibles"),
            Triple("pt-BR", "%d hadiths", "%d idiomas disponíveis"),
            Triple("sw", "%d hadithi", "%d lugha zinapatikana"),
            Triple("hi", "%d हदीस", "%d भाषाएँ उपलब्ध"),
            Triple("bn", "%d হাদিস", "%dটি ভাষা উপলব্ধ")
        )) {
            compose.runOnIdle { locale = tag }
            val value = java.util.Locale.forLanguageTag(tag)
            compose.onNodeWithText(String.format(value, countTemplate, 3)).assertIsDisplayed()
            compose.onNodeWithText(String.format(value, languagesTemplate, 15)).assertIsDisplayed()
            val bitmap = compose.onRoot().captureToImage().asAndroidBitmap()
            val instrumentation = androidx.test.platform.app.InstrumentationRegistry.getInstrumentation()
            val output = java.io.File(instrumentation.targetContext.getExternalFilesDir(null), "plural-count-$tag.png")
            output.outputStream().use { bitmap.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it) }
            bitmap.recycle()
            android.os.ParcelFileDescriptor.AutoCloseInputStream(instrumentation.uiAutomation.executeShellCommand("cp ${output.absolutePath} /sdcard/Pictures/plural-count-$tag.png")).use { it.readBytes() }
        }
    }

    @Test fun countCategoriesPreserveArabicDualAndRussianEndings() {
        val context = androidx.test.platform.app.InstrumentationRegistry.getInstrumentation().targetContext
        val counts = listOf(0, 1, 2, 3, 11, 21, 100, 102)
        val expected = mapOf(
            "ar" to listOf(
                "لا أحاديث" to "لا توجد لغات متاحة", "%d حديث" to "%d لغة متاحة",
                "حديثان" to "لغتان متاحتان", "%d أحاديث" to "%d لغات متاحة",
                "%d حديثًا" to "%d لغة متاحة", "%d حديثًا" to "%d لغة متاحة",
                "%d حديث" to "%d لغة متاحة", "%d حديث" to "%d لغة متاحة",
            ),
            "ru" to listOf(
                "%d хадисов" to "%d языков доступно", "%d хадис" to "%d язык доступен",
                "%d хадиса" to "%d языка доступны", "%d хадиса" to "%d языка доступны",
                "%d хадисов" to "%d языков доступно", "%d хадис" to "%d язык доступен",
                "%d хадисов" to "%d языков доступно", "%d хадиса" to "%d языка доступны",
            ),
        )
        for ((tag, forms) in expected) {
            val locale = java.util.Locale.forLanguageTag(tag)
            val config = android.content.res.Configuration(context.resources.configuration).apply { setLocale(locale) }
            val resources = context.createConfigurationContext(config).resources
            for ((index, count) in counts.withIndex()) {
                assertEquals("$tag:$count", String.format(locale, forms[index].first, count), resources.getQuantityString(com.hadithly.app.R.plurals.reader_hadith_count, count, count))
                assertEquals("$tag:$count", String.format(locale, forms[index].second, count), resources.getQuantityString(com.hadithly.app.R.plurals.settings_languages_available, count, count))
            }
        }
    }

    @Test fun volumeCountUsesRussianPluralForms() {
        val context = androidx.test.platform.app.InstrumentationRegistry.getInstrumentation().targetContext
        val config = android.content.res.Configuration(context.resources.configuration).apply { setLocale(java.util.Locale.forLanguageTag("ru")) }
        val resources = context.createConfigurationContext(config).resources
        assertEquals("3 хадиса", resources.getQuantityString(com.hadithly.app.R.plurals.reader_hadith_count, 3, 3))
    }

    @Test
    fun volumeHeaderShowsLocalizedCount() {
        // Resolve the expectation through the framework ICU plural table in
        // the same configuration (the emulator may run a non-English system
        // locale); the XML quantities per locale are proven in ReaderR6ATest.
        var expectedCount = ""
        compose.setContent {
            HadithlyTheme {
                expectedCount = androidx.compose.ui.platform.LocalContext.current.resources
                    .getQuantityString(
                        com.hadithly.app.R.plurals.reader_hadith_count,
                        10,
                        10,
                    )
                VolumeStartHeader(title = "Volume 2", hadithCount = 10)
            }
        }

        compose.onNodeWithText("Volume 2").assertIsDisplayed()
        compose.runOnIdle { assertTrue(expectedCount.isNotBlank()) }
        compose.onNodeWithText(expectedCount).assertIsDisplayed()
    }

    @Test
    fun chapterHeaderIsQuietNameOnly() {
        compose.setContent {
            HadithlyTheme {
                ReaderChapterHeader(title = "Belief", arabicTitle = "الإيمان")
            }
        }

        compose.onNodeWithTag("reader.chapterHeader").assertIsDisplayed()
        compose.onNodeWithText("Belief").assertIsDisplayed()
        compose.onNodeWithText("الإيمان").assertIsDisplayed()
        compose.onNodeWithText("Chapter", substring = true).assertDoesNotExist()
    }

    @Test
    fun chapterHeaderOmitsArabicWhenMissing() {
        compose.setContent {
            HadithlyTheme {
                ReaderChapterHeader(title = "Belief", arabicTitle = null)
            }
        }
        compose.onNodeWithText("Belief").assertIsDisplayed()
    }

    @Test
    fun chapterHeaderOmitsArabicWhenSame() {
        compose.setContent {
            HadithlyTheme {
                ReaderChapterHeader(title = "Belief", arabicTitle = "Belief")
            }
        }
        // Exactly one Belief node: no duplicate Arabic second line.
        compose.onAllNodesWithText("Belief").assertCountEquals(1)
    }

    @Test fun arabicOnlyVolumeTitlesUseUILocaleAndPreserveSourceNames() {
        var locale by androidx.compose.runtime.mutableStateOf("ru")
        compose.setContent { androidx.compose.runtime.key(locale) { LocalizedPreview(ReaderTheme.LIGHT, locale) {
            androidx.compose.foundation.layout.Column(Modifier.statusBarsPadding().padding(16.dp)) {
                ReaderVolumePills(
                    policy = ReaderPagingPolicy(PageDirection.LTR),
                    state = ReaderPagePills.State(
                        ReaderPagePills.Pill("Volume 1", ReaderPagePills.Target.VolumeLast("1"), ReaderPageTurn.PREVIOUS, true),
                        ReaderPagePills.Pill("Original source title", ReaderPagePills.Target.VolumeFirst("2"), ReaderPageTurn.NEXT, true)), onFollow = {})
            }
        } } }
        for ((tag, expected) in listOf("ru" to "Том 1", "ar" to "المجلد 1")) {
            compose.runOnIdle { locale = tag }
            compose.onNodeWithText(expected).assertIsDisplayed()
            compose.onNodeWithText("Original source title").assertIsDisplayed()
        }
    }

    @Test fun formattedLabelsUseBaseLocaleFallbackAndPreserveSourceArguments() {
        val context = androidx.test.platform.app.InstrumentationRegistry.getInstrumentation().targetContext
        for ((tag, expected) in listOf("fr-CA" to "Page suivante, Source %lld %@", "zz-ZZ" to "Next page, Source %lld %@")) {
            val configuration = android.content.res.Configuration(context.resources.configuration).apply { setLocale(java.util.Locale.forLanguageTag(tag)) }
            assertEquals(expected, context.createConfigurationContext(configuration).nativeText("Next page, %1$@", "Source %lld %@"))
        }
    }

    @Test fun pagePillsFollowReadingDirectionIndependentOfUILanguage() {
        compose.setContent { LocalizedPreview(ReaderTheme.LIGHT, "en") {
            ReaderVolumePills(policy = ReaderPagingPolicy(PageDirection.RTL),
                state = ReaderPagePills.State(
                    ReaderPagePills.Pill("Page 1", ReaderPagePills.Target.Page(0), ReaderPageTurn.PREVIOUS, false),
                    ReaderPagePills.Pill("Page 3", ReaderPagePills.Target.Page(2), ReaderPageTurn.NEXT, false)), onFollow = {})
        } }
        val previous = compose.onNodeWithTag("reader.previousPage").fetchSemanticsNode().boundsInRoot
        val next = compose.onNodeWithTag("reader.nextPage").fetchSemanticsNode().boundsInRoot
        assertTrue("Previous must be on the right for RTL reading", previous.left > next.left)
    }

    @Test fun pageControlsUseSelectedLanguage() {
        var locale by androidx.compose.runtime.mutableStateOf("en")
        var direction by androidx.compose.runtime.mutableStateOf(PageDirection.LTR)
        var followed: ReaderPagePills.Target? = null
        compose.setContent { androidx.compose.runtime.key(locale, direction) { LocalizedPreview(ReaderTheme.LIGHT, locale) {
            androidx.compose.foundation.layout.Column(Modifier.fillMaxSize().statusBarsPadding().navigationBarsPadding().padding(16.dp)) {
                androidx.compose.foundation.layout.Box(Modifier.height(120.dp)) {
                    ReaderProgressHUD(androidx.compose.runtime.remember { androidx.compose.runtime.mutableStateOf(1 to 0.3f) }, 1, 3, 1, 0.5, true, true)
                }
                ReaderVolumePills(policy = ReaderPagingPolicy(direction),
                    state = ReaderPagePills.State(
                        ReaderPagePills.Pill("Original source: 57", ReaderPagePills.Target.VolumeLast("source"), ReaderPageTurn.PREVIOUS, true),
                        ReaderPagePills.Pill("Ignored page text", ReaderPagePills.Target.Page(1), ReaderPageTurn.NEXT, false)),
                    onFollow = { followed = it.target })
                ReaderEndNavigation(ReaderPagingPolicy(direction), 1, 3, {})
            }
        } } }
        for ((tag, pageTemplate, totalTemplate, previousTemplate, nextTemplate) in listOf(
            listOf("en", "Page %1\$@", "Page %1\$@ of %2\$@", "Previous page, %1\$@", "Next page, %1\$@"),
            listOf("ar", "الصفحة %1\$@", "الصفحة %1\$@ من %2\$@", "الصفحة السابقة، %1\$@", "الصفحة التالية، %1\$@"),
            listOf("ru", "Страница %1\$@", "Страница %1\$@ из %2\$@", "Предыдущая страница, %1\$@", "Следующая страница, %1\$@"),
            listOf("kk", "%1\$@-бет", "%1\$@ / %2\$@-бет", "Алдыңғы бет, %1\$@", "Келесі бет, %1\$@"),
            listOf("ky", "%1\$@-бет", "%1\$@ / %2\$@-бет", "Мурунку бет, %1\$@", "Кийинки бет, %1\$@"),
            listOf("uz", "%1\$@-sahifa", "%1\$@ / %2\$@-sahifa", "Oldingi sahifa, %1\$@", "Keyingi sahifa, %1\$@"),
            listOf("tr", "Sayfa %1\$@", "%2\$@ sayfadan %1\$@. sayfa", "Önceki sayfa, %1\$@", "Sonraki sayfa, %1\$@"),
            listOf("id", "Halaman %1\$@", "Halaman %1\$@ dari %2\$@", "Halaman sebelumnya, %1\$@", "Halaman berikutnya, %1\$@"),
            listOf("ur", "صفحہ %1\$@", "%2\$@ میں سے صفحہ %1\$@", "پچھلا صفحہ، %1\$@", "اگلا صفحہ، %1\$@"),
            listOf("fr", "Page n° %1\$@", "Page %1\$@ sur %2\$@", "Page précédente, %1\$@", "Page suivante, %1\$@"),
            listOf("es-419", "Página %1\$@", "Página %1\$@ de %2\$@", "Página anterior, %1\$@", "Página siguiente, %1\$@"),
            listOf("pt-BR", "Página %1\$@", "Página %1\$@ de %2\$@", "Página anterior, %1\$@", "Próxima página, %1\$@"),
            listOf("sw", "Ukurasa %1\$@", "Ukurasa %1\$@ kati ya %2\$@", "Ukurasa uliotangulia, %1\$@", "Ukurasa unaofuata, %1\$@"),
            listOf("hi", "पृष्ठ %1\$@", "%2\$@ में से पृष्ठ %1\$@", "पिछला पृष्ठ, %1\$@", "अगला पृष्ठ, %1\$@"),
            listOf("bn", "পৃষ্ঠা %1\$@", "%2\$@-এর মধ্যে পৃষ্ঠা %1\$@", "আগের পৃষ্ঠা, %1\$@", "পরের পৃষ্ঠা, %1\$@")
        )) {
            for (readingDirection in listOf(PageDirection.LTR, PageDirection.RTL)) {
                compose.runOnIdle { locale = tag; direction = readingDirection; followed = null }
                val value = java.util.Locale.forLanguageTag(tag)
                val number = java.text.NumberFormat.getIntegerInstance(value)
                val page = String.format(value, pageTemplate.replace('@', 's'), number.format(2))
                val previous = compose.onAllNodesWithTag("reader.previousPage").onFirst()
                val next = compose.onAllNodesWithTag("reader.nextPage").onFirst()
                assertEquals(String.format(value, previousTemplate.replace('@', 's'), "Original source: 57"), withoutDirectionalMarks(previous.fetchSemanticsNode().config[androidx.compose.ui.semantics.SemanticsProperties.ContentDescription].single()))
                assertEquals(String.format(value, nextTemplate.replace('@', 's'), page), withoutDirectionalMarks(next.fetchSemanticsNode().config[androidx.compose.ui.semantics.SemanticsProperties.ContentDescription].single()))
                val previousBounds = previous.fetchSemanticsNode().boundsInRoot
                val nextBounds = next.fetchSemanticsNode().boundsInRoot
                assertEquals(readingDirection == PageDirection.RTL, previousBounds.left > nextBounds.left)
                previous.assertHeightIsAtLeast(48.dp); next.assertHeightIsAtLeast(48.dp)
                val total = compose.onNodeWithTag("reader.pagePill", useUnmergedTree = true)
                total.assertIsDisplayed()
                assertEquals(String.format(value, totalTemplate.replace('@', 's'), number.format(2), number.format(3)), withoutDirectionalMarks(total.fetchSemanticsNode().config[androidx.compose.ui.semantics.SemanticsProperties.Text].single().text))
                compose.onNodeWithTag("reader.unfocusedPageBar").assertIsDisplayed()
                assertEquals(page, withoutDirectionalMarks(compose.onNodeWithTag("reader.unfocusedPageBar").fetchSemanticsNode().config[androidx.compose.ui.semantics.SemanticsProperties.ContentDescription].single()))
                previous.performClick(); compose.runOnIdle { assertEquals(ReaderPagePills.Target.VolumeLast("source"), followed) }
                next.performClick(); compose.runOnIdle { assertEquals(ReaderPagePills.Target.Page(1), followed) }
                val bitmap = compose.onRoot().captureToImage().asAndroidBitmap()
                val instrumentation = androidx.test.platform.app.InstrumentationRegistry.getInstrumentation()
                val output = java.io.File(instrumentation.targetContext.getExternalFilesDir(null), "page-controls-$tag-${readingDirection.name}.png")
                output.outputStream().use { bitmap.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it) }; bitmap.recycle()
                android.os.ParcelFileDescriptor.AutoCloseInputStream(instrumentation.uiAutomation.executeShellCommand("cp ${output.absolutePath} /sdcard/Pictures/${output.name}")).use { it.readBytes() }
            }
        }
    }

    private fun withoutDirectionalMarks(value: String) = value.replace(Regex("[\u200e\u200f\u061c\u202a-\u202e\u2066-\u2069]"), "")

    @Test
    fun pagePillsKeepChevronsAdjacentAndNameVolumeAtEdge() {
        var followed: ReaderPagePills.Pill? = null
        compose.setContent {
            LocalizedPreview(ReaderTheme.LIGHT, "en") {
                ReaderVolumePills(
                    policy = ReaderPagingPolicy(PageDirection.LTR),
                    state = ReaderPagePills.State(
                        previous = ReaderPagePills.Pill(
                            label = "Volume 1: Revelation",
                            target = ReaderPagePills.Target.VolumeLast("1"),
                            turn = ReaderPageTurn.PREVIOUS,
                            crossesVolume = true,
                        ),
                        next = ReaderPagePills.Pill(
                            label = "Page 2",
                            target = ReaderPagePills.Target.Page(1),
                            turn = ReaderPageTurn.NEXT,
                            crossesVolume = false,
                        ),
                    ),
                    onFollow = { followed = it },
                )
            }
        }

        compose.onNodeWithTag("reader.pagePills").assertIsDisplayed()
        compose.onNodeWithText("Volume 1: Revelation").assertIsDisplayed()
        compose.onNodeWithText("Page 2").assertIsDisplayed()
        compose.onNodeWithTag("reader.previousPage").assertIsDisplayed()
        compose.onNodeWithTag("reader.nextPage").assertIsDisplayed()
        compose.onNodeWithTag("reader.previousPage").performClick()
        compose.runOnIdle { assertEquals(ReaderPagePills.Target.VolumeLast("1"), followed?.target) }
    }

    @Test
    fun pagePillsHideAbsoluteOutwardEdge() {
        compose.setContent {
            HadithlyTheme {
                ReaderVolumePills(
                    policy = ReaderPagingPolicy(PageDirection.LTR),
                    state = ReaderPagePills.State(
                        previous = null,
                        next = ReaderPagePills.Pill(
                            label = "Volume 2: Belief",
                            target = ReaderPagePills.Target.VolumeFirst("2"),
                            turn = ReaderPageTurn.NEXT,
                            crossesVolume = true,
                        ),
                    ),
                    onFollow = {},
                )
            }
        }

        compose.onNodeWithTag("reader.pagePills").assertIsDisplayed()
        compose.onNodeWithText("Volume 2: Belief").assertIsDisplayed()
        compose.onNodeWithTag("reader.previousPage").assertDoesNotExist()
        compose.onNodeWithTag("reader.nextPage").assertIsDisplayed()
    }

    @Test
    fun longPressOpensMenuWithAllActions() {
        // A loaded non-English translation gates the Report item in.
        val loaded = TranslationUiState.Loaded(
            com.hadithly.app.core.data.ReaderTranslation(
                translationId = "t1",
                translation = "Rendering",
                source = "gemini_ai",
                sourceLabel = "AI",
            ),
        )
        compose.setContent { block(translationState = loaded) }

        compose.onNodeWithTag("reader.copy").assertDoesNotExist()
        compose.onNodeWithTag("reader.hadithBlock").performTouchInput {
            down(0, center)
            move()
            advanceEventTime(viewConfiguration.longPressTimeoutMillis)
            up(0)
        }
        compose.waitForIdle()

        for (tag in listOf(
            "reader.bookmark",
            "reader.favorite",
            "reader.note",
            "reader.copy",
            "reader.share",
            "reader.reportTranslation",
            "reader.suggestTranslation",
        )) {
            compose.onNodeWithTag(tag).assertIsDisplayed()
        }
    }

    @Test
    fun readerAndSavedShareOnlyTheExactPublicUrl() {
        val shared = hadith("9").copy(
            provider = "sunnah_com",
            canonicalId = "sunnah_com:bukhari:9",
            arabicText = "نص مختلف"
        )
        val item = SavedItemEntry(
            shared._id,
            1.0,
            2.0,
            bookmarkCreatedAt = 1.0,
            noteContent = "Private note",
            hadith = shared.savedReference().toBookmark(1.0).toRef()
        )
        val expected = "https://hadithly.app/hadith/sunnah_com/bukhari/9"
        var showSaved by mutableStateOf(false)
        var savedUrl: String? = null
        lateinit var chooser: Intent
        val app = InstrumentationRegistry.getInstrumentation().targetContext
        compose.setContent {
            if (showSaved) {
                HadithlyTheme {
                    SharedSavedItemRow(
                        item,
                        emptyList(),
                        false,
                        onOpen = {},
                        onRemove = { _, _, _ -> },
                        onMove = {},
                        onCopy = {},
                        onShare = { savedUrl = it },
                        onOpenReader = {}
                    )
                }
            } else {
                val base = LocalContext.current
                val capture = object : ContextWrapper(base) {
                    override fun startActivity(intent: Intent) {
                        chooser = intent
                    }
                }
                CompositionLocalProvider(LocalContext provides capture) {
                    block(hadith = shared)
                }
            }
        }
        compose.onNodeWithTag("reader.hadithBlock").performTouchInput {
            down(0, center)
            move()
            advanceEventTime(viewConfiguration.longPressTimeoutMillis)
            up(0)
        }
        compose.onNodeWithTag("reader.share").performClick()
        compose.runOnIdle {
            assertEquals(Intent.ACTION_CHOOSER, chooser.action)
            val send = requireNotNull(chooser.getParcelableExtra<Intent>(Intent.EXTRA_INTENT))
            assertEquals(Intent.ACTION_SEND, send.action)
            assertEquals(expected, send.getStringExtra(Intent.EXTRA_TEXT))
            showSaved = true
        }
        compose.onNodeWithTag("saved.actions.${shared._id}").performClick()
        compose.onNodeWithText(app.getString(com.hadithly.app.R.string.saved_share)).performClick()
        compose.runOnIdle { assertEquals(expected, savedUrl) }
    }

    @Test
    fun explanationSelectionIsPassiveAndRequiresAnOriginal() {
        var starts = 0
        var panel by mutableStateOf(LayeredAiPanel("Record 12", "ru", LayeredAiStage.Publisher))
        compose.setContent {
            HadithlyTheme {
                LayeredAiSheet(
                    panel = panel,
                    onLocale = { error("Unexpected locale change") },
                    onExplanation = {
                        panel = panel.copy(explanation = it, stage = LayeredAiStage.Eligible)
                    },
                    onGenerate = {
                        assertTrue(panel.explanation)
                        starts++
                        panel = panel.copy(stage = LayeredAiStage.Complete("Пояснение"))
                    },
                    onCancel = { error("Unexpected cancellation") },
                    onDismiss = {}
                )
            }
        }
        compose.onNodeWithTag("reader.ai.explanation").assertDoesNotExist()
        compose.runOnIdle { panel = panel.copy(explanationCredit = "Publisher · v1") }
        compose.onNodeWithTag("reader.ai.explanation").performClick()
        compose.onNodeWithText("Publisher · v1").assertIsDisplayed()
        compose.runOnIdle { assertEquals(0, starts) }
        compose.onNodeWithTag("reader.ai.generate").performClick()
        compose.onNodeWithTag("reader.ai.privateResult").assertTextEquals("Пояснение")
        compose.onNodeWithText("Hadithly AI").assertIsDisplayed()
        compose.runOnIdle { assertEquals(1, starts) }
    }

    @Test
    fun layeredAiOptionsOpenOnlyFromThePassageMenu() {
        var opened by mutableStateOf(false)
        val published = hadith().copy(provider = "layered")
        compose.setContent {
            block(hadith = published, onOpenLayeredAi = { opened = true })
            if (opened) {
                HadithlyTheme {
                    LayeredAiSheet(
                        panel = LayeredAiPanel(
                            published.referenceDisplay,
                            "en",
                            LayeredAiStage.Publisher
                        ),
                        onLocale = { error("Unexpected locale change") },
                        onGenerate = { error("Unexpected generation") },
                        onCancel = { error("Unexpected cancellation") },
                        onDismiss = { opened = false }
                    )
                }
            }
        }

        compose.onNodeWithTag("reader.ai.sheet").assertDoesNotExist()
        compose.onNodeWithTag("reader.hadithBlock").performTouchInput {
            down(0, center)
            move()
            advanceEventTime(viewConfiguration.longPressTimeoutMillis)
            up(0)
        }
        compose.onNodeWithTag("reader.ai.sheet").assertDoesNotExist()
        compose.onNodeWithTag("reader.ai.options").assertIsDisplayed().performClick()
        compose.onNodeWithTag("reader.ai.sheet").assertIsDisplayed()
        compose.onNodeWithTag("reader.ai.generate").assertDoesNotExist()
        compose.onNodeWithTag("reader.ai.privateResult").assertDoesNotExist()
    }

    // TalkBack custom actions ride on the same seven-action list as the
    // long-press menu (one code path in HadithBlock); their label-for-label
    // equivalence and invocation are proven in ReaderR6ATest, since this
    // Compose version keeps the CustomActions storage key private and the
    // test API cannot read it back. The menu side is proven on-device above.
}
