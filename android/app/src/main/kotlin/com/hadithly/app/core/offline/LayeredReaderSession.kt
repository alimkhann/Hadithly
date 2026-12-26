package com.hadithly.app.core.offline

import com.hadithly.app.core.data.AuthenticityClaim
import com.hadithly.app.core.data.CollectionOutlineResult
import com.hadithly.app.core.data.EnglishSearchResult
import com.hadithly.app.core.data.MeaningSearchReceipt
import com.hadithly.app.core.data.OutlineChapter
import com.hadithly.app.core.data.OutlineVolume
import com.hadithly.app.core.data.ReaderHadith
import com.hadithly.app.core.data.ReaderPageResult
import com.hadithly.app.core.data.ReaderTranslation
import com.hadithly.app.core.data.ReadingPosition
import com.hadithly.app.core.data.ReadingPositionAnchor
import java.io.IOException
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext

private val sunnahNowSectionCollections = setOf(
    "abu-dawood",
    "bukhari",
    "ibn-majah",
    "mishkat-al-masabih",
    "muslim",
    "sunan-nasai",
    "tirmidhi"
)

internal fun sourceSectionNumber(
    edition: LayeredEdition,
    collectionId: String,
    volumeId: String
): Int? {
    if (edition.publisher != "Sunnah.now" || edition.revision != "v0.1.1" ||
        edition.editionId != "sunnah-now-$collectionId-ar" ||
        collectionId !in sunnahNowSectionCollections || !volumeId.startsWith("volume-")
    ) {
        return null
    }
    return volumeId.removePrefix("volume-").toIntOrNull()?.takeIf { it > 0 }
}

