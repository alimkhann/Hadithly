package com.hadithly.app

import com.hadithly.app.core.data.AuthenticityClaim
import com.hadithly.app.core.data.ReaderHadith
import com.hadithly.app.core.data.ReaderTranslation
import com.hadithly.app.core.offline.GuestContinueAccess
import com.hadithly.app.core.offline.GuestLayeredContinue
import com.hadithly.app.core.offline.GuestLayeredContinueStore
import com.hadithly.app.core.offline.LayeredAccess
import com.hadithly.app.core.offline.LayeredEdition
import com.hadithly.app.core.offline.LayeredPassageLocation
import com.hadithly.app.core.offline.LayeredReadingTranslation
import com.hadithly.app.core.offline.LayeredTranslationOption
import com.hadithly.app.features.reader.acceptsPublishedSourceChange
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.test.StandardTestDispatcher
import kotlinx.coroutines.test.advanceUntilIdle
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class GuestLayeredContinueTest {
    @get:Rule val files = TemporaryFolder()

    private val position = GuestLayeredContinue(
        "bukhari", "fawaz-bukhari", "a".repeat(64), "bukhari-713",
        "volume-1", "b".repeat(64), 0.43, 123,
        arabicContentSHA256 = "f".repeat(64), readingLanguage = "ru", showsArabic = true,
        translation = GuestLayeredContinue.GuestPublishedTranslation(
            "ru",
            "fawaz-bukhari-ru",
            "edition-1",
            "e".repeat(64),
            missingText = false
        )
    )

    @Test
    fun alternateTranslationRetainsBothThePreferenceAndTheDisplayedEdition() {
        val preferred = "c".repeat(64)
        val pin = checkNotNull(position.translation).copy(
            preferredDigest = preferred,
            filledFromAlternative = true
        )
        val store = GuestLayeredContinueStore(files.newFolder(), "backend")
        assertTrue(store.record(position.copy(translation = pin, normalizedOffset = 0.448)))
        val saved = checkNotNull(store.read())
        assertEquals(0.448, saved.normalizedOffset, 0.0)
        assertEquals(pin, saved.translation)
        assertTrue(saved.acceptsDisplay("ru", true, true, preferred, false, true))
        assertFalse(saved.acceptsDisplay("ru", true, true, preferred, false, false))
        assertFalse(saved.acceptsDisplay("ru", true, true, pin.manifestSHA256, false, true))
    }

    @Test
    fun restartsAtExactOffsetWithoutTouchingLegacyOrAnotherBackend() {
        val root = files.newFolder()
        val legacy = root.resolve("guest_store.json").apply { writeText("existing guest data") }
        val store = GuestLayeredContinueStore(root, "current-backend")
        assertTrue(store.record(position))
        assertFalse(store.record(position.copy(canonicalId = "bukhari-712", updatedAt = 122)))
        assertEquals(position, GuestLayeredContinueStore(root, "current-backend").read())
        assertNull(GuestLayeredContinueStore(root, "different-backend").read())
        assertEquals("existing guest data", legacy.readText())
    }

    @Test
    fun interruptedWriteDoesNotReplaceTheLastCompletePosition() {
        val root = files.newFolder()
        val store = GuestLayeredContinueStore(root, "current-backend")
        assertTrue(store.record(position))
        val published = root.listFiles()!!.single()
        val pending = root.resolve(published.name + ".pending").apply { writeText("incomplete") }
        val restarted = GuestLayeredContinueStore(root, "current-backend")
        assertEquals(position, restarted.read())
        val later = position.copy(normalizedOffset = 0.85, updatedAt = 124)
        assertTrue(restarted.record(later))
        assertEquals(later, restarted.read())
        assertFalse(pending.exists())
        published.writeText("corrupt")
        assertNull(restarted.read())
    }

    @Test
    fun recentReceiptsMigrateLegacyKeepNewestPerCollectionAndBoundDiskHistory() {
        val root = files.newFolder()
        val store = GuestLayeredContinueStore(root, "current-backend")
        assertTrue(store.record(position)) // Legacy single-record representation.
        val legacy = root.listFiles()!!.single()
        assertTrue(legacy.readText().trimStart().startsWith("{"))
        val muslim = position.copy(
            collectionId = "muslim",
            canonicalId = "muslim-1",
            updatedAt = 124
        )
        assertTrue(store.record(muslim))
        assertEquals(
            listOf(muslim, position),
            GuestLayeredContinueStore(root, "current-backend").readRecent()
        )
        val newerBukhari = position.copy(normalizedOffset = .8, updatedAt = 125)
        assertTrue(store.record(newerBukhari))
        assertEquals(listOf(newerBukhari, muslim), store.readRecent())
        repeat(8) { index ->
            assertTrue(
                store.record(
                    position.copy(
                        collectionId = "work-$index",
                        updatedAt =
                        126L + index
                    )
                )
            )
        }
        assertEquals(8, store.readRecent().size)
        assertEquals("work-7", store.read()?.collectionId)
        assertTrue(GuestLayeredContinueStore(root, "another-backend").readRecent().isEmpty())
    }

    @OptIn(ExperimentalCoroutinesApi::class)
    @Test
    fun olderDistinctReceiptRemainsResumableOnlyWithinItsConfirmedGuestEpoch() = runTest {
        var guest = true
        val store = GuestLayeredContinueStore(files.newFolder(), "current-backend")
        val access =
            GuestContinueAccess(store, this, { guest }, StandardTestDispatcher(testScheduler))
        access.authChanged()
        assertFalse(access.recentReady.value)
        runCurrent()
        assertTrue(access.recentReady.value)
        assertTrue(access.recentEntries.value.isEmpty())
        val epoch = checkNotNull(access.confirmedEpoch())
        access.save(checkNotNull(access.beginCapture(epoch)), position)
        advanceUntilIdle()
        val old = checkNotNull(access.entry.value)
        val muslim = position.copy(
            collectionId = "muslim",
            canonicalId = "muslim-1",
            updatedAt = 124
        )
        access.save(checkNotNull(access.beginCapture(epoch)), muslim)
        advanceUntilIdle()
        assertEquals(listOf(muslim, position), access.recentEntries.value.map { it.position })
        assertEquals(position, access.targetFor(old))
        guest = false
        access.authChanged()
        assertTrue(access.recentEntries.value.isEmpty())
        assertFalse(access.recentReady.value)
        assertNull(access.targetFor(old))
        guest = true
        access.authChanged()
        advanceUntilIdle()
        assertEquals(listOf(muslim, position), access.recentEntries.value.map { it.position })
        assertNull(access.targetFor(old))
    }

    @Test
    fun resumeRequiresExactCurrentGuestEditionAndPassage() {
        val receipt = LayeredAccess(position.manifestSHA256, 300.0)
        val location = LayeredPassageLocation(
            position.canonicalId,
            1,
            2,
            position.indexSHA256,
            position.volumeId
        )
        assertTrue(position.matchesBase("bukhari", "fawaz-bukhari", receipt, now = 200))
        assertFalse(position.matchesBase("bukhari", "samt-bukhari", receipt, now = 200))
        assertFalse(
            position.matchesBase(
                "bukhari",
                "fawaz-bukhari",
                receipt.copy(manifestSHA256 = "c".repeat(64)),
                now = 200
            )
        )
        assertFalse(
            position.matchesBase(
                "bukhari",
                "fawaz-bukhari",
                receipt.copy(protectedAccountSubject = "qa"),
                now = 200
            )
        )
        assertFalse(position.matchesBase("bukhari", "fawaz-bukhari", receipt, now = 300))
        assertTrue(position.matchesLocation(location))
        assertFalse(position.matchesLocation(location.copy(canonicalId = "bukhari-712")))
        assertFalse(position.matchesLocation(location.copy(indexSHA256 = "d".repeat(64))))
    }

    @Test
    fun landingDoesNotAcceptLegacyOrDifferentLoadedRowsWithTheSameDisplayedNumber() {
        val row = ReaderHadith(
            _id = "layered-id", provider = "layered",
            canonicalId = position.canonicalId, providerHadithId = position.canonicalId,
            collectionSlug = position.collectionId, volumeId = position.volumeId,
            arabicText = "Arabic", referenceDisplay = "Bukhari · 713", collectionName = "Bukhari",
            authenticity = AuthenticityClaim("unverified", null, "none", "", "", "", "unavailable"),
            layeredArabicEdition = LayeredEdition(
                position.editionId,
                "Publisher",
                "https://example.org",
                "1",
                "e".repeat(64)
            ),
            layeredArabicIndexSHA256 = position.indexSHA256
        )
        assertTrue(position.matchesPassage(row))
        assertFalse(position.matchesPassage(row.copy(provider = "sunnah_now")))
        assertFalse(
            position.matchesPassage(row.copy(canonicalId = "same-printed-number-other-passage"))
        )
        assertFalse(position.matchesPassage(row.copy(layeredArabicEdition = null)))
    }

    @Test
    fun keepsTheActualTranslationAndNeverOverwritesADifferentDisplayChoice() {
        val pin = requireNotNull(position.translation)
        val old =
            LayeredTranslationOption(
                pin.locale,
                pin.manifestSHA256,
                "Fawaz",
                pin.editionId,
                pin.revision
            )
        val text =
            ReaderTranslation("record-713", "Russian", source = "official", sourceLabel = "Fawaz")
        val available = LayeredReadingTranslation.Available(text, old, 300.0)
        assertTrue(
            position.acceptsDisplay("ru", true, true, preferredDigest = null, compares = false)
        )
        assertFalse(
            position.acceptsDisplay("en", true, true, preferredDigest = null, compares = false)
        )
        assertFalse(
            position.acceptsDisplay(
                "ru",
                true,
                true,
                preferredDigest = "9".repeat(64),
                compares = false
            )
        )
        assertFalse(
            position.acceptsDisplay("ru", true, true, preferredDigest = null, compares = true)
        )
        assertTrue(pin.matches(available))
        assertFalse(pin.matches(available.copy(option = old.copy(revision = "edition-2"))))
        assertFalse(pin.matches(available.copy(option = old.copy(manifestDigest = "9".repeat(64)))))
        assertFalse(pin.matches(LayeredReadingTranslation.AccessUnavailable))
        val missing = pin.copy(missingText = true)
        assertTrue(missing.matches(LayeredReadingTranslation.MissingText(old)))
        assertFalse(missing.matches(available))
    }

    @Test
    fun explicitDefaultSourceReleasesARestoredPinWithoutARedundantPreferenceWrite() {
        assertTrue(
            acceptsPublishedSourceChange(
                false,
                false,
                explicitDefaultSource = true,
                hasGuestPublisherPin = true
            )
        )
        assertFalse(
            acceptsPublishedSourceChange(
                false,
                false,
                explicitDefaultSource = false,
                hasGuestPublisherPin = true
            )
        )
        assertFalse(
            acceptsPublishedSourceChange(
                false,
                false,
                explicitDefaultSource = true,
                hasGuestPublisherPin = false
            )
        )
    }

    @OptIn(ExperimentalCoroutinesApi::class)
    @Test
    fun signedInStateAndNewGuestEpochRejectStaleWritesAndAnOldTodayTap() = runTest {
        var confirmedGuest = false
        val store = GuestLayeredContinueStore(files.newFolder(), "current-backend")
        val access =
            GuestContinueAccess(store, this, {
                confirmedGuest
            }, StandardTestDispatcher(testScheduler))
        assertNull(access.confirmedEpoch())

        confirmedGuest = true
        access.authChanged()
        val firstEpoch = checkNotNull(access.confirmedEpoch())
        val firstCapture = checkNotNull(access.beginCapture(firstEpoch))
        access.save(firstCapture, position)
        advanceUntilIdle()
        val firstEntry = checkNotNull(access.entry.value)
        assertEquals(position, access.targetFor(firstEntry))

        val staleCapture = checkNotNull(access.beginCapture(firstEpoch))
        confirmedGuest = false
        assertNull(access.targetFor(firstEntry))
        access.authChanged()
        assertNull(access.entry.value)
        access.save(staleCapture, position.copy(normalizedOffset = 0.9, updatedAt = 456))

        confirmedGuest = true
        access.authChanged()
        advanceUntilIdle()
        val resumed = checkNotNull(access.entry.value)
        assertEquals(position, access.targetFor(resumed))
        assertNull(access.targetFor(firstEntry))
        assertNull(access.beginCapture(firstEpoch))

        val slowerCapture = checkNotNull(access.beginCapture(resumed.epoch))
        val latestCapture = checkNotNull(access.beginCapture(resumed.epoch))
        val latest = position.copy(normalizedOffset = 0.61, updatedAt = 789)
        access.save(latestCapture, latest)
        access.save(slowerCapture, position.copy(normalizedOffset = 0.82, updatedAt = 999))
        advanceUntilIdle()
        assertEquals(latest, store.read())
    }

    @OptIn(ExperimentalCoroutinesApi::class)
    @Test
    fun slowOldReaderCannotBeatImmediatelyFlushedNewReaderPosition() = runTest {
        val store = GuestLayeredContinueStore(files.newFolder(), "current-backend")
        val access =
            GuestContinueAccess(store, this, { true }, StandardTestDispatcher(testScheduler))
        access.authChanged()
        runCurrent()
        val epoch = checkNotNull(access.confirmedEpoch())
        val oldMeasured = checkNotNull(access.beginCapture(epoch))
        val slowReceipt = CompletableDeferred<GuestLayeredContinue>()
        access.saveAfterValidation(oldMeasured) { slowReceipt.await() }
        runCurrent()
        assertNull(store.read())

        val latestMeasured = checkNotNull(access.beginCapture(epoch))
        val back = position.copy(normalizedOffset = 0.61, updatedAt = 456)
        access.saveAfterValidation(latestMeasured) { back }
        runCurrent()
        assertEquals(back, store.read())

        slowReceipt.complete(position.copy(normalizedOffset = 0.87, updatedAt = 789))
        advanceUntilIdle()
        assertEquals(back, store.read())
        assertEquals(back, access.entry.value?.position)
    }

    @OptIn(ExperimentalCoroutinesApi::class)
    @Test
    fun authCycleDuringBackValidationCannotCommitTheFormerGuestCapture() = runTest {
        var confirmedGuest = true
        val store = GuestLayeredContinueStore(files.newFolder(), "current-backend")
        val access =
            GuestContinueAccess(store, this, {
                confirmedGuest
            }, StandardTestDispatcher(testScheduler))
        access.authChanged()
        runCurrent()
        val old = checkNotNull(access.beginCapture(checkNotNull(access.confirmedEpoch())))
        val slowReceipt = CompletableDeferred<GuestLayeredContinue>()
        access.saveAfterValidation(old) { slowReceipt.await() }
        runCurrent()

        confirmedGuest = false
        access.authChanged()
        confirmedGuest = true
        access.authChanged()
        slowReceipt.complete(position)
        advanceUntilIdle()
        assertNull(store.read())
        assertNull(access.entry.value)
    }
}
