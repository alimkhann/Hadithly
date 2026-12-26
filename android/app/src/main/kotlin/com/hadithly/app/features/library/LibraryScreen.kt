package com.hadithly.app.features.library

import android.view.HapticFeedbackConstants
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.GridItemSpan
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.itemsIndexed as gridItemsIndexed
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed as listItemsIndexed
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ViewList
import androidx.compose.material.icons.filled.BarChart
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.GridView
import androidx.compose.material.icons.filled.MenuBook
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material.icons.filled.ViewCarousel
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.RadioButton
import androidx.compose.material3.RadioButtonDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.ResolvedTextDirection
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.hadithly.app.R
import com.hadithly.app.core.data.CollectionProgressSummary
import com.hadithly.app.core.data.Collections
import com.hadithly.app.core.data.ProgressEntry
import com.hadithly.app.core.data.ReaderPrefetch
import com.hadithly.app.core.data.UserLibraryModel.LoadState
import com.hadithly.app.core.offline.CollectionCoverageSnapshot
import com.hadithly.app.core.offline.InstalledPublisherTopics
import com.hadithly.app.core.offline.OfflineStore
import com.hadithly.app.core.offline.ReviewedTopicLanding
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.settings.performAppHapticFeedback
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.FloatingSheet
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.Spacing
import com.hadithly.app.core.theme.floatingSheetScrollEdge
import com.hadithly.app.core.theme.sheetCloseGlass
import com.hadithly.app.core.theme.wadiGlass
import com.hadithly.app.features.main.RootTabHeading
import com.hadithly.app.features.main.mainTabContentPadding
import com.hadithly.app.features.main.rememberApp
import com.hadithly.app.features.reader.ReaderEntryOrigin
import com.hadithly.app.features.reader.ReaderOpenTarget
import com.hadithly.app.features.reader.matchesReaderDisplay
import com.hadithly.app.features.reader.rememberReaderCardOrigin
import java.io.IOException
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
internal enum class LibraryLayout {
    GRID,
    LIST,
    SHELF;

    fun next(allowsShelf: Boolean) = when (this) {
        GRID -> LIST
        LIST -> if (allowsShelf) SHELF else GRID
        SHELF -> GRID
    }
}

