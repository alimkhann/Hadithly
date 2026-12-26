package com.hadithly.app.features.activity

import com.hadithly.app.core.data.LibrarySyncSession
import java.time.YearMonth
import java.time.ZoneOffset
import java.util.Locale
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class AccountReadingGoalsTest {
    @get:Rule val files = TemporaryFolder()

    private fun scope(subject: String, session: String = "session-$subject") =
        AccountReadingAuthScope("issuer", "backend", "client", LibrarySyncSession(session, subject))

    @Test fun accountSwitchAndGuestNeverShareLedgerAndOldActionsAreFenced() {
        var now = ReadingMoment(0, 0, ZoneOffset.UTC)
        var authority: Any? = scope("A")
        val coordinator = GuestReadingCoordinator(
            ReadingActivity(files.root) { now },
            authScope = { authority },
            accountKey = { (it as? AccountReadingAuthScope)?.storageKey },
            isGuest = { true }
        )
        val host = GuestReadingHost(coordinator, requiresTopResume = false)
        host.attach(Any())
        host.resumed(true)
        val a = checkNotNull(host.access)
        assertTrue(a.ownsVerifiedSession(scope("A").session))
        assertFalse(a.ownsVerifiedSession(scope("A", "new-a-session").session))
        assertFalse(a.ownsVerifiedSession(scope("B").session))
        assertTrue(a.setGoal(ReadingGoal(5, 127)))
        val ticket = Any()
        a.readerVisible(ticket, true)
        now = now.copy(wall = 61_000, uptime = 61_000)
        a.checkpoint(ticket)
        val month = YearMonth.of(1970, 1)
        assertEquals(61_000L, a.calendarMonth(month)?.totalMillis)

        authority = scope("B")
        coordinator.authBoundaryChanged()
        val b = checkNotNull(host.access)
        assertFalse(a.ownsVerifiedSession(scope("A").session))
        assertTrue(b.ownsVerifiedSession(scope("B").session))
        assertNull(b.progress.goal)
        assertEquals(0L, b.progress.todayMillis)
        assertNull(a.calendarMonth(month))
        assertEquals(0L, b.calendarMonth(month)?.totalMillis)
        assertTrue(b.setGoal(ReadingGoal(20, 3)))
        assertFalse(a.setGoal(ReadingGoal(99, 127)))
        a.checkpoint(ticket)

        authority = GuestAuthScope.confirmed("issuer", "client", "guest-library", true, false)
        coordinator.authBoundaryChanged()
        val guest = checkNotNull(host.access)
        assertFalse(guest.ownsVerifiedSession(scope("A").session))
        assertNull(guest.progress.goal)
        assertTrue(guest.setGoal(ReadingGoal(2, 127)))

        authority = scope("A", "new-a-session")
        coordinator.authBoundaryChanged()
        val nextA = checkNotNull(host.access)
        assertTrue(nextA.ownsVerifiedSession(scope("A", "new-a-session").session))
        assertFalse(nextA.ownsVerifiedSession(scope("A").session))
        assertEquals(ReadingGoal(5, 127), nextA.progress.goal)
        assertEquals(61_000L, nextA.progress.todayMillis)
        assertEquals(61_000L, nextA.calendarMonth(month)?.totalMillis)
        assertNull(a.calendarMonth(month))
        assertFalse(a.setGoal(ReadingGoal(100, 127)))
        assertTrue(coordinator.deleteAccount(scope("A").storageKey))
        assertNull(host.access)
        assertFalse(nextA.setGoal(ReadingGoal(5, 127)))

        authority = scope("B", "new-b-session")
        coordinator.authBoundaryChanged()
        assertEquals(ReadingGoal(20, 3), checkNotNull(host.access).progress.goal)
        val reopenedA = ReadingActivity(files.root) { now }
        reopenedA.bind(scope("A").storageKey)
        assertNull(reopenedA.progress.goal)
        assertEquals(0L, reopenedA.progress.todayMillis)
    }

    @Test fun onboardingAccountGoalIsExplicitOneShotAndBoundToSuccessfulCapturedSession() {
        val pending = PreviewAccountGoalHandoff()
        val goal = ReadingGoal(165, 3)
        val a = scope("A")
        val b = scope("B")
        var writes = 0
        val apply: (ReadingGoal) -> Boolean = {
            writes++
            it == goal
        }
        pending.submit(a, false, goal)
        assertFalse(pending.consume(a, apply))
        pending.submit(null, true, goal)
        assertFalse(pending.consume(a, apply))
        pending.submit(a, true, goal)
        pending.discardUnless(b)
        pending.discardUnless(a)
        assertFalse(pending.consume(a, apply))
        pending.submit(a, true, goal)
        assertFalse(pending.consume(scope("A", "other-session"), apply))
        pending.submit(a, true, goal)
        assertTrue(pending.consume(a, apply))
        assertFalse(pending.consume(a, apply))
        assertEquals(1, writes)
    }

    @Test fun continuingOnTheDefaultGoalConfirmsItButZeroDaysSkipTracking() {
        assertEquals(ReadingGoal(5, 127), confirmedPreviewReadingGoal(5, 127))
        assertEquals(ReadingGoal(165, 3), confirmedPreviewReadingGoal(165, 3))
        assertNull(confirmedPreviewReadingGoal(5, 0))
        assertNull(confirmedPreviewReadingGoal(0, 127))
    }

    @Test fun elapsedAndRingReflectExactMeasuredDuration() {
        assertEquals("0:00", readingElapsedClock(0L, Locale.US))
        assertEquals("2:00", readingElapsedClock(120_999L, Locale.US))
        assertEquals("1:05:02", readingElapsedClock(3_902_000L, Locale.US))
        assertEquals(.4f, readingGoalFraction(120_000, 5), .0001f)
        assertEquals(1f, readingGoalFraction(500_000, 5), .0001f)
        assertEquals(0f, readingGoalFraction(500_000, 0), .0001f)
    }
}
