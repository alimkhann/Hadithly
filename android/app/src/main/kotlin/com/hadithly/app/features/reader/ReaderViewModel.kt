package com.hadithly.app.features.reader

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.clerk.api.Clerk
import com.hadithly.app.HadithlyApplication
import com.hadithly.app.core.data.CollectionOutlineResult
import com.hadithly.app.core.data.CuratedCorrectionTarget
import com.hadithly.app.core.data.CuratedGenerationStatus
import com.hadithly.app.core.data.CuratedGenerationTarget
import com.hadithly.app.core.data.CuratedTranslationState
import com.hadithly.app.core.data.EnglishSearchResult
import com.hadithly.app.core.data.HadithRef
import com.hadithly.app.core.data.LayeredGenerationTarget
import com.hadithly.app.core.data.LibrarySyncSession
import com.hadithly.app.core.data.OutlineChapter
import com.hadithly.app.core.data.OutlineVolume
import com.hadithly.app.core.data.PublicationAvailability
import com.hadithly.app.core.data.ReaderDefaultTranslation
import com.hadithly.app.core.data.ReaderEntryPassage
import com.hadithly.app.core.data.ReaderHadith
import com.hadithly.app.core.data.ReaderPageContentStore
import com.hadithly.app.core.data.ReaderPageResult
import com.hadithly.app.core.data.ReaderPrefetch
import com.hadithly.app.core.data.ReaderTarget
import com.hadithly.app.core.data.ReaderTargetResolver
import com.hadithly.app.core.data.ReaderTargetSource
import com.hadithly.app.core.data.ReaderTranslation
import com.hadithly.app.core.data.ReadingLayout
import com.hadithly.app.core.data.ReadingPosition
import com.hadithly.app.core.data.ReadingPositionAnchor
import com.hadithly.app.core.data.ReadingWidthClass
import com.hadithly.app.core.data.TranslationAllowance
import com.hadithly.app.core.data.TranslationFailure
import com.hadithly.app.core.data.matchesEntryPage
import com.hadithly.app.core.data.matchesSavedEntry
import com.hadithly.app.core.data.volumeIdForProviderReference
import com.hadithly.app.core.links.CanonicalHadithLink
import com.hadithly.app.core.offline.DevelopmentContent
import com.hadithly.app.core.offline.LayeredPassageLocation
import com.hadithly.app.core.offline.LayeredReaderSession
import com.hadithly.app.core.offline.LayeredReadingTranslation
import com.hadithly.app.core.offline.LayeredTranslationOption
import com.hadithly.app.core.offline.OfflineDumps
import com.hadithly.app.core.offline.OfflineManifest
import com.hadithly.app.core.offline.ReviewedTopicLanding
import com.hadithly.app.core.offline.isLayeredNetworkUnavailable
import com.hadithly.app.core.preferences.PublishedReadingSource
import com.hadithly.app.core.preferences.ReaderPageTurn
import com.hadithly.app.core.preferences.UnifiedReadingProfile
import com.hadithly.app.core.session.currentLibrarySession
import com.hadithly.app.core.widgets.continueWidgetKey
import com.hadithly.app.features.activity.currentReadingWidgetScope
import com.hadithly.app.features.library.libraryWorkIdentity
import com.hadithly.app.features.widgets.makeContinueExcerpt
import com.hadithly.app.features.widgets.publishContinueExcerpt
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.firstOrNull
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.withTimeoutOrNull

/** Per-hadith AI translation state, keyed by the hadith's internal id. */
sealed interface TranslationUiState {
    data object Loading : TranslationUiState
    data class Loaded(val translation: ReaderTranslation) : TranslationUiState
    data class Failed(val failure: TranslationFailure) : TranslationUiState
}

data class ReaderTranslationReads(
    val defaults: suspend (List<ReaderHadith>, String) -> List<ReaderDefaultTranslation>,
    val publications: (List<String>) -> Flow<List<PublicationAvailability>>,
)

data class ReaderTranslationRequests(
    val isSignedIn: () -> Boolean,
    val stored: suspend (ReaderHadith, String) -> ReaderTranslation?,
    val generate: suspend (String, String) -> ReaderTranslation,
    val allowance: suspend (String?) -> TranslationAllowance?
)

/**
 * Drives the reader: loads the collection outline, pages hadiths by content
 * size through getReaderPage, prefetches forward, and pulls AI translations
 * for the chosen language with graceful quota/sign-in handling. Also owns
 * bookmark/favorite/note toggles and private progress saves. Port of the
 * iOS ReaderModel.
 */