/** Collection browsing only. H2 owns authoritative progress summaries. */
@Composable
internal fun LibraryScreen(
    layout: LibraryLayout,
    onLayoutChange: (LibraryLayout) -> Unit,
    shelfSelection: String? = null,
    onShelfSelection: (String) -> Unit = {},
    onChoosingEdition: () -> Unit = {},
    topicRouteEpoch: Long = 0,
    onOpenTopic: ((ReaderOpenTarget, Long) -> Unit)? = null,
    onOpenCollection: (String, String, ReaderEntryOrigin?) -> Unit
) {
    val app = rememberApp()
    val progress by app.library.progress.collectAsStateWithLifecycle()
    val positionsState by app.library.progressLoadState.collectAsStateWithLifecycle()
    val positionsComplete by app.library.positionsComplete.collectAsStateWithLifecycle()
    val guestEntries by app.guestContinue.recentEntries.collectAsStateWithLifecycle()
    val guestReady by app.guestContinue.recentReady.collectAsStateWithLifecycle()
    val authReady by com.clerk.api.Clerk.isInitialized.collectAsStateWithLifecycle()

    val offlineRevision by app.offline.revision.collectAsStateWithLifecycle()
    val curated = remember(offlineRevision) { app.offline.curatedCollections() }
    val profileRevision by app.preferences.readingProfileRevision.collectAsStateWithLifecycle()
    val session by com.clerk.api.Clerk.sessionFlow.collectAsStateWithLifecycle()
    val subject =
        remember(session) { com.hadithly.app.core.session.currentLibrarySession()?.subject }
    val libraryOwner = app.library.actionScope
    val confirmedGuest = authReady && session == null && com.clerk.api.Clerk.user == null
    val currentScope =
        (confirmedGuest || subject != null) && app.library.isActionCurrent(libraryOwner)
    val summaryOwner = libraryOwner.takeIf { currentScope && subject != null }
    val scopedSummaries by produceState<Pair<String?, Map<String, CollectionProgressSummary>>>(
        null to emptyMap(),
        summaryOwner
    ) {
        value = null to emptyMap()
        if (summaryOwner == null) return@produceState
        try {
            app.repository.subscribe<List<CollectionProgressSummary>>(
                "library:listCollectionProgressSummaries"
            )
                .collect { values ->
                    if (app.library.isActionCurrent(summaryOwner)) {
                        value =
                            summaryOwner to values.associateBy { it.collectionSlug }
                    }
                }
        } catch (
            cancelled: CancellationException
        ) {
            throw cancelled
        } catch (
            _: Exception
        ) { /* Keep the last confirmed snapshot for this scope. */ }
    }
    val summaries = scopedSummaries.second.takeIf {
        summaryOwner != null &&
            scopedSummaries.first == summaryOwner
    }.orEmpty()
    val effectiveProgress = if (currentScope) progress else emptyList()
    val waitingForScope = !currentScope || confirmedGuest && !guestReady
    var scopeTimedOut by remember(waitingForScope, libraryOwner) { mutableStateOf(false) }
    LaunchedEffect(waitingForScope, libraryOwner) {
        if (waitingForScope) {
            delay(18_000)
            scopeTimedOut = true
        }
    }
    val state = if (waitingForScope) {
        if (scopeTimedOut) LoadState.Failed else LoadState.Loading
    } else if (positionsState == LoadState.Ready &&
        !positionsComplete
    ) {
        LoadState.Failed
    } else {
        positionsState
    }
    val readerPreferences by app.preferences.preferences.collectAsStateWithLifecycle()
    val rows =
        remember(curated) { readerCatalogRows(curated, app.offline.usesAuthoritativeReaderCatalog) }
    val works = remember(rows) { libraryWorkCards(rows) }
    val profiles = remember(works, profileRevision, subject) {
        works.associate { work ->
            work.tag to app.preferences.readingProfile(work.tag, subject)
        }
    }
    val languages = profiles.mapValues { (_, profile) ->
        if (profile.translationVisible ?: readerPreferences.translationVisible) {
            readerPreferences.translationLocale
        } else {
            "ar"
        }
    }
    val availability =
        remember(rows, offlineRevision, profiles, languages) {
            rows.mapNotNull { (slug, _) ->
                val profile = profiles[libraryWorkIdentity(slug)]?.forReference(slug)
                val language = languages.getValue(libraryWorkIdentity(slug))
                val preferred = profile?.preferredSource?.takeIf {
                    it.locale == language
                }?.manifestDigest
                app.offline.layeredLibraryAvailability(
                    slug,
                    language,
                    preferred
                )?.let { slug to it }
            }.toMap()
        }
    val guestPositions = if (currentScope && confirmedGuest) {
        guestEntries.mapNotNull { entry ->
            app.guestContinue.targetFor(entry)
        }.associate { receipt ->
            val profile = profiles[
                libraryWorkIdentity(
                    receipt.collectionId
                )
            ]?.forReference(receipt.collectionId)
            val valid = profile != null && receipt.matchesReaderDisplay(
                readerPreferences.translationLocale,
                profile,
                readerPreferences
            ) && app.offline.guestLibraryPositionCurrent(receipt)
            receipt.collectionId to GuestLibraryPosition(valid, receipt.updatedAt)
        }
    } else {
        emptyMap()
    }
    LaunchedEffect(Unit) {
        app.offline.refreshContentCatalog()
        withContext(Dispatchers.IO) {
            ReaderPrefetch.warmEntryCache(app.repository, progress, app.readerPages)
        }
    }

    val topicCollection = curated.firstOrNull { it.first == "hadeethenc-pilot" }
    fun liveTopicScope(slug: String): InstalledPublisherTopics.Scope? {
        val preferences = app.preferences.preferences.value
        val work = libraryWorkIdentity(slug)
        val owner = com.hadithly.app.core.session.currentLibrarySession()?.subject
        val profile = app.preferences.readingProfile(work, owner).forReference(slug)
        val language = if (profile.translationVisible ?: preferences.translationVisible) {
            preferences.translationLocale
        } else {
            "ar"
        }
        return app.offline.publisherTopicScope(
            slug,
            language,
            profile.preferredFor(language)?.manifestDigest
        )
    }
    val topicScope = remember(topicCollection, offlineRevision, profiles, languages, libraryOwner) {
        topicCollection?.let { liveTopicScope(it.first) }
    }
    var topicTicket by remember(libraryOwner, topicScope, topicRouteEpoch) {
        mutableStateOf<Long?>(null)
    }
    val issued = topicTicket
    if (issued != null && topicScope != null && topicCollection != null && onOpenTopic != null) {
        InstalledTopicsDialog(
            app.offline,
            topicScope,
            onDismiss = { topicTicket = null },
            stillCurrent = {
                app.library.isActionCurrent(libraryOwner) &&
                    liveTopicScope(topicScope.collection) == topicScope
            },
            onOpen = { landing ->
                if (app.library.isActionCurrent(libraryOwner) &&
                    liveTopicScope(topicScope.collection) == topicScope
                ) {
                    topicTicket = null
                    onOpenTopic(
                        ReaderOpenTarget(
                            slug = topicScope.collection,
                            name = topicCollection.second,
                            volumeId = landing.location.volumeId,
                            reviewedTopic = landing
                        ),
                        issued
                    )
                }
            }
        )
    }

    LibraryContent(
        effectiveProgress,
        summaries,
        state == LoadState.Loading,
        layout,
        onLayoutChange,
        shelfSelection = shelfSelection,
        onShelfSelection = onShelfSelection,
        positionsState = state,
        guestPositions = guestPositions,
        curatedCollections = curated,
        readerRows = rows,
        retryCatalog =
        if (app.offline.usesAuthoritativeReaderCatalog) {
            app.offline::refreshContentCatalog
        } else {
            null
        },
        preferredEditions = works.associate { work ->
            val profile = profiles.getValue(work.tag)
            val language = languages.getValue(work.tag)
            val latestGuest = work.editions.filter { guestPositions[it.slug]?.valid == true }
                .maxByOrNull { guestPositions.getValue(it.slug).updatedAt }
            val latestProgress =
                effectiveProgress.filter {
                    it.collectionSlug in
                        work.editions.map { edition -> edition.slug } &&
                        it.position != null
                }
                    .maxOfOrNull { it.updatedAt } ?: 0.0
            val edition = latestGuest?.takeIf {
                profile.referenceEdition == null && profile.sourceReferenceEdition == null &&
                    guestPositions.getValue(it.slug).updatedAt.toDouble() > latestProgress
            } ?: app.libraryFallback(
                work,
                profile,
                language,
                readerPreferences,
                effectiveProgress
            ) {
                availability[it]?.availableOffline == true
            }
            work.tag to edition.slug
        },
        onRememberEdition = { work, slug ->
            if (app.library.isActionCurrent(libraryOwner)) {
                val profile = app.preferences.readingProfile(work, subject)
                app.preferences.setReadingProfile(
                    work,
                    subject,
                    profile.copy(referenceEdition = slug)
                )
            }
        },
        publishedCursor = app.offline.publishedCursor,
        onPublishedContinuation = app.offline::loadMorePublishedCollections,
        layeredCursor = app.offline.layeredCursor,
        onLayeredContinuation = app.offline::loadMoreLayeredCollections,
        onChoosingEdition = onChoosingEdition,
        coverageOwner = libraryOwner.takeIf { currentScope },
        coverageLanguage = readerPreferences.translationLocale,
        downloadStore = app.offline,
        downloadIsCurrent = { app.library.isActionCurrent(libraryOwner) },
        coverageLoader = { slug ->
            if (!app.library.isActionCurrent(libraryOwner)) {
                null
            } else {
                app.offline.collectionTranslationCoverage(
                    slug,
                    includeExactCoverage = true
                ).takeIf {
                    app.library.isActionCurrent(libraryOwner)
                }
            }
        },
        onOpenCollection = onOpenCollection,
        onBrowseTopics = if (topicScope != null && onOpenTopic != null) {
            {
                if (app.library.isActionCurrent(libraryOwner) &&
                    liveTopicScope(topicScope.collection) == topicScope
                ) {
                    onChoosingEdition()
                    topicTicket = topicRouteEpoch
                }
            }
        } else {
            null
        }
    )
}

