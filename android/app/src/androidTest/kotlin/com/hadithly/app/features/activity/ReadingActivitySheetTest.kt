package com.hadithly.app.features.activity

import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.test.platform.app.InstrumentationRegistry
import android.view.KeyEvent
import com.hadithly.app.core.theme.HadithlyTheme
import java.nio.file.Files
import java.time.ZoneOffset
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test

class ReadingActivitySheetTest {
    @get:Rule val compose = createComposeRule()

    @Test
    fun guestStatisticsKeepsTrackingAndResetControls() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val root = Files.createTempDirectory(context.cacheDir.toPath(), "guest-goal-").toFile()
        val now = { ReadingMoment(0, 0, ZoneOffset.UTC) }
        val coordinator = GuestReadingCoordinator(ReadingActivity(root, now)) { true }
        val host = GuestReadingHost(coordinator, requiresTopResume = false)
        val scope = Any()
        try {
            val guest = compose.runOnIdle {
                host.attach(scope)
                host.resumed(true)
                checkNotNull(host.access)
            }
            compose.setContent {
                HadithlyTheme {
                    ReadingActivitySheet(
                        progress = guest.progress,
                        storageUnavailable = guest.storageUnavailable,
                        optOutPending = guest.optOutPending,
                        resetPending = guest.resetPending,
                        onTracking = guest::setTracking,
                        onReset = guest::reset,
                        onDismiss = {}
                    )
                }
            }

            val tracking = compose.onNodeWithTag("activity.tracking")
            compose.onNodeWithTag("activity.basicSummary").assertIsDisplayed()
            compose.onNodeWithTag("activity.editGoal").assertDoesNotExist()
            tracking.performScrollTo().assertIsOff()
            compose.runOnIdle { assertNull(guest.progress.goal) }
            tracking.performClick()
            tracking.performScrollTo().assertIsOn()
            // A disposable ledger goal represents the independent Home goal editor.
            compose.runOnIdle { assertEquals(true, guest.setGoal(ReadingGoal(5, 127))) }

            compose.onNodeWithTag("activity.reset").performScrollTo().performClick()
            compose.onNodeWithTag("floatingSheet.surface").assertIsDisplayed()
            compose.onNodeWithTag("activity.reset.confirm").assertIsDisplayed()
            InstrumentationRegistry.getInstrumentation().sendKeyDownUpSync(KeyEvent.KEYCODE_BACK)
            compose.onNodeWithTag("activity.reset.confirm").assertDoesNotExist()
            compose.onNodeWithTag("floatingSheet.surface").assertIsDisplayed()
            compose.onNodeWithTag("activity.reset").performScrollTo().performClick()
            compose.onNodeWithTag("activity.reset.cancel").performClick()
            tracking.performScrollTo().assertIsOn()
            compose.runOnIdle { assertEquals(ReadingGoal(5, 127), guest.progress.goal) }

            tracking.performClick()
            tracking.performScrollTo().assertIsOff()
            compose.runOnIdle {
                val reopened = ReadingActivity(root, now).apply { bind(null) }
                assertFalse(reopened.storageUnavailable)
                assertFalse(reopened.progress.trackingEnabled)
                assertNull(reopened.progress.goal)
            }
        } finally {
            compose.runOnIdle { host.detach(scope) }
            root.deleteRecursively()
        }
    }
}
