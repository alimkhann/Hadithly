package com.hadithly.app.features.today

import android.content.ClipData
import android.content.Intent
import android.text.format.DateFormat
import androidx.compose.animation.Crossfade
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Bookmark
import androidx.compose.material.icons.filled.BookmarkBorder
import androidx.compose.material.icons.filled.MenuBook
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.structuralEqualityPolicy
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.ClipEntry
import androidx.compose.ui.platform.LocalClipboard
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.compose.currentStateAsState
import com.clerk.api.Clerk
import com.hadithly.app.R
import com.hadithly.app.core.data.CollectionProgressSummary
import com.hadithly.app.core.data.Collections
import com.hadithly.app.core.data.DailyHadith
import com.hadithly.app.core.data.HadithRef
import com.hadithly.app.core.data.ReaderEntryPassage
import com.hadithly.app.core.data.ReaderPrefetch
import com.hadithly.app.core.data.ReaderTargetSource
import com.hadithly.app.core.data.UserLibraryModel
import com.hadithly.app.core.links.CanonicalHadithUrl
import com.hadithly.app.core.preferences.LocaleFallback
import com.hadithly.app.core.preferences.ReaderPreferences
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.session.currentLibrarySession
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.ContentSkeleton
import com.hadithly.app.core.theme.HadithlyColors
import com.hadithly.app.core.theme.HadithlyWordmark
import com.hadithly.app.core.theme.InterfaceMotion
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.QuietEmptyState
import com.hadithly.app.core.theme.ReaderPalettes
import com.hadithly.app.core.theme.SkeletonKind
import com.hadithly.app.core.theme.Spacing
import com.hadithly.app.core.theme.homeCardSurface
import com.hadithly.app.core.theme.rememberMotionAllowed
import com.hadithly.app.core.theme.rememberReaderSheetSurface
import com.hadithly.app.core.theme.rememberStrongGlassContrast
import com.hadithly.app.features.activity.HomeReadingCalendar
import com.hadithly.app.features.activity.HomeReadingGoals
import com.hadithly.app.features.library.collectionDisplayReference
import com.hadithly.app.features.main.mainTabContentPadding
import com.hadithly.app.features.main.rememberApp
import com.hadithly.app.features.onboarding.automationFirstReading
import com.hadithly.app.features.reader.ReaderGrade
import com.hadithly.app.features.reader.ReaderOpenTarget
import com.hadithly.app.features.reader.ReaderShare
import com.hadithly.app.features.reader.gradeDotColor
import com.hadithly.app.features.reader.rememberReaderCardOrigin
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import kotlin.math.roundToInt
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.firstOrNull
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
/** Legacy character heuristic, retained for compatibility. DailyCard uses its rendered text layout. */
object TodayContentPolicy {
    const val COLLAPSED_CHARACTER_LIMIT = 680
    fun needsCollapsedPreview(arabic: String, translation: String?): Boolean =
        arabic.length + (translation?.length ?: 0) > COLLAPSED_CHARACTER_LIMIT
}

private const val DAILY_PREVIEW_LINE_LIMIT = 7

private data class DailyLoadKey(
    val refresh: Int,
    val scope: DailyContentScope,
    val arabic: Boolean,
    val translation: Boolean,
    val preview: String?,
    val wadiFixture: Boolean
)

@Composable
private fun TodayHeaderDate(uiLocale: String, color: Color, clock: State<DailyClock>) {
    val now = clock.value
    val locale = remember(uiLocale) { Locale.forLanguageTag(uiLocale) }
    val date = remember(now, locale) {
        SimpleDateFormat(DateFormat.getBestDateTimePattern(locale, "EEEEMMMMd"), locale)
            .apply { timeZone = TimeZone.getTimeZone(now.zone) }
            .format(Date.from(now.instant))
    }
    Text(
        date,
        style = ChromeType.label,
        color = color,
        modifier = Modifier.testTag("today.date")
    )
}

@Composable
internal fun todayGreeting(name: String?): String {
    val display = name?.trim()?.takeIf { it.isNotEmpty() }
    return if (display ==
        null
    ) {
        nativeText("As-salamu alaykum")
    } else {
        nativeText("As-salamu alaykum, %@", display)
    }
}

private class HomeGoalScrollAnchor {
    var viewport: LayoutCoordinates? = null
    var goal: LayoutCoordinates? = null

    fun target(current: Int, max: Int, inset: Int): Int? {
        val from = viewport?.takeIf { it.isAttached } ?: return null
        val to = goal?.takeIf { it.isAttached } ?: return null
        return (current + from.localPositionOf(to, Offset.Zero).y.roundToInt() - inset)
            .coerceIn(0, max)
    }
}

