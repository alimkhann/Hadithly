package com.hadithly.app.core.theme

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ColdProcessLaunchTest {
    @Test fun claimIsOneShotEvenIfActivityIsRecreated() {
        val process = ColdProcessLaunch()
        assertTrue(process.claim())
        assertFalse(process.claim())
        assertFalse(process.claim())
        assertTrue(ColdProcessLaunch().claim())
    }

    @Test fun onlyGenuineUnreadyColdEntryUsesWordmark() {
        assertTrue(
            ColdProcessLaunch.needsWordmark(cold = true, skip = false, localAuthReady = false)
        )
        assertFalse(
            ColdProcessLaunch.needsWordmark(cold = true, skip = false, localAuthReady = true)
        )
        assertFalse(
            ColdProcessLaunch.needsWordmark(cold = true, skip = true, localAuthReady = false)
        )
        assertFalse(
            ColdProcessLaunch.needsWordmark(cold = false, skip = false, localAuthReady = false)
        )
        assertTrue(ColdProcessLaunch.MAX_WAIT_MS <= 1_000)
    }
}
