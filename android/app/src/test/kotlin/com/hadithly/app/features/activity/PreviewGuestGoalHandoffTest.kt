package com.hadithly.app.features.activity

import java.time.ZoneOffset
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class PreviewGuestGoalHandoffTest {
    @get:Rule val folder = TemporaryFolder()

    private fun guest(client: String): GuestAuthScope = checkNotNull(
        GuestAuthScope.confirmed(
            "issuer",
            client,
            "library",
            guest = true,
            selectedSessionBlocksGuest = false
        )
    )

    @Test fun goalBoundsMatchOnboardingAndHomeEditor() {
        assertTrue(ReadingGoal(1, 127).isValid)
        assertTrue(ReadingGoal(1440, 127).isValid)
        assertFalse(ReadingGoal(0, 127).isValid)
        assertFalse(ReadingGoal(1441, 127).isValid)
        assertFalse(ReadingGoal(5, 0).isValid)
        assertFalse(ReadingGoal(5, 128).isValid)
    }

    @Test fun untouchedDefaultsNoGoalAndSignedInFinishNeverOptIn() {
        val handoff = PreviewGuestGoalHandoff()
        val scope = guest("A")
        val valid = ReadingGoal(5, 127)
        val invalid = ReadingGoal(5, 0)
        for ((explicit, completedAsGuest, goal) in listOf(
            Triple(false, true, valid),
            Triple(true, false, valid),
            Triple(true, true, invalid)
        )) {
            handoff.submit(scope, completedAsGuest, explicit, goal)
            assertFalse(handoff.consume(scope) { error("Must not implicitly enable tracking") })
        }
        handoff.submit(null, guest = true, explicit = true, valid)
        assertFalse(handoff.consume(scope) { error("Unconfirmed guest must not receive a goal") })
    }

    @Test fun explicitGoalUsesConfirmedGuestAccessAndOnlyOnce() {
        val scope = guest("A")
        val activity = ReadingActivity(folder.root) { ReadingMoment(0, 0, ZoneOffset.UTC) }
        var isGuest = true
        val coordinator =
            GuestReadingCoordinator(activity, authScope = { scope }, isGuest = { isGuest })
        val host = GuestReadingHost(coordinator, requiresTopResume = true)
        host.resumed(true)
        host.topResumed(true)
        host.attach(Any())
        val access = checkNotNull(host.access)
        assertFalse(access.progress.trackingEnabled)

        val goal = ReadingGoal(1440, 127)
        val handoff = PreviewGuestGoalHandoff()
        handoff.submit(scope, guest = true, explicit = true, goal)
        assertTrue(handoff.consume(scope, access::setGoal))
        assertEquals(goal, access.progress.goal)
        assertTrue(access.progress.trackingEnabled)
        assertFalse(handoff.consume(scope) { error("Must not replay consent") })

        // A previously issued guest callback must not write after authenticating.
        handoff.submit(scope, guest = true, explicit = true, ReadingGoal(10, 127))
        isGuest = false
        coordinator.authBoundaryChanged()
        assertNull(host.access)
        assertFalse(handoff.consume(scope, access::setGoal))
        activity.bind("account-A")
        assertFalse(activity.progress.trackingEnabled)
        assertNull(activity.progress.goal)
    }

    @Test fun authPublicationChangeDiscardsPendingGoalEvenIfOldGuestReturns() {
        val handoff = PreviewGuestGoalHandoff()
        val a = guest("A")
        val b = guest("B")
        handoff.submit(a, guest = true, explicit = true, ReadingGoal(20, 127))
        handoff.discardUnless(b)
        assertFalse(
            handoff.consume(a) {
                error("Old guest consent must not survive identity change")
            }
        )
        handoff.submit(a, guest = true, explicit = true, ReadingGoal(20, 127))
        assertFalse(handoff.consume(b) { error("Wrong guest scope") })
        assertFalse(handoff.consume(a) { error("Mismatch must clear pending goal") })
    }
}
