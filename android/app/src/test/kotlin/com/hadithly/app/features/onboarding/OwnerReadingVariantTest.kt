package com.hadithly.app.features.onboarding

import com.hadithly.app.BuildConfig
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Test

class OwnerReadingVariantTest {
    @Test fun onlyOwnerDebugVariantCanUseThePinnedReading() {
        val owner = BuildConfig.DEBUG && !BuildConfig.AUTOMATION
        assertEquals(owner, OwnerReadingPreview.available("ru"))
        assertEquals(owner, OwnerReadingPreview.available("ar"))
        assertFalse(OwnerReadingPreview.available("not-a-locale"))
        // No network is used by this test; non-owner variants have no cache implementation.
        if (!owner) {
            assertNull(OwnerReadingPreview.cachedNotification("ru"))
            assertNull(OwnerReadingPreview.cachedNotification("ar"))
        }
    }
}
