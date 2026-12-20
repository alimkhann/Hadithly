package com.hadithly.app.features.activity

import java.nio.file.Files
import java.nio.file.attribute.PosixFilePermissions
import java.time.ZoneId
import java.time.ZoneOffset
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class ReadingActivityTest {
    @get:Rule val folder = TemporaryFolder()

    @Test fun onlyOptedInVisibleActiveTimePersistsAndResetIsScoped() {
        var now = ReadingMoment(1_704_067_200_000, 0, ZoneOffset.UTC)
        val reader = ReadingActivity(folder.root) { now }
        reader.bind(null)
        reader.readerVisible(true)
        now = now.advance(60_000)
        reader.checkpoint()
        assertEquals(0L, reader.progress.totalMillis)
        reader.setGoal(ReadingGoal(1, 127))
        reader.readerVisible(true)
        now = now.advance(65_000)
        reader.checkpoint()
        assertTrue(reader.progress.completedToday)
        reader.readerVisible(true)
        now = now.advance(90_000)
        reader.checkpoint()
        assertEquals(90_000L, reader.progress.todayMillis)
        reader.interact()
        now = now.advance(2_000)
        reader.readerVisible(false)
        now = now.advance(50_000)
        reader.interact()
        reader.checkpoint()
        assertEquals(92_000L, reader.progress.totalMillis)

        reader.bind("A")
        assertFalse(reader.progress.trackingEnabled)
        reader.setTracking(true)
        reader.readerVisible(true)
        now = now.advance(14_000)
        reader.bind("B")
        assertEquals(0L, reader.progress.totalMillis)
        reader.bind("A")
        assertEquals(14_000L, reader.progress.totalMillis)
        reader.reset()
        reader.bind(null)
        assertEquals(92_000L, reader.progress.todayMillis)
        reader.readerVisible(true)
        now = now.advance(15_000)
        reader.checkpoint()
        now = now.advance(60_000)
        val reopened = ReadingActivity(folder.root) { now }
        reopened.bind(null)
        reopened.checkpoint()
        assertEquals(107_000L, reopened.progress.todayMillis)
        reopened.bind("A")
        assertEquals(0L, reopened.progress.totalMillis)
        assertFalse(reopened.progress.trackingEnabled)
    }

    @Test fun unresolvedAccountCannotActAsGuestAndLateDeletionPreservesCurrentScope() {
        val reader =
            ReadingActivity(folder.root) { ReadingMoment(1_704_067_200_000, 0, ZoneOffset.UTC) }
        reader.setTracking(true)
        assertFalse(reader.progress.trackingEnabled)
        reader.bind(null)
        reader.setGoal(ReadingGoal(15, 127))
        reader.unbind()
        assertFalse(reader.progress.trackingEnabled)
        reader.bind("local:A")
        reader.setTracking(true)
        reader.bind("dev:A")
        assertFalse(reader.progress.trackingEnabled)
        reader.setGoal(ReadingGoal(4, 127))
        assertTrue(reader.delete("local:A"))
        assertEquals(4, reader.progress.goal?.minutes)
        reader.bind("local:A")
        assertFalse(reader.progress.trackingEnabled)
        assertTrue(reader.delete("local:A"))
        reader.bind(null)
        assertEquals(15, reader.progress.goal?.minutes)
    }

    @Test fun clockRollbackRetainsMeasuredTimeLocallyAndEarlierDateSupersedesFuturePlan() {
        var now = ReadingMoment(0, 0, ZoneOffset.UTC)
        val reader = ReadingActivity(folder.root) { now }
        reader.bind(null)
        reader.setTracking(true)
        reader.readerVisible(true)
        now = ReadingMoment(5_000, 15_000, ZoneOffset.UTC)
        reader.checkpoint()
        now = now.advance(15_000)
        reader.checkpoint()
        assertEquals(30_000L, reader.progress.totalMillis)
        reader.unbind()
        reader.bind(null)
        assertEquals(30_000L, reader.progress.todayMillis)
        val ledger = ReadingLedger()
        ledger.changeGoal(ReadingGoal(60, 127), 19727)
        ledger.changeGoal(ReadingGoal(1, 127), 19726)
        ledger.include(ReadingInterval(19727, 0, 60_000))
        assertTrue(ledger.progress(19727).completedToday)
        assertEquals(1, ledger.progress(19728).streak)
    }

    @Test fun failedGoalEditPreservesHistoryButFailedOptOutPreventsTracking() {
        var now = ReadingMoment(0, 0, ZoneOffset.UTC)
        val reader = ReadingActivity(folder.root) { now }
        reader.bind(null)
        reader.setGoal(ReadingGoal(5, 127))
        reader.readerVisible(true)
        now = now.advance(15_000)
        reader.unbind()
        reader.bind(null)
        val blocked = folder.newFolder("guest.pending")
        val occupied = blocked.resolve("busy")
        occupied.writeText("test")
        reader.setGoal(ReadingGoal(10, 127))
        assertTrue(reader.storageUnavailable)
        reader.bind(null)
        assertFalse(reader.storageUnavailable)
        assertEquals(5, reader.progress.goal?.minutes)
        assertEquals(15_000L, reader.progress.totalMillis)
        reader.setTracking(false)
        assertTrue(reader.storageUnavailable)
        assertFalse(reader.reset())
        val reopened = ReadingActivity(folder.root) { now }
        reopened.bind(null)
        assertTrue(reopened.storageUnavailable)
        assertFalse(reopened.progress.trackingEnabled)
        assertTrue(occupied.delete())
        assertTrue(reopened.reset())
        assertFalse(reopened.storageUnavailable)
    }

    @Test fun optOutAfterFailedGoalEditKeepsCommittedHistory() {
        var now = ReadingMoment(0, 0, ZoneOffset.UTC)
        val reader = ReadingActivity(folder.root) { now }
        reader.bind(null)
        reader.setGoal(ReadingGoal(5, 127))
        reader.readerVisible(true)
        now = now.advance(15_000)
        reader.unbind()
        reader.bind(null)

        val blocked = folder.newFolder("guest.pending")
        val occupied = blocked.resolve("busy")
        occupied.writeText("test")
        reader.setGoal(ReadingGoal(10, 127))
        assertTrue(reader.storageUnavailable)
        assertTrue(occupied.delete())
        assertTrue(blocked.delete())
        reader.setTracking(false)

        val reopened = ReadingActivity(folder.root) { now }
        reopened.bind(null)
        assertFalse(reopened.storageUnavailable)
        assertFalse(reopened.progress.trackingEnabled)
        assertEquals(null, reopened.progress.goal)
        assertEquals(15_000L, reopened.progress.totalMillis)
    }

    @Test fun failedRevocationDoesNotResumeBeforeExplicitRetry() {
        var now = ReadingMoment(0, 0, ZoneOffset.UTC)
        val reader = ReadingActivity(folder.root) { now }
        reader.bind(null)
        reader.setGoal(ReadingGoal(5, 127))
        reader.readerVisible(true)
        now = now.advance(15_000)
        reader.unbind()
        reader.bind(null)
        val root = folder.root.toPath()
        val marker = root.resolve("guest.committed")
        val rootPermissions = Files.getPosixFilePermissions(root)
        val markerPermissions = Files.getPosixFilePermissions(marker)
        try {
            Files.setPosixFilePermissions(marker, PosixFilePermissions.fromString("r--------"))
            Files.setPosixFilePermissions(root, PosixFilePermissions.fromString("r-x------"))
            reader.setTracking(false)
            assertTrue(reader.storageUnavailable)
            assertTrue(reader.optOutPending)
            assertFalse(reader.progress.trackingEnabled)
        } finally {
            Files.setPosixFilePermissions(root, rootPermissions)
            Files.setPosixFilePermissions(marker, markerPermissions)
        }

        reader.unbind()
        reader.bind(null)
        assertTrue(reader.storageUnavailable)
        assertTrue(reader.optOutPending)
        assertFalse(reader.progress.trackingEnabled)
        reader.readerVisible(true)
        reader.interact()
        now = now.advance(30_000)
        reader.checkpoint()
        assertFalse(reader.progress.trackingEnabled)
        assertTrue(reader.progress.totalMillis <= 15_000L)

        reader.setTracking(false)
        assertFalse(reader.storageUnavailable)
        assertFalse(reader.optOutPending)
        val reopened = ReadingActivity(folder.root) { now }
        reopened.bind(null)
        assertFalse(reopened.storageUnavailable)
        assertFalse(reopened.progress.trackingEnabled)
        assertEquals(null, reopened.progress.goal)
        assertEquals(15_000L, reopened.progress.totalMillis)
    }

    @Test fun failedGuestResetQuarantinesActivityThroughAuthLossUntilResetRetry() {
        var now = ReadingMoment(0, 0, ZoneOffset.UTC)
        val reader = ReadingActivity(folder.root) { now }
        reader.bind(null)
        reader.setGoal(ReadingGoal(5, 127))
        reader.readerVisible(true)
        now = now.advance(15_000)
        reader.unbind()
        reader.bind(null)
        assertEquals(15_000L, reader.progress.totalMillis)

        val root = folder.root.toPath()
        val ledger = root.resolve("guest")
        val marker = root.resolve("guest.committed")
        val rootPermissions = Files.getPosixFilePermissions(root)
        val markerPermissions = Files.getPosixFilePermissions(marker)
        try {
            Files.setPosixFilePermissions(marker, PosixFilePermissions.fromString("r--------"))
            Files.setPosixFilePermissions(root, PosixFilePermissions.fromString("r-x------"))
            assertFalse(reader.reset())
            assertTrue(reader.storageUnavailable)
            assertFalse(reader.progress.trackingEnabled)
            reader.unbind(discardUnconfirmedTail = true)
        } finally {
            Files.setPosixFilePermissions(root, rootPermissions)
            Files.setPosixFilePermissions(marker, markerPermissions)
        }

        reader.bind(null)
        assertTrue(reader.storageUnavailable)
        assertTrue(reader.resetPending)
        assertFalse(reader.optOutPending)
        assertFalse(reader.progress.trackingEnabled)
        assertEquals(null, reader.progress.goal)
        reader.setTracking(false)
        reader.setTracking(true)
        reader.setGoal(ReadingGoal(10, 127))
        reader.readerVisible(true)
        reader.interact()
        now = now.advance(30_000)
        reader.checkpoint()
        assertTrue(reader.storageUnavailable)
        assertTrue(reader.resetPending)
        assertFalse(reader.optOutPending)
        assertFalse(reader.progress.trackingEnabled)
        assertEquals(0L, reader.progress.totalMillis)
        assertTrue(Files.readAllBytes(marker).contentEquals(byteArrayOf(1)))

        assertTrue(reader.reset())
        assertFalse(reader.storageUnavailable)
        assertFalse(reader.resetPending)
        assertFalse(Files.exists(ledger))
        assertFalse(Files.exists(marker))
        val reopened = ReadingActivity(folder.root) { now }
        reopened.bind(null)
        assertFalse(reopened.storageUnavailable)
        assertFalse(reopened.progress.trackingEnabled)
        assertEquals(null, reopened.progress.goal)
        assertEquals(0L, reopened.progress.totalMillis)
    }

    @Test fun duplicatesAndOverlappingDeviceTimeAreOrderIndependentAcrossLocalDayLabels() {
        val first = ReadingInterval(19723, 0, 6)
        val second = ReadingInterval(19724, 3, 9)
        val third = ReadingInterval(19723, 5, 10)
        for (order in listOf(
            listOf(first, second, third),
            listOf(second, third, first),
            listOf(third, first, second)
        )) {
            val ledger = ReadingLedger()
            (order + order).forEach(ledger::include)
            val progress = ledger.progress(19723)
            assertEquals(10L, progress.todayMillis)
            assertEquals(10L, progress.totalMillis)
            assertEquals(1, progress.daysRead)
        }
    }

    @Test fun streakSkipsRestDaysKeepsYesterdayAndBreaksAfterMiss() {
        val persistedDailyGoal =
            """
            {"trackingEnabled":true,"goal":{"minutes":1,"weekdays":21},
            "goals":{"19723":{"minutes":1,"weekdays":21}},"intervals":[],"localOnlyMillis":{}}
            """.trimIndent()
        val ledger = Json.decodeFromString<ReadingLedger>(persistedDailyGoal)
        ledger.include(ReadingInterval(19723, 0, 60_000))
        ledger.changeGoal(ReadingGoal(2, 0b10101), 19725)
        assertEquals(1, ledger.progress(19725).streak)
        ledger.include(ReadingInterval(19725, 200_000, 320_000))
        val friday = ledger.progress(19727)
        assertEquals("2024-01-05", friday.today)
        assertEquals(3, friday.weekGoalDays)
        assertEquals(2, friday.weekCompletedDays)
        assertEquals(2, friday.streak)
        assertEquals(0, ledger.progress(19728).streak)
        val monday = ledger.progress(19730)
        assertEquals(0L, monday.weekMillis)
        assertEquals(0, monday.weekCompletedDays)
        assertEquals(3, monday.weekGoalDays)
        assertEquals(180_000L, monday.totalMillis)
    }

    @Test fun localMidnightDSTClockAndZoneChangeCannotInventMinutes() {
        var now = ReadingMoment(1_704_067_200_000 - 12_000, 0, ZoneOffset.UTC)
        val reader = ReadingActivity(folder.root) { now }
        reader.bind(null)
        reader.setTracking(true)
        reader.readerVisible(true)
        now = now.advance(25_000)
        reader.checkpoint()
        assertEquals(13_000L, reader.progress.todayMillis)
        assertEquals(25_000L, reader.progress.totalMillis)
        now = ReadingMoment(1_710_053_995_000, 26_000, ZoneId.of("America/New_York"))
        reader.checkpoint()
        now = now.advance(10_000)
        reader.checkpoint()
        assertEquals(10_000L, reader.progress.todayMillis)
        assertEquals(36_000L, reader.progress.totalMillis)
        now = ReadingMoment(1_704_067_200_000, 37_000, ZoneOffset.UTC)
        reader.checkpoint()
        assertEquals(14_000L, reader.progress.todayMillis)
        assertEquals(37_000L, reader.progress.totalMillis)
        reader.setTracking(false)
        val persisted = folder.root.resolve("guest").readText()
        assertFalse(Json.decodeFromString<ReadingLedger>(persisted).trackingEnabled)
        now = now.advance(50_000)
        reader.checkpoint()
        assertEquals(37_000L, reader.progress.totalMillis)
        reader.reset()
    }

    private fun ReadingMoment.advance(millis: Long) = copy(
        wall = wall + millis,
        uptime =
        uptime + millis
    )
}
