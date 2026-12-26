package com.hadithly.app

import com.hadithly.app.core.theme.OnboardingGlassLayer
import com.hadithly.app.core.theme.capturesOnboardingScene
import com.hadithly.app.core.theme.onboardingGlassFrostMatrix
import com.hadithly.app.core.theme.supportsOnboardingBackdrop
import com.hadithly.app.core.theme.supportsMaterialGlassPreview
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class OnboardingGlassCapabilityTest {
    @Test
    fun onlyModernHardwareAllowsBackdropCapture() {
        assertFalse(supportsOnboardingBackdrop(26, true, false, false, false))
        assertFalse(supportsOnboardingBackdrop(30, true, false, false, false))
        assertTrue(supportsOnboardingBackdrop(31, true, false, false, false))
        assertTrue(supportsOnboardingBackdrop(36, true, false, false, false))
        assertFalse(supportsOnboardingBackdrop(36, false, false, false, false))
    }

    @Test
    fun eachResourceOrAccessibilityConstraintDisablesCapture() {
        assertFalse(supportsOnboardingBackdrop(36, true, true, false, false))
        assertFalse(supportsOnboardingBackdrop(36, true, false, true, false))
        assertFalse(supportsOnboardingBackdrop(36, true, false, false, true))
        assertFalse(supportsOnboardingBackdrop(36, true, false, false, false, thermalSevere = true))
    }

    @Test
    fun richGlassIsLimitedToCapableLocalPreview() {
        assertFalse(supportsMaterialGlassPreview(33, 512, true))
        assertFalse(supportsMaterialGlassPreview(34, 128, true))
        assertFalse(supportsMaterialGlassPreview(36, 512, false))
        assertTrue(supportsMaterialGlassPreview(34, 192, true))
        assertTrue(supportsMaterialGlassPreview(36, 512, true))
    }

    @Test
    fun frostRemovesExcessChromaButPreservesBackdropAndAlpha() {
        fun rgb(matrix: FloatArray, r: Float, g: Float, b: Float) =
            (0..2).map { channel ->
                val i = channel * 5
                matrix[i] * r + matrix[i + 1] * g + matrix[i + 2] * b + matrix[i + 4]
            }
        for (dark in listOf(true, false)) {
            val matrix = onboardingGlassFrostMatrix(dark)
            val warm = rgb(matrix, 160f, 100f, 50f)
            assertEquals(110f * .52f * .82f, warm.first() - warm.last(), .01f)
            val low = rgb(matrix, 40f, 40f, 40f)
            val high = rgb(matrix, 160f, 160f, 160f)
            assertEquals(low.first(), low.last(), .01f)
            assertEquals(120f * .82f, high.first() - low.first(), .01f)
            assertEquals(listOf(0f, 0f, 0f, 1f, 0f), matrix.slice(15..19))
        }
    }

    @Test
    fun embeddedGlassNeverRecapturesSceneBehindParent() {
        assertTrue(capturesOnboardingScene(OnboardingGlassLayer.Scene, true))
        assertFalse(capturesOnboardingScene(OnboardingGlassLayer.Scene, false))
        assertFalse(capturesOnboardingScene(OnboardingGlassLayer.Embedded, true))
        assertFalse(capturesOnboardingScene(OnboardingGlassLayer.Embedded, false))
    }
}
