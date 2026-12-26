package com.hadithly.app.features.activity

import java.time.Instant
import java.time.LocalDate
import java.time.YearMonth
import java.time.ZoneId
import java.time.temporal.WeekFields
import java.util.Locale
import kotlinx.serialization.Serializable

@Serializable
internal data class ReadingGoal(val minutes: Int, val weekdays: Int) {
    val isValid: Boolean get() = minutes in MIN_MINUTES..MAX_MINUTES && weekdays in 1..127

    companion object {
        const val MIN_MINUTES = 1
        const val MAX_MINUTES = 1440
    }

    fun target(day: Long) =
        if (weekdays and (1 shl (LocalDate.ofEpochDay(day).dayOfWeek.value - 1)) !=
            0
        ) {
            minutes
        } else {
            0
        }
}

internal data class ReadingDay(val day: String, val millis: Long, val targetMinutes: Int) {
    val completed: Boolean get() = targetMinutes > 0 && millis >= targetMinutes * 60_000L
}

internal data class ReadingProgress(
    val trackingEnabled: Boolean,
    val goal: ReadingGoal?,
    val today: String,
    val todayMillis: Long,
    val targetMinutes: Int,
    val days: List<ReadingDay>,
    val streak: Int,
    val totalMillis: Long,
    val daysRead: Int,
    val historyStartDay: String? = null,
    val trends: ReadingTrends? = null,
    val smartReminderMinute: Int? = null
) {
    val completedToday: Boolean get() = targetMinutes > 0 && todayMillis >= targetMinutes * 60_000L
    val weekMillis: Long get() = days.sumOf { it.millis }
    val weekGoalDays: Int get() = days.count { it.targetMinutes > 0 }
    val weekCompletedDays: Int get() = days.count { it.completed }
}

/** Compare equal completed-day windows; today is deliberately excluded. */
internal enum class ReadingTrendRange(val days: Int) { WEEK(7), MONTH(30) }
internal data class ReadingPeriodSummary(val millis: Long, val daysRead: Int)
internal data class ReadingPeriodComparison(
    val recent: ReadingPeriodSummary,
    val previous: ReadingPeriodSummary
)
internal data class ReadingTrends(
    val week: ReadingPeriodComparison,
    val month: ReadingPeriodComparison
) {
    fun comparison(range: ReadingTrendRange) = if (range == ReadingTrendRange.WEEK) week else month

    companion object {
        fun from(totals: Map<Long, Long>, today: Long): ReadingTrends {
            fun compare(days: Int): ReadingPeriodComparison {
                fun summary(start: Long, end: Long): ReadingPeriodSummary {
                    val recorded = (start until end).map { (totals[it] ?: 0L).coerceAtLeast(0L) }
                    return ReadingPeriodSummary(recorded.sum(), recorded.count { it > 0 })
                }
                return ReadingPeriodComparison(
                    summary(today - days, today),
                    summary(today - 2L * days, today - days)
                )
            }
            return ReadingTrends(compare(7), compare(30))
        }
    }
}

@Serializable
internal data class ReadingInterval(val day: Long, val start: Long, val end: Long)

@Serializable
internal class ReadingLedger {
    var trackingEnabled = false
    private var goal: ReadingGoal? = null
    private val goals = mutableMapOf<Long, ReadingGoal>()
    private val intervals = mutableListOf<ReadingInterval>()
    private val localOnlyMillis = mutableMapOf<Long, Long>()

    fun changeGoal(value: ReadingGoal?, day: Long) {
        goal = value?.takeIf { it.isValid }
        if (goal != null) trackingEnabled = true
        goals.keys.removeAll { it >= day }
        goals[day] = goal ?: ReadingGoal(0, 0)
    }

    fun recordMeasured(interval: ReadingInterval, clockChanged: Boolean) {
        val repeatedClock = intervals.any { it.start < interval.end && interval.start < it.end }
        if (clockChanged || repeatedClock) {
            localOnlyMillis[interval.day] =
                (localOnlyMillis[interval.day] ?: 0) + (interval.end - interval.start)
        } else {
            include(interval)
        }
    }

    fun include(interval: ReadingInterval) {
        if (interval.end <= interval.start) return
        val last = intervals.lastOrNull()
        if (last != null && interval.day == last.day && interval.start in last.start..last.end) {
            intervals[intervals.lastIndex] = last.copy(end = maxOf(last.end, interval.end))
        } else if (last != null &&
            (
                interval.start < last.end ||
                    (
                        last.day != interval.day &&
                            intervals.any { it.day == interval.day && it.end >= interval.start }
                        )
                )
        ) {
            val sameDay = intervals.filter { it.day == interval.day } + interval
            intervals.removeAll { it.day == interval.day }
            val merged = mutableListOf<ReadingInterval>()
            for (candidate in sameDay.sortedBy { it.start }) {
                val tail = merged.lastOrNull()
                if (tail != null && tail.end >= candidate.start) {
                    merged[merged.lastIndex] = tail.copy(end = maxOf(tail.end, candidate.end))
                } else {
                    merged.add(candidate)
                }
            }
            intervals.addAll(merged)
            intervals.sortWith(compareBy({ it.start }, { it.day }))
        } else {
            intervals.add(interval)
        }
    }

