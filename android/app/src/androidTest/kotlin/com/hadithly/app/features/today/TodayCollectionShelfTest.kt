package com.hadithly.app.features.today

import android.content.res.Configuration
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.widthIn
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performScrollToIndex
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.hadithly.app.core.data.CollectionProgressSummary
import com.hadithly.app.core.data.Collections
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.theme.HadithlyTheme
import java.util.Locale
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class TodayCollectionShelfTest {
    @get:Rule val compose = createComposeRule()

    @Test fun shelfShowsTheReportedProgressState() {
        val states = mapOf(
            "completed" to "Complete",
            "stale" to "Position unavailable",
            "unavailable" to "Progress unavailable",
            "unopened" to "Not started"
        )
        val summaries = Collections.all.zip(states.keys).associate { (collection, state) ->
            val slug = collection.first
            val total = if (state == "unavailable") null else 100.0
            val ordinal = if (state == "completed") total else null
            slug to CollectionProgressSummary(slug, state, total, ordinal)
        }
        compose.setContent {
            val configuration = Configuration(LocalConfiguration.current).apply {
                setLocale(Locale.ENGLISH)
            }
            val resources = LocalContext.current.createConfigurationContext(configuration).resources
            CompositionLocalProvider(LocalResources provides resources) {
                HadithlyTheme(ReaderTheme.LIGHT) {
                    TodayCollectionShelf(emptyList(), summaries, false) {}
                }
            }
        }

        for ((index, entry) in states.entries.withIndex()) {
            val slug = Collections.all[index].first
            compose.onNodeWithTag("today.library.shelf").performScrollToIndex(index)
            compose.onNode(
                hasText(entry.value) and hasAnyAncestor(hasTestTag("today.library.progress.$slug")),
                useUnmergedTree = true
            ).assertIsDisplayed()
        }
    }

    @Test fun naturalCoversFitTheNativeArtworkSlotAndTheLastTileOpens() {
        val opens = mutableListOf<String>()
        compose.setContent {
            HadithlyTheme(ReaderTheme.LIGHT) {
                TodayCollectionShelf(emptyList(), Summaries, false) { opens.add(it.slug) }
            }
        }

        assertFirstTwoTracksAlign()
        for ((index, collection) in Collections.all.withIndex()) {
            compose.onNodeWithTag("today.library.shelf").performScrollToIndex(index)
            val slug = collection.first
            assertUncroppedFrameAndAlignedCaption(slug)
        }

        val last = Collections.all.last().first
        compose.onNodeWithTag("today.library.$last").assertIsDisplayed().performTouchInput {
            click()
        }
        compose.runOnIdle { assertEquals(listOf(last), opens) }
    }

    @Test fun twoXCompactRtlKeepsUncutNamesAndAlignsProgressUnderDifferentWraps() {
        compose.setContent {
            CompositionLocalProvider(
                LocalDensity provides Density(LocalDensity.current.density, 2f),
                LocalLayoutDirection provides LayoutDirection.Rtl
            ) {
                HadithlyTheme(ReaderTheme.LIGHT) {
                    Box(Modifier.widthIn(max = 330.dp)) {
                        TodayCollectionShelf(emptyList(), Summaries, false) {}
                    }
                }
            }
        }

        assertTrue(cover("bukhari").left > cover("muslim").left)
        assertFirstTwoTracksAlign()
        for ((index, collection) in Collections.all.withIndex()) {
            compose.onNodeWithTag("today.library.shelf").performScrollToIndex(index)
            assertUncroppedFrameAndAlignedCaption(collection.first)
            val layouts = mutableListOf<TextLayoutResult>()
            compose.onNodeWithTag("collection.name.${index + 1}", useUnmergedTree = true)
                .performSemanticsAction(SemanticsActions.GetTextLayoutResult) { it(layouts) }
            val title = layouts.single()
            assertFalse(title.multiParagraph.didExceedMaxLines)
            assertEquals(
                collection.second.length,
                title.getLineEnd(title.lineCount - 1, visibleEnd = true)
            )
        }
    }

    private fun assertFirstTwoTracksAlign() {
        assertEquals(cover("bukhari").top, cover("muslim").top, 1f)
        assertEquals(cover("bukhari").bottom, cover("muslim").bottom, 1f)
        assertEquals(progress("bukhari").top, progress("muslim").top, 1f)
        assertEquals(titleNumber(1).top, titleNumber(2).top, 1f)
    }

    private fun assertUncroppedFrameAndAlignedCaption(slug: String) {
        val art = cover(slug)
        val rail = progress(slug)
        assertTrue(art.width > 0f)
        assertEquals(art.width * 1.5f, art.height, 1.5f)
        val slot = with(compose.density) { 126.dp.toPx() }
        val artHeight = with(compose.density) { 164.dp.toPx() }
        assertEquals(artHeight, art.height, 1.5f)
        assertTrue(art.left >= rail.left && art.right <= rail.right)
        val artCenterFromStart = minOf(
            art.center.x - rail.left,
            rail.right - art.center.x
        )
        assertEquals(slot / 2f, artCenterFromStart, 1.5f)
        assertTrue(rail.top > art.bottom)
    }

    private fun cover(slug: String) = bounds("today.library.cover.$slug")

    private fun progress(slug: String) = bounds("today.library.progress.$slug")

    private fun titleNumber(position: Int) = bounds("collection.number.$position")

    private fun bounds(tag: String): Rect =
        compose.onNodeWithTag(tag, useUnmergedTree = true).fetchSemanticsNode().boundsInRoot

    private companion object {
        val Summaries = mapOf(
            "bukhari" to CollectionProgressSummary("bukhari", "in_progress", 7563.0, 4321.0)
        )
    }
}
