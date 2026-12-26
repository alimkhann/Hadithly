package com.hadithly.app.core.theme

import org.junit.Assert.assertEquals
import org.junit.Test

class WadiBackdropProfileTest {
    @Test
    fun dashboardCropsToAFadingHeaderAndNeverFillsTheDocument() {
        assertEquals(504f, WadiBackdropProfile.Home.height(900f), .0001f)
        assertEquals(640f, WadiBackdropProfile.Home.height(1_800f), .0001f)
        assertEquals(.64f, WadiBackdropProfile.Home.visibility(.44f, 0f), .0001f)
        assertEquals(.64f * .33f, WadiBackdropProfile.Home.visibility(.83f, 0f), .0001f)
        assertEquals(0f, WadiBackdropProfile.Home.visibility(1f, 0f), .0001f)
    }

    @Test
    fun dashboardProfilesHaveIdenticalFramingAndScrollTravelIsBounded() {
        assertEquals(
            WadiBackdropProfile.Home.height(900f),
            WadiBackdropProfile.Library.height(900f),
            .0001f
        )
        assertEquals(WadiBackdropProfile.Home.stops, WadiBackdropProfile.Library.stops)
        assertEquals(18f, scenicParallax(0f, 1000f), .0001f)
        assertEquals(-18f, scenicParallax(0f, -1000f), .0001f)
        assertEquals(-8f, scenicParallax(-18f, 100f), .0001f)
        assertEquals(5f, scenicParallax(0f, 50f), .0001f)
    }

    @Test
    fun welcomeAndSeparateReaderUseFullHeightAndApplyDimmingOnce() {
        assertEquals(900f, WadiBackdropProfile.Welcome.height(900f), .0001f)
        assertEquals(900f, WadiBackdropProfile.Reader.height(900f), .0001f)
        assertEquals(.60f, WadiBackdropProfile.Welcome.visibility(0f, 0f), .0001f)
        assertEquals(.86f * .8f, WadiBackdropProfile.Welcome.visibility(.44f, .2f), .0001f)
        assertEquals(.32f * .5f, WadiBackdropProfile.Reader.visibility(.27f, .5f), .0001f)
        assertEquals(.48f, WadiBackdropProfile.Reader.visibility(1f, 0f), .0001f)
        assertEquals(0f, WadiBackdropProfile.Flat.visibility(0f, 0f), .0001f)
    }
}
