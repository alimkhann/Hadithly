package com.hadithly.app.core.widgets

import com.hadithly.app.features.widgets.ReadingWidgetPalette
import org.junit.Assert.assertEquals
import org.junit.Test

class ReadingWidgetAppearanceTest {
    @Test fun paidWidgetAccessNeverDependsOnCosmeticChoice() {
        val grant =
            ScopedReadingWidgetAppearance("owner-a/session-1", ReadingWidgetAppearance.System, 2000)
        for (appearance in ReadingWidgetAppearance.entries) {
            val themed = grant.copy(appearance = appearance)
            org.junit.Assert.assertTrue(
                com.hadithly.app.features.widgets.canRenderPaidWidget(themed, grant.scope, 1999)
            )
            org.junit.Assert.assertFalse(
                com.hadithly.app.features.widgets.canRenderPaidWidget(themed, grant.scope, 2000)
            )
            org.junit.Assert.assertFalse(
                com.hadithly.app.features.widgets.canRenderPaidWidget(themed, "other", 1999)
            )
        }
        org.junit.Assert.assertFalse(
            com.hadithly.app.features.widgets.canRenderPaidWidget(
                grant.copy(entitlementExpiresAt = null),
                grant.scope,
                1999
            )
        )
    }

    @Test fun optionalAppearanceIsNeutralUntilSameEntitledSessionIsVerified() {
        val saved =
            ScopedReadingWidgetAppearance(
                "owner-a/session-1",
                ReadingWidgetAppearance.Gold,
                Long.MAX_VALUE
            )
        assertEquals(ReadingWidgetAppearance.System, effectiveReadingWidgetAppearance(saved, null))
        assertEquals(
            ReadingWidgetAppearance.System,
            effectiveReadingWidgetAppearance(saved, "owner-b/session-1")
        )
        assertEquals(
            ReadingWidgetAppearance.System,
            effectiveReadingWidgetAppearance(saved, "owner-a/session-2")
        )
        assertEquals(
            ReadingWidgetAppearance.Gold,
            effectiveReadingWidgetAppearance(saved, "owner-a/session-1")
        )
        assertEquals(
            ReadingWidgetAppearance.System,
            effectiveReadingWidgetAppearance(null, "owner-a/session-1")
        )
    }

    @Test fun goldAndTealChangeOnlyAccentInBothThemes() {
        for (dark in listOf(false, true)) {
            val system = ReadingWidgetPalette.forDark(dark)
            val gold = ReadingWidgetPalette.forDark(dark, ReadingWidgetAppearance.Gold)
            val teal = ReadingWidgetPalette.forDark(dark, ReadingWidgetAppearance.Teal)
            assertEquals(system.copy(accent = gold.accent), gold)
            assertEquals(system.copy(accent = teal.accent), teal)
            org.junit.Assert.assertNotEquals(gold.accent, teal.accent)
            org.junit.Assert.assertNotEquals(gold.accent, system.accent)
        }
    }

    @Test fun everyScenePaletteIsDistinctAndEntitlementBound() {
        val themes = listOf(
            ReadingWidgetAppearance.WadiRum,
            ReadingWidgetAppearance.ErgChebbi,
            ReadingWidgetAppearance.AlAhsa,
            ReadingWidgetAppearance.Petra,
            ReadingWidgetAppearance.Sinai,
            ReadingWidgetAppearance.Musandam
        )
        val palettes = themes.map { ReadingWidgetPalette.forDark(true, it) }
        assertEquals(themes.size, palettes.distinct().size)
        for ((theme, palette) in themes.zip(palettes)) {
            org.junit.Assert.assertTrue(theme.premium)
            org.junit.Assert.assertNotEquals(palette.background, palette.bottom)
            val saved = ScopedReadingWidgetAppearance("owner-a/session-1", theme, 2000L)
            assertEquals(theme, effectiveReadingWidgetAppearance(saved, "owner-a/session-1", 1999))
            assertEquals(
                ReadingWidgetAppearance.System,
                effectiveReadingWidgetAppearance(saved, "owner-a/session-2", 1999)
            )
            assertEquals(
                ReadingWidgetAppearance.System,
                effectiveReadingWidgetAppearance(saved, null, 1999)
            )
            assertEquals(
                ReadingWidgetAppearance.System,
                effectiveReadingWidgetAppearance(saved, "owner-a/session-1", 2000)
            )
        }
    }
}
