package com.hadithly.app.features.widgets

import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import com.hadithly.app.core.widgets.readingWidgetScopeDigest
import com.hadithly.app.core.widgets.readingWidgetSnapshot
import com.hadithly.app.features.activity.ReadingGoal
import com.hadithly.app.features.activity.ReadingInterval
import com.hadithly.app.features.activity.ReadingLedger
import java.time.LocalDate
import java.time.YearMonth
import java.time.ZoneOffset
import java.util.Locale
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Test

class WeeklyBarsRenderTest {
    @Test fun nativeRendererShowsFullPartialAndRestDaysInBothDirections() {
        val today = LocalDate.of(2026, 12, 23)
        val day = today.toEpochDay()
        val ledger = ReadingLedger()
        ledger.changeGoal(ReadingGoal(10, 0b0011111), day - 2)
        ledger.include(ReadingInterval(day - 2, 0, 600_000))
        ledger.include(ReadingInterval(day - 1, 86_400_000, 86_700_000))
        val snapshot = checkNotNull(
            readingWidgetSnapshot(
                readingWidgetScopeDigest("weekly-fixture"),
                ledger.progress(day),
                ledger.calendarMonth(YearMonth.from(today), day),
                ZoneOffset.UTC
            )
        )
        val palette = ReadingWidgetPalette(Color.Black, Color.White, Color.Gray, Color.Green)
        assertEquals("1/5", readingWidgetWeeklyCount(snapshot, Locale.ENGLISH))
        assertEquals(1f, snapshot.weeklyBars()[0].fraction, 0.001f)
        assertEquals(0.5f, snapshot.weeklyBars()[1].fraction, 0.001f)
        val ltr = readingWidgetWeeklyBars(snapshot, Locale.ENGLISH, false, palette, 350, 180)
        val rtl =
            readingWidgetWeeklyBars(snapshot, Locale.forLanguageTag("ar"), true, palette, 350, 180)
        try {
            val fill = palette.accent.toArgb()
            assertEquals(fill, ltr.getPixel(20, 80))
            assertEquals(fill, ltr.getPixel(70, 150))
            assertNotEquals(fill, ltr.getPixel(70, 80))
            assertNotEquals(fill, ltr.getPixel(320, 150))
            assertEquals(fill, rtl.getPixel(329, 80))
            assertEquals(fill, rtl.getPixel(279, 150))
            assertNotEquals(fill, rtl.getPixel(279, 80))
            assertNotEquals(fill, rtl.getPixel(29, 150))
        } finally {
            ltr.recycle()
            rtl.recycle()
        }
    }
}
