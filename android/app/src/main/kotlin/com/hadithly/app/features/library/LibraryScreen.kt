package com.hadithly.app.features.library

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ViewList
import androidx.compose.material.icons.filled.GridView
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material.icons.filled.ViewCarousel
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import com.hadithly.app.R
import com.hadithly.app.core.data.CollectionProgressSummary
import com.hadithly.app.core.data.Collections
import com.hadithly.app.core.data.ReaderPrefetch
import com.hadithly.app.core.offline.InstalledPublisherTopics
import com.hadithly.app.core.offline.OfflineStore
import com.hadithly.app.core.offline.OfflineStore.LayeredLibraryAvailability
import com.hadithly.app.core.offline.ReviewedTopicLanding
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.Spacing
import com.hadithly.app.core.theme.wadiGlass
import com.hadithly.app.features.main.RootTabHeading
import com.hadithly.app.features.main.mainTabContentPadding
import com.hadithly.app.features.main.rememberApp
import com.hadithly.app.features.reader.ReaderEntryOrigin
import com.hadithly.app.features.reader.ReaderOpenTarget
import com.hadithly.app.features.reader.rememberReaderCardOrigin
import java.io.IOException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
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
    onChoosingEdition: () -> Unit = {},
    onOpenEdition: ((String, String, ReaderEntryOrigin?) -> Unit)? = null,
    topicRouteEpoch: Long = 0,
    onOpenTopic: ((ReaderOpenTarget, Long) -> Unit)? = null,
    onOpenCollection: (String, String, ReaderEntryOrigin?) -> Unit
) {
    val app = rememberApp()
    val viewModel: LibraryViewModel = viewModel()
    val progress by app.library.progress.collectAsStateWithLifecycle()
    val summaries by viewModel.summaries.collectAsStateWithLifecycle()
    val loading by viewModel.loading.collectAsStateWithLifecycle()

    val offlineRevision by app.offline.revision.collectAsStateWithLifecycle()
    val curated = remember(offlineRevision) { app.offline.curatedCollections() }
    val profileRevision by app.preferences.readingProfileRevision.collectAsStateWithLifecycle()
    val session by com.clerk.api.Clerk.sessionFlow.collectAsStateWithLifecycle()
    val subject =
        remember(session) { com.hadithly.app.core.session.currentLibrarySession()?.subject }
    val libraryOwner = app.library.actionScope
    val readerPreferences by app.preferences.preferences.collectAsStateWithLifecycle()
    val works = remember(curated) { libraryWorkCards(Collections.all + curated) }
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
        remember(curated, offlineRevision, profiles, languages) {
            (Collections.all + curated).mapNotNull { (slug, _) ->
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
        progress,
        summaries,
        loading,
        layout,
        onLayoutChange,
        curatedCollections = curated,
        preferredEditions = works.associate { work ->
            val profile = profiles.getValue(work.tag)
            val language = languages.getValue(work.tag)
            val edition = app.libraryFallback(
                work,
                profile,
                language,
                readerPreferences,
                progress
            ) {
                availability[it]?.availableOffline == true
            }
            work.tag to edition.slug
        },
        availability = availability.mapValues { (slug, status) ->
            val work = works.first { group -> group.editions.any { it.slug == slug } }
            val profile = profiles.getValue(work.tag)
            if (app.offline.permitsLocalLayeredDiscovery && status.locale != "ar" &&
                profile.referenceEdition == null && profile.preferredFor(status.locale) == null &&
                (work.editions.size > 1 || work.mayHaveUnloadedEditions) &&
                !(status.availableOffline && status.translatedCount == status.arabicCount)
            ) {
                LayeredLibraryAvailability(status.locale, null, null, false)
            } else {
                status
            }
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
        onOpenCollection = onOpenCollection,
        onOpenEdition = onOpenEdition,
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
private const val LIBRARY_COVER_ASPECT = 0.66f

@Composable
internal fun LibraryContent(
    progress: List<com.hadithly.app.core.data.ProgressEntry>,
    summaries: Map<String, CollectionProgressSummary>,
    loading: Boolean,
    layout: LibraryLayout,
    onLayoutChange: (LibraryLayout) -> Unit,
    curatedCollections: List<Pair<String, String>> = emptyList(),
    preferredEditions: Map<String, String> = emptyMap(),
    availability: Map<String, LayeredLibraryAvailability> = emptyMap(),
    onRememberEdition: (String, String) -> Unit = { _, _ -> },
    publishedCursor: String? = null,
    onPublishedContinuation: suspend (String) -> Unit = {},
    layeredCursor: String? = null,
    onLayeredContinuation: suspend (String) -> Unit = {},
    onChoosingEdition: () -> Unit = {},
    onOpenEdition: ((String, String, ReaderEntryOrigin?) -> Unit)? = null,
    onBrowseTopics: (() -> Unit)? = null,
    onOpenCollection: (String, String, ReaderEntryOrigin?) -> Unit
) {
    val collections =
        remember(curatedCollections) { libraryWorkCards(Collections.all + curatedCollections) }
    var chooser by remember { mutableStateOf<String?>(null) }
    fun chooseEdition(key: String) {
        onChoosingEdition()
        chooser = key
    }
    val selectedWork = collections.firstOrNull { it.key == chooser && it.editions.size > 1 }
    LaunchedEffect(chooser, selectedWork) {
        if (chooser != null && selectedWork == null) chooser = null
    }
    fun defaultEdition(card: LibraryWorkCard): LibraryEdition =
        card.editions.firstOrNull { it.slug == preferredEditions[card.tag] } ?: card.defaultEdition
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
        if (layout == LibraryLayout.SHELF) {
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
                    open = { openCard(it, null) },
                    editions = { chooseEdition(it.key) },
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
                val artRoom = maxHeight - dockReserve - captionRoom - titleHeight - Spacing.lg * 2
                val coverWidth = if (wide) {
                    (artRoom * LIBRARY_COVER_ASPECT).coerceIn(48.dp, coverLimit)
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
                                    progress
                                ),
                                availability = availability[edition.slug],
                                onChooseEdition = if (collection.editions.size >
                                    1
                                ) {
                                    ({ chooseEdition(collection.key) })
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
                        summary = summaryFor(edition.slug, summaries[edition.slug], progress),
                        availability = availability[edition.slug],
                        onChooseEdition = if (collection.editions.size >
                            1
                        ) {
                            ({ chooseEdition(collection.key) })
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
    if (selectedWork != null) {
        LibraryEditionChooser(
            work = selectedWork,
            loading = loading,
            summary = { slug -> summaryFor(slug, summaries[slug], progress) },
            onDismiss = { chooser = null },
            onOpen = { edition ->
                chooser = null
                onRememberEdition(selectedWork.tag, edition.slug)
                (onOpenEdition ?: onOpenCollection)(edition.slug, edition.name, null)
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
    loading: Boolean,
    summary: (String) -> CollectionProgressSummary?,
    onDismiss: () -> Unit,
    onOpen: (LibraryEdition) -> Unit
) {
    val colors = LocalHadithlyColors.current
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(work.title) },
        text = {
            LazyColumn(
                modifier = Modifier.fillMaxWidth().widthIn(
                    max = 480.dp
                ).testTag("library.editions"),
                verticalArrangement = Arrangement.spacedBy(Spacing.xs)
            ) {
                item {
                    Text(
                        stringResource(R.string.library_choose_edition),
                        color = colors.textSecondary
                    )
                }
                listItemsIndexed(work.editions, key = { _, edition ->
                    edition.slug
                }) { _, edition ->
                    Column(
                        modifier = Modifier.fillMaxWidth()
                            .testTag("library.edition.${edition.slug}")
                            .clickable { onOpen(edition) }
                            .padding(vertical = Spacing.sm),
                        verticalArrangement = Arrangement.spacedBy(Spacing.xs)
                    ) {
                        val label = when (edition.source) {
                            LibraryEditionSource.STANDARD -> stringResource(
                                R.string.library_standard_edition
                            )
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
                        Text(label, fontWeight = FontWeight.SemiBold, color = colors.textPrimary)
                        ProgressSlot(summary(edition.slug), loading)
                    }
                }
            }
        },
        confirmButton = {
            TextButton(onClick = onDismiss) { Text(nativeText("Cancel")) }
        }
    )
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

private fun summaryFor(slug: String, summary: CollectionProgressSummary?, progress: List<com.hadithly.app.core.data.ProgressEntry>): CollectionProgressSummary? {
    val local = progress.firstOrNull { it.collectionSlug == slug } ?: return summary
    if (summary?.state != "unopened") return summary
    return summary.copy(state = "in_progress", readOrdinal = local.hadith?.hadithNumber?.toDoubleOrNull())
}

@Composable
private fun GridCollection(
    position: Int,
    name: String,
    loading: Boolean,
    summary: CollectionProgressSummary?,
    availability: LayeredLibraryAvailability?,
    onChooseEdition: (() -> Unit)?,
    collectionTag: String,
    coverWidth: Dp,
    alignCoverToStart: Boolean,
    onClick: (ReaderEntryOrigin?) -> Unit,
    modifier: Modifier = Modifier
) {
    val origin = rememberReaderCardOrigin(5.dp)
    Column(
        verticalArrangement = Arrangement.spacedBy(Spacing.sm),
        modifier = modifier.fillMaxWidth().clickable { onClick(origin.capture()) }.semantics { contentDescription = "$position. $name" },
    ) {
        CollectionCover(
            position,
            Modifier.align(if (alignCoverToStart) Alignment.Start else Alignment.CenterHorizontally)
                .widthIn(max = coverWidth)
                .fillMaxWidth()
                .aspectRatio(LIBRARY_COVER_ASPECT)
                .testTag("library.cover.$position")
                .then(origin.modifier)
        )
        CollectionTitle(position, name)
        CollectionAvailability(availability)
        CollectionProgressAndEditions(summary, loading, collectionTag, onChooseEdition)
    }
}

@Composable
private fun ListCollection(
    position: Int,
    name: String,
    loading: Boolean,
    summary: CollectionProgressSummary?,
    availability: LayeredLibraryAvailability?,
    onChooseEdition: (() -> Unit)?,
    collectionTag: String,
    onClick: (ReaderEntryOrigin?) -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = LocalHadithlyColors.current
    val origin = rememberReaderCardOrigin(ChromeShapes.controlRadius)
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = modifier.fillMaxWidth().then(
            origin.modifier
        ).wadiGlass(ChromeShapes.control).clickable {
            onClick(origin.capture())
        }.padding(Spacing.md).semantics {
            contentDescription =
                "$position. $name"
        }
    ) {
        CollectionCover(position, Modifier.width(56.dp).height(82.dp))
        Spacer(Modifier.size(14.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Spacing.sm)) {
            CollectionTitle(position, name)
            CollectionAvailability(availability)
            CollectionProgressAndEditions(summary, loading, collectionTag, onChooseEdition)
        }
    }
}

@Composable
private fun CollectionAvailability(availability: LayeredLibraryAvailability?) {
    if (availability == null) return
    val number = java.text.NumberFormat.getIntegerInstance()
    val locale = java.util.Locale.forLanguageTag(availability.locale)
    val language = locale.getDisplayName(locale).ifBlank { availability.locale }
    val baseCount = availability.arabicCount
    val translatedCount = availability.translatedCount
    val scope = when {
        availability.locale == "ar" && baseCount != null -> number.format(baseCount)
        translatedCount != null && baseCount != null -> "${number.format(
            translatedCount
        )}/${number.format(baseCount)}"
        else -> null
    }
    val details = listOfNotNull(
        language,
        scope,
        nativeText("Downloaded").takeIf { availability.availableOffline }
    )
    Text(
        details.joinToString(" · "),
        style = androidx.compose.material3.MaterialTheme.typography.labelSmall,
        color = LocalHadithlyColors.current.textSecondary,
        modifier = Modifier.testTag("library.availability")
    )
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
    modifier: Modifier = Modifier
) {
    val number = java.text.NumberFormat.getIntegerInstance(androidx.compose.ui.platform.LocalConfiguration.current.locales[0])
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
        Box(
            Modifier.fillMaxWidth().height(
                3.dp
            ).background(colors.surfaceElevated, ChromeShapes.pill)
        ) {
            val fraction = summary?.takeIf { it.state == "in_progress" && (it.totalHadiths ?: 0.0) > 0.0 }
                ?.let { (it.readOrdinal ?: 0.0) / (it.totalHadiths ?: 1.0) }?.coerceIn(0.0, 1.0)
            if (fraction !=
                null
            ) {
                Box(
                    Modifier.fillMaxWidth(
                        fraction.toFloat()
                    ).height(3.dp).background(colors.accent, ChromeShapes.pill)
                )
            }
        }
        Text(label, style = ChromeType.caption, color = colors.textSecondary)
    }
}

private val CollectionNumberGap = Spacing.sm

private fun collectionTitleMaxLines(fontScale: Float) = if (fontScale >= 1.3f) Int.MAX_VALUE else 2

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
    minLines: Int = 1
) {
    val colors = LocalHadithlyColors.current
    val maxLines = collectionTitleMaxLines(LocalDensity.current.fontScale)
    Row(
        modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(CollectionNumberGap)
    ) {
        Text(
            position.toString(),
            style = ChromeType.caption,
            color = colors.textSecondary,
            modifier = Modifier.alignByBaseline().testTag("collection.number.$position")
        )
        Text(
            name,
            style = ChromeType.body,
            fontWeight = FontWeight.SemiBold,
            color = colors.textPrimary,
            minLines = minLines.coerceAtMost(maxLines),
            maxLines = maxLines,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f).alignByBaseline().testTag("collection.name.$position")
        )
    }
}
