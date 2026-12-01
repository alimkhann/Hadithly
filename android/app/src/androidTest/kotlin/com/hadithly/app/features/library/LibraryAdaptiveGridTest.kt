package com.hadithly.app.features.library

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.DeviceConfigurationOverride
import androidx.compose.ui.test.FontScale
import androidx.compose.ui.test.ForcedSize
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToIndex
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.then
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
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

    @Test
    fun compactPortraitKeepsTwoColumns() {
        setLibrary(400, 760)

        val first = bounds("library.collection.bukhari")
        val second = bounds("library.collection.muslim")
        val third = bounds("library.collection.sunan-nasai")
        assertEquals(first.top, second.top, 1f)
        assertTrue(first.right < second.left)
        assertTrue(third.top > first.top)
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
        compose.onNodeWithTag("library.grid").performScrollToIndex(6)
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
        compose.onNodeWithTag("library.grid").performScrollToIndex(6)
        compose.onNodeWithTag("collection.name.7", useUnmergedTree = true).assertIsDisplayed()

        val toggle = compose.onNodeWithTag("library.layoutToggle")
        toggle.assertIsDisplayed().performClick()
        compose.onNodeWithTag("library.grid").assertDoesNotExist()
        toggle.performClick()
        compose.onNodeWithTag("library.grid").assertIsDisplayed()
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

    private fun bounds(tag: String): Rect =
        compose.onNodeWithTag(tag).assertIsDisplayed().fetchSemanticsNode().boundsInRoot

    private fun setLibrary(width: Int, height: Int, fontScale: Float = 1f, locale: String = "en") {
        compose.setContent {
            DeviceConfigurationOverride(
                DeviceConfigurationOverride.ForcedSize(DpSize(width.dp, height.dp)) then
                    DeviceConfigurationOverride.FontScale(fontScale)
            ) {
                LocalizedPreview(ReaderTheme.DARK, locale) {
                    var showsGrid by remember { mutableStateOf(true) }
                    Box(Modifier.fillMaxSize().testTag("test.library.viewport")) {
                        LibraryContent(
                            progress = emptyList(),
                            summaries = emptyMap(),
                            loading = false,
                            showsGrid = showsGrid,
                            onShowsGridChange = { showsGrid = it },
                            onOpenCollection = { slug, _, _ -> openedSlug = slug }
                        )
                    }
                }
            }
        }
    }
}