@Composable
fun TodayScreen(
    onOpenTarget: (ReaderOpenTarget) -> Unit,
    previewState: String? = null,
    onOpenShelf: (ReaderOpenTarget) -> Unit = onOpenTarget,
    onOpenSettings: (() -> Unit)? = null,
    readingWidgetRequest: com.hadithly.app.core.widgets.ReadingWidgetRequest? = null,
    onReadingWidgetConsumed: () -> Unit = {},
    onOpenPlus: ((com.hadithly.app.core.data.LibrarySyncSession?) -> Unit)? = null,
    plusLaunchPending: Boolean = false,
    plusVisible: Boolean = true,
    onProfileOrigin: ((com.hadithly.app.features.reader.ReaderEntryOrigin?) -> Unit)? = null,
    onProfileReturnOrigin: ((com.hadithly.app.features.reader.ReaderEntryOrigin?) -> Unit)? = null,
    foregroundVisible: Boolean = true
) {
    val app = rememberApp()
    val homeColors = LocalHadithlyColors.current
    val preferences by app.preferences.preferences.collectAsStateWithLifecycle()
    val progress by app.library.progress.collectAsStateWithLifecycle()
    val positionsState by app.library.progressLoadState.collectAsStateWithLifecycle()
    val guestProgress by app.guestContinue.recentEntries.collectAsStateWithLifecycle()
    val guestHistoryReady by app.guestContinue.recentReady.collectAsStateWithLifecycle()
    val authReady by Clerk.isInitialized.collectAsStateWithLifecycle()
    val session by Clerk.sessionFlow.collectAsStateWithLifecycle()
    val catalogRevision by app.offline.revision.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val dailyColors = homeColors
    val wadiFixture = com.hadithly.app.core.theme.LocalWadiFixtures.current
    val fixture = wadiFixture || com.hadithly.app.BuildConfig.DEBUG && previewState != null
    val confirmedGuest = authReady && session == null && Clerk.user == null
    val authKnown = confirmedGuest || currentLibrarySession() != null
    val readingOwner = app.library.actionScope
    val currentScope = authKnown && app.library.isActionCurrent(readingOwner)
    val purchaseState by app.purchases.state.collectAsStateWithLifecycle()
    val plusOwner = currentLibrarySession()
    val plusEntitled =
        purchaseState.hasProEntitlement && plusOwner?.let(app.purchases::hasVerifiedProFor) == true
    var authTimedOut by remember(currentScope) { mutableStateOf(false) }
    LaunchedEffect(currentScope, foregroundVisible) {
        if (foregroundVisible && !currentScope) {
            delay(18_000)
            authTimedOut = true
        }
    }
    val scopedProgress = if (currentScope) validHomeReadingEntries(progress) else emptyList()
    // The Home card can render an exact reference without collection-total data.
    // Request the summary stream only for visible account reading positions where
    // the existing numeric progress proof can actually use it.
    val summaryOwner = readingOwner.takeIf {
        !fixture && currentLibrarySession() != null &&
            scopedProgress.sortedByDescending { entry -> entry.updatedAt }
                .distinctBy { entry ->
                    com.hadithly.app.features.library.libraryWorkIdentity(entry.collectionSlug)
                }
                .take(3).any { entry ->
                    val anchor = entry.position?.anchor
                    entry.hadith != null && anchor?.provider == "sunnah_now" &&
                        anchor.providerHadithId.isNotEmpty() &&
                        anchor.providerHadithId.all { digit -> digit in '0'..'9' }
                }
    }
    val summaryState by produceState<Pair<String?, Map<String, CollectionProgressSummary>>>(
        null to emptyMap(),
        summaryOwner,
        foregroundVisible
    ) {
        if (value.first != summaryOwner) value = null to emptyMap()
        if (summaryOwner == null || !foregroundVisible) return@produceState
        try {
            app.repository.subscribe<List<CollectionProgressSummary>>(
                "library:listCollectionProgressSummaries"
            )
                .collect { result ->
                    if (app.library.isActionCurrent(summaryOwner)) {
                        value =
                            summaryOwner to result.associateBy { it.collectionSlug }
                    }
                }
        } catch (
            cancelled: CancellationException
        ) {
            throw cancelled
        } catch (_: Exception) {
            value = null to emptyMap()
        }
    }
    val summaries = summaryState.second.takeIf {
        summaryState.first == summaryOwner &&
            summaryOwner != null
    }.orEmpty()
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val lifecycleState by lifecycle.currentStateAsState()
    val dailyVisible = foregroundVisible && lifecycleState.isAtLeast(Lifecycle.State.RESUMED)
    val latestForeground by rememberUpdatedState(foregroundVisible)
    val latestFixture by rememberUpdatedState(previewState to wadiFixture)
    val dailyClock = remember(dailyVisible) { mutableStateOf(DailyClock.now()) }
    LaunchedEffect(dailyVisible) {
        if (!dailyVisible) return@LaunchedEffect
        while (true) {
            val clock = DailyClock.now()
            dailyClock.value = clock
            delay(clock.millisUntilNextMinute())
        }
    }
    val dailyScope by remember(dailyClock, preferences.translationLocale) {
        derivedStateOf(structuralEqualityPolicy()) { dailyClock.value.scope(preferences.translationLocale) }
    }
    var dailyPresentation by remember(dailyScope, previewState, wadiFixture) {
        mutableStateOf<DailyPresentation>(DailyPresentation.Loading)
    }
    var reloadKey by remember { mutableStateOf(0) }
    val dailyLoadKey = DailyLoadKey(
        reloadKey,
        dailyScope,
        preferences.arabicVisible,
        preferences.translationVisible,
        previewState,
        wadiFixture
    )
    var completedDailyLoad by remember(dailyScope, previewState, wadiFixture) {
        mutableStateOf<DailyLoadKey?>(null)
    }
    LaunchedEffect(dailyLoadKey, dailyVisible) {
        if (!dailyVisible || completedDailyLoad == dailyLoadKey) return@LaunchedEffect
        val requestedScope = dailyLoadKey.scope
        if (wadiFixture && requestedScope.locale == "en") {
            val example = app.automationFirstReading("en", true)?.firstOrNull() as?
                com.hadithly.app.core.data.FirstReadingResult.Ready
            if (example != null) {
                val hadith = with(example.reading) {
                    DailyHadith(
                        "wadi-local-sample",
                        provider,
                        canonicalId,
                        providerHadithId,
                        collectionSlug,
                        collectionName, volumeId, arabicText, text.text,
                        com.hadithly.app.core.data.DailyTranslation(
                            text.text,
                            text.language,
                            "fixture",
                            text.sourceLabel,
                            false
                        ),
                        referenceDisplay, authenticity
                    )
                }
                dailyPresentation = DailyPresentation.Ready(hadith)
                completedDailyLoad = dailyLoadKey
                return@LaunchedEffect
            }
        }
        if (com.hadithly.app.BuildConfig.DEBUG && previewState != null) {
            dailyPresentation = when (previewState) {
                "loading" -> DailyPresentation.Loading
                "failure" -> DailyPresentation.Failed
                "ready" -> DailyPresentation.Ready(dailyInterfaceExample())
                else -> DailyPresentation.Empty
            }
            completedDailyLoad = dailyLoadKey
            return@LaunchedEffect
        }

        fun currentDailyScope(): DailyContentScope? {
            val current = app.preferences.preferences.value
            if (!latestForeground || !lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED) ||
                latestFixture != (dailyLoadKey.preview to dailyLoadKey.wadiFixture) ||
                reloadKey != dailyLoadKey.refresh ||
                current.arabicVisible != dailyLoadKey.arabic ||
                current.translationVisible != dailyLoadKey.translation
            ) return null
            return DailyClock.now().scope(current.translationLocale)
        }

        val widgetObservation = app.observeDailyWidgetRefresh(preferences)
        val cachedInMemory = (dailyPresentation as? DailyPresentation.Ready)?.hadith
        if (cachedInMemory == null) dailyPresentation = DailyPresentation.Loading
        val result = loadDailyContent(
            scope = requestedScope,
            currentScope = ::currentDailyScope,
            fetch = { requested ->
                withTimeout(18_000) {
                    app.repository.getDailyHadith(requested.locale, requested.zone.id)
                }
            },
            readCache = { requested ->
                cachedInMemory ?: withContext(Dispatchers.IO) {
                    try {
                        context.getSharedPreferences("hadithly", 0)
                            .getString(requested.cacheKey, null)
                            ?.let { encoded -> Json.decodeFromString(DailyHadith.serializer(), encoded) }
                    } catch (_: Exception) {
                        null
                    }
                }
            },
            writeCache = { requested, hadith ->
                withContext(Dispatchers.IO) {
                    try {
                        context.getSharedPreferences("hadithly", 0).edit()
                            .putString(requested.cacheKey, Json.encodeToString(DailyHadith.serializer(), hadith))
                            .apply()
                    } catch (_: Exception) {
                        return@withContext
                    }
                }
            }
        )
        currentCoroutineContext().ensureActive()
        if (result == null || currentDailyScope() != requestedScope) {
            dailyClock.value = DailyClock.now()
            return@LaunchedEffect
        }
        dailyPresentation = result
        if (result !is DailyPresentation.Failed) {
            app.scheduleDailyWidgetRefresh(
                preferences,
                (result as? DailyPresentation.Ready)?.offline == true,
                widgetObservation
            )
        }
        completedDailyLoad = dailyLoadKey
    }

    val entryWarmPlan = ReaderPrefetch.entryPlan(scopedProgress)
    val warmKey = readingOwner to entryWarmPlan
    var completedWarm by remember {
        mutableStateOf<Pair<String, List<ReaderPrefetch.EntryFetch>>?>(null)
    }
    LaunchedEffect(warmKey, foregroundVisible) {
        if (!foregroundVisible || completedWarm == warmKey || fixture || entryWarmPlan.isEmpty() ||
            !app.library.isActionCurrent(readingOwner)
        ) {
            return@LaunchedEffect
        }
        withContext(Dispatchers.IO) {
            ReaderPrefetch.warmEntryCache(app.repository, scopedProgress, app.readerPages)
        }
        completedWarm = warmKey
    }

    val homeScroll = rememberScrollState()
    val goalAnchor = remember { HomeGoalScrollAnchor() }
    val scrollScope = rememberCoroutineScope()
    val motionAllowed = rememberMotionAllowed()
    val safeGoalInset = mainTabContentPadding(PaddingValues(top = Spacing.lg)).calculateTopPadding()
    val goalInset = with(LocalDensity.current) { safeGoalInset.roundToPx() }
    Column(
        verticalArrangement = Arrangement.spacedBy(28.dp),
        modifier = Modifier
            .fillMaxSize()
            .onGloballyPositioned { goalAnchor.viewport = it }
            .verticalScroll(homeScroll)
            .padding(mainTabContentPadding())
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(Spacing.lg),
            modifier = Modifier.padding(start = Spacing.lg, end = Spacing.lg, top = Spacing.lg)
        ) {
            Row(
                modifier = Modifier.fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(Spacing.sm)
            ) {
                if (onOpenPlus != null) {
                    HomePlusWordmark(
                        modifier = Modifier.weight(1f),
                        available = currentScope && plusVisible,
                        entitled = plusEntitled,
                        pending = plusLaunchPending,
                        authority = readingOwner to plusOwner,
                        onOpenPlus = {
                            val nowOwner = currentLibrarySession()
                            val stillGuest =
                                Clerk.isInitialized.value && Clerk.session == null &&
                                    Clerk.user == null
                            if (app.library.isActionCurrent(
                                    readingOwner
                                ) && nowOwner == plusOwner &&
                                (nowOwner != null || stillGuest) &&
                                nowOwner?.let(app.purchases::hasVerifiedProFor) != true
                            ) {
                                onOpenPlus(nowOwner)
                            }
                        }
                    )
                } else {
                    Box(
                        modifier = Modifier.weight(1f).heightIn(min = 44.dp)
                            .semantics(mergeDescendants = true) { heading() }
                            .testTag("today.homeHeading"),
                        contentAlignment = Alignment.CenterStart
                    ) {
                        HadithlyWordmark(
                            color = homeColors.textPrimary,
                            modifier = Modifier.widthIn(
                                max =
                                142.dp * LocalDensity.current.fontScale
                            )
                                .fillMaxWidth(),
                            contentDescription = stringResource(R.string.app_today)
                        )
                    }
                }
                TodayReadingGoalButton(preferences.uiLocale) {
                    val destination = goalAnchor.target(
                        homeScroll.value,
                        homeScroll.maxValue,
                        goalInset
                    )
                    if (destination != null) {
                        scrollScope.launch {
                            if (motionAllowed) {
                                homeScroll.animateScrollTo(
                                    destination,
                                    tween(InterfaceMotion.REVEAL)
                                )
                            } else {
                                homeScroll.scrollTo(destination)
                            }
                        }
                    }
                }
                if (onOpenSettings !=
                    null
                ) {
                    TodaySettingsButton(onOpenSettings, onProfileOrigin, onProfileReturnOrigin)
                }
            }
            TodayHeaderDate(
                preferences.uiLocale,
                homeColors.textPrimary.copy(alpha = 0.92f),
                dailyClock
            )
        }
        val unavailableLabel = stringResource(R.string.continue_passage_unavailable)
        val readerRows = remember(catalogRevision, fixture) {
            com.hadithly.app.features.library.readerCatalogRows(
                app.offline.curatedCollections(),
                !fixture && app.offline.usesAuthoritativeReaderCatalog
            )
        }
        val knownCollections = readerRows.toMap()
        val accountCards = scopedProgress.mapNotNull { entry ->
            val hadith = entry.hadith
            if (entry.isUnavailable || (
                    !fixture && app.offline.usesAuthoritativeReaderCatalog &&
                        entry.collectionSlug !in knownCollections
                    )
            ) {
                val work = com.hadithly.app.features.library.libraryWorkIdentity(
                    entry.collectionSlug
                )
                HomeReadingCard(
                    slug = entry.collectionSlug,
                    collectionName = Collections.all.firstOrNull { it.first == work }?.second
                        ?: app.offline.curatedCollections().firstOrNull {
                            it.first ==
                                entry.collectionSlug
                        }?.second
                        ?: unavailableLabel,
                    cardTag = "continue.card.${entry.collectionSlug}",
                    updatedAt = entry.updatedAt,
                    unavailable = true,
                    reference = unavailableLabel
                )
            } else if (hadith != null && ReaderOpenTarget.resume(entry) != null) {
                HomeReadingCard(
                    slug = entry.collectionSlug,
                    collectionName = hadith.collectionName,
                    cardTag = "continue.card.${entry.collectionSlug}",
                    updatedAt = entry.updatedAt,
                    reference = hadith.referenceDisplay,
                    progress = homeReadingProgress(entry, summaries[entry.collectionSlug]),
                    onOpen = { origin ->
                        if (app.library.isActionCurrent(readingOwner)) {
                            ReaderOpenTarget.resume(entry, origin)?.let(onOpenTarget)
                        }
                    }
                )
            } else {
                null
            }
        }
        val guestCards = if (fixture ||
            !confirmedGuest
        ) {
            emptyList()
        } else {
            guestProgress.mapNotNull { guest ->
                val exact = app.guestContinue.targetFor(guest) ?: return@mapNotNull null
                val name = knownCollections[exact.collectionId] ?: return@mapNotNull null
                HomeReadingCard(
                    slug = exact.collectionId,
                    collectionName = name,
                    cardTag = "today.guestContinue.${exact.collectionId}",
                    updatedAt = exact.updatedAt.toDouble(),
                    onOpen = { origin ->
                        app.guestContinue.targetFor(guest)?.let { current ->
                            onOpenTarget(
                                ReaderOpenTarget.guestResume(
                                    current,
                                    name,
                                    guest.epoch
                                ).copy(entryOrigin = origin)
                            )
                        }
                    }
                )
            }
        }
        val hiddenHistory = !fixture && app.offline.usesAuthoritativeReaderCatalog &&
            accountCards.any { it.unavailable }
        val recent = recentHomeReadingCards(
            (accountCards + guestCards).filterNot {
                !fixture && app.offline.usesAuthoritativeReaderCatalog && it.unavailable
            }
        )
        val readingCards = recent.ifEmpty {
            if (hiddenHistory) {
                emptyList()
            } else {
                availableHomeStartCollections(readerRows).map { (work, slug, name) ->
                    HomeReadingCard(
                        slug = slug,
                        collectionName = name,
                        cardTag = "today.startReading.$work",
                        onOpen = if (fixture || currentScope) {
                            { origin ->
                                if (app.library.isActionCurrent(readingOwner)) {
                                    onOpenShelf(
                                        ReaderOpenTarget.collection(slug, name, emptyList(), origin)
                                    )
                                }
                            }
                        } else {
                            null
                        }
                    )
                }
            }
        }
        val historyLoading = !fixture && recent.isEmpty() && (
            (!currentScope && !authTimedOut) ||
                (currentScope && positionsState == UserLibraryModel.LoadState.Loading) ||
                (confirmedGuest && !guestHistoryReady)
            )
        val historyFailed = !fixture && recent.isEmpty() && !historyLoading &&
            (!currentScope || positionsState == UserLibraryModel.LoadState.Failed)
        if (historyLoading) {
            HomeReadingCarouselSkeleton()
        } else {
            if (hiddenHistory && recent.isEmpty()) {
                Text(
                    unavailableLabel,
                    modifier = Modifier.padding(horizontal = Spacing.lg),
                    style = ChromeType.caption,
                    color = homeColors.textSecondary
                )
            } else if (readingCards.isEmpty() && !fixture &&
                app.offline.usesAuthoritativeReaderCatalog &&
                readerRows.isEmpty()
            ) {
                Row(
                    Modifier.fillMaxWidth().padding(horizontal = Spacing.lg),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Text(nativeText("No collections available"), color = homeColors.textSecondary)
                    TextButton(onClick = {
                        scrollScope.launch { app.offline.refreshContentCatalog() }
                    }) {
                        Text(nativeText("Try again"))
                    }
                }
            }
            HomeReadingCarousel(
                label = if (recent.isEmpty()) {
                    stringResource(
                        R.string.home_start_reading
                    )
                } else {
                    nativeText("Continue reading")
                },
                cards = readingCards
            )
            if (historyFailed) {
                Row(
                    Modifier.fillMaxWidth().padding(horizontal = Spacing.lg),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Text(
                        nativeText("Progress unavailable"),
                        style = ChromeType.caption,
                        color = homeColors.textSecondary
                    )
                    TextButton(onClick = {
                        app.library.retryLoading()
                        scrollScope.launch { app.session.completeSignIn() }
                    }) { Text(nativeText("Try again"), color = homeColors.interactive) }
                }
            }
        }
        Column(verticalArrangement = Arrangement.spacedBy(Spacing.md)) {
            SectionTitle(
                stringResource(R.string.app_daily_hadith),
                homeColors,
                Modifier.padding(horizontal = Spacing.lg)
            )
            key(dailyScope, previewState, wadiFixture) {
                Crossfade(
                    targetState = dailyPresentation,
                    animationSpec = if (motionAllowed) tween(InterfaceMotion.REVEAL) else snap(),
                    label = "Daily content reveal",
                    modifier = Modifier.fillMaxWidth().padding(horizontal = Spacing.lg)
                ) { presentation ->
                    when (presentation) {
                        is DailyPresentation.Ready -> DailyCard(
                            presentation.hadith,
                            preferences,
                            dailyColors,
                            presentation.offline,
                            app.library,
                            onOpenTarget
                        )
                        DailyPresentation.Loading -> CardShell(homeColors) {
                            ContentSkeleton(
                                SkeletonKind.Daily,
                                label = nativeText("Bringing today's hadith…"),
                                modifier = Modifier.testTag("today.dailyLoading"),
                                arabicVisible = preferences.arabicVisible,
                                translationVisible = preferences.translationVisible,
                                translationRTL = LocaleFallback.isRTL(preferences.translationLocale),
                                arabicLineHeight = with(LocalDensity.current) {
                                    (
                                        preferences.arabicFontSize *
                                            1.75f
                                        ).sp.toDp()
                                }
                            )
                        }
                        DailyPresentation.Failed -> CardShell(homeColors) {
                            Column {
                                Text(
                                    nativeText("Today's hadith could not load"),
                                    fontWeight = FontWeight.Medium,
                                    color = homeColors.textPrimary
                                )
                                TextButton(onClick = { reloadKey++ }) {
                                    Text(nativeText("Try again"), color = homeColors.interactive)
                                }
                            }
                        }
                        DailyPresentation.Empty -> CardShell(homeColors) {
                            QuietEmptyState(
                                "Your daily reading",
                                "Today’s hadith is not available yet. Choose a collection below to keep reading.",
                                Icons.Filled.MenuBook
                            )
                        }
                    }
                }
            }
        }
        val resume = (recent.firstOrNull() ?: readingCards.firstOrNull())?.onOpen
        HomeReadingGoals(
            uiLocale = preferences.uiLocale,
            onKeepReading = resume?.takeUnless { historyLoading }?.let { open -> { open(null) } },
            modifier = Modifier.padding(horizontal = Spacing.lg)
                .onGloballyPositioned { goalAnchor.goal = it },
            widgetRequest = readingWidgetRequest?.takeIf {
                it.route !=
                    com.hadithly.app.core.widgets.ReadingWidgetRoute.Consistency
            }?.nonce,
            onWidgetConsumed = onReadingWidgetConsumed
        )
        HomeReadingCalendar(
            uiLocale = preferences.uiLocale,
            modifier = Modifier.padding(horizontal = Spacing.lg),
            widgetRequest = readingWidgetRequest?.takeIf {
                it.route ==
                    com.hadithly.app.core.widgets.ReadingWidgetRoute.Consistency
            }?.nonce,
            onWidgetConsumed = onReadingWidgetConsumed
        )
        Spacer(Modifier.height(24.dp))
    }
}