private val LibraryGridEndPadding = Spacing.xl
private val LibraryGridWideWidth = 688.dp // Three 208dp or two 320dp cards, with gutters and gaps.

@Composable
internal fun LibraryContent(
    progress: List<com.hadithly.app.core.data.ProgressEntry>,
    summaries: Map<String, CollectionProgressSummary>,
    loading: Boolean,
    layout: LibraryLayout,
    onLayoutChange: (LibraryLayout) -> Unit,
    shelfSelection: String? = null,
    onShelfSelection: (String) -> Unit = {},
    positionsState: LoadState = if (loading) LoadState.Loading else LoadState.Failed,
    guestPositions: Map<String, GuestLibraryPosition> = emptyMap(),
    curatedCollections: List<Pair<String, String>> = emptyList(),
    readerRows: List<Pair<String, String>> = Collections.all + curatedCollections,
    retryCatalog: (suspend () -> Unit)? = null,
    preferredEditions: Map<String, String> = emptyMap(),
    onRememberEdition: (String, String) -> Unit = { _, _ -> },
    publishedCursor: String? = null,
    onPublishedContinuation: suspend (String) -> Unit = {},
    layeredCursor: String? = null,
    onLayeredContinuation: suspend (String) -> Unit = {},
    onChoosingEdition: () -> Unit = {},
    coverageOwner: String? = null,
    coverageLanguage: String = "en",
    downloadStore: OfflineStore? = null,
    downloadIsCurrent: () -> Boolean = { false },
    coverageLoader: (suspend (String) -> CollectionCoverageSnapshot?)? = null,
    onBrowseTopics: (() -> Unit)? = null,
    onOpenCollection: (String, String, ReaderEntryOrigin?) -> Unit
) {
    val collections =
        remember(readerRows) { libraryWorkCards(readerRows) }
    var chooser by remember(coverageOwner) { mutableStateOf<String?>(null) }
    var coverage by remember(coverageOwner) { mutableStateOf<CollectionCoverageRequest?>(null) }
    fun chooseEdition(key: String) {
        onChoosingEdition()
        chooser = key
    }
    val selectedWork = collections.firstOrNull { it.key == chooser }
    fun hasUnloadedChoices(card: LibraryWorkCard) =
        card.mayHaveUnloadedEditions(downloadStore?.layeredCatalogIncomplete == true)
    fun canChooseEdition(card: LibraryWorkCard) =
        (downloadStore == null || coverageOwner != null) &&
            (card.editions.size > 1 || hasUnloadedChoices(card))
    var discovering by remember(chooser, coverageOwner) { mutableStateOf(false) }
    var discoveryAttempt by remember(chooser, coverageOwner) { mutableStateOf(0) }
    LaunchedEffect(chooser, selectedWork == null) {
        if (chooser != null && selectedWork == null) chooser = null
    }
    LaunchedEffect(chooser, coverageOwner, discoveryAttempt) {
        if (coverageOwner != null && selectedWork?.let(::hasUnloadedChoices) == true &&
            downloadStore != null && downloadIsCurrent()
        ) {
            discovering = true
            try {
                downloadStore.discoverSettingsSources()
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                // Keep verified choices and the explicit retry; never widen the catalog on failure.
            } finally {
                discovering = false
            }
        }
    }
    fun defaultEdition(card: LibraryWorkCard): LibraryEdition =
        card.editions.firstOrNull { it.slug == preferredEditions[card.tag] } ?: card.defaultEdition
    fun canShowCoverage(card: LibraryWorkCard): Boolean =
        coverageOwner != null && coverageLoader != null &&
            downloadStore?.isLayeredCollection(defaultEdition(card).slug) != false
    fun openCoverage(card: LibraryWorkCard, downloads: Boolean = false) {
        val available = if (downloads) downloadStore != null else canShowCoverage(card)
        if (coverageOwner == null || !available) return
        onChoosingEdition()
        val edition = defaultEdition(card)
        val source = when (edition.source) {
            LibraryEditionSource.STANDARD -> "Sunnah.now"
            LibraryEditionSource.SUNNAH_COM -> "Sunnah.com"
            LibraryEditionSource.SAMT -> "Samt"
            LibraryEditionSource.MHASHIM -> "mhashim6"
            LibraryEditionSource.FAWAZ, LibraryEditionSource.FAWAZ_ALTERNATE -> "Fawaz"
            null -> edition.name
        }
        coverage = CollectionCoverageRequest(edition.slug, card.title, source, downloads)
    }
    fun openCard(card: LibraryWorkCard, origin: ReaderEntryOrigin?) {
        val edition = defaultEdition(card)
        onOpenCollection(edition.slug, edition.name, origin)
    }
    val colors = LocalHadithlyColors.current
    // The heading gap is 16dp in both modes; grid book rows remain 24dp apart.
    val gridRowExtraGap = Spacing.xl - Spacing.lg
    val endPadding = if (layout == LibraryLayout.GRID) {
        LibraryGridEndPadding - gridRowExtraGap
    } else {
        LibraryGridEndPadding
    }
    val listPadding = mainTabContentPadding(
        PaddingValues(
            start = Spacing.lg,
            end = Spacing.lg,
            top = Spacing.lg,
            bottom = endPadding
        )
    )

    val density = LocalDensity.current
    val largeText = density.fontScale >= 1.3f
    Box(Modifier.fillMaxSize()) {
        if (collections.isEmpty() && retryCatalog != null) {
            val scope = androidx.compose.runtime.rememberCoroutineScope()
            Column(
                Modifier.fillMaxSize().padding(listPadding),
                verticalArrangement = Arrangement.spacedBy(Spacing.lg)
            ) {
                LibraryHeading()
                Text(nativeText("No collections available"), color = colors.textSecondary)
                TextButton(onClick = {
                    scope.launch { retryCatalog() }
                }) { Text(nativeText("Try again")) }
            }
        } else if (layout == LibraryLayout.SHELF) {
            Column(
                Modifier.fillMaxSize().padding(
                    mainTabContentPadding()
                ).padding(vertical = Spacing.lg)
            ) {
                LibraryHeading(Modifier.padding(start = Spacing.lg))
                PublisherTopicsButton(onBrowseTopics, Modifier.padding(start = Spacing.lg))
                WadiShelf(
                    collections,
                    Modifier.fillMaxWidth().weight(1f),
                    selectedWork = shelfSelection,
                    onSelectedWork = onShelfSelection,
                    open = { openCard(it, null) },
                    editions = { chooseEdition(it.key) },
                    canChooseEdition = ::canChooseEdition,
                    coverage = if (coverageOwner != null &&
                        coverageLoader != null
                    ) {
                        ({ openCoverage(it) })
                    } else {
                        null
                    },
                    canShowCoverage = ::canShowCoverage,
                    downloads = if (coverageOwner != null &&
                        downloadStore != null
                    ) {
                        ({ openCoverage(it, true) })
                    } else {
                        null
                    },
                    catalogContinuation = {
                        LibraryCatalogContinuation(
                            publishedCursor,
                            onPublishedContinuation,
                            layeredCursor,
                            onLayeredContinuation
                        )
                    },
                    unavailable = { onLayoutChange(LibraryLayout.GRID) }
                )
            }
        } else if (layout == LibraryLayout.GRID) {
            BoxWithConstraints(
                Modifier.align(Alignment.TopCenter)
                    .widthIn(max = if (largeText) 800.dp else 1088.dp)
                    .fillMaxSize()
            ) {
                val wide = maxWidth >= LibraryGridWideWidth
                val columns = if (wide) {
                    GridCells.Adaptive(minSize = if (largeText) 320.dp else 208.dp)
                } else {
                    val cardWidth = (maxWidth - Spacing.lg * 3) / 2
                    GridCells.Fixed(compactLibraryGridColumns(cardWidth.value, density.fontScale))
                }
                val coverLimit = if (largeText) 200.dp else 240.dp
                // Art yields to the caption in short wide windows; text and the scroll viewport do not.
                val captionRoom = if (largeText) 84.dp else 64.dp
                val dockReserve = (listPadding.calculateBottomPadding() - endPadding)
                    .coerceAtLeast(0.dp)
                val headingLineHeight = ChromeType.rootHeading.lineHeight
                val titleHeight = with(density) { headingLineHeight.toDp() }.coerceAtLeast(48.dp)
                val safeTop = (listPadding.calculateTopPadding() - Spacing.lg).coerceAtLeast(0.dp)
                val artRoom =
                    maxHeight - safeTop - dockReserve - captionRoom - titleHeight - Spacing.lg * 2
                val coverWidth = if (wide) {
                    (artRoom * LIBRARY_BOARD_ASPECT).coerceIn(48.dp, coverLimit)
                } else {
                    coverLimit
                }
                LazyVerticalGrid(
                    columns = columns,
                    contentPadding = listPadding,
                    horizontalArrangement = Arrangement.spacedBy(Spacing.lg),
                    verticalArrangement = Arrangement.spacedBy(Spacing.lg),
                    modifier = Modifier.fillMaxSize().testTag("library.grid")
                ) {
                    item(key = 0, span = { GridItemSpan(maxLineSpan) }) {
                        Column {
                            LibraryHeading()
                            PublisherTopicsButton(onBrowseTopics)
                        }
                    }
                    gridItemsIndexed(collections, key = { _, collection ->
                        collection.key
                    }) { index, collection ->
                        if (index == collections.lastIndex) {
                            LibraryCatalogContinuation(
                                publishedCursor,
                                onPublishedContinuation,
                                layeredCursor,
                                onLayeredContinuation
                            )
                        }
                        val edition = defaultEdition(collection)
                        Box(Modifier.padding(bottom = gridRowExtraGap)) {
                            GridCollection(
                                position = index + 1,
                                name = collection.title,
                                loading = loading,
                                summary = summaryFor(
                                    edition.slug,
                                    summaries[edition.slug],
                                    progress,
                                    positionsState,
                                    guestPositions[edition.slug]
                                ),
                                onChooseEdition = if (canChooseEdition(collection)) {
                                    ({ chooseEdition(collection.key) })
                                } else {
                                    null
                                },
                                onCoverage = if (canShowCoverage(collection)) {
                                    ({ openCoverage(collection) })
                                } else {
                                    null
                                },
                                onDownloads = if (coverageOwner != null &&
                                    downloadStore != null
                                ) {
                                    ({ openCoverage(collection, true) })
                                } else {
                                    null
                                },
                                collectionTag = collection.tag,
                                coverWidth = coverWidth,
                                alignCoverToStart = coverWidth < coverLimit,
                                onClick = { origin -> openCard(collection, origin) },
                                modifier = Modifier.testTag("library.collection.${collection.tag}")
                            )
                        }
                    }
                }
            }
        } else {
            LazyColumn(
                contentPadding = listPadding,
                verticalArrangement = Arrangement.spacedBy(Spacing.md),
                modifier = Modifier.fillMaxSize().testTag("library.list")
            ) {
                item(key = 0) {
                    LibraryHeading(Modifier.padding(bottom = Spacing.xs))
                    PublisherTopicsButton(onBrowseTopics)
                }
                listItemsIndexed(collections, key = { _, collection ->
                    collection.key
                }) { index, collection ->
                    if (index == collections.lastIndex) {
                        LibraryCatalogContinuation(
                            publishedCursor,
                            onPublishedContinuation,
                            layeredCursor,
                            onLayeredContinuation
                        )
                    }
                    val edition = defaultEdition(collection)
                    ListCollection(
                        position = index + 1,
                        name = collection.title,
                        loading = loading,
                        summary = summaryFor(
                            edition.slug,
                            summaries[edition.slug],
                            progress,
                            positionsState,
                            guestPositions[edition.slug]
                        ),
                        onChooseEdition = if (canChooseEdition(collection)) {
                            ({ chooseEdition(collection.key) })
                        } else {
                            null
                        },
                        onCoverage = if (canShowCoverage(collection)) {
                            ({ openCoverage(collection) })
                        } else {
                            null
                        },
                        onDownloads = if (coverageOwner != null &&
                            downloadStore != null
                        ) {
                            ({ openCoverage(collection, true) })
                        } else {
                            null
                        },
                        collectionTag = collection.tag,
                        onClick = { origin -> openCard(collection, origin) },
                        modifier = Modifier.testTag("library.collection.${collection.tag}")
                    )
                }
            }
        }

        val next = layout.next(allowsShelf = collections.isNotEmpty())
        Box(Modifier.align(Alignment.TopEnd).padding(top = Spacing.lg, end = Spacing.lg)) {
            LibraryLayoutToggle(next = next, onClick = { onLayoutChange(next) })
        }
    }
    coverage?.let { request ->
        if (coverageOwner != null && request.downloads && downloadStore != null) {
            CollectionDownloadsSheet(request, downloadStore, downloadIsCurrent, onDismiss = {
                coverage =
                    null
            })
        } else if (coverageOwner != null && coverageLoader != null) {
            CollectionCoverageSheet(request, coverageLanguage, onDismiss = {
                coverage = null
            }, load = coverageLoader)
        }
    }
    if (selectedWork != null) {
        LibraryEditionChooser(
            work = selectedWork,
            initialSlug = defaultEdition(selectedWork).slug,
            discovering = discovering,
            canRetryDiscovery = hasUnloadedChoices(selectedWork),
            onRetryDiscovery = { discoveryAttempt++ },
            loading = loading,
            summary = { slug ->
                summaryFor(slug, summaries[slug], progress, positionsState, guestPositions[slug])
            },
            onDismiss = { chooser = null },
            onSave = { edition ->
                chooser = null
                onRememberEdition(selectedWork.tag, edition.slug)
            }
        )
    }
}

