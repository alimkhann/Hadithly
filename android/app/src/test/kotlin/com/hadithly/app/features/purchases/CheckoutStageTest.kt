package com.hadithly.app.features.purchases

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Test

class CheckoutStageTest {
    @Test fun cancelledFailedOrUnverifiedCompletionReturnsToPlans() {
        assertEquals(
            CheckoutStage.Plans,
            checkoutStage(CheckoutStage.Plans, false, false, false, false)
        )
        assertEquals(
            CheckoutStage.Plans,
            checkoutStage(CheckoutStage.Plans, false, false, false, true)
        )
        assertEquals(
            CheckoutStage.Plans,
            checkoutStage(CheckoutStage.Plans, false, true, true, false)
        )
    }

    @Test fun welcomeClosesToOriginOnlyVerifiedRealPurchaseCanUnlock() {
        assertEquals(
            CheckoutCompletion.ClosePreview,
            checkoutCompletion(CheckoutStage.PreviewWelcome, false, false)
        )
        assertEquals(
            CheckoutCompletion.ClosePreview,
            checkoutCompletion(CheckoutStage.PreviewWelcome, true, false)
        )
        assertEquals(
            CheckoutCompletion.None,
            checkoutCompletion(CheckoutStage.Welcome, false, false)
        )
        assertEquals(
            CheckoutCompletion.UnlockAndClose,
            checkoutCompletion(CheckoutStage.Welcome, true, false)
        )
        assertEquals(CheckoutCompletion.None, checkoutCompletion(CheckoutStage.Welcome, true, true))
        assertEquals(
            CheckoutCompletion.None,
            checkoutCompletion(CheckoutStage.PreviewWelcome, false, true)
        )
        assertEquals(
            CheckoutCompletion.None,
            checkoutCompletion(CheckoutStage.Confirming, true, false)
        )
    }

    @Test fun purchaseWaitsForVerifiedBackendWelcomeAndPreviewIsSeparate() {
        assertEquals(
            CheckoutStage.ContactingStore,
            checkoutStage(CheckoutStage.Plans, false, true, false, false)
        )
        assertEquals(
            CheckoutStage.Confirming,
            checkoutStage(CheckoutStage.Plans, false, true, false, true)
        )
        assertEquals(
            CheckoutStage.Welcome,
            checkoutStage(CheckoutStage.Plans, true, false, false, false)
        )
        assertEquals(
            CheckoutStage.PreviewWelcome,
            checkoutStage(CheckoutStage.PreviewWelcome, false, false, false, false)
        )
        assertFalse(CheckoutStage.PreviewWelcome == CheckoutStage.Welcome)
    }
}
