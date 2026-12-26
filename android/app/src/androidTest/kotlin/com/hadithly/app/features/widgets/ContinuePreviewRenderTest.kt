package com.hadithly.app.features.widgets

import androidx.compose.foundation.layout.size
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.unit.dp
import com.hadithly.app.captureAcceptance
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.theme.LocalizedPreview
import com.hadithly.app.core.theme.Scenery
import com.hadithly.app.core.widgets.WidgetCopy
import com.hadithly.app.features.settings.WidgetGalleryPreview
import org.junit.Rule
import org.junit.Test

class ContinuePreviewRenderTest {
    @get:Rule val compose = createComposeRule()

    @Test fun actualContinuePreviewOnlyShowsGenericResumeInCompactSize() {
        val size = mutableIntStateOf(0)
        val scenery = Scenery(visible = false)
        val title = WidgetCopy.text(WidgetCopy.Key.continueTitle, "en")
        val duplicate = WidgetCopy.text(WidgetCopy.Key.continueResume, "en")
        val reference = "Fixture collection 10"
        compose.setContent {
            LocalizedPreview(ReaderTheme.DARK, "en") {
                WidgetGalleryPreview(
                    index = 1,
                    title = title,
                    daily = null,
                    reference = reference,
                    excerpt = null,
                    reading = null,
                    palette = sceneryWidgetPalette(scenery),
                    scenery = scenery,
                    uiLocale = "en",
                    wide = size.intValue > 0,
                    large = size.intValue == 2,
                    modifier = Modifier.size(
                        if (size.intValue == 0) 170.dp else 290.dp,
                        when (size.intValue) {
                            0 -> 110.dp
                            1 -> 160.dp
                            else -> 250.dp
                        }
                    )
                )
            }
        }
        compose.onNodeWithText(duplicate).assertIsDisplayed()
        for (variant in 1..2) {
            compose.runOnIdle { size.intValue = variant }
            compose.onNodeWithText(title).assertIsDisplayed()
            compose.onNodeWithText(reference).assertIsDisplayed()
            compose.onNodeWithText(duplicate).assertDoesNotExist()
            captureAcceptance("continue-preview-$variant")
        }
    }
}
