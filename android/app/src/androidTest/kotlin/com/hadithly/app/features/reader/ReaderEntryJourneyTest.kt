package com.hadithly.app.features.reader

import android.content.ContextWrapper
import android.media.AudioFocusRequest
import android.media.AudioManager
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.material3.Button
import androidx.compose.material3.Text
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDisplayed
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTouchInput
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.test.core.app.ApplicationProvider
import com.hadithly.app.HadithlyApplication
import com.hadithly.app.core.data.AuthenticityClaim
import com.hadithly.app.core.data.CollectionOutlineResult
import com.hadithly.app.core.data.GuestDataStore
import com.hadithly.app.core.data.HadithRef
import com.hadithly.app.core.data.OutlineVolume
import com.hadithly.app.core.data.ProgressEntry
import com.hadithly.app.core.data.ReaderHadith
import com.hadithly.app.core.data.ReaderPageResult
import com.hadithly.app.core.data.ReaderTargetSource
import com.hadithly.app.core.data.ReadingPosition
import com.hadithly.app.core.data.UserLibraryModel
import com.hadithly.app.core.links.CanonicalHadithLink
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.theme.LocalizedPreview
import java.io.File
import java.util.UUID
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.flow
import org.junit.Rule
import org.junit.Test

class ReaderEntryJourneyTest {
    @get:Rule val compose = createComposeRule()

    @Test
    fun freshContinueSavedAndLinkLandAndReturnToTheirSource() = journey(false)

    @Test
    fun readAloud() = journey(true)

    @Test
    fun readArabic() = journey(true, arabic = true)

    @Test
    fun missingVoiceNeverEnablesPlay() {
        val track = SpeechTrack("p", "kk", "fixture", "Test", "Сынақ")
        compose.setContent {
            LocalizedPreview(ReaderTheme.DARK, "en") {
                ReaderSpeechSheet("Test 1", listOf(track)) {}
            }
        }
        compose.waitUntil(15000) {
            compose.onNodeWithText("No offline voice", substring = true).isDisplayed()
        }
        compose.onNodeWithContentDescription("Play").assertIsNotEnabled()
    }