/** One Reader session pins an Arabic revision. Only a deliberate reopen chooses a newer base. */
internal class LayeredReaderSession(
    private val selection: LayeredSelection,
    private val installation: LayeredInstallation,
    private val client: LayeredContentClient,
    private val appVersion: String,
    private val source: Source = Source.REMOTE,
    recordsRecent: Boolean = false,
    private val recent: RecentLayeredWindow? = null,
    private val installedTopic: Boolean = false,
    private val recentGuestIsCurrent: () -> Boolean = { true }
) {
    enum class Source { REMOTE, REAUTHORIZED_INSTALL, OFFLINE_RECEIPT }
    enum class Denial { SEARCH_TRANSLATION, TRANSLATION, ARABIC }

    private data class CachedShard(
        val digest: String,
        val index: List<LayeredIndexEntry>,
        val bytes: ByteArray
    )
    private sealed interface ReviewWindow {
        data class Verified(val locations: Map<String, LayeredPassageLocation>) : ReviewWindow
        data object Offline : ReviewWindow
    }

    private val shards = selection.arabic.manifest.shards
    private val indexesByVolume = shards.indices.groupBy { shards[it].volumeId }
    private val mutex = Mutex()
    private val translationMutex = Mutex()
    private val titleLoads = Semaphore(4)
    private data class VolumeHeadings(val rows: List<LayeredHeading>, val complete: Boolean)
    private val headings = linkedMapOf<String, VolumeHeadings>()
    private val chapterLists = mutableMapOf<String, List<OutlineChapter>>()
    private val headingLandings = mutableMapOf<String, LayeredPassageLocation>()
    private val arabicShards = linkedMapOf<String, CachedShard>()
    private val translatedShards = linkedMapOf<String, CachedShard>()
    private val translationIndexes = mutableMapOf<String, List<LayeredIndexEntry>>()
    private val reviewedWindows = mutableMapOf<String, ReviewWindow>()
    private val defaultTranslationDigests = ConcurrentHashMap<String, String>()
    private val translationLayers = linkedMapOf<String, AuthorizedLayer>()
    private val requestedTranslations = ConcurrentHashMap<String, Set<String>>()

    init {
        selection.translation?.let(::pinDefaultTranslation)
    }

    val referenceCollectionId: String get() = selection.arabic.manifest.collectionId
    val referenceEdition: LayeredEdition get() = selection.arabic.manifest.edition
    val referenceDigest: String get() = selection.arabic.access.manifestSHA256

    fun isCurrentAccount(): Boolean = recentGuestIsCurrent() &&
        runCatching(client::requireCurrentAccount).isSuccess

    private fun pinDefaultTranslation(layer: AuthorizedLayer) {
        defaultTranslationDigests.putIfAbsent(layer.manifest.locale, layer.access.manifestSHA256)
        rememberTranslation(layer)
    }

    private fun rememberTranslation(layer: AuthorizedLayer) {
        val digest = layer.access.manifestSHA256
        translationLayers.remove(digest)
        translationLayers[digest] = layer
        if (translationLayers.size > 3) translationLayers.remove(translationLayers.keys.first())
    }

    @Volatile private var arabicRevoked = false

    @Volatile private var meaningDeadline = 0.0

    internal fun visibleSearchDigests(locale: String): Set<String> {
        val shown = hostedSearchDigests[locale].orEmpty()
        return if (meaningDeadline > System.currentTimeMillis()) shown + referenceDigest else shown
    }

    private val hostedSearchDigests = ConcurrentHashMap<String, Set<String>>()

    private val captured = if (recordsRecent && source == Source.REMOTE &&
        selection.arabic.access.protectedAccountSubject == null
    ) {
        RecentLayeredArtifacts()
    } else {
        null
    }

    val isRecent: Boolean get() = recent != null
    val deadline: Double
        get() = recent?.deadline ?: minOf(
            selection.arabic.access.expiresAt,
            if (installedTopic) {
                selection.translation?.access?.expiresAt ?: Double.MAX_VALUE
            } else {
                Double.MAX_VALUE
            }
        )

    suspend fun saveRecent(
        position: ReadingPosition,
        row: ReaderHadith,
        translationDigest: String?,
        stillGuest: () -> Boolean
    ) = withContext(Dispatchers.IO) {
        val available = captured ?: return@withContext
        if (!stillGuest() || row.layeredLegacyAnchor != position.anchor) return@withContext
        try {
            requireArabicAccess()
            val location = installation.savedAlias(position.anchor, selection.arabic.access)
                ?: return@withContext
            if (location.canonicalId != row.canonicalId || location.savedHadithId != row._id ||
                location.indexSHA256 != row.layeredArabicIndexSHA256
            ) {
                return@withContext
            }
            val pack = translationDigest?.let { digest ->
                translationMutex.withLock { translationLayers[digest]?.takeIf(::allows) }
                    ?: return@withContext
            }
            val window = RecentLayeredWindow.capture(
                selection.copy(translation = pack),
                location,
                position.updatedAt.toLong().coerceAtMost(System.currentTimeMillis()),
                available.snapshot()
            )
            val locale = pack?.manifest?.locale
            window.validate(position, locale, appVersion, System.currentTimeMillis())
            installation.saveRecent(window, stillGuest)
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: IOException) {
            return@withContext
        } catch (_: IllegalArgumentException) {
            return@withContext
        }
    }

    data class TranslationChoices(
        val locales: List<String>,
        val options: List<LayeredTranslationOption>
    )

    suspend fun translationChoices(networkAvailable: Boolean = true): TranslationChoices {
        if (runCatching(
                ::requireArabicAccess
            ).isFailure
        ) {
            return TranslationChoices(emptyList(), emptyList())
        }
        val collection = selection.arabic.manifest.collectionId
        val choices = linkedMapOf<String, LayeredTranslationOption>()
        val locales = mutableSetOf("ar")
        for (installed in installation.activeTranslations(collection, referenceDigest)) {
            val layer = installed.layer.takeIf(::allows) ?: continue
            locales.add(layer.manifest.locale)
            choices[layer.access.manifestSHA256] =
                layer.option().copy(isDefault = installed.isDefault)
        }
        if (networkAvailable && !installedTopic) {
            val installedDefaults = choices.values.filter { it.isDefault == true }
                .associate { it.locale to it.manifestDigest }
            var cursor: String? = null
            try {
                repeat(16) {
                    val page = client.localeCoverage(referenceDigest, cursor)
                    for (row in page.items) {
                        locales.add(row.locale)
                        val digest = row.manifestSHA256
                        if (digest != null && LayeredContent.isDigest(digest) &&
                            !installation.isDenied(digest)
                        ) {
                            choices[digest] = LayeredTranslationOption(
                                row.locale,
                                digest,
                                row.publisher,
                                row.editionId,
                                row.revision,
                                row.passageCount,
                                installedDefaults[row.locale]?.let { digest == it } ?: row.isDefault
                            )
                        }
                    }
                    if (page.next == null || page.next == cursor) {
                        return TranslationChoices(locales.sorted(), choices.values.toList())
                    }
                    cursor = page.next
                }
            } catch (_: IllegalArgumentException) {
                return TranslationChoices(emptyList(), emptyList())
            } catch (_: IOException) {
                if (runCatching(::requireArabicAccess).isFailure) {
                    return TranslationChoices(emptyList(), emptyList())
                }
            }
        }
        return TranslationChoices(locales.sorted(), choices.values.toList())
    }

    suspend fun availableLocales(): List<String> = translationChoices().locales

    suspend fun translationDeadline(locale: String): Double? = translationMutex.withLock {
        translationLayers[defaultTranslationDigests[locale]]?.access?.expiresAt
    }

    suspend fun refreshAccess(
        locale: String,
        check: CheckLayeredAccess = client::check,
        visibleDigests: Set<String>? = null,
        onTranslationDenial: (String) -> Unit = {},
        onDenial: (Denial) -> Unit
    ) {
        if (runCatching(::requireArabicAccess).isFailure) {
            onDenial(Denial.ARABIC)
            return
        }
        val collection = selection.arabic.manifest.collectionId
        val base = selection.arabic.access.manifestSHA256
        val installedPack = try {
            installation.active(collection, locale)
                ?.takeIf { it.arabic.access.manifestSHA256 == base }
                ?.translation?.access?.manifestSHA256
        } catch (_: IOException) {
            null
        }
        val rendered = visibleDigests ?: (
            requestedTranslations[locale].orEmpty() +
                listOfNotNull(defaultTranslationDigests[locale])
            )
        val recentDigest = recent?.selection?.translation?.access?.manifestSHA256
        val packs = rendered + listOfNotNull(installedPack, recentDigest)
        if (packs.isEmpty() &&
            !recheckAccess(locale, null, check, rendered, onTranslationDenial, onDenial)
        ) {
            return
        }
        for (pack in packs) {
            if (!recheckAccess(locale, pack, check, rendered, onTranslationDenial, onDenial)) return
        }
        val shown = visibleSearchDigests(locale)
        if (shown.isNotEmpty()) {
            val available = try {
                shown.flatMap { digest ->
                    hostedSearchIndexes(locale, digest.takeUnless { it == referenceDigest })
                        .map { it.access.manifestSHA256 }
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (error: Exception) {
                if (isLayeredNetworkUnavailable(error)) return
                requireArabicAccess()
                emptyList()
            }
            if (!available.containsAll(shown)) {
                meaningDeadline = 0.0
                hostedSearchDigests.remove(locale)
                onDenial(Denial.SEARCH_TRANSLATION)
            }
        }
    }

    private suspend fun recheckAccess(
        locale: String,
        pack: String?,
        check: CheckLayeredAccess,
        rendered: Set<String>,
        onTranslationDenial: (String) -> Unit,
        onDenial: (Denial) -> Unit
    ): Boolean {
        val collection = selection.arabic.manifest.collectionId
        val base = selection.arabic.access.manifestSHA256
        val result = check(base, pack)
        val arabicAllowed = result?.arabic?.manifestSHA256 == base &&
            result.arabic.allowsReading(System.currentTimeMillis())
        val denied = when {
            !arabicAllowed -> base
            pack != null && (
                result.translation?.manifestSHA256 != pack ||
                    !result.translation.allowsReading(System.currentTimeMillis())
                ) -> pack
            else -> null
        }
        if (denied == null) {
            recordAuthorization(collection, locale, base, pack, result)
        } else {
            installation.markDenied(denied)
            val renderedDenied = denied in rendered || recent?.uses(denied) == true
            val denial = when {
                !arabicAllowed -> Denial.ARABIC
                renderedDenied -> Denial.TRANSLATION
                else -> Denial.SEARCH_TRANSLATION
            }
            if (denial == Denial.TRANSLATION) onTranslationDenial(denied)
            onDenial(denial)
            withContext(NonCancellable) {
                if (!arabicAllowed) mutex.withLock { revokeArabic() }
                translationMutex.withLock {
                    if (arabicAllowed) {
                        translationLayers.remove(
                            denied
                        )
                    } else {
                        translationLayers.clear()
                    }
                    translatedShards.clear()
                    translationIndexes.clear()
                }
                recordAuthorization(collection, locale, base, pack, result)
            }
        }
        return arabicAllowed
    }

    private suspend fun recordAuthorization(
        collection: String,
        locale: String,
        base: String,
        pack: String?,
        result: LayeredInstalledAccess?
    ) {
        try {
            installation.recordAuthorization(collection, locale, base, pack, result)
        } catch (_: IOException) {
            // The denied digest is already unavailable in memory.
        }
    }

    private fun revokeArabic() {
        arabicRevoked = true
        arabicShards.clear()
        reviewedWindows.clear()
    }

    suspend fun outline(openingAt: String? = null): CollectionOutlineResult =
        withContext(Dispatchers.IO) {
            requireArabicAccess()
            val ids = selection.arabic.manifest.outline.orEmpty().map { it.volumeId }.distinct()
            val known = ids.toSet()
            require(known.containsAll(indexesByVolume.keys))
            val opening = openingAt?.takeIf { it in known }
                ?: ids.firstOrNull { it in indexesByVolume }
            val title = opening?.let { volume ->
                mutex.withLock { volumeHeadings(volume, expand = false).first().title }
            }.orEmpty()
            requireArabicAccess()
            CollectionOutlineResult(
                volumes = ids.map { volume ->
                    OutlineVolume(
                        volumeId = volume,
                        title = title.takeIf { volume == opening }.orEmpty(),
                        hadithCount = indexesByVolume[volume].orEmpty().sumOf {
                            shards[it].count
                        }.toDouble(),
                        sourceSectionNumber = sourceSectionNumber(
                            referenceEdition,
                            selection.arabic.manifest.collectionId,
                            volume
                        )
                    )
                }
            )
        }

    suspend fun volumeTitle(volume: String, cachedOnly: Boolean): String? =
        withContext(Dispatchers.IO) {
            val cached = cachedVolumeTitle(volume)
            if (cached != null || cachedOnly) return@withContext cached
            titleLoads.withPermit {
                cachedVolumeTitle(volume)?.let { return@withPermit it }
                val shard = selection.arabic.manifest.outline.orEmpty().first {
                    it.volumeId == volume
                }
                val heading = LayeredContent.headings(
                    artifact(shard.`object`, selection.arabic.access),
                    shard
                ).first()
                require(heading.kind == LayeredHeading.Kind.VOLUME && heading.id == volume)
                requireArabicAccess()
                heading.title
            }
        }

    private suspend fun cachedVolumeTitle(volume: String): String? = mutex.withLock {
        requireArabicAccess()
        headings[volume]?.rows?.firstOrNull()?.title
    }

    private suspend fun volumeHeadings(volume: String, expand: Boolean): List<LayeredHeading> {
        val cached = headings[volume]
        if (cached != null && (cached.complete || !expand)) return cached.rows
        val outline = selection.arabic.manifest.outline.orEmpty().filter { it.volumeId == volume }
        require(outline.isNotEmpty())
        val requested = if (expand) outline.size else 1
        val rows = mutableListOf<LayeredHeading>()
        val ids = mutableSetOf<String>()
        var currentBook: String? = null
        for ((index, shard) in outline.take(requested).withIndex()) {
            val decoded = cached?.rows?.takeIf { index == 0 }
                ?: LayeredContent.headings(artifact(shard.`object`, selection.arabic.access), shard)
            for (heading in decoded) {
                val isVolume = heading.kind == LayeredHeading.Kind.VOLUME
                require(ids.add(heading.id) && isVolume == rows.isEmpty())
                when (heading.kind) {
                    LayeredHeading.Kind.VOLUME -> require(heading.id == volume)
                    LayeredHeading.Kind.BOOK -> currentBook = heading.id
                    LayeredHeading.Kind.CHAPTER -> require(heading.bookId == currentBook)
                }
                rows.add(heading)
            }
        }
        requireArabicAccess()
        if (cached == null && headings.size >= 4) headings.remove(headings.keys.first())
        headings[volume] = VolumeHeadings(rows, requested == outline.size)
        return rows
    }

    private val titlesByObject = mutableMapOf<String, Map<String, String>>()

    suspend fun chapterTitles(volume: String, digest: String): Map<String, String> =
        withContext(Dispatchers.IO) {
            translationMutex.withLock {
                val layer = translationLayers[digest] ?: return@withLock emptyMap()
                titles(volume, layer, source != Source.OFFLINE_RECEIPT)
            }
        }

    private suspend fun titles(
        volume: String,
        layer: AuthorizedLayer,
        networkAvailable: Boolean
    ): Map<String, String> {
        val shards = layer.manifest.translatedOutline ?: return emptyMap()
        if (!allows(layer)) return emptyMap()
        val result = mutableMapOf<String, String>()
        try {
            requireArabicAccess()
            for (title in shards.filter { it.volumeId == volume }) {
                val anchor = selection.arabic.manifest.outline.orEmpty().first(title::matches)
                val key = layer.access.manifestSHA256 + title.`object`.sha256
                val rows = titlesByObject[key] ?: run {
                    val original =
                        artifact(anchor.`object`, selection.arabic.access, networkAvailable)
                    val translated = artifact(title.`object`, layer.access, networkAvailable)
                    val headings = LayeredContent.headings(original, anchor)
                    LayeredContent.chapterTitles(translated, title, headings).also {
                        if (titlesByObject.size >= 4) titlesByObject.clear()
                        titlesByObject[key] = it
                    }
                }
                result.putAll(rows)
            }
            requireArabicAccess()
            return if (allows(layer)) result else emptyMap()
        } catch (error: CancellationException) {
            throw error
        } catch (_: Exception) {
            return emptyMap()
        }
    }

    suspend fun contents(volume: String): List<OutlineChapter> = withContext(Dispatchers.IO) {
        val sections = mutex.withLock {
            requireArabicAccess()
            chapterLists[volume]?.let { return@withContext it }
            volumeHeadings(volume, expand = true)
        }
        val ids = sections.filter {
            it.kind != LayeredHeading.Kind.VOLUME
        }.mapTo(mutableSetOf()) { it.id }
        val volumeCount = indexesByVolume[volume].orEmpty().sumOf { shards[it].count }
        val counts = mutableMapOf<String, Int>()
        val first = mutableMapOf<String, LayeredPassageLocation>()
        val outline = selection.arabic.manifest.outline.orEmpty()
        for ((index, outlineShard) in outline.withIndex()) {
            if (outlineShard.volumeId != volume) continue
            val summaries = installation.contents(selection.arabicContentSHA256, index)
                ?: if (installedTopic) {
                    throw IOException("Missing installed Contents shard")
                } else {
                    client.contents(selection.arabic.access.manifestSHA256, index)
                        ?: throw IOException("Missing layered Contents shard")
                }
            require(summaries.size <= outlineShard.count)
            for (summary in summaries) {
                val position = summary.first
                require(
                    summary.headingId in ids && summary.headingId !in counts &&
                        summary.count in 1..volumeCount && position.shard in shards.indices &&
                        LayeredContent.isId(position.canonicalId)
                )
                val shard = shards[position.shard]
                require(shard.volumeId == volume && position.row in 0 until shard.count)
                counts[summary.headingId] = summary.count
                first[summary.headingId] = LayeredPassageLocation(
                    position.canonicalId,
                    position.shard,
                    position.row,
                    shard.index.sha256,
                    volume
                )
            }
        }
        mutex.withLock {
            requireArabicAccess()
            val chapters = sections.filter {
                it.kind != LayeredHeading.Kind.VOLUME
            }.map { heading ->
                val position = first[heading.id]
                position?.let { headingLandings[it.canonicalId] = it }
                OutlineChapter(
                    chapterId = heading.id,
                    title = heading.title,
                    hadithCount = counts.getOrDefault(heading.id, 0).toDouble(),
                    firstProviderHadithId = position?.canonicalId.orEmpty(),
                    isBookHeading = heading.kind == LayeredHeading.Kind.BOOK,
                    isLayeredHeading = true
                )
            }
            chapterLists[volume] = chapters
            chapters
        }
    }

    suspend fun searchCoverage(locale: String, preferredDigest: String? = null): List<String> {
        if (runCatching(::requireArabicAccess).isFailure) return emptyList()
        val coverage = installation.searchCoverage(
            selection.arabic.manifest.collectionId,
            selection.arabic.access.manifestSHA256,
            locale,
            preferredDigest ?: defaultTranslationDigests[locale]
        )
        return coverage.takeIf { runCatching(::requireArabicAccess).isSuccess }.orEmpty()
    }

    data class SearchCoverage(
        val downloaded: List<String>,
        val online: List<String>,
        val onlineUnavailable: Boolean = false,
        val meaningLocales: List<String> = emptyList()
    ) {
        val hasNoIndexes: Boolean
            get() = !onlineUnavailable && downloaded.isEmpty() && online.isEmpty()
    }

    suspend fun combinedSearchCoverage(
        locale: String,
        networkAvailable: Boolean = true,
        preferredDigest: String? = null
    ): SearchCoverage {
        val downloaded = searchCoverage(locale, preferredDigest)
        if (!networkAvailable) {
            return SearchCoverage(
                downloaded,
                emptyList(),
                onlineUnavailable = true
            )
        }
        val locales = if (supportsMeaning &&
            !installedTopic && recent == null
        ) {
            try {
                requireArabicAccess()
                client.meaningLocales(selection.arabic.access).also { requireArabicAccess() }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                emptyList()
            }
        } else {
            emptyList()
        }
        if (locale in downloaded &&
            "ar" in downloaded
        ) {
            return SearchCoverage(downloaded, emptyList(), meaningLocales = locales)
        }
        val sources = try {
            hostedSearchIndexes(locale, preferredDigest)
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            null
        }
        return SearchCoverage(
            downloaded,
            sources.orEmpty().map { it.locale }.filterNot(downloaded::contains),
            onlineUnavailable = sources == null,
            meaningLocales = locales
        )
    }

    private suspend fun hostedSearchIndexes(
        locale: String,
        preferredDigest: String? = null
    ): List<LayeredHostedSearch> {
        requireArabicAccess()
        if (installedTopic) return emptyList()
        val exact = preferredDigest ?: defaultTranslationDigests[locale]
        val rows = client.searchIndexes(selection.arabic.access, exact, locale)
        requireArabicAccess()
        return rows.filterNot { installation.isDenied(it.access.manifestSHA256) }
    }

    suspend fun search(
        text: String,
        locale: String,
        referencesOnly: Boolean = false,
        networkAvailable: Boolean = true,
        preferredDigest: String? = null
    ): List<EnglishSearchResult> {
        val limit = if (referencesOnly) 2 else 25
        requireArabicAccess()
        if (text.toByteArray().size > LayeredSearchIndex.MAX_QUERY_BYTES) return emptyList()
        val base = selection.arabic
        val collection = base.manifest.collectionId
        val installedLocales = searchCoverage(locale, preferredDigest)
        val local = if (installedLocales.isEmpty()) {
            emptyList()
        } else {
            installation.search(
                collection,
                base.access.manifestSHA256,
                locale,
                text,
                limit,
                referencesOnly,
                preferredDigest ?: defaultTranslationDigests[locale]
            )
        }
        val hosted = mutableListOf<EnglishSearchResult>()
        if (!installedTopic && networkAvailable &&
            (locale !in installedLocales || "ar" !in installedLocales)
        ) {
            val sources = try {
                hostedSearchIndexes(locale, preferredDigest)
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (error: Exception) {
                if (installedLocales.isEmpty()) throw error
                requireArabicAccess()
                return local.filter { it.searchDigest?.let(installation::isDenied) == false }
            }
            for (edition in sources.asReversed()) {
                if (edition.locale in installedLocales) continue
                val entries = try {
                    installation.hostedSearch(
                        edition,
                        base.access,
                        text,
                        limit,
                        referencesOnly,
                        foldPrintedDigits = locale == "ar",
                        fetch = client::artifact
                    )
                } catch (cancelled: CancellationException) {
                    throw cancelled
                } catch (error: Exception) {
                    if (installedLocales.isEmpty() ||
                        !isLayeredNetworkUnavailable(error)
                    ) {
                        throw error
                    }
                    break
                }
                val deadline =
                    minOf(
                        edition.access.expiresAt,
                        (System.currentTimeMillis() + 30_000).toDouble()
                    )
                for ((id, reference) in entries) {
                    hosted.add(
                        EnglishSearchResult(
                            hadithId = id,
                            canonicalId = id,
                            collectionSlug = collection,
                            providerHadithId = id,
                            referenceDisplay = reference.ifEmpty {
                                base.manifest.collectionName
                            },
                            snippet = "",
                            searchSource = edition.publisher,
                            searchLocale = edition.locale,
                            topicCaptions = ReadingTopics.captions(referenceDigest, id),
                            searchDigest = edition.access.manifestSHA256,
                            searchDeadline = deadline
                        )
                    )
                }
            }
            if (!referencesOnly) {
                hostedSearchDigests[locale] = hosted.mapNotNull { it.searchDigest }.toSet()
            }
        }
        requireArabicAccess()
        return (hosted + local).filter { it.searchDigest?.let(installation::isDenied) == false }
            .distinctBy { it.canonicalId }.take(limit)
    }

    private val supportsMeaning: Boolean
        get() = selection.arabic.manifest.edition.editionId in setOf("ara-nawawi", "shamela-1699")

    suspend fun meaning(query: String, locale: String): EnglishSearchResult? {
        if (!supportsMeaning || installedTopic ||
            recent != null || query.toByteArray().size > 512 ||
            query.any { it.isDigit() || it == ':' } ||
            query.none { it.isLetter() }
        ) {
            return null
        }
        requireArabicAccess()
        val hit = client.meaning(query, locale, selection.arabic.access) ?: return null
        if (hit.manifestSHA256 != referenceDigest ||
            hit.number !in 1..selection.arabic.manifest.passageCount
        ) {
            return null
        }
        val target = location(mapOf("canonicalId" to hit.canonicalId)) ?: return null
        val first = shards.getOrNull(target.shard)?.firstPosition ?: return null
        if (target.canonicalId != hit.canonicalId || first + target.row != hit.number) return null
        currentCoroutineContext().ensureActive()
        val row = page(target.volumeId, 0, target).items.single()
        if (row.canonicalId != hit.canonicalId ||
            row.layeredPrimaryNumber?.let { it != hit.number.toString() } == true ||
            hostedSearchIndexes("ar").none {
                it.access.manifestSHA256 == referenceDigest
            } ||
            hit.expiresAt <= System.currentTimeMillis()
        ) {
            return null
        }
        currentCoroutineContext().ensureActive()
        meaningDeadline = minOf(deadline, hit.expiresAt)
        return EnglishSearchResult(
            hadithId = row.canonicalId,
            canonicalId = row.canonicalId,
            collectionSlug = row.collectionSlug,
            providerHadithId = row.providerHadithId,
            referenceDisplay = if (row.layeredPrimaryNumber == null) {
                "${row.collectionName} · ${row.canonicalId}"
            } else {
                row.readingReference
            },
            snippet = row.arabicText.replace("<br>", " ").take(240),
            searchSource = selection.arabic.manifest.edition.publisher,
            searchLocale = "ar",
            topicCaptions = ReadingTopics.captions(referenceDigest, row.canonicalId),
            searchDigest = referenceDigest,
            searchDeadline = meaningDeadline,
            meaningReceipt = MeaningSearchReceipt(locale, hit.meaningReceipt)
        )
    }

    suspend fun searchLocation(hit: EnglishSearchResult, locale: String): LayeredPassageLocation? {
        val digest = hit.searchDigest ?: return null
        if ((hit.searchDeadline ?: 0.0) <= System.currentTimeMillis() ||
            installation.isDenied(digest)
        ) {
            return null
        }
        if (runCatching(::requireArabicAccess).isFailure) return null
        val meaning = hit.meaningReceipt
        if (meaning != null) {
            if (!supportsMeaning || installedTopic || recent != null || !meaning.isValid ||
                hit.layeredLocation != null || digest != referenceDigest ||
                hit.collectionSlug != selection.arabic.manifest.collectionId
            ) {
                return null
            }
            return try {
                if (hostedSearchIndexes("ar").none {
                        it.access.manifestSHA256 == digest
                    }
                ) {
                    return null
                }
                val exact = location(mapOf("canonicalId" to hit.canonicalId)) ?: return null
                if (exact.canonicalId != hit.canonicalId ||
                    !client.validateMeaningAccess(selection.arabic.access, meaning)
                ) {
                    return null
                }
                requireArabicAccess()
                currentCoroutineContext().ensureActive()
                exact.takeIf {
                    !installation.isDenied(digest) &&
                        (hit.searchDeadline ?: 0.0) > System.currentTimeMillis()
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                null
            }
        }
        val target = hit.layeredLocation
        if (target == null) {
            return try {
                val authorized = hostedSearchIndexes(
                    locale,
                    digest.takeUnless {
                        it ==
                            referenceDigest
                    }
                ).any {
                    it.access.manifestSHA256 ==
                        digest
                }
                if (!authorized) return null
                location(mapOf("canonicalId" to hit.canonicalId))?.takeIf {
                    it.canonicalId == hit.canonicalId && !installation.isDenied(digest)
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                null
            }
        }
        val authorized = installation.canOpenSearchResult(
            selection.arabic.manifest.collectionId,
            selection.arabic.access.manifestSHA256,
            locale,
            digest
        )
        return target.takeIf {
            authorized && !installation.isDenied(digest) &&
                runCatching(::requireArabicAccess).isSuccess
        }
    }

    suspend fun guestContinuePosition(
        row: ReaderHadith,
        locale: String,
        showsArabic: Boolean,
        primary: LayeredReadingTranslation?,
        normalizedOffset: Double,
        measuredAt: Long,
        preferredDigest: String?,
        filledFromAlternative: Boolean
    ): GuestLayeredContinue? = translationMutex.withLock {
        if (selection.arabic.access.protectedAccountSubject != null ||
            row.layeredLegacyAnchor != null || runCatching(::requireArabicAccess).isFailure
        ) {
            return@withLock null
        }
        val pin = if (primary == null) {
            if (!showsArabic) return@withLock null
            null
        } else {
            val option = when (primary) {
                is LayeredReadingTranslation.Available -> primary.option
                is LayeredReadingTranslation.MissingText -> primary.option
                else -> return@withLock null
            }
            val layer = translationLayers[option.manifestDigest] ?: return@withLock null
            if (option.locale != locale || layer.access.protectedAccountSubject != null ||
                !allows(layer)
            ) {
                return@withLock null
            }
            GuestLayeredContinue.GuestPublishedTranslation(
                option.locale,
                option.editionId,
                option.revision,
                option.manifestDigest,
                missingText = primary is LayeredReadingTranslation.MissingText,
                preferredDigest = preferredDigest,
                filledFromAlternative = filledFromAlternative
            )
        }
        GuestLayeredContinue(
            referenceCollectionId, referenceEdition.editionId, referenceDigest,
            row.canonicalId, row.volumeId ?: return@withLock null,
            row.layeredArabicIndexSHA256 ?: return@withLock null, normalizedOffset, measuredAt,
            selection.arabicContentSHA256, locale, showsArabic, pin
        ).takeIf { it.matchesPassage(row) }
    }

    suspend fun guestContinueLocation(target: GuestLayeredContinue): LayeredPassageLocation? {
        requireArabicAccess()
        if (selection.arabicContentSHA256 != target.arabicContentSHA256 ||
            !target.matchesBase(
                referenceCollectionId,
                referenceEdition.editionId,
                selection.arabic.access,
                System.currentTimeMillis()
            )
        ) {
            return null
        }
        val location = when (source) {
            Source.OFFLINE_RECEIPT -> installation.installedCanonicalLocation(
                target.canonicalId,
                selection.arabic,
                target.volumeId
            )
            Source.REMOTE -> location(
                mapOf("canonicalId" to target.canonicalId),
                allowInstalledFallback = false
            )
            Source.REAUTHORIZED_INSTALL -> null
        }
        requireArabicAccess()
        return location?.takeIf(target::matchesLocation)
    }

    suspend fun savedLocation(
        hadithId: String,
        number: String,
        provider: String? = null
    ): LayeredPassageLocation? {
        requireArabicAccess()
        val access = selection.arabic.access
        val providers = ReadingPositionAnchor.providers
        if (provider != null && provider !in providers) return null
        val matches = (provider?.let(::listOf) ?: providers).mapNotNull { provider ->
            val anchor = ReadingPositionAnchor(provider, referenceCollectionId, number)
            installation.savedAlias(anchor, access)?.takeIf { it.savedHadithId == hadithId }
        }
        if (matches.size > 1 || matches.isEmpty() && source == Source.OFFLINE_RECEIPT) return null
        val resolvedProvider =
            provider ?: matches.singleOrNull()?.legacyAnchor?.provider ?: "sunnah_now"
        return location(
            mapOf(
                "kind" to "legacy",
                "provider" to resolvedProvider,
                "collectionSlug" to referenceCollectionId,
                "providerHadithId" to number
            )
        )?.takeIf {
            it.savedHadithId == hadithId &&
                (provider == null || it.legacyAnchor?.provider == provider)
        }
    }

    suspend fun location(
        target: Map<String, String>,
        volumeHint: String? = null,
        allowInstalledFallback: Boolean = true
    ): LayeredPassageLocation? {
        requireArabicAccess()
        val local = mutex.withLock { target["canonicalId"]?.let(headingLandings::get) }
        val legacy = if (target["kind"] == "legacy") {
            val provider = target["provider"] ?: return null
            val slug = target["collectionSlug"] ?: return null
            val number = target["providerHadithId"] ?: return null
            ReadingPositionAnchor(provider, slug, number)
        } else {
            null
        }
        if (recent != null) {
            return recent.location.takeIf { legacy != null && it.legacyAnchor == legacy }
        }
        suspend fun cached(): LayeredPassageLocation? =
            legacy?.let { installation.savedAlias(it, selection.arabic.access) }
                ?: target["canonicalId"]?.let {
                    installation.savedCanonicalAlias(it, selection.arabic.access)
                }
                ?: local
        suspend fun installedLocation(): LayeredPassageLocation? =
            cached() ?: target["canonicalId"]?.takeIf { legacy == null }?.let {
                installation.installedCanonicalLocation(it, selection.arabic, volumeHint)
            }

        val cachedPosition = if (source == Source.OFFLINE_RECEIPT) installedLocation() else null
        if (cachedPosition == null && installedTopic) return null
        val position = cachedPosition ?: try {
            client.locate(selection.arabic.access.manifestSHA256, target)
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (error: IOException) {
            if (!allowInstalledFallback || !isLayeredNetworkUnavailable(error)) throw error
            if (source == Source.OFFLINE_RECEIPT) null else installedLocation()
        } ?: return null
        requireArabicAccess()
        val shard =
            shards.getOrNull(position.shard)
                ?: throw IOException("Invalid layered passage location")
        require(
            shard.index.sha256 == position.indexSHA256 && shard.volumeId == position.volumeId &&
                position.row in 0 until shard.count && LayeredContent.isId(position.canonicalId)
        )
        if (position.savedHadithId == null) return position
        return position.copy(legacyAnchor = position.legacyAnchor ?: legacy).also {
            require(legacy == null || it.legacyAnchor == legacy)
            if (it.legacyAnchor != null) {
                installation.saveAlias(it, selection.arabic.access, canonical = legacy == null)
            }
        }
    }

    suspend fun page(
        volume: String,
        index: Int,
        target: LayeredPassageLocation? = null
    ): ReaderPageResult = withContext(Dispatchers.IO) {
        mutex.withLock {
            requireArabicAccess()
            val shardIndexes = indexesByVolume[volume].orEmpty()
            val count = shardIndexes.sumOf { shards[it].count }
            var start = 0
            for (shardIndex in shardIndexes) {
                val shard = shards[shardIndex]
                val requested =
                    target?.let { it.shard == shardIndex }
                        ?: (index in start until start + shard.count)
                if (requested) {
                    val row = target?.row ?: index - start
                    if (recent != null && !recent.contains(shardIndex, row, volume)) {
                        throw IOException("Outside recent reading window")
                    }
                    val loaded = loadShard(shard, selection.arabic.access, arabic = true)
                    val entry =
                        loaded.index.getOrNull(row)
                            ?: throw IOException("Missing layered passage range")
                    require(target == null || target.canonicalId == entry.canonicalId)
                    val passage = LayeredContent.passage(
                        loaded.bytes,
                        entry,
                        row == loaded.index.lastIndex,
                        true
                    )
                    val headingId = passage.chapterId ?: passage.bookId
                    val firstHeadings = volumeHeadings(volume, expand = false)
                    val sections = if (recent != null || firstHeadings.any { it.id == headingId }) {
                        firstHeadings
                    } else {
                        volumeHeadings(volume, expand = true)
                    }
                    val chapter = sections.firstOrNull { it.id == headingId }?.title
                    val identity = recent?.location ?: target?.takeIf { it.savedHadithId != null }
                        ?: reviewedIdentity(loaded, shardIndex, row, volume)
                    val number = start + row + 1
                    requireArabicAccess()
                    return@withLock ReaderPageResult(
                        items = listOf(
                            hadith(passage, volume, chapter, shard.index.sha256, identity)
                        ),
                        page = number.toDouble(),
                        pageSize = 1.0,
                        totalPages = count.toDouble(),
                        hasMore = recent == null && number < count,
                        contentVersion =
                        "cv1:layered:" + selection.arabicContentSHA256,
                        paginationVersion = 3.0,
                        pageKey = "pg1:layered:" + entry.sha256
                    )
                }
                start += shard.count
            }
            throw IOException("Layered page unavailable")
        }
    }

    private suspend fun reviewedIdentity(
        loaded: CachedShard,
        shard: Int,
        row: Int,
        volume: String
    ): LayeredPassageLocation? {
        val count = 32
        val start = row / count * count
        val key = "${loaded.digest}:$start"
        val access = selection.arabic.access
        val window = if (source == Source.OFFLINE_RECEIPT) {
            ReviewWindow.Offline
        } else {
            reviewedWindows[key] ?: run {
                val identity = try {
                    val end = minOf(start + count, loaded.index.size)
                    val ids = loaded.index.subList(start, end).map { it.canonicalId }
                    val locations = client.legacyAnchors(access.manifestSHA256, ids)
                    val verified = mutableMapOf<String, LayeredPassageLocation>()
                    for (location in locations) {
                        require(
                            location.row in start until end && location.shard == shard &&
                                location.volumeId == volume &&
                                location.indexSHA256 == loaded.digest &&
                                loaded.index[location.row].canonicalId == location.canonicalId &&
                                location.legacyAnchor != null && location.savedHadithId != null
                        )
                        verified[location.canonicalId] = location
                        installation.saveAlias(location, access, canonical = true)
                    }
                    ReviewWindow.Verified(verified)
                } catch (cancelled: CancellationException) {
                    throw cancelled
                } catch (_: Exception) {
                    ReviewWindow.Offline
                }
                if (reviewedWindows.size >= 8) reviewedWindows.clear()
                reviewedWindows[key] = identity
                identity
            }
        }
        val canonicalId = loaded.index[row].canonicalId
        return when (window) {
            is ReviewWindow.Verified -> window.locations[canonicalId]
            ReviewWindow.Offline -> installation.savedCanonicalAlias(canonicalId, access)?.takeIf {
                it.shard == shard && it.row == row && it.indexSHA256 == loaded.digest &&
                    it.volumeId == volume
            }
        }
    }

    suspend fun translation(hadith: ReaderHadith, locale: String): ReaderTranslation? =
        (readingTranslation(hadith, locale) as? LayeredReadingTranslation.Available)?.text

    suspend fun readingTranslation(
        hadith: ReaderHadith,
        locale: String,
        expected: String? = null,
        networkAvailable: Boolean = true,
        exactGuestReceipt: Boolean = false
    ): LayeredReadingTranslation = withContext(Dispatchers.IO) {
        try {
            translationMutex.withLock {
                requireArabicAccess()
                val volume = hadith.volumeId
                val arabicIndex = hadith.layeredArabicIndexSHA256
                if (volume == null || arabicIndex == null ||
                    hadith.provider != "layered" || hadith.canonicalId.isEmpty() ||
                    hadith.arabicText.isEmpty() ||
                    hadith.collectionSlug != selection.arabic.manifest.collectionId ||
                    hadith.layeredArabicEdition != selection.arabic.manifest.edition ||
                    indexesByVolume[volume].orEmpty().none {
                        shards[it].index.sha256 == arabicIndex
                    }
                ) {
                    return@withLock LayeredReadingTranslation.UnverifiedMapping
                }
                val lookup = translationLayer(locale, expected, networkAvailable, exactGuestReceipt)
                if (lookup is LayerLookup.Unavailable) return@withLock lookup.state
                val layer = (lookup as LayerLookup.Ready).layer
                val option = layer.option()
                for (shard in layer.manifest.shards) {
                    if (shard.volumeId != volume || shard.arabicIndexSHA256 != arabicIndex) continue
                    val index = translationIndexes[shard.index.sha256] ?: run {
                        val loaded = LayeredContent.index(
                            artifact(shard.index, layer.access, networkAvailable),
                            shard
                        )
                        if (translationIndexes.size == 4) translationIndexes.clear()
                        translationIndexes[shard.index.sha256] = loaded
                        loaded
                    }
                    val row = index.indexOfFirst { it.canonicalId == hadith.canonicalId }
                    if (row < 0) continue
                    val content = loadShard(shard, layer.access, false, index, networkAvailable)
                    val passage = LayeredContent.passage(
                        content.bytes,
                        index[row],
                        row == index.lastIndex,
                        false
                    )
                    requireArabicAccess()
                    if (!allows(layer)) return@withLock LayeredReadingTranslation.AccessUnavailable
                    if (passage.text.isBlank()) {
                        return@withLock LayeredReadingTranslation.MissingText(option)
                    }
                    val title = hadith.chapterId?.let {
                        titles(volume, layer, networkAvailable)[it]
                    }
                    requireArabicAccess()
                    if (!allows(layer)) return@withLock LayeredReadingTranslation.AccessUnavailable
                    val edition = layer.manifest.edition
                    val attribution = listOfNotNull(
                        option.publisher,
                        passage.publisherDetails?.attribution?.takeIf(String::isNotBlank)
                    ).distinct().joinToString(" · ")
                    val editionAtRevision = "${edition.editionId}:${edition.revision}"
                    return@withLock LayeredReadingTranslation.Available(
                        text = ReaderTranslation(
                            translationId = "$editionAtRevision:${passage.sourceRecordId}",
                            translation = passage.text,
                            source = "official",
                            sourceLabel = attribution,
                            sourceReferenceUrl =
                            passage.publisherDetails?.sourceUrl ?: edition.sourceUrl,
                            cached = true,
                            layeredPublisherDetails = passage.publisherDetails,
                            layeredOriginalReference = passage.printedNumbers
                                .joinToString(" / ") { it.label }.takeIf(String::isNotBlank)
                        ),
                        option = option,
                        expiresAt = layer.access.expiresAt,
                        chapterTitle = title
                    )
                }
                LayeredReadingTranslation.MissingText(option)
            }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: NotDownloaded) {
            LayeredReadingTranslation.NotDownloaded
        } catch (error: Exception) {
            when {
                runCatching(::requireArabicAccess).isFailure ||
                    (expected ?: defaultTranslationDigests[locale])?.let(installation::isDenied) ==
                    true ->
                    LayeredReadingTranslation.AccessUnavailable
                !networkAvailable || isLayeredNetworkUnavailable(
                    error
                ) -> LayeredReadingTranslation.Offline
                else -> LayeredReadingTranslation.TransportFailure
            }
        }
    }

    private sealed interface LayerLookup {
        data class Ready(val layer: AuthorizedLayer) : LayerLookup
        data class Unavailable(val state: LayeredReadingTranslation) : LayerLookup
    }

    fun stillAllows(digest: String, expiresAt: Double): Boolean =
        isCurrentAccount() && !installation.isDenied(referenceDigest) &&
            !installation.isDenied(digest) && expiresAt > System.currentTimeMillis()

    private fun allows(layer: AuthorizedLayer): Boolean =
        client.permits(layer.access) && !installation.isDenied(layer.access.manifestSHA256) &&
            layer.access.allowsReading(System.currentTimeMillis())

    private fun AuthorizedLayer.option() = LayeredTranslationOption(
        manifest.locale,
        access.manifestSHA256,
        manifest.edition.publisher,
        manifest.edition.editionId,
        manifest.edition.revision
    )

    private suspend fun translationLayer(
        locale: String,
        expected: String?,
        networkAvailable: Boolean,
        exactGuestReceipt: Boolean
    ): LayerLookup {
        val exactTransport = source == Source.OFFLINE_RECEIPT ||
            (source == Source.REMOTE && networkAvailable)
        if (exactGuestReceipt && (expected == null || !exactTransport)) {
            return LayerLookup.Unavailable(LayeredReadingTranslation.AccessUnavailable)
        }
        val digest = expected ?: defaultTranslationDigests[locale]
        fun ready(layer: AuthorizedLayer): LayerLookup {
            if (!allows(
                    layer
                )
            ) {
                return LayerLookup.Unavailable(LayeredReadingTranslation.AccessUnavailable)
            }
            if (expected == null) pinDefaultTranslation(layer) else rememberTranslation(layer)
            requestedTranslations.compute(locale) { _, previous ->
                (
                    (previous.orEmpty() - layer.access.manifestSHA256).toList().takeLast(2) +
                        layer.access.manifestSHA256
                    ).toSet()
            }
            return LayerLookup.Ready(layer)
        }
        if (digest?.let(installation::isDenied) == true) {
            return LayerLookup.Unavailable(LayeredReadingTranslation.AccessUnavailable)
        }
        val base = selection.arabic.manifest
        if (recent != null) {
            return selection.translation?.takeIf {
                it.manifest.locale == locale && it.access.manifestSHA256 == digest
            }?.let(::ready) ?: LayerLookup.Unavailable(LayeredReadingTranslation.NotDownloaded)
        }
        val installed = if (exactGuestReceipt && source != Source.OFFLINE_RECEIPT) {
            null
        } else {
            installation.active(base.collectionId, locale, digest)?.takeIf {
                it.arabic.access.manifestSHA256 == referenceDigest &&
                    (!exactGuestReceipt || it.translation?.access?.protectedAccountSubject == null)
            }?.translation
        }
        if (!networkAvailable || source == Source.OFFLINE_RECEIPT) {
            return installed?.let(::ready) ?: LayerLookup.Unavailable(
                if (digest ==
                    null
                ) {
                    LayeredReadingTranslation.Offline
                } else {
                    LayeredReadingTranslation.NotDownloaded
                }
            )
        }
        if (!exactGuestReceipt) translationLayers[digest]?.let { return ready(it) }
        if (installed != null && digest == null) {
            val reauthorized = try {
                installation.reauthorize(
                    base.collectionId,
                    locale,
                    referenceDigest,
                    check = client::check
                )
            } catch (error: IOException) {
                if (!isLayeredNetworkUnavailable(error)) throw error
                return ready(installed)
            }
            return reauthorized?.translation?.let(::ready)
                ?: LayerLookup.Unavailable(LayeredReadingTranslation.AccessUnavailable)
        }
        val result = try {
            client.readingTranslation(referenceDigest, locale, digest)
        } catch (error: IOException) {
            if (installed != null && isLayeredNetworkUnavailable(error)) return ready(installed)
            throw error
        }
        return when (result.status) {
            "ready" -> {
                val layer = requireNotNull(result.translation)
                if (exactGuestReceipt && layer.access.protectedAccountSubject != null) {
                    return LayerLookup.Unavailable(LayeredReadingTranslation.AccessUnavailable)
                }
                require(digest == null || digest == layer.access.manifestSHA256)
                selection.copy(
                    translation = layer,
                    artifactPath = requireNotNull(result.artifactPath)
                )
                    .validate(base.collectionId, locale, appVersion, System.currentTimeMillis())
                ready(layer)
            }
            "accessUnavailable" -> LayerLookup.Unavailable(
                LayeredReadingTranslation.AccessUnavailable
            )
            "unavailable" -> LayerLookup.Unavailable(
                if (expected ==
                    null
                ) {
                    LayeredReadingTranslation.NoEligibleSource
                } else {
                    LayeredReadingTranslation.UnverifiedMapping
                }
            )
            else -> throw IOException("Unknown Reading translation state")
        }
    }

    suspend fun downloadBytes(locale: String?, expected: String?): Long? {
        fun objects(manifest: LayeredManifest) = buildList {
            for (shard in manifest.shards) {
                add(shard.index)
                add(shard.pack)
            }
            manifest.outline.orEmpty().forEach { add(it.`object`) }
            manifest.translatedOutline.orEmpty().forEach { add(it.`object`) }
        }
        val layers = if (locale == null) {
            listOf(selection.arabic)
        } else {
            requireArabicAccess()
            val ready = client.readingTranslation(referenceDigest, locale, expected)
            val layer = ready.translation?.takeIf { ready.status == "ready" } ?: return null
            require(expected == null || layer.access.manifestSHA256 == expected)
            selection.copy(translation = layer, artifactPath = requireNotNull(ready.artifactPath))
                .validate(
                    selection.arabic.manifest.collectionId,
                    locale,
                    appVersion,
                    System.currentTimeMillis()
                )
            requireArabicAccess()
            listOf(selection.arabic, layer)
        }
        return layers.flatMap { objects(it.manifest) }.distinctBy { it.sha256 }
            .sumOf { it.byteSize.toLong() }
    }

    private class NotDownloaded : IOException()

    private suspend fun loadShard(
        shard: LayeredManifest.PassageShard,
        layer: LayeredAccess,
        arabic: Boolean,
        index: List<LayeredIndexEntry>? = null,
        networkAvailable: Boolean = true
    ): CachedShard {
        if (arabic) {
            arabicShards.remove(shard.index.sha256)?.let { cached ->
                arabicShards[shard.index.sha256] = cached
                return cached
            }
        } else {
            translatedShards[shard.index.sha256]?.let { return it }
        }
        val result = if (arabic && index == null && source == Source.REMOTE) {
            coroutineScope {
                val pack = async { artifact(shard.pack, layer) }
                val indexed = LayeredContent.index(artifact(shard.index, layer), shard)
                CachedShard(shard.index.sha256, indexed, pack.await())
            }
        } else {
            val indexed = index ?: LayeredContent.index(
                artifact(shard.index, layer, networkAvailable),
                shard
            )
            CachedShard(shard.index.sha256, indexed, artifact(shard.pack, layer, networkAvailable))
        }
        requireArabicAccess()
        currentCoroutineContext().ensureActive()
        if (installation.isDenied(layer.manifestSHA256) ||
            !layer.allowsReading(System.currentTimeMillis())
        ) {
            throw IOException("Layered access expired")
        }
        if (arabic) {
            if (arabicShards.size == 2) arabicShards.remove(arabicShards.keys.first())
            arabicShards[result.digest] = result
        } else {
            translatedShards[result.digest] = result
            if (translatedShards.size > 2) translatedShards.remove(translatedShards.keys.first())
        }
        return result
    }

    private fun requireArabicAccess() {
        client.requireCurrentAccount()
        if (installedTopic && selection.translation?.let { !allows(it) } == true) {
            throw IOException("Installed topic access expired")
        }
        if (recent != null && (!recentGuestIsCurrent() || !installation.allowsRecent(recent))) {
            throw IOException("Recent reading window expired")
        }
        if (arabicRevoked || installation.isDenied(selection.arabic.access.manifestSHA256) ||
            !selection.arabic.access.allowsReading(System.currentTimeMillis())
        ) {
            throw IOException("Layered access expired")
        }
    }

    private suspend fun artifact(
        receipt: LayeredArtifact,
        layer: LayeredAccess,
        networkAvailable: Boolean = true
    ): ByteArray {
        requireArabicAccess()
        if (!layer.allowsReading(
                System.currentTimeMillis()
            )
        ) {
            throw IOException("Layered access expired")
        }
        if (recent != null) return recent.read(receipt)
        val bytes = try {
            installation.readObject(receipt)
        } catch (_: IOException) {
            if (!networkAvailable || source == Source.OFFLINE_RECEIPT) throw NotDownloaded()
            client.artifact(receipt, selection.arabic.access, layer)
        }
        if (layer.protectedAccountSubject == null) captured?.remember(receipt, bytes)
        return bytes
    }

    private fun hadith(
        passage: LayeredPassage,
        volume: String,
        chapter: String?,
        indexDigest: String,
        target: LayeredPassageLocation?
    ): ReaderHadith {
        val base = selection.arabic.manifest
        val edition = base.edition
        val grades = passage.grades.orEmpty()
        val grade = grades.singleOrNull()
        val claim = AuthenticityClaim(
            kind = if (grade ==
                null
            ) {
                "unverified"
            } else {
                "source_grade"
            },
            normalizedGrade = grade?.grade,
            claimScope = if (grade ==
                null
            ) {
                "none"
            } else {
                "hadith"
            },
            sourceLabel = grade?.label ?: edition.editionId,
            sourceName = grade?.authority ?: edition.publisher,
            sourceUrl =
            grade?.sourceUrl ?: passage.publisherDetails?.sourceUrl ?: edition.sourceUrl,
            verificationMethod = if (grade == null) "unavailable" else "publisher"
        )
        val labels = passage.printedNumbers.joinToString(" / ") { it.label }
        val display =
            if (labels.isEmpty()) base.collectionName else "${base.collectionName} · $labels"
        return ReaderHadith(
            _id = target?.savedHadithId ?: "${base.collectionId}:${passage.canonicalId}",
            provider = "layered",
            canonicalId = passage.canonicalId,
            providerHadithId = passage.canonicalId,
            collectionSlug = base.collectionId,
            volumeId = volume,
            chapterId = passage.chapterId,
            arabicText = passage.text,
            referenceDisplay = display,
            collectionName = base.collectionName,
            chapterName = chapter,
            authenticity = claim,
            arabicManifestDigest = referenceDigest,
            layeredArabicIndexSHA256 = indexDigest,
            layeredArabicEdition = edition,
            layeredLegacyAnchor = target?.legacyAnchor,
            layeredPublisherDetails = passage.publisherDetails,
            layeredGrades = passage.readerGrades(edition.publisher),
            layeredPrimaryNumber = passage.primaryPrintedNumber
        )
    }
}
