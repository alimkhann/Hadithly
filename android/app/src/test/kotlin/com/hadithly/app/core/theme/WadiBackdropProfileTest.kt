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
    fun rootTransitionPreservesExactEndpointsAndInterpolatesWithoutOvershooting() {
        assertEquals(504f, rootSceneryHeight(900f, 0f), .0001f)
        assertEquals(477f, rootSceneryHeight(900f, .5f), .0001f)
        assertEquals(450f, rootSceneryHeight(900f, 1f), .0001f)
        assertEquals(640f, rootSceneryHeight(1800f, .5f), .0001f)
        assertEquals(.64f, rootSceneryStops(0f, 0f).first().second, .0001f)
        assertEquals(.60f, rootSceneryStops(.5f, 0f).first().second, .0001f)
        assertEquals(.56f, rootSceneryStops(1f, 0f).first().second, .0001f)
        assertEquals(.56f * .33f * .8f, rootSceneryStops(1f, .2f)[3].second, .0001f)
        assertEquals(0f, rootSceneryStops(.5f, 0f).last().second, .0001f)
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
