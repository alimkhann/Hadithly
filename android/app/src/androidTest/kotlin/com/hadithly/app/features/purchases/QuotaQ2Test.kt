package com.hadithly.app.features.purchases

import android.graphics.Bitmap
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.click
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onAllNodesWithText
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipeLeft
import androidx.compose.ui.test.swipeRight
import androidx.compose.ui.test.swipeUp
import androidx.compose.ui.unit.dp
import androidx.test.platform.app.InstrumentationRegistry
import com.hadithly.app.HadithlyApplication
import com.hadithly.app.R
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.purchases.PendingPurchaseStore
import com.hadithly.app.core.purchases.PurchaseManager
import com.hadithly.app.core.theme.HadithlyTheme
import com.hadithly.app.features.activity.localReadingTrendPreviewAllowed
import java.io.File
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class QuotaQ2Test {
    @get:Rule val compose = createComposeRule()
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    @After fun close() {
        scope.cancel()
    }

    @Test fun plateFlipsOnlyOnDeliberateHorizontalGesture() {
        compose.setContent {
            HadithlyTheme {
                Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    HadithlyPlusPlateHero(
                        Modifier.fillMaxWidth().height(222.dp),
                        animateAmbient = false
                    )
                }
            }
        }
        compose.onNodeWithTag("paywall.plate.front").assertIsDisplayed()
        compose.onNodeWithTag("paywall.plate.front").performTouchInput { click(center) }
        compose.onNodeWithTag("paywall.plate.front").assertIsDisplayed()
        compose.onNodeWithTag("paywall.plate.front").performTouchInput { swipeUp() }
        compose.onNodeWithTag("paywall.plate.front").assertIsDisplayed()
        compose.onNodeWithTag("paywall.plate.front").performTouchInput { swipeLeft() }
        compose.waitUntil(5_000) {
            compose.onAllNodesWithTag("paywall.plate.back").fetchSemanticsNodes().isNotEmpty()
        }
        compose.onNodeWithTag("paywall.plate.back").assertIsDisplayed()
        capture("plate-back")
        compose.onNodeWithTag("paywall.plate.back").performTouchInput { swipeRight() }
        compose.waitUntil(5_000) {
            compose.onAllNodesWithTag("paywall.plate.front").fetchSemanticsNodes().isNotEmpty()
        }
        compose.onNodeWithTag("paywall.plate.front").assertIsDisplayed()
        capture("plate-front")
    }

    @Test fun pendingStorePinsOriginalAccountAcrossRelaunchAndFailsClosedOnCorruption() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val preferences = context.getSharedPreferences(
            "q2-pending-test",
            android.content.Context.MODE_PRIVATE
        )
        preferences.edit().clear().commit()
        try {
            val first = PendingPurchaseStore(preferences)
            assertTrue(first.begin("original", "monthly", true))
            val relaunched = PendingPurchaseStore(preferences)
            assertTrue(relaunched.blocks("another"))
            assertFalse(relaunched.begin("another", "monthly", true))
            relaunched.clear("another")
            assertEquals("original", relaunched.pending?.ownerId)
            assertTrue(relaunched.begin("original", null, false))
            assertEquals("monthly", relaunched.pending?.productId)
            assertFalse(relaunched.begin("original", "annual", true))
            relaunched.clear("original")
            assertNull(relaunched.pending)
            preferences.edit().putString("pending.v1", "corrupt").commit()
            assertTrue(relaunched.unreadable)
            assertTrue(relaunched.blocks("original"))
        } finally {
            preferences.edit().clear().commit()
        }
    }

    @Test fun localCheckoutPreviewReturnsOnCancelAndNeverGrantsEntitlement() {
        check(localReadingTrendPreviewAllowed)
        val app =
            InstrumentationRegistry.getInstrumentation()
                .targetContext.applicationContext as HadithlyApplication
        val purchases = app.purchases
        assertFalse(purchases.state.value.configured)
        val before = purchases.state.value
        var unlocked = 0
        var dismissed = 0
        val shown = androidx.compose.runtime.mutableStateOf(true)
        compose.setContent {
            HadithlyTheme {
                if (shown.value) {
                    QuotaPaywallSheet(purchases, {
                        dismissed++
                        shown.value =
                            false
                    }, { unlocked++ })
                }
            }
        }
        compose.onNodeWithTag("paywall.previewPurchase").assertIsDisplayed()
        compose.waitForIdle()
        Thread.sleep(1000)
        capture("checkout-plans")
        // No fake promo handling in a local preview; Play must provide the real plan.
        compose.onNodeWithTag("paywall.redeem").performScrollTo().assertIsNotEnabled()
        compose.onNodeWithTag("paywall.previewPurchase").performClick()
        compose.onNodeWithTag("paywall.checkoutStatus").assertIsDisplayed()
        compose.onNodeWithTag("paywall.previewCancel").assertIsDisplayed()
        capture("checkout-contact")
        compose.onNodeWithTag("paywall.previewCancel").performClick()
        compose.onNodeWithTag("paywall.previewPurchase").assertIsDisplayed()
        // Same plate must reach the middle even after the user has scrolled the plans.
        compose.onNodeWithTag("paywall.quota").performTouchInput { swipeUp() }
        compose.onNodeWithTag("paywall.previewPurchase").performClick()
        compose.onNodeWithTag("paywall.previewSuccess").performClick()
        compose.onNodeWithTag("paywall.welcomeContinue").assertIsDisplayed()
        capture("checkout-welcome")
        compose.onNodeWithTag("paywall.welcomeContinue").performClick()
        compose.onNodeWithTag("paywall.previewPurchase").assertDoesNotExist()
        compose.runOnIdle {
            assertEquals(before.hasProEntitlement, purchases.state.value.hasProEntitlement)
            assertFalse(purchases.state.value.purchasing)
            assertEquals(0, unlocked)
            assertEquals(1, dismissed)
        }
    }

    @Test fun glassCloseStaysFixedOverScrollingPaywall() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val purchases = PurchaseManager(context, "", scope)
        var dismissed = false
        compose.setContent {
            HadithlyTheme { QuotaPaywallSheet(purchases, { dismissed = true }, {}) }
        }
        val close = compose.onNodeWithTag("paywall.close")
        val before = close.fetchSemanticsNode().boundsInRoot
        // Sensor-driven light uses the wall clock; capture its settled state, not entrance.
        Thread.sleep(850)
        capture("paywall-top")
        compose.onNodeWithText(context.getString(R.string.la2_allowance)).performScrollTo()
        compose.onNodeWithTag("paywall.quota").performTouchInput { swipeUp() }
        close.assertIsDisplayed()
        assertEquals(before, close.fetchSemanticsNode().boundsInRoot)
        capture("paywall-scrolled")
        close.performClick()
        compose.runOnIdle { assertTrue(dismissed) }
    }

    private fun capture(name: String) {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        val bitmap = instrumentation.uiAutomation.takeScreenshot() ?: return
        val destination =
            File(instrumentation.targetContext.getExternalFilesDir(null), "paywall-ahead-$name.png")
        destination.outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
        bitmap.recycle()
    }

    @Test fun quotaCopyOwnDevicesAndRestoreFailureKeepReadingAvailable() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val purchases = PurchaseManager(context, "", scope)
        var dismissals = 0
        var unlocks = 0
        compose.setContent {
            HadithlyTheme { QuotaPaywallSheet(purchases, { dismissals++ }, { unlocks++ }) }
        }
        compose.onNodeWithText(
            context.getString(R.string.la2_allowance)
        ).performScrollTo().assertIsDisplayed()
        val format = java.text.NumberFormat.getIntegerInstance(
            context.resources.configuration.locales[0]
        )
        compose.onNodeWithText(format.format(5)).performScrollTo().assertIsDisplayed()
        compose.onNodeWithText(format.format(100)).performScrollTo().assertIsDisplayed()
        compose.onNodeWithTag("paywall.quota").performTouchInput { swipeUp() }
        compose.onNodeWithText(context.getString(R.string.q2_devices))
            .performScrollTo().assertIsDisplayed()
        compose.onNodeWithText("Weekly").assertDoesNotExist()
        assertFalse(purchases.state.value.configured)
        compose.onNodeWithTag(
            "paywall.restore"
        ).performScrollTo().assertIsDisplayed().performClick()
        val message = context.resources.nativeText(
            "Use your original Hadithly account to finish or restore this purchase."
        )
        compose.waitUntil(5_000) {
            compose.onAllNodesWithText(message).fetchSemanticsNodes().isNotEmpty()
        }
        compose.onNodeWithText(message).assertIsDisplayed()
        compose.onNodeWithTag("paywall.close")
            .assertIsDisplayed().performClick()
        compose.runOnIdle {
            assertEquals(1, dismissals)
            assertEquals(0, unlocks)
            assertEquals(
                "Sign in to your original Hadithly account before restoring.",
                purchases.state.value.errorMessage
            )
            assertFalse(purchases.state.value.purchasing)
            assertFalse(purchases.state.value.hasProEntitlement)
        }
    }
}
