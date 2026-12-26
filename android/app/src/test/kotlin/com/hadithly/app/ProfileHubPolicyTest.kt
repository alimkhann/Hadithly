package com.hadithly.app

import com.hadithly.app.features.settings.verifiedMemberMonth
import java.util.Locale
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ProfileHubPolicyTest {
    @Test fun memberMonthRequiresVerifiedPlausibleTimestamp() {
        val now = 1_800_000_000_000L
        assertNull(verifiedMemberMonth(null, Locale.US, now))
        assertNull(verifiedMemberMonth(0L, Locale.US, now))
        assertNull(verifiedMemberMonth(now + 1, Locale.US, now))
        assertEquals("December 2026", verifiedMemberMonth(1_798_000_000_000L, Locale.US, now))
    }
}