    fun habitualReminderMinute(today: Long, zone: ZoneId): Int? {
        val onsets = intervals.asSequence()
            .filter { it.day in (today - 14) until today }
            .groupBy { it.day }
            .mapNotNull { (day, intervals) ->
                if (intervals.sumOf { (it.end - it.start).coerceAtLeast(0L) } <
                    120_000
                ) {
                    return@mapNotNull null
                }
                val start =
                    intervals.filter { it.end - it.start >= 30_000 }.minOfOrNull { it.start }
                        ?: return@mapNotNull null
                val local = Instant.ofEpochMilli(start).atZone(zone)
                if (local.toLocalDate().toEpochDay() != day) return@mapNotNull null
                local.hour * 60 + local.minute
            }
        return habitualGoalReminderMinute(onsets)
    }

    private fun measuredTotals(): Map<Long, Long> {
        val totals = localOnlyMillis.toMutableMap()
        var coveredUntil = Long.MIN_VALUE
        for (interval in intervals) {
            val start = maxOf(coveredUntil, interval.start)
            if (interval.end > start) {
                totals[interval.day] = (totals[interval.day] ?: 0) + (interval.end - start)
                coveredUntil = interval.end
            }
        }
        return totals
    }

    private fun goalForDay(day: Long, today: Long): ReadingGoal? {
        if (day >= today) return goal
        val start = goals.keys.filter { it <= day }.maxOrNull() ?: return null
        return goals[start]?.takeIf { it.isValid }
    }

    fun calendarMonth(month: YearMonth, today: Long): ReadingCalendarMonth {
        val totals = measuredTotals()
        return ReadingCalendarMonth(
            month,
            today,
            (1..month.lengthOfMonth()).map { number ->
                val date = month.atDay(number)
                val day = date.toEpochDay()
                ReadingCalendarDay(
                    date,
                    if (day <= today) totals[day] ?: 0 else 0,
                    if (day <= today) goalForDay(day, today)?.target(day) ?: 0 else 0
                )
            }
        )
    }

    fun progress(today: Long): ReadingProgress {
        val totals = measuredTotals()
        fun goalForDay(day: Long) = this.goalForDay(day, today)
        val index = LocalDate.ofEpochDay(today).dayOfWeek.value - 1
        val days = List(7) {
            val day = today - index + it
            ReadingDay(
                LocalDate.ofEpochDay(day).toString(),
                totals[day] ?: 0,
                goalForDay(day)?.target(day) ?: 0
            )
        }
        val current = days[index]
        var streak = if (current.completed) 1 else 0
        var day = today - 1
        while (goal != null) {
            val target = goalForDay(day)?.target(day) ?: break
            if (target > 0) {
                if ((totals[day] ?: 0) < target * 60_000L) break
                streak++
            }
            day--
        }
        return ReadingProgress(
            trackingEnabled, goal, current.day, current.millis, current.targetMinutes, days,
            streak, totals.values.sum(), totals.size,
            (totals.keys + goals.keys).filter {
                it <= today
            }.minOrNull()?.let { LocalDate.ofEpochDay(it).toString() },
            ReadingTrends.from(totals, today)
        )
    }
}

internal data class ReadingCalendarDay(
    val date: LocalDate,
    val millis: Long,
    val targetMinutes: Int
) {
    val completed: Boolean get() = targetMinutes > 0 && millis >= targetMinutes * 60_000L
}

internal data class ReadingCalendarMonth(
    val month: YearMonth,
    val today: Long,
    val days: List<ReadingCalendarDay>
) {
    val daysRead: Int get() = days.count { it.millis > 0 }
    val totalMillis: Long get() = days.sumOf { it.millis }
    fun leadingDays(locale: Locale): Int =
        (month.atDay(1).dayOfWeek.value - WeekFields.of(locale).firstDayOfWeek.value + 7) % 7
}

internal fun habitualGoalReminderMinute(onsets: List<Int>): Int? {
    if (onsets.size < 4) return null
    fun delta(minute: Int, anchor: Int) = Math.floorMod(minute - anchor + 720, 1440) - 720
    val best = onsets.sorted().map { anchor ->
        anchor to onsets.map { delta(it, anchor) }.filter { kotlin.math.abs(it) <= 90 }.sorted()
    }.maxByOrNull { it.second.size } ?: return null
    if (best.second.size < 4 || best.second.size * 5 < onsets.size * 3) return null
    val median = Math.floorMod(best.first + best.second[best.second.size / 2], 1440)
    return (median - 30).coerceAtLeast(0) / 5 * 5
}
