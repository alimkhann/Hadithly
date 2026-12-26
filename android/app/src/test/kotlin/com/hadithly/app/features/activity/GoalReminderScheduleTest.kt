package com.hadithly.app.features.activity

import com.hadithly.app.core.settings.GoalReminderPreferences
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZonedDateTime
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class GoalReminderScheduleTest {
    @Test
    fun defaultReminderIsOnButDoesNotScheduleWithoutGoal() {
        val now = ZonedDateTime.parse("2027-03-14T00:00:00-05:00[America/New_York]")
        val fresh = GoalReminderPreferences()
        assertTrue(fresh.enabled)
        assertFalse(fresh.smart)
        assertEquals(1200, fresh.fallbackMinute)
        assertNull(GoalReminderPlan.resolve(fresh, null, "en", now))
        assertNull(
            GoalReminderPlan.resolve(
                fresh,
                ReadingLedger().progress(now.toLocalDate().toEpochDay()),
                "en",
                now
            )
        )
    }

    @Test
    fun smartRequiresConsistentReadingAndRespectsFallback() {
        assertNull(habitualGoalReminderMinute(listOf(1080, 1085, 1075)))
        assertNull(habitualGoalReminderMinute(listOf(180, 420, 660, 900, 1140)))
        assertEquals(1055, habitualGoalReminderMinute(listOf(1080, 1085, 1075, 1090, 120)))
        assertEquals(1200, GoalReminderPreferences(time = "27:99").fallbackMinute)
        val now = ZonedDateTime.parse("2027-03-14T00:00:00-05:00[America/New_York]")
        val ledger = ReadingLedger().apply {
            changeGoal(ReadingGoal(5, 64), now.toLocalDate().toEpochDay())
        }
        val progress = ledger.progress(
            now.toLocalDate().toEpochDay()
        ).copy(smartReminderMinute = 270)
        assertEquals(
            1200,
            GoalReminderPlan.resolve(
                GoalReminderPreferences(enabled = true, smart = true),
                progress,
                "en",
                now
            )?.minute
        )
    }

    @Test
    fun plannedWeekdayRespectsCompletionDedupAndDST() {
        val now = ZonedDateTime.parse("2027-03-14T00:00:00-05:00[America/New_York]")
        val today = now.toLocalDate().toEpochDay()
        val ledger = ReadingLedger().apply { changeGoal(ReadingGoal(5, 64), today) }
        val prefs = GoalReminderPreferences(enabled = true, time = "02:30")
        val plan = checkNotNull(GoalReminderPlan.resolve(prefs, ledger.progress(today), "en", now))
        val due = checkNotNull(plan.next(now, null))
        assertEquals(3, due.hour)
        assertEquals(30, due.minute)
        assertEquals(
            LocalDate.parse("2027-03-21"),
            plan.next(now, now.toLocalDate())?.toLocalDate()
        )
        val instant = due.toInstant()
        assertTrue(plan.canDeliver(due.plusMinutes(10), instant, null))
        assertFalse(plan.canDeliver(due.plusMinutes(10), instant, now.toLocalDate()))
        assertFalse(plan.canDeliver(due.plusHours(7), instant, null))
        assertFalse(plan.canDeliver(due.plusDays(1), instant, null))
        assertFalse(plan.canDeliver(due.withZoneSameInstant(ZoneId.of("UTC")), instant, null))
        val start = now.toInstant().toEpochMilli()
        ledger.include(ReadingInterval(today, start, start + 300_000))
        val complete =
            checkNotNull(GoalReminderPlan.resolve(prefs, ledger.progress(today), "en", now))
        assertTrue(complete.completedToday)
        assertFalse(complete.canDeliver(due.plusMinutes(10), instant, null))
        assertEquals(LocalDate.parse("2027-03-21"), complete.next(now, null)?.toLocalDate())
        assertNull(
            GoalReminderPlan.resolve(
                GoalReminderPreferences(enabled = false),
                ledger.progress(today),
                "en",
                now
            )
        )
    }

    @Test
    fun resumeKeepsOverdueAlarmUntilActuallyDelivered() {
        val due = ZonedDateTime.parse("2027-03-15T19:00:00Z")
        val instant = due.toInstant()
        val now = due.plusMinutes(10)
        val date = due.toLocalDate()
        val plan = GoalReminderPlan(127, 19 * 60, date, false, "Z", "en")
        val tomorrow = due.plusDays(1).toInstant()
        assertEquals(instant, plan.nextDue(now, instant, null))
        assertEquals(tomorrow, plan.nextDue(now, instant, date))
        assertEquals(tomorrow, plan.nextDue(now, null, null))
        assertEquals(tomorrow, plan.copy(completedToday = true).nextDue(now, instant, null))
        assertEquals(tomorrow, plan.nextDue(due.plusHours(6), instant, null))
        val changedTime = plan.copy(minute = 20 * 60).nextDue(now, instant, null)
        assertEquals(due.plusHours(1).toInstant(), changedTime)
    }
}
