package com.hadithly.app.features.activity

import java.time.Instant
import java.time.LocalDate
import java.time.YearMonth
import java.time.ZoneId
import java.time.temporal.ChronoUnit

/** Bounds and marker are derived from real account/ledger dates, never the device's install guess. */
internal data class ReadingCalendarTimeline(
    val first: YearMonth,
    val current: YearMonth,
    val last: YearMonth,
    val anchorDate: LocalDate?,
    val verifiedJoin: Boolean
) {
    val count: Int get() = (ChronoUnit.MONTHS.between(first, last) + 1).toInt()
    val currentIndex: Int get() = ChronoUnit.MONTHS.between(first, current).toInt()
    fun month(index: Int): YearMonth = first.plusMonths(index.coerceIn(0, count - 1).toLong())
    val joined: LocalDate? get() = anchorDate.takeIf { verifiedJoin }
}

internal fun verifiedCalendarJoinDate(
    createdAtMillis: Long?,
    ownerVerified: Boolean,
    nowMillis: Long,
    zone: ZoneId
): LocalDate? = createdAtMillis
    ?.takeIf { ownerVerified && it in 1_262_304_000_000L..nowMillis }
    ?.let { Instant.ofEpochMilli(it).atZone(zone).toLocalDate() }

internal fun readingCalendarTimeline(
    today: LocalDate,
    history: LocalDate?,
    joined: LocalDate?
): ReadingCalendarTimeline {
    val validHistory = history?.takeIf { it <= today }
    val validJoin = joined?.takeIf { it <= today }
    val current = YearMonth.from(today)
    val anchor = validJoin ?: validHistory
    val first = minOf(
        current.minusMonths(2),
        validHistory?.let(YearMonth::from) ?: current,
        validJoin?.let { YearMonth.from(it).minusMonths(2) } ?: current
    )
    return ReadingCalendarTimeline(first, current, current.plusMonths(1), anchor, validJoin != null)
}

internal fun calendarDayPredatesJoin(day: ReadingCalendarDay, joined: LocalDate?): Boolean =
    joined != null && day.date < joined && day.millis == 0L

internal fun calendarMonthPredatesJoin(month: ReadingCalendarMonth, joined: LocalDate?): Boolean =
    joined != null && month.month < YearMonth.from(joined) && month.daysRead == 0
