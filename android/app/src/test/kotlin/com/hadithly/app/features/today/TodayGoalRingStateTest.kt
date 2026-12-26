package com.hadithly.app.features.today

import com.hadithly.app.features.activity.ReadingGoal
import com.hadithly.app.features.activity.ReadingProgress
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class TodayGoalRingStateTest {
    private fun progress(millis: Long, target: Int, tracked: Boolean = true) = ReadingProgress(
        tracked, if (target > 0) ReadingGoal(target, 127) else null,
        "2026-12-25", millis, target, emptyList(), 0, millis, 0
    )

    @Test fun wholeMinutesAndFractionComeFromTheSameActualLedger() {
        val initial = todayGoalRingState(progress(0, 20))
        assertEquals(0L, initial.elapsedMinutes)
        assertEquals(20, initial.targetMinutes)
        assertEquals(0f, initial.fraction, .0001f)
        val reading = todayGoalRingState(progress(119_999, 20))
        assertEquals(1L, reading.elapsedMinutes)
        assertEquals(119_999f / 1_200_000f, reading.fraction, .0001f)
    }

    @Test fun missingAuthorityAndDisabledTrackingAreNeverReportedAsZeroMeasuredMinutes() {
        assertNull(todayGoalRingState(null).elapsedMinutes)
        assertNull(todayGoalRingState(null).targetMinutes)
        assertNull(todayGoalRingState(progress(0, 0, tracked = false)).elapsedMinutes)
        val rest = todayGoalRingState(progress(90_000, 0))
        assertEquals(1L, rest.elapsedMinutes)
        assertNull(rest.targetMinutes)
    }
}
