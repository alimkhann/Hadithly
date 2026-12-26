package com.hadithly.app.core.data
import com.hadithly.app.BuildConfig
import com.hadithly.app.core.push.DevicePushProfile
import com.hadithly.app.core.push.PushNotificationManager
import com.hadithly.app.core.widgets.DailyWidgetPayload

import android.content.Context
import com.clerk.convex.createClerkConvexClient
import com.clerk.api.Clerk
import com.clerk.api.network.serialization.ClerkResult
import dev.convex.android.AuthState
import dev.convex.android.ConvexClientWithAuth
import dev.convex.android.ConvexError
import dev.convex.android.ServerError
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.firstOrNull
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import okhttp3.Call
import okhttp3.Callback
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody
import okhttp3.Response
import okio.BufferedSink
import java.io.File
import java.io.IOException
import java.net.URL
import java.util.Base64
import java.util.concurrent.TimeUnit
import kotlin.coroutines.coroutineContext
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import java.time.ZoneId

private const val WARM_COLLECTION_OUTLINE_ACTION = "actions/hadithData:warmCollectionOutline"

internal suspend fun requestWarmCollectionOutline(
    collectionSlug: String,
    request: suspend (String, String) -> Unit
) {
    try {
        request(WARM_COLLECTION_OUTLINE_ACTION, collectionSlug)
    } catch (error: ServerError) {
        coroutineContext.ensureActive()
        val missingAction = "Could not find public function for '$WARM_COLLECTION_OUTLINE_ACTION'."
        if (!error.message.orEmpty().contains(missingAction)) throw error
        request("actions/hadithData:getCollectionOutline", collectionSlug)
    }
}

@kotlinx.serialization.Serializable
data class FolderDeletionResult(val name: String, val hadithIds: List<String>, val deletedAt: Double)

@kotlinx.serialization.Serializable
data class InitialNotificationPreferences(val enabled: Boolean, val dailyTime: String, val initialized: Boolean)

@kotlinx.serialization.Serializable
data class CurrentDailyNotificationUser(
    val clerkId: String,
    val dailyNotificationEnabled: Boolean? = null,
    val dailyNotificationTime: String? = null
)

/**
 * Single gateway to Convex. The app talks only to Convex; Sunnah.now and
 * Gemini live behind Convex actions with server-side keys.
 *
 * Note on numbers: the client encodes Int/Long as the Convex `$integer`
 * wrapper, which `v.number()` validators reject (same trap as on iOS).
 * Numeric arguments travel as Double.
 */
