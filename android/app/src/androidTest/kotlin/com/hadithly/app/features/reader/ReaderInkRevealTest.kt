package com.hadithly.app.features.reader

import android.content.ContextWrapper
import android.os.ParcelFileDescriptor
import android.provider.Settings
import android.util.Log
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsEnabled
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasAnyDescendant
import androidx.compose.ui.test.hasScrollToIndexAction
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDisplayed
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToIndex
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeUp
import androidx.lifecycle.ViewModelStore
import androidx.lifecycle.ViewModelStoreOwner
import androidx.lifecycle.viewmodel.compose.LocalViewModelStoreOwner
import androidx.test.platform.app.InstrumentationRegistry
import com.hadithly.app.HadithlyApplication
import com.hadithly.app.core.data.AuthenticityClaim
import com.hadithly.app.core.data.CollectionOutlineResult
import com.hadithly.app.core.data.GuestDataStore
import com.hadithly.app.core.data.OutlineVolume
import com.hadithly.app.core.data.ReaderHadith
import com.hadithly.app.core.data.ReaderPageResult
import com.hadithly.app.core.data.ReaderTargetSource
import com.hadithly.app.core.data.ReaderTranslation
import com.hadithly.app.core.data.UserLibraryModel
import com.hadithly.app.core.data.TranslationAllowance
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.theme.LocalizedPreview
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.flow
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class ReaderInkRevealTest {
    @get:Rule val compose = createAndroidComposeRule<ComponentActivity>()

    @Test fun twoLongTranslationsRevealInReader() = checkReader(reducedMotion = false)
    @Test fun wordSpacedTranslationsRevealInReader() = checkReader(reducedMotion = false, wordSpacing = true)
    @Test fun justifiedTranslationsRevealInReader() = checkReader(reducedMotion = false, justified = true)
    @Test fun reducedMotionDrawsCompleteTranslationImmediately() = checkReader(reducedMotion = true)

    @Test fun translationFeedbackInReader() = checkReader(reducedMotion = false, feedback = true)

    private fun checkReader(reducedMotion: Boolean, feedback: Boolean = false, wordSpacing: Boolean = false, justified: Boolean = false) {
        val activity = compose.activity
        val app = activity.application as HadithlyApplication
        assertNull(com.clerk.api.Clerk.user)
        val originalPreferences = app.preferences.preferences.value
        val scale = Settings.Global.ANIMATOR_DURATION_SCALE
        val originalScale = Settings.Global.getString(app.contentResolver, scale)
        val directory = kotlin.io.path.createTempDirectory(app.cacheDir.toPath(), "reader-ink").toFile()
        val isolated = object : ContextWrapper(app) { override fun getFilesDir() = directory }
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
        val library = UserLibraryModel(GuestDataStore(isolated), scope)
        val owner = object : ViewModelStoreOwner { override val viewModelStore = ViewModelStore() }
        val releases = stories.associate { story -> story.number to CompletableDeferred<Unit>() }
        val requested = mutableListOf<String>()
        val items = stories.map { it.hadith() }
        val page = ReaderPageResult(items, page = 1.0, pageSize = items.size.toDouble(), totalPages = 1.0, hasMore = false)
        var allowance: TranslationAllowance? = null
        var failureAttempt = 0
        lateinit var model: ReaderViewModel

        fun preferences(arabic: Boolean) {
            app.preferences.adoptServer(originalPreferences.copy(
                uiLocale = "en", translationLocale = "ru", readerTheme = ReaderTheme.PAPER,
                arabicVisible = arabic, translationVisible = true, arabicFontSize = 26f, translationFontSize = 16f,
                updatedAt = app.preferences.preferences.value.updatedAt + 1,
            ))
        }

        try {
            shell("settings put global $scale ${if (reducedMotion) 0 else 1}")
            compose.runOnUiThread {
                if (wordSpacing) app.preferences.setTranslationType(originalPreferences.translationFont, originalPreferences.translationFontSize, wordSpacing = 24)
                if (justified) app.preferences.setTranslationType(originalPreferences.translationFont, originalPreferences.translationFontSize, justified = true)
                preferences(arabic = !feedback)
                model = ReaderViewModel(
                    app, "bukhari", null, null, null, ReaderTargetSource.COLLECTION,
                    library = library,
                    outlineLoader = { CollectionOutlineResult(listOf(OutlineVolume("1", "The beginning of revelation", hadithCount = 2.0))) },
                    pageLoader = { _, _, _ -> page },
                    translationReads = ReaderTranslationReads(defaults = { _, _ -> emptyList() }, publications = { flow { awaitCancellation() } }),
                    translationRequests = ReaderTranslationRequests(
                        isSignedIn = { true }, stored = { _, _ -> null }, allowance = { allowance },
                        generate = { id, language ->
                            val story = stories.single { it.hadith().internalId == id }
                            assertEquals("ru", language)
                            requested += story.number
                            if (feedback) {
                                Log.i("InkReveal", "Feedback request ${story.number}")
                                delay(if (story.number == "1") 1_400 else 850)
                                if (story.number == "3") {
                                    when (++failureAttempt) {
                                        1 -> error("Fixture failure")
                                        2 -> error("AI_RATE_LIMITED retryAt: ${System.currentTimeMillis() + 8_000}")
                                        else -> {
                                            allowance = TranslationAllowance(5.0, 0.0, (System.currentTimeMillis() + 86_400_000).toDouble())
                                            error("AI_GENERATION_QUOTA_EXCEEDED")
                                        }
                                    }
                                }
                            } else {
                                releases.getValue(story.number).await()
                            }
                            ReaderTranslation("ink-${story.number}", story.translation, source = "gemini_ai", sourceLabel = "Fixture")
                        },
                    ),
                )
                owner.viewModelStore.put("reader-47", model)
                activity.setContent {
                    CompositionLocalProvider(LocalViewModelStoreOwner provides owner) {
                        LocalizedPreview(ReaderTheme.PAPER, "en") {
                            ReaderScreen("bukhari", "Sahih al-Bukhari", null, null, null, ReaderTargetSource.COLLECTION, 47L, {})
                        }
                    }
                }
            }
            compose.waitUntil(10_000) { model.currentPageHadiths().size == 2 && model.state.value.verticalLanding == null }
            compose.waitForIdle()
            val list = compose.onNode(hasScrollToIndexAction() and hasAnyAncestor(hasTestTag("reader.pageViewport")), useUnmergedTree = true)
            if (feedback) {
                checkFeedback(list)
                assertEquals(listOf("1", "3", "3", "3"), requested)
                return
            }
            for ((index, story) in stories.withIndex()) {
                if (reducedMotion && index != 0) break
                val arabicVisible = index == 0
                if (!arabicVisible) compose.runOnIdle { preferences(arabic = false) }
                list.performScrollToIndex(index + 1)
                val label = hadithHeaderText("bukhari", "Sahih al-Bukhari", story.number)
                val row = hasTestTag("reader.hadithBlock") and hasAnyDescendant(hasText(label))
                val translate = compose.onNode(hasTestTag("reader.generateTranslation") and hasAnyAncestor(row), useUnmergedTree = true)
                val original = compose.onNodeWithText(story.arabic, useUnmergedTree = true)
                if (arabicVisible) original.assertIsDisplayed() else original.assertDoesNotExist()
                val result = compose.onNodeWithText(story.translation, useUnmergedTree = true)
                result.assertDoesNotExist()

                Log.i("InkReveal", "Translate row ${story.number}; Arabic visible=$arabicVisible")
                translate.assertIsDisplayed().performTouchInput { click() }
                val loading = compose.onNodeWithText("Translating", useUnmergedTree = true)
                loading.assertIsDisplayed()
                if (!reducedMotion) playFrames(30)
                val originalBefore = if (arabicVisible) original.fetchSemanticsNode().boundsInRoot else null
                compose.mainClock.autoAdvance = false
                releases.getValue(story.number).complete(Unit)
                compose.waitUntil(5_000) { model.state.value.translations[story.hadith().internalId] is TranslationUiState.Loaded }
                compose.mainClock.advanceTimeBy(64)
                result.assertIsDisplayed()
                val firstBounds = result.fetchSemanticsNode().boundsInRoot
                val first = result.captureToImage().asAndroidBitmap()
                val ready = compose.onNode(
                    hasTestTag("reader.translationAnnouncement") and hasAnyAncestor(row) and
                        SemanticsMatcher.expectValue(SemanticsProperties.ContentDescription, listOf("Translation ready")),
                    useUnmergedTree = true,
                )
                ready.assert(SemanticsMatcher.expectValue(SemanticsProperties.ContentDescription, listOf("Translation ready")))
                ready.assert(SemanticsMatcher.expectValue(SemanticsProperties.LiveRegion, LiveRegionMode.Polite))
                Log.i("InkReveal", "Result row ${story.number}; bounds=$firstBounds, motionReduced=$reducedMotion")
                if (reducedMotion) compose.mainClock.advanceTimeBy(750) else playFrames(50)
                assertEquals(firstBounds, result.fetchSemanticsNode().boundsInRoot)
                val settled = result.captureToImage().asAndroidBitmap()
                if (reducedMotion) assertTrue("Reduced Motion paints final glyphs immediately", first.sameAs(settled))
                else assertFalse("Ink changes while final layout is stable", first.sameAs(settled))
                if (originalBefore != null) assertEquals(originalBefore, original.fetchSemanticsNode().boundsInRoot)
                else original.assertDoesNotExist()
                Log.i("InkReveal", "Settled row ${story.number}; bounds=${result.fetchSemanticsNode().boundsInRoot}")
                compose.mainClock.autoAdvance = true
                if (!reducedMotion) Thread.sleep(1_200)
            }
            if (!reducedMotion) {
                val longText = stories.last().translation
                val result = compose.onNodeWithText(longText, useUnmergedTree = true)
                val before = result.fetchSemanticsNode().boundsInRoot
                compose.onRoot().performTouchInput { swipeUp(startY = bottom - 220f, endY = top + 350f, durationMillis = 650) }
                compose.waitForIdle()
                val after = result.fetchSemanticsNode().boundsInRoot
                assertTrue("The swipe should move the reading viewport: $before -> $after", after.top < before.top)
                assertEquals(0, model.state.value.pageIndex)
                assertEquals(listOf("1", "3"), requested)
                Log.i("InkReveal", "Settled translation scrolled without changing page; $before -> $after")
                Thread.sleep(900)
            } else {
                assertEquals(listOf("1"), requested)
            }
        } finally {
            compose.mainClock.autoAdvance = true
            compose.runOnUiThread {
                owner.viewModelStore.clear()
                app.preferences.adoptServer(originalPreferences.copy(updatedAt = app.preferences.preferences.value.updatedAt + 1))
                if (wordSpacing) app.preferences.setTranslationType(originalPreferences.translationFont, originalPreferences.translationFontSize, wordSpacing = originalPreferences.typography.translationWordSpacing)
                if (justified) app.preferences.setTranslationType(originalPreferences.translationFont, originalPreferences.translationFontSize, justified = originalPreferences.typography.translationJustified)
            }
            scope.cancel()
            directory.deleteRecursively()
            if (originalScale == null) shell("settings delete global $scale")
            else shell("settings put global $scale $originalScale")
        }
    }

    private fun checkFeedback(list: androidx.compose.ui.test.SemanticsNodeInteraction) {
        fun tag(value: String) = compose.onNodeWithTag(value, useUnmergedTree = true)
        fun translate(number: String) {
            val label = hadithHeaderText("bukhari", "Sahih al-Bukhari", number)
            val row = hasTestTag("reader.hadithBlock") and hasAnyDescendant(hasText(label))
            compose.onNode(hasTestTag("reader.generateTranslation") and hasAnyAncestor(row), useUnmergedTree = true)
                .assertIsDisplayed().performClick()
        }
        fun awaitText(value: String) {
            compose.waitUntil(8_000) {
                compose.onAllNodes(hasText(value), useUnmergedTree = true).fetchSemanticsNodes().isNotEmpty()
            }
            compose.onNodeWithText(value, useUnmergedTree = true).assertIsDisplayed()
        }
        val hint = compose.onNodeWithContentDescription("Dismiss hint", useUnmergedTree = true)
        if (hint.isDisplayed()) hint.performClick()
        list.performScrollToIndex(1)
        translate("1")
        awaitText("Translating")
        awaitText(stories.first().translation)
        Thread.sleep(1_200)
        list.performScrollToIndex(2)
        translate("3")
        awaitText("Translation couldn’t finish")
        Thread.sleep(1_200)
        tag("reader.retryTranslation").assertIsEnabled().performClick()
        awaitText("Translation temporarily unavailable")
        tag("reader.translationRetryAt").assertIsDisplayed()
        tag("reader.retryTranslation").assertIsNotEnabled()
        compose.waitUntil(12_000) {
            compose.onAllNodes(
                hasTestTag("reader.retryTranslation") and androidx.compose.ui.test.isEnabled(),
                useUnmergedTree = true,
            ).fetchSemanticsNodes().isNotEmpty()
        }
        tag("reader.retryTranslation").performClick()
        awaitText("Translation allowance used")
        tag("reader.translationRetryAt").assertIsDisplayed()
        Thread.sleep(1_200)
        tag("reader.quotaPaywall").performClick()
        compose.waitUntil(8_000) {
            compose.onAllNodes(hasTestTag("paywall.quota"), useUnmergedTree = true).fetchSemanticsNodes().isNotEmpty()
        }
        tag("paywall.quota").assertIsDisplayed()
        Thread.sleep(1_200)
        tag("paywall.keepReading").performScrollTo().performClick()
        tag("reader.quotaPaywall").assertIsDisplayed()
        Thread.sleep(900)
    }

    private fun playFrames(count: Int) {
        val previous = compose.mainClock.autoAdvance
        compose.mainClock.autoAdvance = false
        repeat(count) {
            compose.mainClock.advanceTimeByFrame()
            Thread.sleep(17)
        }
        compose.mainClock.autoAdvance = previous
    }

    private fun shell(command: String) {
        val ui = InstrumentationRegistry.getInstrumentation().uiAutomation
        ParcelFileDescriptor.AutoCloseInputStream(ui.executeShellCommand(command)).use { it.readBytes() }
    }

    private data class Story(val number: String, val arabic: String, val translation: String) {
        fun hadith() = ReaderHadith("ink-$number", "sunnah_now", "sunnah_now:bukhari:$number", number, "bukhari",
            volumeId = "1", arabicText = arabic, referenceDisplay = "Bukhari $number", collectionName = "Sahih al-Bukhari",
            authenticity = AuthenticityClaim("source", normalizedGrade = "sahih", claimScope = "hadith", sourceLabel = "Fixture",
                sourceName = "Fixture", sourceUrl = "", verificationMethod = "fixture"))
    }

    private val stories = listOf(
        Story("1", "إِنَّمَا الْأَعْمَالُ بِالنِّيَّاتِ، وَإِنَّمَا لِكُلِّ امْرِئٍ مَا نَوَى، فَمَنْ كَانَتْ هِجْرَتُهُ إِلَى دُنْيَا يُصِيبُهَا أَوْ إِلَى امْرَأَةٍ يَنْكِحُهَا فَهِجْرَتُهُ إِلَى مَا هَاجَرَ إِلَيْهِ.",
            "Дела оцениваются по намерениям, и каждому достанется то, что он намеревался получить. Кто переселился ради мирской выгоды или ради женщины, на которой хотел жениться, тому его переселение будет засчитано ради того, к чему он переселился."),
        Story("3", "أَوَّلُ مَا بُدِئَ بِهِ رَسُولُ اللَّهِ ﷺ مِنَ الْوَحْيِ الرُّؤْيَا الصَّالِحَةُ فِي النَّوْمِ.",
            """
                Аиша рассказывала, что откровение впервые пришло к Посланнику Аллаха в правдивых снах. Каждый сон сбывался ясно, как рассвет. Затем он полюбил уединение и проводил в пещере Хира по нескольку ночей в поклонении. Он брал с собой припасы, а когда они заканчивались, возвращался к Хадидже за новыми.

                Однажды в пещере к нему явился ангел и велел читать. Посланник ответил, что не умеет читать. Ангел сжал его так сильно, что он едва мог вынести это, потом отпустил и снова велел читать. Так повторилось трижды. Затем ангел велел ему читать во имя Господа, Который сотворил человека из сгустка, и напомнил о щедрости Господа.

                Посланник вернулся к Хадидже, дрожа, и попросил укрыть его. Когда страх прошёл, он рассказал о случившемся и сказал, что опасается за себя. Хадиджа успокоила его. Она сказала, что Аллах никогда не посрамит того, кто поддерживает родственные связи, помогает людям в беде, принимает гостей и стоит на стороне тех, кто пострадал.

                Хадиджа отвела его к своему двоюродному брату Вараке ибн Науфалю. Он был христианином, состарился и потерял зрение. Выслушав рассказ, он сказал, что это тот же посланник, которого Аллах послал к Мусе. Варака пожелал дожить до того дня, когда соплеменники изгонят Посланника, чтобы поддержать его. Посланник спросил, действительно ли его изгонят. Варака ответил, что всякий, кто приносил подобную весть, встречал вражду. Вскоре Варака умер, а откровение на время прекратилось.
            """.trimIndent()),
    )
}
