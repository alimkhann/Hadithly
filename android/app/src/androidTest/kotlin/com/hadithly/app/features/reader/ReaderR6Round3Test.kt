package com.hadithly.app.features.reader

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.material3.Text
import androidx.compose.runtime.getValue
import androidx.compose.runtime.setValue
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.style.ResolvedTextDirection
import androidx.compose.ui.test.assertContentDescriptionEquals
import androidx.compose.ui.test.assertTextEquals
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotDisplayed
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToKey
import androidx.compose.ui.test.performTextInput
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipe
import androidx.compose.ui.unit.dp
import com.hadithly.app.core.data.AuthenticityClaim
import com.hadithly.app.core.data.EnglishSearchResult
import com.hadithly.app.core.data.HadithRef
import com.hadithly.app.core.data.OutlineChapter
import com.hadithly.app.core.data.OutlineVolume
import com.hadithly.app.core.data.ReaderHadith
import com.hadithly.app.core.data.SavedEntry
import com.hadithly.app.core.preferences.PageDirection
import com.hadithly.app.core.preferences.ReaderPagingPolicy
import com.hadithly.app.core.preferences.ReaderPreferences
import com.hadithly.app.core.theme.HadithlyTheme
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

/**
 * R6 round 3 on the hadithly emulator: axis-locked drag paging, menu
 * order/cards, search flow, the green note marker, and the sheet tags.
 */
class ReaderR6Round3Test {
    @get:Rule
    val compose = createComposeRule()

    private fun authenticity() = AuthenticityClaim(
        kind = "collection_scope",
        normalizedGrade = "sahih",
        claimScope = "collection",
        sourceLabel = "Documented Sahih collection",
        sourceName = "Sunnah.now",
        sourceUrl = "https://sunnah.now",
        verificationMethod = "manual_collection_mapping",
    )

    private fun hadith(id: String = "57") = ReaderHadith(
        _id = "h-$id",
        provider = "sunnah_now",
        canonicalId = "sunnah_now:bukhari:$id",
        providerHadithId = id,
        collectionSlug = "bukhari",
        arabicText = "حَدَّثَنَا",
        englishText = "He said:",
        narrator = "Narrated Abu Huraira:",
        referenceDisplay = "Sahih al-Bukhari · Hadith $id",
        collectionName = "Sahih al-Bukhari",
        chapterName = "Belief",
        authenticity = authenticity(),
    )

    private class FakeDeps(
        override val isBookmarked: Boolean = false,
        override val isFavorite: Boolean = false,
        override val hasNote: Boolean = false,
    ) : HadithBlockDeps {
        override fun onToggleBookmark() = Unit
        override fun onToggleFavorite() = Unit
    }

    @Composable
    private fun block(
        hadith: ReaderHadith = hadith(),
        deps: HadithBlockDeps = FakeDeps(),
    ) {
        HadithlyTheme {
            HadithBlock(
                hadith = hadith,
                translationState = null,
                language = "en",
                arabicFontSize = 26f,
                preferences = ReaderPreferences(),
                deps = deps,
                onTap = {},
                onRetry = {},
                onShowSource = {},
                onEditNote = {},
                onSuggest = {},
                onReport = {},
                onShowPaywall = {},
            )
        }
    }

    // Axis-locked drag paging

    @Composable
    private fun pager(
        direction: PageDirection = PageDirection.LTR,
        onUserDragStart: (() -> Unit)? = null,
    ) {
        val pagerState = rememberPagerState(initialPage = 1, pageCount = { 3 })
        DirectionAwareHorizontalPager(
            state = pagerState,
            policy = ReaderPagingPolicy(direction),
            onUserDragStart = onUserDragStart,
            modifier = Modifier.fillMaxSize().testTag("pager"),
        ) { page ->
            Box(modifier = Modifier.fillMaxSize()) {
                Text(
                    if (page == 0 || page == 2) "Volume header" else "Volume corner",
                    modifier = Modifier
                        .align(Alignment.TopStart)
                        .testTag(if (page == 0 || page == 2) "reader.volumeHeader" else "reader.volumeCorner"),
                )
                LazyColumn(
                    modifier = Modifier.fillMaxSize().testTag("long-page-$page"),
                ) {
                    items((0..40).toList()) { line ->
                        Text(
                            text = "Page $page line $line",
                            modifier = Modifier.height(64.dp).testTag("line-$page-$line"),
                        )
                    }
                }
                Text(
                    "Page $page",
                    modifier = Modifier.align(Alignment.TopEnd).testTag("page-$page"),
                )
            }
        }
    }

