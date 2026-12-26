package com.hadithly.app

import com.hadithly.app.core.data.LibraryLocalChange
import com.hadithly.app.core.data.LibraryLocalSource
import com.hadithly.app.core.data.LibraryPartitionState
import com.hadithly.app.core.data.LibraryProjection
import com.hadithly.app.core.data.LibrarySavedObservation
import com.hadithly.app.core.data.LibrarySyncOwner
import com.hadithly.app.core.data.ReadingPosition
import com.hadithly.app.core.data.SyncCommand
import com.hadithly.app.core.data.SyncHadithSummary
import com.hadithly.app.core.data.SyncPositionRow
import com.hadithly.app.core.data.SyncPositionRowReaderTarget
import com.hadithly.app.core.data.SyncPositionRowReaderTargetReference
import com.hadithly.app.core.data.SyncPositionRowReaderTargetReferenceProvider
import com.hadithly.app.core.data.SyncPositionsSnapshot
import com.hadithly.app.core.data.SyncPositionsSnapshotUnavailableTargetsItem
import com.hadithly.app.core.data.latestContinueEntry
import com.hadithly.app.features.widgets.continueWidgetTarget
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class UnavailableContinueTest {
    private val owner = LibrarySyncOwner("owner", "subject")
    private val saved = checkNotNull(ReadingPosition.legacy("bukhari", "9", "2", 2_000.0))
    private val unavailable = SyncPositionsSnapshotUnavailableTargetsItem(
        SyncPositionRowReaderTarget(
            "sunnah_now:bukhari:9",
            SyncPositionRowReaderTargetReference(
                "provider",
                SyncPositionRowReaderTargetReferenceProvider.SUNNAH_NOW,
                "bukhari",
                "9"
            )
        ),
        saved
    )
    private val summary =
        SyncHadithSummary("other", "7", "muslim", "Muslim", "1", "text", null, "7")

    @Test
    fun omittedUnavailableFieldKeepsTheOlderWireFormatReadable() {
        val snapshot = Json.decodeFromString<SyncPositionsSnapshot>(
            """{"ownerKey":"owner","version":1.0,"rows":[]}"""
        )
        assertTrue(snapshot.unavailableTargets.orEmpty().isEmpty())
    }

    @Test
    fun emptyPositionsSnapshotIsKnownIndependentlyOfSavedSnapshot() {
        val missing = LibraryProjection(
            LibraryPartitionState(),
            owner,
            LibrarySavedObservation.unavailable(owner)
        )
        assertFalse(missing.hasPositionsBase)
        assertFalse(missing.hasSavedBase)
        val knownEmpty = LibraryProjection(
            LibraryPartitionState(
                positionsSnapshot = SyncPositionsSnapshot(owner.key, 1.0, emptyList())
            ),
            owner,
            LibrarySavedObservation.unavailable(owner)
        )
        assertTrue(knownEmpty.hasPositionsBase)
        assertTrue(knownEmpty.progress.isEmpty())
        assertFalse(knownEmpty.hasSavedBase)
    }

    @Test
    fun newerUnavailableSnapshotDoesNotOfferAnOlderAvailableBookOnTheWidget() {
        val entries = project(listOf(ready(1_000.0)), listOf(unavailable))
        assertTrue(checkNotNull(latestContinueEntry(entries)).isUnavailable)
        assertEquals(saved, entries.first().position)
        assertNull(continueWidgetTarget(entries))
    }

    @Test
    fun aNewerReadyPositionAndAnOlderCompatibleSnapshotStillOpen() {
        val newer = project(listOf(ready(3_000.0)), listOf(unavailable))
        assertEquals("muslim", continueWidgetTarget(newer)?.slug)
        assertEquals("muslim", continueWidgetTarget(project(listOf(ready(1_000.0))))?.slug)
    }

    @Test
    fun aDelayedLocalPositionCannotProjectPastAnAuthoritativeUnavailableAnchor() {
        val delayed = checkNotNull(ReadingPosition.legacy("bukhari", "8", "2", 1_000.0))
        val change = LibraryLocalChange(
            SyncCommand.PositionPut(delayed),
            delayed.updatedAt,
            LibraryLocalSource.Account(null)
        )
        val entries = project(listOf(ready(1_500.0)), listOf(unavailable), listOf(change))
        assertEquals(saved, latestContinueEntry(entries)?.position)
        assertNull(continueWidgetTarget(entries))
    }

    private fun ready(at: Double): SyncPositionRow = SyncPositionRow(
        "muslim",
        "other",
        at,
        ReadingPosition.legacy("muslim", "7", "1", at),
        hadith = summary
    )

    private fun project(
        ready: List<SyncPositionRow>,
        missing: List<SyncPositionsSnapshotUnavailableTargetsItem> = emptyList(),
        pending: List<LibraryLocalChange> = emptyList()
    ) = LibraryProjection(
        LibraryPartitionState(
            pending = pending,
            positionsSnapshot = SyncPositionsSnapshot(owner.key, 1.0, ready, missing)
        ),
        owner,
        LibrarySavedObservation.unavailable(owner)
    ).progress
}
