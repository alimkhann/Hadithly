package com.hadithly.app.features.reader

import android.content.ContextWrapper
import android.media.AudioFocusRequest
import android.media.AudioManager
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Button
import androidx.compose.material3.Text
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertContentDescriptionEquals
import androidx.compose.ui.test.assertHeightIsAtLeast
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasClickAction
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.isDisplayed
import androidx.compose.ui.test.isEnabled
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.longClick
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.lifecycle.viewmodel.compose.viewModel
import androidx.test.core.app.ApplicationProvider
import androidx.test.platform.app.InstrumentationRegistry
import com.hadithly.app.HadithlyApplication
import com.hadithly.app.core.data.AuthenticityClaim
import com.hadithly.app.core.data.CollectionOutlineResult
import com.hadithly.app.core.data.FirstReadingResult
import com.hadithly.app.core.data.GuestDataStore
import com.hadithly.app.core.data.HadithRef
import com.hadithly.app.core.data.OutlineChapter
import com.hadithly.app.core.data.OutlineVolume
import com.hadithly.app.core.data.ProgressEntry
import com.hadithly.app.core.data.ReaderHadith
import com.hadithly.app.core.data.ReaderPageResult
import com.hadithly.app.core.data.ReaderTargetSource
import com.hadithly.app.core.data.ReadingPosition
import com.hadithly.app.core.data.UserLibraryModel
import com.hadithly.app.core.links.CanonicalHadithLink
import com.hadithly.app.core.offline.OfflineStore
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.theme.LocalizedPreview
import com.hadithly.app.core.theme.Spacing
import com.hadithly.app.features.onboarding.FirstReadingContent
import com.hadithly.app.features.onboarding.FirstReadingPhase
import java.io.File
import java.util.UUID
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicInteger
import kotlin.math.roundToInt
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.flow
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class ReaderEntryJourneyTest {
    @get:Rule val compose = createComposeRule()

    @Test
    fun firstReadingRejectsSameNumberFromWrongProviderAndRetriesExactPassage() {
        val app = ApplicationProvider.getApplicationContext<HadithlyApplication>()
        val directory = File(app.cacheDir, "first-entry-${UUID.randomUUID()}").apply { mkdirs() }
        val context = object : ContextWrapper(app) {
            override fun getFilesDir() = directory
        }
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
        val library = UserLibraryModel(GuestDataStore(context), scope)
        val store = OfflineStore(File(directory, "offline"), ioScope = scope)
        val target = mutableStateOf<ReaderOpenTarget?>(null)
        val allowExact = AtomicBoolean(false)
        val pageLoads = AtomicInteger()
        val fixture = InstrumentationRegistry.getInstrumentation().context.assets
            .open("first-reading/starter-ru.json").bufferedReader().use {
                Json.decodeFromString<FirstReadingResult>(it.readText())
            } as FirstReadingResult.Ready
        val exact = page("1").copy(totalPages = 1.0)
        val wrong = exact.copy(
            items = exact.items.map {
                it.copy(provider = "sunnah_com", canonicalId = "sunnah_com:bukhari:1")
            }
        )
        try {
            compose.setContent {
                LocalizedPreview(ReaderTheme.DARK, "en") {
                    Box {
                        if (target.value == null) {
                            FirstReadingContent(FirstReadingPhase.Result(fixture), {}, {}, {
                                target.value = ReaderOpenTarget.firstReading(it, null)
                            })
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
                                        exactPassage = open.exactPassage,
                                        library = library,
                                        offlineStore = store,
                                        hasDefaultNetwork = { true },
                                        outlineLoader = {
                                            CollectionOutlineResult(
                                                listOf(
                                                    OutlineVolume(
                                                        "1",
                                                        "Volume 1",
                                                        hadithCount = 1.0
                                                    )
                                                ),
                                                canonicalVolumeId = "1"
                                            )
                                        },
                                        pageLoader = { _, _, _ ->
                                            pageLoads.incrementAndGet()
                                            if (allowExact.get()) exact else wrong
                                        },
                                        translationReads = ReaderTranslationReads(
                                            defaults = { _, _ -> emptyList() },
                                            publications = { emptyFlow() }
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
                                    { target.value = null },
                                    exactPassage = open.exactPassage
                                )
                            })
                        }
                    }
                }
            }
            compose.onNodeWithTag("onboarding.readingCredits").performScrollTo().performClick()
            compose.onNodeWithTag("onboarding.openReading").performScrollTo().performClick()
            val retry = compose.onNodeWithTag("reader.opening.retry")
            compose.waitUntil(6_000) { retry.isDisplayed() }
            compose.onNodeWithTag("reader.hadithLabel").assertDoesNotExist()
            assertEquals(1, pageLoads.get())
            allowExact.set(true)
            retry.performClick()
            val exactPassage = compose.onNodeWithTag(
                "reader.exactPassage.sunnah_now:bukhari:1",
                useUnmergedTree = true
            )
            compose.waitUntil(6_000) { exactPassage.isDisplayed() }
            assertEquals(2, pageLoads.get())
            compose.onNodeWithTag(
                "reader.exactPassage.sunnah_com:bukhari:1",
                useUnmergedTree = true
            ).assertDoesNotExist()
            retry.assertDoesNotExist()
        } finally {
            scope.cancel()
            directory.deleteRecursively()
        }
    }

    @Test
    fun numericSectionHeadingAndContentsKeepTheSourceTitleAndFullOpening() {
        val app = ApplicationProvider.getApplicationContext<HadithlyApplication>()
        val directory = File(app.cacheDir, "section-heading-${UUID.randomUUID()}").apply {
            mkdirs()
        }
        val context = object : ContextWrapper(app) {
            override fun getFilesDir() = directory
        }
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
        val library = UserLibraryModel(GuestDataStore(context), scope)
        val store = OfflineStore(File(directory, "offline"), ioScope = scope)
        val sourceTitle = "كتاب التجربة"
        val outline = CollectionOutlineResult(
            listOf(
                OutlineVolume(
                    "volume-1",
                    "1",
                    hadithCount = 1.0,
                    sourceSectionNumber = 1,
                    chapters = listOf(
                        OutlineChapter(title = "Opening chapter", firstProviderHadithId = "1")
                    )
                ),
                OutlineVolume(
                    "volume-4",
                    sourceTitle,
                    hadithCount = 1.0,
                    sourceSectionNumber = 4,
                    chapters = listOf(
                        OutlineChapter(
                            title = "Separate chapter",
                            arabicTitle = "فصل آخر",
                            firstProviderHadithId = "4"
                        )
                    )
                )
            )
        )
        try {
            compose.setContent {
                LocalizedPreview(ReaderTheme.DARK, "en") {
                    viewModel<ReaderViewModel>(key = "reader-26") {
                        ReaderViewModel(
                            app = app,
                            collectionSlug = "bukhari",
                            openVolumeId = "volume-4",
                            openHadithNumber = null,
                            openPosition = null,
                            targetSource = ReaderTargetSource.COLLECTION,
                            library = library,
                            offlineStore = store,
                            hasDefaultNetwork = { true },
                            outlineLoader = { outline },
                            pageLoader = { volume, _, _ ->
                                page(
                                    volume.substringAfter('-'),
                                    volume
                                ).copy(page = 1.0, totalPages = 1.0)
                            },
                            translationReads = ReaderTranslationReads(
                                defaults = { _, _ -> emptyList() },
                                publications = { emptyFlow() }
                            )
                        )
                    }
                    ReaderScreen(
                        collectionSlug = "bukhari",
                        collectionName = "Sahih al-Bukhari",
                        openVolumeId = "volume-4",
                        openHadithNumber = null,
                        openPosition = null,
                        targetSource = ReaderTargetSource.COLLECTION,
                        instanceKey = 26L,
                        onClose = {}
                    )
                }
            }
            val openingTitle = hasTestTag("reader.volumeStartTitle")
            compose.waitUntil(6_000) {
                compose.onNode(openingTitle and hasText(sourceTitle)).isDisplayed()
            }
            compose.onNodeWithTag("reader.volumeEyebrow").assertTextContains("Section 4")
            compose.onNodeWithTag("reader.unfocusedVolumeBar")
                .assertContentDescriptionEquals("Section 4")
                .assertTextContains("Section")
                .performClick()
            compose.onNodeWithText("SECTION").assertExists()
            compose.onNodeWithTag("reader.jump.volume").assertContentDescriptionEquals("Section")
                .assert(SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, "4"))
            compose.onNodeWithTag("reader.jump.close").performClick()
            compose.onNodeWithContentDescription("Open reader menu").performClick()
            compose.onNodeWithTag("reader.menu.contents").performClick()
            compose.onNodeWithText("Section 4: $sourceTitle").assertExists()
            val chapter = hasAnyAncestor(hasTestTag("reader.contents.chapter.volume-4.4"))
            compose.onNode(
                chapter and hasText("Separate chapter"),
                useUnmergedTree = true
            ).assertExists()
            compose.onNode(chapter and hasText("فصل آخر"), useUnmergedTree = true).assertExists()
            compose.onNodeWithTag("reader.contents.volume.volume-1").performClick()
            compose.onNodeWithTag("reader.contents.volumeStart.volume-1")
                .assertTextContains("Start of section").performClick()
            val firstPassage =
                hasTestTag("reader.hadithLabel") and
                    hasContentDescription("Bukhari – 1", substring = true)
            compose.waitUntil(6_000) {
                compose.onNode(openingTitle and hasText("Sahih al-Bukhari")).isDisplayed() &&
                    compose.onNode(firstPassage).isDisplayed()
            }
            compose.onNodeWithTag("reader.volumeEyebrow").assertTextContains("Section 1")
        } finally {
            scope.cancel()
            directory.deleteRecursively()
        }
    }

    @Test
    fun freshContinueSavedAndLinkLandAndReturnToTheirSource() = journey(false)

    @Test
    fun readAloud() = journey(true)

    @Test
    fun readArabic() = journey(true, arabic = true)

    @Test
    fun speechFinishesArabicThenEnglishAndClosesNaturally() =
        journey(speech = true, naturalCompletion = true)

    @Test
    fun compactSpeechReflowsWithoutLosingActionsAtNarrowWidth() {
        val width = mutableStateOf(152.dp)
        val calls = mutableListOf<String>()
        val tracks = listOf(
            SpeechTrack("row", "ar", "ar-edition", "Publisher", "النص"),
            SpeechTrack("row", "en", "en-edition", "Publisher", "Translation")
        )
        compose.setContent {
            LocalizedPreview(ReaderTheme.DARK, "en") {
                val density = LocalDensity.current.density
                CompositionLocalProvider(
                    LocalDensity provides Density(density, 2f),
                    LocalLayoutDirection provides LayoutDirection.Rtl
                ) {
                    Box(Modifier.width(width.value)) {
                        ReaderSpeechCompactDock(
                            "Bukhari – 2", tracks, 0, 0.25f, ReaderSpeaker.State.Playing,
                            expand = { calls += "expand" },
                            translate = { calls += "skip" },
                            toggle = { calls += "pause" },
                            close = { calls += "close" }
                        )
                    }
                }
            }
        }

        val expand = compose.onNodeWithTag("reader.speech.expand")
        val skip = compose.onNodeWithTag("reader.speech.translation")
        val pause = compose.onNodeWithContentDescription("Pause")
        val close = compose.onNodeWithContentDescription("Close player")
        val controls = listOf(expand, skip, pause, close)
        val actions = compose.onAllNodes(
            hasAnyAncestor(hasTestTag("reader.speech.compact")) and hasClickAction()
        )
        val minimum = with(compose.density) { 48.dp.roundToPx() }
        val narrow = controls.map { it.fetchSemanticsNode().boundsInRoot }
        narrow.forEachIndexed { index, bounds ->
            assertTrue(
                "Control $index must measure at least $minimum px. Actual bounds: $bounds",
                bounds.width >= minimum && bounds.height >= minimum
            )
        }
        assertTrue(narrow[0].left >= narrow[1].right)
        assertTrue(narrow.take(2).maxOf { it.bottom } <= narrow.drop(2).minOf { it.top })
        assertEquals(4, actions.fetchSemanticsNodes().size)
        controls.forEach { it.performTouchInput { click() } }
        compose.runOnIdle { assertEquals(listOf("expand", "skip", "pause", "close"), calls) }

        compose.runOnIdle { width.value = 240.dp }
        val wide = controls.map { it.fetchSemanticsNode().boundsInRoot }
        assertTrue(wide.maxOf { it.top } < wide.minOf { it.bottom })
        assertEquals(4, actions.fetchSemanticsNodes().size)
    }

    @Test
    fun speechHighlightPaintsBothGuttersWithoutMovingThePassage() {
        val highlighted = mutableStateOf(false)
        compose.setContent {
            Box(
                modifier = Modifier.size(96.dp).background(Color.Black).testTag("speechFixture"),
                contentAlignment = Alignment.Center
            ) {
                val highlight = if (highlighted.value) {
                    Modifier.readerSpeechHighlight(Color.Magenta)
                } else {
                    Modifier
                }
                Box(Modifier.size(48.dp).then(highlight).testTag("speechPassage"))
            }
        }

        val fixture = compose.onNodeWithTag("speechFixture")
        val passage = compose.onNodeWithTag("speechPassage")
        val frame = fixture.fetchSemanticsNode().boundsInRoot
        val original = passage.fetchSemanticsNode().boundsInRoot
        val inset = with(compose.density) { Spacing.sm.roundToPx() }
        val left = (original.left - frame.left).roundToInt() - inset
        val top = (original.top - frame.top).roundToInt() - inset
        val centerX = (original.center.x - frame.left).roundToInt()
        val centerY = (original.center.y - frame.top).roundToInt()

        fun assertGutterColor(color: Color) {
            val bitmap = fixture.captureToImage().asAndroidBitmap()
            assertEquals(color.toArgb(), bitmap.getPixel(left, centerY))
            assertEquals(color.toArgb(), bitmap.getPixel(centerX, top))
        }

        assertGutterColor(Color.Black)
        compose.runOnIdle { highlighted.value = true }
        assertEquals(original, passage.fetchSemanticsNode().boundsInRoot)
        assertGutterColor(Color.Magenta)
        compose.runOnIdle { highlighted.value = false }
        assertEquals(original, passage.fetchSemanticsNode().boundsInRoot)
        assertGutterColor(Color.Black)
    }

    private fun journey(
        speech: Boolean,
        arabic: Boolean = false,
        naturalCompletion: Boolean = false
    ) {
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
                    compose.waitUntil(15000) {
                        second.fetchSemanticsNode().config[SemanticsActions.CustomActions]
                            .any { it.label == "Play" }
                    }
                    second.performTouchInput { longClick() }
                    compose.waitUntil(5000) { play.isDisplayed() }
                    play.performClick()
                    val start = compose.onNodeWithContentDescription("Play")
                    val pause = compose.onNodeWithContentDescription("Pause")
                    val expand = compose.onNode(hasTestTag("reader.speech.expand"))
                    val skip = compose.onNode(hasTestTag("reader.speech.translation"))
                    compose.waitUntil(30000) {
                        compose.onNodeWithText("ar-xa-x-", substring = true).isDisplayed() &&
                            compose.onNodeWithText("en-us-x-", substring = true).isDisplayed()
                    }
                    if (naturalCompletion) {
                        val playing = compose.onNode(hasContentDescription("Pause") and isEnabled())
                        val english = compose.onNodeWithTag("reader.speech.segment.1")
                        val player = compose.onAllNodes(hasContentDescription("Close player"))
                        compose.onNodeWithText("ar · ", substring = true).performClick()
                        compose.onNodeWithText("ar-xa-x-arc-local").performClick()
                        compose.onNodeWithText("en · ", substring = true).performClick()
                        compose.onNodeWithText("en-us-x-iob-local").performClick()
                        start.performClick()
                        compose.waitUntil(20_000) { playing.isDisplayed() && skip.isDisplayed() }
                        val dockActions = compose.onAllNodes(
                            hasAnyAncestor(hasTestTag("reader.speech.compact")) and hasClickAction()
                        )
                        expand.assertHeightIsAtLeast(48.dp).assert(
                            SemanticsMatcher("labeled expand action") { node ->
                                node.config[SemanticsActions.OnClick].label ==
                                    "Show reader controls"
                            }
                        )
                        expand.assertTextContains("Bukhari – 2")
                        assertEquals(4, dockActions.fetchSemanticsNodes().size)
                        compose.waitUntil(45_000) { playing.isDisplayed() && english.isDisplayed() }
                        skip.assertDoesNotExist()
                        expand.assertTextContains("Bukhari – 2")
                        assertEquals(3, dockActions.fetchSemanticsNodes().size)
                        compose.waitUntil(45_000) { player.fetchSemanticsNodes().isEmpty() }
                        expand.assertDoesNotExist()
                        playing.assertDoesNotExist()
                        second.assertExists()
                        return
                    }
                    start.performClick()
                    compose.waitUntil(10000) { expand.isDisplayed() }
                    compose.onNodeWithContentDescription("Back").assertExists()
                    compose.onNodeWithContentDescription("Open reader menu").assertExists()
                    compose.onNodeWithContentDescription("Stop").assertDoesNotExist()
                    Thread.sleep(1500)
                    pause.performClick()
                    expand.assertTextContains("Bukhari – 2")
                    expand.performClick()
                    compose.onNodeWithContentDescription("Previous hadith").performClick()
                    compose.onNodeWithContentDescription("Next hadith").performClick()
                    start.performClick()
                    compose.waitUntil(10000) { expand.isDisplayed() }
                    if (!arabic) skip.performClick()
                    compose.waitUntil(20000) { !skip.isDisplayed() && pause.isDisplayed() }
                    Thread.sleep(1400)
                    compose.onNodeWithContentDescription("Close player").performClick()
                    expand.assertDoesNotExist()
                    second.performTouchInput { longClick() }
                    compose.waitUntil(5000) { play.isDisplayed() }
                    play.performClick()
                    compose.waitUntil(15000) {
                        compose.onNodeWithText("ar-xa-x-", substring = true).isDisplayed()
                    }
                    start.performClick()
                    compose.waitUntil(10000) { expand.isDisplayed() }
                    Thread.sleep(800)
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
                            !expand.isDisplayed()
                        }
                    } finally {
                        audio.abandonAudioFocusRequest(interrupt)
                    }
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
