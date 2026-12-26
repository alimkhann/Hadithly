package com.hadithly.app.features.activity

import java.nio.file.Files
import java.nio.file.attribute.PosixFilePermissions
import java.time.ZoneOffset
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotSame
import org.junit.Assert.assertNull
import org.junit.Assert.assertSame
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class GuestReadingCoordinatorTest {
    @get:Rule val folder = TemporaryFolder()

    private class ClerkClientSnapshot(
        val id: String,
        val selectedSessionBlocksGuest: Boolean = false
    )

    @Test fun widgetSnapshotFollowsVerifiedAccountAndClearsWithoutForegroundHost() {
        var now = ReadingMoment(0, 0, ZoneOffset.UTC)
        var auth: String? = "A"
        var renderedOwner: Any? = null
        var renderedProgress: ReadingProgress? = null
        val coordinator = GuestReadingCoordinator(
            activity = ReadingActivity(folder.root) { now },
            authScope = { auth },
            accountKey = { it as String },
            onReadingWidget = { owner, progress, _, _ ->
                renderedOwner = owner
                renderedProgress =
                    progress
            },
            isGuest = { true }
        )
        val host = GuestReadingHost(coordinator, requiresTopResume = false)
        host.attach(Any())
        host.resumed(true)
        val a = checkNotNull(host.access)
        assertTrue(a.setGoal(ReadingGoal(1, 127)))
        val reader = Any()
        a.readerVisible(reader, true)
        now = now.copy(wall = 8_000, uptime = 8_000)
        a.checkpoint(reader)
        assertEquals("A", renderedOwner)
        assertEquals(8_000L, renderedProgress?.todayMillis)
        host.resumed(false)
        assertEquals("A", renderedOwner)
        auth = "B"
        coordinator.authPublicationChanged()
        assertNull(renderedOwner)
        assertNull(renderedProgress)
        host.resumed(true)
        assertEquals("B", renderedOwner)
        assertEquals(0L, renderedProgress?.todayMillis)
        auth = "A"
        coordinator.authPublicationChanged()
        assertEquals("A", renderedOwner)
        assertEquals(8_000L, renderedProgress?.todayMillis)
        auth = null
        coordinator.authPublicationChanged()
        assertNull(renderedOwner)
        assertNull(renderedProgress)
    }

    @Test fun onlyCurrentTopHostAndReaderCanUpdateOneLedger() {
        var now = ReadingMoment(0, 0, ZoneOffset.UTC)
        var sdkClient = ClerkClientSnapshot("guest-client")
        val coordinator = GuestReadingCoordinator(
            activity = ReadingActivity(folder.root) { now },
            authScope = {
                GuestAuthScope.confirmed(
                    "issuer",
                    sdkClient.id,
                    "library",
                    true,
                    sdkClient.selectedSessionBlocksGuest
                )
            },
            isGuest = { true }
        )
        val a = GuestReadingHost(coordinator, requiresTopResume = true)
        val b = GuestReadingHost(coordinator, requiresTopResume = true)
        a.attach(Any())
        a.resumed(true)
        assertNull(a.access)
        a.topResumed(true)
        val firstA = checkNotNull(a.access)
        assertTrue(firstA.setGoal(ReadingGoal(1, 127)))
        val aReader = Any()
        firstA.readerVisible(aReader, true)
        now = now.copy(wall = 12_000, uptime = 12_000)

        val oldClient = sdkClient
        sdkClient = ClerkClientSnapshot(oldClient.id)
        assertNotSame(oldClient, sdkClient)
        assertSame(firstA, a.access)
        coordinator.authPublicationChanged()
        assertSame(firstA, a.access)

        b.attach(Any())
        b.resumed(true)
        assertNull(b.access)
        assertSame(firstA, a.access)
        b.topResumed(true)
        val accessB = checkNotNull(b.access)
        assertEquals(12_000L, accessB.progress.totalMillis)
        val bReader = Any()
        accessB.readerVisible(bReader, true)
        a.topResumed(false)
        a.resumed(false)
        firstA.readerVisible(aReader, false)
        firstA.checkpoint(aReader)
        firstA.reset()
        firstA.setTracking(false)
        assertFalse(firstA.setGoal(ReadingGoal(7, 127)))
        assertSame(accessB, b.access)
        assertTrue(accessB.progress.trackingEnabled)
        now = now.copy(wall = 30_000, uptime = 30_000)

        b.resumed(false)
        sdkClient = ClerkClientSnapshot(sdkClient.id)
        coordinator.authPublicationChanged()
        assertNull(b.access)
        assertNull(a.access)
        a.resumed(true)
        assertNull(a.access)
        a.topResumed(true)
        val secondA = checkNotNull(a.access)
        assertNotSame(firstA, secondA)
        assertEquals(30_000L, secondA.progress.totalMillis)
        val nextReader = Any()
        secondA.readerVisible(nextReader, true)
        accessB.readerVisible(bReader, false)
        secondA.readerVisible(aReader, false)
        now = now.copy(wall = 36_000, uptime = 36_000)
        secondA.readerVisible(nextReader, false)

        val reopened = ReadingActivity(folder.root) { now }
        reopened.bind(null)
        assertEquals(36_000L, reopened.progress.totalMillis)
        assertEquals(1, reopened.progress.goal?.minutes)
    }

    @Test fun unresolvedAuthenticationDiscardsTailAndFencesTheOldAccess() {
        var guest = true
        var now = ReadingMoment(0, 0, ZoneOffset.UTC)
        val coordinator = GuestReadingCoordinator(ReadingActivity(folder.root) { now }) { guest }
        val host = GuestReadingHost(coordinator, requiresTopResume = false)
        val firstScope = Any()
        host.attach(firstScope)
        host.resumed(true)
        val first = checkNotNull(host.access)
        first.setTracking(true)
        val reader = Any()
        first.readerVisible(reader, true)
        now = now.copy(wall = 8_000, uptime = 8_000)
        first.checkpoint(reader)
        now = now.copy(wall = 18_000, uptime = 18_000)
        guest = false
        assertNull(host.access)
        first.checkpoint(reader)
        first.setTracking(false)
        first.reset()
        host.detach(firstScope)

        guest = true
        val secondScope = Any()
        host.attach(secondScope)
        host.detach(firstScope)
        val second = checkNotNull(host.access)
        assertNotSame(first, second)
        assertTrue(second.progress.trackingEnabled)
        assertEquals(8_000L, second.progress.totalMillis)
        first.reset()
        assertEquals(8_000L, second.progress.totalMillis)
    }

    @Test fun guestExcursionFencesOldAuthorityEvenWithoutReaderCallbacks() {
        var guest = true
        var libraryScope = "before-sign-in"
        var now = ReadingMoment(0, 0, ZoneOffset.UTC)
        val coordinator = GuestReadingCoordinator(
            activity = ReadingActivity(folder.root) { now },
            authScope = {
                GuestAuthScope.confirmed("issuer", "guest-client", libraryScope, guest, false)
            },
            isGuest = { guest }
        )
        val host = GuestReadingHost(coordinator, requiresTopResume = false)
        host.attach(Any())
        host.resumed(true)
        val first = checkNotNull(host.access)
        first.setTracking(true)
        val reader = Any()
        first.readerVisible(reader, true)
        now = now.copy(wall = 8_000, uptime = 8_000)
        first.checkpoint(reader)

        guest = false
        now = now.copy(wall = 18_000, uptime = 18_000)
        libraryScope = "after-sign-out"
        guest = true

        assertNull(host.access)
        first.checkpoint(reader)
        first.reset()
        val second = checkNotNull(host.access)
        assertNotSame(first, second)
        assertEquals(8_000L, second.progress.totalMillis)
        assertTrue(second.progress.trackingEnabled)

        val secondReader = Any()
        second.readerVisible(secondReader, true)
        now = now.copy(wall = 23_000, uptime = 23_000)
        coordinator.authBoundaryChanged()
        second.checkpoint(secondReader)
        second.setTracking(false)
        val third = checkNotNull(host.access)
        assertNotSame(second, third)
        assertEquals(8_000L, third.progress.totalMillis)
        assertTrue(third.progress.trackingEnabled)
        val lastReader = Any()
        third.readerVisible(lastReader, true)
        now = now.copy(wall = 27_000, uptime = 27_000)
        third.checkpoint(lastReader)
        assertEquals(12_000L, third.progress.totalMillis)
    }

    @Test fun selectedSessionPublicationFencesGuestAndReclaimsOnlyWhenConfirmed() {
        val now = ReadingMoment(0, 0, ZoneOffset.UTC)
        var sdkClient = ClerkClientSnapshot("guest-client", selectedSessionBlocksGuest = true)
        val coordinator = GuestReadingCoordinator(
            activity = ReadingActivity(folder.root) { now },
            authScope = {
                GuestAuthScope.confirmed(
                    "issuer",
                    sdkClient.id,
                    "library",
                    true,
                    sdkClient.selectedSessionBlocksGuest
                )
            },
            isGuest = { true }
        )
        val host = GuestReadingHost(coordinator, requiresTopResume = false)
        host.attach(Any())
        host.resumed(true)
        assertNull(host.access)

        sdkClient = ClerkClientSnapshot(sdkClient.id)
        coordinator.authPublicationChanged()
        val guest = checkNotNull(host.access)
        assertTrue(guest.setGoal(ReadingGoal(1, 127)))

        sdkClient = ClerkClientSnapshot(sdkClient.id, selectedSessionBlocksGuest = true)
        coordinator.authPublicationChanged()
        assertNull(host.access)
        guest.reset()

        sdkClient = ClerkClientSnapshot(sdkClient.id)
        coordinator.authPublicationChanged()
        val restored = checkNotNull(host.access)
        assertNotSame(guest, restored)
        assertEquals(1, restored.progress.goal?.minutes)
    }

    @Test fun pendingOptOutFollowsTheWriterNotTheActivity() {
        val now = ReadingMoment(0, 0, ZoneOffset.UTC)
        var sdkClient = ClerkClientSnapshot("guest-client")
        val coordinator = GuestReadingCoordinator(
            activity = ReadingActivity(folder.root) { now },
            authScope = {
                GuestAuthScope.confirmed(
                    "issuer",
                    sdkClient.id,
                    "library",
                    true,
                    sdkClient.selectedSessionBlocksGuest
                )
            },
            isGuest = { true }
        )
        val a = GuestReadingHost(coordinator, requiresTopResume = false)
        val b = GuestReadingHost(coordinator, requiresTopResume = false)
        a.attach(Any())
        a.resumed(true)
        val accessA = checkNotNull(a.access)
        assertTrue(accessA.setGoal(ReadingGoal(1, 127)))
        val root = folder.root.toPath()
        val marker = root.resolve("guest.committed")
        val rootPermissions = Files.getPosixFilePermissions(root)
        val markerPermissions = Files.getPosixFilePermissions(marker)
        try {
            Files.setPosixFilePermissions(marker, PosixFilePermissions.fromString("r--------"))
            Files.setPosixFilePermissions(root, PosixFilePermissions.fromString("r-x------"))
            accessA.setTracking(false)
            assertTrue(accessA.optOutPending)
        } finally {
            Files.setPosixFilePermissions(root, rootPermissions)
            Files.setPosixFilePermissions(marker, markerPermissions)
        }
        sdkClient = ClerkClientSnapshot(sdkClient.id)
        coordinator.authPublicationChanged()
        assertSame(accessA, a.access)
        assertTrue(accessA.optOutPending)
        assertFalse(accessA.progress.trackingEnabled)
        a.resumed(false)
        b.attach(Any())
        b.resumed(true)
        val accessB = checkNotNull(b.access)
        assertTrue(accessB.optOutPending)
        assertTrue(accessB.storageUnavailable)
        assertFalse(accessB.progress.trackingEnabled)
        accessA.reset()
        assertTrue(accessB.optOutPending)
        accessB.setTracking(false)
        assertFalse(accessB.optOutPending)
        assertFalse(accessB.storageUnavailable)
        val reopened = ReadingActivity(folder.root) { now }
        reopened.bind(null)
        assertFalse(reopened.storageUnavailable)
        assertFalse(reopened.progress.trackingEnabled)
    }
}