    private fun journey(speech: Boolean, arabic: Boolean = false) {
        val app = ApplicationProvider.getApplicationContext<HadithlyApplication>()
        val directory = File(app.cacheDir, "reader-entry-${UUID.randomUUID()}").apply { mkdirs() }
        val context = object : ContextWrapper(app) {
            override fun getFilesDir() = directory
        }
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
        val library = UserLibraryModel(GuestDataStore(context), scope)
        val target = mutableStateOf<ReaderOpenTarget?>(null)
        val ref = HadithRef("entry-57", "bukhari", "Bukhari", "1", "57", "", "", "Bukhari – 57")
        val position = ReadingPosition.legacy("bukhari", "57", "1", 1.0)
        val progress =
            ProgressEntry("bukhari", ref, position = requireNotNull(position), updatedAt = 1.0)
        val link = requireNotNull(
            CanonicalHadithLink.parse("https", "hadithly.app", "/hadith/bukhari/19955")
        )
        val entries: List<Pair<String, (ReaderEntryOrigin?) -> ReaderOpenTarget?>> = listOf(
            "Fresh collection" to
                { ReaderOpenTarget.collection("bukhari", "Bukhari", emptyList(), it) },
            "Resume collection" to
                { ReaderOpenTarget.collection("bukhari", "Bukhari", listOf(progress), it) },
            "Continue" to { ReaderOpenTarget.resume(progress, it) },
            "Saved" to { ReaderOpenTarget.saved(ref, it) },
            "Link" to { ReaderOpenTarget.link(link) }
        )

        try {
            compose.setContent {
                LocalizedPreview(ReaderTheme.DARK, "en") {
                    Box {
                        Column(Modifier.readerEntryBackdrop(target.value != null)) {
                            for ((title, route) in entries) {
                                val origin = rememberReaderCardOrigin()
                                Button(onClick = {
                                    target.value = route(origin.capture())
                                }, modifier = origin.modifier) {
                                    Text(title)
                                }
                            }
                        }
                        target.value?.let { open ->
                            ReaderEntry(open, content = {
                                viewModel<ReaderViewModel>(key = "reader-${open.instanceKey}") {
                                    ReaderViewModel(
                                        app = app,
                                        collectionSlug = open.slug,
                                        openVolumeId = open.volumeId,
                                        openHadithNumber = open.hadithNumber,
                                        openPosition = open.position,
                                        targetSource = open.source,
                                        library = library,
                                        hasDefaultNetwork = { true },
                                        outlineLoader = {
                                            if (open.source == ReaderTargetSource.CANONICAL_LINK) {
                                                CollectionOutlineResult(
                                                    listOf(
                                                        OutlineVolume(
                                                            "1",
                                                            "Volume 1",
                                                            hadithCount = 1.0
                                                        ),
                                                        OutlineVolume(
                                                            "3",
                                                            "Volume 3",
                                                            hadithCount = 1.0
                                                        )
                                                    ),
                                                    canonicalVolumeId = "3"
                                                )
                                            } else {
                                                CollectionOutlineResult(
                                                    listOf(
                                                        OutlineVolume(
                                                            "1",
                                                            "Volume 1",
                                                            hadithCount = 100.0
                                                        )
                                                    )
                                                )
                                            }
                                        },
                                        pageLoader = { volume, _, number ->
                                            if (open.source == ReaderTargetSource.CANONICAL_LINK) {
                                                val exact = volume == "3" && number == "19955"
                                                val label = if (exact) {
                                                    "19955"
                                                } else {
                                                    "15"
                                                }
                                                page(label, volume)
                                            } else {
                                                val first = page(number ?: "1")
                                                if (speech && (number == null || number == "1")) {
                                                    first.copy(
                                                        items = first.items + page("2").items,
                                                        pageSize = 2.0
                                                    )
                                                } else {
                                                    first
                                                }
                                            }
                                        },
                                        translationReads = ReaderTranslationReads(
                                            defaults = { _, _ -> emptyList() },
                                            publications = { flow { awaitCancellation() } }
                                        )
                                    )
                                }
                                ReaderScreen(
                                    open.slug,
                                    open.name,
                                    open.volumeId,
                                    open.hadithNumber,
                                    open.position,
                                    open.source,
                                    open.instanceKey,
                                    { target.value = null }
                                )
                            })
                        }
                    }
                }
            }
            for ((index, entry) in entries.withIndex()) {
                val source = compose.onNodeWithText(entry.first)
                source.performClick()
                val number = when (index) {
                    0 -> "1"
                    entries.lastIndex -> "19955"
                    else -> "57"
                }
                val label = compose.onNode(
                    hasTestTag("reader.hadithLabel") and
                        hasContentDescription("Bukhari – $number", substring = true)
                )
                compose.waitUntil(6_000) { label.isDisplayed() }
                if (speech) {
                    val play = compose.onNode(hasTestTag("reader.speech"))
                    play.assertDoesNotExist()
                    compose.onNodeWithContentDescription("Play").assertDoesNotExist()
                    val second = compose.onAllNodes(hasTestTag("reader.hadithBlock"))[1]
                    val actions = second.fetchSemanticsNode().config[SemanticsActions.CustomActions]
                    check(actions.any { it.label == "Play" })
                    second.performTouchInput { longClick() }
                    compose.waitUntil(5000) { play.isDisplayed() }
                    play.performClick()
                    compose.waitUntil(30000) {
                        compose.onNodeWithText("No offline", substring = true).isDisplayed() ||
                            compose.onNodeWithText("Choose a voice").isDisplayed()
                    }
                    val language = compose.onNodeWithText("ar · ", substring = true)
                    if (!arabic && language.isDisplayed()) {
                        language.performClick()
                        compose.onNodeWithText("en · ", substring = true).performClick()
                    }
                    compose.onNodeWithText("Choose a voice").performClick()
                    val prefix = if (arabic) "ar-xa-x-" else "en-us-x-"
                    val voice = hasText(prefix, substring = true, ignoreCase = true)
                    compose.onAllNodes(voice).onFirst().performClick()
                    Thread.sleep(2000)
                    compose.onNodeWithContentDescription("Play").performClick()
                    compose.waitUntil(10000) {
                        compose.onNodeWithContentDescription("Pause").isDisplayed()
                    }
                    Thread.sleep(1200)
                    compose.onNodeWithContentDescription("Pause").performClick()
                    Thread.sleep(1000)
                    val expand = compose.onNode(hasTestTag("reader.speech.expand"))
                    expand.assertTextContains("Bukhari – 2")
                    expand.performClick()
                    compose.onNodeWithContentDescription("Resume").performClick()
                    Thread.sleep(1300)
                    compose.onNodeWithContentDescription("Stop").performClick()
                    compose.onNodeWithContentDescription("Play").performClick()
                    compose.waitUntil(10000) {
                        compose.onNodeWithContentDescription("Pause").isDisplayed()
                    }
                    val audio = app.getSystemService(AudioManager::class.java)
                    val interrupt = AudioFocusRequest.Builder(
                        AudioManager.AUDIOFOCUS_GAIN_TRANSIENT
                    ).build()
                    check(
                        audio.requestAudioFocus(interrupt) ==
                            AudioManager.AUDIOFOCUS_REQUEST_GRANTED
                    )
                    try {
                        compose.waitUntil(5000) {
                            compose.onNodeWithContentDescription("Play").isDisplayed()
                        }
                    } finally {
                        audio.abandonAudioFocusRequest(interrupt)
                    }
                    compose.onNodeWithContentDescription("Done").performClick()
                    compose.onNodeWithContentDescription("Back").performClick()
                    compose.waitUntil(6000) { source.isDisplayed() }
                    compose.onNodeWithText("Resume collection").performClick()
                    compose.waitUntil(6000) {
                        compose.onNodeWithContentDescription(
                            "Bukhari – 57",
                            substring = true
                        ).isDisplayed()
                    }
                    play.assertDoesNotExist()
                    compose.onNodeWithContentDescription("Pause").assertDoesNotExist()
                    return
                }
                compose.onNodeWithContentDescription("Back").performClick()
                compose.waitUntil(6_000) { source.isDisplayed() }
            }
        } finally {
            scope.cancel()
            directory.deleteRecursively()
        }
    }

    private fun page(number: String, volume: String = "1") = ReaderPageResult(
        items = listOf(
            ReaderHadith(
                _id = "entry-$number",
                provider = "sunnah_now",
                canonicalId = "sunnah_now:bukhari:$number",
                providerHadithId = number,
                collectionSlug = "bukhari",
                volumeId = volume,
                arabicText = "نص تجريبي $number. هذا النص لاختبار القراءة بصوت عالٍ. " +
                    "هذا مثال لاختبار التوقف والاستئناف.",
                englishText = "Example $number. Deeds are judged by intentions. " +
                    "Each person will have what they intended.",
                referenceDisplay = "Bukhari – $number",
                collectionName = "Bukhari",
                authenticity = AuthenticityClaim(
                    "unknown",
                    claimScope = "hadith",
                    sourceLabel = "Fixture",
                    sourceName = "Fixture",
                    sourceUrl = "",
                    verificationMethod = "fixture"
                )
            )
        ),
        page = if (number == "1") 1.0 else 3.0,
        pageSize = 1.0,
        totalPages = 3.0,
        hasMore = false,
        contentVersion = "cv1:entry",
        paginationVersion = 1.0,
        pageKey = "pg1:entry-$number"
    )
}