@Composable
private fun PublisherTopicsButton(open: (() -> Unit)?, modifier: Modifier = Modifier) {
    if (open != null) {
        TextButton(onClick = open, modifier = modifier.testTag("library.publisherTopics")) {
            Text(nativeText("HadeethEnc topics"))
        }
    }
}

@Composable
private fun InstalledTopicsDialog(
    store: OfflineStore,
    scope: InstalledPublisherTopics.Scope,
    onDismiss: () -> Unit,
    stillCurrent: () -> Boolean,
    onOpen: (ReviewedTopicLanding) -> Unit
) {
    var loaded by remember(scope) { mutableStateOf<InstalledPublisherTopics?>(null) }
    var loading by remember(scope) { mutableStateOf(true) }
    var topic by remember(scope) { mutableStateOf<Int?>(null) }
    var opening by remember(scope) { mutableStateOf<InstalledPublisherTopics.Passage?>(null) }
    LaunchedEffect(scope) {
        val result = readInstalledTopics { store.installedPublisherTopics(scope) }
        if (result != null && !stillCurrent()) {
            onDismiss()
            return@LaunchedEffect
        }
        loaded = result
        loading = false
        if (result != null) {
            while (stillCurrent() && result.expiresAt > System.currentTimeMillis()) {
                delay((result.expiresAt - System.currentTimeMillis()).toLong().coerceIn(0L, 5_000L))
            }
            onDismiss()
        }
    }
    fun allows() =
        loaded?.expiresAt?.let { it > System.currentTimeMillis() } == true && stillCurrent()
    LifecycleEventEffect(androidx.lifecycle.Lifecycle.Event.ON_RESUME) {
        if (loaded != null && !allows()) onDismiss()
    }
    LaunchedEffect(opening) {
        val target = opening ?: return@LaunchedEffect
        if (!allows()) {
            onDismiss()
            return@LaunchedEffect
        }
        val location =
            readInstalledTopics { store.installedPublisherTopicLocation(scope, target.id) }
        opening = null
        if (location == null || !allows()) {
            onDismiss()
        } else {
            onOpen(ReviewedTopicLanding(scope, location))
        }
    }
    val topics = loaded?.topics.orEmpty()
    val titles = remember(loaded) { topics.associate { it.category.id to it.category.title } }
    val selection = topics.firstOrNull { it.category.id == topic }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(selection?.category?.title ?: nativeText("HadeethEnc topics")) },
        text = {
            if (loading) {
                CircularProgressIndicator()
            } else if (topics.isEmpty()) {
                Text(nativeText("No topics available"))
            } else {
                LazyColumn(Modifier.fillMaxWidth().heightIn(max = 400.dp)) {
                    if (selection == null) {
                        items(topics, key = { it.category.id }) { row ->
                            TextButton(
                                onClick = { topic = row.category.id },
                                modifier = Modifier.testTag(
                                    "library.publisherTopic.${row.category.id}"
                                )
                            ) {
                                Column {
                                    Text(row.category.title)
                                    row.category.parentId?.let(titles::get)?.let {
                                        Text(it, style = ChromeType.caption)
                                    }
                                }
                            }
                        }
                    } else {
                        items(selection.passages, key = { it.id }) { passage ->
                            TextButton(
                                onClick = { opening = passage },
                                enabled = opening == null,
                                modifier = Modifier.testTag(
                                    "library.publisherTopic.passage.${passage.id}"
                                )
                            ) {
                                Text(passage.number)
                            }
                        }
                    }
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) { Text(nativeText("Done")) }
        },
        dismissButton = {
            if (selection != null) {
                TextButton(onClick = { topic = null }) { Text(nativeText("Back")) }
            }
        }
    )
}

