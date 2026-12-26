package com.hadithly.app.features.reader

import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.unit.dp
import androidx.lifecycle.ViewModelStore
import androidx.lifecycle.ViewModelStoreOwner
import androidx.lifecycle.viewmodel.compose.LocalViewModelStoreOwner
import androidx.test.core.app.ApplicationProvider
import com.hadithly.app.HadithlyApplication
import com.hadithly.app.core.data.*
import com.hadithly.app.core.theme.HadithlyTheme
import com.hadithly.app.core.preferences.ReaderTheme
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.cancel
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test

class ContentsNavigationTest {
    @get:Rule val compose = createComposeRule()

    @Test fun goOwnsTargetWhilePrefetchIsInFlight() = journey("en", false)
    @Test fun arabicLargeText() = journey("ar", true)
    @Test fun urduLargeText() = journey("ur", true)
    @Test fun russianLargeText() = journey("ru", true)
    @Test fun bengaliLargeText() = journey("bn", true)

    @Test fun topControlsDoNotOverlapAtLargeText() = journey("ar", true, checkControls = true)

    @Test fun guestSavingNoteUndoAndSavedReaderReturn() = journey("en", false, checkSaved = true)

    @Test fun directionalFocusAndSettingsKeepReaderPosition() =
        journey("en", false, checkIdleAndSheet = true)

    @Test fun openingOutlineFailureCanRetryAndClose() = openingRecovery(true)
    @Test fun openingPageFailureCanRetryAndClose() = openingRecovery(false)

    @Test fun systemBackDismissesReaderOverlaysThenClosesAndSaves() {
        val app = ApplicationProvider.getApplicationContext<HadithlyApplication>()
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
        val directory = kotlin.io.path.createTempDirectory(
            app.cacheDir.toPath(),
            "reader-back"
        ).toFile()
        val context = object : android.content.ContextWrapper(app) {
            override fun getFilesDir() = directory
        }
        val library = UserLibraryModel(GuestDataStore(context), scope)
        val owner = object : ViewModelStoreOwner {
            override val viewModelStore = ViewModelStore()
        }
        val readerOpen = mutableStateOf(true)
        val source = page("1")
        val longPage = source.copy(
            items = listOf(
                source.items.single().copy(
                    arabicText = "نَصّ الحديث الأول ".repeat(128),
                    englishText = "Read and return to the same position. ".repeat(80)
                )
            )
        )
        val model = ReaderViewModel(
            app, "bukhari", null, null, null, ReaderTargetSource.COLLECTION,
            library = library,
            outlineLoader = {
                CollectionOutlineResult(listOf(OutlineVolume("1", "Volume 1", hadithCount = 1.0)))
            },
            pageLoader = { _, _, _ -> longPage },
            translationReads = ReaderTranslationReads(
                defaults = { _, _ -> emptyList() },
                publications = {
                    kotlinx.coroutines.flow.flow { kotlinx.coroutines.awaitCancellation() }
                }
            )
        )
        owner.viewModelStore.put("reader-57", model)
        try {
            compose.setContent {
                CompositionLocalProvider(LocalViewModelStoreOwner provides owner) {
                    com.hadithly.app.core.theme.LocalizedPreview(ReaderTheme.DARK, "en") {
                        if (readerOpen.value) {
                            ReaderScreen(
                                collectionSlug = "bukhari",
                                collectionName = "Bukhari",
                                openVolumeId = null,
                                openHadithNumber = null,
                                openPosition = null,
                                targetSource = ReaderTargetSource.COLLECTION,
                                instanceKey = 57L,
                                onClose = { readerOpen.value = false }
                            )
                        } else {
                            androidx.compose.material3.Text("Returned to Library")
                        }
                    }
                }
            }
            compose.waitUntil(10_000) {
                model.currentPageHadiths().isNotEmpty() &&
                    model.state.value.verticalLanding == null
            }
            val menu = compose.onNodeWithContentDescription("Open reader menu")
            menu.assertIsDisplayed()
            compose.onAllNodesWithTag("reader.arabic", useUnmergedTree = true).onFirst()
                .performTouchInput { longClick(center) }
            compose.onNodeWithTag("reader.bookmark").assertIsDisplayed()
            pressSystemBack()
            compose.onNodeWithTag("reader.bookmark").assertDoesNotExist()
            menu.assertIsDisplayed()

            menu.performClick()
            compose.onNodeWithTag("reader.menu.contents").performClick()
            compose.onNodeWithTag("reader.contents.sheet").assertIsDisplayed()
            pressSystemBack()
            compose.waitUntil(5_000) {
                compose.onAllNodesWithTag("reader.contents.sheet").fetchSemanticsNodes().isEmpty()
            }
            menu.assertIsDisplayed()

            menu.performClick()
            compose.onNodeWithTag("reader.menu.contents").assertIsDisplayed()
            pressSystemBack()
            menu.assertIsDisplayed()

            compose.onNodeWithTag("reader.pageViewport").performTouchInput { swipeUp() }
            compose.waitUntil(5_000) {
                (
                    library.progressFor("bukhari")?.position?.rawPageOffset
                        ?: 0.0
                    ) >
                    40
            }
            val savedBeforeBack = checkNotNull(library.progressFor("bukhari")?.position)
            pressSystemBack()
            compose.onNodeWithText("Returned to Library").assertIsDisplayed()
            compose.waitUntil(5_000) {
                (library.progressFor("bukhari")?.position?.updatedAt ?: 0.0) >
                    savedBeforeBack.updatedAt
            }
            val position = checkNotNull(library.progressFor("bukhari")?.position)
            assertEquals("1", position.anchor.providerHadithId)
            assertTrue(position.rawPageOffset >= savedBeforeBack.rawPageOffset)
        } finally {
            compose.runOnUiThread {
                owner.viewModelStore.clear()
                scope.cancel()
            }
            directory.deleteRecursively()
        }
    }

