package com.hadithly.app.features.today

import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeLeft
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.theme.HadithlyTheme
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test

class HomeReadingCarouselTest {
    @get:Rule val compose = createComposeRule()

    @Test fun startsCenteredOnBukhariThenSnapsAcrossThreeRealCollectionChoices() {
        val opened = mutableListOf<String>()
        compose.setContent {
            HadithlyTheme(ReaderTheme.DARK) {
                HomeReadingCarousel(
                    "Start reading",
                    homeStartCollections.map { (slug, name) ->
                        HomeReadingCard(slug, name, "start.$slug", onOpen = { opened += slug })
                    }
                )
            }
        }
        compose.onNodeWithText("Start reading").assertIsDisplayed()
        for (slug in listOf("bukhari", "muslim", "abu-dawood", "bukhari")) {
            compose.onNodeWithTag("start.$slug").assertIsDisplayed().performClick()
            if (opened.size <
                4
            ) {
                compose.onNodeWithTag("today.readingCarousel").performTouchInput { swipeLeft() }
            }
        }
        compose.runOnIdle {
            assertEquals(listOf("bukhari", "muslim", "abu-dawood", "bukhari"), opened)
        }
    }
}