private suspend fun <T> readInstalledTopics(read: suspend () -> T?): T? = try {
    read()
} catch (_: IOException) {
    null
} catch (_: IllegalArgumentException) {
    null
}

@Composable
private fun LibraryCatalogContinuation(
    publishedCursor: String?,
    onPublishedContinuation: suspend (String) -> Unit,
    layeredCursor: String?,
    onLayeredContinuation: suspend (String) -> Unit
) {
    // Cursors, not row slugs: additional editions can merge into cards that are off-screen.
    LaunchedEffect(publishedCursor) {
        publishedCursor?.let { onPublishedContinuation(it) }
    }
    LaunchedEffect(layeredCursor) {
        layeredCursor?.let { onLayeredContinuation(it) }
    }
}

@Composable
private fun LibraryEditionChooser(
    work: LibraryWorkCard,
    initialSlug: String,
    discovering: Boolean,
    canRetryDiscovery: Boolean,
    onRetryDiscovery: () -> Unit,
    loading: Boolean,
    summary: (String) -> CollectionProgressSummary?,
    onDismiss: () -> Unit,
    onSave: (LibraryEdition) -> Unit
) {
    val colors = LocalHadithlyColors.current
    val view = LocalView.current
    var draft by remember(work.key) { mutableStateOf(initialSlug) }
    val selected = work.editions.firstOrNull { it.slug == draft }
    val scroll = rememberScrollState()
    FloatingSheet(fraction = .84f, fitContent = true, onDismiss = onDismiss) { close, closeThen ->
        Column(
            Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 16.dp),
            verticalArrangement = Arrangement.spacedBy(Spacing.md)
        ) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text(
                    stringResource(R.string.library_choose_edition),
                    modifier = Modifier.weight(1f).semantics { heading() },
                    color = colors.textPrimary,
                    style = ChromeType.title
                )
                IconButton(
                    onClick = close,
                    modifier = Modifier.size(44.dp).sheetCloseGlass()
                ) {
                    Icon(Icons.Filled.Close, nativeText("Cancel"), tint = colors.textPrimary)
                }
            }
            Text(work.title, color = colors.textSecondary, style = ChromeType.label)
            Column(
                Modifier.fillMaxWidth().weight(1f, fill = false)
                    .floatingSheetScrollEdge(scroll).verticalScroll(scroll)
                    .selectableGroup().testTag("library.editions"),
                verticalArrangement = Arrangement.spacedBy(Spacing.xs)
            ) {
                work.editions.forEach { edition ->
                    key(edition.slug) {
                        val active = edition.slug == draft
                        val label = when (edition.source) {
                            LibraryEditionSource.STANDARD -> "Sunnah.now"
                            LibraryEditionSource.SUNNAH_COM -> "Sunnah.com"
                            LibraryEditionSource.SAMT -> "Samt"
                            LibraryEditionSource.MHASHIM -> "mhashim6"
                            LibraryEditionSource.FAWAZ -> stringResource(
                                R.string.library_fawaz_arabic_edition,
                                1
                            )
                            LibraryEditionSource.FAWAZ_ALTERNATE -> stringResource(
                                R.string.library_fawaz_arabic_edition,
                                2
                            )
                            null -> edition.name
                        }
                        Row(
                            Modifier.fillMaxWidth().selectable(
                                selected = active,
                                role = Role.RadioButton,
                                onClick = {
                                    if (!active) {
                                        view.performAppHapticFeedback(
                                            HapticFeedbackConstants.CLOCK_TICK
                                        )
                                    }
                                    draft = edition.slug
                                }
                            )
                                .testTag("library.edition.${edition.slug}")
                                .padding(vertical = Spacing.sm),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(Spacing.sm)
                        ) {
                            RadioButton(
                                selected = active,
                                onClick = null,
                                colors = RadioButtonDefaults.colors(
                                    selectedColor = colors.interactive,
                                    unselectedColor = colors.textSecondary
                                )
                            )
                            Column(
                                Modifier.weight(1f),
                                verticalArrangement = Arrangement.spacedBy(Spacing.xs)
                            ) {
                                Text(
                                    label,
                                    fontWeight = FontWeight.SemiBold,
                                    color = colors.textPrimary
                                )
                                ProgressSlot(summary(edition.slug), loading)
                            }
                        }
                    }
                }
                if (discovering) {
                    Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                        CircularProgressIndicator(Modifier.size(24.dp))
                    }
                } else if (canRetryDiscovery) {
                    TextButton(onClick = onRetryDiscovery) { Text(nativeText("Try again")) }
                }
            }
            Button(
                onClick = { selected?.let { edition -> closeThen { onSave(edition) } } },
                enabled = selected != null,
                shape = ChromeShapes.pill,
                colors = ButtonDefaults.buttonColors(
                    containerColor = colors.interactive,
                    contentColor = colors.onInteractive
                ),
                modifier = Modifier.fillMaxWidth()
                    .heightIn(min = 56.dp)
                    .testTag("library.editions.save")
            ) { Text(nativeText("Save"), style = ChromeType.body) }
        }
    }
}