    @Test
    fun mostlyVerticalDragNeverPagesOrCollapsesSideways() {
        var drags = 0
        compose.setContent { pager(onUserDragStart = { drags += 1 }) }

        compose.onNodeWithTag("page-1").assertIsDisplayed()
        // Mostly vertical with a small horizontal component: the page must
        // not turn and the pager must not claim the drag.
        compose.onNodeWithTag("long-page-1").performTouchInput {
            swipe(
                start = center,
                end = center.copy(x = center.x + 24, y = top + 80),
                durationMillis = 300,
            )
        }
        compose.waitForIdle()
        compose.onNodeWithTag("page-1").assertIsDisplayed()
        compose.runOnIdle { assertEquals(0, drags) }
    }

    @Test
    fun mostlyHorizontalDragPagesAndReportsUserDrag() {
        var drags = 0
        compose.setContent { pager(onUserDragStart = { drags += 1 }) }

        compose.onNodeWithTag("page-1").assertIsDisplayed()
        compose.onNodeWithTag("pager").performTouchInput {
            swipe(start = centerRight, end = centerLeft, durationMillis = 250)
        }
        compose.waitForIdle()
        compose.onNodeWithTag("page-2").assertIsDisplayed()
        compose.runOnIdle { assertTrue(drags > 0) }
    }

    @Test
    fun verticalScrollNeverReportsPagerDrag() {
        var drags = 0
        compose.setContent { pager(onUserDragStart = { drags += 1 }) }

        compose.onNodeWithTag("long-page-1").performTouchInput {
            swipe(start = center, end = center.copy(y = top + 80), durationMillis = 300)
        }
        compose.waitForIdle()
        compose.onNodeWithTag("page-1").assertIsDisplayed()
        compose.runOnIdle { assertEquals(0, drags) }
    }

    @Test
    fun neighborPagesStayRenderedAroundCurrent() {
        compose.setContent { pager() }

        compose.onNodeWithTag("page-1").assertIsDisplayed()
        // Pre-rendered neighbors exist in the tree for drags with
        // cancel-back; only the current page is displayed.
        compose.onNodeWithTag("page-0").assertExists()
        compose.onNodeWithTag("page-2").assertExists()
        compose.onNodeWithTag("page-0").assertIsNotDisplayed()
        compose.onNodeWithTag("page-2").assertIsNotDisplayed()
    }

    @Test
    fun canceledSwipeSettlesBackWithContentIntact() {
        compose.setContent { pager() }

        compose.onNodeWithTag("page-1").assertIsDisplayed()
        // A short drag below the paging threshold: settle-or-cancel must
        // snap back with the outgoing page's content intact (no flicker to
        // an empty page) and neighbors still composed.
        compose.onNodeWithTag("pager").performTouchInput {
            swipe(start = center, end = center.copy(x = center.x - 60), durationMillis = 200)
        }
        compose.waitForIdle()
        compose.onNodeWithTag("page-1").assertIsDisplayed()
        compose.onNodeWithTag("page-0").assertExists()
        compose.onNodeWithTag("page-2").assertExists()
    }

    @Test
    fun p1VerticalLandingMatrixShowsHeaderIdentifiersAfterManualTurns() {
        compose.setContent { pager() }

        // The initial Library-like page is an ordinary page with its corner.
        compose.onNodeWithTag("reader.volumeCorner").assertIsDisplayed()
        // Scroll it before leaving; a later manual revisit must still expose
        // its header identifier rather than retaining the old list position.
        compose.onNodeWithTag("long-page-1").performTouchInput {
            swipe(start = center, end = center.copy(y = top + 160), durationMillis = 300)
        }
        compose.onNodeWithTag("pager").performTouchInput {
            swipe(start = centerRight, end = centerLeft, durationMillis = 250)
        }
        compose.waitForIdle()
        compose.onNodeWithTag("reader.volumeHeader").assertIsDisplayed()
        // Returning to the loaded page preserves its page-top identifier.
        compose.onNodeWithTag("pager").performTouchInput {
            swipe(start = centerLeft, end = centerRight, durationMillis = 250)
        }
        compose.waitForIdle()
        compose.onNodeWithTag("reader.volumeCorner").assertIsDisplayed()
        // The other boundary is also a volume-header landing.
        compose.onNodeWithTag("pager").performTouchInput {
            swipe(start = centerLeft, end = centerRight, durationMillis = 250)
        }
        compose.waitForIdle()
        compose.onNodeWithTag("reader.volumeHeader").assertIsDisplayed()

        // A semantic continuation is deliberately distinct from every
        // manual turn: it names the saved hadith and offset, not a cache.
        val continuation = ReaderVerticalLandingRequest(
            token = 9,
            page = ReaderVerticalLandingPage("2", 1),
            landing = ReaderVerticalLanding.Semantic("57", 0.5),
        )
        assertEquals(ReaderVerticalLanding.Semantic("57", 0.5), continuation.landing)
    }

