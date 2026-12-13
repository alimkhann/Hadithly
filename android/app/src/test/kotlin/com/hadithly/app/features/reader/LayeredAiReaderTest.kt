package com.hadithly.app.features.reader

import com.hadithly.app.core.data.CuratedTranslationState
import com.hadithly.app.core.data.GenerationChallenge
import com.hadithly.app.core.data.LayeredGenerationAdmission
import com.hadithly.app.core.data.LayeredGenerationChallenge
import com.hadithly.app.core.data.LayeredGenerationEligibility
import com.hadithly.app.core.data.LayeredGenerationStatus
import com.hadithly.app.core.data.LayeredGenerationTarget
import com.hadithly.app.core.data.LayeredGenerationTransport
import kotlin.coroutines.Continuation
import kotlin.coroutines.resume
import kotlin.coroutines.suspendCoroutine
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.take
import kotlinx.coroutines.launch
import kotlinx.coroutines.test.advanceTimeBy
import kotlinx.coroutines.test.runCurrent
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

@OptIn(ExperimentalCoroutinesApi::class)
class LayeredAiReaderTest {
    private val target = LayeredGenerationTarget(
        "work",
        "exact-edition",
        "a".repeat(64),
        "passage-22",
        "ru"
    )
    private val original = "b".repeat(64)
    private val translation = "c".repeat(64)
    private val transport = RecordingTransport()
    private val wireJson = Json { ignoreUnknownKeys = true }

    @Test
    fun headerOnlyViewportCancelsPendingAndSettledPassages() = runTest {
        val frames = MutableSharedFlow<Triple<Int, Int, Int>?>()
        val settled = mutableListOf<Int>()
        var visible: Int? = null
        backgroundScope.launch {
            frames.settledReaderAnchors { visible = it?.first }.collect { settled.add(it.first) }
        }
        runCurrent()
        frames.emit(Triple(1, 0, 80))
        advanceTimeBy(499)
        frames.emit(null)
        advanceTimeBy(501)
        assertNull(visible)
        assertTrue(settled.isEmpty())
        frames.emit(Triple(2, 0, 80))
        advanceTimeBy(501)
        assertEquals(listOf(2), settled)
        frames.emit(null)
        runCurrent()
        assertNull(visible)
    }

    @Test
    fun openedPassageRequiresDisclosureAndDeduplicatesGeneration() = runTest {
        val reader = LayeredAiReader(backgroundScope, transport)
        reader.resolveOpened(selection(), allowGeneration = false)
        runCurrent()
        assertEquals(listOf("opened:ru:account-A"), transport.calls)
        reader.clear()
        reader.resolveOpened(selection(), allowGeneration = true)
        reader.resolveOpened(selection(), allowGeneration = true)
        runCurrent()
        reader.resolveOpened(selection(), allowGeneration = true)
        runCurrent()
        assertEquals(0, transport.calls.count { it.startsWith("publisher:") })
        assertEquals(2, transport.calls.count { it.startsWith("opened:") })
        assertEquals(1, transport.calls.count { it.startsWith("start:") })
    }

    @Test
    fun openedPublisherRoutesExactManifestWithoutStartingGeneration() = runTest {
        val reader = LayeredAiReader(backgroundScope, transport)
        transport.eligibility =
            LayeredGenerationEligibility("publisher", manifestSHA256 = translation)
        var requested: String? = null
        reader.resolveOpened(selection(), allowGeneration = true) { requested = it }
        runCurrent()
        assertEquals(translation, requested)
        assertEquals(listOf("opened:ru:account-A"), transport.calls)
    }

    @Test
    fun explicitOptionsReuseTheExactSharedResultWithoutStartingAJob() = runTest {
        val reader = LayeredAiReader(backgroundScope, transport) { testScheduler.currentTime }
        val shared =
            CuratedTranslationState.Shared("rev", original, "ru", "community", "Text", 99.0)
        transport.eligibility = LayeredGenerationEligibility("shared", translation = shared)
        reader.open(selection())
        runCurrent()
        assertEquals(LayeredAiStage.Complete("Text", shared), reader.state.value?.stage)
        reader.generate()
        advanceTimeBy(100)
        assertEquals(LayeredAiStage.Blocked("superseded"), reader.state.value?.stage)
        assertEquals(listOf("publisher:ru:account-A:$translation", "inspect:ru"), transport.calls)
    }

