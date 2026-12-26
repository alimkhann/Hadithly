package com.hadithly.app.features.activity

import java.time.Instant
import java.time.LocalDate
import java.time.YearMonth
import java.time.ZoneId
import java.time.ZoneOffset
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ReadingCalendarTimelineTest {
    private val today = LocalDate.of(2026, 12, 26)
    private val joined = LocalDate.of(2026, 12, 19)

    @Test fun currentOpensWithPriorAndFutureMonthsAndRealAnchor() {
        val timeline = readingCalendarTimeline(today, null, joined)
        assertEquals(YearMonth.of(2026, 10), timeline.first)
        assertEquals(YearMonth.of(2026, 12), timeline.month(timeline.currentIndex))
        assertEquals(YearMonth.of(2027, 1), timeline.month(timeline.count - 1))
        assertEquals(joined, timeline.anchorDate)
        assertTrue(timeline.verifiedJoin)
    }

    @Test fun noGuestJoinInventedAndLedgerHistoryNotTruncated() {
        val older = LocalDate.of(2023, 5, 9)
        val timeline = readingCalendarTimeline(today, older, null)
        assertEquals(YearMonth.of(2023, 5), timeline.first)
        assertEquals(older, timeline.anchorDate)
        assertFalse(timeline.verifiedJoin)
        assertNull(timeline.joined)
        assertNull(readingCalendarTimeline(today, null, null).anchorDate)
        assertEquals(YearMonth.of(2023, 5), readingCalendarTimeline(today, older, joined).first)
        assertNull(readingCalendarTimeline(today, null, today.plusDays(1)).anchorDate)
    }

    @Test fun joinDateRequiresExactVerifiedOwnerAndCorrectTimezone() {
        val created = Instant.parse("2026-12-18T21:30:00Z").toEpochMilli()
        val now = Instant.parse("2026-12-26T00:00:00Z").toEpochMilli()
        assertNull(verifiedCalendarJoinDate(created, false, now, ZoneOffset.UTC))
        assertNull(verifiedCalendarJoinDate(now + 1, true, now, ZoneOffset.UTC))
        assertNull(verifiedCalendarJoinDate(0, true, now, ZoneOffset.UTC))
        assertEquals(
            LocalDate.of(2026, 12, 18),
            verifiedCalendarJoinDate(created, true, now, ZoneOffset.UTC)
        )
        assertEquals(joined, verifiedCalendarJoinDate(created, true, now, ZoneId.of("Asia/Almaty")))
    }

    @Test fun preJoinActivityRemainsVisibleAndFutureIsNeverFabricated() {
        val ledger = ReadingLedger()
        val older = LocalDate.of(2026, 11, 12)
        ledger.include(ReadingInterval(older.toEpochDay(), 1000, 61000))
        val november = ledger.calendarMonth(YearMonth.of(2026, 11), today.toEpochDay())
        assertFalse(calendarMonthPredatesJoin(november, joined))
        assertFalse(calendarDayPredatesJoin(november.days[11], joined))
        assertTrue(calendarDayPredatesJoin(november.days[10], joined))
        assertTrue(
            calendarMonthPredatesJoin(
                ledger.calendarMonth(YearMonth.of(2026, 10), today.toEpochDay()),
                joined
            )
        )
        val january = ledger.calendarMonth(YearMonth.of(2027, 1), today.toEpochDay())
        assertFalse(calendarMonthPredatesJoin(january, joined))
        assertEquals(0, january.daysRead)
        assertEquals(0L, january.totalMillis)
        assertTrue(january.days.all { it.targetMinutes == 0 && it.date > today })
    }
}
