package com.hadithly.app.features.library

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.DeviceConfigurationOverride
import androidx.compose.ui.test.FontScale
import androidx.compose.ui.test.ForcedSize
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotDisplayed
import androidx.compose.ui.test.click
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToKey
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.then
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import com.hadithly.app.core.data.Collections
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.theme.LocalizedPreview
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class LibraryAdaptiveGridTest {
    @get:Rule val compose = createComposeRule()
    private var openedSlug: String? = null
    private lateinit var layoutDensity: Density

    @Test
    fun compactPortraitKeepsTwoColumns() {
        setLibrary(400, 760)

        val first = bounds("library.collection.bukhari")
        val second = bounds("library.collection.muslim")
        val third = bounds("library.collection.sunan-nasai")
        assertEquals(first.top, second.top, 1f)
        assertTrue(first.right < second.left)
        assertTrue(third.top > first.top)
        val board1 = bounds("library.cover.1", useUnmergedTree = true)
        val board2 = bounds("library.cover.2", useUnmergedTree = true)
        assertEquals(board1.height, board2.height, 1f)
        assertEquals(LIBRARY_BOARD_ASPECT, board1.width / board1.height, 0.02f)
        compose.onNodeWithTag("collection.number.1", useUnmergedTree = true).assertDoesNotExist()
        compose.onNodeWithTag("library.availability", useUnmergedTree = true).assertDoesNotExist()
    }

    @Test
    fun shortWideWindowShowsThreeColumnsAndScrollsToLastCollection() {
        setLibrary(820, 350)

        val first = bounds("library.collection.bukhari")
        val second = bounds("library.collection.muslim")
        val third = bounds("library.collection.sunan-nasai")
        assertEquals(first.top, second.top, 1f)
        assertEquals(first.top, third.top, 1f)
        assertTrue(first.right < second.left && second.right < third.left)
        assertCaptionAboveFold(1)
        assertCaptionAboveFold(2)
        assertCaptionAboveFold(3)

        compose.onNodeWithTag("library.collection.sunan-nasai").performClick()
        compose.runOnIdle { assertEquals("sunan-nasai", openedSlug) }
        scrollToLastCollection("library.grid")
        compose.onNodeWithTag("collection.name.7", useUnmergedTree = true).assertIsDisplayed()
    }

    @Test
    fun wideNormalTextShowsFourColumnsInACenteredGrid() {
        setLibrary(1200, 620)

        val first = bounds("library.collection.bukhari")
        val fourth = bounds("library.collection.abu-dawood")
        val fifth = bounds("library.collection.tirmidhi")
        val grid = bounds("library.grid")
        val viewport = bounds("test.library.viewport")
        assertEquals(first.top, fourth.top, 1f)
        assertTrue(fourth.left > first.right)
        assertTrue(fifth.top > first.top)
        assertTrue(grid.width < viewport.width)
        assertEquals(viewport.center.x, grid.center.x, 1f)
    }

    @Test
    fun compactArabicAtDoubleTextPreservesTheSingleColumn() {
        setLibrary(400, 900, fontScale = 2f, locale = "ar")

        val first = bounds("library.collection.bukhari")
        val second = bounds("library.collection.muslim")
        assertEquals(first.left, second.left, 1f)
        assertTrue(second.top > first.top)
    }

    @Test
    fun shortWideArabicAtDoubleTextKeepsDirectionAndListToggle() {
        setLibrary(820, 245, fontScale = 2f, locale = "ar")

        val first = bounds("library.collection.bukhari")
        val second = bounds("library.collection.muslim")
        assertEquals(first.top, second.top, 1f)
        assertTrue(second.right < first.left)
        assertCaptionAboveFold(1)
        assertCaptionAboveFold(2)
        scrollToLastCollection("library.grid")
        compose.onNodeWithTag("collection.name.7", useUnmergedTree = true).assertIsDisplayed()

        val toggle = compose.onNodeWithTag("library.layoutToggle")
        toggle.assertIsDisplayed().performClick()
        compose.onNodeWithTag("library.grid").assertDoesNotExist()
        toggle.performClick()
        compose.onNodeWithTag("library.shelf").assertIsDisplayed()
        toggle.performClick()
        compose.onNodeWithTag("library.grid").assertIsDisplayed()
    }

    @Test
    fun headingScrollsWithBothLayoutsWhileToggleStaysPinned() {
        setLibrary(400, 760)
        val heading = compose.onNodeWithTag("library.heading")
        val toggle = compose.onNodeWithTag("library.layoutToggle")
        val first = bounds("library.collection.bukhari")
        val title = bounds("library.heading")
        val control = bounds("library.layoutToggle")
        val top = bounds("test.library.viewport").top
        val inset = with(layoutDensity) { 16.dp.toPx() }
        val target = with(layoutDensity) { 48.dp.toPx() }
        assertEquals(top + inset, title.top, 1f)
        assertEquals(title.left, first.left, 1f)
        assertEquals(inset, first.top - title.bottom, 1f)
        assertEquals(title.center.y, control.center.y, 1f)
        assertTrue(control.height >= target - 1f && control.width >= target - 1f)

        scrollToLastCollection("library.grid")
        heading.assertIsNotDisplayed()
        assertEquals(control, bounds("library.layoutToggle"))
        toggle.performTouchInput { click() }

        val listTitle = bounds("library.heading")
        val listFirst = bounds("library.collection.bukhari")
        assertEquals(inset, listFirst.top - listTitle.bottom, 1f)
        scrollToLastCollection("library.list")
        heading.assertIsNotDisplayed()
        assertEquals(control, bounds("library.layoutToggle"))
        toggle.performTouchInput { click() }
        heading.assertIsDisplayed()
    }

    private fun scrollToLastCollection(tag: String) {
        compose.onNodeWithTag(tag).performScrollToKey(Collections.all.last().first)
    }

    private fun assertCaptionAboveFold(position: Int) {
        val caption = compose.onNodeWithTag("collection.name.$position", useUnmergedTree = true)
            .assertIsDisplayed()
        val layouts = mutableListOf<TextLayoutResult>()
        caption.performSemanticsAction(SemanticsActions.GetTextLayoutResult) { it(layouts) }
        assertFalse(layouts.single().hasVisualOverflow)
        val title = caption.fetchSemanticsNode()
        val cover = compose.onNodeWithTag("library.cover.$position", useUnmergedTree = true)
            .assertIsDisplayed().fetchSemanticsNode()
        val top = title.positionInRoot.y
        val bottom = top + title.size.height
        assertTrue(top >= cover.positionInRoot.y + cover.size.height)
        assertTrue(bottom <= bounds("library.grid").bottom + 1f)
    }

    private fun bounds(tag: String, useUnmergedTree: Boolean = false): Rect = compose.onNodeWithTag(
        tag,
        useUnmergedTree = useUnmergedTree
    ).assertIsDisplayed().fetchSemanticsNode().boundsInRoot

    private fun setLibrary(width: Int, height: Int, fontScale: Float = 1f, locale: String = "en") {
        compose.setContent {
            DeviceConfigurationOverride(
                DeviceConfigurationOverride.ForcedSize(DpSize(width.dp, height.dp)) then
                    DeviceConfigurationOverride.FontScale(fontScale)
            ) {
                LocalizedPreview(ReaderTheme.DARK, locale) {
                    layoutDensity = LocalDensity.current
                    var layout by remember { mutableStateOf(LibraryLayout.GRID) }
                    Box(Modifier.fillMaxSize().testTag("test.library.viewport")) {
                        LibraryContent(
                            progress = emptyList(),
                            summaries = emptyMap(),
                            loading = false,
                            layout = layout,
                            onLayoutChange = { layout = it },
                            onOpenCollection = { slug, _, _ -> openedSlug = slug }
                        )
                    }
                }
            }
        }
    }
}
