package com.hadithly.app.features.purchases

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.util.Locale

class PaywallPricingTest {
    @Test fun annualChargeRemainsAvailableWithoutAMonthlyEquivalent() {
        assertTrue(PaywallPricing.hasLocalizedAnnualCharge("$24.99"))
        assertNull(PaywallPricing.formatAnnualMonthlyEquivalent(24_990_000, "invalid", Locale.US))
        assertFalse(PaywallPricing.hasLocalizedAnnualCharge(""))
        assertFalse(PaywallPricing.hasLocalizedAnnualCharge(" \n"))
    }

    @Test fun fallbackMonthlyEquivalentUsesAnnualPriceCurrencyAndLocale() {
        assertEquals("$2.08", PaywallPricing.formatAnnualMonthlyEquivalent(24_990_000, "USD", Locale.US))
        assertEquals("2,08 €", PaywallPricing.formatAnnualMonthlyEquivalent(24_990_000, "EUR", Locale.GERMANY))
        assertNull(PaywallPricing.formatAnnualMonthlyEquivalent(24_990_000, "invalid", Locale.US))
    }

    @Test
    fun fallbackUsesTheStoreCurrencyMinorUnitsEvenWithADifferentAppLocale() {
        assertEquals(
            "$2.08",
            PaywallPricing.formatAnnualMonthlyEquivalent(24_990_000, "USD", Locale.JAPAN)
        )
        assertEquals(
            "¥2,083",
            PaywallPricing.formatAnnualMonthlyEquivalent(24_999_999_999, "JPY", Locale.US)
        )
        assertEquals(
            "KWD2.083",
            PaywallPricing.formatAnnualMonthlyEquivalent(24_990_000, "KWD", Locale.US)
        )
        assertNull(PaywallPricing.formatAnnualMonthlyEquivalent(24_990_000, "XXX", Locale.US))
    }

    @Test fun calculatesSavingsFromTheCurrentMonthlyAndAnnualStorePrices() {
        assertEquals(30, PaywallPricing.annualSavingsPercent(2_990_000, "USD", 24_990_000, "USD"))
        assertEquals(17, PaywallPricing.annualSavingsPercent(2_990_000, "USD", 29_880_000, "USD"))
    }

    @Test fun omitsSavingsWhenThereIsNoDiscountOrCurrenciesCannotBeCompared() {
        assertNull(PaywallPricing.annualSavingsPercent(2_990_000, "USD", 35_880_000, "USD"))
        assertNull(PaywallPricing.annualSavingsPercent(2_990_000, "USD", 24_990_000, "EUR"))
        assertNull(PaywallPricing.annualSavingsPercent(0, "USD", 24_990_000, "USD"))
        assertNull(PaywallPricing.annualSavingsPercent(2_990_000, null, 24_990_000, "USD"))
    }
}

class PlateLightMotionTest {
    @org.junit.Test fun touchTracksBothAxesAndReturnsToTiltTarget() {
        val left = PlateLightMotion.touchTarget(0f, 0f, 300f, 150f)
        val right = PlateLightMotion.touchTarget(300f, 150f, 300f, 150f)
        org.junit.Assert.assertEquals(-.98f, left.x, .00001f)
        org.junit.Assert.assertEquals(.98f, right.x, .00001f)
        org.junit.Assert.assertEquals(-.88f, left.y, .00001f)
        org.junit.Assert.assertEquals(.88f, right.y, .00001f)
        var value = right
        repeat(120) { value = PlateLightMotion.approach(value, PlateLightMotion.neutral, 1f / 30f) }
        org.junit.Assert.assertEquals(PlateLightMotion.neutral.x, value.x, .001f)
        org.junit.Assert.assertEquals(PlateLightMotion.neutral.y, value.y, .001f)
    }

    @org.junit.Test fun sweepAndTiltStayBoundedWithoutOvershooting() {
        org.junit.Assert.assertEquals(PlateLightMotion.sweepOrigin, PlateLightMotion.sweep(0f))
        org.junit.Assert.assertEquals(
            PlateLightMotion.neutral.x,
            PlateLightMotion.sweep(1f).x,
            .00001f
        )
        val origin = PlateLightPoint(.1f, -.2f)
        org.junit.Assert.assertEquals(
            PlateLightMotion.neutral,
            PlateLightMotion.target(origin, origin)
        )
        val extreme = PlateLightMotion.target(PlateLightPoint(10f, -10f), PlateLightPoint(0f, 0f))
        org.junit.Assert.assertEquals(.88f, extreme.x, .00001f)
        org.junit.Assert.assertEquals(-.82f, extreme.y, .00001f)
        var current = PlateLightMotion.neutral
        repeat(120) {
            val next = PlateLightMotion.approach(current, extreme, 1f / 30f)
            org.junit.Assert.assertTrue(next.x >= current.x && next.x <= extreme.x)
            current = next
        }
        org.junit.Assert.assertEquals(extreme.x, current.x, .001f)
    }
}

class PaywallOpeningMotionTest {
    @org.junit.Test fun plateLeadsAndRibbonArrivesLastWithExactSettledState() {
        org.junit.Assert.assertEquals(0f, PaywallOpeningMotion.dock(.30f), .00001f)
        org.junit.Assert.assertTrue(PaywallOpeningMotion.dock(.62f) > 0f)
        org.junit.Assert.assertEquals(0f, PaywallOpeningMotion.plans(.62f), .00001f)
        org.junit.Assert.assertTrue(PaywallOpeningMotion.plans(.84f) > 0f)
        org.junit.Assert.assertEquals(1f, PaywallOpeningMotion.dock(.84f), .00001f)
        org.junit.Assert.assertEquals(0f, PaywallOpeningMotion.ribbon(1f), .00001f)
        val settled = PaywallOpeningMotion.DURATION
        org.junit.Assert.assertEquals(1f, PaywallOpeningMotion.plans(settled), .00001f)
        org.junit.Assert.assertEquals(1f, PaywallOpeningMotion.features(settled), .00001f)
        org.junit.Assert.assertEquals(1f, PaywallOpeningMotion.footer(settled), .00001f)
        org.junit.Assert.assertEquals(1f, PaywallOpeningMotion.ribbon(settled), .00001f)
    }
}
