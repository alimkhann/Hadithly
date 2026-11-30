package com.hadithly.app.features.settings

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.test.platform.app.InstrumentationRegistry
import com.hadithly.app.HadithlyApplication
import com.hadithly.app.MainActivity
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import java.io.File
import kotlin.math.abs

class SettingsScrollRestorationTest {
    @get:Rule val compose = createAndroidComposeRule<MainActivity>()

    @Test fun nestedBackPreservesRootScroll() {
        val app = prepareGuest()
        val row = compose.onNodeWithTag("settings.row.privacyAndData")
        compose.onNodeWithTag("tabs.settings").performClick().assertIsSelected()
        val viewport = compose.onNode(hasScrollAction())
        viewport.performTouchInput { swipe(Offset(center.x, bottom - 70f), Offset(center.x, top + 70f), 500) }
        row.performScrollTo().assertIsDisplayed()
        val y = row.fetchSemanticsNode().boundsInRoot.top
        capture("settings-before-child")
        row.performClick()
        val back = compose.onNodeWithContentDescription("Back")
        back.assertIsDisplayed()
        capture("settings-child")
        compose.runOnUiThread { compose.activity.onBackPressedDispatcher.onBackPressed() }
        capture("settings-after-back")
        val returned = row.fetchSemanticsNode().boundsInRoot
        assertTrue("Privacy row moved from y=$y to y=${returned.top}", abs(returned.top - y) <= 3f)
        assertFalse(app.isSignedIn())
    }

    private fun prepareGuest(): HadithlyApplication {
        val app = compose.activity.application as HadithlyApplication
        assertFalse(app.isSignedIn())
        compose.runOnIdle {
            app.settings.setOnboardingCompleted(true)
            app.preferences.setUILocale("en")
        }
        return app
    }

    private fun capture(name: String) {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val file = File(instrumentation.targetContext.getExternalFilesDir(null), "dot-ui-$name.png")
        val image = compose.onRoot().captureToImage().asAndroidBitmap()
        file.outputStream().use { image.compress(android.graphics.Bitmap.CompressFormat.PNG, 100, it) }
        instrumentation.uiAutomation.executeShellCommand("cp ${file.absolutePath} /data/local/tmp/${file.name}").use {
            java.io.FileInputStream(it.fileDescriptor).use { input -> input.readBytes() }
        }
    }
}
