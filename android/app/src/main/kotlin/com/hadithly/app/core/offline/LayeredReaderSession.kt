package com.hadithly.app.core.offline

import com.hadithly.app.core.data.AuthenticityClaim
import com.hadithly.app.core.data.CollectionOutlineResult
import com.hadithly.app.core.data.EnglishSearchResult
import com.hadithly.app.core.data.OutlineChapter
import com.hadithly.app.core.data.OutlineVolume
import com.hadithly.app.core.data.ReaderHadith
import com.hadithly.app.core.data.ReaderPageResult
import com.hadithly.app.core.data.ReaderTranslation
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

/** One Reader session pins an Arabic revision. Only a deliberate reopen chooses a newer base. */
internal class LayeredReaderSession(
    private val selection: LayeredSelection,
    private val installation: LayeredInstallation,
    private val client: LayeredContentClient,
    private val appVersion: String,
    private val source: Source = Source.REMOTE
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
    private val titleLoads = Semaphore(4)
    private data class VolumeHeadings(val rows: List<LayeredHeading>, val complete: Boolean)
    private val headings = linkedMapOf<String, VolumeHeadings>()
    private val chapterLists = mutableMapOf<String, List<OutlineChapter>>()
    private val headingLandings = mutableMapOf<String, LayeredPassageLocation>()
    private val arabicShards = linkedMapOf<String, CachedShard>()
    private var translatedShard: CachedShard? = null
    private val translationIndexes = mutableMapOf<String, List<LayeredIndexEntry>>()
    private val reviewedWindows = mutableMapOf<String, ReviewWindow>()
    private var translationLocale = selection.translation?.manifest?.locale

    @Volatile private var translationLayer = selection.translation
    private var checkedTranslation = selection.translation != null
    private var translationResolutionUnavailable = false

    @Volatile private var arabicRevoked = false
    private val hostedSearchDigests = ConcurrentHashMap<String, Set<String>>()

    val deadline: Double get() = selection.arabic.access.expiresAt

    suspend fun availableLocales(): List<String> {
        if (runCatching(client::requireCurrentAccount).isFailure) return emptyList()
        val digest = selection.arabic.access.manifestSHA256
        val collection = selection.arabic.manifest.collectionId
        val locales = mutableSetOf("ar")
        var cursor: String? = null
        try {
            for (pageNumber in 0 until 8) {
                val page = client.localeCoverage(digest, cursor)
                page.items.mapTo(locales) { it.locale }
                if (page.next == null || page.next == cursor) break
                cursor = page.next
            }
        } catch (_: IOException) {
            locales.addAll(installation.activeLocales(collection, digest))
        }
        return locales.sorted()
    }

    suspend fun translationDeadline(locale: String): Double? = mutex.withLock {
        translationLayer?.access?.expiresAt?.takeIf { translationLocale == locale }
    }

    suspend fun refreshAccess(
        locale: String,
        check: CheckLayeredAccess = client::check,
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
        val renderedPack = mutex.withLock {
            translationLayer?.access?.manifestSHA256?.takeIf { translationLocale == locale }
        }
        val pack = renderedPack ?: installedPack
        if (!recheckAccess(locale, pack, check, onDenial)) return
        if (installedPack != null &&
            installedPack != pack
        ) {
            if (!recheckAccess(locale, installedPack, check, onDenial)) return
        }
        val shown = hostedSearchDigests[locale].orEmpty()
        if (shown.isNotEmpty()) {
            val available = try {
                hostedSearchIndexes(locale).map { it.access.manifestSHA256 }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (error: Exception) {
                if (isLayeredNetworkUnavailable(error)) return
                requireArabicAccess()
                emptyList()
            }
            if (!available.containsAll(shown)) {
                hostedSearchDigests.remove(locale)
                onDenial(Denial.SEARCH_TRANSLATION)
            }
        }
    }

    private suspend fun recheckAccess(
        locale: String,
        pack: String?,
        check: CheckLayeredAccess,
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
            val rendered = translationLayer
            val renderedDenied = rendered?.manifest?.locale == locale &&
                rendered.access.manifestSHA256 == denied
            val denial = when {
                !arabicAllowed -> Denial.ARABIC
                renderedDenied -> Denial.TRANSLATION
                else -> Denial.SEARCH_TRANSLATION
            }
            onDenial(denial)
            withContext(NonCancellable) {
                mutex.withLock {
                    if (!arabicAllowed) {
                        revokeArabic()
                    } else if (translationLayer?.access?.manifestSHA256 == denied) {
                        translationLayer = null
                        translatedShard = null
                        translationIndexes.clear()
                    }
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
        translatedShard = null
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
                        }.toDouble()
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
                ?: client.contents(selection.arabic.access.manifestSHA256, index)
                ?: throw IOException("Missing layered Contents shard")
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

    suspend fun searchCoverage(locale: String, translationDigest: String? = null): List<String> {
        if (runCatching(::requireArabicAccess).isFailure) return emptyList()
        val coverage = installation.searchCoverage(
            selection.arabic.manifest.collectionId,
            selection.arabic.access.manifestSHA256,
            locale,
            translationDigest
        )
        return coverage.takeIf { runCatching(::requireArabicAccess).isSuccess }.orEmpty()
    }

    data class SearchCoverage(
        val downloaded: List<String>,
        val online: List<String>,
        val onlineUnavailable: Boolean = false
    ) {
        val hasNoIndexes: Boolean
            get() = !onlineUnavailable && downloaded.isEmpty() && online.isEmpty()
    }

    suspend fun combinedSearchCoverage(locale: String): SearchCoverage {
        val downloaded = searchCoverage(locale)
        if (locale in downloaded &&
            "ar" in downloaded
        ) {
            return SearchCoverage(downloaded, emptyList())
        }
        val sources = try {
            hostedSearchIndexes(locale)
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            null
        }
        return SearchCoverage(
            downloaded,
            sources.orEmpty().map { it.locale }.filterNot(downloaded::contains),
            onlineUnavailable = sources == null
        )
    }

    private suspend fun hostedSearchIndexes(locale: String, translationDigest: String? = null): List<LayeredHostedSearch> {
        requireArabicAccess()
        val rendered = translationLayer
        val exact = translationDigest ?: rendered?.takeIf { it.manifest.locale == locale }?.access?.manifestSHA256
        val rows = client.searchIndexes(selection.arabic.access, exact, locale)
        requireArabicAccess()
        return rows.filter {
            !installation.isDenied(it.access.manifestSHA256) &&
                (translationDigest == null || it.locale == locale && it.index.manifestSHA256 == translationDigest)
        }
    }

    suspend fun search(
        text: String,
        locale: String,
        referencesOnly: Boolean = false,
        translationDigest: String? = null
    ): List<EnglishSearchResult> {
        val limit = if (referencesOnly) 2 else 25
        requireArabicAccess()
        if (text.toByteArray().size > LayeredSearchIndex.MAX_QUERY_BYTES) return emptyList()
        val base = selection.arabic
        val collection = base.manifest.collectionId
        val installedLocales = searchCoverage(locale, translationDigest)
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
                translationDigest
            )
        }
        val hosted = mutableListOf<EnglishSearchResult>()
        if (locale !in installedLocales || translationDigest == null && "ar" !in installedLocales) {
            val sources = try {
                hostedSearchIndexes(locale, translationDigest)
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (error: Exception) {
                if (installedLocales.isEmpty()) throw error
                requireArabicAccess()
                return local.filter { it.searchDigest?.let(installation::isDenied) == false }
            }
            if (translationDigest != null && sources.isEmpty()) throw IOException("Selected translation index unavailable")
            for (edition in sources.asReversed()) {
                if (edition.locale in installedLocales) continue
                val entries = try {
                    installation.hostedSearch(
                        edition,
                        base.access,
                        text,
                        limit,
                        referencesOnly,
                        client::artifact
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

    suspend fun printedReference(number: String, locale: String): LayeredPassageLocation? {
        val edition = if (locale == "ar") null else mutex.withLock {
            translationLayer(locale, requireKnownEdition = true)
        }
        if (edition != null) {
            val digest = edition.access.manifestSHA256
            val translated = search(number, locale, referencesOnly = true, translationDigest = digest)
            if (translationLayer?.access?.manifestSHA256 != digest) return null
            if (translated.isNotEmpty()) {
                return translated.singleOrNull()?.let { searchLocation(it, locale) }
                    ?.takeIf { translationLayer?.access?.manifestSHA256 == digest }
            }
            return search(number, "ar", referencesOnly = true).singleOrNull()?.let { searchLocation(it, "ar") }
                ?.takeIf { translationLayer?.access?.manifestSHA256 == digest }
        }
        return search(number, "ar", referencesOnly = true).singleOrNull()?.let { searchLocation(it, "ar") }
    }

    suspend fun searchLocation(hit: EnglishSearchResult, locale: String): LayeredPassageLocation? {
        val digest = hit.searchDigest ?: return null
        if ((hit.searchDeadline ?: 0.0) <= System.currentTimeMillis() ||
            installation.isDenied(digest)
        ) {
            return null
        }
        if (runCatching(::requireArabicAccess).isFailure) return null
        val target = hit.layeredLocation
        if (target == null) {
            return try {
                val authorized = hostedSearchIndexes(locale).any {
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

    suspend fun location(
        target: Map<String, String>,
        volumeHint: String? = null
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
        val position = cachedPosition ?: try {
            client.locate(selection.arabic.access.manifestSHA256, target)
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (error: IOException) {
            if (!isLayeredNetworkUnavailable(error)) throw error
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
                    val sections = if (firstHeadings.any { it.id == headingId }) {
                        firstHeadings
                    } else {
                        volumeHeadings(volume, expand = true)
                    }
                    val chapter = sections.firstOrNull { it.id == headingId }?.title
                    val identity = target?.takeIf { it.savedHadithId != null }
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
                        hasMore = number < count,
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
        withContext(Dispatchers.IO) {
            mutex.withLock {
                val volume = hadith.volumeId ?: return@withLock null
                val arabicIndex = hadith.layeredArabicIndexSHA256 ?: return@withLock null
                if (locale == "ar") return@withLock null
                requireArabicAccess()
                val layer = translationLayer(locale) ?: return@withLock null
                if (installation.isDenied(layer.access.manifestSHA256) ||
                    !layer.access.allowsReading(System.currentTimeMillis())
                ) {
                    return@withLock null
                }
                for (shard in layer.manifest.shards) {
                    if (shard.volumeId != volume || shard.arabicIndexSHA256 != arabicIndex) continue
                    val index = translationIndexes[shard.index.sha256] ?: run {
                        val loaded = LayeredContent.index(
                            artifact(shard.index, layer.access),
                            shard
                        )
                        if (translationIndexes.size == 4) translationIndexes.clear()
                        translationIndexes[shard.index.sha256] = loaded
                        loaded
                    }
                    val row = index.indexOfFirst { it.canonicalId == hadith.canonicalId }
                    if (row < 0) continue
                    val content = loadShard(shard, layer.access, arabic = false, index)
                    val passage = LayeredContent.passage(
                        content.bytes,
                        index[row],
                        row == index.lastIndex,
                        false
                    )
                    requireArabicAccess()
                    if (installation.isDenied(layer.access.manifestSHA256) ||
                        !layer.access.allowsReading(System.currentTimeMillis())
                    ) {
                        return@withLock null
                    }
                    val edition = layer.manifest.edition
                    val editionRevision = "${edition.editionId}:${edition.revision}"
                    val attribution =
                        "${edition.publisher} ${edition.editionId} · ${edition.revision}"
                    return@withLock ReaderTranslation(
                        translationId = "$editionRevision:${passage.sourceRecordId}",
                        translation = passage.text,
                        source = "official",
                        sourceLabel = attribution,
                        sourceReferenceUrl =
                        passage.publisherDetails?.sourceUrl ?: edition.sourceUrl,
                        cached = true,
                        layeredPublisherDetails = passage.publisherDetails
                    )
                }
                null
            }
        }

    private suspend fun translationLayer(locale: String, requireKnownEdition: Boolean = false): AuthorizedLayer? {
        if (checkedTranslation && translationLocale == locale &&
            (!requireKnownEdition || !translationResolutionUnavailable)
        ) {
            return translationLayer
        }
        var resolutionError: IOException? = null
        val base = selection.arabic.manifest
        val installed = installation.active(base.collectionId, locale)
        val selected = try {
            val active = if (installed?.arabicContentSHA256 == selection.arabicContentSHA256 &&
                installed.translation != null
            ) {
                installation.reauthorize(
                    base.collectionId,
                    locale,
                    expectedArabic = selection.arabic.access.manifestSHA256,
                    check = client::check
                )
            } else {
                client.selection(base.collectionId, locale, selection.arabicContentSHA256)?.also {
                    it.validate(base.collectionId, locale, appVersion, System.currentTimeMillis())
                }
            }
            active?.translation
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (error: IOException) {
            if (!isLayeredNetworkUnavailable(error)) throw error
            val retained = installation.active(base.collectionId, locale)?.takeIf {
                it.arabic.access.manifestSHA256 == selection.arabic.access.manifestSHA256
            }?.translation
            if (retained == null) resolutionError = error
            retained
        }
        checkedTranslation = true
        translationResolutionUnavailable = resolutionError != null
        translationLocale = locale
        translationLayer = selected
        translationIndexes.clear()
        translatedShard = null
        if (requireKnownEdition && resolutionError != null) throw resolutionError
        return selected
    }

    private suspend fun loadShard(
        shard: LayeredManifest.PassageShard,
        layer: LayeredAccess,
        arabic: Boolean,
        index: List<LayeredIndexEntry>? = null
    ): CachedShard {
        if (arabic) {
            arabicShards.remove(shard.index.sha256)?.let { cached ->
                arabicShards[shard.index.sha256] = cached
                return cached
            }
        } else {
            translatedShard?.takeIf { it.digest == shard.index.sha256 }?.let { return it }
        }
        val result = if (arabic && index == null && source == Source.REMOTE) {
            coroutineScope {
                val pack = async { artifact(shard.pack, layer) }
                val indexed = LayeredContent.index(artifact(shard.index, layer), shard)
                CachedShard(shard.index.sha256, indexed, pack.await())
            }
        } else {
            val indexed = index ?: LayeredContent.index(artifact(shard.index, layer), shard)
            CachedShard(shard.index.sha256, indexed, artifact(shard.pack, layer))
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
            translatedShard = result
        }
        return result
    }

    private fun requireArabicAccess() {
        client.requireCurrentAccount()
        if (arabicRevoked || installation.isDenied(selection.arabic.access.manifestSHA256) ||
            !selection.arabic.access.allowsReading(System.currentTimeMillis())
        ) {
            throw IOException("Layered access expired")
        }
    }

    private suspend fun artifact(receipt: LayeredArtifact, layer: LayeredAccess): ByteArray {
        requireArabicAccess()
        if (!layer.allowsReading(
                System.currentTimeMillis()
            )
        ) {
            throw IOException("Layered access expired")
        }
        return try {
            installation.readObject(receipt)
        } catch (_: IOException) {
            client.artifact(receipt, selection.arabic.access, layer)
        }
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
            layeredArabicIndexSHA256 = indexDigest,
            layeredArabicEdition = edition,
            layeredLegacyAnchor = target?.legacyAnchor,
            layeredPublisherDetails = passage.publisherDetails,
            layeredGrades = grades
        )
    }
}
