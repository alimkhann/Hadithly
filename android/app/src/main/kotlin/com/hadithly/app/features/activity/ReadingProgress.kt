package com.hadithly.app.features.activity

import java.time.LocalDate
import kotlinx.serialization.Serializable

@Serializable
internal data class ReadingGoal(val minutes: Int, val weekdays: Int) {
    val isValid: Boolean get() = minutes in 1..60 && weekdays in 1..127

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
    val daysRead: Int
) {
    val completedToday: Boolean get() = targetMinutes > 0 && todayMillis >= targetMinutes * 60_000L
    val weekMillis: Long get() = days.sumOf { it.millis }
    val weekGoalDays: Int get() = days.count { it.targetMinutes > 0 }
    val weekCompletedDays: Int get() = days.count { it.completed }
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

    fun progress(today: Long): ReadingProgress {
        val totals = localOnlyMillis.toMutableMap()
        var coveredUntil = Long.MIN_VALUE
        for (interval in intervals) {
            val start = maxOf(coveredUntil, interval.start)
            if (interval.end > start) {
                totals[interval.day] = (totals[interval.day] ?: 0) + (interval.end - start)
                coveredUntil = interval.end
            }
        }
        fun goalForDay(day: Long): ReadingGoal? {
            if (day >= today) return goal
            val start = goals.keys.filter { it <= day }.maxOrNull() ?: return null
            return goals[start]?.takeIf { it.isValid }
        }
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
            streak, totals.values.sum(), totals.size
        )
    }
}
