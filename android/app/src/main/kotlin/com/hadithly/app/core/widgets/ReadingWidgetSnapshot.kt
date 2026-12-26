package com.hadithly.app.core.widgets

import com.hadithly.app.features.activity.ReadingCalendarMonth
import com.hadithly.app.features.activity.ReadingProgress
import java.security.MessageDigest
import java.time.LocalDate
import java.time.YearMonth
import java.time.ZoneId
import java.time.temporal.WeekFields
import java.util.Locale
import kotlinx.serialization.Serializable

/** Only visible minute totals and day states leave the local ledger. No passage/account IDs. */
@Serializable
internal data class ReadingWidgetSnapshot(
    val scope: String,
    val date: String,
    val zone: String,
    val minutes: Long,
    val target: Int,
    val goalMinutes: Int?,
    val goalWeekdays: Int,
    val cells: List<Int>,
    val completedDates: List<String> = emptyList(),
    val scheduledDates: List<String>? = null
) {
    fun at(today: LocalDate, currentZone: ZoneId): ReadingWidgetSnapshot? {
        val recorded = runCatching { LocalDate.parse(date) }.getOrNull() ?: return null
        if (zone != currentZone.id || today < recorded || !scope.matches(Regex("[0-9a-f]{64}")) ||
            minutes < 0 || target !in 0..1440 ||
            cells.size != YearMonth.from(recorded).lengthOfMonth() ||
            cells.any { it !in 0..2 } || cells.drop(recorded.dayOfMonth).any { it != 0 } ||
            (goalMinutes == null && goalWeekdays != 0) ||
            (goalMinutes != null && (goalMinutes !in 1..1440 || goalWeekdays !in 1..127))
        ) {
            return null
        }
        if (today == recorded) return this
        val nextTarget =
            goalMinutes?.takeIf { goalWeekdays and (1 shl (today.dayOfWeek.value - 1)) != 0 } ?: 0
        return copy(
            date = today.toString(),
            minutes = 0,
            target = nextTarget,
            cells = if (YearMonth.from(today) ==
                YearMonth.from(recorded)
            ) {
                cells
            } else {
                List(YearMonth.from(today).lengthOfMonth()) { 0 }
            },
            scheduledDates = scheduledDates?.let { previous ->
                (
                    previous.mapNotNull { runCatching { LocalDate.parse(it) }.getOrNull() } +
                        generateSequence(maxOf(recorded, today.minusDays(13))) {
                            it.plusDays(1)
                        }.takeWhile {
                            it <=
                                today
                        }
                            .filter {
                                goalWeekdays and (1 shl (it.dayOfWeek.value - 1)) != 0
                            }.toList()
                    )
                    .filter { it >= today.minusDays(13) }.distinct().map(LocalDate::toString)
            }
        )
    }
    fun weeklyProgress(): Pair<Int, Int> {
        val today = LocalDate.parse(date)
        val start = today.minusDays((today.dayOfWeek.value - 1).toLong())
        val historical = scheduledDates?.mapNotNull {
            runCatching { LocalDate.parse(it) }.getOrNull()
        }?.toSet()
        val scheduled = (0L..6L).map(start::plusDays).filter {
            if (it < today && historical != null) {
                it in historical
            } else {
                goalWeekdays and (1 shl (it.dayOfWeek.value - 1)) != 0
            }
        }
        val month = YearMonth.from(today)
        val completed =
            completedDates.mapNotNull { runCatching { LocalDate.parse(it) }.getOrNull() }.toSet() +
                cells.mapIndexedNotNull { index, state ->
                    if (state ==
                        2
                    ) {
                        month.atDay(index + 1)
                    } else {
                        null
                    }
                }
        return scheduled.count { it <= today && it in completed } to scheduled.size
    }
    val daysRead: Int get() = cells.count { it > 0 }
    val fraction: Float get() = if (target >
        0
    ) {
        (minutes.toDouble() / target).coerceIn(0.0, 1.0).toFloat()
    } else {
        0f
    }
    fun leadingDays(locale: Locale): Int {
        val month = YearMonth.from(LocalDate.parse(date))
        return (month.atDay(1).dayOfWeek.value - WeekFields.of(locale).firstDayOfWeek.value + 7) % 7
    }
}

internal fun authorizedReadingWidgetSnapshot(
    snapshot: ReadingWidgetSnapshot?,
    scope: String?,
    locked: Boolean,
    today: LocalDate,
    zone: ZoneId
): ReadingWidgetSnapshot? = if (!locked && scope != null &&
    snapshot?.scope == scope
) {
    snapshot.at(today, zone)
} else {
    null
}

internal fun readingWidgetScopeDigest(vararg parts: String): String =
    MessageDigest.getInstance("SHA-256")
        .digest(parts.joinToString("") { "${it.length}:$it" }.toByteArray())
        .joinToString("") { "%02x".format(it) }

internal fun readingWidgetSnapshot(
    scope: String,
    progress: ReadingProgress?,
    month: ReadingCalendarMonth?,
    zone: ZoneId,
    previousMonth: ReadingCalendarMonth? = null
): ReadingWidgetSnapshot? {
    if (progress == null || !progress.trackingEnabled || month == null ||
        !scope.matches(Regex("[0-9a-f]{64}"))
    ) {
        return null
    }
    val today = runCatching { LocalDate.parse(progress.today) }.getOrNull() ?: return null
    if (month.month != YearMonth.from(today) || month.today != today.toEpochDay()) return null
    val days = listOfNotNull(
        previousMonth?.takeIf {
            it.month == month.month.minusMonths(1) &&
                it.today == month.today
        },
        month
    ).flatMap { it.days }
    val cells = month.days.map { day ->
        when {
            day.date > today -> 0
            day.completed -> 2
            day.millis > 0 -> 1
            else -> 0
        }
    }
    return ReadingWidgetSnapshot(
        scope, progress.today, zone.id,
        progress.todayMillis.coerceAtLeast(0) / 60_000L,
        progress.targetMinutes, progress.goal?.minutes, progress.goal?.weekdays ?: 0, cells,
        days.filter {
            it.date <= today && it.date >= today.minusDays(13) && it.completed
        }.map { it.date.toString() },
        days.filter {
            it.date <= today && it.date >= today.minusDays(13) && it.targetMinutes > 0
        }.map { it.date.toString() }
    )
}

enum class ReadingWidgetRoute(val action: String) {
    Goal("com.hadithly.app.widget.READING_GOAL"),
    Week("com.hadithly.app.widget.WEEKLY_GOAL"),
    Consistency("com.hadithly.app.widget.CONSISTENCY");

    companion object {
        fun fromAction(action: String?): ReadingWidgetRoute? = entries.firstOrNull {
            it.action ==
                action
        }
    }
}
data class ReadingWidgetRequest(val route: ReadingWidgetRoute, val nonce: Long)
