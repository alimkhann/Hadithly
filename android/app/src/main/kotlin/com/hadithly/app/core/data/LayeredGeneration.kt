package com.hadithly.app.core.data

import kotlinx.coroutines.flow.Flow
import kotlinx.serialization.Required
import kotlinx.serialization.Serializable

@Serializable
internal data class LayeredGenerationTarget(
    val collectionId: String,
    val editionId: String,
    val arabicManifestSHA256: String,
    val canonicalId: String,
    val locale: String,
    @Required val schemaVersion: Double = 3.0,
    @Required val profile: String = "arabic-direct-v1"
) {
    fun arguments() = mapOf(
        "schemaVersion" to schemaVersion,
        "collectionId" to collectionId,
        "editionId" to editionId,
        "arabicManifestSHA256" to arabicManifestSHA256,
        "canonicalId" to canonicalId,
        "locale" to locale,
        "profile" to profile
    )
}

@Serializable
internal data class LayeredGenerationEligibility(
    val state: String,
    val jobId: String? = null,
    val retryAt: Double? = null,
    val translation: CuratedTranslationState.Shared? = null,
    val manifestSHA256: String? = null
)

@Serializable
internal data class LayeredGenerationChallenge(
    val kind: String,
    val challenge: GenerationChallenge? = null,
    val jobId: String? = null
)

@Serializable
internal data class LayeredGenerationAdmission(val kind: String, val jobId: String? = null)

@Serializable
internal data class LayeredGenerationBlock(val code: String, val retryAt: Double? = null)

internal class LayeredGenerationRejected(val block: LayeredGenerationBlock) : Exception()

@Serializable
internal data class LayeredGenerationStatus(
    val target: LayeredGenerationTarget,
    val originalRevision: String,
    val phase: String,
    val retryAt: Double? = null,
    val result: Result? = null
) {
    @Serializable
    data class Result(val content: String, val expiresAt: Double)
}

internal interface LayeredGenerationTransport {
    suspend fun resolveOpened(
        target: LayeredGenerationTarget,
        subject: String?
    ): LayeredGenerationEligibility

    suspend fun inspectPublisher(
        target: LayeredGenerationTarget,
        subject: String,
        translationDigest: String?
    ): String

    suspend fun inspect(
        target: LayeredGenerationTarget,
        subject: String
    ): LayeredGenerationEligibility?
    suspend fun begin(target: LayeredGenerationTarget, subject: String): LayeredGenerationChallenge
    suspend fun proof(challenge: GenerationChallenge): Map<String, String>
    suspend fun start(
        target: LayeredGenerationTarget,
        subject: String,
        challengeId: String,
        proof: Map<String, String>
    ): LayeredGenerationAdmission

    fun status(jobId: String, subject: String): Flow<LayeredGenerationStatus?>
    suspend fun cancel(jobId: String, subject: String): Boolean
}