    @Test
    fun readingOnlyLanguagesReuseSharedTextWithoutRequestingGeneration() = runTest {
        val reader = LayeredAiReader(backgroundScope, transport) { testScheduler.currentTime }
        val tamil = target.copy(locale = "ta")
        val reading =
            LayeredAiSelection(tamil, "account-A", original, "22", null, { false }, { true })
        val shared =
            CuratedTranslationState.Shared("rev", original, "ta", "community", "Text", 99.0)
        transport.eligibility = LayeredGenerationEligibility("shared", translation = shared)
        reader.resolveOpened(reading, allowGeneration = true)
        runCurrent()
        assertEquals(LayeredAiStage.Complete("Text", shared), reader.state.value?.stage)
        reader.clear()
        transport.eligibility = LayeredGenerationEligibility("eligible")
        reader.resolveOpened(reading, allowGeneration = true)
        runCurrent()
        assertEquals(listOf("opened:ta:account-A", "opened:ta:account-A"), transport.calls)
    }

    @Test
    fun guestReadsOnlyExactSharedResultWithoutGeneration() = runTest {
        val reader = LayeredAiReader(backgroundScope, transport) { testScheduler.currentTime }
        val guest = LayeredAiSelection(target, null, original, "22", null, { false }, { true })
        val shared =
            CuratedTranslationState.Shared("rev", original, "ru", "community", "Text", 99.0)
        transport.eligibility = LayeredGenerationEligibility("shared", translation = shared)
        reader.open(guest)
        runCurrent()
        assertEquals(LayeredAiStage.Complete("Text", shared), reader.state.value?.stage)
        reader.clear()
        reader.resolveOpened(guest, allowGeneration = true)
        runCurrent()
        assertEquals(LayeredAiStage.Complete("Text", shared), reader.state.value?.stage)
        advanceTimeBy(100)
        assertEquals(LayeredAiStage.Blocked("superseded"), reader.state.value?.stage)
        reader.clear()
        transport.eligibility = LayeredGenerationEligibility("eligible")
        reader.resolveOpened(guest, allowGeneration = true)
        runCurrent()
        assertEquals(LayeredAiStage.Blocked("sign_in_required"), reader.state.value?.stage)
        transport.eligibility = LayeredGenerationEligibility("temporary_failure")
        reader.open(guest)
        runCurrent()
        assertEquals(LayeredAiStage.Blocked("temporary_failure"), reader.state.value?.stage)
        val refreshed = shared.copy(validUntil = 200.0)
        transport.eligibility = LayeredGenerationEligibility("shared", translation = refreshed)
        reader.open(guest)
        runCurrent()
        assertEquals(LayeredAiStage.Complete("Text", refreshed), reader.state.value?.stage)
        assertEquals(List(5) { "opened:ru:null" }, transport.calls)
    }

    @Test
    fun optionsKeepRenderedAndCheckedPublisherAheadOfGeneration() = runTest {
        val reader = LayeredAiReader(backgroundScope, transport)
        reader.open(selection(renderedPublisher = true))
        runCurrent()
        assertEquals(LayeredAiStage.Publisher, reader.state.value?.stage)
        assertTrue(transport.calls.isEmpty())

        transport.publisher = "publisher"
        reader.open(selection())
        runCurrent()
        reader.generate()
        runCurrent()
        assertEquals(LayeredAiStage.Publisher, reader.state.value?.stage)
        assertEquals(listOf("publisher:ru:account-A:$translation"), transport.calls)
    }

    @Test
    fun explicitGenerateBindsTargetProofAndPrivateResultThenExpires() = runTest {
        transport.statusEvents = transport.events.take(1)
        val reader = LayeredAiReader(backgroundScope, transport) { testScheduler.currentTime }
        reader.open(selection())
        runCurrent()
        assertEquals(LayeredAiStage.Eligible, reader.state.value?.stage)
        assertEquals(listOf("publisher:ru:account-A:$translation", "inspect:ru"), transport.calls)

        reader.generate()
        reader.generate()
        runCurrent()
        assertEquals(
            listOf(
                "publisher:ru:account-A:$translation",
                "inspect:ru",
                "publisher:ru:account-A:$translation",
                "begin:ru:account-A",
                "proof:challenge",
                "start:ru:account-A:challenge",
                "status:new-job"
            ),
            transport.calls
        )
        assertEquals(target, transport.startedTarget)
        assertEquals(mapOf("kind" to "play_integrity", "token" to "proof"), transport.startedProof)
        val reply = LayeredGenerationStatus(
            target,
            original,
            "complete",
            result = LayeredGenerationStatus.Result("Private text", 5_000.0)
        )
        transport.events.emit(reply)
        runCurrent()
        assertEquals(LayeredAiStage.Complete("Private text"), reader.state.value?.stage)
        advanceTimeBy(5_001)
        runCurrent()
        assertEquals(LayeredAiStage.Blocked("superseded"), reader.state.value?.stage)
    }