class ConvexRepository internal constructor(
    context: Context,
    val convex: ConvexClientWithAuth<String>
) : LibraryReadTransport,
    LibrarySyncTransport {
    constructor(context: Context) : this(
        context,
        createClerkConvexClient(
            deploymentUrl = BuildConfig.CONVEX_URL,
            context = context.applicationContext
        )
    )

    private val appContext = context.applicationContext
    private val generationRequest = GenerationRequest(appContext)
    private val evidenceUploadClient by lazy {
        OkHttpClient.Builder()
            .connectTimeout(15, TimeUnit.SECONDS)
            .readTimeout(60, TimeUnit.SECONDS)
            .writeTimeout(60, TimeUnit.SECONDS)
            .followRedirects(false)
            .retryOnConnectionFailure(false)
            .build()
    }

    val authState: StateFlow<AuthState<String>> = convex.authState

    val isAuthenticated: Boolean
        get() = convex.authState.value is AuthState.Authenticated

    /** Observes a query with args, re-emitting on server updates. */
    inline fun <reified T> subscribe(name: String, args: Map<String, Any?> = emptyMap()): Flow<T> =
        convex.subscribe<T>(name, args).map { it.getOrThrow() }

    suspend fun mutation(name: String, args: Map<String, Any?> = emptyMap()) {
        withContext(Dispatchers.IO) { convex.mutation(name, args) }
    }

    override val namespace: String get() = BuildConfig.CONVEX_URL
    override fun savedSnapshot(): Flow<SyncSavedSnapshot> = subscribe<SyncSavedSnapshot>("librarySync:savedSnapshot").flowOn(Dispatchers.IO)
    override fun positionsSnapshot(): Flow<SyncPositionsSnapshot> = subscribe<SyncPositionsSnapshot>("librarySync:positionsSnapshot").flowOn(Dispatchers.IO)
    override suspend fun open(): SyncBinding = withContext(Dispatchers.IO) {
        ensureCurrentUser()
        convex.mutation<SyncBinding>("librarySync:openManifestBinding", emptyMap())
    }
    override suspend fun send(capability: String, frame: SyncFrame): SyncExchange = withContext(Dispatchers.IO) {
        convex.mutation<SyncExchange>("librarySync:applyBatch", mapOf("capability" to capability, "frame" to frame.toConvexArgument()))
    }
    override suspend fun retireInvalid(capability: String, frame: SyncFrame): SyncAckReply = withContext(Dispatchers.IO) {
        convex.mutation<SyncAckReply>("librarySync:retireInvalidFrame", mapOf("capability" to capability, "clientKey" to frame.clientKey, "sequence" to frame.sequence))
    }
    override suspend fun poll(capability: String, pending: SyncPending): SyncExchange = withContext(Dispatchers.IO) {
        subscribe<SyncExchange>("librarySync:pollPending", mapOf("capability" to capability, "pending" to pending.toConvexArgument())).firstOrNull() ?: throw LibrarySyncFailure.InvalidReceipt
    }
    override suspend fun outcomePage(capability: String, request: SyncOutcomePageRequest): SyncOutcomePage = withContext(Dispatchers.IO) {
        subscribe<SyncOutcomePage>("librarySync:outcomePage", mapOf("capability" to capability, "request" to request.toConvexArgument())).firstOrNull() ?: throw LibrarySyncFailure.InvalidReceipt
    }
    override fun savedHeads(capability: String): Flow<SavedReadHead> = subscribe<SavedReadHead>("librarySync:savedHead", mapOf("capability" to capability)).flowOn(Dispatchers.IO)
    override suspend fun savedFacts(capability: String, continuation: String?): SavedFactsReply = withContext(Dispatchers.IO) {
        val arguments = mutableMapOf<String, Any?>("capability" to capability)
        if (continuation != null) arguments["continuation"] = continuation
        subscribe<SavedFactsReply>("librarySync:savedFactsPage", arguments).firstOrNull() ?: throw LibrarySyncFailure.InvalidReceipt
    }
    override suspend fun savedReference(capability: String, hadithID: String): SavedReferenceReply = withContext(Dispatchers.IO) {
        subscribe<SavedReferenceReply>("librarySync:savedReference", mapOf("capability" to capability, "hadithId" to hadithID)).firstOrNull() ?: throw LibrarySyncFailure.InvalidReceipt
    }
    override suspend fun savedText(capability: String, hadithID: String): SavedTextReply = withContext(Dispatchers.IO) {
        subscribe<SavedTextReply>("librarySync:savedText", mapOf("capability" to capability, "hadithId" to hadithID)).firstOrNull() ?: throw LibrarySyncFailure.InvalidReceipt
    }
    override suspend fun acknowledge(capability: String, acknowledgement: SyncAcknowledgement): SyncAckReply = withContext(Dispatchers.IO) {
        convex.mutation<SyncAckReply>("librarySync:acknowledge", mapOf("capability" to capability, "acknowledgement" to acknowledgement.toConvexArgument()))
    }

    // Reading

    suspend fun warmCollectionOutline(collectionSlug: String) = withContext(Dispatchers.IO) {
        requestWarmCollectionOutline(collectionSlug) { route, slug ->
            val args = mapOf("collectionSlug" to slug)
            if (route == WARM_COLLECTION_OUTLINE_ACTION) {
                convex.voidAction(route, args)
            } else {
                convex.action<CollectionOutlineResult>(route, args)
            }
        }
    }

    suspend fun getCollectionOutline(
        collectionSlug: String,
        canonicalHadithNumber: String? = null
    ): CollectionOutlineResult = withContext(Dispatchers.IO) {
        val route = "actions/hadithData:getCollectionOutline"
        val args = mapOf("collectionSlug" to collectionSlug)
        if (canonicalHadithNumber == null) {
            return@withContext convex.action<CollectionOutlineResult>(route, args)
        }
        try {
            val exactArgs = args + ("canonicalHadithNumber" to canonicalHadithNumber)
            convex.action<CollectionOutlineResult>(route, exactArgs)
        } catch (error: Exception) {
            coroutineContext.ensureActive()
            if (error is kotlinx.coroutines.CancellationException) throw error
            convex.action<CollectionOutlineResult>(route, args)
        }
    }

    suspend fun getReaderPage(
        collectionSlug: String,
        volumeId: String?,
        page: Int,
        targetHadithNumber: String? = null,
    ): ReaderPageResult {
        val args = mutableMapOf<String, Any?>(
            "collectionSlug" to collectionSlug,
            "page" to (page + 1).toDouble(),
        )
        if (!volumeId.isNullOrBlank()) args["volumeId"] = volumeId
        if (targetHadithNumber != null) args["targetHadithNumber"] = targetHadithNumber
        return withContext(Dispatchers.IO) {
            convex.action<ReaderPageResult>("actions/hadithData:getReaderPage", args)
        }
    }

    suspend fun loadSavedPreview(ref: HadithRef): HadithRef {
        if (ref.arabicText.isNotBlank() && !ref.englishText.isNullOrBlank()) return ref
        val hadith = resolveSavedPreviewSource(ref, exactOnly = false)
        return ref.copy(arabicText = hadith.arabicText, englishText = hadith.englishText)
    }

    /** An explicit Source action requires an exact known provider, not a guess from numbering. */
    suspend fun loadSavedSource(ref: HadithRef): ReaderHadith =
        resolveSavedPreviewSource(ref, exactOnly = true)

    private suspend fun resolveSavedPreviewSource(
        ref: HadithRef,
        exactOnly: Boolean
    ): ReaderHadith {
        if (exactOnly &&
            ref.provider !in ReadingPositionAnchor.providers
        ) {
            error("Saved source is unavailable")
        }
        val number = ref.hadithNumber ?: error("Saved reference is unavailable")
        val volume =
            ref.volumeId
                ?: volumeIdForProviderReference(
                    number,
                    getCollectionOutline(ref.collectionSlug).volumes
                )
                ?: error("Saved hadith is unavailable")
        val expected = ref.provider?.let { "$it:${ref.collectionSlug}:$number" }
        val hadith = getReaderPage(ref.collectionSlug, volume, 0, number).items
            .singleOrNull {
                it.providerHadithId == number && it.collectionSlug == ref.collectionSlug &&
                    (expected == null || it.provider == ref.provider && it.canonicalId == expected)
            } ?: error("Saved hadith is unavailable")
        return hadith
    }

    suspend fun storedReaderTranslation(hadith: ReaderHadith, language: String): ReaderTranslation? = withContext(Dispatchers.IO) {
        subscribe<StoredReaderTranslation?>("translations:getDefaultForProviderRef", mapOf(
            "provider" to hadith.provider, "collectionSlug" to hadith.collectionSlug,
            "providerHadithId" to hadith.providerHadithId, "language" to language,
        )).firstOrNull()?.readerTranslation()
    }

    fun watchCuratedTranslations(
        collectionSlug: String,
        contentVersion: String,
        canonicalIds: List<String>,
        locale: String
    ): Flow<List<CuratedTranslationLookup>> = subscribe<List<CuratedTranslationLookup>>(
        "v2Translations:resolve",
        mapOf(
            "collectionSlug" to collectionSlug,
            "contentVersion" to contentVersion,
            "canonicalIds" to canonicalIds,
            "locale" to locale
        )
    ).flowOn(Dispatchers.IO)

    fun watchPublications(ids: List<String>): Flow<List<PublicationAvailability>> =
        subscribe<List<PublicationAvailability>>("translations:watchPublications", mapOf("translationIds" to ids)).flowOn(Dispatchers.IO)

    suspend fun requestEvidenceAppeal(submissionId: String, reason: String): EvidenceSubmitResult = withContext(Dispatchers.IO) {
        convex.mutation<EvidenceSubmitResult>("evidenceCases:requestAppeal", mapOf("submissionId" to submissionId, "reason" to reason))
    }

    suspend fun savedPreviewTranslation(ref: HadithRef, language: String): ReaderTranslation? {
        val number = ref.hadithNumber ?: return null
        val provider = ref.provider ?: "sunnah_now"
        if (provider !in ReadingPositionAnchor.providers) return null
        val id = "$provider:${ref.collectionSlug}:$number"
        return storedReaderTranslations(listOf(id), language)
            .firstOrNull { it.hadithInternalId == id }?.translation?.readerTranslation()
    }

    suspend fun storedReaderTranslations(hadithInternalIds: List<String>, language: String): List<ReaderDefaultTranslation> =
        withContext(Dispatchers.IO) {
            subscribe<List<ReaderDefaultTranslation>>("translations:getReaderDefaults", mapOf(
                "hadithInternalIds" to hadithInternalIds, "language" to language,
            )).firstOrNull() ?: emptyList()
        }

    suspend fun translationAllowance(owner: String?): TranslationAllowance? =
        withContext(Dispatchers.IO) {
            if (owner == null) return@withContext null
            convex.mutation<TranslationAllowance>(
                "quotas:readTranslationAllowance",
                mapOf("expectedAccountId" to owner)
            )
        }

    suspend fun translateHadith(hadithInternalId: String, targetLanguage: String): ReaderTranslation =
        withContext(Dispatchers.IO) {
            val challenge = convex.mutation<GenerationChallenge>("generationIntegrity:beginChallenge", mapOf(
                "hadithInternalId" to hadithInternalId, "targetLanguage" to targetLanguage,
            ))
            val proof = generationRequest.proof(challenge)
            coroutineContext.ensureActive()
            convex.action<ReaderTranslation>("actions/ai:translateHadith", mapOf(
                "hadithInternalId" to hadithInternalId, "targetLanguage" to targetLanguage,
                "challengeId" to challenge.challengeId, "proof" to proof,
            ))
        }

    suspend fun startCuratedGeneration(target: CuratedGenerationTarget): String? =
        withContext(Dispatchers.IO) {
            val arguments = mapOf("target" to target.arguments())
            val ticket = convex.mutation<CuratedGenerationChallenge>(
                "generationIntegrity:beginV2Challenge",
                arguments
            )
            if (ticket.kind == "cached") return@withContext null
            val challenge = checkNotNull(ticket.challenge) { "AI_SOURCE_UNAVAILABLE" }
            val proof = generationRequest.proof(challenge)
            coroutineContext.ensureActive()
            convex
                .action<CuratedGenerationAdmission>(
                    "actions/v2TranslationGeneration:start",
                    arguments + mapOf("challengeId" to challenge.challengeId, "proof" to proof)
                ).jobId
        }

    fun watchCuratedGeneration(jobId: String): Flow<CuratedGenerationStatus?> =
        subscribe<CuratedGenerationStatus?>(
            "v2TranslationJobs:status",
            mapOf("jobId" to jobId)
        ).flowOn(Dispatchers.IO)

    suspend fun cancelCuratedGeneration(jobId: String): Boolean = withContext(Dispatchers.IO) {
        convex.mutation<Boolean>("v2TranslationJobs:cancel", mapOf("jobId" to jobId))
    }

    internal fun layeredGeneration(automatic: Boolean = false): LayeredGenerationTransport {
        val mode = if (automatic) mapOf("background" to true) else emptyMap()
        return object : LayeredGenerationTransport {
            override suspend fun resolveOpened(
                target: LayeredGenerationTarget,
                subject: String?,
                translationDigest: String?
            ): LayeredGenerationEligibility = withContext(Dispatchers.IO) {
                if (subject != null) requireLayeredGenerationSubject(subject)
                val args = mutableMapOf<String, Any>("target" to target.arguments())
                if (subject != null) args["expectedSubject"] = subject
                if (automatic) {
                    args["background"] = true
                } else {
                    args["manual"] = true
                    if (translationDigest != null) {
                        args["expectedTranslationManifestSHA256"] = translationDigest
                    }
                }
                if (BuildConfig.DEBUG && !BuildConfig.AUTOMATION &&
                    BuildConfig.LOCAL_QA_KEY.isNotEmpty()
                ) {
                    args["localQaKey"] = BuildConfig.LOCAL_QA_KEY
                }
                convex.action<LayeredGenerationEligibility>(
                    "layeredTranslation:resolveOpened",
                    args
                )
            }

            override suspend fun inspectPublisher(
                target: LayeredGenerationTarget,
                subject: String,
                translationDigest: String?
            ): String = withContext(Dispatchers.IO) {
                requireLayeredGenerationSubject(subject)
                val arguments = mapOf("target" to target.arguments(), "expectedSubject" to subject)
                convex.action<String>(
                    "layeredTranslation:inspectPublisher",
                    if (translationDigest == null) {
                        arguments
                    } else {
                        arguments + ("expectedTranslationManifestSHA256" to translationDigest)
                    }
                )
            }

            override suspend fun begin(
                target: LayeredGenerationTarget,
                subject: String
            ): LayeredGenerationChallenge = withContext(Dispatchers.IO) {
                requireLayeredGenerationSubject(subject)
                convex.mutation<LayeredGenerationChallenge>(
                    "generationIntegrity:beginV2Challenge",
                    mapOf("target" to target.arguments(), "expectedSubject" to subject) + mode
                )
            }

            override suspend fun proof(challenge: GenerationChallenge): Map<String, String> {
                // The shipping automatic path uses the same hardware challenge as
                // manual generation; the backend alone permits development proofs.
                return generationRequest.proof(challenge)
            }

            override suspend fun start(
                target: LayeredGenerationTarget,
                subject: String,
                challengeId: String,
                proof: Map<String, String>
            ): LayeredGenerationAdmission = withContext(Dispatchers.IO) {
                requireLayeredGenerationSubject(subject)
                try {
                    convex.action<LayeredGenerationAdmission>(
                        "actions/v2TranslationGeneration:start",
                        mapOf(
                            "target" to target.arguments(),
                            "expectedSubject" to subject,
                            "challengeId" to challengeId,
                            "proof" to proof
                        ) + mode
                    )
                } catch (error: ConvexError) {
                    val blocked = runCatching {
                        Json.decodeFromString<LayeredGenerationBlock>(error.data)
                    }.getOrNull() ?: throw error
                    throw LayeredGenerationRejected(blocked)
                }
            }

            override fun status(jobId: String, subject: String): Flow<LayeredGenerationStatus?> =
                flow {
                    requireLayeredGenerationSubject(subject)
                    subscribe<LayeredGenerationStatus?>(
                        "v2TranslationJobs:status",
                        mapOf("jobId" to jobId)
                    ).combine(authState) { status, _ ->
                        requireLayeredGenerationSubject(subject)
                        // Isolated synthetic responses never belong in the reader,
                        // even if a preview backend happens to have a fixture cached.
                        status?.takeUnless { it.result?.model == "local-fixture" }
                    }.collect { emit(it) }
                }.flowOn(Dispatchers.IO)

            override suspend fun cancel(jobId: String, subject: String): Boolean {
                requireLayeredGenerationSubject(subject)
                return cancelCuratedGeneration(jobId)
            }
        }
    }

    private fun requireLayeredGenerationSubject(subject: String) {
        val token = (authState.value as? AuthState.Authenticated<*>)?.userInfo as? String
        val matched = token?.takeIf { it.length <= 8192 }?.let {
            runCatching {
                val parts = it.split('.', limit = 4)
                if (parts.size != 3) return@runCatching false
                val claims = Json.parseToJsonElement(
                    Base64.getUrlDecoder().decode(parts[1]).decodeToString()
                ) as? JsonObject
                val claim = claims?.get("sub") as? JsonPrimitive
                claim?.isString == true && claim.content == subject
            }.getOrDefault(false)
        }
        if (matched != true) {
            throw LayeredGenerationRejected(LayeredGenerationBlock("sign_in_required"))
        }
    }

    fun observeFirstReading(translationLocale: String): Flow<FirstReadingResult> = subscribe(
        "firstReading:get",
        mapOf(
            "timezone" to ZoneId.systemDefault().id,
            "translationLocale" to translationLocale
        )
    )

    suspend fun getDailyHadith(translationLocale: String): DailyHadith? =
        withContext(Dispatchers.IO) {
            convex.action<DailyHadith?>(
                "actions/daily:getDailyHadith",
                mapOf(
                    "timezone" to ZoneId.systemDefault().id,
                    "translationLocale" to translationLocale,
                ),
            )
        }

    suspend fun getDailyWidgetPayload(
        translationLocale: String,
        arabicVisible: Boolean,
        translationVisible: Boolean,
        timezone: String
    ): DailyWidgetPayload? = withContext(Dispatchers.IO) {
        convex.action<DailyWidgetPayload?>(
            "actions/daily:getDailyWidgetPayload",
            mapOf(
                "timezone" to timezone,
                "translationLocale" to translationLocale,
                "arabicVisible" to arabicVisible,
                "translationVisible" to translationVisible
            )
        )
    }

    /**
     * R6 reader-menu search over cached provider English text only (no AI,
     * no generation). The backend owns the 1..25 clamp and returns [] for
     * blank text; this wrapper short-circuits blank input too so no
     * subscription opens, runs on Dispatchers.IO, and names its return
     * type explicitly (reified-call rule).
     */
    /**
     * O2: latest base manifests for every collection plus the packs for one
     * translation locale. Identity-free server side; one call drives the
     * storage screen without N+1 queries.
     */
    suspend fun getOfflineManifests(
        translationLocale: String?,
    ): com.hadithly.app.core.offline.OfflineManifestsResponse =
        withContext(Dispatchers.IO) {
            val args = mutableMapOf<String, Any?>()
            if (!translationLocale.isNullOrBlank()) args["translationLocale"] = translationLocale
            subscribe<com.hadithly.app.core.offline.OfflineManifestsResponse>(
                "offlineDumps:getOfflineManifests",
                args,
            ).firstOrNull() ?: com.hadithly.app.core.offline.OfflineManifestsResponse()
        }

    suspend fun searchEnglish(
        text: String,
        collectionSlug: String? = null,
        limit: Int = 10,
    ): List<EnglishSearchResult> {
        if (text.isBlank()) return emptyList()
        val args = mutableMapOf<String, Any?>(
            "text" to text,
            "limit" to limit.toDouble(),
        )
        if (!collectionSlug.isNullOrBlank()) args["collectionSlug"] = collectionSlug
        return withContext(Dispatchers.IO) {
            subscribe<List<EnglishSearchResult>>("hadiths:searchEnglish", args).firstOrNull()
                ?: emptyList()
        }
    }

    suspend fun createEvidenceDraft(
        hadithInternalId: String,
        language: String,
        proposedContent: String,
        replacesTranslationId: String?,
        legacySubmissionId: String?,
        draftKey: String,
        items: List<Map<String, Any?>>,
        correction: CuratedCorrectionTarget? = null,
        expectedSubject: String? = null
    ): EvidenceDraftView {
        val args = evidenceTargetArguments(hadithInternalId, language, correction).toMutableMap()
        args += mapOf(
            "proposedContent" to proposedContent,
            "draftKey" to draftKey,
            "items" to items
        )
        if (expectedSubject != null && correction != null) args["expectedSubject"] = expectedSubject
        if (replacesTranslationId != null) args["replacesTranslationId"] = replacesTranslationId
        if (legacySubmissionId != null) args["legacySubmissionId"] = legacySubmissionId
        return withContext(Dispatchers.IO) {
            convex.mutation<EvidenceDraftView>("evidence:createEvidenceDraft", args)
        }
    }

    suspend fun getOwnEvidenceDraft(submissionId: String): EvidenceDraftView? = withContext(Dispatchers.IO) {
        subscribe<EvidenceDraftView>("evidence:getOwnEvidenceDraft", mapOf("submissionId" to submissionId)).firstOrNull()
    }

    private fun evidenceTargetArguments(
        hadithInternalId: String,
        language: String,
        correction: CuratedCorrectionTarget?
    ): Map<String, Any?> = if (correction != null) {
        mapOf("language" to language, "v2Target" to correction.arguments())
    } else {
        mapOf("language" to language, "hadithInternalId" to hadithInternalId)
    }

    suspend fun getOwnEvidenceForTarget(
        hadithInternalId: String,
        language: String,
        correction: CuratedCorrectionTarget? = null
    ): EvidenceDraftView? = withContext(Dispatchers.IO) {
        subscribe<EvidenceDraftView?>(
            "evidence:getOwnEvidenceForTarget",
            evidenceTargetArguments(hadithInternalId, language, correction)
        ).firstOrNull()
    }

    fun observeEvidenceDraft(submissionId: String): Flow<EvidenceDraftView> =
        subscribe<EvidenceDraftView>("evidence:getOwnEvidenceDraft", mapOf("submissionId" to submissionId)).flowOn(Dispatchers.IO)

    suspend fun retryEvidenceProcessing(submissionId: String, itemId: String) = withContext(Dispatchers.IO) {
        convex.mutation<Boolean>("evidenceProcessing:retryOwnEvidenceProcessing", mapOf("submissionId" to submissionId, "itemId" to itemId))
    }

    suspend fun getOwnLegacyProposal(hadithInternalId: String, language: String): LegacyEvidenceProposal? = withContext(Dispatchers.IO) {
        subscribe<LegacyEvidenceProposal?>("evidence:getOwnLegacyProposal", mapOf("hadithInternalId" to hadithInternalId, "language" to language)).firstOrNull()
    }

    suspend fun replaceEvidenceSlot(submissionId: String, itemId: String, descriptor: Map<String, Any?>) = withContext(Dispatchers.IO) {
        convex.mutation<Boolean>("evidence:replaceEvidenceSlot", mapOf("submissionId" to submissionId, "itemId" to itemId, "descriptor" to descriptor))
    }

    suspend fun finalizeEvidenceDraft(submissionId: String): EvidenceSubmitResult = withContext(Dispatchers.IO) {
        convex.mutation<EvidenceSubmitResult>("evidence:finalizeEvidenceDraft", mapOf("submissionId" to submissionId, "contributionConsentVersion" to "e3-contribution-v1"))
    }

    suspend fun deleteEvidenceDraft(submissionId: String) = withContext(Dispatchers.IO) {
        convex.mutation<Boolean>("evidence:deleteEvidenceDraft", mapOf("submissionId" to submissionId))
    }

    suspend fun uploadEvidence(submissionId: String, itemId: String, mime: String, file: File, onProgress: (Double) -> Unit) = withContext(Dispatchers.IO) {
        require(EvidenceClientPolicy.acceptsFileSize(file.length())) { "Each evidence file must be 10 MB or smaller." }
        val token = when (val result = Clerk.auth.getToken()) {
            is ClerkResult.Success -> result.value
            is ClerkResult.Failure -> error("Sign in again to upload evidence.")
        }
        val cloud = BuildConfig.CONVEX_URL
        require(cloud.endsWith(".convex.cloud")) { "Upload endpoint is unavailable." }
        val endpoint = URL(cloud.removeSuffix(".convex.cloud") + ".convex.site/evidence/upload")
        sendEvidenceUpload(endpoint, token, submissionId, itemId, mime, file, onProgress)
    }

    internal suspend fun sendEvidenceUpload(
        endpoint: URL,
        token: String,
        submissionId: String,
        itemId: String,
        mime: String,
        file: File,
        onProgress: (Double) -> Unit
    ) = coroutineScope {
        val fileSize = file.length()
        require(EvidenceClientPolicy.acceptsFileSize(fileSize)) {
            "Each evidence file must be 10 MB or smaller."
        }
        val progress = Channel<Double>(Channel.CONFLATED)
        launch(Dispatchers.Main) {
            for (fraction in progress) onProgress(fraction)
        }
        val content = object : RequestBody() {
            override fun contentType() = mime.toMediaType()
            override fun contentLength() = fileSize
            override fun isOneShot() = true

            override fun writeTo(sink: BufferedSink) {
                file.inputStream().use { input ->
                    val buffer = ByteArray(64 * 1024)
                    var sent = 0L
                    while (true) {
                        val count = input.read(buffer)
                        if (count < 0) break
                        sink.write(buffer, 0, count)
                        sent += count
                        progress.trySend(sent.toDouble() / fileSize)
                    }
                }
            }
        }
        val request = Request.Builder()
            .url(endpoint)
            .header("Authorization", "Bearer $token")
            .header("X-Evidence-Submission-Id", submissionId)
            .header("X-Evidence-Item-Id", itemId)
            .post(content)
            .build()
        try {
            val status = awaitEvidenceUpload(request)
            if (status != 200) error("Evidence upload failed (HTTP $status).")
        } finally {
            progress.close()
        }
    }

    private suspend fun awaitEvidenceUpload(request: Request): Int =
        suspendCancellableCoroutine { continuation ->
            val call = evidenceUploadClient.newCall(request)
            continuation.invokeOnCancellation { call.cancel() }
            call.enqueue(object : Callback {
                override fun onFailure(call: Call, e: IOException) {
                    continuation.resumeWithException(e)
                }

                override fun onResponse(call: Call, response: Response) {
                    continuation.resume(response.use { it.code })
                }
            })
        }

    suspend fun reportTranslation(translationId: String, reason: String): TranslationReportResult =
        withContext(Dispatchers.IO) {
            convex.action<TranslationReportResult>(
                "actions/ai:reportTranslation",
                mapOf("translationId" to translationId, "reason" to reason),
            )
        }

    suspend fun reportSharedTranslation(
        target: CuratedCorrectionTarget,
        expectedSubject: String,
        reason: String
    ): TranslationReportResult = withContext(Dispatchers.IO) {
        convex.mutation<TranslationReportResult>(
            "v2Translations:reportShared",
            target.arguments() + mapOf(
                "expectedSubject" to expectedSubject,
                "reason" to reason
            )
        )
    }

    // Account + guest merge

    suspend fun ensureCurrentUser(preferredLanguage: String? = null, readerPreferences: Map<String, Any?>? = null, capability: String? = null) {
        val args = mutableMapOf<String, Any?>()
        if (preferredLanguage != null) args["preferredLanguage"] = preferredLanguage
        if (capability != null) args["capability"] = capability
        if (readerPreferences != null) args["readerPreferences"] = readerPreferences
        withContext(Dispatchers.IO) {
            convex.mutation<String>("users:ensureCurrentUser", args)
        }
    }

    suspend fun updateReaderPreferences(prefs: Map<String, Any?>, capability: String) =
        mutation("users:updateReaderPreferences", mapOf("readerPreferences" to prefs, "capability" to capability))

    /** One-shot read so the device can adopt the authoritative stored state. */
    suspend fun getCurrentUserPreferences(capability: String): UserPreferencesResult? =
        withContext(Dispatchers.IO) {
            subscribe<UserPreferencesResult>("users:getCurrentUserPreferences", mapOf("capability" to capability)).firstOrNull()
        }

    suspend fun prepareAccountDeletion(): SyncDeletionAuthorization = withContext(Dispatchers.IO) {
        convex.mutation<SyncDeletionAuthorization>("users:prepareAccountDeletion", emptyMap())
    }
    suspend fun deleteCurrentUser(authorization: String): SyncDeletionResult = withContext(Dispatchers.IO) {
        convex.mutation<SyncDeletionResult>("users:deleteCurrentUser", mapOf("authorization" to authorization))
    }

    fun observeSubscriptionStatus() = subscribe<SubscriptionStatusResult>("subscriptions:getStatus")

    suspend fun refreshSubscriptionAccess(expectedAccountId: String): Boolean =
        withContext(Dispatchers.IO) {
            convex.action<Boolean>(
                "actions/subscriptions:refresh",
                mapOf("expectedAccountId" to expectedAccountId)
            )
        }

    /**
     * S1 portable export. Identity-scoped server side: contains only the
     * caller's own data. Callers show an explicit confirm dialog first; a
     * signed-out or expired session must sign in again (reauthentication).
     */
    suspend fun exportUserData(capability: String): kotlinx.serialization.json.JsonObject? =
        withContext(Dispatchers.IO) {
            subscribe<kotlinx.serialization.json.JsonObject>("users:exportCurrentUserData", mapOf("capability" to capability)).firstOrNull()
        }

    suspend fun mergeGuestData(payload: GuestMergePayload): GuestMergeResult {
        val args = mapOf<String, Any?>(
            "bookmarks" to payload.bookmarks.map {
                mapOf<String, Any?>("hadithId" to it.hadithId, "createdAt" to it.createdAt)
            },
            "notes" to payload.notes.map {
                mapOf<String, Any?>(
                    "hadithId" to it.hadithId,
                    "content" to it.content,
                    "createdAt" to it.createdAt,
                    "updatedAt" to it.updatedAt,
                )
            },
            "favorites" to payload.favorites.map {
                mapOf<String, Any?>("hadithId" to it.hadithId, "createdAt" to it.createdAt)
            },
            "readingProgress" to payload.readingProgress.map {
                val position = it.readingPosition
                if (position != null) {
                    mapOf<String, Any?>("position" to position.toWireMap())
                } else {
                    mapOf<String, Any?>(
                        "collectionSlug" to it.collectionSlug,
                        "hadithId" to it.hadithId,
                        "updatedAt" to it.updatedAt,
                    )
                }
            },
            "savedFolders" to payload.savedFolders.map {
                mapOf<String, Any?>("localId" to it.localId, "name" to it.name, "createdAt" to it.createdAt)
            },
            "savedItems" to payload.savedItems.map {
                mapOf<String, Any?>(
                    "hadithId" to it.hadithId,
                    "bookmarkCreatedAt" to it.bookmarkCreatedAt,
                    "favoriteCreatedAt" to it.favoriteCreatedAt,
                    "noteContent" to it.noteContent,
                    "noteCreatedAt" to it.noteCreatedAt,
                    "noteUpdatedAt" to it.noteUpdatedAt,
                    "folderLocalId" to it.folderLocalId,
                    "folderUpdatedAt" to it.folderUpdatedAt,
                    "createdAt" to it.createdAt,
                    "updatedAt" to it.updatedAt,
                ).filterValues { value -> value != null }
            },
        )
        return withContext(Dispatchers.IO) {
            convex.mutation<GuestMergeResult>("guestMerge:mergeGuestData", args)
        }
    }

    // Personal data (signed in)

    suspend fun toggleBookmark(hadithId: String) =
        mutation("library:toggleSavedBookmark", mapOf("hadithId" to hadithId))

    suspend fun toggleFavorite(hadithId: String) =
        mutation("library:toggleSavedFavorite", mapOf("hadithId" to hadithId))

    suspend fun upsertNote(hadithId: String, content: String) =
        mutation("library:upsertSavedNote", mapOf("hadithId" to hadithId, "content" to content))

    suspend fun deleteNote(hadithId: String) =
        mutation("library:deleteSavedNote", mapOf("hadithId" to hadithId))

    suspend fun restoreSavedFacet(hadithId: String, facet: String, createdAt: Double, content: String? = null, updatedAt: Double? = null) {
        val args = mutableMapOf<String, Any?>("hadithId" to hadithId, "facet" to facet, "createdAt" to createdAt)
        if (content != null) args["content"] = content
        if (updatedAt != null) args["updatedAt"] = updatedAt
        mutation("library:restoreSavedFacet", args)
    }

    suspend fun createSavedFolder(name: String) =
        mutation("library:createSavedFolder", mapOf("name" to name))

    suspend fun assignSavedFolder(hadithId: String, folderId: String?) =
        mutation("library:assignSavedFolder", mapOf("hadithId" to hadithId, "folderId" to folderId))

    suspend fun deleteSavedFolder(folderId: String): FolderDeletionResult =
        withContext(Dispatchers.IO) { convex.mutation<FolderDeletionResult>("library:deleteSavedFolder", mapOf("folderId" to folderId)) }

    suspend fun restoreSavedFolder(name: String, hadithIds: List<String>, deletedAt: Double) =
        mutation("library:restoreSavedFolder", mapOf("name" to name, "hadithIds" to hadithIds, "deletedAt" to deletedAt))

    suspend fun saveReadingProgress(position: ReadingPosition) =
        mutation(
            "library:saveReadingProgress",
            mapOf("position" to position.toWireMap()),
        )

    // Notifications

    suspend fun savePushToken(token: String, profile: DevicePushProfile) =
        mutation(
            "library:savePushToken",
            mapOf(
                "token" to token,
                "platform" to "android",
                "timezone" to profile.timezoneId,
                "uiLocale" to profile.uiLocale,
                "translationLocale" to profile.translationLocale,
                "tzOffsetMinutes" to PushNotificationManager.timezoneOffsetMinutes(),
            ),
        )

    suspend fun currentDailyNotificationUser(): CurrentDailyNotificationUser? =
        withContext(Dispatchers.IO) {
            kotlinx.coroutines.withTimeout(8_000) {
                subscribe<CurrentDailyNotificationUser?>("users:getCurrentUser").firstOrNull()
            }
        }

    suspend fun setDailyNotification(
        enabled: Boolean,
        dailyTime: String,
        profile: DevicePushProfile,
        capability: String? = null
    ) = withContext(Dispatchers.IO) {
        convex.mutation<Double>(
            "library:setDailyNotification",
            mapOf(
                "enabled" to enabled,
                "dailyTime" to dailyTime,
                "timezone" to profile.timezoneId,
                "uiLocale" to profile.uiLocale,
                "translationLocale" to profile.translationLocale,
                "tzOffsetMinutes" to PushNotificationManager.timezoneOffsetMinutes()
            ) + (capability?.let { mapOf("capability" to it) } ?: emptyMap())
        )
    }

    suspend fun initializeDailyNotification(
        capability: String,
        profile: DevicePushProfile
    ): InitialNotificationPreferences = withContext(Dispatchers.IO) {
        convex.mutation<InitialNotificationPreferences>(
            "library:initializeDailyNotification",
            mapOf(
                "capability" to capability,
                "timezone" to profile.timezoneId,
                "uiLocale" to profile.uiLocale,
                "translationLocale" to profile.translationLocale,
                "tzOffsetMinutes" to PushNotificationManager.timezoneOffsetMinutes()
            )
        )
    }
}
