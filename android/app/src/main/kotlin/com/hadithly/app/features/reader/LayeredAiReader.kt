package com.hadithly.app.features.reader

import com.hadithly.app.core.data.CuratedTranslationState
import com.hadithly.app.core.data.LayeredGenerationRejected
import com.hadithly.app.core.data.LayeredGenerationTarget
import com.hadithly.app.core.data.LayeredGenerationTransport
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.firstOrNull
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

internal val layeredAiLocales = listOf(
    "en", "ru", "kk", "ky", "uz", "tr", "id", "ur", "fr", "es-419", "pt-BR", "sw", "hi", "bn",
    "de", "it", "pl", "uk", "fa", "ms", "ha", "so", "zh-Hans", "ja", "ko"
)

internal class LayeredAiSelection(
    val target: LayeredGenerationTarget,
    val subject: String?,
    val originalDigest: String,
    val reference: String,
    val translationDigest: String?,
    val hasRenderedPublisher: () -> Boolean,
    val isCurrent: () -> Boolean,
    val passageId: String? = null
)

internal sealed interface LayeredAiStage {
    data object Checking : LayeredAiStage
    data object Publisher : LayeredAiStage
    data object Eligible : LayeredAiStage
    data object Starting : LayeredAiStage
    data class Pending(val cancelRequested: Boolean = false, val cancelFailed: Boolean = false) :
        LayeredAiStage
    data class Blocked(val reason: String, val retryAt: Double? = null) : LayeredAiStage
    data class Complete(val text: String, val shared: CuratedTranslationState.Shared? = null) :
        LayeredAiStage
}

internal data class LayeredAiPanel(
    val reference: String,
    val locale: String,
    val stage: LayeredAiStage,
    val passageId: String? = null
)