    @Test
    fun menuBottomRowHasEqualHeights() {
        compose.setContent {
            HadithlyTheme {
                ReaderMenuStack(
                    positionedReference = "Hadith 57",
                    isPositionedBookmarked = false,
                    readingLanguage = "en",
                    onContents = {},
                    onSaved = {},
                    onSettings = {},
                    onBookmark = {},
                    onSearch = {},
                )
            }
        }

        val bookmarkHeight = compose.onNodeWithTag("reader.menu.bookmark").fetchSemanticsNode().size.height
        val searchHeight = compose.onNodeWithTag("reader.menu.search").fetchSemanticsNode().size.height
        assertEquals(bookmarkHeight, searchHeight)
    }

    // Menu order and cards

    @Test
    fun menuFollowsVideoOrderWithNoExcess() {
        var settingsOpened = 0
        compose.setContent {
            HadithlyTheme {
                Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    ReaderMenuStack(
                        positionedReference = "Sahih al-Bukhari · Hadith 57",
                        isPositionedBookmarked = false,
                        readingLanguage = "ru",
                        onContents = {},
                        onSaved = {},
                        onSettings = { settingsOpened++ },
                        onBookmark = {},
                        onSearch = {},
                    )
                }
            }
        }

        compose.onNodeWithTag("reader.menu").assertIsDisplayed()
        compose.onNodeWithTag("reader.menu.contents").assertIsDisplayed()
        compose.onNodeWithTag("reader.menu.saved").assertIsDisplayed()
        compose.onNodeWithTag("reader.menu.settings").assertIsDisplayed()
        compose.onNodeWithText("Русский").assertIsDisplayed()
        compose.onNodeWithTag("reader.menu.translation").assertDoesNotExist()
        compose.onAllNodesWithTag("reader.menu.settings").assertCountEquals(1)
        compose.onNodeWithTag("reader.menu.bookmark").assertIsDisplayed()
        compose.onNodeWithTag("reader.menu.search").assertIsDisplayed()
        // The location card is deleted; the Note bottom-row card is gone
        // (notes stay in the long-press menu).
        compose.onNodeWithText("Current location").assertDoesNotExist()
        compose.onNodeWithText("Reader settings").assertDoesNotExist()
        compose.onNodeWithText("Settings").assertIsDisplayed()
        compose.onNodeWithText("Bookmarks & Notes").assertIsDisplayed()
        compose.onNodeWithText("Sunnah.now English text").assertDoesNotExist()