    @Test
    fun existingChallengeObservesWithoutProofAndOnlyExplicitCancelWrites() = runTest {
        transport.challenge = LayeredGenerationChallenge("existing", jobId = "existing-job")
        val reader = LayeredAiReader(backgroundScope, transport)
        reader.open(selection())
        runCurrent()
        reader.generate()
        runCurrent()
        transport.events.emit(LayeredGenerationStatus(target, original, "queued"))
        runCurrent()
        assertEquals(LayeredAiStage.Pending(), reader.state.value?.stage)
        assertTrue(transport.calls.none { it.startsWith("proof:") || it.startsWith("start:") })

        reader.cancel()
        runCurrent()
        assertEquals("cancel:existing-job", transport.calls.last())
        assertEquals(LayeredAiStage.Pending(cancelRequested = true), reader.state.value?.stage)
        transport.events.emit(LayeredGenerationStatus(target, original, "cancelled"))
        runCurrent()
        assertEquals(LayeredAiStage.Blocked("cancelled"), reader.state.value?.stage)
        reader.clear()
        assertNull(reader.state.value)
    }

    @Test
    fun cancellationFailureCanRetryButCannotReplaceRacingCompletion() = runTest {
        val reader = LayeredAiReader(backgroundScope, transport) { 0 }
        transport.eligibility = LayeredGenerationEligibility("job", "active")
        transport.cancelResult = { false }
        reader.open(selection())
        runCurrent()
        reader.cancel()
        assertTrue(transport.calls.none { it.startsWith("cancel:") })
        transport.events.emit(LayeredGenerationStatus(target, original, "verifying_source"))
        runCurrent()

        reader.cancel()
        runCurrent()
        assertEquals(LayeredAiStage.Pending(cancelFailed = true), reader.state.value?.stage)

        var lateCancel: Continuation<Boolean>? = null
        transport.cancelResult = { suspendCoroutine { lateCancel = it } }
        reader.cancel()
        runCurrent()
        transport.events.emit(
            LayeredGenerationStatus(
                target,
                original,
                "complete",
                result = LayeredGenerationStatus.Result("Completed before cancellation", 5_000.0)
            )
        )
        runCurrent()
        requireNotNull(lateCancel).resume(true)
        runCurrent()
        assertEquals(
            LayeredAiStage.Complete("Completed before cancellation"),
            reader.state.value?.stage
        )
    }

    @Test
    fun acknowledgedCancellationWithoutStatusAllowsRetryAfterGracePeriod() = runTest {
        val reader = LayeredAiReader(backgroundScope, transport)
        transport.eligibility = LayeredGenerationEligibility("job", "active")
        reader.open(selection())
        runCurrent()
        transport.events.emit(LayeredGenerationStatus(target, original, "generating"))
        runCurrent()

        reader.cancel()
        runCurrent()
        advanceTimeBy(1_999)
        runCurrent()
        assertEquals(LayeredAiStage.Pending(cancelRequested = true), reader.state.value?.stage)
        reader.cancel()
        assertEquals(1, transport.calls.count { it == "cancel:active" })

        advanceTimeBy(1)
        runCurrent()
        assertEquals(LayeredAiStage.Pending(cancelFailed = true), reader.state.value?.stage)
        reader.cancel()
        runCurrent()
        assertEquals(2, transport.calls.count { it == "cancel:active" })
        transport.events.emit(LayeredGenerationStatus(target, original, "cancelled"))
        runCurrent()
        advanceTimeBy(2_001)
        runCurrent()
        assertEquals(LayeredAiStage.Blocked("cancelled"), reader.state.value?.stage)
    }

    @Test
    fun rejectsModifiedTargetAndOriginalDigestEvenForAnOwnerCachedJob() = runTest {
        transport.eligibility = LayeredGenerationEligibility("private_cached", "cached")
        val reader = LayeredAiReader(backgroundScope, transport) { 0 }
        for ((replyTarget, digest) in listOf(
            target.copy(arabicManifestSHA256 = "d".repeat(64)) to original,
            target.copy(locale = "en") to original,
            target to "d".repeat(64)
        )) {
            reader.open(selection())
            runCurrent()
            transport.events.emit(
                LayeredGenerationStatus(
                    replyTarget,
                    digest,
                    "complete",
                    result = LayeredGenerationStatus.Result("Do not display", 5_000.0)
                )
            )
            runCurrent()
            assertEquals(LayeredAiStage.Blocked("source_changed"), reader.state.value?.stage)
        }
        assertTrue(transport.calls.none { it.startsWith("begin:") || it.startsWith("start:") })
    }

