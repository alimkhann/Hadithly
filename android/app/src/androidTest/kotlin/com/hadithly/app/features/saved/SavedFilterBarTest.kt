package com.hadithly.app.features.saved

import android.content.res.Configuration
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipe
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.theme.HadithlyTheme
import com.hadithly.app.core.theme.LocalizedPreview
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class SavedFilterBarTest {
    @get:Rule val compose = createComposeRule()

    @Test
    fun dragSelectsFiltersAndKeepsEachNativeHitTargetAccessible() {
        compose.setContent {
            var selected by remember { mutableIntStateOf(0) }
            HadithlyTheme {
                androidx.compose.runtime.CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                    Box(Modifier.fillMaxWidth()) {
                        SavedFilterBar(selected, { selected = it }, "saved.filter", Modifier.testTag("saved.filters"))
                    }
                }
            }
        }

        val filters = listOf("all", "bookmarks", "favorites", "notes")
        val minTargetHeight = with(compose.density) { 48.dp.roundToPx() }
        filters.forEach { filter ->
            assertTrue(
                "saved.filter.$filter should keep a 48dp target",
                compose.onNodeWithTag("saved.filter.$filter").fetchSemanticsNode().size.height >= minTargetHeight,
            )
        }
        val dockSize = compose.onNodeWithTag("saved.filters").fetchSemanticsNode().size
        compose.onNodeWithTag("saved.filters").performTouchInput {
            swipe(
                start = Offset(dockSize.width * 0.06f, dockSize.height / 2f),
                end = Offset(dockSize.width * 0.94f, dockSize.height / 2f),
                durationMillis = 500,
            )
        }
        compose.onNodeWithTag("saved.filter.notes").assertIsSelected()
    }

    @Test
    fun tappingThenDraggingWithinThePreviousSegmentUpdatesSelection() {
        compose.setContent {
            var selected by remember { mutableIntStateOf(0) }
            HadithlyTheme {
                androidx.compose.runtime.CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
                    Box(Modifier.fillMaxWidth()) {
                        SavedFilterBar(selected, { selected = it }, "saved.filter", Modifier.testTag("saved.filters"))
                    }
                }
            }
        }
        compose.onNodeWithTag("saved.filter.notes").performClick().assertIsSelected()
        val dockSize = compose.onNodeWithTag("saved.filters").fetchSemanticsNode().size
        compose.onNodeWithTag("saved.filters").performTouchInput {
            swipe(start = Offset(dockSize.width * 0.03f, dockSize.height / 2f),
                end = Offset(dockSize.width * 0.19f, dockSize.height / 2f), durationMillis = 350)
        }
        compose.onNodeWithTag("saved.filter.all").assertIsSelected()
    }

    @Test
    fun dragMapsTheRightToLeftOrderInRtl() {
        compose.setContent {
            var selected by remember { mutableIntStateOf(0) }
            HadithlyTheme {
                androidx.compose.runtime.CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                    Box(Modifier.fillMaxWidth()) {
                        SavedFilterBar(selected, { selected = it }, "saved.filter", Modifier.testTag("saved.filters"))
                    }
                }
            }
        }

        compose.onNodeWithTag("saved.filter.all").assertIsSelected()
        val dockSize = compose.onNodeWithTag("saved.filters").fetchSemanticsNode().size
        compose.onNodeWithTag("saved.filters").performTouchInput {
            swipe(
                start = Offset(dockSize.width * 0.94f, dockSize.height / 2f),
                end = Offset(dockSize.width * 0.06f, dockSize.height / 2f),
                durationMillis = 500,
            )
        }
        compose.onNodeWithTag("saved.filter.notes").assertIsSelected()
        compose.onNodeWithTag("saved.filter.all").assertIsNotSelected()
    }

    @Test
    fun largeArabicDragSelectsTheRenderedRowAndDirectTapsStillWork() {
        compose.setContent {
            var selected by remember { mutableIntStateOf(0) }
            LocalizedPreview(ReaderTheme.DARK, locale = "ar") {
                val context = LocalContext.current
                val configuration = LocalConfiguration.current
                val scaleTwo = remember(context, configuration) {
                    val config = Configuration(configuration).apply {
                        fontScale = 2f
                    }
                    Density(context.createConfigurationContext(config))
                }
                CompositionLocalProvider(LocalDensity provides scaleTwo) {
                    SavedFilterBar(
                        selected,
                        { selected = it },
                        "saved.filter",
                        Modifier.testTag("saved.filters")
                    )
                }
            }
        }

        val filters = mapOf(
            "all" to "الكل",
            "bookmarks" to "الإشارات المرجعية",
            "favorites" to "المفضلة",
            "notes" to "الملاحظات"
        )
        filters.forEach { (tag, label) ->
            compose.onNodeWithTag("saved.filter.$tag")
                .assertIsDisplayed()
                .assert(hasText(label))
            val layouts = mutableListOf<TextLayoutResult>()
            compose.onNodeWithText(label, useUnmergedTree = true)
                .performSemanticsAction(SemanticsActions.GetTextLayoutResult) { it(layouts) }
            val layout = layouts.single()
            assertTrue(
                "Full Arabic label must fit: $label",
                !layout.didOverflowHeight && !layout.multiParagraph.didExceedMaxLines &&
                    layout.getLineEnd(layout.lineCount - 1, visibleEnd = true) == label.length
            )
        }

        val dock = compose.onNodeWithTag("saved.filters")
        val dockOrigin = dock.fetchSemanticsNode().boundsInRoot.topLeft
        fun center(tag: String): Offset {
            val bounds = compose.onNodeWithTag("saved.filter.$tag")
                .fetchSemanticsNode().boundsInRoot
            return bounds.center - dockOrigin
        }
        val all = center("all")
        val bookmarks = center("bookmarks")
        val favorites = center("favorites")
        val notes = center("notes")
        assertTrue(all.x > bookmarks.x && favorites.x > notes.x)
        assertTrue(all.y < favorites.y && bookmarks.y < notes.y)

        dock.performTouchInput { swipe(all, bookmarks, durationMillis = 500) }
        compose.onNodeWithTag("saved.filter.bookmarks").assertIsSelected()
        compose.onNodeWithTag("saved.filter.notes").assertIsNotSelected()

        dock.performTouchInput { swipe(favorites, notes, durationMillis = 500) }
        compose.onNodeWithTag("saved.filter.notes").assertIsSelected()
        dock.performTouchInput { click(favorites) }
        compose.onNodeWithTag("saved.filter.favorites").assertIsSelected()
        compose.onNodeWithTag("saved.filter.all").performClick().assertIsSelected()
    }
}