        // Video order: Contents, Bookmarks & Notes, Settings, then the
        // Bookmark + Search bottom row.
        val titles = listOf("Contents", "Bookmarks & Notes", "Settings")
        val tops = titles.map { title ->
            compose.onNodeWithText(title).fetchSemanticsNode().positionInRoot.y
        } + listOf(
            compose.onNodeWithTag("reader.menu.bookmark").fetchSemanticsNode().positionInRoot.y,
            compose.onNodeWithTag("reader.menu.search").fetchSemanticsNode().positionInRoot.y,
        )
        assertEquals(tops.sorted(), tops)
        val instrumentation = androidx.test.platform.app.InstrumentationRegistry.getInstrumentation()
        val context = instrumentation.targetContext
        val bitmap = compose.onNodeWithTag("reader.menu").captureToImage().asAndroidBitmap()
        val file = java.io.File(context.getExternalFilesDir(null), "c-reader-menu.png")
        file.outputStream().use {
            bitmap.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it)
        }
        instrumentation.uiAutomation.executeShellCommand("cp ${file.absolutePath} /sdcard/Pictures/c-reader-menu.png").close()
        compose.onNodeWithTag("reader.menu.settings").performClick()
        compose.runOnIdle { assertEquals(1, settingsOpened) }
    }

    @Test
    fun menuBookmarkShowsPositionedReference() {
        var bookmarked by androidx.compose.runtime.mutableStateOf(false)
        compose.setContent {
            HadithlyTheme {
                ReaderMenuStack(
                    positionedReference = "Sahih al-Bukhari · Hadith 57",
                    isPositionedBookmarked = bookmarked,
                    readingLanguage = "en",
                    onContents = {},
                    onSaved = {},
                    onSettings = {},
                    onBookmark = {},
                    onSearch = {},
                )
            }
        }

        compose.onNodeWithTag("reader.menu.bookmark").assertIsDisplayed()
        compose.onNodeWithContentDescription("Bookmark Sahih al-Bukhari · Hadith 57").assertIsDisplayed()
        compose.runOnIdle { bookmarked = true }
        compose.onNodeWithContentDescription("Remove bookmark for positioned hadith").assertIsDisplayed()
    }

    // Bookmark placement

    @Test
    fun bookmarkPlacementOffersPageStartAndPositioned() {
        var chosen: ReaderHadith? = null
        var dismissed = false
        compose.setContent {
            HadithlyTheme {
                BookmarkPlacementSheet(
                    targets = bookmarkPlacementTargets(
                        pageHadiths = listOf(hadith("57"), hadith("58")),
                        positioned = hadith("58"),
                    ),
                    isBookmarked = { it.providerHadithId == "58" },
                    onChoose = { chosen = it },
                    onDismiss = { dismissed = true },
                )
            }
        }

        compose.onNodeWithTag("reader.bookmarkSheet").assertIsDisplayed()
        compose.onNodeWithTag("reader.bookmarkSheet.pageStart").assertIsDisplayed()
        compose.onNodeWithTag("reader.bookmarkSheet.positioned").assertIsDisplayed()
        compose.onNodeWithTag("reader.bookmarkSheet.cancel").assertIsDisplayed()
        compose.onNodeWithText("Sahih al-Bukhari · Hadith 57").assertIsDisplayed()
        compose.onNodeWithText("Sahih al-Bukhari · Hadith 58").assertIsDisplayed()
        // The already-bookmarked positioned hadith renders filled amber.
        compose.onNodeWithContentDescription("Bookmarked").assertIsDisplayed()

        compose.onNodeWithTag("reader.bookmarkSheet.pageStart").performClick()
        compose.runOnIdle { assertEquals("57", chosen?.providerHadithId) }
        assertEquals(false, dismissed)
    }

    // Search flow

    private val searchHits = listOf(
        EnglishSearchResult(
            hadithId = "h1",
            canonicalId = "sunnah_now:bukhari:57",
            collectionSlug = "bukhari",
            providerHadithId = "57",
            referenceDisplay = "Sahih al-Bukhari · Hadith 57",
            snippet = "…matching passage…",
        ),
        EnglishSearchResult(
            hadithId = "h2",
            canonicalId = "sunnah_now:bukhari:58",
            collectionSlug = "bukhari",
            providerHadithId = "58",
            referenceDisplay = "Sahih al-Bukhari · Hadith 58",
            snippet = "…another passage…",
        ),
    )

    @Test fun searchScopeAndCountLocalizeWithoutChangingTargets() {
        val copy = org.json.JSONObject(androidx.test.platform.app.InstrumentationRegistry.getInstrumentation().context.assets.open("a4-evidence-copy.json").bufferedReader().use { it.readText() })
        var locale by androidx.compose.runtime.mutableStateOf("en")
        var navigated: EnglishSearchResult? = null
        compose.setContent { androidx.compose.runtime.key(locale) { com.hadithly.app.core.theme.LocalizedPreview(com.hadithly.app.core.preferences.ReaderTheme.LIGHT, locale) {
            ReaderSearchSheet(search = { searchHits }, onNavigate = { navigated = it })
        } } }
        for (tag in listOf("en", "ar", "ru", "kk", "ky", "uz", "tr", "id", "ur", "fr", "es-419", "pt-BR", "sw", "hi", "bn")) {
            compose.runOnIdle { locale = tag; navigated = null }
            compose.onNodeWithTag("reader.search.field").performTextInput("mercy")
            compose.mainClock.advanceTimeBy(1000); compose.waitForIdle()
            val row = compose.onNodeWithTag("reader.search.result.sunnah_now:bukhari:57")
            row.assertIsDisplayed()
            val header = compose.onNodeWithTag("reader.search.section")
            val value = java.util.Locale.forLanguageTag(tag)
            val number = java.text.NumberFormat.getIntegerInstance(value).format(2)
            val expected = String.format(value, copy.getJSONObject("search_count_labels").getString(tag).replace('@', 's'), number)
            val actual = header.fetchSemanticsNode().config[androidx.compose.ui.semantics.SemanticsProperties.Text].single().text
            assertEquals(expected, actual.replace(Regex("[\u200e\u200f\u061c\u202a-\u202e\u2066-\u2069]"), ""))
            compose.onAllNodesWithTag("reader.search.sourceLabel", useUnmergedTree = true).onFirst().assertTextEquals(copy.getJSONObject("locales").getJSONArray(tag).getString(10))
            val bitmap = compose.onRoot().captureToImage().asAndroidBitmap()
            val instrumentation = androidx.test.platform.app.InstrumentationRegistry.getInstrumentation()
            val image = java.io.File(instrumentation.targetContext.getExternalFilesDir(null), "search-copy-$tag.png")
            image.outputStream().use { bitmap.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it) }; bitmap.recycle()
            android.os.ParcelFileDescriptor.AutoCloseInputStream(instrumentation.uiAutomation.executeShellCommand("cp ${image.absolutePath} /sdcard/Pictures/search-copy-$tag.png")).use { it.readBytes() }
            row.performClick(); compose.runOnIdle { assertEquals("57", navigated?.providerHadithId) }
        }
    }

    @Test
    fun searchFlowShowsLabeledResultsAndNavigates() {
        var navigated: EnglishSearchResult? = null
        var queries = 0
        var closed = false
        compose.setContent {
            HadithlyTheme {
                ReaderSearchSheet(
                    search = { text ->
                        queries += 1
                        assertEquals("mercy", text)
                        searchHits
                    },
                    onNavigate = { navigated = it },
                    onDismiss = { closed = true },
                    collectionName = "Sahih al-Bukhari"
                )
            }
        }

        compose.onNodeWithTag("reader.search.sheet").assertIsDisplayed()
        compose.onNodeWithText("Sahih al-Bukhari", substring = false).assertIsDisplayed()
        compose.onNodeWithTag("reader.search.close").assertContentDescriptionEquals("Close")
        compose.onNodeWithTag("reader.search.field").performTextInput("mercy")
        // The sheet debounces 350 ms; advance the test clock past it.
        compose.mainClock.advanceTimeBy(1000)
        compose.waitForIdle()
        compose.runOnIdle { assertEquals(1, queries) }

        compose.onNodeWithTag("reader.search.results").assertIsDisplayed()
        compose.onNodeWithTag("reader.search.result.sunnah_now:bukhari:57").assertIsDisplayed()
        // Every result is labeled as Sunnah.now English text (the card is
        // clickable, so child semantics merge into the card node: assert
        // the merged text, one label per result card).
        compose.onAllNodesWithTag("reader.search.sourceLabel", useUnmergedTree = true).assertCountEquals(2)

        compose.onNodeWithTag("reader.search.result.sunnah_now:bukhari:58").performClick()
        compose.runOnIdle { assertEquals("58", navigated?.providerHadithId) }
        compose.onNodeWithTag("reader.search.close").performClick()
        compose.runOnIdle { assertTrue(closed) }
    }

    @Test
    fun literalSearchHighlightsRepeatInEveryReaderPalette() {
        val snippet = "A+B then a+b, never A B."
        val themes = listOf(
            com.hadithly.app.core.preferences.ReaderTheme.LIGHT,
            com.hadithly.app.core.preferences.ReaderTheme.PAPER,
            com.hadithly.app.core.preferences.ReaderTheme.DARK,
        )
        var theme by androidx.compose.runtime.mutableStateOf(themes.first())
        compose.setContent {
            com.hadithly.app.core.theme.LocalizedPreview(theme, "en") {
                ReaderSearchSheet(search = { listOf(searchHits.first().copy(snippet = snippet)) }, onNavigate = {})
            }
        }
        compose.onNodeWithTag("reader.search.field").performTextInput("a+b")
        compose.mainClock.advanceTimeBy(1_000)
        val row = compose.onNodeWithTag("reader.search.result.sunnah_now:bukhari:57")
        for (selected in themes) {
            compose.runOnIdle { theme = selected }
            row.assertIsDisplayed()
            val styled = row.fetchSemanticsNode().config[SemanticsProperties.Text].single { it.text == snippet }
            assertEquals(listOf("A+B", "a+b"), styled.spanStyles.map { snippet.substring(it.start, it.end) })
            val palette = com.hadithly.app.core.theme.ReaderPalettes.resolved(selected, false)
            for (match in styled.spanStyles) {
                assertEquals(palette.textPrimary, match.item.color)
                assertEquals(palette.interactiveSoft, match.item.background)
                val text = match.item.color.luminance()
                val fill = match.item.background.compositeOver(palette.surface).luminance()
                assertTrue((maxOf(text, fill) + 0.05f) / (minOf(text, fill) + 0.05f) >= 4.5f)
            }
        }
    }

    @Test
    fun searchBlankQueryShowsNoResults() {
        compose.setContent {
            HadithlyTheme {
                ReaderSearchSheet(
                    search = { error("must not query on blank") },
                    onNavigate = {},
                )
            }
        }

        compose.onNodeWithTag("reader.search.results").assertDoesNotExist()
        compose.onNodeWithTag("reader.search.empty").assertDoesNotExist()
    }

    // Note marker

    @Test
    fun noteMarkerShowsInlineByHeader() {
        compose.setContent { block(deps = FakeDeps(hasNote = true)) }

        compose.onNodeWithTag("reader.savedNote", useUnmergedTree = true).assertIsDisplayed()
        compose.onNodeWithTag("reader.savedNote", useUnmergedTree = true)
            .assertContentDescriptionEquals("Has note")
    }

    @Test
    fun noteMarkerHidesWithoutNote() {
        compose.setContent { block() }

        compose.onNodeWithTag("reader.savedNote", useUnmergedTree = true).assertDoesNotExist()
    }

    // Sheet tags

    @Test
    fun sheetActionsStayBalancedAndAccessibleInRtl() {
        var largeText by androidx.compose.runtime.mutableStateOf(false)
        var edited = false
        var dismissed = false
        compose.setContent {
            HadithlyTheme {
                val density = androidx.compose.ui.platform.LocalDensity.current
                androidx.compose.runtime.CompositionLocalProvider(
                    androidx.compose.ui.platform.LocalLayoutDirection provides
                        androidx.compose.ui.unit.LayoutDirection.Rtl,
                    androidx.compose.ui.platform.LocalDensity provides
                        androidx.compose.ui.unit.Density(density.density, if (largeText) 2f else 1f)
                ) {
                    ReaderSheetHeader(
                        "Bookmarks & Notes",
                        onDismiss = { dismissed = true },
                        onEdit = { edited = true }
                    )
                }
            }
        }

        val heading = compose.onNodeWithTag("reader.sheet.title")
        val edit = compose.onNodeWithTag("reader.saved.edit")
        val done = compose.onNodeWithTag("reader.sheet.close")
        val titleBounds = heading.fetchSemanticsNode().boundsInRoot
        assertTrue(edit.fetchSemanticsNode().boundsInRoot.left >= titleBounds.right)
        assertTrue(done.fetchSemanticsNode().boundsInRoot.right <= titleBounds.left)
        assertEquals(
            compose.onRoot().fetchSemanticsNode().boundsInRoot.center.x,
            titleBounds.center.x,
            1f
        )

        compose.runOnIdle { largeText = true }
        heading.assertIsDisplayed()
        edit.assertIsDisplayed().performClick()
        done.assertIsDisplayed().performClick()
        compose.runOnIdle {
            assertTrue(edited)
            assertTrue(dismissed)
        }
    }

    @Test
    fun sourceSheetShowsProvenanceAndCloses() {
        var dismissed = false
        compose.setContent {
            HadithlyTheme {
                HadithSourceSheet(hadith(), onDismiss = { dismissed = true })
            }
        }
        compose.onNodeWithTag("reader.sourceSheet").assertIsDisplayed()
        compose.onNodeWithTag("reader.sheet.title").assertTextEquals("Bukhari – 57")
        compose.onNodeWithText("Sunnah.now", substring = false).assertIsDisplayed()
        compose.onNodeWithTag("reader.sourceSheet.close").performClick()
        compose.runOnIdle { assertTrue(dismissed) }
    }

    @Test
    fun contentsSheetKeepsTagsAndClose() {
        var dismissed = false
        compose.setContent {
            HadithlyTheme {
                ContentsSheet(
                    volumes = listOf(
                        com.hadithly.app.core.data.OutlineVolume(
                            volumeId = "1",
                            title = "Volume 1",
                            hadithCount = 58.0,
                        ),
                    ),
                    selectedVolumeId = "1",
                    arabicVisible = true,
                    onSelect = {},
                    onSelectChapter = { _, _ -> },
                    onJumpToReference = { true },
                    onDismiss = { dismissed = true },
                )
            }
        }

        compose.onNodeWithTag("reader.contents.sheet").assertIsDisplayed()
        compose.onNodeWithTag("reader.contents.jump").assertIsDisplayed()
        compose.onNodeWithTag("reader.contents.close").performClick()
        compose.runOnIdle { assertEquals(true, dismissed) }
    }

    @Test
    fun largeContentsComposesVisibleChaptersAndOpensExactAnchor() {
        val chapters = List(5_358) { index ->
            OutlineChapter(
                chapterId = "section-$index",
                title = "Repeated publisher heading",
                firstProviderHadithId = "passage-${index / 2}",
                isLayeredHeading = true
            )
        }
        val volume = OutlineVolume("volume", "Volume", hadithCount = 37_943.0, chapters = chapters)
        var opened: Pair<String, OutlineChapter>? = null
        compose.setContent {
            HadithlyTheme {
                ContentsSheet(
                    volumes = listOf(volume),
                    selectedVolumeId = volume.volumeId,
                    arabicVisible = true,
                    onSelect = {},
                    onSelectChapter = { id, chapter -> opened = id to chapter },
                    onJumpToReference = { false },
                    onDismiss = {}
                )
            }
        }

        val sheet = compose.onNodeWithTag("reader.contents.sheet")
        val last = chapters.lastIndex
        val lastRow = compose.onNodeWithTag("reader.contents.chapter.volume.section-$last")
        lastRow.assertDoesNotExist()
        val first = compose.onNodeWithTag("reader.contents.chapter.volume.section-0")
        sheet.performScrollToKey("chapter:volume:section-0")
        first.assertIsDisplayed()
        sheet.performScrollToKey("chapter:volume:section-$last")
        first.assertDoesNotExist()
        lastRow.assertIsDisplayed().performClick()
        compose.runOnIdle { assertEquals(volume.volumeId to chapters.last(), opened) }
    }

    @Test
    fun contentsLongMixedLabelsKeepLeftIndentAndBidiRuns() {
        val volume = "Revelation الوحي (57) and the beginning of the message in a long volume title"
        val chapter = "The first revelation (57) بدء الوحي and the opening chapter of the collection"
        val arabic = "كتاب بدء الوحي (Bukhari 57) وكيف بدأ نزول الوحي"
        var opened = ""
        compose.setContent {
            com.hadithly.app.core.theme.LocalizedPreview(com.hadithly.app.core.preferences.ReaderTheme.DARK, "ar") {
                ContentsSheet(
                    volumes = listOf(com.hadithly.app.core.data.OutlineVolume("1", "Volume 1", firstChapterTitle = volume, hadithCount = 100.0,
                        chapters = listOf(com.hadithly.app.core.data.OutlineChapter(title = chapter, arabicTitle = arabic, firstProviderHadithId = "57")))),
                    selectedVolumeId = "1",
                    arabicVisible = true,
                    onSelect = {},
                    onSelectChapter = { volumeId, item -> opened = "$volumeId:${item.firstProviderHadithId}" },
                    onJumpToReference = { false },
                    onDismiss = {},
                )
            }
        }
        val title = compose.onNodeWithText(volume, substring = true, useUnmergedTree = true)
        val nested = compose.onNodeWithText(chapter, useUnmergedTree = true)
        val subtitle = compose.onNodeWithText(arabic, useUnmergedTree = true)
        fun layout(node: androidx.compose.ui.test.SemanticsNodeInteraction): TextLayoutResult {
            val result = mutableListOf<TextLayoutResult>()
            node.performSemanticsAction(SemanticsActions.GetTextLayoutResult) { it(result) }
            return result.single()
        }
        val volumeLayout = layout(title)
        val chapterLayout = layout(nested)
        val arabicLayout = layout(subtitle)
        assertTrue(volumeLayout.lineCount > 1)
        assertTrue(chapterLayout.lineCount > 1)
        assertEquals(0f, chapterLayout.getLineLeft(1), 1f)
        assertEquals(0f, arabicLayout.getLineLeft(0), 1f)
        assertEquals(ResolvedTextDirection.Rtl, chapterLayout.getBidiRunDirection(chapter.indexOf("بدء")))
        assertEquals(ResolvedTextDirection.Rtl, arabicLayout.getParagraphDirection(0))
        assertTrue(nested.fetchSemanticsNode().boundsInRoot.left > title.fetchSemanticsNode().boundsInRoot.left)
        assertEquals(nested.fetchSemanticsNode().boundsInRoot.left, subtitle.fetchSemanticsNode().boundsInRoot.left, 1f)
        compose.onNodeWithTag("reader.contents.chapter.1.57").performClick()
        compose.runOnIdle { assertEquals("1:57", opened) }
    }

    @Test
    fun settingsSheetRenamedWithNoQuranModes() {
        compose.setContent {
            HadithlyTheme {
                SettingsSheet(
                    preferences = ReaderPreferences(),
                    language = "en",
                    onLanguage = {},
                    onArabicFontSize = {},
                    onTranslationFontSize = {},
                    onTheme = {},
                    onArabicFont = {},
                    onVisibility = { _, _ -> true },
                )
            }
        }

        compose.onNodeWithTag("reader.settings.sheet").assertIsDisplayed()
        compose.onNodeWithTag("reader.settings.title").assertIsDisplayed()
        compose.onNodeWithText("Reader settings").assertIsDisplayed()
        compose.onNodeWithText("Mushaf", substring = true).assertDoesNotExist()
        compose.onNodeWithText("Reciter", substring = true).assertDoesNotExist()
    }

    private fun savedEntry(rowId: String, reference: String, createdAt: Double) = SavedEntry(
        rowId = rowId,
        createdAt = createdAt,
        hadith = HadithRef(
            hadithId = "h-$rowId",
            collectionSlug = "bukhari",
            collectionName = "Sahih al-Bukhari",
            volumeId = "2",
            hadithNumber = "57",
            arabicText = "حَدَّثَنَا",
            englishText = "He said:",
            referenceDisplay = reference,
        ),
    )

    @Test
    fun readerSavedSheetTabsRowsAndEdit() {
        var opened: HadithRef? = null
        var edited = false
        compose.setContent {
            HadithlyTheme {
                ReaderSavedSheet(
                    items = listOf(com.hadithly.app.core.data.SavedItemEntry("h-b1", System.currentTimeMillis().toDouble() - 300_000, System.currentTimeMillis().toDouble() - 300_000,
                        bookmarkCreatedAt = System.currentTimeMillis().toDouble() - 300_000,
                        hadith = savedEntry("b1", "Sahih al-Bukhari · Hadith 57", 1000.0).hadith)),
                    folders = emptyList(),
                    library = com.hadithly.app.HadithlyApplication.instance().library,
                    onDismiss = {},
                    onOpen = { opened = it },
                    onEdit = { edited = true },
                )
            }
        }

        compose.onNodeWithTag("reader.saved.sheet").assertIsDisplayed()
        compose.onNodeWithTag("reader.saved.tab.bookmarks").assertIsDisplayed()
        compose.onNodeWithTag("reader.saved.tab.favorites").assertIsDisplayed()
        compose.onNodeWithTag("reader.saved.tab.notes").assertIsDisplayed()
        compose.onNodeWithTag("saved.row.h-b1").assertIsDisplayed()
        compose.onNodeWithText("Sahih al-Bukhari · Hadith 57").assertIsDisplayed()
        compose.onNodeWithText("5 minutes ago").assertIsDisplayed()

        compose.onNodeWithTag("reader.saved.tab.favorites").performClick()
        compose.onNodeWithTag("reader.saved.empty").assertIsDisplayed()

        compose.onNodeWithTag("reader.saved.tab.bookmarks").performClick()
        compose.onNodeWithText("Sahih al-Bukhari · Hadith 57").performClick()
        compose.runOnIdle { assertEquals("57", opened?.hadithNumber) }

        compose.onNodeWithTag("reader.saved.edit").performClick()
        compose.runOnIdle { assertEquals(true, edited) }
    }
}