@Composable
private fun LibraryHeading(modifier: Modifier = Modifier) {
    RootTabHeading(
        stringResource(R.string.app_library),
        modifier.fillMaxWidth().heightIn(
            min = 48.dp
        ).padding(end = 56.dp).testTag("library.heading")
    )
}

@Composable
private fun LibraryLayoutToggle(next: LibraryLayout, onClick: () -> Unit) {
    val colors = LocalHadithlyColors.current
    val label = nativeText(
        when (next) {
            LibraryLayout.GRID -> "Show Library grid"
            LibraryLayout.LIST -> "Show Library list"
            LibraryLayout.SHELF -> "Show bookshelf"
        }
    )
    val icon = when (next) {
        LibraryLayout.GRID -> Icons.Filled.GridView
        LibraryLayout.LIST -> Icons.AutoMirrored.Filled.ViewList
        LibraryLayout.SHELF -> Icons.Filled.ViewCarousel
    }

    IconButton(
        onClick = onClick,
        modifier = Modifier.size(48.dp).testTag("library.layoutToggle").semantics {
            contentDescription = label
        }
    ) {
        Box(
            Modifier.size(44.dp)
                .wadiGlass(CircleShape)
                .border(0.5.dp, colors.divider.copy(alpha = 0.7f), CircleShape),
            contentAlignment = Alignment.Center
        ) {
            Icon(icon, null, modifier = Modifier.size(18.dp), tint = colors.textPrimary)
        }
    }
}

internal data class GuestLibraryPosition(val valid: Boolean, val updatedAt: Long)

/** Only exact edition positions supplement legacy summaries; no ordinal is inferred. */
internal fun summaryFor(
    slug: String,
    summary: CollectionProgressSummary?,
    progress: List<ProgressEntry>,
    state: LoadState,
    guest: GuestLibraryPosition? = null
): CollectionProgressSummary? {
    val authoritative = summary?.takeIf { it.collectionSlug == slug }
    if (authoritative?.state in setOf("in_progress", "completed", "stale")) return authoritative
    val local = progress.filter { it.collectionSlug == slug }.maxByOrNull { it.updatedAt }
    val localState = local?.let {
        if (it.hadith?.collectionSlug == slug &&
            it.position?.anchor?.collectionSlug == slug
        ) {
            "in_progress"
        } else {
            "stale"
        }
    }
    val confirmed = if (guest != null && guest.updatedAt > (local?.updatedAt ?: 0.0)) {
        if (guest.valid) "in_progress" else "stale"
    } else {
        localState
    }
    if (confirmed != null) return CollectionProgressSummary(slug, confirmed)
    if (authoritative?.state == "unopened") return authoritative
    return if (state ==
        LoadState.Ready
    ) {
        CollectionProgressSummary(slug, "unopened")
    } else {
        authoritative
    }
}