    private fun pressSystemBack() {
        androidx.test.platform.app.InstrumentationRegistry.getInstrumentation()
            .sendKeyDownUpSync(android.view.KeyEvent.KEYCODE_BACK)
    }

    @Test fun failedReferenceRetriesTheTypedNumberNotTheOriginalCollectionEntry() {
        val app = ApplicationProvider.getApplicationContext<HadithlyApplication>()
        val owner = ViewModelStore()
        val requested = mutableListOf<String>()
        var outlines = 0
        lateinit var model: ReaderViewModel
        try {
            compose.runOnUiThread {
                model = ReaderViewModel(
                    app, "bukhari", null, null, null, ReaderTargetSource.COLLECTION,
                    outlineLoader = {
                        outlines++
                        CollectionOutlineResult(
                            listOf(
                                OutlineVolume("1", "First", hadithCount = 7.0),
                                OutlineVolume("2", "Second", hadithCount = 51.0)
                            )
                        )
                    },
                    pageLoader = { volume, _, target ->
                        if (target != null) {
                            requested.add("$volume:$target")
                            if (requested.size == 1) {
                                throw java.io.IOException("First reference request failed")
                            }
                        }
                        val result = page(target ?: "1")
                        result.copy(items = result.items.map { it.copy(volumeId = volume) })
                    },
                    translationReads = ReaderTranslationReads(
                        defaults = { _, _ -> emptyList() },
                        publications = { kotlinx.coroutines.flow.emptyFlow() }
                    ),
                    hasDefaultNetwork = { true }
                )
                owner.put("retry-reference", model)
            }
            compose.waitUntil(5_000) { model.state.value.phase == ReaderViewModel.Phase.Reading }
            compose.runOnUiThread { assertTrue(model.jumpToReference("57")) }
            compose.waitUntil(5_000) {
                model.state.value.phase is ReaderViewModel.Phase.Failed &&
                    !model.state.value.isLoadingPage
            }
            compose.runOnUiThread { model.retryOpening() }
            compose.waitUntil(5_000) {
                model.currentPageHadiths().firstOrNull()?.providerHadithId ==
                    "57"
            }
            compose.runOnUiThread {
                assertEquals(listOf("2:57", "2:57"), requested)
                assertEquals("2", model.state.value.selectedVolumeId)
                assertEquals(1, outlines)
            }
        } finally {
            compose.runOnUiThread { owner.clear() }
        }
    }