internal class LayeredAiReader(
    private val scope: CoroutineScope,
    private val transport: LayeredGenerationTransport,
    private val clock: () -> Long = System::currentTimeMillis
) {
    private val panel = MutableStateFlow<LayeredAiPanel?>(null)
    val state = panel.asStateFlow()

    private var selection: LayeredAiSelection? = null
    private var work: Job? = null
    private var cancellation: Job? = null
    private var resultDeadline: Job? = null
    private var pendingJobId: String? = null

    fun clear() {
        selection = null
        panel.value = null
        pendingJobId = null
        work?.cancel()
        cancellation?.cancel()
        resultDeadline?.cancel()
        work = null
        cancellation = null
        resultDeadline = null
    }

    fun showUnavailable(reference: String, locale: String, reason: String) {
        clear()
        panel.value = LayeredAiPanel(reference, locale, LayeredAiStage.Blocked(reason))
    }

    fun resolveOpened(
        reading: LayeredAiSelection,
        allowGeneration: Boolean,
        readPublisher: suspend (String) -> Unit = {}
    ) {
        if (selection?.target == reading.target && selection?.subject == reading.subject &&
            selection?.isCurrent?.invoke() == true
        ) {
            return
        }
        clear()
        selection = reading
        if (reading.hasRenderedPublisher()) {
            set(reading, LayeredAiStage.Publisher)
            return
        }
        set(reading, LayeredAiStage.Checking)
        run(reading) {
            val reply = withTimeoutOrNull(15_000) {
                transport.resolveOpened(reading.target, reading.subject)
            }
            requireCurrent(reading)
            when {
                reading.hasRenderedPublisher() -> set(reading, LayeredAiStage.Publisher)
                reply?.state == "publisher" -> {
                    val digest = requireNotNull(reply.manifestSHA256)
                    require(digest.matches(Regex("[a-f0-9]{64}")))
                    readPublisher(digest)
                    requireCurrent(reading)
                    set(reading, LayeredAiStage.Publisher)
                }
                reply?.state == "shared" -> displayShared(reading, reply.translation)
                reply == null || reply.state in lookupFailures ->
                    block(reading, reply?.state, reply?.retryAt)
                reading.subject == null -> block(reading, "sign_in_required")
                reply.state == "job" || reply.state == "private_cached" ->
                    observe(reading, reply.jobId)
                reply.state == "eligible" && reading.target.locale in layeredAiLocales -> {
                    set(reading, LayeredAiStage.Eligible)
                    if (allowGeneration) generate(verifiedPublisherGap = true)
                }
                else -> block(reading, reply.state, reply.retryAt)
            }
        }
    }

    private fun displayShared(
        reading: LayeredAiSelection,
        shared: CuratedTranslationState.Shared?
    ) {
        if (shared == null || shared.locale != reading.target.locale ||
            shared.originalRevision != reading.originalDigest || shared.content.isBlank() ||
            shared.kind !in setOf("community", "gemini_ai") || shared.revisionId.isBlank() ||
            !shared.validUntil.isFinite() || shared.validUntil <= clock()
        ) {
            block(reading, "source_changed")
            return
        }
        set(reading, LayeredAiStage.Complete(shared.content, shared))
        resultDeadline = scope.launch {
            delay((shared.validUntil - clock()).toLong().coerceAtLeast(0))
            block(reading, "superseded")
        }
    }

    fun open(reading: LayeredAiSelection) {
        clear()
        if (reading.subject == null || reading.target.locale !in layeredAiLocales) {
            resolveOpened(reading, allowGeneration = false)
            return
        }
        selection = reading
        panel.value =
            LayeredAiPanel(reading.reference, reading.target.locale, LayeredAiStage.Checking)
        run(reading) {
            if (!publisherAllowsAi(reading)) return@run
            val eligibility =
                withTimeoutOrNull(15_000) { transport.inspect(reading.target, reading.subject) }
            requireCurrent(reading)
            when (eligibility?.state) {
                "shared" -> displayShared(reading, eligibility.translation)
                "eligible" -> set(reading, LayeredAiStage.Eligible)
                "job", "private_cached" -> observe(reading, eligibility.jobId)
                else -> block(reading, eligibility?.state, eligibility?.retryAt)
            }
        }
    }

    fun generate() = generate(verifiedPublisherGap = false)

    private fun generate(verifiedPublisherGap: Boolean) {
        val reading = selection ?: return
        if (reading.subject == null || !isCurrent(reading) ||
            panel.value?.stage != LayeredAiStage.Eligible
        ) {
            return
        }
        set(reading, LayeredAiStage.Starting)
        run(reading) {
            if (!verifiedPublisherGap && !publisherAllowsAi(reading)) return@run
            if (reading.hasRenderedPublisher()) {
                set(reading, LayeredAiStage.Publisher)
                return@run
            }
            val ticket =
                withTimeoutOrNull(15_000) { transport.begin(reading.target, reading.subject) }
            requireCurrent(reading)
            when (ticket?.kind) {
                "existing" -> observe(reading, ticket.jobId)
                "challenge" -> {
                    val challenge = checkNotNull(ticket.challenge)
                    val proof = transport.proof(challenge)
                    requireCurrent(reading)
                    if (reading.hasRenderedPublisher()) {
                        set(reading, LayeredAiStage.Publisher)
                        return@run
                    }
                    val admission = withTimeoutOrNull(30_000) {
                        transport.start(
                            reading.target,
                            reading.subject,
                            challenge.challengeId,
                            proof
                        )
                    }
                    requireCurrent(reading)
                    if (admission?.kind == "job") {
                        observe(reading, admission.jobId)
                    } else {
                        block(reading, admission?.kind)
                    }
                }
                else -> block(reading, ticket?.kind)
            }
        }
    }

    fun cancel() {
        val reading = selection ?: return
        val subject = reading.subject ?: return
        val jobId = pendingJobId ?: return
        val pending = panel.value?.stage as? LayeredAiStage.Pending ?: return
        if (!isCurrent(reading) || pending.cancelRequested || cancellation?.isActive == true) return
        set(reading, LayeredAiStage.Pending(cancelRequested = true))
        cancellation = scope.launch {
            val cancelled = try {
                requireCurrent(reading)
                withTimeoutOrNull(15_000) { transport.cancel(jobId, subject) } == true
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                false
            }
            if (cancelled) delay(CANCEL_CONFIRMATION_MILLIS)
            requireCurrent(reading)
            if (pendingJobId == jobId) {
                set(reading, LayeredAiStage.Pending(cancelFailed = true))
            }
        }
    }

    private fun run(reading: LayeredAiSelection, action: suspend () -> Unit) {
        work?.cancel()
        work = scope.launch {
            try {
                requireCurrent(reading)
                action()
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (error: LayeredGenerationRejected) {
                block(reading, error.block.code, error.block.retryAt)
            } catch (_: Exception) {
                block(reading, "temporary_failure")
            }
        }
    }

    private suspend fun publisherAllowsAi(reading: LayeredAiSelection): Boolean {
        if (reading.hasRenderedPublisher()) {
            set(reading, LayeredAiStage.Publisher)
            return false
        }
        val publisher = withTimeoutOrNull(15_000) {
            transport.inspectPublisher(
                reading.target,
                requireNotNull(reading.subject),
                reading.translationDigest
            )
        }
        requireCurrent(reading)
        if (publisher == "publisher" || reading.hasRenderedPublisher()) {
            set(reading, LayeredAiStage.Publisher)
            return false
        }
        if (publisher != "publisher_missing") {
            block(reading, publisher)
            return false
        }
        return true
    }

    private suspend fun observe(reading: LayeredAiSelection, jobId: String?) {
        if (jobId.isNullOrBlank()) {
            block(reading, "temporary_failure")
            return
        }
        try {
            transport.status(jobId, requireNotNull(reading.subject)).firstOrNull { event ->
                requireCurrent(reading)
                resultDeadline?.cancel()
                pendingJobId = null
                when {
                    reading.hasRenderedPublisher() -> {
                        set(reading, LayeredAiStage.Publisher)
                        true
                    }
                    event == null || event.target != reading.target ||
                        event.originalRevision != reading.originalDigest -> {
                        block(reading, "source_changed")
                        true
                    }
                    event.phase in pendingPhases -> {
                        pendingJobId = jobId
                        val previous = panel.value?.stage as? LayeredAiStage.Pending
                        set(reading, previous ?: LayeredAiStage.Pending())
                        false
                    }
                    event.phase == "complete" -> {
                        val result = event.result
                        if (result == null || !result.expiresAt.isFinite() ||
                            result.expiresAt <= clock() || result.content.isBlank()
                        ) {
                            block(reading, "superseded")
                            true
                        } else {
                            set(reading, LayeredAiStage.Complete(result.content))
                            resultDeadline = scope.launch {
                                delay((result.expiresAt - clock()).toLong().coerceAtLeast(0))
                                block(reading, "superseded")
                            }
                            false
                        }
                    }
                    else -> {
                        block(reading, event.phase, event.retryAt)
                        true
                    }
                }
            }
            when (panel.value?.stage) {
                is LayeredAiStage.Pending, LayeredAiStage.Starting, LayeredAiStage.Checking ->
                    block(reading, "temporary_failure")
                else -> Unit
            }
        } finally {
            if (selection === reading) pendingJobId = null
        }
    }

    private fun block(reading: LayeredAiSelection, reason: String?, retryAt: Double? = null) {
        set(reading, LayeredAiStage.Blocked(reason ?: "temporary_failure", retryAt))
    }

    private fun set(reading: LayeredAiSelection, stage: LayeredAiStage) {
        if (selection !== reading) return
        if (!reading.isCurrent()) {
            clear()
            return
        }
        panel.value =
            LayeredAiPanel(reading.reference, reading.target.locale, stage, reading.passageId)
    }

    private fun isCurrent(reading: LayeredAiSelection) =
        selection === reading && reading.isCurrent()

    private suspend fun requireCurrent(reading: LayeredAiSelection) {
        currentCoroutineContext().ensureActive()
        if (!isCurrent(reading)) throw CancellationException("Reading selection changed")
    }

    private companion object {
        const val CANCEL_CONFIRMATION_MILLIS = 2_000L
        val lookupFailures =
            setOf("temporary_failure", "source_missing", "source_changed", "unavailable")
        val pendingPhases = setOf("queued", "verifying_source", "generating")
    }
}