@Composable
private fun GridCollection(
    position: Int,
    name: String,
    loading: Boolean,
    summary: CollectionProgressSummary?,
    onChooseEdition: (() -> Unit)?,
    onCoverage: (() -> Unit)?,
    onDownloads: (() -> Unit)?,
    collectionTag: String,
    coverWidth: Dp,
    alignCoverToStart: Boolean,
    onClick: (ReaderEntryOrigin?) -> Unit,
    modifier: Modifier = Modifier
) {
    val origin = rememberReaderCardOrigin(5.dp)
    var actions by remember { mutableStateOf(false) }
    Column(
        verticalArrangement = Arrangement.spacedBy(Spacing.sm),
        modifier = modifier.fillMaxWidth().combinedClickable(
            onClick = { onClick(origin.capture()) },
            onLongClickLabel = if (onCoverage != null || onDownloads != null) {
                nativeText("Collection actions")
            } else {
                null
            },
            onLongClick = if (onCoverage != null || onDownloads != null) {
                ({ actions = true })
            } else {
                null
            }
        ).semantics { contentDescription = name }
    ) {
        CollectionActionsMenu(actions, {
            actions = false
        }, onChooseEdition, onCoverage, onDownloads)
        CollectionCover(
            collectionTag,
            Modifier.align(if (alignCoverToStart) Alignment.Start else Alignment.CenterHorizontally)
                .widthIn(max = coverWidth)
                .fillMaxWidth()
                .aspectRatio(LIBRARY_BOARD_ASPECT)
                .testTag("library.cover.$position")
                .then(origin.modifier),
            boardOnly = true
        )
        CollectionTitle(position, name, showPosition = false)
        CollectionProgressAndEditions(summary, loading, collectionTag, onChooseEdition)
    }
}

@Composable
private fun ListCollection(
    position: Int,
    name: String,
    loading: Boolean,
    summary: CollectionProgressSummary?,
    onChooseEdition: (() -> Unit)?,
    onCoverage: (() -> Unit)?,
    onDownloads: (() -> Unit)?,
    collectionTag: String,
    onClick: (ReaderEntryOrigin?) -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = LocalHadithlyColors.current
    val origin = rememberReaderCardOrigin(ChromeShapes.controlRadius)
    var actions by remember { mutableStateOf(false) }
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = modifier.fillMaxWidth().then(
            origin.modifier
        ).wadiGlass(ChromeShapes.control).combinedClickable(
            onClick = { onClick(origin.capture()) },
            onLongClickLabel = if (onCoverage != null || onDownloads != null) {
                nativeText("Collection actions")
            } else {
                null
            },
            onLongClick = if (onCoverage != null || onDownloads != null) {
                ({ actions = true })
            } else {
                null
            }
        ).padding(Spacing.md).semantics {
            contentDescription = name
        }
    ) {
        CollectionActionsMenu(actions, {
            actions = false
        }, onChooseEdition, onCoverage, onDownloads)
        CollectionCover(collectionTag, Modifier.width(56.dp).height(82.dp), boardOnly = true)
        Spacer(Modifier.size(14.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Spacing.sm)) {
            CollectionTitle(position, name, showPosition = false)
            CollectionProgressAndEditions(summary, loading, collectionTag, onChooseEdition)
        }
    }
}

@Composable
internal fun CollectionActionsMenu(
    expanded: Boolean,
    dismiss: () -> Unit,
    chooseEdition: (() -> Unit)?,
    coverage: (() -> Unit)?,
    downloads: (() -> Unit)?
) {
    DropdownMenu(expanded = expanded, onDismissRequest = dismiss) {
        if (chooseEdition != null) {
            DropdownMenuItem(
                text = { Text(stringResource(R.string.library_choose_edition)) },
                leadingIcon = { Icon(Icons.Filled.MenuBook, null) },
                onClick = {
                    dismiss()
                    chooseEdition()
                }
            )
        }
        if (coverage != null) {
            DropdownMenuItem(
                text = { Text(nativeText("Translation coverage")) },
                leadingIcon = { Icon(Icons.Filled.BarChart, null) },
                onClick = {
                    dismiss()
                    coverage()
                }
            )
        }
        if (downloads != null) {
            DropdownMenuItem(
                text = { Text(nativeText("Manage downloads")) },
                leadingIcon = { Icon(Icons.Filled.Download, null) },
                onClick = {
                    dismiss()
                    downloads()
                }
            )
        }
    }
}

@Composable
private fun CollectionProgressAndEditions(
    summary: CollectionProgressSummary?,
    loading: Boolean,
    collectionTag: String,
    onChooseEdition: (() -> Unit)?
) {
    if (onChooseEdition == null) {
        ProgressSlot(summary, loading)
        return
    }
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        ProgressSlot(summary, loading, Modifier.weight(1f))
        IconButton(
            onClick = onChooseEdition,
            modifier = Modifier.size(48.dp).testTag("library.editions.open.$collectionTag")
        ) {
            Icon(
                Icons.Filled.MoreHoriz,
                contentDescription = stringResource(R.string.library_choose_edition),
                modifier = Modifier.size(20.dp),
                tint = LocalHadithlyColors.current.textSecondary
            )
        }
    }
}