@Composable
private fun SectionTitle(title: String, colors: HadithlyColors, modifier: Modifier = Modifier) {
    Text(title, style = ChromeType.section, color = colors.textPrimary, modifier = modifier)
}

@OptIn(ExperimentalFoundationApi::class, ExperimentalMaterial3Api::class)
@Composable
internal fun DailyCard(
    hadith: DailyHadith,
    preferences: ReaderPreferences,
    colors: HadithlyColors,
    offline: Boolean,
    library: UserLibraryModel,
    onOpenTarget: (ReaderOpenTarget) -> Unit
) {
    val context = LocalContext.current; val clipboard = LocalClipboard.current
    val clipboardScope = androidx.compose.runtime.rememberCoroutineScope()
    val visibleArabic = hadith.arabicText.takeIf { preferences.arabicVisible }
    val visibleTranslation = hadith.translation?.text.takeIf { preferences.translationVisible }
    var expanded by remember(hadith._id, visibleArabic, visibleTranslation) {
        mutableStateOf(false)
    }
    var arabicOverflow by remember(visibleArabic) { mutableStateOf(false) }
    var translationOverflow by remember(visibleTranslation) { mutableStateOf(false) }
    val hasPreviewOverflow =
        (visibleArabic != null && arabicOverflow) ||
            (visibleTranslation != null && translationOverflow)
    val onArabicLayout: ((TextLayoutResult) -> Unit)? = if (expanded) {
        null
    } else {
        { arabicOverflow = it.multiParagraph.didExceedMaxLines }
    }
    val onTranslationLayout: ((TextLayoutResult) -> Unit)? = if (expanded) {
        null
    } else {
        { translationOverflow = it.multiParagraph.didExceedMaxLines }
    }
    var menu by remember { mutableStateOf(false) }
    var note by remember { mutableStateOf(false) }
    var sourceSheet by remember { mutableStateOf(false) }
    var noteText by remember { mutableStateOf(library.noteContentFor(hadith._id) ?: "") }
    val app = com.hadithly.app.HadithlyApplication.instance(); var pendingRemoval by remember { mutableStateOf<String?>(null) }
    val bookmarkRemovedLabel = stringResource(R.string.saved_bookmark_removed); val favoriteRemovedLabel = stringResource(R.string.saved_favorite_removed)
    val reference = HadithRef(
        hadith._id,
        hadith.collectionSlug,
        hadith.collectionName,
        hadith.volumeId,
        hadith.providerHadithId,
        hadith.arabicText,
        hadith.englishText,
        hadith.referenceDisplay,
        hadith.provider.takeIf {
            hadith.canonicalId == "$it:${hadith.collectionSlug}:${hadith.providerHadithId}"
        }
    )
    val origin = rememberReaderCardOrigin(ChromeShapes.panelRadius)
    fun open() {
        val passage = hadith.readerTarget ?: ReaderEntryPassage.daily(
            hadith.collectionSlug,
            hadith.providerHadithId,
            hadith.provider,
            hadith.canonicalId
        ) ?: return
        if (passage.reference.collectionSlug != hadith.collectionSlug ||
            passage.reference.providerHadithId != hadith.providerHadithId ||
            passage.reference.provider != hadith.provider ||
            passage.canonicalId != hadith.canonicalId
        ) {
            return
        }
        ReaderOpenTarget.daily(
            passage,
            hadith.collectionName,
            hadith.volumeId,
            ReaderTargetSource.TODAY,
            origin.capture()
        )?.let(onOpenTarget)
    }
    val copyHadithLabel = nativeText("Hadith")
    val copyAiLabel = nativeText("AI translation")
    fun copy() {
        clipboardScope.launch {
            clipboard.setClipEntry(ClipEntry(ClipData.newPlainText(
                hadith.referenceDisplay,
                ReaderShare.formatCopyText(if (preferences.arabicVisible) hadith.arabicText else null, if (preferences.translationVisible) hadith.translation?.text else null, preferences.translationVisible && hadith.translation?.isAI == true, hadith.collectionName, hadith.providerHadithId, hadith.authenticity.sourceName, copyHadithLabel, copyAiLabel),
            )))
        }
    }
    val shareUrl = CanonicalHadithUrl.share(reference)
    fun share(url: String) {
        val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, url)
        context.startActivity(Intent.createChooser(send, null))
    }
    fun toggleBookmark() { val date = library.savedItems.value.firstOrNull { it.hadithId == hadith._id }?.bookmarkCreatedAt; val removing = library.isBookmarked(hadith._id); library.toggleBookmark(reference); if (removing && date != null) library.undo.show(bookmarkRemovedLabel) { library.restoreBookmark(reference, date) } }
    fun toggleFavorite() { val date = library.savedItems.value.firstOrNull { it.hadithId == hadith._id }?.favoriteCreatedAt; val removing = library.isFavorite(hadith._id); library.toggleFavorite(reference); if (removing && date != null) library.undo.show(favoriteRemovedLabel) { library.restoreFavorite(reference, date) } }
    fun requestBookmark() { if (library.isBookmarked(hadith._id) && app.savedSafety.confirmsRemoval) pendingRemoval = "bookmark" else toggleBookmark() }
    fun requestFavorite() { if (library.isFavorite(hadith._id) && app.savedSafety.confirmsRemoval) pendingRemoval = "favorite" else toggleFavorite() }
    val bookmarks by library.bookmarks.collectAsStateWithLifecycle()
    val bookmarked = bookmarks.any { it.hadith?.hadithId == hadith._id }
    val actionLabels = todayAccessibilityActionLabels(
        bookmarked,
        library.isFavorite(hadith._id),
        library.noteContentFor(hadith._id) != null
    )
    val actions =
        listOfNotNull(
            CustomAccessibilityAction(actionLabels[0]) {
                open()
                true
            },
            CustomAccessibilityAction(actionLabels[1]) {
                requestBookmark()
                true
            },
            CustomAccessibilityAction(actionLabels[2]) {
                requestFavorite()
                true
            },
            CustomAccessibilityAction(actionLabels[3]) {
                note =
                    true
                true
            },
            CustomAccessibilityAction(actionLabels[4]) {
                copy()
                true
            },
            shareUrl?.let { url ->
                CustomAccessibilityAction(actionLabels[5]) {
                    share(url)
                    true
                }
            },
            CustomAccessibilityAction(actionLabels[6]) {
                open()
                true
            }
        )

    Box {
        val inner: @Composable () -> Unit = {
            Column(
                verticalArrangement = Arrangement.spacedBy(Spacing.xs),
                modifier = Modifier.fillMaxWidth().padding(horizontal = Spacing.lg)
                    .padding(top = Spacing.xs, bottom = Spacing.lg)
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(Spacing.sm),
                    modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)
                        .clickable(onClick = { sourceSheet = true }, role = Role.Button)
                        .testTag("today.authenticity")
                ) {
                    Box(
                        Modifier.size(8.dp).background(
                            gradeDotColor(
                                ReaderGrade.from(hadith.authenticity.normalizedGrade),
                                colors.surface
                            ),
                            CircleShape
                        )
                    )
                    Text(
                        collectionDisplayReference(
                            hadith.collectionSlug,
                            hadith.collectionName,
                            hadith.readingReference.orEmpty()
                        ),
                        style = ChromeType.caption,
                        fontWeight = FontWeight.SemiBold,
                        color = colors.textPrimary,
                        modifier = Modifier.weight(1f)
                    )
                    if (offline) {
                        Text(
                            nativeText("Offline"),
                            style = ChromeType.caption,
                            color = colors.textSecondary
                        )
                    }
                }
                com.hadithly.app.core.theme.HadithReadingText(
                    arabicText = hadith.arabicText,
                    translation = hadith.translation?.text,
                    translationLanguage = hadith.translation?.language,
                    textColor = colors.textPrimary,
                    arabicVisible = preferences.arabicVisible,
                    translationVisible = preferences.translationVisible,
                    arabicFontSize = preferences.arabicFontSize.sp,
                    arabicFontFamily = com.hadithly.app.core.theme.ArabicTypefaces.forFont(preferences.arabicFont),
                    arabicLineHeight = (preferences.arabicFontSize * 1.75f).sp,
                    translationLineLimit = if (expanded) {
                        Int.MAX_VALUE
                    } else {
                        DAILY_PREVIEW_LINE_LIMIT
                    },
                    overflow = if (expanded) TextOverflow.Clip else TextOverflow.Ellipsis,
                    onArabicTextLayout = onArabicLayout,
                    onTranslationTextLayout = onTranslationLayout
                )
                if (preferences.translationVisible && hadith.translation == null) {
                    Text(
                        nativeText("No translation yet"),
                        style = ChromeType.caption,
                        color = colors.textSecondary
                    )
                }
                if (expanded || hasPreviewOverflow) {
                    TextButton(
                        onClick = { expanded = !expanded },
                        contentPadding = PaddingValues(),
                        modifier = Modifier.testTag("today.expand")
                    ) {
                        Text(
                            nativeText(if (expanded) "Show less" else "Read more"),
                            style = ChromeType.caption,
                            color = colors.interactive
                        )
                    }
                }
            }
        }
        val motionAllowed = com.hadithly.app.core.theme.rememberMotionAllowed()
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .then(origin.modifier)
                .homeCardSurface(colors, rememberStrongGlassContrast())
                .animateContentSize(
                    if (motionAllowed) {
                        tween(com.hadithly.app.core.theme.InterfaceMotion.STEP)
                    } else {
                        snap()
                    }
                )
                .combinedClickable(onClick = { open() }, onLongClick = { menu = true })
                .semantics { customActions = actions }
                .testTag("today.dailyCard")
        ) {
            if (expanded) {
                Box(Modifier.heightIn(max = 420.dp).verticalScroll(rememberScrollState())) {
                    inner()
                }
            } else {
                inner()
            }
        }
        DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
            DropdownMenuItem(text = { Text(nativeText(if (library.isBookmarked(hadith._id)) "Remove bookmark" else "Add bookmark")) }, onClick = { requestBookmark(); menu = false })
            DropdownMenuItem(text = { Text(nativeText(if (library.isFavorite(hadith._id)) "Remove favorite" else "Add to favorites")) }, onClick = { requestFavorite(); menu = false })
            DropdownMenuItem(text = { Text(nativeText(if (library.noteContentFor(hadith._id) == null) "Add note" else "Edit note")) }, onClick = { note = true; menu = false })
            DropdownMenuItem(text = { Text(nativeText("Copy")) }, onClick = { copy(); menu = false })
            shareUrl?.let { url ->
                DropdownMenuItem(
                    text = { Text(nativeText("Share")) },
                    onClick = {
                        share(url)
                        menu = false
                    }
                )
            }
            DropdownMenuItem(text = { Text(nativeText("Suggest a translation")) }, onClick = {
                open()
                menu =
                    false
            })
        }
    }
    if (pendingRemoval !=
        null
    ) {
        AlertDialog(onDismissRequest = {
            pendingRemoval = null
        }, title = {
            Text(nativeText("Remove saved item?"))
        }, text = {
            Text(nativeText("You can undo this action from the message at the top."))
        }, confirmButton = {
            TextButton(onClick = {
                if (pendingRemoval ==
                    "bookmark"
                ) {
                    toggleBookmark()
                } else {
                    toggleFavorite()
                }
                pendingRemoval = null
            }) { Text(nativeText("Remove")) }
        }, dismissButton = {
            Column {
                TextButton(onClick = {
                    app.savedSafety.confirmsRemoval =
                        false
                    if (pendingRemoval ==
                        "bookmark"
                    ) {
                        toggleBookmark()
                    } else {
                        toggleFavorite()
                    }
                    pendingRemoval = null
                }) { Text(nativeText("Remove and don't ask again")) }
                TextButton(onClick = {
                    pendingRemoval =
                        null
                }) { Text(nativeText("Cancel")) }
            }
        })
    }
    if (sourceSheet) {
        ModalBottomSheet(onDismissRequest = {
            sourceSheet = false
        }, containerColor = rememberReaderSheetSurface()) {
            Column(
                verticalArrangement = Arrangement.spacedBy(Spacing.sm),
                modifier = Modifier.fillMaxWidth().padding(Spacing.xl).testTag("today.sourceSheet")
            ) {
                Text(
                    hadith.authenticity.sourceName,
                    style = ChromeType.section,
                    color = colors.textPrimary
                )
                Text(
                    com.hadithly.app.core.preferences.authenticityText(
                        hadith.authenticity.claimScope,
                        hadith.authenticity.normalizedGrade,
                        hadith.authenticity.sourceName
                    ),
                    style = ChromeType.label,
                    color = colors.textSecondary
                )
                if (hadith.authenticity.sourceUrl.isNotBlank()) {
                    Text(
                        hadith.authenticity.sourceUrl,
                        style = ChromeType.caption,
                        color = colors.accent
                    )
                }
            }
        }
    }
    if (note) {
        AlertDialog(onDismissRequest = {
            note = false
        }, title = { Text(nativeText("Note")) }, text = {
            OutlinedTextField(noteText, {
                noteText =
                    it
            })
        }, confirmButton = {
            TextButton(onClick = {
                library.saveNote(reference, noteText)
                note =
                    false
            }) { Text(nativeText("Save")) }
        }, dismissButton = {
            TextButton(onClick = {
                note =
                    false
            }) { Text(nativeText("Cancel")) }
        })
    }
}

