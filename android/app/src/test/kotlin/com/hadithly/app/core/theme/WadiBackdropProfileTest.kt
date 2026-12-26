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
    fun readerInheritsSceneAndVisibilityButNotTheAppsDimming() {
        val app = Scenery(WadiScene.PETRA, false, .1f)
        val reader = Scenery(WadiScene.MUSANDAM, true, DEFAULT_READER_DIM)
        assertEquals(Scenery(WadiScene.PETRA, false, .35f), readerScenery(app, reader, false))
        assertEquals(
            Scenery(WadiScene.PETRA, false, 0f),
            readerScenery(app, reader.copy(dim = 0f), false)
        )
        val explicitlyDimmed = reader.copy(dim = .6f)
        val changedApp = app.copy(scene = WadiScene.WADI_RUM, visible = true, dim = .9f)
        assertEquals(
            Scenery(WadiScene.WADI_RUM, true, .6f),
            readerScenery(changedApp, explicitlyDimmed, false)
        )
        assertEquals(explicitlyDimmed, readerScenery(changedApp, explicitlyDimmed, true))
        assertEquals(reader, readerScenery(app, reader, true))
        assertEquals(
            reader.copy(scene = WadiScene.SINAI),
            readerScenery(app, reader, true, WadiScene.SINAI)
        )
    }

    @Test
    fun readerUsesDarkerDashboardHeaderAndAppliesDimmingOnce() {
        assertEquals(900f, WadiBackdropProfile.Welcome.height(900f), .0001f)
        assertEquals(504f, WadiBackdropProfile.Reader.height(900f), .0001f)
        assertEquals(.60f, WadiBackdropProfile.Welcome.visibility(0f, 0f), .0001f)
        assertEquals(.86f * .8f, WadiBackdropProfile.Welcome.visibility(.44f, .2f), .0001f)
        assertEquals(.52f * .5f, WadiBackdropProfile.Reader.visibility(.27f, .5f), .0001f)
        assertEquals(0f, WadiBackdropProfile.Reader.visibility(1f, 0f), .0001f)
        assertEquals(0f, WadiBackdropProfile.Flat.visibility(0f, 0f), .0001f)
    }

    @Test
    fun readerSceneryMovesOffscreenAndReturnsWithActualPageDepth() {
        assertEquals(134.4f, readerScenicPose(0f, 448f).overscan, .0001f)
        assertEquals(0f, readerScenicPose(0f, 448f).translation, .0001f)
        val moved = readerScenicPose(100f, 448f)
        assertEquals(-48f, moved.translation, .0001f)
        assertEquals(0f, moved.headerTranslation, .0001f)
        assertEquals(134.4f, moved.overscan, .0001f)
        val past = readerScenicPose(1000f, 448f)
        assertEquals(-134.4f, past.translation, .0001f)
        assertEquals(moved.overscan, past.overscan, .0001f)
        assertEquals(-448f, past.headerTranslation, .0001f)
        val partway = readerScenicPose(600f, 448f)
        org.junit.Assert.assertTrue(partway.headerTranslation in -447f..-1f)
        val offset = ReaderScenicOffset()
        assertEquals(60f, offset.measure(0, 60f, listOf(0 to 100f, 1 to 500f)), .0001f)
        assertEquals(145f, offset.measure(1, 45f, listOf(1 to 500f)), .0001f)
        assertEquals(600f, offset.measure(2, 0f, listOf(2 to 90f)), .0001f)
        assertEquals(1400f, ReaderScenicOffset().measure(2, 20f, listOf(2 to 90f)), .0001f)
        assertEquals(0f, offset.measure(0, 0f, listOf(0 to 100f)), .0001f)
        assertEquals(1400f, offset.measure(0, 2000f, listOf(0 to 5000f)), .0001f)
        assertEquals(1400f, offset.measure(0, 1950f, listOf(0 to 5000f)), .0001f)
        assertEquals(600f, offset.measure(0, 600f, listOf(0 to 5000f)), .0001f)
        assertEquals(
            partway.headerTranslation,
            readerScenicPose(600f, 448f).headerTranslation,
            .0001f
        )
    }
}
