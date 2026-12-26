package com.hadithly.app.features.main

import com.hadithly.app.core.data.LibrarySyncSession
import org.junit.Assert.assertEquals
import org.junit.Test

class HomePlusOfferTest {
    private val a = LibrarySyncSession("session-a", "account-a")
    private val b = LibrarySyncSession("session-b", "account-b")

    @Test fun exactFreeOwnerOpensGeneralOfferOnly() {
        assertEquals(HomePlusRoute.Offer, homePlusRoute(a, a, "free", false, false, false))
        assertEquals(HomePlusRoute.Manage, homePlusRoute(a, a, "free", true, false, false))
        assertEquals(HomePlusRoute.Manage, homePlusRoute(a, a, "trial", false, false, false))
        assertEquals(HomePlusRoute.Manage, homePlusRoute(a, a, "pro", true, false, false))
        assertEquals(HomePlusRoute.Wait, homePlusRoute(a, a, null, false, false, false))
        assertEquals(HomePlusRoute.Manage, homePlusRoute(a, a, null, false, false, true))
        assertEquals(HomePlusRoute.Manage, homePlusRoute(a, a, null, false, true, false))
    }

    @Test fun lateOrReplacedSessionCannotEnterOffer() {
        assertEquals(HomePlusRoute.Close, homePlusRoute(a, b, "free", false, false, false))
        assertEquals(HomePlusRoute.Close, homePlusRoute(a, null, "free", false, false, false))
        assertEquals(
            HomePlusRoute.Close,
            homePlusRoute(a, a.copy(id = "new-session"), "free", false, false, false)
        )
    }
}
