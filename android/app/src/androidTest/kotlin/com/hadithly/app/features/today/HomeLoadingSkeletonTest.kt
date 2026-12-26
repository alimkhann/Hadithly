package com.hadithly.app.features.today

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.width
import androidx.compose.material3.Text
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.AbsoluteAlignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.theme.HadithlyTheme
import com.hadithly.app.core.theme.SkeletonLines
import com.hadithly.app.features.saved.SavedRowsSkeleton
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test

class HomeLoadingSkeletonTest {
    @get:Rule val compose = createComposeRule()

    @Test fun physicalParagraphDirectionDoesNotDependOnAppDirection() {
        compose.setContent {
            HadithlyTheme(ReaderTheme.DARK) {
                CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                    Column(Modifier.width(240.dp)) {
                        SkeletonLines(
                            listOf(.5f),
                            12.dp,
                            0.dp,
                            null,
                            alignment = AbsoluteAlignment.Left,
                            tag = "latin"
                        )
                        SkeletonLines(
                            listOf(.5f),
                            12.dp,
                            0.dp,
                            null,
                            alignment = AbsoluteAlignment.Right,
                            tag = "arabic"
                        )
                    }
                }
            }
        }
        fun bounds(tag: String) = compose.onNodeWithTag(tag).fetchSemanticsNode().boundsInRoot
        assertEquals(bounds("latin").left, bounds("latin.0").left, 1.5f)
        assertEquals(bounds("arabic").right, bounds("arabic.0").right, 1.5f)
    }

    @Test fun readingSkeletonReservesTheSameHeightAsStartAndContinueInBothDirections() {
        val presentation = mutableStateOf(0)
        val direction = mutableStateOf(LayoutDirection.Ltr)
        compose.setContent {
            HadithlyTheme(ReaderTheme.DARK) {
                CompositionLocalProvider(LocalLayoutDirection provides direction.value) {
                    Column(Modifier.width(360.dp)) {
                        when (presentation.value) {
                            0 -> HomeReadingCarouselSkeleton()
                            1 -> HomeReadingCarousel(
                                "Start reading",
                                homeStartCollections.map { (slug, name) ->
                                    HomeReadingCard(slug, name, "start.$slug")
                                }
                            )
                            else -> HomeReadingCarousel(
                                "Continue reading",
                                listOf(
                                    HomeReadingCard(
                                        "bukhari",
                                        "Sahih al-Bukhari",
                                        "continue.bukhari",
                                        reference = "Hadith 15"
                                    )
                                )
                            )
                        }
                        Text("Next section", Modifier.testTag("nextSection"))
                    }
                }
            }
        }
        for (dir in listOf(LayoutDirection.Ltr, LayoutDirection.Rtl)) {
            compose.runOnIdle {
                direction.value = dir
                presentation.value = 0
            }
            val before = compose.onNodeWithTag("nextSection").fetchSemanticsNode().boundsInRoot.top
            for (state in 1..2) {
                compose.runOnIdle { presentation.value = state }
                val after = compose.onNodeWithTag(
                    "nextSection"
                ).fetchSemanticsNode().boundsInRoot.top
                assertEquals(before, after, 1.5f)
            }
        }
    }

    @Test fun readingHistoryAndSavedUseTheirOwnPlaceholders() {
        compose.setContent {
            HadithlyTheme(ReaderTheme.DARK) {
                Column {
                    HomeReadingCarouselSkeleton()
                    SavedRowsSkeleton()
                }
            }
        }
        compose.onNodeWithTag("today.readingCarouselLoading").assertIsDisplayed()
        compose.onNodeWithTag("saved.rowsLoading").assertIsDisplayed()
    }
}
