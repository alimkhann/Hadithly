package com.hadithly.app.features.library

import android.graphics.Typeface
import android.os.Build
import androidx.compose.runtime.SideEffect
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.text.font.FontWeight
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.theme.LocalizedPreview
import com.hadithly.app.core.theme.chromeTypeface
import org.junit.Assert.assertFalse
import org.junit.Rule
import org.junit.Test

class BookTextureTypographyTest {
    @get:Rule val compose = createComposeRule()

    @Test fun generatedBookLetteringUsesTheChromeTypefaceAtRenderTime() {
        var matchesPlatform = true
        compose.setContent {
            LocalizedPreview(ReaderTheme.LIGHT, "en") {
                val resources = LocalContext.current.resources
                val sora = chromeTypeface(FontWeight.Medium)
                SideEffect {
                    val platform = if (Build.VERSION.SDK_INT >= 28) {
                        Typeface.create(Typeface.DEFAULT, 500, false)
                    } else {
                        Typeface.create("sans-serif-medium", Typeface.NORMAL)
                    }
                    val title = "Sahih al-Bukhari"
                    val appTexture = BookTexture.create(resources, 0, title, 0, sora)
                    val platformTexture = BookTexture.create(resources, 0, title, 0, platform)
                    try {
                        matchesPlatform = appTexture.sameAs(platformTexture)
                    } finally {
                        appTexture.recycle()
                        platformTexture.recycle()
                    }
                }
            }
        }
        compose.runOnIdle { assertFalse(matchesPlatform) }
    }
}