@Composable private fun CardShell(colors: HadithlyColors, content: @Composable () -> Unit) = Box(
    Modifier.fillMaxWidth().homeCardSurface(
        colors,
        rememberStrongGlassContrast()
    ).padding(Spacing.lg)
) {
    content()
}

/** Only reached by explicitly requested Debug previews; never provider content. */
private fun dailyInterfaceExample(): DailyHadith = DailyHadith(
    _id = "visual-preview", provider = "fixture", canonicalId = "fixture:preview:1", providerHadithId = "1",
    collectionSlug = "fixture", collectionName = "Prepared interface preview",
    arabicText = com.hadithly.app.features.onboarding.PreparedTranslationExample.arabic,
    translation = com.hadithly.app.core.data.DailyTranslation(
        text = List(12) { com.hadithly.app.features.onboarding.PreparedTranslationExample.translations["en"].orEmpty() }.joinToString(" "),
        language = "en", source = "fixture", sourceLabel = "Prepared example", isAI = false),
    referenceDisplay = "Prepared interface preview",
    authenticity = com.hadithly.app.core.data.AuthenticityClaim("unknown", claimScope = "unknown", sourceLabel = "Prepared example", sourceName = "Interface preview", sourceUrl = "", verificationMethod = "unverified"),
)

@Composable
internal fun todayAccessibilityActionLabels(bookmarked: Boolean, favorite: Boolean, hasNote: Boolean): List<String> = listOf(
    nativeText("Open in reader"),
    nativeText(if (bookmarked) "Remove bookmark" else "Add bookmark"),
    nativeText(if (favorite) "Remove favorite" else "Add to favorites"),
    nativeText(if (hasNote) "Edit note" else "Add note"),
    nativeText("Copy"), nativeText("Share"), nativeText("Suggest a translation"),
)