    @Test fun stalledOpeningCanCloseAndReopen() {
        val app = ApplicationProvider.getApplicationContext<HadithlyApplication>()
        val owner = object : ViewModelStoreOwner { override val viewModelStore = ViewModelStore() }
        val outline = CollectionOutlineResult(listOf(OutlineVolume("1", "Volume 1", hadithCount = 100.0)))
        val stalledOutline = CompletableDeferred<CollectionOutlineResult>()
        val stalledRequestEnded = CompletableDeferred<Unit>()
        val pageTargets = mutableListOf<String?>()
        val open = mutableStateOf<Long?>(null)
        fun openReader(id: Long) {
            val target = id.toString()
            val model = ReaderViewModel(
                app, "bukhari", "1", target, null, ReaderTargetSource.TODAY,
                outlineLoader = {
                    if (id == 57L) {
                        try { stalledOutline.await() } finally { stalledRequestEnded.complete(Unit) }
                    } else outline
                },
                pageLoader = { _, _, requested ->
                    pageTargets += requested
                    page(target)
                },
                translationReads = ReaderTranslationReads(defaults = { _, _ -> emptyList() },
                    publications = { kotlinx.coroutines.flow.flow { kotlinx.coroutines.awaitCancellation() } }),
            )
            owner.viewModelStore.put("reader-$id", model)
            open.value = id
        }
        try {
            compose.setContent {
                CompositionLocalProvider(LocalViewModelStoreOwner provides owner) {
                    com.hadithly.app.core.theme.LocalizedPreview(ReaderTheme.DARK, "en") {
                        val id = open.value
                        if (id == null) {
                            androidx.compose.foundation.layout.Column {
                                androidx.compose.material3.Button(onClick = { openReader(57L) }) { androidx.compose.material3.Text("Open stalled") }
                                androidx.compose.material3.Button(onClick = { openReader(58L) }) { androidx.compose.material3.Text("Open ready") }
                            }
                        } else {
                            ReaderScreen("bukhari", "Bukhari", "1", id.toString(), null, ReaderTargetSource.TODAY, id, { open.value = null })
                        }
                    }
                }
            }
            compose.onNodeWithText("Open stalled").performClick()
            compose.onNodeWithTag("reader.loading").assertIsDisplayed()
            compose.onNodeWithText("Bukhari").assertIsDisplayed()
            pressSystemBack()
            compose.waitUntil(2_000) { stalledRequestEnded.isCompleted }
            compose.onNodeWithText("Open ready").performClick()
            stalledOutline.complete(outline)
            val exact = compose.onNode(hasTestTag("reader.hadithLabel") and hasContentDescription("Bukhari – 58", substring = true))
            compose.waitUntil(5_000) { exact.isDisplayed() }
            compose.runOnIdle { assertEquals(listOf("58"), pageTargets.filterNotNull()) }
        } finally {
            compose.runOnUiThread { owner.viewModelStore.clear() }
        }
    }

