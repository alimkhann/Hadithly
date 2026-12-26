package com.hadithly.app.core.widgets

import com.hadithly.app.features.activity.ReadingGoal
import com.hadithly.app.features.activity.ReadingInterval
import com.hadithly.app.features.activity.ReadingLedger
import java.time.LocalDate
import java.time.YearMonth
import java.time.ZoneOffset
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ReadingWidgetSnapshotTest {
    private val a = readingWidgetScopeDigest("account", "session-a", "subject-a")
    private val b = readingWidgetScopeDigest("account", "session-b", "subject-b")
    private val today = LocalDate.of(2024, 2, 28)
    private fun snapshot(): ReadingWidgetSnapshot {
        val ledger = ReadingLedger()
        val month = YearMonth.from(today)
        val day = today.toEpochDay()
        ledger.changeGoal(ReadingGoal(5, 127), day - 2)
        ledger.include(ReadingInterval(day - 2, 1000, 301000))
        ledger.include(ReadingInterval(day, 400000, 520000))
        ledger.include(ReadingInterval(day + 1, 600000, 960000))
        return checkNotNull(
            readingWidgetSnapshot(
                a,
                ledger.progress(day),
                ledger.calendarMonth(month, day),
                ZoneOffset.UTC
            )
        )
    }

    @Test fun weeklyGoalUsesMondayBoundaryAndRealScheduledDaysAcrossMonth() {
        val today = java.time.LocalDate.of(2027, 1, 2)
        val snapshot =
            ReadingWidgetSnapshot(
                a, today.toString(), ZoneOffset.UTC.id, 0, 10, 10, 0b1011111,
                List(31) {
                    0
                },
                listOf("2026-12-27", "2026-12-28", "2026-12-31", "2027-01-02", "2027-01-03")
            )
        // Onboarding and both platforms use Monday-first. Saturday is not scheduled.
        assertEquals(2 to 6, snapshot.weeklyProgress())
        // Historical target dates survive a current goal schedule change.
        val changed = snapshot.copy(scheduledDates = listOf("2026-12-28", "2026-12-31"))
        assertEquals(2 to 3, changed.weeklyProgress())
        assertEquals(0 to 0, snapshot.copy(goalMinutes = null, goalWeekdays = 0).weeklyProgress())
    }

    @Test fun realLedgerWeekCarriesPreviousMonthTargetsAndCompletions() {
        val today = LocalDate.of(2027, 1, 2)
        val day = today.toEpochDay()
        val ledger = ReadingLedger()
        ledger.changeGoal(ReadingGoal(5, 127), day - 5)
        ledger.include(ReadingInterval(day - 5, 0, 300000))
        ledger.include(ReadingInterval(day - 2, 400000, 700000))
        ledger.changeGoal(ReadingGoal(5, 0b1000000), day)
        val month = YearMonth.from(today)
        val result =
            checkNotNull(
                readingWidgetSnapshot(
                    a,
                    ledger.progress(day),
                    ledger.calendarMonth(month, day),
                    ZoneOffset.UTC,
                    ledger.calendarMonth(month.minusMonths(1), day)
                )
            )
        assertEquals(2 to 6, result.weeklyProgress())
        assertEquals(
            2 to 6,
            checkNotNull(result.at(today.plusDays(1), ZoneOffset.UTC)).weeklyProgress()
        )
        assertEquals(
            0 to 1,
            checkNotNull(result.at(today.plusDays(2), ZoneOffset.UTC)).weeklyProgress()
        )
    }

    @Test fun realLedgerShowsCompletedPartialAndNoFutureDays() {
        val result = snapshot()
        assertEquals(2L, result.minutes)
        assertEquals(5, result.target)
        assertEquals(2, result.daysRead)
        assertEquals(2, result.cells[25])
        assertEquals(1, result.cells[27])
        assertEquals(0, result.cells[28])
        assertEquals(0.4f, result.fraction, 0.001f)
    }

    @Test fun weeklyBarsKeepActualDayFractionAcrossRolloverWithoutInventingLegacyProgress() {
        val result = snapshot()
        val monday = today.minusDays(2)
        assertEquals(monday, result.weeklyBars().first().date)
        assertEquals(1f, result.weeklyBars()[0].fraction, 0.001f)
        assertEquals(0.4f, result.weeklyBars()[2].fraction, 0.001f)
        assertEquals(0f, result.weeklyBars()[3].fraction, 0.001f)
        val nextDay = checkNotNull(result.at(today.plusDays(1), ZoneOffset.UTC))
        assertEquals(0.4f, nextDay.weeklyBars()[2].fraction, 0.001f)
        val oldSnapshot = nextDay.copy(weeklyFractions = emptyMap())
        assertEquals(0f, oldSnapshot.weeklyBars()[2].fraction, 0.001f)
        assertEquals(1f, oldSnapshot.weeklyBars()[0].fraction, 0.001f)
        assertNull(
            result.copy(weeklyFractions = mapOf(today.toString() to Float.NaN))
                .at(today, ZoneOffset.UTC)
        )
    }

    @Test fun rolloverPreservesHistoricalDaysWithoutCarryingMinutes() {
        val result = snapshot()
        val leapDay = checkNotNull(result.at(today.plusDays(1), ZoneOffset.UTC))
        assertEquals(0L, leapDay.minutes)
        assertEquals(5, leapDay.target)
        assertEquals(result.cells, leapDay.cells)
        val march = checkNotNull(result.at(today.plusDays(2), ZoneOffset.UTC))
        assertEquals(31, march.cells.size)
        assertEquals(0, march.daysRead)
        val weekendsOnly = result.copy(goalWeekdays = 96)
        assertEquals(0, checkNotNull(weekendsOnly.at(today.plusDays(1), ZoneOffset.UTC)).target)
    }

    @Test fun unknownWrongLockedOrMalformedScopeCannotExposeHistory() {
        val result = snapshot()
        assertEquals(
            result,
            authorizedReadingWidgetSnapshot(result, a, false, today, ZoneOffset.UTC)
        )
        assertNull(authorizedReadingWidgetSnapshot(result, b, false, today, ZoneOffset.UTC))
        assertNull(authorizedReadingWidgetSnapshot(result, null, false, today, ZoneOffset.UTC))
        assertNull(authorizedReadingWidgetSnapshot(result, a, true, today, ZoneOffset.UTC))
        assertNull(result.at(today.minusDays(1), ZoneOffset.UTC))
        assertNull(result.at(today, ZoneOffset.ofHours(5)))
        assertNull(result.copy(cells = result.cells.dropLast(1) + 2).at(today, ZoneOffset.UTC))
        assertNotEquals(a, readingWidgetScopeDigest("account", "session-new", "subject-a"))
        assertNotEquals(a, readingWidgetScopeDigest("guest", "session-a", "subject-a"))
        assertNotEquals(readingWidgetScopeDigest("ab", "c"), readingWidgetScopeDigest("a", "bc"))
    }

    @Test fun routesRecognizeOnlyExactActions() {
        assertEquals(
            ReadingWidgetRoute.Goal,
            ReadingWidgetRoute.fromAction(ReadingWidgetRoute.Goal.action)
        )
        assertEquals(
            ReadingWidgetRoute.Consistency,
            ReadingWidgetRoute.fromAction(ReadingWidgetRoute.Consistency.action)
        )
        assertNull(ReadingWidgetRoute.fromAction("GOAL"))
        assertNull(ReadingWidgetRoute.fromAction(null))
    }
}