    @Test
    fun delayedOldSessionProofCannotStartAfterSwitchAwayAndBack() = runTest {
        val reader = LayeredAiReader(backgroundScope, transport)
        var oldProof: Continuation<Unit>? = null
        var session = "A-first"
        transport.beforeProof = { suspendCoroutine { oldProof = it } }
        reader.open(selection(isCurrent = { session == "A-first" }))
        runCurrent()
        reader.generate()
        runCurrent()

        session = "B"
        reader.clear()
        session = "A-second"
        transport.eligibility = LayeredGenerationEligibility("quota_exhausted", retryAt = 9_000.0)
        reader.open(selection(isCurrent = { session == "A-second" }))
        runCurrent()
        requireNotNull(oldProof).resume(Unit)
        runCurrent()

        assertEquals(LayeredAiStage.Blocked("quota_exhausted", 9_000.0), reader.state.value?.stage)
        assertTrue(transport.calls.none { it.startsWith("start:") || it.startsWith("cancel:") })
    }

    @Test
    fun statusDecodesNumericSchemaAndKeepsExactWireIdentity() {
        val response = wireJson.decodeFromString<LayeredGenerationStatus>(
            """{
                "target":{"schemaVersion":3.0,"profile":"arabic-direct-v1","collectionId":"work",
                    "editionId":"exact-edition","arabicManifestSHA256":"${target.arabicManifestSHA256}",
                    "canonicalId":"passage-22","locale":"ru"},
                "phase":"complete","originalRevision":"$original",
                "result":{"content":"Private text","model":"gemini-2.5-flash-lite","expiresAt":5000}
            }"""
        )
        assertEquals(target, response.target)
        assertEquals(3.0, response.target.arguments()["schemaVersion"])
        assertEquals("Private text", response.result?.content)
    }

    private fun selection(renderedPublisher: Boolean = false, isCurrent: () -> Boolean = { true }) =
        LayeredAiSelection(
            target,
            "account-A",
            original,
            "Bukhari · 22",
            translation,
            { renderedPublisher },
            isCurrent
        )

    private class RecordingTransport : LayeredGenerationTransport {
        val calls = mutableListOf<String>()
        val events = MutableSharedFlow<LayeredGenerationStatus?>()
        var statusEvents: Flow<LayeredGenerationStatus?> = events
        var cancelResult: suspend () -> Boolean = { true }
        var publisher = "publisher_missing"
        var eligibility = LayeredGenerationEligibility("eligible")
        var challenge = LayeredGenerationChallenge(
            "challenge",
            GenerationChallenge("challenge", "challenge payload", true, false)
        )
        var beforeProof: suspend () -> Unit = {}
        var startedTarget: LayeredGenerationTarget? = null
        var startedProof: Map<String, String>? = null

        override suspend fun resolveOpened(
            target: LayeredGenerationTarget,
            subject: String?
        ): LayeredGenerationEligibility {
            calls += "opened:${target.locale}:$subject"
            return eligibility
        }

        override suspend fun inspectPublisher(
            target: LayeredGenerationTarget,
            subject: String,
            translationDigest: String?
        ): String {
            calls += "publisher:${target.locale}:$subject:$translationDigest"
            return publisher
        }

        override suspend fun inspect(
            target: LayeredGenerationTarget,
            subject: String
        ): LayeredGenerationEligibility {
            calls += "inspect:${target.locale}"
            return eligibility
        }

        override suspend fun begin(
            target: LayeredGenerationTarget,
            subject: String
        ): LayeredGenerationChallenge {
            calls += "begin:${target.locale}:$subject"
            return challenge
        }

        override suspend fun proof(challenge: GenerationChallenge): Map<String, String> {
            calls += "proof:${challenge.challengeId}"
            beforeProof()
            return mapOf("kind" to "play_integrity", "token" to "proof")
        }

        override suspend fun start(
            target: LayeredGenerationTarget,
            subject: String,
            challengeId: String,
            proof: Map<String, String>
        ): LayeredGenerationAdmission {
            calls += "start:${target.locale}:$subject:$challengeId"
            startedTarget = target
            startedProof = proof
            return LayeredGenerationAdmission("job", "new-job")
        }

        override fun status(jobId: String, subject: String): Flow<LayeredGenerationStatus?> {
            calls += "status:$jobId"
            return statusEvents
        }

        override suspend fun cancel(jobId: String, subject: String): Boolean {
            calls += "cancel:$jobId"
            return cancelResult()
        }
    }
}