    private fun openingRecovery(failOutline: Boolean) {
        val app = ApplicationProvider.getApplicationContext<HadithlyApplication>()
        val owner = object : ViewModelStoreOwner { override val viewModelStore = ViewModelStore() }
        val connected = java.util.concurrent.atomic.AtomicBoolean(false)
        val open = mutableStateOf(false)
        val requests = mutableListOf<String>()
        val destination = page("57")
        val position = ReadingPosition(
            anchor = ReadingPositionAnchor("sunnah_now", "bukhari", "57"),
            contentVersion = requireNotNull(destination.contentVersion), volumeId = "1",
            pageKey = requireNotNull(destination.pageKey), displayPageIndex = 3.0,
            rawPageOffset = 60.0, normalizedOffset = 0.4, layoutSignature = "ls1:fixture", updatedAt = 1.0,
        )
        lateinit var model: ReaderViewModel
        fun openReader() {
            owner.viewModelStore.clear()
            requests.clear()
            model = ReaderViewModel(app, "bukhari", null, null, position, ReaderTargetSource.CONTINUE_READING,
                translationReads = ReaderTranslationReads(defaults = { _, _ -> emptyList() },
                    publications = { kotlinx.coroutines.flow.flow { kotlinx.coroutines.awaitCancellation() } }),
                searchLoader = {
                    listOf(EnglishSearchResult("fixture-58", "sunnah_now:bukhari:58", "bukhari", "58",
                        "Bukhari 58", "Show Mercy today. SHOW MERCY tomorrow."))
                },
                outlineLoader = {
                    requests.add("outline")
                    if (failOutline && !connected.get()) throw java.net.UnknownHostException()
                    CollectionOutlineResult(listOf(OutlineVolume("1", "Volume 1", hadithCount = 100.0)))
                },
                pageLoader = { volume, index, target ->
                    if (target != null) requests.add("$volume:$index:$target")
                    if (!connected.get()) throw java.io.IOException("Service unavailable")
                    page(target ?: "1")
                })
            owner.viewModelStore.put("reader-57", model)
            open.value = true
        }
        try {
            compose.setContent {
                CompositionLocalProvider(LocalViewModelStoreOwner provides owner) {
                    com.hadithly.app.core.theme.LocalizedPreview(ReaderTheme.DARK, "en") {
                        if (open.value) {
                            ReaderScreen("bukhari", "Bukhari", null, null, position, ReaderTargetSource.CONTINUE_READING, 57L, { open.value = false })
                        } else {
                            androidx.compose.material3.Button(onClick = ::openReader) {
                                androidx.compose.material3.Text("Open saved position")
                            }
                        }
                    }
                }
            }
            val source = compose.onNodeWithText("Open saved position")
            val error = compose.onNodeWithTag("reader.opening.error")
            val errorTitle = if (failOutline) "Can't reach Hadithly" else "Couldn't load the reading page"
            val expected = if (failOutline) listOf("outline") else listOf("outline", "1:0:57")
            source.performClick()
            error.assertIsDisplayed().assertTextEquals(errorTitle)
            compose.runOnIdle { assertEquals(expected, requests) }
            val close = compose.onNodeWithTag("reader.opening.close")
            val retry = compose.onNodeWithTag("reader.opening.retry")
            val closeBounds = close.fetchSemanticsNode().boundsInRoot
            val retryBounds = retry.fetchSemanticsNode().boundsInRoot
            assertEquals(closeBounds.center.y, retryBounds.center.y, 1f)
            assertEquals(closeBounds.width, retryBounds.width, 1f)
            assertTrue(retryBounds.height >= with(compose.density) { 48.dp.toPx() } - 1)
            if (failOutline) {
                val screenshot = compose.onRoot().captureToImage().asAndroidBitmap()
                val file = java.io.File(app.getExternalFilesDir(null), "reader-opening-actions.png")
                file.outputStream().use { screenshot.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it) }
                val automation = androidx.test.platform.app.InstrumentationRegistry.getInstrumentation().uiAutomation
                android.os.ParcelFileDescriptor.AutoCloseInputStream(
                    automation.executeShellCommand("cp ${file.absolutePath} /data/local/tmp/${file.name}")
                ).use { it.readBytes() }
            }
            close.performClick()
            source.assertIsDisplayed()
            source.performClick()
            error.assertIsDisplayed()
            connected.set(true)
            compose.onNodeWithTag("reader.opening.retry").performClick()
            compose.waitUntil(10_000) { model.state.value.pageIndex == 2 && !model.state.value.isLoadingPage }
            compose.onNode(hasTestTag("reader.hadithLabel") and hasContentDescription("Bukhari – 57", substring = true)).assertIsDisplayed()
            compose.runOnIdle {
                assertEquals(expected + listOf("outline", "1:0:57"), requests)
                assertEquals(position, model.restoredPosition)
            }
            if (!failOutline) {
                compose.onNodeWithContentDescription("Open reader menu").performClick()
                compose.onNodeWithTag("reader.menu.search").performClick()
                compose.onNodeWithTag("reader.search.field").performTextInput("show mercy")
                val hit = compose.onNodeWithTag("reader.search.result.sunnah_now:bukhari:58")
                compose.waitUntil(5_000) { hit.isDisplayed() }
                hit.performClick()
                compose.waitUntil(10_000) { model.currentPageHadiths().firstOrNull()?.providerHadithId == "58" }
                compose.onNode(hasTestTag("reader.hadithLabel") and hasContentDescription("Bukhari – 58", substring = true)).assertIsDisplayed()
                compose.runOnIdle { assertEquals("1:0:58", requests.last()) }
            }
        } finally {
            compose.runOnUiThread { owner.viewModelStore.clear() }
        }
    }

    private fun journey(
        locale: String,
        large: Boolean,
        checkControls: Boolean = true,
        checkSaved: Boolean = false,
        checkIdleAndSheet: Boolean = false,
    ) {
        val app = ApplicationProvider.getApplicationContext<HadithlyApplication>()
        assertNull("Guest-only controlled journey", com.clerk.api.Clerk.user)
        val directory = java.io.File(app.cacheDir, "a5-library-" + System.nanoTime()).apply { mkdirs() }
        val context = object : android.content.ContextWrapper(app) { override fun getFilesDir() = directory }
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
        val library = UserLibraryModel(GuestDataStore(context), scope)
        val oldPage = CompletableDeferred<ReaderPageResult>()
        val targetPage = CompletableDeferred<ReaderPageResult>()
        var menuLabel = ""
        var backLabel = ""
        var closeCount = 0
        val readerOpen = mutableStateOf(true)
        val requests = mutableListOf<String>()
        val owner = object : ViewModelStoreOwner { override val viewModelStore = ViewModelStore() }
        lateinit var model: ReaderViewModel
        lateinit var readerView: android.view.View
        fun visibleArabic(): SemanticsNodeInteraction {
            val viewport = compose.onRoot().fetchSemanticsNode().boundsInRoot
            return compose.onAllNodesWithTag("reader.arabic", useUnmergedTree = true)
                .filterToOne(SemanticsMatcher("Arabic in the current viewport") { it.boundsInRoot.overlaps(viewport) })
        }
        compose.runOnUiThread {
            model = ReaderViewModel(app, "bukhari", null, null, null, ReaderTargetSource.COLLECTION,
                library = library,
                translationReads = ReaderTranslationReads(defaults = { _, _ -> emptyList() },
                    publications = { kotlinx.coroutines.flow.flow { kotlinx.coroutines.awaitCancellation() } }),
                outlineLoader = { CollectionOutlineResult(listOf(OutlineVolume("1", "Original %@ مصدر", hadithCount = 100.0))) },
                pageLoader = { _, index, target ->
                    requests.add(target ?: "page$index")
                    if (target != null) targetPage.await() else if (index == 0) page("1", true) else oldPage.await()
                })
            owner.viewModelStore.put("reader-57", model)
        }
        try {
            compose.setContent {
                CompositionLocalProvider(LocalViewModelStoreOwner provides owner) {
                    com.hadithly.app.core.theme.LocalizedPreview(ReaderTheme.DARK, locale) {
                        readerView = androidx.compose.ui.platform.LocalView.current
                        menuLabel = com.hadithly.app.core.preferences.nativeText("Open reader menu")
                        backLabel = com.hadithly.app.core.preferences.nativeText("Back")
                        val density = androidx.compose.ui.platform.LocalDensity.current
                        CompositionLocalProvider(androidx.compose.ui.platform.LocalDensity provides androidx.compose.ui.unit.Density(density.density, if (large) 2f else 1f)) {
                            val saved = library.savedItems.collectAsState().value
                            val folders = library.folders.collectAsState().value
                            if (readerOpen.value) {
                                ReaderScreen("bukhari", "Original %@ مصدر", null, null, null, ReaderTargetSource.COLLECTION, 57L, { closeCount++; if (checkSaved) readerOpen.value = false })
                            } else {
                                ReaderSavedSheet(items = saved, folders = folders, library = library, onDismiss = {}, onOpen = { ref -> model.navigateToSaved(ref); readerOpen.value = true }, onEdit = {})
                            }
                        }
                    }
                }
            }
            compose.waitUntil(10000) { model.state.value.isLoadingPage && requests.contains("page1") }
            compose.onNodeWithContentDescription(menuLabel).performClick()
            compose.onNodeWithTag("reader.menu.contents").performClick()
            compose.onNodeWithTag("reader.contents.go").assertIsNotEnabled()
            compose.onNodeWithTag("reader.contents.jump").performTextInput("abc")
            compose.onNodeWithTag("reader.contents.go").performClick()
            compose.onNodeWithTag("reader.contents.sheet").assertIsDisplayed()
            compose.runOnIdle {
                assertEquals(listOf("page0", "page1"), requests)
                assertEquals("1", model.currentPageHadiths().first().providerHadithId)
            }
            compose.onNodeWithTag("reader.contents.jump").performTextReplacement("57")
            compose.onNodeWithTag("reader.contents.go").performClick()
            compose.onNodeWithTag("reader.contents.sheet").assertDoesNotExist()
            compose.waitUntil(10000) { requests.contains("57") }
            oldPage.complete(page("2"))
            compose.waitForIdle()
            compose.runOnIdle {
                assertTrue("Old cancellation must not release the target's loading state", model.state.value.isLoadingPage)
                assertTrue(model.state.value.pages.isEmpty())
            }
            val destination = page("57")
            targetPage.complete(if (checkIdleAndSheet) destination.copy(items = destination.items.map {
                it.copy(arabicText = it.arabicText.repeat(100))
            }) else destination)
            compose.waitUntil(10000) { !model.state.value.isLoadingPage }
            assertEquals("Go dismissed but lost target; requests=$requests", "57", model.currentPageHadiths().firstOrNull()?.providerHadithId)
            compose.waitUntil(10000) {
                try { compose.onNode(hasTestTag("reader.hadithLabel") and hasContentDescription("Bukhari – 57", substring = true)).assertIsDisplayed(); true }
                catch (_: AssertionError) { false }
            }
            compose.onNode(hasTestTag("reader.hadithLabel") and hasContentDescription("Bukhari – 57", substring = true)).assertIsDisplayed()
            compose.runOnIdle {
                assertEquals(1, requests.count { it == "57" })
                assertEquals("1", model.state.value.selectedVolumeId)
                assertEquals(2, model.state.value.pageIndex)
                assertEquals("Controlled original %@ text 57", model.currentPageHadiths().first().englishText)
                assertEquals(0, closeCount)
            }
            if (checkControls) {
                compose.runOnIdle { if (!model.state.value.chromeVisible) model.toggleChrome() }
                compose.waitForIdle()
                val pagePill = compose.onNodeWithTag("reader.unfocusedPageBar").fetchSemanticsNode().boundsInRoot
                val volumePill = compose.onNodeWithTag("reader.unfocusedVolumeBar").fetchSemanticsNode().boundsInRoot
                val viewport = compose.onNode(hasTestTag("reader.pageViewport") and hasAnyDescendant(hasTestTag("reader.hadithLabel") and hasContentDescription("Bukhari – 57", substring = true))).fetchSemanticsNode().boundsInRoot
                val corners = compose.onAllNodesWithTag("reader.volumeCorner").fetchSemanticsNodes()
                val capture = compose.onRoot().captureToImage()
                val file = java.io.File(androidx.test.platform.app.InstrumentationRegistry.getInstrumentation().targetContext.getExternalFilesDir(null), "a5-controls-$locale.png")
                java.io.FileOutputStream(file).use { capture.asAndroidBitmap().compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it) }
                val transfer = androidx.test.platform.app.InstrumentationRegistry.getInstrumentation().uiAutomation.executeShellCommand("cp ${file.absolutePath} /data/local/tmp/a5-controls-$locale.png")
                java.io.FileInputStream(transfer.fileDescriptor).use { it.readBytes() }; transfer.close()
                assertTrue("Reader viewport must extend behind floating controls: $viewport / $pagePill", viewport.top < minOf(pagePill.top, volumePill.top))
                if (!checkIdleAndSheet) {
                    for (corner in corners.map { it.boundsInRoot }.filter { it.height > 0 }) {
                        assertTrue("Visible source overlaps progress: $corner", corner.top >= maxOf(pagePill.bottom, volumePill.bottom))
                    }
                }
                for (tag in listOf("reader.unfocusedPageBar", "reader.unfocusedVolumeBar")) {
                    val texts = compose.onAllNodes(hasAnyAncestor(hasTestTag(tag)) and SemanticsMatcher.keyIsDefined(androidx.compose.ui.semantics.SemanticsActions.GetTextLayoutResult), useUnmergedTree = true)
                    assertEquals(2, texts.fetchSemanticsNodes().size)
                    for (index in 0 until 2) {
                        val layouts = mutableListOf<androidx.compose.ui.text.TextLayoutResult>()
                        texts[index].performSemanticsAction(androidx.compose.ui.semantics.SemanticsActions.GetTextLayoutResult) { it(layouts) }
                        val layout = layouts.single()
                        assertFalse("$locale:$tag clipped vertically", layout.didOverflowHeight)
                        assertFalse("$locale:$tag dropped lines", layout.multiParagraph.didExceedMaxLines)
                        val bounds = texts[index].fetchSemanticsNode().boundsInRoot
                        val capsule = if (tag.endsWith("PageBar")) pagePill else volumePill
                        assertTrue("$tag text outside capsule: $bounds / $capsule", bounds.top >= capsule.top && bounds.bottom <= capsule.bottom)
                        for (line in 0 until layout.lineCount) {
                            assertFalse(layout.isLineEllipsized(line))
                            assertTrue("$locale:$tag glyphs exceed capsule", bounds.left + layout.getLineLeft(line) >= capsule.left - 2f && bounds.left + layout.getLineRight(line) <= capsule.right + 2f)
                        }
                        assertEquals(layout.layoutInput.text.length, layout.getLineEnd(layout.lineCount - 1))
                    }
                }
                val header = compose.onNode(hasTestTag("reader.hadithLabel") and hasContentDescription("Bukhari – 57", substring = true)).fetchSemanticsNode().boundsInRoot
                assertTrue("Navigation target must clear floating controls", header.top >= maxOf(pagePill.bottom, volumePill.bottom))
                visibleArabic().performTouchInput { click(center) }
                compose.waitForIdle()
                compose.runOnIdle { assertFalse(model.state.value.chromeVisible) }
                val focusedHeader = compose.onNode(hasTestTag("reader.hadithLabel") and hasContentDescription("Bukhari – 57", substring = true)).fetchSemanticsNode().boundsInRoot
                assertEquals("Focus must not move the reading anchor", header.top, focusedHeader.top, 1f)
                visibleArabic().performTouchInput { click(center) }
                compose.waitForIdle()
                compose.runOnIdle { assertTrue(model.state.value.chromeVisible) }
                if (checkIdleAndSheet) {
                    compose.mainClock.advanceTimeBy(4_000)
                    compose.onNodeWithContentDescription(menuLabel).performTouchInput { click(center) }
                    compose.mainClock.advanceTimeBy(4_500)
                    compose.onNodeWithTag("reader.menu.settings").assertIsDisplayed().performClick()
                    compose.mainClock.advanceTimeBy(8_500)
                    compose.runOnIdle {
                        assertTrue(
                            "Settings must preserve reader chrome",
                            model.state.value.chromeVisible
                        )
                    }

                    val settings = compose.onNodeWithTag("reader.settings.sheet")
                    fun checkSubpageHeight() {
                        val originalTop = settings.fetchSemanticsNode().boundsInRoot.top
                        compose.onNodeWithTag("reader.settings.arabic").performScrollTo().performClick()
                        assertEquals(originalTop, settings.fetchSemanticsNode().boundsInRoot.top, 1f)
                        compose.onNodeWithTag("reader.settings.back").performClick()
                        assertEquals(originalTop, settings.fetchSemanticsNode().boundsInRoot.top, 1f)
                    }
                    checkSubpageHeight()
                    val partialTop = settings.fetchSemanticsNode().boundsInRoot.top
                    val expand = androidx.compose.ui.semantics.SemanticsActions.Expand
                    compose.onNode(SemanticsMatcher.keyIsDefined(expand)).performSemanticsAction(expand) { it() }
                    assertTrue(settings.fetchSemanticsNode().boundsInRoot.top < partialTop)
                    checkSubpageHeight()
                    compose.onNodeWithTag("reader.settings.close").performClick()
                    compose.waitUntil(3_000) { compose.runOnIdle { readerView.hasWindowFocus() } }
                    compose.mainClock.advanceTimeBy(8_500)
                    compose.runOnIdle {
                        assertTrue(
                            "Idle must leave the chrome unchanged",
                            model.state.value.chromeVisible
                        )
                    }
                    compose.onNodeWithTag("reader.unfocusedPageBar").assertIsDisplayed()
                    val idleHeader = compose.onNode(
                        hasTestTag("reader.hadithLabel") and
                            hasContentDescription("Bukhari – 57", substring = true)
                    ).fetchSemanticsNode().boundsInRoot
                    assertEquals(
                        "Idle must not move the reading anchor",
                        header.top,
                        idleHeader.top,
                        1f
                    )
                    visibleArabic().performTouchInput { swipeUp(durationMillis = 500) }
                    compose.waitUntil(2_000) { !model.state.value.chromeVisible }
                    compose.onNodeWithTag("reader.focusedPageBar").assertIsDisplayed()
                    visibleArabic().performTouchInput { swipeDown(durationMillis = 500) }
                    compose.waitUntil(2_000) { model.state.value.chromeVisible }
                    compose.onNodeWithTag("reader.unfocusedPageBar").assertIsDisplayed()
                } else {
                    compose.onNodeWithTag("reader.unfocusedPageBar").performTouchInput { click(center) }
                    compose.onNodeWithTag("reader.jump.close").performClick()
                }
                compose.runOnIdle { assertEquals("57", model.currentPageHadiths().first().providerHadithId) }
            }
            if (checkSaved) {
                fun menu(tag: String) {
                    visibleArabic().performTouchInput { longClick() }
                    compose.onNodeWithTag(tag).performClick()
                }
                menu("reader.bookmark")
                compose.waitUntil(5000) { library.bookmarks.value.size == 1 }
                menu("reader.favorite")
                compose.waitUntil(5000) { library.favorites.value.size == 1 }
                menu("reader.note")
                compose.onNode(hasSetTextAction()).performTextInput("Private %@ note اسم")
                compose.onNodeWithText("Save").performClick()
                compose.waitUntil(5000) { library.notes.value.firstOrNull()?.noteContent == "Private %@ note اسم" }
                menu("reader.bookmark")
                if (compose.onAllNodesWithText("Remove").fetchSemanticsNodes().isNotEmpty()) compose.onNodeWithText("Remove").performClick()
                compose.waitUntil(5000) { library.bookmarks.value.isEmpty() }
                compose.onNodeWithText("Undo").performClick()
                compose.waitUntil(5000) { library.bookmarks.value.size == 1 }
                compose.runOnIdle { if (!model.state.value.chromeVisible) model.toggleChrome() }
                compose.onNodeWithContentDescription(backLabel).performClick()
                compose.onNodeWithText("Original %@ 57").performClick()
                compose.waitUntil(5000) { model.currentPageHadiths().firstOrNull()?.providerHadithId == "57" }
                compose.onNode(hasTestTag("reader.hadithLabel") and hasContentDescription("Bukhari – 57", substring = true)).assertIsDisplayed()
                compose.runOnIdle {
                    assertEquals(1, library.savedItems.value.size)
                    assertEquals("Private %@ note اسم", library.notes.value.first().noteContent)
                    assertEquals(1, closeCount)
                    assertEquals(2, requests.count { it == "57" })
                }
            }
            val bitmap = compose.onRoot().captureToImage()
            val path = java.io.File(androidx.test.platform.app.InstrumentationRegistry.getInstrumentation().targetContext.getExternalFilesDir(null), "a5-go-$locale.png")
            java.io.FileOutputStream(path).use { bitmap.asAndroidBitmap().compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it) }
            val transfer = androidx.test.platform.app.InstrumentationRegistry.getInstrumentation().uiAutomation.executeShellCommand("cp ${path.absolutePath} /data/local/tmp/a5-go-$locale.png")
            java.io.FileInputStream(transfer.fileDescriptor).use { it.readBytes() }
            transfer.close()
            compose.runOnIdle { if (!model.state.value.chromeVisible) model.toggleChrome() }
            compose.onNodeWithContentDescription(backLabel).performClick()
            compose.runOnIdle { assertEquals(if (checkSaved) 2 else 1, closeCount) }
        } finally {
            oldPage.complete(page("2"))
            targetPage.complete(page("57"))
            compose.runOnUiThread { owner.viewModelStore.clear(); scope.cancel() }
            directory.deleteRecursively()
        }
    }

    private fun page(number: String, more: Boolean = false) = ReaderPageResult(
        items = listOf(ReaderHadith("fixture-$number", "sunnah_now", "sunnah_now:bukhari:$number", number, "bukhari", "1",
            arabicText = "نص تجريبي %@", englishText = "Controlled original %@ text $number", referenceDisplay = "Original %@ $number",
            collectionName = "Original %@ مصدر", authenticity = AuthenticityClaim("unknown", claimScope = "hadith", sourceLabel = "Original %@", sourceName = "Fixture", sourceUrl = "", verificationMethod = "fixture"))),
        page = if (number == "57") 3.0 else if (number == "2") 2.0 else 1.0, pageSize = 1.0, totalPages = 3.0, hasMore = more,
        contentVersion = "cv1:contents-$number", paginationVersion = 1.0, pageKey = "pg1:contents-$number",
    )
}