class ReaderViewModel(
    private val app: HadithlyApplication,
    private val collectionSlug: String,
    private val openVolumeId: String?,
    private val openHadithNumber: String?,
    private val openPosition: ReadingPosition?,
    private val targetSource: ReaderTargetSource,
    val library: com.hadithly.app.core.data.UserLibraryModel = app.library,
    private val outlineLoader: suspend () -> CollectionOutlineResult = {
        app.repository.getCollectionOutline(
            collectionSlug,
            openHadithNumber.takeIf {
                targetSource == ReaderTargetSource.TODAY ||
                    targetSource == ReaderTargetSource.NOTIFICATION ||
                    targetSource == ReaderTargetSource.WIDGET ||
                    targetSource == ReaderTargetSource.CANONICAL_LINK
            }
        )
    },
    private val pageLoader: suspend (String, Int, String?) -> ReaderPageResult = { volume, page, target ->
        app.repository.getReaderPage(collectionSlug, volume, page, target)
    },
    pageStore: ReaderPageContentStore? = null,
    private val offlineStore: com.hadithly.app.core.offline.OfflineStore = app.offline,
    private val translationReads: ReaderTranslationReads = ReaderTranslationReads(
        defaults = { hadiths, language -> app.repository.storedReaderTranslations(hadiths.map { it.internalId }, language) },
        publications = { ids -> app.repository.watchPublications(ids) },
    ),
    private val searchLoader: suspend (String) -> List<EnglishSearchResult> = { app.repository.searchEnglish(it, collectionSlug) },
    private val translationRequests: ReaderTranslationRequests = ReaderTranslationRequests(
        isSignedIn = app::isSignedIn,
        stored = app.repository::storedReaderTranslation,
        generate = app.repository::translateHadith,
        allowance = app.repository::translationAllowance,
    ),
    private val hasDefaultNetwork: () -> Boolean = {
        val connectivity = app.getSystemService(android.net.ConnectivityManager::class.java)
        connectivity == null || connectivity.activeNetwork != null
    },
    private val openGuestPosition: com.hadithly.app.core.offline.GuestLayeredContinue? = null,
    private val openGuestEpoch: Long? = null,
    private val savedHadithId: String? = null,
    private val exactPassage: ReaderEntryPassage? = null,
    private val reviewedTopic: ReviewedTopicLanding? = null,
    private val savedReferenceProvider: String? = null
) : ViewModel() {
    private var guestLandingPending = false
    private var measuredGuestCapture: MeasuredGuestCapture? = null
    private var recentWindowCapture: RecentWindowCapture? = null
    private data class WidgetCapture(
        val row: ReaderHadith,
        val key: String,
        val resumeCollection: String,
        val scope: String
    )
    private var widgetCapture: WidgetCapture? = null

    private data class RecentWindowCapture(
        val session: LayeredReaderSession,
        val row: ReaderHadith,
        val position: ReadingPosition,
        val guestEpoch: Long,
        val language: String,
        val profile: UnifiedReadingProfile
    )

    private data class GuestVisiblePosition(
        val session: LayeredReaderSession,
        val row: ReaderHadith,
        val block: LayeredPublishedPassage,
        val language: String,
        val showsArabic: Boolean,
        val translated: Boolean,
        val offset: Double
    )

    private class MeasuredGuestCapture(
        val visible: GuestVisiblePosition,
        val order: com.hadithly.app.core.offline.GuestContinueAccess.Capture,
        var submitted: Boolean = false
    )
    private var guestResumeBlock: LayeredPublishedPassage? = null
    private val isDevelopmentContent = collectionSlug == DevelopmentContent.SLUG ||
        offlineStore.isPublishedCollection(collectionSlug)
    private var developmentManifest: OfflineManifest? = null
    private val isLayeredCandidate: Boolean get() = offlineStore.isLayeredCollection(collectionSlug)
    private var layeredSession: LayeredReaderSession? = null
    private val layeredAccount = LayeredReaderAccountBinding(currentLibrarySession())
    private var openingLayeredBinding: LayeredReaderAccountBinding.Snapshot? = null
    private var layeredSessionBinding: LayeredReaderAccountBinding.Snapshot? = null
    private var layerRebound = false
    private class LayeredAccountChanged : CancellationException("Reader account changed")
    private var layeredPages: ReaderPageContentStore? = null
    private var firstLayeredTarget: LayeredPassageLocation? = null
    val isLayeredReading: Boolean get() = layeredSession != null
    private val _layeredSearchRevision = MutableStateFlow(0)
    internal val layeredSearchRevision = _layeredSearchRevision.asStateFlow()

    private val readingWorkId = libraryWorkIdentity(collectionSlug)
    private var readingProfileSubject: String? = null
    private var searchSelection: LayeredSearchSelection? = null
    private var loadedTranslationChoices = false
    private val openedTranslation = LayeredAiReader(
        viewModelScope,
        app.repository.layeredGeneration(automatic = true)
    )
    internal val openedTranslationState = openedTranslation.state
    private var settledPassage: ReaderHadith? = null
    private val layeredAi = LayeredAiReader(viewModelScope, app.repository.layeredGeneration())
    internal val layeredAiState = layeredAi.state
    private var layeredAiPassage: ReaderHadith? = null

    data class LayeredSearchSelection(
        val canonicalId: String,
        val locale: String,
        val digest: String
    )

    private fun observeLayeredReaderAccount(current: LibrarySyncSession?) {
        if (!layeredAccount.observe(current)) return
        if (openingLayeredBinding != null || layeredSession != null) {
            layerRebound = true
            closeCuratedReading(accountChanged = true)
        }
    }

    private fun isLiveLayeredSession(): Boolean {
        val binding = layeredSessionBinding ?: return false
        return layeredAccount.isCurrent(binding, currentLibrarySession()) &&
            layeredSession?.isCurrentAccount() == true
    }

    fun refreshLayeredAuthorization() {
        observeLayeredReaderAccount(currentLibrarySession())
        val session = layeredSession ?: return
        if (!isLiveLayeredSession()) {
            closeCuratedReading()
            return
        }
        if (reviewedTopic != null) {
            val scope = reviewedTopic.scope
            if (offlineStore.publisherTopicScope(
                    scope.collection,
                    scope.locale,
                    scope.topicDigest
                ) !=
                scope
            ) {
                closeCuratedReading()
            }
            return
        }
        if (!hasDefaultNetwork()) return
        val current = _state.value
        val visible = current.publishedPassages.values.flatMap { listOf(it.primary, it.comparison) }
            .filterIsInstance<LayeredReadingTranslation.Available>().groupBy { it.option.locale }
        val locales = (
            visible.keys + listOfNotNull(
                current.language,
                current.readingProfile.comparison?.locale,
                searchSelection?.locale
            )
            ).distinct()
        curatedAccessJob?.cancel()
        clearNeighborPublications()
        curatedAccessJob = viewModelScope.launch {
            for (locale in locales) {
                try {
                    session.refreshAccess(
                        locale,
                        visibleDigests = visible[locale].orEmpty().map {
                            it.option.manifestDigest
                        }.toSet(),
                        onTranslationDenial = { digest ->
                            if (layeredSession === session) {
                                turns.discardTranslations()
                                _state.update { clearUnavailableDigest(it, digest) }
                            }
                        }
                    ) { denial ->
                        if (layeredSession === session) {
                            val revokedPack = denial == LayeredReaderSession.Denial.TRANSLATION
                            if (denial == LayeredReaderSession.Denial.ARABIC ||
                                session.isRecent && revokedPack
                            ) {
                                closeCuratedReading()
                            } else {
                                turns.discardTranslations()
                                _layeredSearchRevision.update { it + 1 }
                            }
                        }
                    }
                } catch (cancelled: CancellationException) {
                    throw cancelled
                } catch (_: Exception) {
                    if (layeredSession === session &&
                        !session.isCurrentAccount()
                    ) {
                        closeCuratedReading()
                    }
                }
                if (layeredSession !== session) break
            }
            if (layeredSession === session) cacheAdjacentVolumes()
        }
        _state.update { it.copy(preparedCacheRevision = it.preparedCacheRevision + 1) }
    }

    suspend fun loadLayeredVolumeTitle(volumeId: String, cachedOnly: Boolean = false) {
        val session = layeredSession ?: return
        if (_state.value.volumes.firstOrNull { it.volumeId == volumeId }?.title != "") return
        val title = try {
            session.volumeTitle(volumeId, cachedOnly) ?: return
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            return
        }
        if (layeredSession !== session) return
        _state.update { state ->
            state.copy(
                volumes = state.volumes.map { volume ->
                    if (volume.volumeId == volumeId) volume.copy(title = title) else volume
                }
            )
        }
    }

    fun contentsTranslation(): LayeredTranslationOption? {
        val current = _state.value
        val row = positionedHadith() ?: return null
        val primary = current.publishedPassages[row.internalId]?.primary
            as? LayeredReadingTranslation.Available ?: return null
        return primary.option.takeIf {
            current.language == it.locale && primary.expiresAt > System.currentTimeMillis()
        }
    }

    suspend fun chapterTitles(volume: String, digest: String): Map<String, String> {
        val session = layeredSession ?: return emptyMap()
        val titles = session.chapterTitles(volume, digest)
        return if (layeredSession === session && session.isCurrentAccount()) titles else emptyMap()
    }

    suspend fun loadLayeredContents(volumeId: String) {
        val session = layeredSession ?: return
        val volume = _state.value.volumes.firstOrNull { it.volumeId == volumeId } ?: return
        if (volume.chapters.isNotEmpty()) return
        val chapters = try {
            session.contents(volumeId)
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            return
        }
        if (layeredSession !== session) return
        _state.update { state ->
            state.copy(
                volumes = state.volumes.map { current ->
                    if (current.volumeId == volumeId) current.copy(chapters = chapters) else current
                }
            )
        }
    }
    suspend fun loadLayeredLocales() {
        val session = layeredSession ?: return
        val choices = session.translationChoices(reviewedTopic == null && hasDefaultNetwork())
        if (layeredSession !== session || !isLiveLayeredSession()) return
        loadedTranslationChoices = true
        _state.update {
            it.copy(layeredLocales = choices.locales, translationOptions = choices.options)
        }
    }

    fun choosePublishedSource(option: LayeredTranslationOption?) {
        val current = _state.value
        if (option != null && option !in current.translationOptions) return
        if (option != null && option.locale != current.language) return
        changeReadingProfile(explicitDefaultSource = option == null) {
            it.copy(
                preferredSource = option?.let { source ->
                    PublishedReadingSource(source.locale, source.manifestDigest)
                },
                fillsMissing = false
            )
        }
    }

    internal suspend fun downloadEstimate(source: PublishedReadingSource?): Long? {
        val session = layeredSession ?: return null
        if (!hasDefaultNetwork()) return null
        return try {
            session.downloadBytes(source?.locale, source?.manifestDigest)
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            null
        }
    }

    internal fun downloadReference(source: PublishedReadingSource?) = layeredSession?.let {
        offlineStore.downloadLayered(
            collectionSlug,
            source?.locale,
            it.referenceDigest,
            source?.manifestDigest
        )
    }

    fun setPublishedFallback(enabled: Boolean) = changeReadingProfile {
        it.copy(fillsMissing = enabled)
    }

    fun chooseComparison(option: LayeredTranslationOption?) {
        val current = _state.value
        val preferredDigest = current.readingProfile.preferredFor(current.language)?.manifestDigest
        val defaultDigest = current.translationOptions.singleOrNull {
            it.locale == current.language && it.isDefault != false
        }?.manifestDigest
        val excluded = preferredDigest ?: defaultDigest
        if (option != null &&
            (
                option !in current.translationOptions ||
                    option.manifestDigest == excluded ||
                    (option.locale == current.language && excluded == null)
                )
        ) {
            return
        }
        changeReadingProfile {
            it.copy(
                comparison = option?.let { source ->
                    PublishedReadingSource(source.locale, source.manifestDigest)
                }
            )
        }
    }

    private fun changeReadingProfile(
        explicitDefaultSource: Boolean = false,
        transform: (UnifiedReadingProfile) -> UnifiedReadingProfile
    ) {
        if (layeredSession == null) return
        val current = _state.value
        val updated = transform(current.readingProfile)
        val profileChanged = updated != current.readingProfile
        if (!acceptsPublishedSourceChange(
                profileChanged,
                searchSelection != null,
                explicitDefaultSource,
                guestResumeBlock != null && openGuestPosition?.translation != null
            )
        ) {
            return
        }
        if (profileChanged) {
            if (!persistReadingProfile(updated)) return
        } else if (!isLiveLayeredSession() ||
            currentLibrarySession()?.subject != readingProfileSubject
        ) {
            return
        }
        guestResumeBlock = null
        turns.clear()
        searchSelection = null
        cancelTranslationRun()
        _layeredSearchRevision.update { it + 1 }
        _state.update {
            it.copy(
                readingProfile = updated,
                publishedPassages = emptyMap(),
                translations = emptyMap(),
                searchSelection = null
            )
        }
        scheduleTranslationsForCurrentPage()
    }

    internal fun rememberReferenceEdition(slug: String): Boolean {
        if (libraryWorkIdentity(slug) != readingWorkId || slug == collectionSlug) return false
        val profile = _state.value.readingProfile.copy(referenceEdition = slug)
        return persistReadingProfile(profile.forReference(slug))
    }

    internal fun setLayeredTextVisibility(arabic: Boolean?, translation: Boolean?): Boolean {
        val current = _state.value.readingProfile
        val legacy = app.preferences.preferences.value
        val nextArabic = arabic ?: current.arabicVisible ?: legacy.arabicVisible
        val previousTranslation = current.translationVisible ?: legacy.translationVisible
        val nextTranslation = translation ?: previousTranslation
        if (!nextArabic && !nextTranslation) return false
        val next = current.copy(arabicVisible = nextArabic, translationVisible = nextTranslation)
        if (!persistReadingProfile(next)) return false
        val releasesGuestPin = guestResumeBlock != null
        guestResumeBlock = null
        turns.clear()
        _state.update { it.copy(readingProfile = next) }
        if (releasesGuestPin || nextTranslation != previousTranslation) {
            scheduleTranslationsForCurrentPage()
        }
        return true
    }

    private fun persistReadingProfile(profile: UnifiedReadingProfile): Boolean {
        if (!isLiveLayeredSession() ||
            currentLibrarySession()?.subject != readingProfileSubject
        ) {
            return false
        }
        app.preferences.setReadingProfile(readingWorkId, readingProfileSubject, profile)
        return true
    }

    val publishedTranslationLocales: List<String>?
        get() = if (layeredSession !=
            null
        ) {
            (_state.value.layeredLocales + layeredAiLocales).distinct()
        } else {
            developmentManifest?.takeIf {
                it.offlineAccessUntil == null
            }?.locales?.map { it.locale }
        }
    private val entryPages =
        pageStore?.takeUnless { isDevelopmentContent || isLayeredCandidate }
            ?: ReaderPageContentStore { request ->
                if (isDevelopmentContent) {
                    val manifest =
                        developmentManifest
                            ?: throw java.io.IOException("Content manifest unavailable")
                    offlineStore.developmentPage(
                        manifest,
                        request.volume,
                        request.index,
                        request.target,
                        cachedOnly = manifest.offlineAccessUntil != null && !hasDefaultNetwork()
                    )
                } else {
                    pageLoader(request.volume, request.index, request.target)
                }
            }.also { it.beginReading() }
    private val pageStore: ReaderPageContentStore get() = layeredPages ?: entryPages

    private val measurement = com.hadithly.app.core.analytics.ReaderMeasurement()
    private var usedOfflineForEntry = false
    private var initialTargetInspected = false
    fun beginMeasurement() {
        emitMeasurement(measurement.begin(Clerk.user == null, openPosition != null, targetSource == ReaderTargetSource.NOTIFICATION))
        if (_state.value.phase is Phase.Failed) emitMeasurement(measurement.failure())
    }
    private fun emitMeasurement(facts: List<com.hadithly.app.core.analytics.AnalyticsMetric>) { facts.forEach(app.analytics::record) }
    fun endMeasurement() { emitMeasurement(measurement.close()); app.analytics.flush() }
    private fun readable(hadith: ReaderHadith): Boolean {
        val preferences = app.preferences.preferences.value
        val state = _state.value
        val profile = state.readingProfile.takeIf { layeredSession != null }
        val showArabic = profile?.arabicVisible ?: preferences.arabicVisible
        if (publishedArabicVisible(hadith.provider == "layered", state.language, showArabic) &&
            hadith.arabicText.isNotEmpty()
        ) {
            return true
        }
        if (!(profile?.translationVisible ?: preferences.translationVisible)) return false
        val translation = (_state.value.translations[hadith.internalId] as? TranslationUiState.Loaded)?.translation
        if (_state.value.curatedTranslations[hadith.internalId]?.translation != null ||
            _state.value.curatedGeneration[hadith.internalId]?.result != null
        ) {
            return true
        }
        return translation?.translation?.isNotEmpty() == true ||
            _state.value.language == "en" && !hadith.englishText.isNullOrEmpty()
    }
    fun observeVisibleEntry(providerHadithId: String, minY: Double, height: Double, viewport: Double) {
        val hadith = currentPageHadiths().firstOrNull { it.providerHadithId == providerHadithId } ?: return
        if (_state.value.verticalLanding != null || minY >= viewport || minY + height <= 0 || !readable(hadith)) return
        val wasRendered = measurement.rendered
        emitMeasurement(measurement.visible(usedOfflineForEntry))
        if (!wasRendered && measurement.rendered) app.analytics.firstReaderSucceeded()
    }
    fun inspectInitialTarget(anchors: List<Triple<String, Double, Double>>, viewport: Double) {
        if (initialTargetInspected) return
        initialTargetInspected = true
        val expected = openPosition?.anchor?.providerHadithId ?: if (targetSource == ReaderTargetSource.NOTIFICATION) openHadithNumber else null
        val anchor = anchors.firstOrNull { it.first == expected }
        val desired = openPosition?.normalizedOffset ?: 0.0
        val exact = anchor != null && anchor.second < viewport && anchor.second + anchor.third > 0 &&
            kotlin.math.abs(anchor.second + desired * anchor.third) <= 8.0 * app.resources.displayMetrics.density
        emitMeasurement(measurement.settleTarget(exact)); app.analytics.flush()
    }

    enum class OpeningFailure {
        Connection,
        Outline,
        Page,
        ExactPassage,
        EmptyOutline,
        EmptyPage;

        fun resolving(error: Exception): OpeningFailure = when (error) {
            is java.net.UnknownHostException, is java.net.ConnectException -> Connection
            else -> this
        }
    }

    sealed interface Phase {
        data object LoadingOutline : Phase
        data object Reading : Phase
        data class Failed(val failure: OpeningFailure) : Phase
    }

    data class ReaderState(
        val phase: Phase = Phase.LoadingOutline,
        val volumes: List<OutlineVolume> = emptyList(),
        val pages: List<ReaderPageResult> = emptyList(),
        val selectedVolumeId: String? = null,
        val isLoadingPage: Boolean = false,
        val pageIndex: Int = 0,
        val chromeVisible: Boolean = true,
        val speechPassage: String? = null,
        val speechHighlight: String? = null,
        val language: String = "en",
        val translations: Map<String, TranslationUiState> = emptyMap(),
        val curatedTranslations: Map<String, CuratedTranslationState> = emptyMap(),
        val layeredLocales: List<String> = listOf("ar"),
        val readingProfile: UnifiedReadingProfile = UnifiedReadingProfile(),
        val publishedPassages: Map<String, LayeredPublishedPassage> = emptyMap(),
        val translationOptions: List<LayeredTranslationOption> = emptyList(),
        val referenceSubtitle: String? = null,
        val searchSelection: LayeredSearchSelection? = null,
        val curatedGeneration: Map<String, CuratedGenerationStatus> = emptyMap(),
        val startingCuratedGeneration: Set<String> = emptySet(),
        val translationAllowances: Map<String, com.hadithly.app.core.data.TranslationAllowance> =
            emptyMap(),
        val verticalLanding: ReaderVerticalLandingRequest? = null,
        val pendingTurn: PendingTurn? = null,
        val preparedCacheRevision: Long = 0,
    )

    private val _state = MutableStateFlow(ReaderState(language = app.preferences.preferences.value.translationLocale))
    val state: StateFlow<ReaderState> = _state

    sealed interface JumpPageSource {
        data class Live(val contentVersion: String?, val paginationVersion: Double?) : JumpPageSource
        data class Offline(val contentVersion: String) : JumpPageSource
    }
    data class JumpPageCount(val count: Int, val source: JumpPageSource)
    data class JumpDestination(val volumeId: String, val pageIndex: Int, val pageCount: JumpPageCount)

    sealed interface TurnTarget {
        data class Page(val volume: String, val index: Int) : TurnTarget
        data class VolumeEdge(val volume: String, val edge: ReaderViewModel.VolumeEdge) : TurnTarget
        data class Jump(val destination: JumpDestination) : TurnTarget
    }
    enum class TurnStatus { LOADING, FAILED }
    data class PendingTurn(val id: Int, val target: TurnTarget, val status: TurnStatus)
    private data class ResolvedTurn(val volume: String, val index: Int, val page: ReaderPageResult)
    internal data class PreparedPage(
        val volume: String,
        val index: Int,
        val page: ReaderPageResult,
        val landing: ReaderVerticalLandingRequest,
        val originVolume: String,
        val originIndex: Int,
        val originPage: ReaderPageResult,
        val epoch: Long,
        val window: ReaderPassageWindow? = null
    )
    private var preparedEpoch = 0L
    private var window: ReaderPassageWindow? = null
    private val turns = ReaderPassageWindow.Turns()
    private var windowLayout: ReaderPassageWindow.Layout? = null
    private data class NeighborScope(
        val session: LayeredReaderSession,
        val revision: Int,
        val epoch: Long,
        val language: String,
        val profile: UnifiedReadingProfile,
        val search: LayeredSearchSelection?,
        val translationVisible: Boolean,
        val guestPin: String?,
        val authorization: Job?
    )
    private val neighborPublications = ReaderNeighborPublications<NeighborScope>()
    private val neighborJobs = mutableMapOf<Pair<String, Int>, Job>()
    private val neighborAttempted = mutableSetOf<Pair<String, Int>>()
    private var neighborJobScope: NeighborScope? = null

    private fun neighborScope(session: LayeredReaderSession): NeighborScope {
        val state = _state.value
        return NeighborScope(
            session,
            _layeredSearchRevision.value,
            preparedEpoch,
            state.language,
            state.readingProfile,
            state.searchSelection,
            state.readingProfile.translationVisible
                ?: app.preferences.preferences.value.translationVisible,
            openGuestPosition?.canonicalId.takeIf { guestResumeBlock != null },
            curatedAccessJob
        )
    }

    private fun clearNeighborPublications() {
        val jobs = neighborJobs.values.toList()
        neighborJobs.clear()
        neighborAttempted.clear()
        jobs.forEach { it.cancel() }
        neighborJobScope = null
        neighborPublications.clear()
    }

    private fun warmPublication(
        session: LayeredReaderSession,
        row: ReaderHadith
    ): LayeredPublishedPassage? {
        if (layeredSession !== session || !isLiveLayeredSession() ||
            !session.stillAllows(session.referenceDigest, session.deadline) ||
            curatedAccessJob?.isActive == true
        ) {
            return null
        }
        return neighborPublications.read(neighborScope(session), row) { session.permits(it) }
    }

    private fun activeWindow(): ReaderPassageWindow? {
        val state = _state.value
        return window?.takeIf {
            state.pages.getOrNull(state.pageIndex) == it.origin &&
                it.rows.first().volumeId == state.selectedVolumeId
        }
    }

    private fun resetWindow() {
        window = null
        windowLayout = null
        turns.clear()
        clearNeighborPublications()
    }

    internal fun reflowWindow(layout: ReaderPassageWindow.Layout) {
        val current = activeWindow() ?: return
        if (layout == windowLayout || layout.width <= 0 || layout.viewport <= 0) return
        turns.clear()
        windowLayout = layout
        if (current.rows.size == 1) return
        val active = lastStableAnchor?.let { current.pageFor(it) } ?: current.origin
        val index = active.pageNumber - 1
        val state = _state.value
        val pages = state.pages.toMutableList()
        while (pages.size <= index) pages.add(emptyPage())
        pages[index] = active
        window = ReaderPassageWindow.startingAt(active)
        preparedEpoch++
        _state.update {
            it.copy(
                pages = pages,
                pageIndex = index,
                preparedCacheRevision =
                it.preparedCacheRevision + 1
            )
        }
        if (active != current.origin || lastStableNormalizedOffset > 0) {
            reanchorAfterLayoutChange()
        } else {
            requestHeaderLanding(index)
        }
        schedulePublishedTranslations(layeredSession ?: return, active.items)
        trimPageSlots()
    }

    private fun LayeredReaderSession.permits(block: LayeredPublishedPassage): Boolean {
        fun eligible(value: LayeredReadingTranslation?) = when (value) {
            is LayeredReadingTranslation.Available -> stillAllows(
                value.option.manifestDigest,
                value.expiresAt
            )
            is LayeredReadingTranslation.MissingText,
            LayeredReadingTranslation.NoEligibleSource,
            null -> true
            else -> false
        }
        return eligible(block.primary) && eligible(block.comparison)
    }

    internal fun previewPassages(group: ReaderPassageWindow): Map<String, LayeredPublishedPassage> {
        val session = layeredSession ?: return emptyMap()
        if (!isLiveLayeredSession() ||
            !session.stillAllows(session.referenceDigest, session.deadline) ||
            curatedAccessJob?.isActive == true
        ) {
            return emptyMap()
        }
        return turns.preview(group).filterValues { session.permits(it) } +
            group.rows.mapNotNull { row ->
                warmPublication(session, row)?.let { row.internalId to it }
            }.toMap()
    }

    internal fun previewPassages(page: PreparedPage): Map<String, LayeredPublishedPassage> {
        val session = layeredSession ?: return emptyMap()
        if (!pageStore.isCompatible(page.page, collectionSlug)) return emptyMap()
        return page.window?.let(::previewPassages) ?: page.page.items.mapNotNull { row ->
            warmPublication(session, row)?.let { row.internalId to it }
        }.toMap()
    }

    internal suspend fun extendWindow(
        current: ReaderPassageWindow,
        layout: ReaderPassageWindow.Layout,
        contentHeight: Int,
        measure: suspend (ReaderHadith, LayeredPublishedPassage) -> Int
    ) {
        val session = layeredSession ?: return
        val generation = translationGeneration
        val epoch = preparedEpoch
        val revision = _layeredSearchRevision.value
        val state = _state.value
        val index = current.nextIndex ?: return
        val volume = state.selectedVolumeId ?: return
        val authorization = curatedAccessJob
        authorization?.join()
        fun valid(): Boolean {
            val live = _state.value
            return session === layeredSession && isLiveLayeredSession() &&
                session.deadline > System.currentTimeMillis() &&
                authorization === curatedAccessJob &&
                revision == _layeredSearchRevision.value && epoch == preparedEpoch &&
                generation == translationGeneration && current === activeWindow() &&
                layout == windowLayout && live.readingProfile == state.readingProfile &&
                live.verticalLanding == null && live.pendingTurn == null && turns.allows(current) &&
                current.rows.all { row ->
                    live.publishedPassages[row.internalId]?.let { session.permits(it) } ==
                        true
                }
        }
        if (!valid()) return
        val (expanded, block) = try {
            neighborJobs[volume to index]?.join()
            if (!valid()) return
            val page = fetchPage(volume, index)
            if (!valid()) return
            val expanded = current.appending(page) ?: return
            val row = expanded.rows.last()
            expanded to (warmPublication(session, row) ?: publishedBlock(session, row, state))
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            return
        }
        val row = expanded.rows.last()
        if (!valid() || !session.permits(block)) return
        val height = measure(row, block)
        currentCoroutineContext().ensureActive()
        if (!valid() || !session.permits(block)) return
        if (!layout.accepts(height, contentHeight)) {
            neighborPublications.remember(neighborScope(session), row, block)
            _state.update { it.copy(preparedCacheRevision = it.preparedCacheRevision + 1) }
            schedulePublishedExpiry(generation, _state.value.publishedPassages)
            return
        }
        val translation = (block.primary as? LayeredReadingTranslation.Available)?.text
        window = expanded
        _state.update {
            it.copy(
                publishedPassages = it.publishedPassages + (row.internalId to block),
                translations = if (translation == null) {
                    it.translations
                } else {
                    it.translations + (row.internalId to TranslationUiState.Loaded(translation))
                }
            )
        }
        schedulePublishedExpiry(generation, _state.value.publishedPassages)
        cacheAdjacentVolumes()
    }

    internal fun preparedCurrent(): PreparedPage? {
        val state = _state.value
        val volume = state.selectedVolumeId ?: return null
        val page = state.pages.getOrNull(state.pageIndex)?.takeUnless { it.isPlaceholder } ?: return null
        val landing = state.verticalLanding ?: recentPosition(state.pageIndex)?.request ?: ReaderVerticalLandingRequest(
            0, ReaderVerticalLandingPage(volume, state.pageIndex), ReaderVerticalLanding.Header)
        return PreparedPage(
            volume,
            state.pageIndex,
            page,
            landing,
            volume,
            state.pageIndex,
            page,
            preparedEpoch,
            activeWindow()
        )
    }

    private fun returnLanding(
        group: ReaderPassageWindow?,
        volume: String,
        index: Int,
        page: ReaderPageResult
    ): ReaderVerticalLandingRequest? {
        if (group ==
            null
        ) {
            return recentPositions.lastOrNull { it.matches(page, volume, index) }?.request
        }
        val recent = recentPositions.lastOrNull { saved ->
            val row = group.rows.getOrNull(saved.pageIndex - index) ?: return@lastOrNull false
            val canonical = group.pageFor(row) ?: return@lastOrNull false
            saved.matches(canonical, volume, saved.pageIndex)
        } ?: return null
        return recent.request.copy(page = ReaderVerticalLandingPage(volume, index))
    }

    internal fun preparedNeighbor(turn: ReaderPageTurn): PreparedPage? {
        val state = _state.value
        val originVolume = state.selectedVolumeId ?: return null
        val originPage = state.pages.getOrNull(state.pageIndex)?.takeUnless { it.isPlaceholder } ?: return null
        val pill = (if (turn == ReaderPageTurn.PREVIOUS) pagePills().previous else pagePills().next) ?: return null
        val (volume, index, page) = when (val target = pill.target) {
            is ReaderPagePills.Target.Page -> {
                val page = state.pages.getOrNull(target.index)?.takeUnless { it.isPlaceholder }
                    ?: (if (originPage.isLegacyPage()) null else pageStore.peek(collectionSlug, originVolume, target.index))
                    ?: return null
                Triple(originVolume, target.index, page)
            }
            is ReaderPagePills.Target.VolumeFirst -> {
                val page = pageStore.peek(collectionSlug, target.volumeId, 0) ?: return null
                Triple(target.volumeId, 0, page)
            }
            is ReaderPagePills.Target.VolumeLast -> {
                val page = pageStore.peekLast(collectionSlug, target.volumeId) ?: return null
                Triple(target.volumeId, page.pageNumber - 1, page)
            }
        }
        if (index < 0 || page.isPlaceholder ||
            !pageStore.isCompatible(page, collectionSlug)
        ) {
            return null
        }
        val session = layeredSession
        if (session != null && (
                !isLiveLayeredSession() ||
                    !session.stillAllows(session.referenceDigest, session.deadline)
                )
        ) {
            return null
        }
        val group = if (volume == originVolume) turns.returningTo(page) else null
        val landing = returnLanding(
            group,
            volume,
            index,
            page
        ) ?: ReaderVerticalLandingRequest(
            0,
            ReaderVerticalLandingPage(volume, index),
            ReaderVerticalLanding.Header
        )
        return PreparedPage(
            volume,
            index,
            page,
            landing,
            originVolume,
            state.pageIndex,
            originPage,
            preparedEpoch,
            group
        )
    }

    internal fun isPreparedOriginCurrent(origin: PreparedPage?): Boolean {
        val state = _state.value
        return origin != null && origin.epoch == preparedEpoch && state.selectedVolumeId == origin.volume &&
            state.pageIndex == origin.index && state.pages.getOrNull(state.pageIndex) == origin.page
    }

    internal fun commitPreparedNeighbor(page: PreparedPage): Boolean {
        val session = layeredSession
        if (session != null && (
                !isLiveLayeredSession() ||
                    !session.stillAllows(session.referenceDigest, session.deadline)
                )
        ) {
            return false
        }
        val state = _state.value
        if (page.epoch != preparedEpoch || state.selectedVolumeId != page.originVolume ||
            state.pageIndex != page.originIndex || state.pages.getOrNull(state.pageIndex) != page.originPage ||
            !isRecentLandingValid(page.landing) || !pageStore.isCompatible(page.page, collectionSlug)) return false
        val active = activeWindow()
        if (active != null && page.volume == page.originVolume &&
            page.index != turns.previous(page.originIndex) && page.index != active.lastIndex + 1
        ) {
            return false
        }
        if (!page.page.isLegacyPage()) {
            val resident = if (state.selectedVolumeId == page.volume) state.pages.getOrNull(page.index)?.takeUnless { it.isPlaceholder } else null
            val cached = pageStore.peek(collectionSlug, page.volume, page.index)
            if (resident != null && resident != page.page) return false
            if (cached != null && cached != page.page) return false
            if (resident == null && cached != page.page) return false
        }
        cancelPendingTurn()
        commitTurn(ResolvedTurn(page.volume, page.index, page.page), page.landing)
        return true
    }
    private var turnGeneration = 0
    private var turnJob: Job? = null

    fun knownPageCountForJump(volumeId: String): JumpPageCount? {
        val current = _state.value
        if (current.volumes.none { it.volumeId == volumeId }) return null
        val currentPage = current.pages.getOrNull(current.pageIndex)
        if (currentPage != null && !currentPage.isPlaceholder && currentPage.isLegacyPage()) {
            return null
        }
        val page = if (current.selectedVolumeId == volumeId && currentPage?.isPlaceholder == false) {
            currentPage
        } else {
            pageStore.peek(collectionSlug, volumeId, 0) ?: pageStore.peekLast(collectionSlug, volumeId)
        }
        if (page == null || page.isLegacyPage() || !pageStore.isCompatible(page, collectionSlug)) return null
        return livePageCountForJump(page)
    }

    suspend fun pageCountForJump(volumeId: String): JumpPageCount {
        knownPageCountForJump(volumeId)?.let { return it }
        val current = _state.value
        require(current.volumes.any { it.volumeId == volumeId })
        val revision = turnGeneration
        val currentPage = current.pages.getOrNull(current.pageIndex)
        if (currentPage != null && !currentPage.isPlaceholder && currentPage.isLegacyPage()) {
            return offlinePageCountForJump(volumeId) ?: throw java.io.IOException("Offline page unavailable")
        }
        return try {
            val page = withTimeoutOrNull(FETCH_TIMEOUT_MS) { fetchPage(volumeId, 0) }
                ?: throw java.io.IOException("Page count timed out")
            if (revision != turnGeneration) throw CancellationException()
            livePageCountForJump(page) ?: throw java.io.IOException("Page count unavailable")
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (error: Exception) {
            if (revision != turnGeneration) throw CancellationException()
            offlinePageCountForJump(volumeId) ?: throw error
        }
    }

    private fun livePageCountForJump(page: ReaderPageResult): JumpPageCount? {
        if (page.items.isEmpty() || page.pageNumber < 1 || page.pageNumber > page.totalPagesInt || page.isLegacyPage()) return null
        return JumpPageCount(page.totalPagesInt, JumpPageSource.Live(page.contentVersion, page.paginationVersion))
    }

    private fun offlinePageCountForJump(volumeId: String): JumpPageCount? {
        val version = offlineStore.recordFor(collectionSlug).activeBase ?: return null
        val page = offlineStore.offlinePage(collectionSlug, volumeId, 0, _state.value.language) ?: return null
        if (page.items.isEmpty() || page.totalPagesInt <= 0) return null
        return JumpPageCount(page.totalPagesInt, JumpPageSource.Offline(version))
    }

    fun jumpToPage(destination: JumpDestination) {
        val current = _state.value
        if (destination.volumeId == current.selectedVolumeId && destination.pageIndex == current.pageIndex) return
        requestTurn(TurnTarget.Jump(destination))
    }

    fun cancelPendingTurn() {
        turnGeneration++
        turnJob?.cancel()
        turnJob = null
        _state.update { it.copy(pendingTurn = null) }
    }

    fun retryPendingTurn() {
        val pending = _state.value.pendingTurn ?: return
        val target = pending.target
        if (target is TurnTarget.Jump) {
            val id = pending.id
            _state.update { it.copy(pendingTurn = pending.copy(status = TurnStatus.LOADING)) }
            turnJob = viewModelScope.launch {
                try {
                    val refreshed = withTimeout(FETCH_TIMEOUT_MS) { refreshedJumpDestination(target.destination) }
                    if (id == turnGeneration) requestTurn(TurnTarget.Jump(refreshed))
                } catch (_: CancellationException) {
                    if (id == turnGeneration && currentCoroutineContext().isActive) {
                        _state.update { it.copy(pendingTurn = pending.copy(status = TurnStatus.FAILED)) }
                    }
                } catch (_: Exception) {
                    if (id == turnGeneration) _state.update { it.copy(pendingTurn = pending.copy(status = TurnStatus.FAILED)) }
                }
            }
            return
        }
        requestTurn(target)
    }

    private suspend fun loadLiveJumpPage(destination: JumpDestination): ReaderPageResult {
        val (volume, index, count) = destination
        val cached = pageStore.peek(collectionSlug, volume, index)
        if (cached != null && livePageCountForJump(cached) != count) {
            pageStore.discardPage(collectionSlug, volume, index)
        }
        return fetchPage(volume, index)
    }

    private suspend fun refreshedJumpDestination(destination: JumpDestination): JumpDestination {
        val count = when (destination.pageCount.source) {
            is JumpPageSource.Live -> {
                val page = loadLiveJumpPage(destination)
                if (page.pageNumber != destination.pageIndex + 1) throw java.io.IOException("Page unavailable")
                livePageCountForJump(page) ?: throw java.io.IOException("Page unavailable")
            }
            is JumpPageSource.Offline -> {
                val refreshed = offlinePageCountForJump(destination.volumeId) ?: throw java.io.IOException("Offline page unavailable")
                if (destination.pageIndex >= refreshed.count) throw java.io.IOException("Page unavailable")
                refreshed
            }
        }
        return destination.copy(pageCount = count)
    }

    fun requestTurn(target: TurnTarget) {
        cancelPendingTurn()
        val id = turnGeneration
        _state.update { it.copy(pendingTurn = PendingTurn(id, target, TurnStatus.LOADING)) }
        turnJob = viewModelScope.launch {
            try {
                val resolved = withTimeout(FETCH_TIMEOUT_MS) { resolveTurn(target) }
                if (id != turnGeneration) return@launch
                if (target is TurnTarget.Jump) {
                    val landing = ReaderVerticalLandingRequest(++nextVerticalLandingToken,
                        ReaderVerticalLandingPage(resolved.volume, resolved.index), ReaderVerticalLanding.Header)
                    recentPositions.removeAll { it.volumeId == resolved.volume && it.pageIndex == resolved.index }
                    commitTurn(resolved, landing)
                } else {
                    commitTurn(resolved)
                }
            } catch (_: CancellationException) {
                if (id == turnGeneration && currentCoroutineContext().isActive) {
                    _state.update { it.copy(pendingTurn = PendingTurn(id, target, TurnStatus.FAILED)) }
                }
            } catch (_: Exception) {
                if (id == turnGeneration) _state.update { it.copy(pendingTurn = PendingTurn(id, target, TurnStatus.FAILED)) }
            }
        }
    }

    private suspend fun resolveTurn(target: TurnTarget): ResolvedTurn = when (target) {
        is TurnTarget.Page -> {
            val current = _state.value
            val currentPage = current.pages.getOrNull(current.pageIndex)
            if (current.selectedVolumeId == target.volume && currentPage?.isLegacyPage() == true) {
                val page = offlineStore.offlinePage(collectionSlug, target.volume, target.index, current.language)
                    ?: throw java.io.IOException("Offline page unavailable")
                ResolvedTurn(target.volume, maxOf(0, page.pageNumber - 1), page)
            } else {
                val page = fetchPage(target.volume, target.index)
                ResolvedTurn(target.volume, maxOf(0, page.pageNumber - 1), page)
            }
        }
        is TurnTarget.VolumeEdge -> {
            val current = _state.value
            val currentPage = current.pages.getOrNull(current.pageIndex)
            val downloadedTurn = if (currentPage?.isLegacyPage() == true) {
                resolveOfflineEdge(target)
            } else {
                null
            }
            downloadedTurn ?: try {
                val first = (if (target.edge == VolumeEdge.LAST) pageStore.peekLast(collectionSlug, target.volume) else null)
                    ?: fetchPage(target.volume, 0)
                val index = if (target.edge == VolumeEdge.FIRST) 0 else maxOf(0, first.totalPagesInt - 1)
                val page = if (index == 0 || first.pageNumber - 1 == index) first else fetchPage(target.volume, index)
                ResolvedTurn(target.volume, maxOf(0, page.pageNumber - 1), page)
            } catch (cancelled: CancellationException) { throw cancelled }
            catch (error: Exception) {
                resolveOfflineEdge(target) ?: throw error
            }
        }
        is TurnTarget.Jump -> {
            val destination = target.destination
            require(_state.value.volumes.any { it.volumeId == destination.volumeId })
            require(destination.pageIndex >= 0 && destination.pageIndex < destination.pageCount.count)
            val page = when (val source = destination.pageCount.source) {
                is JumpPageSource.Live -> {
                    val loaded = loadLiveJumpPage(destination)
                    if (livePageCountForJump(loaded) != destination.pageCount) throw java.io.IOException("Page changed")
                    loaded
                }
                is JumpPageSource.Offline -> {
                    if (offlineStore.recordFor(collectionSlug).activeBase != source.contentVersion) throw java.io.IOException("Offline file changed")
                    val loaded = offlineStore.offlinePage(collectionSlug, destination.volumeId, destination.pageIndex, _state.value.language)
                        ?: throw java.io.IOException("Offline page unavailable")
                    if (loaded.totalPagesInt != destination.pageCount.count) throw java.io.IOException("Page changed")
                    loaded
                }
            }
            if (page.pageNumber != destination.pageIndex + 1 || page.items.isEmpty()) throw java.io.IOException("Page unavailable")
            ResolvedTurn(destination.volumeId, destination.pageIndex, page)
        }
    }

    private fun resolveOfflineEdge(target: TurnTarget.VolumeEdge): ResolvedTurn? {
        if (layeredSession != null) return null
        val language = _state.value.language
        val first = offlineStore.offlinePage(collectionSlug, target.volume, 0, language) ?: return null
        val index = if (target.edge == VolumeEdge.FIRST) 0 else maxOf(0, first.totalPagesInt - 1)
        val page = if (index == 0) first else offlineStore.offlinePage(collectionSlug, target.volume, index, language) ?: return null
        return ResolvedTurn(target.volume, index, page)
    }

    private fun ReaderPageResult.isLegacyPage() = contentVersion == "legacy" && pageKey == "legacy" && !isPlaceholder

    private fun commitTurn(result: ResolvedTurn, preparedLanding: ReaderVerticalLandingRequest? = null) {
        val old = _state.value
        val sameVolume = old.selectedVolumeId == result.volume
        activeWindow()?.let {
            if (sameVolume && result.page.contentVersion == it.origin.contentVersion &&
                old.pendingTurn?.target !is TurnTarget.Jump
            ) {
                turns.record(it, result.index, old.publishedPassages)
            } else {
                turns.clear()
            }
        }
        val offline = result.page.isLegacyPage()
        val pages = if (sameVolume) old.pages.map { page ->
            if (page.isPlaceholder || page.isLegacyPage() == offline) page else emptyPage()
        }.toMutableList() else mutableListOf()
        while (pages.size <= result.index) pages.add(emptyPage())
        pages[result.index] = result.page
        val limit = maxOf(result.index + 1, result.page.totalPagesInt)
        while (pages.size > limit) pages.removeAt(pages.lastIndex)
        val group = turns.returningTo(result.page)
        val landing =
            preparedLanding ?: returnLanding(group, result.volume, result.index, result.page)
                ?: ReaderVerticalLandingRequest(
                    ++nextVerticalLandingToken,
                    ReaderVerticalLandingPage(result.volume, result.index),
                    ReaderVerticalLanding.Header
                )
        saveCurrentProgress()
        cancelPageLoad()
        window = group
        if (!sameVolume) {
            cancelTranslationRun()
            landingHadithNumber = null
            restoredPosition = null
        }
        _state.update { it.copy(selectedVolumeId = result.volume, pages = pages, pageIndex = result.index,
            phase = Phase.Reading, verticalLanding = landing, pendingTurn = null,
            translations = if (sameVolume) it.translations else emptyMap(),
            translationAllowances = if (sameVolume) it.translationAllowances else emptyMap()) }
        if (!offline) restoreCachedNeighbors()
        trimPageSlots()
        scheduleTranslationsForCurrentPage()
        if (!offline) cacheAdjacentVolumes()
        if (!offline) prefetchForwardIfNeeded()
        saveCurrentProgress()
    }

    private var outlineJob: Job? = null
    private var curatedAccessDeadlineJob: Job? = null
    private var curatedAccessJob: Job? = null
    private var curatedAccountJob: Job? = null
    private var pageJob: Job? = null
    private sealed interface PageLoadOperation {
        data class Page(val index: Int, val volume: String, val target: String?) : PageLoadOperation
        data class Edge(val volume: String, val edge: VolumeEdge) : PageLoadOperation
    }
    private var pageLoadOperation: PageLoadOperation? = null
    private var pendingPublicReference: PageLoadOperation.Page? = null
    private var pageGeneration = 0

    private fun cancelPageLoad() {
        pendingPublicReference = null
        pageGeneration += 1
        pageJob?.cancel()
        pageJob = null
        _state.update { it.copy(isLoadingPage = false) }
    }

    private var translationJob: Job? = null
    private val generationJobs = mutableMapOf<String, Job>()
    private val curatedJobIds = mutableMapOf<String, String>()
    private var publicationJob: Job? = null
    private var publicationDeadlineJob: Job? = null
    private var translationGeneration = 0
    private var nextVerticalLandingToken = 0
    private var recentPositionToken = 0
    private var recentLayout: Pair<ReadingLayout, String>? = null
    private val recentPositions = mutableListOf<RecentPagePosition>()
    private var recentAccountInitialized = false
    private var recentAccountId: String? = null

    private data class RecentPagePosition(
        val volumeId: String,
        val pageIndex: Int,
        val pageKey: String?,
        val contentVersion: String?,
        val paginationVersion: Double?,
        val itemIDs: List<String>,
        val position: ReadingPosition?,
        val request: ReaderVerticalLandingRequest,
    ) {
        fun matches(page: ReaderPageResult, volume: String, index: Int) =
            volumeId == volume && pageIndex == index && pageKey == page.pageKey &&
                contentVersion == page.contentVersion && paginationVersion == page.paginationVersion &&
                itemIDs == page.items.map { it.internalId }
    }

    private fun recentPosition(index: Int): RecentPagePosition? {
        val state = _state.value
        val volume = state.selectedVolumeId ?: return null
        val page = state.pages.getOrNull(index) ?: return null
        return recentPositions.lastOrNull { it.matches(page, volume, index) }
    }

    fun recentLandingForPage(index: Int): ReaderVerticalLandingRequest? = recentPosition(index)?.request

    fun landingForPage(index: Int): ReaderVerticalLandingRequest? {
        val state = _state.value
        if (index == state.pageIndex) return state.verticalLanding
        return recentPosition(index)?.request ?: ReaderVerticalLandingRequest(
            0, ReaderVerticalLandingPage(state.selectedVolumeId.orEmpty(), index), ReaderVerticalLanding.Header)
    }

    fun knownVolumeRange(volume: String, page: ReaderPageResult): Pair<String, String>? =
        pageStore.knownVolumeRange(collectionSlug, volume).takeIf {
            !page.isLegacyPage() && pageStore.isCompatible(page, collectionSlug)
        }

    fun closeReaderSession() {
        saveCurrentProgress(flushGuest = true)
        clearOpenedTranslation()
        closeLayeredAi()
        outlineJob?.cancel()
        cancelPendingTurn()
        measuredGuestCapture = null
        recentWindowCapture = null
        resetWindow()
        clearRecentPositions()
        translationJob?.cancel()
        publicationJob?.cancel()
        publicationDeadlineJob?.cancel()
        cancelGenerationRequests()
        lastStableAnchor = null
        lastCapturedAnchor = null
        _state.update { it.copy(pages = emptyList(), translations = emptyMap(), translationAllowances = emptyMap()) }
    }

    fun clearRecentPositions(restartLoading: Boolean = false) {
        preparedEpoch++
        cancelPendingTurn()
        val resumeLoad = if (restartLoading && _state.value.isLoadingPage) pageLoadOperation else null
        pageStore.clear()
        if (restartLoading) pageStore.beginReading()
        cancelPageLoad()
        _state.update { it.copy(isLoadingPage = false, preparedCacheRevision = it.preparedCacheRevision + 1) }
        recentPositions.clear()
        turns.clear()
        val pending = _state.value.verticalLanding
        if (pending != null && pending.token < 0) requestHeaderLanding(pending.page.pageIndex)
        pageLoadOperation = null
        when (resumeLoad) {
            is PageLoadOperation.Page -> loadPage(resumeLoad.index, resumeLoad.volume, resumeLoad.target)
            is PageLoadOperation.Edge -> {
                // The target volume is already selected; restart its original edge operation.
                startVolumeEdge(resumeLoad.volume, resumeLoad.edge)
            }
            null -> Unit
        }
    }

    fun isRecentLandingValid(request: ReaderVerticalLandingRequest): Boolean =
        request.token >= 0 || recentPositions.any {
            it.request == request ||
                it.request.token == request.token && turns.accepts(request, it.request)
        }

    fun updateRecentPositionAccount(accountId: String?) {
        if (recentAccountInitialized && recentAccountId != accountId) clearRecentPositions(restartLoading = true)
        recentAccountInitialized = true
        recentAccountId = accountId
    }

    private fun requestRecentLanding(index: Int) {
        val recent = recentPosition(index)
        if (recent == null) requestHeaderLanding(index)
        else _state.update { it.copy(verticalLanding = recent.request) }
    }

    private fun rememberPosition(anchor: ReaderHadith, page: ReaderPageResult, offset: Double, atHeader: Boolean, viewport: ReaderViewportSnapshot?) {
        val state = _state.value
        val volume = state.selectedVolumeId ?: return
        recentPositionToken -= 1
        val layout = readingLayout(page)
        if (recentLayout?.first != layout) recentLayout = layout to layout.signature
        val position = anchor.legacyPositionAnchor()?.let {
            ReadingPosition(
                anchor = it,
                contentVersion = page.contentVersion,
                volumeId = volume,
                chapterId = anchor.chapterId,
                pageKey = page.pageKey,
                displayPageIndex = page.page.coerceAtLeast(1.0),
                rawPageOffset = 0.0,
                normalizedOffset = offset,
                layoutSignature = recentLayout!!.second,
                updatedAt = System.currentTimeMillis().toDouble()
            )
        }
        val index = if (activeWindow() != null) page.pageNumber - 1 else state.pageIndex
        recentPositions.removeAll { it.volumeId == volume && it.pageIndex == index }
        recentPositions.add(
            RecentPagePosition(
                volume,
                index,
                page.pageKey,
                page.contentVersion,
                page.paginationVersion,
                page.items.map { it.internalId },
                position,
                ReaderVerticalLandingRequest(
                    recentPositionToken,
                    ReaderVerticalLandingPage(volume, index),
                    if (atHeader) {
                        ReaderVerticalLanding.Header
                    } else {
                        ReaderVerticalLanding.Semantic(
                            anchor.providerHadithId,
                            offset
                        )
                    },
                    viewport
                )
            )
        )
        if (recentPositions.size > 32) recentPositions.removeAt(0)
    }
    private var readingWidthClass = ReadingWidthClass.COMPACT
    private var lastPositionUpdatedAt = 0.0
    private var lastCapturedAnchor: String? = null
    private var lastCapturedNormalizedOffset: Double? = null
    private var lastStableAnchor: ReaderHadith? = null
    private var lastStableRawPageOffset = 0.0
    private var lastStableNormalizedOffset = 0.0
    var restoredPosition: ReadingPosition? = null
        private set

    var landingHadithNumber: String? = null
        private set

    init {
        viewModelScope.launch {
            _state.collect { if (it.phase is Phase.Failed) emitMeasurement(measurement.failure()) }
        }
        viewModelScope.launch {
            openedTranslationState.collect {
                if (it?.stage is LayeredAiStage.Complete) refreshWidgetCapture()
            }
        }
        viewModelScope.launch(start = CoroutineStart.UNDISPATCHED) {
            combine(Clerk.sessionFlow, Clerk.isInitialized) { session, initialized ->
                val active = session?.takeIf {
                    initialized && it.status == com.clerk.api.session.Session.SessionStatus.ACTIVE
                }
                if (active == null) return@combine null
                val subject = active.user?.id ?: return@combine null
                LibrarySyncSession(active.id, subject)
            }.collect {
                observeLayeredReaderAccount(it)
                val current = layeredSession
                if (current?.isRecent == true && !current.isCurrentAccount()) {
                    closeCuratedReading(accountChanged = true)
                }
            }
        }
        loadOutline()
    }

    val collectionName: String =
        com.hadithly.app.core.data.Collections.all.firstOrNull { it.first == collectionSlug }?.second
            ?: collectionSlug

    fun currentVolumeTitle(): String? =
        _state.value.volumes.firstOrNull {
            it.volumeId == _state.value.selectedVolumeId
        }?.displayTitle

    fun totalPages(): Int? = _state.value.pages.lastOrNull()?.totalPagesInt?.takeIf { it > 0 }

    fun currentPageHadiths(): List<ReaderHadith> {
        activeWindow()?.let { return it.rows }
        val pages = _state.value.pages
        val index = _state.value.pageIndex
        return if (index in pages.indices) pages[index].items else emptyList()
    }

    private fun requestVerticalLanding(
        landing: ReaderVerticalLanding,
        volumeId: String,
        pageIndex: Int,
        waitForPublishedDisplay: Boolean = false
    ) {
        nextVerticalLandingToken += 1
        _state.update {
            it.copy(
                verticalLanding = ReaderVerticalLandingRequest(
                    token = nextVerticalLandingToken,
                    page = ReaderVerticalLandingPage(volumeId, pageIndex),
                    landing = landing,
                    waitForPublishedDisplay = waitForPublishedDisplay
                )
            )
        }
    }

    private fun requestHeaderLanding(pageIndex: Int = _state.value.pageIndex) {
        _state.value.selectedVolumeId?.let { requestVerticalLanding(ReaderVerticalLanding.Header, it, pageIndex) }
    }

    private fun requestEntryLanding(pageIndex: Int) {
        val state = _state.value
        val volumeId = state.selectedVolumeId ?: return
        val items = state.pages.getOrNull(pageIndex)?.items.orEmpty()
        recentPositions.removeAll { it.volumeId == volumeId && it.pageIndex == pageIndex }
        val guest = openGuestPosition.takeIf { guestLandingPending }
        if (guest != null) {
            guestLandingPending = false
            requestVerticalLanding(
                ReaderVerticalLanding.Semantic(guest.canonicalId, guest.normalizedOffset),
                volumeId,
                pageIndex,
                waitForPublishedDisplay = true
            )
            return
        }
        val position = restoredPosition
        val restored = position?.let { saved ->
            items.firstOrNull {
                it.providerHadithId == saved.anchor.providerHadithId ||
                    it.layeredLegacyAnchor == saved.anchor
            }
        }
        when {
            position != null && restored != null ->
                requestVerticalLanding(
                    ReaderVerticalLanding.Semantic(
                        restored.providerHadithId,
                        position.normalizedOffset
                    ),
                    volumeId,
                    pageIndex,
                    waitForPublishedDisplay = layeredSession?.let {
                        it.isRecent || position.normalizedOffset > 0.0
                    } == true
                )
            landingHadithNumber != null && items.any { it.providerHadithId == landingHadithNumber } ->
                requestVerticalLanding(ReaderVerticalLanding.Semantic(landingHadithNumber!!, 0.0), volumeId, pageIndex)
            else -> requestHeaderLanding(pageIndex)
        }
    }

    fun acknowledgeVerticalLanding(request: ReaderVerticalLandingRequest) {
        if (_state.value.verticalLanding != request) return
        _state.update { state ->
            if (state.verticalLanding == request) state.copy(verticalLanding = null) else state
        }
    }

    fun positionedHadith(): ReaderHadith? {
        lastStableAnchor?.let { stable ->
            if (currentPageHadiths().any { it.internalId == stable.internalId }) return stable
        }
        val target = restoredPosition?.anchor?.providerHadithId ?: landingHadithNumber
        return currentPageHadiths().firstOrNull { it.providerHadithId == target }
            ?: currentPageHadiths().firstOrNull()
    }

    fun hasPreviousPage(): Boolean = _state.value.pageIndex > 0

    fun hasNextPage(): Boolean {
        val s = _state.value
        if (s.pageIndex !in s.pages.indices) return false
        if (s.pageIndex < s.pages.size - 1) return true
        return s.pages[s.pageIndex].hasMore
    }

    /** Adjacent source-provided volumes in outline order. */
    fun previousVolume(): OutlineVolume? {
        val state = _state.value
        return ReaderPagePills.neighboringVolume(
            ReaderPageTurn.PREVIOUS,
            state.volumes,
            state.selectedVolumeId,
            isLayeredReading
        )
    }

    fun nextVolume(): OutlineVolume? {
        val state = _state.value
        return ReaderPagePills.neighboringVolume(
            ReaderPageTurn.NEXT,
            state.volumes,
            state.selectedVolumeId,
            isLayeredReading
        )
    }

    internal fun pagePills(): ReaderPagePills.State {
        val state = _state.value
        val loaded = state.pages.getOrNull(state.pageIndex)?.isPlaceholder == false
        val active = activeWindow()
        val pills = ReaderPagePills.state(
            pageIndex = active?.lastIndex ?: state.pageIndex,
            hasPreviousPage = hasPreviousPage(),
            hasNextPage = if (active == null) {
                hasNextPage()
            } else {
                active.lastIndex + 1 < active.origin.totalPagesInt
            },
            atLoadedPage = loaded,
            volumes = state.volumes,
            selectedVolumeId = state.selectedVolumeId,
            skipEmptyVolumes = isLayeredReading
        )
        if (active == null || state.pageIndex == 0) return pills
        val previous = turns.previous(state.pageIndex)
        return pills.copy(
            previous = pills.previous?.copy(
                label = "Page ${previous + 1}",
                target = ReaderPagePills.Target.Page(previous)
            )
        )
    }

    internal fun selectSpeech(id: String?) {
        _state.update {
            it.copy(speechPassage = id, speechHighlight = null, chromeVisible = true)
        }
    }

    internal fun highlightSpeech(id: String?) {
        _state.update { it.copy(speechHighlight = if (id == it.speechPassage) id else null) }
    }

    fun toggleChrome() = _state.update { it.copy(chromeVisible = !it.chromeVisible) }

    internal fun setChromeVisible(visible: Boolean) {
        _state.update { if (it.chromeVisible == visible) it else it.copy(chromeVisible = visible) }
    }

    /**
     * R6 round 3: any horizontal or vertical scroll collapses to the focused
     * view. Deliberately haptic-free (only the tap toggle plays the haptic)
     * and idempotent; the caller also closes the reader menu, which never
     * survives a focus change.
     */
    fun collapseToFocused() {
        _state.update { if (it.chromeVisible) it.copy(chromeVisible = false) else it }
    }

    fun setReadingWidthClass(widthClass: ReadingWidthClass) {
        readingWidthClass = widthClass
    }

    // Lifecycle

    fun retryOpening() {
        if (_state.value.phase !is Phase.Failed || _state.value.isLoadingPage) return
        usedOfflineForEntry = false
        _state.update { it.copy(phase = Phase.LoadingOutline) }
        val reference = pendingPublicReference
        if (reference != null && reference.volume == _state.value.selectedVolumeId &&
            reference.target == landingHadithNumber && layeredSession == null &&
            !isDevelopmentContent && !isLayeredCandidate
        ) {
            loadPage(reference.index, reference.volume, reference.target)
        } else {
            pendingPublicReference = null
            loadOutline()
        }
    }

    /**
     * A fetch that never resolves (dead network, hung socket) must not
     * strand the reader on a spinner when a verified dump is on disk. Each
     * fetch races a bounded timeout; the timeout falls into the same
     * offline-fallback path as any other fetch failure.
     */
    private fun scheduleCuratedAccessDeadline(manifest: OfflineManifest) {
        curatedAccessDeadlineJob?.cancel()
        val cutoff = manifest.offlineAccessUntil ?: return
        curatedAccessDeadlineJob = viewModelScope.launch {
            while (manifest.isWithinOfflineAccessWindow()) {
                kotlinx.coroutines.delay(
                    (cutoff - System.currentTimeMillis()).toLong().coerceAtLeast(1)
                )
            }
            if (developmentManifest?.contentVersion != manifest.contentVersion) return@launch
            closeCuratedReading()
        }
    }

    private fun watchCuratedAccess(manifest: OfflineManifest) {
        curatedAccessJob?.cancel()
        curatedAccountJob?.cancel()
        if (manifest.offlineAccessUntil == null) return
        if (manifest.restrictedToAccount == true) {
            curatedAccountJob = viewModelScope.launch {
                Clerk.sessionFlow.first { !offlineStore.allowsPublishedAccount(manifest) }
                if (developmentManifest?.contentVersion ==
                    manifest.contentVersion
                ) {
                    closeCuratedReading()
                }
            }
        }
        curatedAccessJob = viewModelScope.launch {
            if (offlineStore.awaitPublishedDenial(manifest) &&
                developmentManifest?.contentVersion == manifest.contentVersion
            ) {
                closeCuratedReading()
            }
        }
    }

    private fun closeCuratedReading(accountChanged: Boolean = false) {
        if (isDevelopmentContent) {
            entryPages.clear()
            developmentManifest = null
        }
        outlineJob?.cancel()
        cancelPageLoad()
        pageLoadOperation = null
        cancelPendingTurn()
        cancelTranslationRun()
        curatedAccessDeadlineJob?.cancel()
        curatedAccessJob?.cancel()
        curatedAccountJob?.cancel()
        if (layeredSession != null || openingLayeredBinding != null) {
            _layeredSearchRevision.update { it + 1 }
        }
        resetWindow()
        layeredPages?.clear()
        layeredPages = null
        layeredSession = null
        layeredSessionBinding = null
        openingLayeredBinding = null
        firstLayeredTarget = null
        guestLandingPending = false
        recentWindowCapture = null
        guestResumeBlock = null
        searchSelection = null
        loadedTranslationChoices = false
        if (accountChanged) {
            preparedEpoch++
            recentPositions.clear()
            restoredPosition = null
            landingHadithNumber = null
            lastStableAnchor = null
            lastCapturedAnchor = null
            measuredGuestCapture = null
            readingProfileSubject = null
        }
        _state.update { state ->
            state.copy(
                phase = Phase.Failed(OpeningFailure.Connection),
                pages = emptyList(),
                volumes = emptyList(),
                selectedVolumeId = null,
                translations = emptyMap(),
                curatedTranslations = emptyMap(),
                layeredLocales = listOf("ar"),
                publishedPassages = emptyMap(),
                translationOptions = emptyList(),
                referenceSubtitle = null,
                searchSelection = null,
                verticalLanding = null,
                readingProfile = if (accountChanged) {
                    UnifiedReadingProfile()
                } else {
                    state.readingProfile
                },
                language = if (accountChanged) {
                    app.preferences.preferences.value.translationLocale
                } else {
                    state.language
                }
            )
        }
    }

    private val canResumeLayeredEntry: Boolean
        get() = !layerRebound ||
            (
                reviewedTopic == null && targetSource != ReaderTargetSource.CONTINUE_READING &&
                    targetSource != ReaderTargetSource.SAVED
                )

    private val accountBoundEntryPosition: ReadingPosition?
        get() = openPosition?.takeIf {
            !layerRebound && targetSource == ReaderTargetSource.CONTINUE_READING &&
                it.anchor.collectionSlug == collectionSlug
        }

    private val hasExactEntry: Boolean
        get() = reviewedTopic != null || exactPassage != null || openHadithNumber != null ||
            openGuestPosition != null || openPosition != null

    private fun isKnownGuest(): Boolean = Clerk.isInitialized.value && Clerk.session == null &&
        openGuestEpoch != null && app.guestContinue.confirmedEpoch() == openGuestEpoch

    private fun guestDisplayMatches(
        guest: com.hadithly.app.core.offline.GuestLayeredContinue,
        language: String,
        profile: UnifiedReadingProfile
    ): Boolean = guest.matchesReaderDisplay(language, profile, app.preferences.preferences.value)

    private val hasRecentTarget: Boolean
        get() = targetSource == ReaderTargetSource.CONTINUE_READING &&
            accountBoundEntryPosition?.contentVersion?.startsWith("cv1:layered:") == true &&
            offlineStore.permitsLocalLayeredDiscovery

    private suspend fun recentReader(
        position: ReadingPosition,
        language: String,
        profile: UnifiedReadingProfile
    ): LayeredReaderSession? {
        if (!hasRecentTarget || position.anchor.collectionSlug != collectionSlug ||
            profile.comparison != null || profile.fillsMissing
        ) {
            return null
        }
        val epoch = app.guestContinue.confirmedEpoch() ?: return null
        val prefs = app.preferences.preferences.value
        val locale = language.takeIf {
            it != "ar" && (profile.translationVisible ?: prefs.translationVisible)
        }
        val reader = offlineStore.openRecentLayeredReader(
            position,
            locale,
            locale?.let { profile.preferredFor(it)?.manifestDigest }
        ) { epoch == app.guestContinue.confirmedEpoch() }
        if (epoch != app.guestContinue.confirmedEpoch()) throw LayeredAccountChanged()
        return reader
    }

    private fun isCurrentTopicEntry(topic: ReviewedTopicLanding): Boolean {
        val preferences = app.preferences.preferences.value
        val profile = app.preferences.readingProfile(
            readingWorkId,
            currentLibrarySession()?.subject
        )
            .forReference(collectionSlug)
        val locale = if (profile.translationVisible ?: preferences.translationVisible) {
            preferences.translationLocale
        } else {
            "ar"
        }
        return offlineStore.publisherTopicScope(
            collectionSlug,
            locale,
            profile.preferredFor(locale)?.manifestDigest
        ) == topic.scope
    }

    private suspend fun openLayeredOutline(): CollectionOutlineResult? {
        val guest = openGuestPosition
        if (guest != null) {
            if (!Clerk.isInitialized.value) {
                withTimeoutOrNull(2_000) { Clerk.isInitialized.first { it } }
            }
            if (!isKnownGuest() || guest.collectionId != collectionSlug) {
                return null
            }
        }
        val position = accountBoundEntryPosition
        val anchor = exactPassage?.reference?.anchor ?: position?.anchor
        val number = anchor?.providerHadithId ?: openHadithNumber.takeIf { canResumeLayeredEntry }
        if (!Clerk.isInitialized.value &&
            (offlineStore.waitsForLayeredAccount || hasRecentTarget) &&
            (
                hasRecentTarget || anchor?.provider == "layered" ||
                    collectionSlug !in com.hadithly.app.core.data.Collections.all.map { it.first }
                )
        ) {
            withTimeoutOrNull(2_000) { Clerk.isInitialized.first { it } }
            offlineStore.layeredAccountChanged()
        }
        val known = isLayeredCandidate
        if (guest == null && reviewedTopic == null && !known && anchor?.provider != "layered" &&
            !(offlineStore.permitsLocalLayeredDiscovery && number != null)
        ) {
            return null
        }
        observeLayeredReaderAccount(currentLibrarySession())
        val binding = layeredAccount.current
        openingLayeredBinding = binding
        try {
            val subject = binding.session?.subject
            val profile = app.preferences.readingProfile(
                readingWorkId,
                subject
            ).forReference(collectionSlug)
            val language = app.preferences.preferences.value.translationLocale
            if (guest != null && !guestDisplayMatches(guest, language, profile)) return null
            val topic = reviewedTopic
            val installedEntry = if (topic == null) {
                null
            } else {
                if (!canResumeLayeredEntry || topic.scope.collection != collectionSlug ||
                    !isCurrentTopicEntry(topic)
                ) {
                    return null
                }
                offlineStore.openInstalledPublisherTopic(topic) ?: return null
            }
            val candidate = try {
                if (installedEntry != null) {
                    installedEntry.first
                } else if (guest != null) {
                    offlineStore.openGuestContinueReader(guest, offlineOnly = !hasDefaultNetwork())
                } else {
                    val recent = if (subject == null && position != null) {
                        recentReader(position, language, profile)
                    } else {
                        null
                    }
                    recent ?: offlineStore.openLayeredReader(
                        collectionSlug,
                        language,
                        offlineOnly = !hasDefaultNetwork(),
                        hasExplicitTranslation = profile.preferredFor(language) != null
                    )
                }
            } catch (error: java.io.IOException) {
                requireLayeredOpening(binding)
                if (!known && !hasRecentTarget) return null
                throw error
            }
            requireLayeredOpening(binding)
            if (candidate == null) return null
            val volumeHint = openVolumeId.takeIf { canResumeLayeredEntry }
            val target = if (topic != null) {
                if (candidate.referenceDigest != topic.scope.arabicDigest) return null
                installedEntry?.second?.takeIf(topic::matches) ?: return null
            } else if (guest != null) {
                val exact = candidate.guestContinueLocation(guest)
                requireLayeredOpening(binding)
                exact ?: return null
            } else if (number != null) {
                val address = if (anchor?.provider == "layered") {
                    mapOf("canonicalId" to number)
                } else {
                    mapOf(
                        "kind" to "legacy",
                        "provider" to (anchor?.provider ?: "sunnah_now"),
                        "collectionSlug" to (anchor?.collectionSlug ?: collectionSlug),
                        "providerHadithId" to number
                    )
                }
                val located = try {
                    if (savedHadithId != null && targetSource == ReaderTargetSource.SAVED) {
                        candidate.savedLocation(savedHadithId, number, savedReferenceProvider)
                    } else {
                        candidate.location(address, position?.volumeId ?: volumeHint)
                    }
                } catch (cancelled: CancellationException) {
                    throw cancelled
                } catch (_: java.io.IOException) {
                    requireLayeredOpening(binding)
                    return null
                }
                requireLayeredOpening(binding)
                located ?: return null
            } else {
                null
            }
            val outline = try {
                candidate.outline(target?.volumeId ?: volumeHint)
            } catch (error: java.io.IOException) {
                requireLayeredOpening(binding)
                throw error
            }
            requireLayeredOpening(binding)
            if (topic != null && !isCurrentTopicEntry(topic)) return null
            if (!candidate.isCurrentAccount()) {
                layerRebound = true
                closeCuratedReading(accountChanged = true)
                throw LayeredAccountChanged()
            }
            firstLayeredTarget = target
            layeredSession = candidate
            layeredSessionBinding = binding
            readingProfileSubject = subject
            _state.update {
                it.copy(
                    language = language,
                    readingProfile = profile,
                    referenceSubtitle = candidate.referenceEdition.publisher
                )
            }
            layeredPages = ReaderPageContentStore { request ->
                val requested = request.target?.let { number ->
                    firstLayeredTarget?.takeIf { it.canonicalId == number }
                        ?: candidate.location(mapOf("canonicalId" to number))
                        ?: throw java.io.IOException("Layered passage unavailable")
                }
                candidate.page(request.volume, request.index, requested)
            }.also { it.beginReading() }
            curatedAccessDeadlineJob?.cancel()
            curatedAccessDeadlineJob = viewModelScope.launch {
                while (layeredSession === candidate) {
                    val remaining = (candidate.deadline - System.currentTimeMillis()).toLong()
                    if (remaining <= 0) {
                        closeCuratedReading()
                        break
                    }
                    delay(if (candidate.isRecent) minOf(remaining, 60_000L) else remaining)
                    if (candidate.isRecent && layeredSession === candidate &&
                        candidate.deadline > System.currentTimeMillis()
                    ) {
                        refreshLayeredAuthorization()
                    }
                }
            }
            return outline
        } catch (error: Exception) {
            requireLayeredOpening(binding)
            throw error
        } finally {
            if (openingLayeredBinding === binding) openingLayeredBinding = null
        }
    }

    private suspend fun requireLayeredOpening(binding: LayeredReaderAccountBinding.Snapshot) {
        observeLayeredReaderAccount(currentLibrarySession())
        currentCoroutineContext().ensureActive()
        if (openingLayeredBinding !== binding ||
            !layeredAccount.isCurrent(binding, currentLibrarySession()) ||
            (openGuestPosition != null && !isKnownGuest())
        ) {
            throw LayeredAccountChanged()
        }
    }

    private fun loadOutline() {
        outlineJob = viewModelScope.launch {
            resetWindow()
            layeredPages?.clear()
            layeredPages = null
            layeredSession = null
            layeredSessionBinding = null
            firstLayeredTarget = null
            guestLandingPending = false
            recentWindowCapture = null
            guestResumeBlock = null
            if (!canResumeLayeredEntry) {
                _state.update { it.copy(phase = Phase.Failed(OpeningFailure.ExactPassage)) }
                return@launch
            }
            if (openGuestPosition == null && !isDevelopmentContent && !isLayeredCandidate &&
                !hasRecentTarget && reviewedTopic == null && !hasDefaultNetwork()
            ) {
                if (!useOfflineOutline()) {
                    _state.update { it.copy(phase = Phase.Failed(OpeningFailure.Connection)) }
                }
                return@launch
            }
            try {
                val layeredOutline = openLayeredOutline()
                if ((
                        openGuestPosition != null || reviewedTopic != null || hasRecentTarget ||
                            isLayeredCandidate
                        ) &&
                    layeredOutline == null
                ) {
                    val failure =
                        if (hasExactEntry) OpeningFailure.ExactPassage else OpeningFailure.Outline
                    _state.update { it.copy(phase = Phase.Failed(failure)) }
                    return@launch
                }
                val result = layeredOutline ?: if (isDevelopmentContent) {
                    val published = offlineStore.publishedReaderManifest(collectionSlug)
                    val available = if (published != null ||
                        offlineStore.isPublishedCollection(collectionSlug)
                    ) {
                        published
                    } else {
                        offlineStore.refreshDevelopmentManifest()
                        offlineStore.developmentReaderManifest()
                    }
                    val manifest =
                        available ?: throw java.io.IOException("Content manifest unavailable")
                    developmentManifest = manifest
                    scheduleCuratedAccessDeadline(manifest)
                    watchCuratedAccess(manifest)
                    DevelopmentContent.outline(
                        manifest.chunks.size,
                        manifest.developmentDisplayName
                    )
                } else {
                    withTimeout(FETCH_TIMEOUT_MS) { outlineLoader() }
                }
                val target = ReaderTargetResolver.resolve(
                    ReaderTarget(
                        targetSource,
                        collectionSlug,
                        openHadithNumber.takeIf { canResumeLayeredEntry },
                        accountBoundEntryPosition
                    )
                )
                restoredPosition = target.position
                val landingNumber = firstLayeredTarget?.canonicalId ?: target.hadithNumber
                landingHadithNumber = landingNumber
                val targetVolume = target.hadithNumber?.let {
                    volumeIdForHadithNumber(it, result.volumes)
                }
                val requested = result.volumes.firstOrNull {
                    canResumeLayeredEntry && it.volumeId == openVolumeId
                }?.volumeId
                val restoredVolume = result.volumes.firstOrNull { it.volumeId == target.volumeId }?.volumeId
                val exactVolume = result.canonicalVolumeId
                    ?.takeIf {
                        exactPassage != null ||
                            target.source == ReaderTargetSource.CANONICAL_LINK
                    }
                    ?.let { id -> result.volumes.firstOrNull { it.volumeId == id }?.volumeId }
                val firstVolume =
                    firstLayeredTarget?.volumeId ?: restoredVolume ?: exactVolume ?: requested
                        ?: targetVolume
                        ?: result.volumes.firstOrNull {
                            layeredSession == null || it.hadithCount > 0
                        }?.volumeId
                _state.update { it.copy(volumes = result.volumes) }
                if (firstVolume != null) {
                    _state.update { it.copy(selectedVolumeId = firstVolume) }
                    guestLandingPending = openGuestPosition != null
                    loadPage(0, firstVolume, landingNumber)
                } else {
                    _state.update { it.copy(phase = Phase.Failed(OpeningFailure.EmptyOutline)) }
                }
            } catch (changed: LayeredAccountChanged) {
                if (openGuestPosition != null && currentCoroutineContext().isActive) {
                    _state.update { it.copy(phase = Phase.Failed(OpeningFailure.Outline)) }
                }
                throw changed
            } catch (error: Exception) {
                if (currentCoroutineContext().isActive && !useOfflineOutline()) {
                    _state.update { it.copy(phase = Phase.Failed(OpeningFailure.Outline.resolving(error))) }
                }
            }
        }
    }

    /** Open against one downloaded outline and page, with a semantic landing if requested. */
    private fun useOfflineOutline(): Boolean {
        if (openGuestPosition != null || reviewedTopic != null || hasRecentTarget ||
            isDevelopmentContent ||
            isLayeredCandidate
        ) {
            return false
        }
        val outline = offlineStore.offlineOutline(collectionSlug) ?: return false
        val defaultVolume = outline.volumes.firstOrNull()?.volumeId ?: return false
        val target = ReaderTargetResolver.resolve(
            ReaderTarget(
                targetSource,
                collectionSlug,
                openHadithNumber.takeIf { canResumeLayeredEntry },
                accountBoundEntryPosition
            )
        )
        restoredPosition = target.position
        landingHadithNumber = target.hadithNumber
        val targetVolume = target.hadithNumber?.let { number ->
            offlineStore.offlineHadith(
                exactPassage?.canonicalId ?: "sunnah_now:$collectionSlug:$number",
                collectionSlug,
                null
            )?.let {
                it.volumeId
                    ?: "1"
            }
        }
        val requested = outline.volumes.firstOrNull {
            canResumeLayeredEntry && it.volumeId == openVolumeId
        }?.volumeId
        val restoredVolume = outline.volumes.firstOrNull { it.volumeId == target.volumeId }?.volumeId
        val firstVolume = targetVolume ?: restoredVolume ?: requested ?: defaultVolume
        _state.update { it.copy(volumes = outline.volumes, selectedVolumeId = firstVolume) }
        return useOfflinePage(0, firstVolume, target.hadithNumber)
    }

    fun volumeIdForHadithNumber(
        hadithNumber: String,
        volumes: List<OutlineVolume>,
    ): String? = Companion.volumeIdForHadithNumber(hadithNumber, volumes)

    companion object {
        private const val FETCH_TIMEOUT_MS = 10_000L

        fun volumeIdForHadithNumber(hadithNumber: String, volumes: List<OutlineVolume>): String? =
            volumeIdForProviderReference(hadithNumber, volumes)

        /**
         * R6A: short collection name for the compact source label
         * (`Bukhari – 57`). Falls back to the full collection name for
         * unknown slugs; never synthesized from anything else.
         */
        fun shortCollectionName(collectionSlug: String, fallbackName: String): String =
            when (collectionSlug) {
                "bukhari" -> "Bukhari"
                "muslim" -> "Muslim"
                "sunan-nasai" -> "Nasa'i"
                "abu-dawood" -> "Abu Dawood"
                "tirmidhi" -> "Tirmidhi"
                "ibn-majah" -> "Ibn Majah"
                "mishkat-al-masabih" -> "Mishkat"
                else -> fallbackName
            }

        /**
         * R6A: trailing number in a `Volume N` outline title, for localized
         * formatting (`reader_volume_title`). Null for any other title shape;
         * callers then render the raw title unchanged.
         */
        fun volumeTitleNumber(title: String): Int? =
            Regex("^Volume\\s+(\\d+)$").find(title.trim())?.groupValues?.get(1)?.toIntOrNull()

        fun cachedVolumeRange(
            pages: List<ReaderPageResult>,
            volumeId: String
        ): Pair<String, String>? {
            val firstPage = pages.firstOrNull() ?: return null
            val collection = firstPage.items.firstOrNull()?.collectionSlug ?: return null
            if (firstPage.totalPagesInt != pages.size || pages.last().hasMore ||
                pages.withIndex().any { (index, page) ->
                    page.pageNumber != index + 1 || page.totalPages != firstPage.totalPages ||
                        page.contentVersion != firstPage.contentVersion ||
                        page.paginationVersion != firstPage.paginationVersion ||
                        page.hasMore != (index + 1 < firstPage.totalPagesInt) ||
                        page.items.isEmpty() ||
                        page.items.any {
                            it.volumeId != volumeId ||
                                it.collectionSlug != collection
                        }
                }
            ) {
                return null
            }
            val first = firstPage.items.first().rangeDisplayNumber ?: return null
            val last = pages.last().items.last().rangeDisplayNumber ?: return null
            return first to last
        }

    }

    fun selectVolume(volumeId: String) {
        preparedEpoch++
        cancelPendingTurn()
        if (volumeId == _state.value.selectedVolumeId) {
            _state.update { it.copy(preparedCacheRevision = it.preparedCacheRevision + 1) }
            return
        }
        saveCurrentProgress()
        resetWindow()
        cancelPageLoad()
        _state.update {
            it.copy(
                selectedVolumeId = volumeId,
                pages = emptyList(),
                pageIndex = 0,
                translations = emptyMap(), translationAllowances = emptyMap(),
                verticalLanding = null,
            )
        }
        cancelTranslationRun()
        loadPage(0, volumeId)
    }

    /** One page-pill target for both buttons and the outward-edge swipe. */
    internal fun followPill(pill: ReaderPagePills.Pill) {
        when (val target = pill.target) {
            is ReaderPagePills.Target.Page -> onPageSettled(target.index)
            is ReaderPagePills.Target.VolumeFirst -> switchToVolume(target.volumeId, VolumeEdge.FIRST)
            is ReaderPagePills.Target.VolumeLast -> switchToVolume(target.volumeId, VolumeEdge.LAST)
        }
    }

    enum class VolumeEdge { FIRST, LAST }

    /**
     * Saves the current R1 anchor, then fetches the requested edge of an
     * adjacent source-provided volume. The new edge becomes the R2 target;
     * the committed page remains readable until that exact edge is ready.
     */
    fun switchToVolume(volumeId: String, edge: VolumeEdge) {
        if (volumeId == _state.value.selectedVolumeId || _state.value.volumes.none { it.volumeId == volumeId }) return
        requestTurn(TurnTarget.VolumeEdge(volumeId, edge))
    }

    private fun startVolumeEdge(volumeId: String, edge: VolumeEdge) {
        pageLoadOperation = PageLoadOperation.Edge(volumeId, edge)
        _state.update { it.copy(isLoadingPage = true) }
        val generation = pageGeneration
        pageJob = viewModelScope.launch {
            try {
                val first = (if (edge == VolumeEdge.LAST) pageStore.peekLast(collectionSlug, volumeId) else null) ?: fetchPage(volumeId, 0)
                val landing = if (edge == VolumeEdge.FIRST) 0 else maxOf(0, first.totalPagesInt - 1)
                val last = if (landing == 0) first else {
                    fetchPage(volumeId, landing)
                }
                if (generation != pageGeneration) return@launch
                val pages = if (landing == 0) listOf(first) else {
                    List(landing) { emptyPage() } + last
                }
                _state.update {
                    it.copy(pages = pages, pageIndex = landing, phase = Phase.Reading)
                }
                requestRecentLanding(landing)
                scheduleTranslationsForCurrentPage()
                cacheAdjacentVolumes()
                saveCurrentProgress()
            } catch (_: CancellationException) {
                // A newer page or volume target replaced this fetch.
            } catch (error: Exception) {
                if (generation == pageGeneration && _state.value.pages.isEmpty()) {
                    _state.update { it.copy(phase = Phase.Failed(OpeningFailure.Page.resolving(error))) }
                }
            } finally {
                if (generation == pageGeneration) { pageLoadOperation = null; _state.update { it.copy(isLoadingPage = false) } }
            }
        }
    }

    /**
     * R5: selects the volume holding [chapter] and targets the chapter's
     * first hadith through the same R2 target path as canonical links
     * (backend resolves the containing page; stale numbers keep volume
     * start via the resolver fallback).
     */
    fun selectChapter(volumeId: String, chapter: OutlineChapter) {
        if (chapter.firstProviderHadithId.isEmpty()) return
        jumpToHadith(volumeId, chapter.firstProviderHadithId)
    }

    suspend fun jumpToLayeredReference(number: String): Boolean {
        val session = layeredSession ?: return false
        if (number.isBlank() || '\u0000' in number) return false
        val location = try {
            val legacy = if (CanonicalHadithLink.isValidProviderHadithId(number, collectionSlug)) {
                session.location(
                    mapOf(
                        "kind" to "legacy",
                        "provider" to "sunnah_now",
                        "collectionSlug" to collectionSlug,
                        "providerHadithId" to number
                    )
                )
            } else {
                null
            }
            legacy ?: session.search(number, "ar", referencesOnly = true).singleOrNull()
                ?.let { session.searchLocation(it, "ar") }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            null
        } ?: return false
        if (layeredSession !== session) return false
        firstLayeredTarget = location
        jumpToHadith(location.volumeId, location.canonicalId)
        return true
    }

    /**
     * R5: jump-to-reference from the contents sheet. Well-formed input
     * navigates via the same path as canonical links: the volume holding
     * the number, or the first volume's start when the number is stale.
     * Returns false for malformed input (the sheet stays open with an
     * inline error); true dismisses the sheet.
     */
    fun jumpToReference(number: String): Boolean {
        val trimmed = number.trim()
        if (!CanonicalHadithLink.isValidProviderHadithId(trimmed, collectionSlug)) return false
        if (isDevelopmentContent) {
            if (developmentManifest?.chunks?.any { it.number == trimmed } != true) return false
            jumpToHadith("1", trimmed)
            return true
        }
        val volumes = _state.value.volumes
        if (volumes.isEmpty()) return false
        val volumeId = volumeIdForHadithNumber(trimmed, volumes)
        // A stale number carries no page target: land at the first volume's
        // start, exactly like a stale canonical link.
        if (volumeId == null) {
            selectVolumeFallback(volumes.first().volumeId)
        } else {
            jumpToHadith(volumeId, trimmed, fromContents = true)
        }
        return true
    }

    private fun selectVolumeFallback(volumeId: String) {
        resetWindow()
        preparedEpoch++
        cancelPendingTurn()
        cancelPageLoad()
        landingHadithNumber = null
        restoredPosition = null
        _state.update {
            it.copy(
                selectedVolumeId = volumeId,
                pages = emptyList(),
                pageIndex = 0,
                translations = emptyMap(), translationAllowances = emptyMap(),
                verticalLanding = null,
            )
        }
        cancelTranslationRun()
        loadPage(0, volumeId)
    }

    /** Resets onto [volumeId] and lands the pager on the page holding [hadithNumber]. */
    private fun jumpToHadith(
        volumeId: String,
        hadithNumber: String,
        fromContents: Boolean = false
    ) {
        preparedEpoch++
        cancelPendingTurn()
        cancelPageLoad()
        if (fromContents && layeredSession == null && !isDevelopmentContent &&
            !isLayeredCandidate
        ) {
            pendingPublicReference = PageLoadOperation.Page(0, volumeId, hadithNumber)
        }
        resetWindow()
        landingHadithNumber = hadithNumber
        restoredPosition = null
        cancelTranslationRun()
        _state.update {
            it.copy(
                selectedVolumeId = volumeId,
                pages = emptyList(),
                pageIndex = 0,
                translations = emptyMap(), translationAllowances = emptyMap(),
                verticalLanding = null,
            )
        }
        loadPage(0, volumeId, hadithNumber)
    }

    fun setLanguage(code: String) {
        val current = _state.value
        if (code == current.language) return
        if (layeredSession != null && code !in publishedTranslationLocales.orEmpty()) return
        preparedEpoch++
        cancelPendingTurn()
        cancelGenerationRequests()
        cancelTranslationRun()
        val profile = current.readingProfile.forLanguage(code)
        searchSelection = null
        if (layeredSession != null) {
            if (!persistReadingProfile(profile)) return
            turns.clear()
            _layeredSearchRevision.update { it + 1 }
        }
        guestResumeBlock = null
        app.preferences.setTranslationLocale(code)
        _state.update {
            it.copy(
                language = code,
                readingProfile = profile,
                translations = emptyMap(),
                translationAllowances = emptyMap(),
                publishedPassages = emptyMap(),
                searchSelection = null
            )
        }
        scheduleTranslationsForCurrentPage()
    }

    // Paging

    /**
     * Loads reader page `index` (0-based) for the given volume. Pages before
     * the requested one are filled with empty results so the page index stays
     * aligned. When jumpToHadithNumber is set (continue reading), the backend
     * resolves the containing page and it lands at its true position.
     */
    private fun loadPage(index: Int, volumeId: String, jumpToHadithNumber: String? = null) {
        if (_state.value.isLoadingPage) return
        pageLoadOperation = PageLoadOperation.Page(index, volumeId, jumpToHadithNumber)
        _state.update { it.copy(isLoadingPage = true) }
        val generation = pageGeneration
        pageJob = viewModelScope.launch {
            var shouldPrefetchNeighbor = false
            try {
                val result = withTimeout(FETCH_TIMEOUT_MS) {
                    fetchPage(volumeId, index, jumpToHadithNumber)
                }
                if (generation != pageGeneration) return@launch
                if (_state.value.phase == Phase.LoadingOutline &&
                    !matchesEntryPage(result, jumpToHadithNumber)
                ) {
                    pageStore.discardRejectedPage(collectionSlug, volumeId, result)
                    if (!useOfflinePage(index, volumeId, jumpToHadithNumber)) {
                        _state.update { it.copy(phase = Phase.Failed(OpeningFailure.ExactPassage)) }
                    }
                    return@launch
                }
                val guest = openGuestPosition.takeIf { guestLandingPending }
                if (guest != null) {
                    val row = result.items.singleOrNull()
                    check(row != null && guest.matchesPassage(row)) {
                        "Guest resume passage unavailable"
                    }
                    val session = checkNotNull(layeredSession)
                    val display =
                        withTimeout(FETCH_TIMEOUT_MS) { readExactGuestDisplay(guest, session, row) }
                    if (generation != pageGeneration) return@launch
                    val current = _state.value
                    check(
                        isKnownGuest() && isLiveLayeredSession() && layeredSession === session &&
                            guestDisplayMatches(guest, current.language, current.readingProfile)
                    ) { "Guest resume display changed" }
                    guestResumeBlock = display
                }
                val recentSession = layeredSession?.takeIf {
                    it.isRecent && _state.value.phase == Phase.LoadingOutline
                }
                val recentDisplay = recentSession?.let { session ->
                    val row = checkNotNull(result.items.singleOrNull())
                    val current = _state.value
                    val display = withTimeout(FETCH_TIMEOUT_MS) {
                        readRecentDisplay(session, row, current)
                    }
                    if (generation != pageGeneration) return@launch
                    val live = _state.value
                    check(
                        isLiveLayeredSession() && layeredSession === session &&
                            live.language == current.language &&
                            live.readingProfile == current.readingProfile
                    ) { "Recent reading display changed" }
                    mapOf(row.internalId to display)
                }
                if (_state.value.phase == Phase.LoadingOutline && result.items.isEmpty()) {
                    if (!useOfflinePage(index, volumeId, jumpToHadithNumber)) {
                        _state.update { it.copy(phase = Phase.Failed(OpeningFailure.EmptyPage)) }
                    }
                    return@launch
                }
                _state.update { s ->
                    val landingIndex = if (jumpToHadithNumber != null) maxOf(0, result.pageNumber - 1) else index
                    val pages = s.pages.toMutableList()
                    while (pages.size < landingIndex) pages.add(emptyPage())
                    if (landingIndex in
                        pages.indices
                    ) {
                        pages[landingIndex] = result
                    } else {
                        pages.add(result)
                    }
                    val guestBlocks = if (guest == null) {
                        null
                    } else {
                        guestResumeBlock?.let {
                            mapOf(guest.canonicalId to it)
                        }
                    }
                    val exactDisplay = guestBlocks ?: recentDisplay
                    s.copy(
                        pages = pages,
                        phase = Phase.Reading,
                        publishedPassages = exactDisplay ?: s.publishedPassages,
                        translations = exactDisplay?.loadedTexts() ?: s.translations
                    )
                }
                if (jumpToHadithNumber != null) {
                    val landingIndex = maxOf(0, result.pageNumber - 1)
                    _state.update { it.copy(pageIndex = landingIndex) }
                    requestEntryLanding(landingIndex)
                    if (layeredSession != null && recentDisplay == null) {
                        scheduleTranslationsForCurrentPage()
                    }
                    restoreCachedNeighbors()
                    trimPageSlots()
                    shouldPrefetchNeighbor = true
                } else if (_state.value.pageIndex == index) {
                    if (_state.value.verticalLanding == null || _state.value.verticalLanding?.landing == ReaderVerticalLanding.Header) requestRecentLanding(index)
                    restoreCachedNeighbors()
                    trimPageSlots()
                    scheduleTranslationsForCurrentPage()
                    shouldPrefetchNeighbor = true
                } else if (index == _state.value.pageIndex + 1) {
                    shouldPrefetchNeighbor = true
                }
                trimPageSlots()
                cacheAdjacentVolumes()
            } catch (error: Exception) {
                if (generation == pageGeneration && currentCoroutineContext().isActive && !useOfflinePage(index, volumeId, jumpToHadithNumber) &&
                    _state.value.pages.isEmpty()
                ) {
                    _state.update { it.copy(phase = Phase.Failed(OpeningFailure.Page.resolving(error))) }
                }
            } finally {
                if (generation == pageGeneration) {
                    pageLoadOperation = null
                    if (_state.value.phase !is Phase.Failed) pendingPublicReference = null
                    _state.update { it.copy(isLoadingPage = false) }
                    if (shouldPrefetchNeighbor) prefetchForwardIfNeeded()
                }
            }
        }
    }

    private fun matchesEntryPage(result: ReaderPageResult, target: String?): Boolean {
        val topic = reviewedTopic
        if (topic != null) {
            return isCurrentTopicEntry(topic) &&
                (topic.scope.locale == "ar" || _state.value.language == topic.scope.locale) &&
                result.items.any { row ->
                    row.provider == "layered" && row.collectionSlug == topic.scope.collection &&
                        row.canonicalId == topic.location.canonicalId &&
                        row.layeredArabicIndexSHA256 == topic.location.indexSHA256
                }
        }
        val passage = exactPassage
        if (passage != null) return passage.matchesLanding(result, target)
        if (targetSource == ReaderTargetSource.SAVED && savedHadithId != null &&
            canResumeLayeredEntry
        ) {
            val number = openHadithNumber ?: return false
            return result.items.count {
                it.matchesSavedEntry(savedHadithId, collectionSlug, number, savedReferenceProvider)
            } == 1
        }
        val saved = accountBoundEntryPosition
        if (saved != null) {
            return saved.matchesEntryPage(result)
        }
        if (target == null) return true
        return result.items.any {
            it.collectionSlug == collectionSlug && it.providerHadithId == target
        }
    }

    private fun emptyPage() = ReaderPageResult(items = emptyList(), page = 0.0)

    /**
     * O2: when a page fetch fails and a verified dump is active, serve the
     * page from disk with the same content-sized chunking. Positions still
     * resolve by semantic anchor, so approximate page numbers never strand
     * the reader. Returns false when no dump covers the request.
     */
    private fun useOfflinePage(index: Int, volumeId: String, jumpToHadithNumber: String?): Boolean {
        if (openGuestPosition != null || reviewedTopic != null || isDevelopmentContent ||
            layeredSession != null
        ) {
            return false
        }
        if (jumpToHadithNumber == null &&
            _state.value.pages.any { !it.isPlaceholder && !it.isLegacyPage() }
        ) {
            return false
        }
        val result =
            offlineStore.offlinePage(
                collectionSlug,
                volumeId,
                index,
                _state.value.language,
                jumpToHadithNumber
            )
                ?.takeIf { it.items.isNotEmpty() } ?: return false
        if (_state.value.phase == Phase.LoadingOutline &&
            !matchesEntryPage(result, jumpToHadithNumber)
        ) {
            return false
        }
        usedOfflineForEntry = true
        val landingIndex = if (jumpToHadithNumber == null) index else maxOf(0, result.pageNumber - 1)
        _state.update { s ->
            val pages = s.pages.toMutableList()
            while (pages.size < landingIndex) pages.add(emptyPage())
            if (landingIndex in pages.indices) pages[landingIndex] = result else pages.add(result)
            s.copy(pages = pages, phase = Phase.Reading, pageIndex = if (jumpToHadithNumber == null) s.pageIndex else landingIndex)
        }
        if (jumpToHadithNumber != null) requestEntryLanding(landingIndex)
        return true
    }

    /** Swiping back onto a skipped-by-jump page loads it on demand. */
    fun onPageSettled(index: Int) {
        val s = _state.value
        if (index == s.pageIndex) { cancelPendingTurn(); return }
        val volume = s.selectedVolumeId ?: return
        if (activeWindow() != null) {
            requestTurn(TurnTarget.Page(volume, index))
            return
        }
        if (s.pages.getOrNull(index)?.isPlaceholder != false) {
            requestTurn(TurnTarget.Page(volume, index))
            return
        }
        cancelPendingTurn()
        _state.update { it.copy(pageIndex = index) }
        restoreCachedNeighbors()
        requestRecentLanding(index)
        trimPageSlots()
        val pages = _state.value.pages
        if (index in pages.indices && pages[index].isPlaceholder) {
            s.selectedVolumeId?.let { loadPage(index, it) }
        }
        prefetchForwardIfNeeded()
        if (layeredSession != null) cacheAdjacentVolumes()
        saveCurrentProgress()
        scheduleTranslationsForCurrentPage()
    }

    /**
     * Loads the next reader page when the selection moves onto or within one
     * page of the loaded edge. The selection may legitimately sit one past
     * the last loaded page while its content is in flight.
     */
    private fun prefetchForwardIfNeeded() {
        if (layeredSession != null) return
        val s = _state.value
        if (s.isLoadingPage || s.pages.getOrNull(s.pageIndex)?.isLegacyPage() == true) return
        val lastPage = s.pages.lastOrNull() ?: return
        if (!lastPage.hasMore) return
        val manifest = developmentManifest
        val unreadLimit = if (manifest?.offlineAccessUntil != null) {
            val record = offlineStore.recordFor(collectionSlug)
            if (record.activeBase == manifest.contentVersion ||
                record.previousBase == manifest.contentVersion
            ) {
                1
            } else {
                2
            }
        } else {
            1
        }
        if (s.pages.lastIndex - s.pageIndex >= unreadLimit) return
        s.selectedVolumeId?.let { loadPage(s.pages.size, it) }
    }

    private fun neighborTargets(): List<Pair<String, Int>> {
        val state = _state.value
        val volume = state.selectedVolumeId ?: return emptyList()
        val pills = pagePills()
        return listOfNotNull(pills.previous?.target, pills.next?.target).mapNotNull { target ->
            when (target) {
                is ReaderPagePills.Target.Page -> volume to target.index
                is ReaderPagePills.Target.VolumeFirst -> target.volumeId to 0
                is ReaderPagePills.Target.VolumeLast ->
                    state.volumes
                        .firstOrNull { it.volumeId == target.volumeId && it.hadithCount > 0 }
                        ?.let { it.volumeId to (it.hadithCount.toInt() - 1) }
            }
        }.distinct()
    }

    private fun warmLayeredNeighbors(session: LayeredReaderSession, state: ReaderState) {
        if (!isLiveLayeredSession() || session.isRecent) return
        val scope = neighborScope(session)
        if (neighborJobScope != scope) {
            neighborJobs.values.toList().forEach { it.cancel() }
            neighborJobs.clear()
            neighborAttempted.clear()
            neighborJobScope = scope
        }
        val targets = neighborTargets()
        neighborAttempted.retainAll(targets.toSet())
        for (key in neighborJobs.keys.toList()) {
            if (key !in targets) neighborJobs.remove(key)?.cancel()
        }
        for ((volume, index) in targets) {
            val key = volume to index
            val cached = pageStore.peek(collectionSlug, volume, index)
            val warm = cached?.items?.singleOrNull()?.let { warmPublication(session, it) }
            val retained = cached?.let { turns.returningTo(it) }?.let { previewPassages(it) }
            if (warm != null || !retained.isNullOrEmpty() || !neighborAttempted.add(key)) continue
            val job = viewModelScope.launch(start = CoroutineStart.LAZY) {
                fun valid(): Boolean = layeredSession === session && isLiveLayeredSession() &&
                    session.stillAllows(session.referenceDigest, session.deadline) &&
                    neighborScope(session) == scope &&
                    key in neighborTargets() && _state.value.phase == Phase.Reading
                try {
                    scope.authorization?.join()
                    if (!valid()) return@launch
                    val page = fetchPage(volume, index)
                    if (!valid() || !pageStore.isCompatible(page, collectionSlug)) return@launch
                    _state.update { it.copy(preparedCacheRevision = it.preparedCacheRevision + 1) }
                    val row = page.items.singleOrNull() ?: return@launch
                    translationJob?.join()
                    if (!valid()) return@launch
                    val block = warmPublication(session, row) ?: publishedBlock(session, row, state)
                    if (!valid() || !session.permits(block)) return@launch
                    neighborPublications.remember(scope, row, block)
                    _state.update { it.copy(preparedCacheRevision = it.preparedCacheRevision + 1) }
                    schedulePublishedExpiry(translationGeneration, _state.value.publishedPassages)
                    if (volume !=
                        state.selectedVolumeId
                    ) {
                        loadLayeredVolumeTitle(volume, cachedOnly = true)
                    }
                } catch (cancelled: CancellationException) {
                    throw cancelled
                } catch (_: Exception) {
                } finally {
                    if (neighborJobs[key] ===
                        currentCoroutineContext()[Job]
                    ) {
                        neighborJobs.remove(key)
                    }
                }
            }
            neighborJobs[key] = job
            job.start()
        }
    }

    private fun cacheAdjacentVolumes() {
        val state = _state.value
        if (state.phase != Phase.Reading) return
        val session = layeredSession
        if (session != null) {
            warmLayeredNeighbors(session, state)
            return
        }
        val targets = ReaderPrefetch.adjacentVolumeIds(state.volumes, state.selectedVolumeId)
        for (volume in targets) {
            viewModelScope.launch {
                try {
                    fetchPage(volume, 0)
                    _state.update { it.copy(preparedCacheRevision = it.preparedCacheRevision + 1) }
                } catch (cancelled: CancellationException) {
                    throw cancelled
                } catch (_: Exception) {
                }
            }
        }
    }

    private suspend fun fetchPage(volume: String, index: Int, target: String? = null): ReaderPageResult =
        pageStore.load(ReaderPageContentStore.Request(collectionSlug, volume, index, target))

    private fun restoreCachedNeighbors() {
        val state = _state.value
        if (state.pages.getOrNull(state.pageIndex)?.isLegacyPage() == true) return
        val volume = state.selectedVolumeId ?: return
        val pages = state.pages.toMutableList()
        for (index in listOf(state.pageIndex - 1, state.pageIndex, state.pageIndex + 1)) {
            val page = pages.getOrNull(index) ?: continue
            if (!pageStore.isCompatible(page, collectionSlug)) pages[index] = emptyPage()
            if (pages[index].isPlaceholder) {
                pageStore.peek(collectionSlug, volume, index)?.let { pages[index] = it }
            }
        }
        if (pages != state.pages) _state.update { it.copy(pages = pages) }
    }

    private fun trimPageSlots() {
        val state = _state.value
        val pinned = setOf(state.pageIndex - 1, state.pageIndex, state.pageIndex + 1, state.pages.lastIndex)
        val pages = state.pages.mapIndexed { index, page -> if (index in pinned) page else emptyPage() }
        if (pages != state.pages) _state.update { it.copy(pages = pages) }
    }

    internal suspend fun searchCoverage(): LayeredReaderSession.SearchCoverage {
        val state = _state.value
        val preferred = state.readingProfile.preferredSource?.takeIf { it.locale == state.language }
        val empty = LayeredReaderSession.SearchCoverage(emptyList(), emptyList())
        val session = layeredSession ?: return empty
        if (!isLiveLayeredSession()) return empty
        val coverage = session.combinedSearchCoverage(
            state.language,
            hasDefaultNetwork(),
            preferred?.manifestDigest
        )
        return coverage.takeIf { layeredSession === session && isLiveLayeredSession() } ?: empty
    }

    internal val canSearchMeaning: Boolean
        get() =
            isLayeredReading &&
                collectionSlug in
                setOf(
                    "fawaz-ara-nawawi",
                    "samt-muwatta-malik"
                )

    internal suspend fun searchMeaning(text: String, locale: String): EnglishSearchResult? {
        val session = layeredSession ?: return null
        if (!isLiveLayeredSession() || !hasDefaultNetwork()) return null
        val revision = _layeredSearchRevision.value
        val language = _state.value.language
        val hit = session.meaning(text, locale)
        return hit?.takeIf {
            layeredSession === session && isLiveLayeredSession() &&
                revision == _layeredSearchRevision.value && _state.value.language == language
        }
    }

    suspend fun searchEnglish(text: String): List<EnglishSearchResult> {
        val state = _state.value
        val preferred = state.readingProfile.preferredSource?.takeIf { it.locale == state.language }
        val session = layeredSession ?: return searchLoader(text)
        if (!isLiveLayeredSession()) return emptyList()
        val matches = session.search(
            text,
            state.language,
            networkAvailable = hasDefaultNetwork(),
            preferredDigest = preferred?.manifestDigest
        )
        return matches.takeIf { layeredSession === session && isLiveLayeredSession() }.orEmpty()
    }

    internal suspend fun openSearchResult(result: EnglishSearchResult): Boolean {
        val session = layeredSession
            ?: return result.searchDigest == null && result.layeredLocation == null &&
                navigateToSearchResult(result)
        val revision = _layeredSearchRevision.value
        val locale = _state.value.language
        val location = session.searchLocation(result, locale) ?: return false
        if (layeredSession !== session || !isLiveLayeredSession() ||
            _layeredSearchRevision.value != revision || _state.value.language != locale
        ) {
            return false
        }
        val matchedLocale = result.searchLocale
        val matchedDigest = result.searchDigest
        searchSelection = if (matchedLocale != null && matchedDigest != null) {
            LayeredSearchSelection(location.canonicalId, matchedLocale, matchedDigest)
        } else {
            null
        }
        _state.update { it.copy(searchSelection = searchSelection) }
        firstLayeredTarget = location
        jumpToHadith(location.volumeId, location.canonicalId)
        return true
    }

    /**
     * R6 round 3: a search hit navigates exact through the R2 target path
     * (volume locator plus landing hadith, same stale fallback as canonical
     * links). Returns false when the hit names another collection, which
     * this reader cannot resolve.
     */
    fun navigateToSearchResult(result: EnglishSearchResult): Boolean {
        if (result.collectionSlug != collectionSlug) return false
        val volumes = _state.value.volumes
        if (volumes.isEmpty()) return false
        val volumeId = volumeIdForHadithNumber(result.providerHadithId, volumes)
            ?: volumes.first().volumeId
        jumpToHadith(volumeId, result.providerHadithId)
        return true
    }

    fun navigateToSaved(ref: HadithRef): Boolean {
        if (ref.collectionSlug != collectionSlug) return false
        val number = ref.hadithNumber?.takeIf(String::isNotBlank) ?: return false
        val state = _state.value
        val row = state.pages.flatMap { it.items }.singleOrNull {
            it.matchesSavedEntry(ref.hadithId, ref.collectionSlug, number, ref.provider)
        } ?: return false
        val volumeId = row.volumeId?.takeIf { id -> state.volumes.any { it.volumeId == id } }
            ?: return false
        jumpToHadith(volumeId, if (row.provider == "layered") row.canonicalId else number)
        return true
    }

    // Translations

    private var openedTranslationVisible = false

    internal fun setOpenedTranslationVisible(visible: Boolean) {
        openedTranslationVisible = visible
        if (visible) resolveSettledPassage() else openedTranslation.clear()
    }

    private fun resolveSettledPassage() {
        if (!openedTranslationVisible) return
        val row = settledPassage ?: return
        if (guestResumeBlock != null && openGuestPosition?.matchesPassage(row) == true) return
        val current = _state.value
        val block = current.publishedPassages[row.internalId] ?: return
        val visible = current.readingProfile.translationVisible
            ?: app.preferences.preferences.value.translationVisible
        val missing = block.primary is LayeredReadingTranslation.MissingText
        if (!visible || !missing || block.selectedBySearch || block.locale != current.language ||
            !current.readingProfile.fillsMissing ||
            block.locale.isBlank() || block.locale == "ar" || row.arabicText.isBlank()
        ) {
            openedTranslation.clear()
            return
        }
        openLayeredAi(row, block.locale, automatic = true)
    }

    internal fun openLayeredAi(hadith: ReaderHadith, locale: String? = null) {
        openLayeredAi(hadith, locale, automatic = false)
    }

    private fun openLayeredAi(
        hadith: ReaderHadith,
        locale: String?,
        automatic: Boolean,
        explanation: Boolean = false
    ) {
        val session = layeredSession ?: return
        val current = _state.value
        val passage = currentPageHadiths().firstOrNull { it == hadith } ?: return
        if (!isLiveLayeredSession() || session.deadline <= System.currentTimeMillis()) return
        val preferredLanguage =
            current.publishedPassages[passage.internalId]?.locale ?: current.language
        val targetLanguage = (locale ?: preferredLanguage).takeUnless {
            it.isBlank() || it == "ar"
        } ?: "en"
        val account = currentLibrarySession()
        val choice = app.preferences.effectiveAutomaticTranslationChoice()
        if (!automatic) layeredAiPassage = passage
        val body = passage.layeredPublisherDetails?.explanation?.takeIf { it.isNotBlank() }
        val edition = session.referenceEdition
        val original = if (explanation) body ?: return else passage.arabicText
        val credit = body?.let { "${edition.publisher} · ${edition.revision}" }
        if (reviewedTopic != null || !hasDefaultNetwork()) {
            if (automatic) return
            layeredAi.showUnavailable(
                LayeredAiPanel(
                    passage.referenceDisplay,
                    targetLanguage,
                    LayeredAiStage.Blocked("offline"),
                    passage.internalId,
                    credit,
                    explanation
                )
            )
            return
        }
        val target = LayeredGenerationTarget(
            profile = if (explanation) "publisher-explanation-v1" else "arabic-direct-v1",
            collectionId = session.referenceCollectionId,
            editionId = session.referenceEdition.editionId,
            arabicManifestSHA256 = session.referenceDigest,
            canonicalId = passage.canonicalId,
            locale = targetLanguage
        )
        val renderedPrimary =
            current.publishedPassages[passage.internalId]?.takeIf { it.locale == targetLanguage }
                ?.primary
        val selectedTranslation = searchSelection?.takeIf {
            it.canonicalId == passage.canonicalId && it.locale == targetLanguage
        }?.digest ?: current.readingProfile.preferredSource?.takeIf {
            it.locale == targetLanguage
        }?.manifestDigest ?: current.readingProfile.comparison?.takeIf {
            it.locale == targetLanguage && targetLanguage != current.language
        }?.manifestDigest ?: when (renderedPrimary) {
            is LayeredReadingTranslation.Available -> renderedPrimary.option.manifestDigest
            is LayeredReadingTranslation.MissingText -> renderedPrimary.option.manifestDigest
            else -> null
        }
        val selection = LayeredAiSelection(
            passageId = passage.internalId,
            target = target,
            subject = account?.subject,
            originalDigest = OfflineDumps.sha256Hex(original.encodeToByteArray()),
            explanationCredit = credit,
            reference = passage.referenceDisplay,
            translationDigest = selectedTranslation,
            hasRenderedPublisher = {
                val published = _state.value.publishedPassages[passage.internalId]
                listOfNotNull(published?.primary, published?.comparison)
                    .filterIsInstance<LayeredReadingTranslation.Available>()
                    .any {
                        val details = it.text.layeredPublisherDetails
                        it.option.locale == targetLanguage &&
                            (!explanation || !details?.explanation.isNullOrBlank()) &&
                            session.stillAllows(it.option.manifestDigest, it.expiresAt)
                    }
            },
            isCurrent = {
                val now = _state.value
                val stillVisible = openedTranslationVisible && settledPassage == passage &&
                    app.preferences.effectiveAutomaticTranslationChoice() == choice
                layeredSession === session &&
                    isLiveLayeredSession() &&
                    currentLibrarySession() == account &&
                    session.deadline > System.currentTimeMillis() &&
                    (!automatic || stillVisible) &&
                    now.language == current.language &&
                    now.readingProfile == current.readingProfile &&
                    now.searchSelection == current.searchSelection &&
                    now.pageIndex == current.pageIndex &&
                    now.selectedVolumeId == current.selectedVolumeId &&
                    currentPageHadiths().any { it == passage }
            }
        )
        if (automatic) {
            openedTranslation.resolveOpened(selection, allowGeneration = choice == true) { digest ->
                val alternative = session.readingTranslation(passage, targetLanguage, digest, true)
                if (selection.isCurrent() && alternative is LayeredReadingTranslation.Available &&
                    alternative.option.manifestDigest == digest &&
                    alternative.option.locale == targetLanguage &&
                    session.stillAllows(digest, alternative.expiresAt)
                ) {
                    val key = passage.internalId
                    val block = _state.value.publishedPassages[key] ?: return@resolveOpened
                    val resolved = block.copy(primary = alternative, filledFromAlternative = true)
                    val loaded = TranslationUiState.Loaded(alternative.text)
                    _state.update {
                        it.copy(
                            publishedPassages = it.publishedPassages + (key to resolved),
                            translations = it.translations + (key to loaded)
                        )
                    }
                    publicationDeadlineJob?.cancel()
                    schedulePublishedExpiry(translationGeneration, _state.value.publishedPassages)
                }
            }
        } else {
            layeredAi.open(selection)
        }
    }

    internal fun checkLayeredAi(locale: String) {
        val panel = layeredAi.state.value ?: return
        layeredAiPassage?.let { openLayeredAi(it, locale, false, panel.explanation) }
    }

    internal fun selectLayeredExplanation(selected: Boolean) {
        val panel = layeredAi.state.value ?: return
        layeredAiPassage?.let { openLayeredAi(it, panel.locale, false, selected) }
    }

    internal fun generateLayeredAi() = layeredAi.generate()

    internal fun publishedLandingReady(
        request: ReaderVerticalLandingRequest,
        state: ReaderState
    ): Boolean {
        if (!request.waitForPublishedDisplay) return true
        val live = _state.value
        if (live.verticalLanding != request) return false
        val guest = openGuestPosition
        if (!isLiveLayeredSession() || (guest != null && !isKnownGuest())) {
            layerRebound = true
            closeCuratedReading(accountChanged = true)
            return false
        }
        if (guest == null) {
            val row = live.pages.getOrNull(live.pageIndex)?.items?.singleOrNull() ?: return false
            val display = live.publishedPassages[row.internalId] ?: return false
            return display == state.publishedPassages[row.internalId]
        }
        val block = guestResumeBlock
        if (block == null ||
            !guestDisplayMatches(guest, live.language, live.readingProfile) ||
            live.publishedPassages[guest.canonicalId] != block
        ) {
            closeCuratedReading()
            return false
        }
        return state.publishedPassages[guest.canonicalId] == block
    }

    internal fun cancelLayeredAi() = layeredAi.cancel()

    internal fun closeLayeredAi() {
        layeredAiPassage = null
        layeredAi.clear()
    }

    internal fun clearOpenedTranslation() {
        settledPassage = null
        openedTranslation.clear()
    }

    private fun cancelTranslationRun() {
        clearOpenedTranslation()
        closeLayeredAi()
        translationJob?.cancel()
        translationJob = null
        translationGeneration += 1
        if (isDevelopmentContent) {
            publicationDeadlineJob?.cancel()
            _state.update { it.copy(curatedTranslations = emptyMap()) }
        }
    }

    private suspend fun readRecentDisplay(
        session: LayeredReaderSession,
        row: ReaderHadith,
        state: ReaderState
    ): LayeredPublishedPassage {
        val preferences = app.preferences.preferences.value
        val profile = state.readingProfile
        val locale = state.language
        val translated = locale != "ar" &&
            (profile.translationVisible ?: preferences.translationVisible)
        val primary = if (translated) {
            val digest = profile.preferredFor(locale)?.manifestDigest
            val block = session.readingTranslation(row, locale, digest, networkAvailable = false)
            check(
                block is LayeredReadingTranslation.Available &&
                    session.stillAllows(block.option.manifestDigest, block.expiresAt)
            ) { "Recent reading translation unavailable" }
            block
        } else {
            null
        }
        return LayeredPublishedPassage(
            locale,
            primary,
            null,
            null,
            selectedBySearch = false,
            filledFromAlternative = false
        )
    }

    private suspend fun readExactGuestDisplay(
        guest: com.hadithly.app.core.offline.GuestLayeredContinue,
        session: LayeredReaderSession,
        row: ReaderHadith
    ): LayeredPublishedPassage {
        val published = guest.translation?.let { pin ->
            session.readingTranslation(
                row,
                pin.locale,
                pin.manifestSHA256,
                networkAvailable = hasDefaultNetwork(),
                exactGuestReceipt = true
            ).also { check(pin.matches(it)) { "Guest resume translation unavailable" } }
        }
        return LayeredPublishedPassage(
            guest.readingLanguage,
            published,
            null,
            null,
            selectedBySearch = false,
            filledFromAlternative = guest.translation?.filledFromAlternative == true
        )
    }

    private suspend fun publishedBlock(
        layered: LayeredReaderSession,
        passage: ReaderHadith,
        current: ReaderState
    ): LayeredPublishedPassage {
        val language = current.language
        val profile = current.readingProfile
        val match = current.searchSelection
        val pinned = guestResumeBlock
        if (pinned != null && match == null && openGuestPosition?.matchesPassage(passage) == true) {
            val available = pinned.primary as? LayeredReadingTranslation.Available
            return if (available != null &&
                !layered.stillAllows(available.option.manifestDigest, available.expiresAt)
            ) {
                pinned.copy(primary = LayeredReadingTranslation.AccessUnavailable)
            } else {
                pinned
            }
        }
        val networkAvailable = reviewedTopic == null && hasDefaultNetwork()
        val hit = match?.takeIf { it.canonicalId == passage.canonicalId }
        val preferred = profile.preferredFor(language)
        val matchedTranslation = hit?.takeUnless { it.locale == "ar" }
        val primaryLocale = matchedTranslation?.locale ?: language
        val topicDigest = reviewedTopic?.takeIf {
            it.scope.locale == primaryLocale && isCurrentTopicEntry(it)
        }?.scope?.requiredTranslationDigest
        val primaryDigest = topicDigest ?: matchedTranslation?.digest ?: preferred?.manifestDigest
        val translationVisible = language != "ar" &&
            (profile.translationVisible ?: app.preferences.preferences.value.translationVisible)
        val readsPrimary = publishedTranslationRequested(
            primaryLocale,
            translationVisible,
            matchedTranslation != null || topicDigest != null
        )
        val primary = if (!readsPrimary) {
            null
        } else {
            resolvePublishedReading(
                locale = primaryLocale,
                preferred = primaryDigest,
                fillsMissing = reviewedTopic == null && hit == null && profile.fillsMissing,
                options = {
                    if (!loadedTranslationChoices) loadLayeredLocales()
                    _state.value.translationOptions
                }
            ) { locale, digest ->
                layered.readingTranslation(passage, locale, digest, networkAvailable)
            }
        }
        val comparisonSource = profile.comparison?.takeIf {
            publishedTranslationRequested(it.locale, translationVisible) &&
                it.manifestDigest != primary?.option?.manifestDigest
        }
        val comparison = comparisonSource?.let {
            layered.readingTranslation(
                passage,
                it.locale,
                it.manifestDigest,
                networkAvailable
            )
        }
        return LayeredPublishedPassage(
            primaryLocale,
            primary?.result,
            comparisonSource?.locale,
            comparison,
            selectedBySearch = matchedTranslation != null,
            filledFromAlternative = primary?.filledFromAlternative == true
        )
    }

    private fun schedulePublishedTranslations(
        layered: LayeredReaderSession,
        hadiths: List<ReaderHadith>
    ) {
        clearOpenedTranslation()
        closeLayeredAi()
        translationJob?.cancel()
        publicationDeadlineJob?.cancel()
        val current = _state.value
        val generation = ++translationGeneration
        val guestKey = openGuestPosition?.canonicalId.takeIf { guestResumeBlock != null }
        val guestPreview = guestKey?.let { key ->
            current.publishedPassages[key]?.let { mapOf(key to it) }
        }.orEmpty()
        val warm = hadiths.mapNotNull { row ->
            warmPublication(layered, row)?.let { row.internalId to it }
        }.toMap()
        val preview = activeWindow()?.let { previewPassages(it) }.orEmpty() + warm + guestPreview
        _state.update { it.copy(translations = preview.loadedTexts(), publishedPassages = preview) }
        schedulePublishedExpiry(generation, preview)
        translationJob = viewModelScope.launch {
            val blocks = linkedMapOf<String, LayeredPublishedPassage>()
            for (passage in hadiths) {
                val cached = preview[passage.internalId]?.takeIf {
                    ReaderNeighborPublications.reusable(it) && layered.permits(it)
                }
                blocks[passage.internalId] = cached ?: publishedBlock(layered, passage, current)
            }
            if (generation != translationGeneration || layeredSession !== layered ||
                !isLiveLayeredSession()
            ) {
                return@launch
            }
            fun authorized(block: LayeredReadingTranslation?): LayeredReadingTranslation? =
                if (block is LayeredReadingTranslation.Available &&
                    !layered.stillAllows(block.option.manifestDigest, block.expiresAt)
                ) {
                    LayeredReadingTranslation.AccessUnavailable
                } else {
                    block
                }
            val ready = blocks.mapValues { (_, block) ->
                block.copy(
                    primary = authorized(block.primary),
                    comparison = authorized(block.comparison)
                )
            }
            _state.update {
                it.copy(
                    publishedPassages = ready,
                    translations = ready.loadedTexts()
                )
            }
            val pending = recentWindowCapture
            if (pending != null && _state.value.verticalLanding == null &&
                pending.row == lastStableAnchor && pending.row in currentPageHadiths()
            ) {
                saveRecentWindow(pending)
            }
            refreshWidgetCapture()
            resolveSettledPassage()
            schedulePublishedExpiry(generation, ready)
            cacheAdjacentVolumes()
        }
    }

    private fun schedulePublishedExpiry(
        generation: Int,
        blocks: Map<String, LayeredPublishedPassage>
    ) {
        publicationDeadlineJob?.cancel()
        val session = layeredSession
        val warmed = session?.let {
            neighborPublications.authorizedBlocks(neighborScope(it)) { block -> it.permits(block) }
        }.orEmpty()
        val deadlines = (blocks.values + turns.previewBlocks() + warmed).flatMap {
            listOf(it.primary, it.comparison)
        }
            .filterIsInstance<LayeredReadingTranslation.Available>().map {
                it.expiresAt
            }.distinct().sorted()
        if (deadlines.isEmpty()) return
        publicationDeadlineJob = viewModelScope.launch {
            for (deadline in deadlines) {
                delay((deadline - System.currentTimeMillis()).toLong().coerceAtLeast(0))
                if (generation != translationGeneration) break
                _state.update { state ->
                    val expired = state.publishedPassages.mapValues { (_, block) ->
                        block.copy(
                            primary = expiredBlock(block.primary, deadline),
                            comparison = expiredBlock(block.comparison, deadline)
                        )
                    }
                    state.copy(
                        preparedCacheRevision = state.preparedCacheRevision + 1,
                        publishedPassages = expired,
                        translations = state.translations.filterKeys {
                            expired[it]?.primary is LayeredReadingTranslation.Available
                        }
                    )
                }
            }
        }
    }

    private fun expiredBlock(
        block: LayeredReadingTranslation?,
        deadline: Double
    ): LayeredReadingTranslation? =
        if (block is LayeredReadingTranslation.Available && block.expiresAt <= deadline) {
            LayeredReadingTranslation.AccessUnavailable
        } else {
            block
        }

    private fun clearUnavailableDigest(state: ReaderState, digest: String): ReaderState {
        fun revoke(block: LayeredReadingTranslation?): LayeredReadingTranslation? =
            if (block is LayeredReadingTranslation.Available &&
                block.option.manifestDigest == digest
            ) {
                LayeredReadingTranslation.AccessUnavailable
            } else {
                block
            }
        val passages = state.publishedPassages.mapValues { (_, block) ->
            block.copy(primary = revoke(block.primary), comparison = revoke(block.comparison))
        }
        return state.copy(
            publishedPassages = passages,
            translations = state.translations.filterKeys {
                passages[it]?.primary is LayeredReadingTranslation.Available
            }
        )
    }

    /** Page opening/paging reads one batch of existing exact-locale defaults. */
    private fun scheduleTranslationsForCurrentPage() {
        val state = _state.value
        val layered = layeredSession
        val page = state.pages.getOrNull(state.pageIndex) ?: return
        if (layered != null && activeWindow() == null) window = ReaderPassageWindow.startingAt(page)
        val hadiths = currentPageHadiths()
        if (hadiths.isEmpty()) return
        if (layered != null) {
            schedulePublishedTranslations(layered, hadiths)
            return
        }
        if (isDevelopmentContent) {
            val language = _state.value.language
            val loaded = hadiths.mapNotNull { hadith ->
                hadith.sourceEditions?.get(
                    language
                )?.firstOrNull()?.translation(hadith.canonicalId)?.let {
                    hadith.internalId to TranslationUiState.Loaded(it)
                }
            }.toMap()
            _state.update { it.copy(translations = it.translations + loaded) }
            scheduleCuratedTranslations(hadiths, language)
            return
        }
        translationGeneration += 1
        val generation = translationGeneration
        val language = _state.value.language
        translationJob?.cancel()
        translationJob = viewModelScope.launch {
            try {
                val rows = translationReads.defaults(hadiths, language)
                if (generation != translationGeneration) return@launch
                val loaded = rows.mapNotNull { row -> row.translation?.let { row.hadithInternalId to TranslationUiState.Loaded(it.readerTranslation()) } }.toMap()
                _state.update { it.copy(translations = it.translations + loaded) }
                watchLoadedPublications()
            } catch (cancelled: CancellationException) { throw cancelled }
            catch (_: Exception) { /* Existing provider/offline content remains readable. */ }
        }
    }

    private fun scheduleCuratedTranslations(hadiths: List<ReaderHadith>, language: String) {
        cancelGenerationRequests()
        cancelTranslationRun()
        val generation = translationGeneration
        val manifest = developmentManifest ?: return
        if (manifest.offlineAccessUntil == null || language == "ar") return
        val unresolved = hadiths.filter {
            it.sourceEditions?.get(language)?.firstOrNull()?.text ==
                null
        }.take(10)
        if (unresolved.isEmpty()) return
        val fallback = unresolved.associate {
            it.internalId to
                CuratedTranslationState("unavailable")
        }
        if (!hasDefaultNetwork()) {
            translationJob = viewModelScope.launch {
                useInstalledTranslations(manifest, language, unresolved, generation)
            }
            return
        }
        _state.update {
            it.copy(
                curatedTranslations = fallback.mapValues {
                    CuratedTranslationState("checking")
                }
            )
        }
        publicationDeadlineJob = viewModelScope.launch {
            delay(6_000)
            if (generation ==
                translationGeneration
            ) {
                _state.update { it.copy(curatedTranslations = fallback) }
            }
        }
        translationJob = viewModelScope.launch {
            val originals = unresolved.associate {
                it.canonicalId to OfflineDumps.sha256Hex(it.arabicText.encodeToByteArray())
            }
            try {
                app.repository.watchCuratedTranslations(
                    manifest.collectionSlug,
                    manifest.contentVersion,
                    unresolved.map {
                        it.canonicalId
                    },
                    language
                ).collect { result ->
                    if (generation != translationGeneration) return@collect
                    val byId = result.associate { it.canonicalId to it.outcome }
                    val now = System.currentTimeMillis()
                    val resolved = unresolved.associate { hadith ->
                        val found = byId[hadith.canonicalId]
                        val shared = found?.translation
                        val state = when {
                            found?.state == "missing" -> found
                            found?.state == "shared" && shared != null &&
                                shared.originalRevision == originals[hadith.canonicalId] &&
                                shared.locale == language && shared.validUntil > now -> found
                            else -> CuratedTranslationState("unavailable")
                        }
                        hadith.internalId to state
                    }
                    _state.update { it.copy(curatedTranslations = resolved) }
                    scheduleCuratedTranslationExpiry(generation)
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                // Keep the installed publisher reading usable.
            }
            if (generation == translationGeneration) {
                publicationDeadlineJob?.cancel()
                if (hasDefaultNetwork()) {
                    _state.update { it.copy(curatedTranslations = fallback) }
                } else {
                    useInstalledTranslations(manifest, language, unresolved, generation)
                }
            }
        }
    }

    private suspend fun useInstalledTranslations(
        manifest: OfflineManifest,
        language: String,
        hadiths: List<ReaderHadith>,
        generation: Int
    ) {
        val installed = offlineStore.installedSharedTranslations(manifest, language, hadiths)
        if (generation != translationGeneration) return
        _state.update { state ->
            state.copy(
                curatedTranslations = hadiths.associate {
                    it.internalId to
                        (installed[it.internalId] ?: CuratedTranslationState("offline"))
                }
            )
        }
        scheduleCuratedTranslationExpiry(generation, expiredState = "offline")
    }

    private fun scheduleCuratedTranslationExpiry(
        generation: Int,
        expiredState: String = "unavailable"
    ) {
        publicationDeadlineJob?.cancel()
        publicationDeadlineJob = viewModelScope.launch {
            while (generation == translationGeneration) {
                val translations = _state.value.curatedTranslations
                val deadline =
                    translations.values.mapNotNull { it.translation?.validUntil }.minOrNull()
                        ?: break
                delay((deadline - System.currentTimeMillis()).toLong().coerceAtLeast(1))
                val now = System.currentTimeMillis()
                _state.update { current ->
                    current.copy(
                        curatedTranslations = current.curatedTranslations.mapValues { (_, value) ->
                            if (value.translation?.validUntil?.let { it <= now } == true) {
                                CuratedTranslationState(expiredState)
                            } else {
                                value
                            }
                        }
                    )
                }
            }
        }
    }

    private suspend fun generateCuratedTranslation(hadith: ReaderHadith, language: String) {
        val id = hadith.internalId
        val manifest = developmentManifest ?: return
        if (manifest.offlineAccessUntil == null ||
            _state.value.curatedTranslations[id]?.generationAvailable != true
        ) {
            return
        }
        val account = Clerk.user?.id
        if (!translationRequests.isSignedIn() || account == null) {
            _state.update {
                it.copy(
                    translations =
                    it.translations +
                        (id to TranslationUiState.Failed(TranslationFailure.RequiresSignIn))
                )
            }
            return
        }
        val target =
            CuratedGenerationTarget(
                manifest.collectionSlug,
                manifest.contentVersion,
                hadith.canonicalId,
                language
            )
        val digest = OfflineDumps.sha256Hex(hadith.arabicText.encodeToByteArray())
        val requestContext = currentCoroutineContext()

        fun isCurrent() = requestContext.isActive && translationRequests.isSignedIn() &&
            Clerk.user?.id == account && _state.value.language == language &&
            developmentManifest?.contentVersion == target.contentVersion &&
            currentPageHadiths().any { it.internalId == id }

        _state.update {
            it.copy(
                translations = it.translations - id,
                curatedGeneration = it.curatedGeneration - id,
                startingCuratedGeneration = it.startingCuratedGeneration + id
            )
        }
        try {
            val jobId = app.repository.startCuratedGeneration(target) ?: return
            if (!isCurrent()) return
            curatedJobIds[id] = jobId
            app.repository.watchCuratedGeneration(jobId).firstOrNull { event ->
                if (!isCurrent()) return@firstOrNull true
                val verified = event?.takeIf {
                    it.target == target && it.originalRevision == digest
                }
                _state.update {
                    it.copy(
                        startingCuratedGeneration = it.startingCuratedGeneration - id,
                        curatedGeneration = if (verified !=
                            null
                        ) {
                            it.curatedGeneration + (id to verified)
                        } else {
                            it.curatedGeneration -
                                id
                        }
                    )
                }
                verified == null || verified.phase in setOf("failed", "cancelled", "superseded")
            }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (error: Exception) {
            if (!isCurrent()) return
            _state.update {
                it.copy(
                    curatedGeneration = it.curatedGeneration - id,
                    translations =
                    it.translations +
                        (
                            id to
                                TranslationUiState.Failed(
                                    TranslationFailure.of(errorMessage(error))
                                )
                            )
                )
            }
            refreshTranslationAllowance(id, language, account)
        } finally {
            if (generationJobs[id] === requestContext[Job]) {
                curatedJobIds.remove(id)
                _state.update {
                    it.copy(
                        startingCuratedGeneration =
                        it.startingCuratedGeneration - id
                    )
                }
            }
        }
    }

    fun cancelCuratedGeneration(hadith: ReaderHadith) {
        val jobId = curatedJobIds[hadith.internalId] ?: return
        viewModelScope.launch {
            try {
                app.repository.cancelCuratedGeneration(jobId)
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                // The active subscription still reports the provider or job outcome.
            }
        }
    }

    private suspend fun generateTranslation(hadith: ReaderHadith, language: String) {
        if (isDevelopmentContent) return
        app.analytics.record(
            com.hadithly.app.core.analytics.AnalyticsMetric.translationResultStarted
        )
        val id = hadith.internalId
        val requestedAccountId = Clerk.user?.id
        val requestContext = currentCoroutineContext()
        fun isCurrent(): Boolean {
            val sameLocale = _state.value.language == language
            return sameLocale && requestContext.isActive && Clerk.user?.id == requestedAccountId
        }
        if (!translationRequests.isSignedIn()) {
            app.analytics.record(com.hadithly.app.core.analytics.AnalyticsMetric.translationResultSignInRequired)
            _state.update { it.copy(translations = it.translations + (id to TranslationUiState.Failed(TranslationFailure.RequiresSignIn))) }
            return
        }
        _state.update { it.copy(translations = it.translations + (id to TranslationUiState.Loading)) }
        try {
            val cached = translationRequests.stored(hadith, language)
            if (cached != null) {
                if (isCurrent()) {
                    _state.update { it.copy(translations = it.translations + (id to TranslationUiState.Loaded(cached))) }
                    app.analytics.record(com.hadithly.app.core.analytics.AnalyticsMetric.translationResultCache)
                    watchLoadedPublications()
                    refreshTranslationAllowance(id, language, requestedAccountId)
                }
                return
            }
            refreshTranslationAllowance(id, language, requestedAccountId)
            if (!isCurrent()) return
            val result = translationRequests.generate(id, language)
            if (!isCurrent()) return
            _state.update { it.copy(translations = it.translations + (id to TranslationUiState.Loaded(result))) }
            app.analytics.record(if (result.cached) com.hadithly.app.core.analytics.AnalyticsMetric.translationResultCache else com.hadithly.app.core.analytics.AnalyticsMetric.translationResultGenerated)
            watchLoadedPublications()
        } catch (cancelled: CancellationException) { throw cancelled }
        catch (error: Exception) {
            if (!isCurrent()) return
            _state.update { it.copy(translations = it.translations + (id to TranslationUiState.Failed(TranslationFailure.of(errorMessage(error))))) }
            app.analytics.record(when (TranslationFailure.of(errorMessage(error))) {
                TranslationFailure.QuotaExceeded -> com.hadithly.app.core.analytics.AnalyticsMetric.translationResultQuota
                TranslationFailure.RequiresSignIn -> com.hadithly.app.core.analytics.AnalyticsMetric.translationResultSignInRequired
                else -> com.hadithly.app.core.analytics.AnalyticsMetric.translationResultFailed
            })
        }
        refreshTranslationAllowance(id, language, requestedAccountId)
    }

    private suspend fun refreshTranslationAllowance(id: String, language: String, accountId: String?) {
        val allowance = runCatching { translationRequests.allowance(accountId) }.getOrNull()
            ?: return
        if (_state.value.language != language || Clerk.user?.id != accountId || !translationRequests.isSignedIn()) return
        _state.update { it.copy(translationAllowances = it.translationAllowances + (id to allowance)) }
    }

    private fun watchLoadedPublications() {
        publicationJob?.cancel()
        publicationDeadlineJob?.cancel()
        val entries = _state.value.translations.entries.filter { it.value is TranslationUiState.Loaded }.sortedBy { it.key }
        val observed = entries.takeLast(40)
        val retained = observed.map { it.key }.toSet()
        _state.update { current -> current.copy(translations = current.translations.filter { it.value !is TranslationUiState.Loaded || it.key in retained }) }
        if (observed.isEmpty()) return
        val ids = observed.mapNotNull { (it.value as? TranslationUiState.Loaded)?.translation?.translationId }
        publicationJob = viewModelScope.launch {
            try {
                translationReads.publications(ids).collect { statuses ->
                    _state.update { it.copy(translations = keepAvailableTranslations(it.translations, statuses)) }
                    publicationDeadlineJob?.cancel()
                    if (statuses.any { it.validUntil != null }) {
                        publicationDeadlineJob = viewModelScope.launch {
                            while (true) {
                                val deadline = statuses.mapNotNull { it.validUntil }.filter { it > System.currentTimeMillis() }.minOrNull() ?: break
                                delay((deadline - System.currentTimeMillis()).toLong().coerceAtLeast(1))
                                _state.update { it.copy(translations = keepAvailableTranslations(it.translations, statuses)) }
                            }
                        }
                    }
                }
                _state.update { it.copy(translations = it.translations.filterKeys { key -> key !in retained }) }
            } catch (cancelled: CancellationException) { throw cancelled }
            catch (_: Exception) { _state.update { it.copy(translations = it.translations.filterKeys { key -> key !in retained }) } }
        }
    }

    fun retryTranslation(hadith: ReaderHadith) {
        if (isLayeredReading) return
        if (generationJobs[hadith.internalId]?.isActive == true) return
        val language = _state.value.language
        val job = viewModelScope.launch(start = CoroutineStart.LAZY) {
            try {
                if (hadith.sourceEditions == null) {
                    generateTranslation(hadith, language)
                } else {
                    generateCuratedTranslation(hadith, language)
                }
            } finally {
                val currentJob = currentCoroutineContext()[Job]
                if (generationJobs[hadith.internalId] === currentJob) {
                    generationJobs.remove(hadith.internalId)
                }
            }
        }
        generationJobs[hadith.internalId] = job
        job.start()
    }

    fun resetTranslationRequestsForAccount() {
        clearOpenedTranslation()
        _state.update { it.copy(translationAllowances = emptyMap(), translations = it.translations.filterValues { state -> state is TranslationUiState.Loaded }) }
        cancelGenerationRequests()
    }

    private fun cancelGenerationRequests() {
        val active = generationJobs.values.toList()
        generationJobs.clear()
        curatedJobIds.clear()
        _state.update {
            it.copy(curatedGeneration = emptyMap(), startingCuratedGeneration = emptySet())
        }
        active.forEach { it.cancel() }
    }

    /** Purchase retry resumes only explicitly requested, quota-rejected hadiths. */
    fun retryTranslationsAfterPurchase() {
        val requested = currentPageHadiths().filter { hadith ->
            val translation = _state.value.translations[hadith.internalId]
            translation is TranslationUiState.Failed && translation.failure == TranslationFailure.QuotaExceeded
        }
        requested.forEach(::retryTranslation)
    }

    val canContribute: Boolean get() = app.isSignedIn()

    suspend fun reportTranslation(translation: ReaderTranslation, reason: String) {
        app.repository.reportTranslation(translation.translationId, reason)
    }

    fun correctionTarget(
        hadith: ReaderHadith,
        translation: CuratedTranslationState.Shared
    ): CuratedCorrectionTarget? {
        val manifest = developmentManifest ?: return null
        if (manifest.collectionSlug != hadith.collectionSlug) return null
        return CuratedCorrectionTarget(
            CuratedGenerationTarget(
                manifest.collectionSlug,
                manifest.contentVersion,
                hadith.canonicalId,
                translation.locale
            ),
            translation.originalRevision,
            translation.revisionId
        )
    }

    fun sharedTranslationReport(
        hadith: ReaderHadith,
        translation: CuratedTranslationState.Shared
    ): (suspend (String) -> Unit)? {
        val target = correctionTarget(hadith, translation) ?: return null
        val account = Clerk.user?.id
        return { reason ->
            check(account != null && app.isSignedIn() && Clerk.user?.id == account) {
                "V2_TRANSLATION_REPORT_SIGN_IN"
            }
            app.repository.reportSharedTranslation(target, account, reason)
        }
    }

    // Saved data

    private fun refFor(hadith: ReaderHadith) = hadith.savedReference()

    fun isBookmarked(hadith: ReaderHadith) = library.isBookmarked(hadith._id)

    fun isFavorite(hadith: ReaderHadith) = library.isFavorite(hadith._id)

    private fun maySave(hadith: ReaderHadith): Boolean =
        hadith.provider != "layered" || isLiveLayeredSession() && hadith.layeredLegacyAnchor != null

    fun toggleBookmark(hadith: ReaderHadith) {
        if (maySave(hadith)) library.toggleBookmark(refFor(hadith))
    }

    fun toggleFavorite(hadith: ReaderHadith) {
        if (maySave(hadith)) library.toggleFavorite(refFor(hadith))
    }

    fun noteContent(hadith: ReaderHadith): String? = library.noteContentFor(hadith._id)

    val libraryActionScope: String get() = library.actionScope
    fun isLibraryActionCurrent(scope: String?) = library.isActionCurrent(scope)
    fun saveNote(hadith: ReaderHadith, content: String) = if (maySave(
            hadith
        )
    ) {
        library.saveNote(
            refFor(hadith),
            content
        )
    } else {
        kotlinx.coroutines.CompletableDeferred(false)
    }

    /** Persists the position of the first hadith on the current page. */
    fun saveCurrentProgress(flushGuest: Boolean = false) {
        if (flushGuest) flushMeasuredGuestCapture()
        val s = _state.value
        if (s.phase != Phase.Reading) return
        if (s.pageIndex !in s.pages.indices) return
        val page = s.pages[s.pageIndex]
        val first = page.items.firstOrNull() ?: return
        val destination = s.verticalLanding?.landing as? ReaderVerticalLanding.Semantic
        val group = activeWindow()
        if (destination != null && group != null && group.rows.size > 1) {
            val row =
                group.rows.singleOrNull { it.providerHadithId == destination.providerHadithId }
                    ?: return
            saveProgress(row, group.pageFor(row) ?: return, 0.0, destination.normalizedOffset)
            return
        }
        val effectivePosition = recentPosition(s.pageIndex)?.position ?: restoredPosition
        val restoredHadith = effectivePosition?.let { position ->
            page.items.firstOrNull {
                it.layeredLegacyAnchor == position.anchor || (
                    it.provider == position.anchor.provider &&
                        it.collectionSlug == position.anchor.collectionSlug &&
                        it.providerHadithId == position.anchor.providerHadithId
                    )
            }
        }
        val landingHadith = landingHadithNumber?.let { number ->
            page.items.firstOrNull { it.providerHadithId == number }
        }
        val stableHadith = lastStableAnchor?.let { stable ->
            currentPageHadiths().firstOrNull { it.internalId == stable.internalId }
        }
        val anchor = stableHadith ?: restoredHadith ?: landingHadith ?: first
        saveProgress(
            anchor = anchor,
            page = activeWindow()?.pageFor(anchor) ?: page,
            rawPageOffset = when {
                stableHadith != null -> lastStableRawPageOffset
                restoredHadith != null -> effectivePosition?.rawPageOffset ?: 0.0
                else -> 0.0
            },
            normalizedOffset = when {
                stableHadith != null -> lastStableNormalizedOffset
                restoredHadith != null -> effectivePosition?.normalizedOffset ?: 0.0
                else -> 0.0
            },
        )
    }

    /** Records a settled visible hadith and ignores imperceptible scroll changes. */
    fun captureStableScroll(
        hadiths: List<ReaderHadith>,
        leadingIndex: Int,
        rawPageOffset: Double,
        normalizedOffset: Double,
        persist: Boolean = true,
        atHeader: Boolean = false,
        viewport: ReaderViewportSnapshot? = null,
    ) {
        if (_state.value.verticalLanding != null) return
        val page = _state.value.pages.getOrNull(_state.value.pageIndex) ?: return
        val anchor = hadiths.getOrNull(leadingIndex) ?: return
        if (hadiths != currentPageHadiths()) return
        val canonical = activeWindow()?.pageFor(anchor) ?: page
        val clamped = normalizedOffset.coerceIn(0.0, 1.0)
        if (layeredSession != null) {
            if (settledPassage != anchor) clearOpenedTranslation()
            if (persist) {
                settledPassage = anchor
                resolveSettledPassage()
            }
        }
        lastStableAnchor = anchor
        lastStableRawPageOffset = rawPageOffset.coerceAtLeast(0.0)
        lastStableNormalizedOffset = clamped
        rememberPosition(
            anchor,
            canonical,
            clamped,
            atHeader,
            viewport.takeIf {
                canonical == page
            }
        )
        if (anchor.provider == "layered" && anchor.layeredLegacyAnchor == null) {
            rememberGuestViewport(anchor, clamped, viewport)
            if (persist) flushMeasuredGuestCapture()
            return
        }
        if (!persist) return
        if (lastCapturedAnchor == anchor.internalId &&
            lastCapturedNormalizedOffset?.let { kotlin.math.abs(it - clamped) < 0.02 } == true
        ) return
        lastCapturedAnchor = anchor.internalId
        lastCapturedNormalizedOffset = clamped
        saveProgress(anchor, canonical, rawPageOffset.coerceAtLeast(0.0), clamped)
    }

    private fun rememberGuestViewport(
        row: ReaderHadith,
        offset: Double,
        viewport: ReaderViewportSnapshot?
    ) {
        if (viewport == null || !isLiveLayeredSession() ||
            readingProfileSubject != null || !Clerk.isInitialized.value || Clerk.session != null
        ) {
            return
        }
        val session = layeredSession ?: return
        val state = _state.value
        val block = state.publishedPassages[row.internalId] ?: return
        val prefs = app.preferences.preferences.value
        val showArabic = publishedArabicVisible(
            true,
            state.language,
            state.readingProfile.arabicVisible ?: prefs.arabicVisible
        )
        val translated =
            state.language != "ar" &&
                (state.readingProfile.translationVisible ?: prefs.translationVisible)
        val loaded = block.primary as? LayeredReadingTranslation.Available
        val visibleIndex = viewport.layout.hadiths.indexOf(row)
        if (visibleIndex < 0 ||
            (
                translated && loaded != null &&
                    viewport.layout.translations.getOrNull(visibleIndex) !=
                    TranslationUiState.Loaded(loaded.text)
                )
        ) {
            return
        }
        if (block.locale != state.language || block.selectedBySearch ||
            block.privateResult != null ||
            state.searchSelection != null || state.readingProfile.comparison != null ||
            (
                translated && block.primary !is LayeredReadingTranslation.Available &&
                    block.primary !is LayeredReadingTranslation.MissingText
                ) ||
            (translated && openedTranslationState.value?.stage is LayeredAiStage.Complete)
        ) {
            return
        }
        val epoch = app.guestContinue.confirmedEpoch() ?: return
        if (openGuestEpoch != null && openGuestEpoch != epoch) return
        val visible =
            GuestVisiblePosition(
                session,
                row,
                block,
                state.language,
                showArabic,
                translated,
                offset
            )
        val previous = measuredGuestCapture
        if (previous?.order?.epoch == epoch && previous.visible == visible) return
        val order = app.guestContinue.beginCapture(epoch) ?: return
        measuredGuestCapture = MeasuredGuestCapture(visible, order)
    }

    internal fun flushMeasuredGuestCapture() {
        val pending = measuredGuestCapture ?: return
        val (session, row, block, language, showsArabic, translated, offset) = pending.visible
        val state = _state.value
        val prefs = app.preferences.preferences.value
        if (pending.submitted || state.phase != Phase.Reading || state.verticalLanding != null ||
            layeredSession !== session || !isLiveLayeredSession() || lastStableAnchor != row ||
            row !in currentPageHadiths() || state.publishedPassages[row.internalId] != block ||
            state.searchSelection != null || state.readingProfile.comparison != null ||
            language != state.language || language != prefs.translationLocale ||
            showsArabic !=
            publishedArabicVisible(
                true,
                language,
                state.readingProfile.arabicVisible ?: prefs.arabicVisible
            ) ||
            translated !=
            (
                language != "ar" &&
                    (state.readingProfile.translationVisible ?: prefs.translationVisible)
                ) ||
            (translated && openedTranslationState.value?.stage is LayeredAiStage.Complete) ||
            app.guestContinue.confirmedEpoch() != pending.order.epoch
        ) {
            return
        }
        pending.submitted = true
        app.guestContinue.saveAfterValidation(pending.order) {
            session.guestContinuePosition(
                row,
                language,
                showsArabic,
                block.primary.takeIf { translated },
                offset,
                pending.order.measuredAt,
                state.readingProfile.preferredFor(language)?.manifestDigest,
                block.filledFromAlternative
            )?.also { guestPosition ->
                viewModelScope.launch {
                    currentReadingWidgetScope(app)?.let { scope ->
                        if (app.guestContinue.confirmedEpoch() == pending.order.epoch &&
                            lastStableAnchor == row
                        ) {
                            widgetCapture =
                                WidgetCapture(
                                    row,
                                    guestPosition.continueWidgetKey(),
                                    guestPosition.collectionId,
                                    scope
                                )
                            refreshWidgetCapture()
                        }
                    }
                }
            }
        }
    }

    /**
     * Re-issues restoration against the current layout signature (R4). After
     * a font, size, visibility, or locale change the raw offset is stale; the
     * last stable semantic anchor recovers the exact position.
     */
    fun reanchorAfterLayoutChange() {
        val s = _state.value
        if (s.phase != Phase.Reading) return
        val anchor = lastStableAnchor ?: return
        val page = activeWindow()?.pageFor(anchor) ?: s.pages.getOrNull(s.pageIndex) ?: return
        if (page.items.none { it._id == anchor._id }) return
        restoredPosition = anchor.legacyPositionAnchor()?.let { routeAnchor ->
            ReadingPosition(
                anchor = routeAnchor,
                contentVersion = page.contentVersion,
                volumeId = anchor.volumeId ?: s.selectedVolumeId ?: "unknown",
                chapterId = anchor.chapterId,
                pageKey = page.pageKey,
                displayPageIndex = page.page.coerceAtLeast(1.0),
                rawPageOffset = lastStableRawPageOffset,
                normalizedOffset = lastStableNormalizedOffset,
                layoutSignature = readingLayout(page).signature,
                updatedAt = System.currentTimeMillis().toDouble()
            )
        }
        s.selectedVolumeId?.let { volumeId ->
            requestVerticalLanding(
                ReaderVerticalLanding.Semantic(anchor.providerHadithId, lastStableNormalizedOffset),
                volumeId,
                s.pageIndex,
            )
        }
    }

    private fun readingLayout(page: ReaderPageResult): ReadingLayout {
        val preferences = app.preferences.preferences.value
        val state = _state.value
        val profile = state.readingProfile.takeIf { layeredSession != null }
        return ReadingLayout(
            locale = if (profile != null) state.language else preferences.translationLocale,
            arabicVisible = publishedArabicVisible(
                profile != null,
                state.language,
                profile?.arabicVisible ?: preferences.arabicVisible
            ),
            translationVisible = profile?.translationVisible ?: preferences.translationVisible,
            arabicFontId = preferences.arabicFont.wire,
            arabicFontSize = preferences.arabicFontSize.toDouble(),
            widthClass = readingWidthClass,
            paginationVersion = page.paginationVersion,
            translationFontSize = preferences.translationFontSize.toDouble(),
            translationFontId = preferences.translationFont.wire,
            arabicSpacing = preferences.typography.arabicSpacing,
            translationBold = preferences.typography.translationBold,
            translationSpacing = preferences.typography.translationSpacing,
            translationMargin = preferences.typography.translationMargin,
            translationTracking = preferences.typography.translationTracking,
            translationWordSpacing = preferences.typography.translationWordSpacing,
            translationJustified = preferences.typography.translationJustified,
            arabicJustified = preferences.typography.arabicJustified,
            arabicWordSpacing = preferences.typography.arabicWordSpacing,
            arabicMargin = preferences.typography.arabicMargin,
        )
    }

    private fun saveProgress(
        anchor: ReaderHadith,
        page: ReaderPageResult,
        rawPageOffset: Double,
        normalizedOffset: Double,
    ) {
        if (!maySave(anchor)) return
        val routeAnchor = anchor.legacyPositionAnchor() ?: return
        val s = _state.value
        val layout = readingLayout(page)
        val storedUpdatedAt = library.progressFor(collectionSlug)?.position?.updatedAt ?: 0.0
        val updatedAt = maxOf(
            System.currentTimeMillis().toDouble(),
            storedUpdatedAt + 1.0,
            lastPositionUpdatedAt + 1.0,
        )
        lastPositionUpdatedAt = updatedAt
        val position = ReadingPosition(
            anchor = routeAnchor,
            contentVersion = page.contentVersion,
            volumeId = anchor.volumeId ?: s.selectedVolumeId ?: "unknown",
            chapterId = anchor.chapterId,
            pageKey = page.pageKey,
            displayPageIndex = page.page.coerceAtLeast(1.0),
            rawPageOffset = rawPageOffset,
            normalizedOffset = normalizedOffset,
            layoutSignature = layout.signature,
            updatedAt = updatedAt
        )
        library.saveProgress(position, refFor(anchor))
        currentReadingWidgetScope(app)?.let { scope ->
            widgetCapture =
                WidgetCapture(
                    anchor,
                    position.continueWidgetKey(),
                    position.anchor.collectionSlug,
                    scope
                )
            refreshWidgetCapture()
        }
        rememberRecentWindow(anchor, position)
    }

    private fun refreshWidgetCapture() {
        val capture = widgetCapture ?: return
        val session = layeredSession ?: return
        val state = _state.value
        val row = capture.row
        if (!isLiveLayeredSession() || state.phase != Phase.Reading ||
            state.verticalLanding != null ||
            row !in currentPageHadiths() || lastStableAnchor?.let { it != row } == true ||
            currentReadingWidgetScope(app) != capture.scope || state.searchSelection != null ||
            state.readingProfile.comparison != null
        ) {
            return
        }
        val block = state.publishedPassages[row.internalId]
        if (block?.selectedBySearch == true || block?.privateResult != null) return
        val exactBlock = block?.takeIf { it.locale == state.language }
        val publisher = exactBlock?.primary as? LayeredReadingTranslation.Available
        val opened = openedTranslationState.value?.takeIf {
            it.passageId == row.internalId &&
                it.locale == state.language &&
                !it.explanation
        }
            ?.stage as? LayeredAiStage.Complete
        val shared = opened?.shared?.takeIf {
            it.kind == "gemini_ai" &&
                it.originalRevision == OfflineDumps.sha256Hex(row.arabicText.encodeToByteArray()) &&
                it.locale == state.language && it.content == opened?.text
        }
        val excerpt =
            makeContinueExcerpt(
                capture.scope, capture.key, row, session, app.preferences.preferences.value,
                state.readingProfile,
                state.language,
                publisher,
                shared?.content,
                shared?.validUntil,
                capture.resumeCollection
            )
                ?: return
        app.appScope.launch { app.publishContinueExcerpt(excerpt) }
    }

    private fun rememberRecentWindow(row: ReaderHadith, position: ReadingPosition) {
        recentWindowCapture = null
        val session = layeredSession ?: return
        if (row.layeredLegacyAnchor == null || !offlineStore.permitsLocalLayeredDiscovery ||
            readingProfileSubject != null || session.isRecent
        ) {
            return
        }
        val epoch = app.guestContinue.confirmedEpoch() ?: return
        val state = _state.value
        val pending = RecentWindowCapture(
            session,
            row,
            position,
            epoch,
            state.language,
            state.readingProfile
        )
        recentWindowCapture = pending
        saveRecentWindow(pending)
    }

    private fun saveRecentWindow(pending: RecentWindowCapture) {
        val (session, row, position, epoch) = pending
        if (session !== layeredSession || !isLiveLayeredSession() ||
            app.guestContinue.confirmedEpoch() != epoch
        ) {
            return
        }
        val state = _state.value
        val profile = state.readingProfile
        val prefs = app.preferences.preferences.value
        if (state.language != pending.language || profile != pending.profile ||
            state.language != prefs.translationLocale || profile.comparison != null ||
            profile.fillsMissing || state.searchSelection != null
        ) {
            return
        }
        val translated = state.language != "ar" &&
            (profile.translationVisible ?: prefs.translationVisible)
        val digest = if (translated) {
            val block = state.publishedPassages[row.internalId] ?: return
            if (block.locale != state.language || block.privateResult != null ||
                block.selectedBySearch || block.filledFromAlternative ||
                openedTranslationState.value?.stage is LayeredAiStage.Complete
            ) {
                return
            }
            val loaded = block.primary as? LayeredReadingTranslation.Available ?: return
            val preferred = profile.preferredFor(state.language)?.manifestDigest
            if (preferred != null && preferred != loaded.option.manifestDigest) return
            loaded.option.manifestDigest
        } else {
            null
        }
        recentWindowCapture = null
        app.appScope.launch {
            session.saveRecent(position, row, digest) {
                app.guestContinue.confirmedEpoch() == epoch
            }
        }
    }

    private fun errorMessage(error: Exception): String = error.message ?: error.toString()

    override fun onCleared() {
        if (isDevelopmentContent) entryPages.clear()
        saveCurrentProgress(flushGuest = true)
        super.onCleared()
    }
}

internal fun Map<String, LayeredPublishedPassage>.loadedTexts() = mapNotNull { (id, block) ->
    (block.primary as? LayeredReadingTranslation.Available)?.let {
        id to TranslationUiState.Loaded(it.text)
    }
}.toMap()

private fun ReaderHadith.legacyPositionAnchor(): ReadingPositionAnchor? =
    layeredLegacyAnchor ?: if (provider == "layered") {
        null
    } else {
        ReadingPositionAnchor(provider, collectionSlug, providerHadithId)
    }

internal fun ReaderHadith.savedReference(volumeId: String? = this.volumeId): HadithRef {
    val collection = layeredLegacyAnchor?.collectionSlug ?: collectionSlug
    return HadithRef(
        hadithId = _id,
        collectionSlug = collection,
        collectionName = collectionName,
        volumeId = volumeId.takeIf { collection == collectionSlug },
        hadithNumber = layeredLegacyAnchor?.providerHadithId ?: providerHadithId,
        arabicText = arabicText,
        englishText = englishText,
        referenceDisplay = referenceDisplay,
        provider = if (provider == "layered") {
            layeredLegacyAnchor?.provider
        } else {
            provider.takeIf { canonicalId == "$provider:$collectionSlug:$providerHadithId" }
        }
    )
}

internal fun keepAvailableTranslations(translations: Map<String, TranslationUiState>, statuses: List<PublicationAvailability>, now: Long = System.currentTimeMillis()): Map<String, TranslationUiState> =
    translations.filterValues { state ->
        val translation = (state as? TranslationUiState.Loaded)?.translation
        val status = statuses.firstOrNull { it.translationId == translation?.translationId }
        status == null || status.available && (status.validUntil?.let { it > now } ?: true)
    }