@Composable
internal fun ProgressSlot(
    summary: CollectionProgressSummary?,
    loading: Boolean,
    modifier: Modifier = Modifier,
    labelLines: Int? = null
) {
    val number = java.text.NumberFormat.getIntegerInstance(
        androidx.compose.ui.platform.LocalConfiguration.current.locales[0]
    )
    if (summary == null && loading) {
        com.hadithly.app.core.theme.ContentSkeleton(
            com.hadithly.app.core.theme.SkeletonKind.Compact,
            label = "Loading reading progress",
            modifier = modifier
        )
        return
    }
    val colors = LocalHadithlyColors.current
    val label = when (summary?.state) {
        "unopened" -> nativeText("Not started")
        "in_progress" -> if (summary.readOrdinal != null && (summary.totalHadiths ?: 0.0) > 0.0) {
            nativeText("Hadith %1$@ of %2$@", number.format(summary.readOrdinal.toInt()), number.format(summary.totalHadiths?.toInt()))
        } else nativeText("Continue reading")
        "completed" -> nativeText("Complete")
        "stale" -> nativeText("Position unavailable")
        else -> nativeText("Progress unavailable")
    }
    Column(modifier = modifier, verticalArrangement = Arrangement.spacedBy(Spacing.xs)) {
        val fraction = when (summary?.state) {
            "unopened" -> 0.0
            "completed" -> 1.0
            "in_progress" -> {
                val read = summary.readOrdinal
                val total = summary.totalHadiths
                if (read != null && total != null &&
                    total > 0
                ) {
                    (read / total).coerceIn(0.0, 1.0)
                } else {
                    null
                }
            }
            else -> null
        }
        if (fraction != null) {
            Box(
                Modifier.fillMaxWidth().height(
                    3.dp
                ).background(colors.surfaceElevated, ChromeShapes.pill)
            ) {
                Box(
                    Modifier.fillMaxWidth(
                        fraction.toFloat()
                    ).height(3.dp).background(colors.accent, ChromeShapes.pill)
                )
            }
        } else {
            Spacer(Modifier.height(3.dp))
        }
        Text(
            label,
            style = ChromeType.caption,
            color = colors.textSecondary,
            minLines = labelLines ?: 1,
            maxLines = labelLines ?: Int.MAX_VALUE,
            overflow = if (labelLines == null) TextOverflow.Clip else TextOverflow.Ellipsis
        )
    }
}

private val CollectionNumberGap = Spacing.sm

private fun collectionTitleMaxLines(fontScale: Float) = if (fontScale >= 1.3f) Int.MAX_VALUE else 2

internal enum class CollectionTitleFadeEdge { LEFT, RIGHT }

internal fun collectionTitleFadeEdge(
    libraryCaption: Boolean,
    fontScale: Float,
    overflows: Boolean,
    rightToLeft: Boolean
): CollectionTitleFadeEdge? = when {
    !libraryCaption || fontScale >= 1.3f || !overflows -> null
    rightToLeft -> CollectionTitleFadeEdge.LEFT
    else -> CollectionTitleFadeEdge.RIGHT
}

/** Measure just the labels, not the lazy shelf's images or offscreen items. */
@Composable
internal fun collectionShelfTitleLines(names: List<String>, width: Dp): Int {
    val measureText = rememberTextMeasurer()
    val density = LocalDensity.current
    val numberStyle = ChromeType.caption
    val titleStyle = ChromeType.body.copy(fontWeight = FontWeight.SemiBold)
    val labelRoom = with(density) { width.roundToPx() - CollectionNumberGap.roundToPx() }
    val maxLines = collectionTitleMaxLines(density.fontScale)
    return remember(names, labelRoom, titleStyle, numberStyle, maxLines, measureText) {
        names.mapIndexed { index, name ->
            val numberWidth = measureText.measure((index + 1).toString(), numberStyle).size.width
            measureText.measure(
                name,
                titleStyle,
                maxLines = maxLines,
                overflow = TextOverflow.Ellipsis,
                constraints = Constraints(maxWidth = (labelRoom - numberWidth).coerceAtLeast(1))
            ).lineCount
        }.maxOrNull() ?: 1
    }
}

@Composable
fun CollectionTitle(
    position: Int,
    name: String,
    modifier: Modifier = Modifier,
    minLines: Int = 1,
    showPosition: Boolean = true
) {
    val colors = LocalHadithlyColors.current
    val fontScale = LocalDensity.current.fontScale
    val libraryCaption = !showPosition
    val compact = libraryCaption && fontScale < 1.3f
    val maxLines = if (compact) 1 else collectionTitleMaxLines(fontScale)
    val fadeEdge = remember(name, compact) { mutableStateOf<CollectionTitleFadeEdge?>(null) }
    Row(
        modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(CollectionNumberGap)
    ) {
        if (showPosition) {
            Text(
                position.toString(),
                style = ChromeType.caption,
                color = colors.textSecondary,
                modifier = Modifier.alignByBaseline().testTag("collection.number.$position")
            )
        }
        Text(
            name,
            style = ChromeType.body,
            fontWeight = FontWeight.SemiBold,
            color = colors.textPrimary,
            minLines = minLines.coerceAtMost(maxLines),
            maxLines = maxLines,
            softWrap = !compact,
            overflow = if (libraryCaption) TextOverflow.Clip else TextOverflow.Ellipsis,
            onTextLayout = { layout ->
                fadeEdge.value = collectionTitleFadeEdge(
                    libraryCaption,
                    fontScale,
                    layout.didOverflowWidth,
                    name.isNotEmpty() &&
                        layout.getParagraphDirection(0) == ResolvedTextDirection.Rtl
                )
            },
            modifier = Modifier.weight(1f).alignByBaseline().testTag("collection.name.$position")
                .then(
                    if (!compact) {
                        Modifier
                    } else {
                        Modifier.graphicsLayer {
                            compositingStrategy =
                                if (fadeEdge.value ==
                                    null
                                ) {
                                    CompositingStrategy.Auto
                                } else {
                                    CompositingStrategy.Offscreen
                                }
                        }.drawWithContent {
                            drawContent()
                            val edge = fadeEdge.value ?: return@drawWithContent
                            val feather = minOf(22.dp.toPx(), size.width * 0.25f)
                            if (feather <= 0f) return@drawWithContent
                            val opaque = Color.Black
                            val clear = Color.Transparent
                            val left = edge == CollectionTitleFadeEdge.LEFT
                            drawRect(
                                brush = Brush.horizontalGradient(
                                    0f to (if (left) clear else opaque),
                                    (
                                        if (left) {
                                            feather / size.width
                                        } else {
                                            1f - feather / size.width
                                        }
                                        ) to
                                        opaque,
                                    1f to (if (left) opaque else clear),
                                    startX = 0f,
                                    endX = size.width
                                ),
                                blendMode = BlendMode.DstIn
                            )
                        }
                    }
                )
        )
    }
}
