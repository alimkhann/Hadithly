package com.hadithly.app.features.saved

import android.view.KeyEvent
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.DeviceConfigurationOverride
import androidx.compose.ui.test.FontScale
import androidx.compose.ui.test.ForcedSize
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.click
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performScrollToIndex
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.then
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.test.platform.app.InstrumentationRegistry
import com.hadithly.app.core.data.HadithRef
import com.hadithly.app.core.data.SavedItemEntry
import com.hadithly.app.core.preferences.ReaderPreferences
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.theme.LocalizedPreview
import com.hadithly.app.features.main.HadithlyBottomNavigation
import com.hadithly.app.features.main.RootTabScaffold
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class SavedScrollableContentTest {
    @get:Rule val compose = createComposeRule()

    @Test
    fun portraitFiltersLiveInOneDockAndLastItemClearsIt() {
        lateinit var density: Density
        var folderRequests = 0
        compose.setContent {
            DeviceConfigurationOverride(
                DeviceConfigurationOverride.ForcedSize(DpSize(402.dp, 810.dp))
            ) {
                LocalizedPreview(ReaderTheme.DARK, "en") {
                    density = LocalDensity.current
                    var filter by remember { mutableStateOf(SavedFilter.All) }
                    BoxWithConstraints {
                        val docked = useSavedFilterAccessory(maxWidth, maxHeight, density.fontScale)
                        RootTabScaffold(
                            selected = 2,
                            onSelect = {},
                            aboveDock = {
                                if (docked) SavedFilterAccessory(filter) { filter = it }
                            }
                        ) {
                            SavedScrollableContent(
                                filter = filter,
                                onFilterSelect = { filter = it },
                                onCreateFolder = { folderRequests++ },
                                filterInDock = docked
                            ) {
                                items(20) { index ->
                                    Text(filter.key, Modifier.testTag("saved.fixture.row.$index"))
                                }
                            }
                        }
                    }
                }
            }
        }

        compose.onNodeWithTag("saved.filter.trigger").assertDoesNotExist()
        val folder = compose.onNodeWithTag("saved.createFolder").assertIsDisplayed()
        val folderBounds = folder.fetchSemanticsNode().boundsInRoot
        val accessory = compose.onNodeWithTag("saved.filter.accessory").assertIsDisplayed()
        val accessoryBounds = accessory.fetchSemanticsNode().boundsInRoot
        val rootDock = compose.onNodeWithTag("tabs.bar").fetchSemanticsNode().boundsInRoot
        val minTarget = with(density) { 48.dp.roundToPx() }
        assertTrue(accessoryBounds.bottom <= rootDock.top)
        assertEquals(with(density) { 56.dp.toPx() }, accessoryBounds.height, 1.5f)
        SavedFilter.entries.forEach { option ->
            val bounds = compose.onNodeWithTag("saved.filter.${option.key}")
                .assertIsDisplayed().fetchSemanticsNode().size
            assertTrue(bounds.width >= minTarget && bounds.height >= minTarget)
        }

        compose.onNodeWithTag("saved.filter.notes").performClick().assertIsSelected()
        compose.onNodeWithTag("saved.filter.all").assertIsNotSelected()
        compose.onNodeWithTag("saved.list").performScrollToIndex(20)
        val last = compose.onNodeWithTag("saved.fixture.row.19")
            .assertTextContains("notes").assertIsDisplayed().fetchSemanticsNode().boundsInRoot
        assertTrue(last.bottom <= accessoryBounds.top)
        assertEquals(folderBounds, folder.fetchSemanticsNode().boundsInRoot)
        folder.performTouchInput { click() }
        compose.runOnIdle { assertEquals(1, folderRequests) }
    }

    @Test
    fun shortWideArabicLargeTextScrollsToSavedRowAndItsActions() {
        var removed: SavedFacet? = null
        var requests = 0
        val ref = HadithRef(
            hadithId = "local-saved-layout",
            collectionSlug = "bukhari",
            collectionName = "Synthetic collection",
            volumeId = "1",
            hadithNumber = "57",
            referenceDisplay = "نص تجريبي",
            arabicText = "معاينة تجريبية فقط",
            englishText = null
        )
        val entry = SavedItemEntry(
            hadithId = ref.hadithId,
            createdAt = 1_700_000_000_000.0,
            updatedAt = 1_700_000_000_000.0,
            bookmarkCreatedAt = 1_700_000_000_000.0,
            noteContent = "Synthetic local note",
            hadith = ref
        )
        compose.setContent {
            DeviceConfigurationOverride(
                DeviceConfigurationOverride.ForcedSize(DpSize(780.dp, 330.dp)) then
                    DeviceConfigurationOverride.FontScale(2f)
            ) {
                LocalizedPreview(ReaderTheme.DARK, "ar") {
                    Scaffold(
                        bottomBar = { HadithlyBottomNavigation(2) {} },
                        contentWindowInsets = WindowInsets(0, 0, 0, 0)
                    ) { padding ->
                        Box(Modifier.padding(padding)) {
                            SavedScrollableContent(SavedFilter.All, {}, { requests++ }) {
                                item {
                                    SharedSavedItemRow(
                                        item = entry,
                                        folders = emptyList(),
                                        showFolder = false,
                                        onOpen = {},
                                        onRemove = { facet, _, _ -> removed = facet },
                                        onMove = {},
                                        onCopy = {},
                                        onShare = {},
                                        onSuggestTranslation = {},
                                        preferences = ReaderPreferences(
                                            arabicVisible = true,
                                            translationVisible = false
                                        )
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }

        compose.onNodeWithTag("tabs.saved").assertIsSelected()
        compose.onNodeWithTag("saved.list").performScrollToIndex(1)
        compose.onNodeWithTag("saved.open.${ref.hadithId}").assertIsDisplayed()
        compose.onNodeWithText("Synthetic local note").assertIsDisplayed()
        compose.onNodeWithTag(
            "saved.actions.${ref.hadithId}"
        ).assertIsDisplayed().performTouchInput {
            click()
        }
        compose.onNodeWithText("حذف الملاحظة").performTouchInput { click() }
        compose.runOnIdle { assertEquals(SavedFacet.NOTE, removed) }

        compose.onNodeWithTag(
            "saved.preview.${ref.hadithId}"
        ).assertIsDisplayed().performTouchInput {
            click()
        }
        compose.onNodeWithText("معاينة تجريبية فقط").performScrollTo().assertIsDisplayed()
        compose.onNodeWithTag("saved.list").performScrollToIndex(0)
        compose.onNodeWithTag("saved.filter.trigger").assertIsDisplayed()
        compose.onNodeWithTag("saved.createFolder").assertIsDisplayed().performTouchInput {
            click()
        }
        compose.runOnIdle { assertEquals(1, requests) }
    }

    @Test
    fun narrowArabicLargeTextShowsAllFilterLabelsAndKeepsNewFolderIndependent() {
        var createRequests = 0
        lateinit var listState: LazyListState
        compose.setContent {
            DeviceConfigurationOverride(
                DeviceConfigurationOverride.ForcedSize(DpSize(320.dp, 500.dp)) then
                    DeviceConfigurationOverride.FontScale(2f)
            ) {
                LocalizedPreview(ReaderTheme.DARK, "ar") {
                    var filter by remember { mutableStateOf(SavedFilter.All) }
                    val offset = with(LocalDensity.current) { 12.dp.roundToPx() }
                    listState = rememberLazyListState(initialFirstVisibleItemScrollOffset = offset)
                    SavedScrollableContent(filter, {
                        filter = it
                    }, { createRequests++ }, state = listState) {
                        items(24) { Text("Synthetic placeholder ${it + 1}") }
                    }
                }
            }
        }

        val trigger = compose.onNodeWithTag("saved.filter.trigger")
        val folder = compose.onNodeWithTag("saved.createFolder")
        trigger.assertTextContains("الكل").performClick()
        compose.onNodeWithTag("saved.filter.all").assertTextContains("الكل").assertIsSelected()
        compose.onNodeWithTag(
            "saved.filter.bookmarks"
        ).assertTextContains("الإشارات المرجعية").assertIsNotSelected()
        compose.onNodeWithTag(
            "saved.filter.favorites"
        ).assertTextContains("المفضلة").assertIsNotSelected()
        compose.onNodeWithTag(
            "saved.filter.notes"
        ).assertTextContains("الملاحظات").assertIsNotSelected().performClick()

        trigger.assertTextContains("الملاحظات")
        folder.assertIsDisplayed().assertTextContains("مجلد جديد").performClick()
        compose.runOnIdle { assertEquals(1, createRequests) }
        val beforeOpening = trigger.fetchSemanticsNode().boundsInRoot
        val beforeOffset = compose.runOnIdle { listState.firstVisibleItemScrollOffset }
        assertTrue(beforeOffset > 0)
        trigger.assertTextContains("الملاحظات").performClick()
        compose.onNodeWithTag("saved.filter.notes").assertIsSelected()
        compose.onNodeWithTag("saved.filter.all").assertIsNotSelected()
        InstrumentationRegistry.getInstrumentation().sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
        compose.onNodeWithTag("saved.filter.notes").assertDoesNotExist()
        trigger.assertTextContains("الملاحظات")
        assertEquals(beforeOpening, trigger.fetchSemanticsNode().boundsInRoot)
        compose.runOnIdle { assertEquals(beforeOffset, listState.firstVisibleItemScrollOffset) }
    }
}
