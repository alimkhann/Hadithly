package com.hadithly.app.core.offline

import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteDatabaseCorruptException
import com.hadithly.app.core.data.EnglishSearchResult
import com.hadithly.app.core.data.ReadingPositionAnchor
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.security.MessageDigest
import java.util.concurrent.ConcurrentHashMap
import kotlin.coroutines.coroutineContext
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import okio.buffer
import okio.source

@Serializable
internal data class LayeredInstalledAccess(
    val arabic: LayeredAccess,
    val translation: LayeredAccess? = null
)

internal typealias FetchLayeredArtifact =
    suspend (receipt: LayeredArtifact, arabic: LayeredAccess, layer: LayeredAccess) -> ByteArray
internal typealias CheckLayeredAccess = suspend (String, String?) -> LayeredInstalledAccess?

/** Stores immutable objects separately from atomic, per-collection authorization records. */
internal class LayeredInstallation(
    private val root: File,
    private val appVersion: String,
    private val availableBytes: (File) -> Long? = { it.usableSpace },
    private val now: () -> Long = System::currentTimeMillis
) {
    private val objects = File(root, "objects")
    private val changes = Mutex()
    private val recordWrites = Mutex()
    private val installedSearch = Mutex()
    private val hostedSearchLock = Mutex()
    private val deniedDigests = ConcurrentHashMap.newKeySet<String>()

    private class SearchLayerWithdrawn : IOException("Installed search authorization withdrawn")

    private class StaleSearchIndex(val layer: AuthorizedLayer) :
        IOException("Installed search migration required")

    fun isDenied(digest: String): Boolean = digest in deniedDigests

    fun markDenied(digest: String) {
        deniedDigests.add(digest)
    }

    @Serializable
    private data class Edition(
        val arabic: AuthorizedLayer,
        val arabicContentSHA256: String,
        val translations: Map<String, AuthorizedLayer>
    ) {
        fun selection(locale: String?, now: Long): LayeredSelection? {
            if (!arabic.access.allowsReading(now)) return null
            val translation = translations[locale]?.takeIf { it.access.allowsReading(now) }
            return LayeredSelection(arabic, arabicContentSHA256, translation, "/content/layered/")
        }
    }

    @Serializable
    private data class Releases(val active: Edition?, val previous: Edition? = null)

    suspend fun active(collection: String, locale: String?): LayeredSelection? =
        withContext(Dispatchers.IO) {
            recordWrites.withLock {
                readableSelection(read(collection)?.active, locale)?.also {
                    it.validate(collection, locale, appVersion, now())
                }
            }
        }

    private fun searchSelection(
        collection: String,
        arabicDigest: String,
        locale: String
    ): LayeredSelection? {
        val edition = read(collection)?.active
        pruneSearch(collection, edition)
        val selected = readableSelection(edition, locale) ?: return null
        if (selected.arabic.access.manifestSHA256 != arabicDigest) return null
        selected.validate(collection, locale, appVersion, now())
        return selected
    }

    private fun readableSelection(edition: Edition?, locale: String?): LayeredSelection? {
        val selected = edition?.selection(locale, now()) ?: return null
        if (selected.arabic.access.manifestSHA256 in deniedDigests) return null
        return selected.copy(
            translation = selected.translation?.takeUnless {
                it.access.manifestSHA256 in deniedDigests
            }
        )
    }

    suspend fun searchCoverage(
        collection: String,
        arabicDigest: String,
        locale: String,
        translationDigest: String? = null
    ): List<String> = withContext(Dispatchers.IO) {
        recordWrites.withLock {
            val selection =
                searchSelection(collection, arabicDigest, locale) ?: return@withLock emptyList()
            val translated = selection.translation?.takeUnless { isDenied(it.access.manifestSHA256) }
            if (translationDigest != null) {
                val matching = translated?.takeIf { it.access.manifestSHA256 == translationDigest }
                return@withLock listOfNotNull(matching?.manifest?.locale)
            }
            listOfNotNull(selection.arabic.manifest.locale, translated?.manifest?.locale)
        }
    }

    suspend fun canOpenSearchResult(
        collection: String,
        arabicDigest: String,
        locale: String,
        source: String
    ): Boolean = withContext(Dispatchers.IO) {
        recordWrites.withLock {
            val selected =
                searchSelection(collection, arabicDigest, locale) ?: return@withLock false
            source == arabicDigest || source == selected.translation?.access?.manifestSHA256
        }
    }

    suspend fun search(
        collection: String,
        arabicDigest: String,
        locale: String,
        text: String,
        limit: Int,
        referencesOnly: Boolean = false,
        translationDigest: String? = null
    ): List<EnglishSearchResult> = withContext(Dispatchers.IO) {
        if (text.toByteArray().size > LayeredSearchIndex.MAX_QUERY_BYTES) {
            return@withContext emptyList()
        }
        installedSearch.withLock searchLock@{
            var retriedCorruption = false
            repeat(3) {
                val missing = recordWrites.withLock {
                    val selection = searchSelection(collection, arabicDigest, locale)
                        ?: throw IOException("Collection is not installed")
                    if (translationDigest != null && selection.translation?.access?.manifestSHA256 != translationDigest) {
                        throw IOException("Selected translation index is no longer installed")
                    }
                    val layers = listOfNotNull(selection.arabic, selection.translation)
                    val unavailable = layers.filterNot { searchFile(it).isFile }
                    if (unavailable.isNotEmpty()) {
                        for (layer in layers - unavailable.toSet()) {
                            searchFile(layer).setLastModified(now())
                        }
                        return@withLock unavailable
                    }
                    try {
                        return@searchLock search(selection, collection, text, limit, referencesOnly, translationDigest == null)
                    } catch (error: StaleSearchIndex) {
                        if (!SQLiteDatabase.deleteDatabase(searchFile(error.layer))) throw error
                        listOf(error.layer)
                    } catch (error: SQLiteDatabaseCorruptException) {
                        if (retriedCorruption) throw error
                        retriedCorruption = true
                        layers.forEach { SQLiteDatabase.deleteDatabase(searchFile(it)) }
                        layers
                    }
                }
                for (layer in missing) {
                    buildSearchIndex(layer, collection, arabicDigest, locale)
                }
            }
            throw IOException("Installed search database unavailable")
        }
    }

    private suspend fun search(
        selection: LayeredSelection,
        collection: String,
        text: String,
        limit: Int,
        referencesOnly: Boolean,
        includeArabic: Boolean
    ): List<EnglishSearchResult> {
        val base = selection.arabic
        val results = mutableListOf<EnglishSearchResult>()
        val seen = mutableSetOf<String>()
        openSearchIndex(base).use { arabic ->
            fun append(hits: List<LayeredSearchIndex.Hit>, layer: AuthorizedLayer) {
                for (hit in hits) {
                    if (results.size == limit) break
                    if (hit.id in seen) continue
                    val inArabic = layer.manifest.kind == "base"
                    val target = if (inArabic) hit else arabic.location(hit.id) ?: continue
                    val shard = base.manifest.shards.getOrNull(target.shard) ?: continue
                    if (target.row !in 0 until shard.count) continue
                    val location = LayeredPassageLocation(
                        target.id,
                        target.shard,
                        target.row,
                        shard.index.sha256,
                        shard.volumeId
                    )
                    val reference = hit.reference.ifEmpty { base.manifest.collectionName }
                    val deadline = minOf(base.access.expiresAt, layer.access.expiresAt)
                    results.add(
                        EnglishSearchResult(
                            hadithId = hit.id,
                            canonicalId = hit.id,
                            collectionSlug = collection,
                            providerHadithId = hit.id,
                            referenceDisplay = reference,
                            snippet = hit.snippet,
                            layeredLocation = location,
                            searchSource = layer.manifest.edition.publisher,
                            searchDigest = layer.access.manifestSHA256,
                            searchDeadline = deadline
                        )
                    )
                    seen.add(hit.id)
                }
            }
            val translation = selection.translation
            translation?.let(::openSearchIndex).use { translated ->
                if (translated != null && translation != null) {
                    append(translated.exact(text, limit, referencesOnly), translation)
                }
                if (includeArabic && results.size < limit) append(arabic.exact(text, limit, referencesOnly), base)
                if (!referencesOnly && results.isEmpty()) {
                    if (translated != null && translation != null) {
                        append(translated.lexical(text, limit), translation)
                    }
                    if (includeArabic && results.size < limit) append(arabic.lexical(text, limit), base)
                }
            }
        }
        coroutineContext.ensureActive()
        val checkedAt = now()
        if (!base.access.allowsReading(checkedAt)) {
            throw IOException("Collection authorization expired")
        }
        return results.filter {
            (it.searchDeadline ?: 0.0) > checkedAt &&
                it.searchDigest?.let(::isDenied) == false
        }
    }

    suspend fun hostedSearch(
        edition: LayeredHostedSearch,
        arabic: LayeredAccess,
        text: String,
        limit: Int,
        referencesOnly: Boolean = false,
        fetch: FetchLayeredArtifact
    ): List<Pair<String, String>> = withContext(Dispatchers.IO) {
        hostedSearchLock.withLock {
            val descriptor = edition.index
            descriptor.validate()
            val directory = File(searchRoot, "_hosted")
            if (!directory.mkdirs() &&
                !directory.isDirectory
            ) {
                throw IOException("Search cache unavailable")
            }
            val file = File(directory, "${descriptor.indexSHA256}.sqlite")
            repeat(2) { attempt ->
                if (!verifiedHostedIndex(file, descriptor)) {
                    val staging = Files.createTempFile(directory.toPath(), "search-", ".partial")
                    try {
                        val digest = MessageDigest.getInstance("SHA-256")
                        Files.newOutputStream(staging).use { writer ->
                            for (chunk in descriptor.chunks) {
                                coroutineContext.ensureActive()
                                if (isDenied(edition.access.manifestSHA256) ||
                                    !edition.access.allowsReading(now())
                                ) {
                                    throw IOException("Layered access expired")
                                }
                                val data = fetch(chunk, arabic, edition.access)
                                chunk.verify(data)
                                writer.write(data)
                                digest.update(data)
                            }
                        }
                        if (digest.digest().joinToString("") { "%02x".format(it) } !=
                            descriptor.indexSHA256
                        ) {
                            throw IOException("Invalid hosted search digest")
                        }
                        Files.move(
                            staging,
                            file.toPath(),
                            StandardCopyOption.ATOMIC_MOVE,
                            StandardCopyOption.REPLACE_EXISTING
                        )
                    } finally {
                        Files.deleteIfExists(staging)
                    }
                }
                coroutineContext.ensureActive()
                if (isDenied(edition.access.manifestSHA256) ||
                    !edition.access.allowsReading(now())
                ) {
                    throw IOException("Layered access expired")
                }
                file.setLastModified(now())
                trimSearchCache()
                try {
                    return@withLock LayeredSearchIndex(file).use {
                        it.portableMatches(text, edition.locale, limit, referencesOnly)
                    }
                } catch (error: SQLiteDatabaseCorruptException) {
                    if (attempt != 0) throw error
                    SQLiteDatabase.deleteDatabase(file)
                }
            }
            throw IOException("Hosted search database unavailable")
        }
    }

    private fun verifiedHostedIndex(file: File, descriptor: LayeredHostedSearch.Index): Boolean {
        if (file.length() != descriptor.byteSize.toLong()) return false
        val digest = MessageDigest.getInstance("SHA-256")
        var size = 0
        file.inputStream().use { reader ->
            val buffer = ByteArray(128 * 1024)
            var read = reader.read(buffer)
            while (read > 0) {
                size += read
                if (size > descriptor.byteSize) return false
                digest.update(buffer, 0, read)
                read = reader.read(buffer)
            }
        }
        return size == descriptor.byteSize &&
            digest.digest().joinToString("") { "%02x".format(it) } == descriptor.indexSHA256
    }

    private val searchRoot: File get() = File(root, "search-v1")

    private fun searchFile(layer: AuthorizedLayer): File = File(
        File(searchRoot, layer.manifest.collectionId),
        "${layer.access.manifestSHA256}.sqlite"
    )

    private suspend fun buildSearchIndex(
        layer: AuthorizedLayer,
        collection: String,
        arabicDigest: String,
        locale: String
    ) {
        val file = searchFile(layer)
        if (file.isFile) {
            file.setLastModified(now())
            return
        }
        searchRoot.mkdirs()
        trimSearchCache()
        val temporary = File.createTempFile("installed-", ".partial", searchRoot)
        val digest = layer.access.manifestSHA256
        try {
            LayeredSearchIndex(temporary, create = true).use { database ->
                database.build(layer.manifest) { receipt ->
                    if (isDenied(arabicDigest) || isDenied(digest)) {
                        throw SearchLayerWithdrawn()
                    }
                    requireNotNull(stored(receipt))
                }
            }
            recordWrites.withLock {
                coroutineContext.ensureActive()
                val current = searchSelection(collection, arabicDigest, locale)
                    ?: throw IOException("Collection is not installed")
                val activeTranslation = current.translation?.access?.manifestSHA256
                if (digest == arabicDigest || digest == activeTranslation) {
                    requireNotNull(file.parentFile).mkdirs()
                    Files.move(
                        temporary.toPath(),
                        file.toPath(),
                        StandardCopyOption.ATOMIC_MOVE,
                        StandardCopyOption.REPLACE_EXISTING
                    )
                    trimSearchCache()
                }
            }
        } catch (error: SearchLayerWithdrawn) {
            if (digest == arabicDigest || isDenied(arabicDigest)) throw error
        } finally {
            SQLiteDatabase.deleteDatabase(temporary)
        }
    }

    private fun openSearchIndex(layer: AuthorizedLayer): LayeredSearchIndex {
        val file = searchFile(layer)
        file.setLastModified(now())
        val index = LayeredSearchIndex(file)
        try {
            if (!index.supportsPrintedReferences) throw StaleSearchIndex(layer)
            return index
        } catch (error: Exception) {
            index.close()
            throw error
        }
    }

    private fun pruneSearch(collection: String, active: Edition?) {
        val checkedAt = now()
        val keep = mutableSetOf<String>()
        if (active != null && active.arabic.access.allowsReading(checkedAt) &&
            active.arabic.access.manifestSHA256 !in deniedDigests
        ) {
            keep.add("${active.arabic.access.manifestSHA256}.sqlite")
            for (layer in active.translations.values) {
                if (layer.access.allowsReading(checkedAt) &&
                    layer.access.manifestSHA256 !in deniedDigests
                ) {
                    keep.add("${layer.access.manifestSHA256}.sqlite")
                }
            }
        }
        for (file in File(searchRoot, collection).listFiles().orEmpty()) {
            if (file.name !in keep) SQLiteDatabase.deleteDatabase(file)
        }
    }

    private fun trimSearchCache() {
        val partialDeadline = now() - 15 * 60 * 1000
        val files = searchRoot.walkTopDown().filter { file ->
            if (file.isFile && file.extension == "partial" &&
                file.lastModified() < partialDeadline
            ) {
                if (file.name.startsWith("installed-")) {
                    SQLiteDatabase.deleteDatabase(file)
                } else {
                    file.delete()
                }
            }
            file.isFile && file.extension == "sqlite"
        }.toList()
        var size = files.sumOf { it.length() }
        for (file in files.sortedBy { it.lastModified() }) {
            if (size <= 96L * 1024 * 1024) break
            val bytes = file.length()
            if (SQLiteDatabase.deleteDatabase(file)) size -= bytes
        }
    }

    /** Uncommitted objects may be reused on retry. Offline reading requires a committed receipt. */
    suspend fun install(
        selection: LayeredSelection,
        locale: String?,
        fetch: FetchLayeredArtifact,
        check: CheckLayeredAccess,
        reviews: (suspend (String, String?) -> LayeredReviewPage?)? = null,
        report: suspend (OfflineCollectionStatus) -> Unit = {}
    ) = withContext(Dispatchers.IO) {
        val collection = selection.arabic.manifest.collectionId
        selection.validate(collection, locale, appVersion, now())
        if (!changes.tryLock()) throw IOException("Another layered installation is running")
        try {
            if (!objects.mkdirs() &&
                !objects.isDirectory
            ) {
                throw IOException("Missing corpus installation directory")
            }
            val current = read(collection)
            val base = selection.arabic
            val missingArabic = missingObjects(base.manifest)
            val outline = base.manifest.outline.orEmpty()
            val digest = selection.arabicContentSHA256
            val needsArabic =
                missingArabic.isNotEmpty() || current?.active?.arabicContentSHA256 != digest ||
                    outline.indices.any { readContents(digest, it) == null }
            val pending = missingArabic.toMutableSet()
            selection.translation?.let { pending.addAll(missingObjects(it.manifest)) }
            val need = pending.sumOf { it.byteSize.toLong() }
            val available = availableBytes(root)
            if (available != null && available < need + 8 * 1024 * 1024) {
                throw IOException("Insufficient space for layered installation")
            }

            var received = 0L
            suspend fun verifyProgress(receipt: LayeredArtifact) {
                if (pending.remove(receipt)) {
                    received += receipt.byteSize
                    report(OfflineCollectionStatus.Downloading(received.toDouble() / need))
                }
            }
            if (need > 0) report(OfflineCollectionStatus.Downloading(0.0))

            if (needsArabic) {
                val headings = outline.map { shard ->
                    val bytes = ensureObject(shard.`object`, base.access, base.access, fetch)
                    val decoded = LayeredContent.headings(bytes, shard)
                    verifyProgress(shard.`object`)
                    decoded
                }
                val summaries = mutableMapOf<String, MutableMap<String, LayeredHeadingSummary>>()
                for ((index, shard) in base.manifest.shards.withIndex()) {
                    val rows =
                        verifyShard(shard, base.access, base.access, true, fetch, ::verifyProgress)
                    val counts = summaries.getOrPut(shard.volumeId) { mutableMapOf() }
                    for ((row, passage) in rows.withIndex()) {
                        val first = LayeredHeadingSummary.Position(passage.canonicalId, index, row)
                        for (id in listOfNotNull(passage.bookId, passage.chapterId)) {
                            counts.getOrPut(id) { LayeredHeadingSummary(id, 0, first) }.count++
                        }
                    }
                }
                for ((index, shard) in outline.withIndex()) {
                    val counts = summaries[shard.volumeId].orEmpty()
                    val records = headings[index].mapNotNull { counts[it.id] }
                    val bytes = LayeredContent.json.encodeToString(records).encodeToByteArray()
                    atomicWrite(File(objects, contentsName(digest, index)), bytes)
                }
            }
            selection.translation?.let { translation ->
                for (shard in translation.manifest.shards) {
                    verifyShard(
                        shard,
                        base.access,
                        translation.access,
                        false,
                        fetch,
                        ::verifyProgress
                    )
                }
            }

            report(OfflineCollectionStatus.Verifying)
            if (reviews != null) cacheReviewedAliases(base, reviews)
            ensureActive()
            val access =
                check(base.access.manifestSHA256, selection.translation?.access?.manifestSHA256)
            ensureActive()
            recordWrites.withLock {
                val latest = read(collection)
                val edition = access?.let { confirmed(selection, it, latest?.active) }
                    ?: throw IOException("Layered delivery grant denied")
                val oldPack = latest?.active?.translations?.get(locale)?.access?.manifestSHA256
                val replacedPack =
                    oldPack != null && selection.translation?.access?.manifestSHA256 != oldPack
                val replacedArabic = latest?.active?.arabic?.access?.manifestSHA256 !=
                    edition.arabic.access.manifestSHA256
                val previous = if (replacedArabic || replacedPack) {
                    latest?.active ?: latest?.previous
                } else {
                    latest?.previous
                }
                write(Releases(edition, previous), collection)
            }
            runCatching { pruneObjects(emptySet()) }
        } finally {
            changes.unlock()
        }
    }

    /** Discard successful denials. Transport failures leave the existing deadline in force. */
    suspend fun reauthorize(
        collection: String,
        locale: String?,
        expectedArabic: String? = null,
        check: CheckLayeredAccess
    ): LayeredSelection? = withContext(Dispatchers.IO) {
        val pinned = read(collection)?.active ?: return@withContext null
        val base = pinned.arabic
        if (expectedArabic != null &&
            expectedArabic != base.access.manifestSHA256
        ) {
            return@withContext null
        }
        val translation = pinned.translations[locale]
        val access = check(base.access.manifestSHA256, translation?.access?.manifestSHA256)
        ensureActive()
        recordAuthorization(
            collection,
            locale,
            base.access.manifestSHA256,
            translation?.access?.manifestSHA256,
            access
        )
    }

    suspend fun recordAuthorization(
        collection: String,
        locale: String?,
        arabicDigest: String,
        translationDigest: String?,
        access: LayeredInstalledAccess?
    ): LayeredSelection? = withContext(Dispatchers.IO) {
        recordWrites.withLock {
            val checkedAt = now()
            val refreshedArabic = access?.arabic?.takeIf {
                it.manifestSHA256 == arabicDigest && it.allowsReading(checkedAt) &&
                    arabicDigest !in deniedDigests
            }
            if (refreshedArabic == null) deniedDigests.add(arabicDigest)
            val refreshedTranslation = if (refreshedArabic != null && translationDigest != null) {
                val refreshed = access.translation?.takeIf {
                    it.manifestSHA256 == translationDigest && it.allowsReading(checkedAt) &&
                        translationDigest !in deniedDigests
                }
                if (refreshed == null) deniedDigests.add(translationDigest)
                refreshed
            } else {
                null
            }
            val current = read(collection) ?: return@withLock null

            fun renewed(edition: Edition?): Edition? {
                if (edition == null) return null
                val sameArabic = edition.arabic.access.manifestSHA256 == arabicDigest
                if (sameArabic && refreshedArabic == null) return null
                val translations = edition.translations.toMutableMap()
                val translation = translations[locale]
                if (refreshedArabic != null && locale != null && translation != null &&
                    translation.access.manifestSHA256 == translationDigest
                ) {
                    if (refreshedTranslation == null) {
                        translations.remove(locale)
                    } else {
                        translations[locale] = translation.copy(access = refreshedTranslation)
                    }
                }
                return edition.copy(
                    arabic = edition.arabic.copy(
                        access = refreshedArabic?.takeIf { sameArabic } ?: edition.arabic.access
                    ),
                    translations = translations
                )
            }

            val active = renewed(current.active)
            val previous = renewed(current.previous)
            if (refreshedArabic == null ||
                translationDigest != null && refreshedTranslation == null
            ) {
                pruneSearch(collection, active)
            }
            if (active == null &&
                previous == null
            ) {
                Files.deleteIfExists(recordFile(collection).toPath())
            } else {
                write(Releases(active, previous), collection)
            }
            active?.takeIf { it.arabic.access.manifestSHA256 == arabicDigest }
                ?.selection(locale, checkedAt)
        }
    }

    suspend fun rollback(collection: String, locale: String?, check: CheckLayeredAccess): Boolean =
        withContext(Dispatchers.IO) {
            if (!changes.tryLock()) throw IOException("Another layered installation is running")
            try {
                val saved = read(collection) ?: return@withContext false
                val previous = saved.previous ?: return@withContext false
                val selection = previous.selection(locale, now()) ?: return@withContext false
                selection.validate(collection, locale, appVersion, now())
                val manifests =
                    listOfNotNull(selection.arabic.manifest, selection.translation?.manifest)
                if (manifests.any { missingObjects(it).isNotEmpty() }) return@withContext false
                val access = check(
                    selection.arabic.access.manifestSHA256,
                    selection.translation?.access?.manifestSHA256
                ) ?: return@withContext false
                ensureActive()
                recordWrites.withLock {
                    val latest = read(collection) ?: return@withLock false
                    val prior = latest.previous?.selection(locale, now()) ?: return@withLock false
                    val sameArabic =
                        prior.arabic.access.manifestSHA256 == selection.arabic.access.manifestSHA256
                    if (!sameArabic ||
                        prior.translation?.access?.manifestSHA256 !=
                        selection.translation?.access?.manifestSHA256
                    ) {
                        return@withLock false
                    }
                    val restored =
                        confirmed(prior, access, latest.previous) ?: return@withLock false
                    write(Releases(restored, latest.active), collection)
                    true
                }
            } finally {
                changes.unlock()
            }
        }

    suspend fun retainedCollections(): List<Pair<String, String>> = withContext(Dispatchers.IO) {
        root.listFiles().orEmpty().mapNotNull { file ->
            val slug = file.nameWithoutExtension
            if (file.extension != "json" || !LayeredContent.isId(slug)) return@mapNotNull null
            val releases = runCatching { read(slug) }.getOrNull() ?: return@mapNotNull null
            val available = listOfNotNull(releases.active, releases.previous).firstOrNull {
                it.arabic.access.allowsReading(now())
            } ?: return@mapNotNull null
            slug to available.arabic.manifest.collectionName
        }.sortedBy { it.first }
    }

    suspend fun hasPrevious(collection: String): Boolean = withContext(Dispatchers.IO) {
        read(collection)?.previous?.arabic?.access?.allowsReading(now()) == true
    }

    suspend fun remove(collection: String): Unit = withContext(Dispatchers.IO) {
        if (!changes.tryLock()) throw IOException("Another layered installation is running")
        try {
            val existing = recordWrites.withLock {
                val saved = read(collection) ?: return@withLock null
                Files.deleteIfExists(recordFile(collection).toPath())
                pruneSearch(collection, null)
                saved
            } ?: return@withContext
            runCatching { pruneObjects(digests(existing.active) + digests(existing.previous)) }
        } finally {
            changes.unlock()
        }
    }

    private fun digests(edition: Edition?): Set<String> {
        if (edition == null) return emptySet()
        val manifests =
            listOf(edition.arabic.manifest) + edition.translations.values.map { it.manifest }
        val names = edition.arabic.manifest.outline.orEmpty().indices.mapTo(mutableSetOf()) {
            contentsName(edition.arabicContentSHA256, it)
        }
        names.add(edition.arabic.access.manifestSHA256)
        return manifests.flatMapTo(names) { manifest ->
            manifest.shards.flatMap { listOf(it.index.sha256, it.pack.sha256) } +
                manifest.outline.orEmpty().map { it.`object`.sha256 }
        }
    }

    private fun pruneObjects(removing: Set<String>) {
        val retained = mutableSetOf<String>()
        root.listFiles().orEmpty().filter { it.extension == "json" }.forEach { file ->
            val collection = file.nameWithoutExtension
            if (LayeredContent.isId(collection)) {
                val releases = read(collection) ?: return@forEach
                retained.addAll(digests(releases.active))
                retained.addAll(digests(releases.previous))
            }
        }
        val cutoff = now() - 24 * 60 * 60 * 1000
        for (file in objects.listFiles().orEmpty()) {
            if ((LayeredContent.isDigest(file.name) || file.name.startsWith("contents-")) &&
                file.name !in retained &&
                (file.name in removing || file.lastModified() in 1 until cutoff)
            ) {
                Files.deleteIfExists(file.toPath())
            }
        }
        for (folder in listOf("reviews", "aliases", "canonical-aliases")) {
            for (edition in File(root, folder).listFiles().orEmpty()) {
                if (edition.name !in retained &&
                    (edition.name in removing || edition.lastModified() in 1 until cutoff)
                ) {
                    edition.deleteRecursively()
                }
            }
        }
    }

    suspend fun installedCanonicalLocation(
        id: String,
        arabic: AuthorizedLayer,
        volumeHint: String?
    ): LayeredPassageLocation? = withContext(Dispatchers.IO) {
        if (!LayeredContent.isId(id)) return@withContext null
        recordWrites.withLock {
            val collection = arabic.manifest.collectionId
            val selection =
                readableSelection(read(collection)?.active, null) ?: return@withLock null
            selection.validate(collection, null, appVersion, now())
            val installed = selection.arabic
            if (installed.access.manifestSHA256 !=
                arabic.access.manifestSHA256
            ) {
                return@withLock null
            }
            val shards = installed.manifest.shards
            val (preferred, remaining) = shards.indices.partition {
                shards[it].volumeId ==
                    volumeHint
            }
            for (number in preferred + remaining) {
                ensureActive()
                val shard = shards[number]
                val index = LayeredContent.index(readObject(shard.index), shard)
                val row = index.indexOfFirst { it.canonicalId == id }
                if (row >= 0 && installed.access.allowsReading(now())) {
                    return@withLock LayeredPassageLocation(
                        id,
                        number,
                        row,
                        shard.index.sha256,
                        shard.volumeId
                    )
                }
            }
            null
        }
    }

    suspend fun activeLocales(collection: String, arabicDigest: String): List<String> =
        withContext(Dispatchers.IO) {
            val active = read(collection)?.active ?: return@withContext emptyList()
            if (active.arabic.access.manifestSHA256 != arabicDigest ||
                !active.arabic.access.allowsReading(now())
            ) {
                return@withContext emptyList()
            }
            active.translations.values.filter {
                it.access.allowsReading(now())
            }.map { it.manifest.locale }
        }

    suspend fun savedAlias(
        anchor: ReadingPositionAnchor,
        arabic: LayeredAccess
    ): LayeredPassageLocation? = withContext(Dispatchers.IO) {
        val file = aliasFile(anchor, arabic) ?: return@withContext null
        (readReview(file.name, arabic) ?: readAlias(file, arabic))?.takeIf {
            it.legacyAnchor ==
                anchor
        }
    }

    suspend fun savedCanonicalAlias(id: String, arabic: LayeredAccess): LayeredPassageLocation? =
        withContext(Dispatchers.IO) {
            val file = canonicalAliasFile(id, arabic) ?: return@withContext null
            (readReview(canonicalReviewKey(id), arabic) ?: readAlias(file, arabic))?.takeIf {
                it.canonicalId == id
            }
        }

    private fun readAlias(file: File, arabic: LayeredAccess): LayeredPassageLocation? {
        if (!arabic.allowsReading(now())) return null
        return runCatching {
            val bytes = readBounded(file, 4096) ?: return null
            LayeredContent.json.decodeFromString<LayeredPassageLocation>(bytes.decodeToString())
        }.getOrNull()?.takeIf { it.legacyAnchor != null && it.savedHadithId != null }
    }

    suspend fun saveAlias(
        location: LayeredPassageLocation,
        arabic: LayeredAccess,
        canonical: Boolean = false
    ) = withContext(Dispatchers.IO) {
        val anchor = location.legacyAnchor ?: return@withContext
        val file = aliasFile(anchor, arabic) ?: return@withContext
        if (location.savedHadithId == null || !arabic.allowsReading(now())) return@withContext
        try {
            val bytes = LayeredContent.json.encodeToString(location).encodeToByteArray()
            writeAlias(file, bytes)
            if (canonical) {
                canonicalAliasFile(location.canonicalId, arabic)?.let { writeAlias(it, bytes) }
            }
        } catch (_: IOException) {
            // The verified alias still applies to the active Reader.
        }
    }

    private fun writeAlias(file: File, bytes: ByteArray) {
        val folder = file.parentFile ?: return
        if (!folder.mkdirs() && !folder.isDirectory) return
        val aliases = folder.list() ?: return
        if (aliases.size < 256 || file.exists()) atomicWrite(file, bytes)
    }

    private fun aliasFile(anchor: ReadingPositionAnchor, arabic: LayeredAccess): File? {
        if (!LayeredContent.isDigest(arabic.manifestSHA256)) return null
        val key = LayeredContent.json.encodeToString(anchor).encodeToByteArray()
        return File(File(File(root, "aliases"), arabic.manifestSHA256), LayeredContent.digest(key))
    }

    private fun canonicalAliasFile(id: String, arabic: LayeredAccess): File? {
        if (!LayeredContent.isDigest(arabic.manifestSHA256) || !LayeredContent.isId(id)) return null
        return File(File(File(root, "canonical-aliases"), arabic.manifestSHA256), id)
    }

    private fun canonicalReviewKey(id: String): String =
        LayeredContent.digest("canonical:$id".encodeToByteArray())

    private fun reviewRoot(digest: String): File = File(File(root, "reviews"), digest)

    private fun readReview(key: String, arabic: LayeredAccess): LayeredPassageLocation? {
        if (!arabic.allowsReading(now())) return null
        val file = File(reviewRoot(arabic.manifestSHA256), key.take(3))
        return runCatching { readReviewBucket(file)[key] }.getOrNull()
    }

    private fun readReviewBucket(file: File): Map<String, LayeredPassageLocation> {
        if (!file.exists()) return emptyMap()
        val bytes =
            readBounded(file, 128 * 1024) ?: throw IOException("Invalid reviewed alias bucket")
        return LayeredContent.json.decodeFromString(bytes.decodeToString())
    }

    private suspend fun cacheReviewedAliases(
        base: AuthorizedLayer,
        fetch: suspend (String, String?) -> LayeredReviewPage?
    ) {
        val digest = base.access.manifestSHA256
        val destination = reviewRoot(digest)
        if (destination.isDirectory) return
        val folder = checkNotNull(destination.parentFile)
        if (!folder.mkdirs() &&
            !folder.isDirectory
        ) {
            throw IOException("Missing reviewed alias directory")
        }
        val staged = Files.createTempDirectory(folder.toPath(), "pending-").toFile()
        try {
            var cursor: String? = null
            do {
                kotlinx.coroutines.currentCoroutineContext().ensureActive()
                if (!base.access.allowsReading(now())) throw IOException("Layered access expired")
                val page =
                    fetch(digest, cursor) ?: throw IOException("Reviewed aliases unavailable")
                require(page.items.size <= 32 && (page.next == null || page.next != cursor))
                val buckets = mutableMapOf<String, MutableMap<String, LayeredPassageLocation>>()
                for (item in page.items) {
                    val location = item.location
                    val anchor = requireNotNull(location.legacyAnchor)
                    val legacy = requireNotNull(aliasFile(anchor, base.access)).name
                    require(
                        location.savedHadithId != null && LayeredContent.isId(location.canonicalId)
                    )
                    val shard = base.manifest.shards.getOrNull(location.shard)
                        ?: throw IOException("Invalid reviewed alias shard")
                    require(
                        shard.volumeId == location.volumeId &&
                            shard.index.sha256 == location.indexSHA256 &&
                            location.row in 0 until shard.count
                    )
                    val keys = if (item.canonical) {
                        listOf(legacy, canonicalReviewKey(location.canonicalId))
                    } else {
                        listOf(legacy)
                    }
                    for (key in keys) {
                        buckets.getOrPut(key.take(3)) { mutableMapOf() }[key] =
                            location
                    }
                }
                for ((prefix, additions) in buckets) {
                    val file = File(staged, prefix)
                    val bytes = LayeredContent.json.encodeToString(
                        readReviewBucket(file) + additions
                    )
                        .encodeToByteArray()
                    require(bytes.size <= 128 * 1024)
                    atomicWrite(file, bytes)
                }
                cursor = page.next
            } while (cursor != null)
            kotlinx.coroutines.currentCoroutineContext().ensureActive()
            Files.move(staged.toPath(), destination.toPath(), StandardCopyOption.ATOMIC_MOVE)
        } finally {
            staged.deleteRecursively()
        }
    }

    suspend fun readObject(receipt: LayeredArtifact): ByteArray = withContext(Dispatchers.IO) {
        stored(receipt) ?: throw IOException("Missing or corrupt layered object")
    }

    suspend fun contents(digest: String, index: Int): List<LayeredHeadingSummary>? =
        withContext(Dispatchers.IO) {
            readContents(digest, index)
        }

    private fun readContents(digest: String, index: Int): List<LayeredHeadingSummary>? {
        if (!LayeredContent.isDigest(digest) || index !in 0 until 256) return null
        val file = File(objects, contentsName(digest, index))
        return runCatching {
            val bytes = readBounded(file, 128 * 1024) ?: return null
            LayeredContent.json.decodeFromString<List<LayeredHeadingSummary>>(
                bytes.decodeToString()
            )
        }.getOrNull()
    }

    private fun contentsName(digest: String, index: Int): String = "contents-$digest-$index"

    private fun confirmed(
        selection: LayeredSelection,
        access: LayeredInstalledAccess,
        current: Edition?
    ): Edition? {
        if (access.arabic.manifestSHA256 != selection.arabic.access.manifestSHA256 ||
            access.arabic.manifestSHA256 in deniedDigests ||
            !access.arabic.allowsReading(now())
        ) {
            return null
        }
        val translations = current?.takeIf {
            it.arabicContentSHA256 == selection.arabicContentSHA256
        }
            ?.translations.orEmpty()
            .filterValues { it.access.manifestSHA256 !in deniedDigests }
            .toMutableMap()
        selection.translation?.let { requested ->
            val receipt = access.translation ?: return null
            if (receipt.manifestSHA256 != requested.access.manifestSHA256 ||
                receipt.manifestSHA256 in deniedDigests ||
                !receipt.allowsReading(now())
            ) {
                return null
            }
            translations[requested.manifest.locale] = requested.copy(access = receipt)
        }
        return Edition(
            selection.arabic.copy(access = access.arabic),
            selection.arabicContentSHA256,
            translations
        )
    }

    private suspend fun verifyShard(
        shard: LayeredManifest.PassageShard,
        base: LayeredAccess,
        layer: LayeredAccess,
        arabic: Boolean,
        fetch: FetchLayeredArtifact,
        verified: suspend (LayeredArtifact) -> Unit
    ): List<LayeredPassage> = coroutineScope {
        val packRead = async { ensureObject(shard.pack, base, layer, fetch) }
        val index = ensureObject(shard.index, base, layer, fetch)
        val entries = LayeredContent.index(index, shard)
        verified(shard.index)
        val pack = packRead.await()
        val rows = entries.mapIndexed { position, entry ->
            LayeredContent.passage(
                pack,
                entry,
                endOfPack = position == entries.lastIndex,
                arabic = arabic
            )
        }
        verified(shard.pack)
        rows
    }

    private fun missingObjects(manifest: LayeredManifest): Set<LayeredArtifact> {
        val receipts = mutableSetOf<LayeredArtifact>()
        for (shard in manifest.shards) {
            receipts.add(shard.index)
            receipts.add(shard.pack)
        }
        manifest.outline.orEmpty().mapTo(receipts) { it.`object` }
        return receipts.filterTo(mutableSetOf()) { stored(it) == null }
    }

    private suspend fun ensureObject(
        receipt: LayeredArtifact,
        base: LayeredAccess,
        layer: LayeredAccess,
        fetch: FetchLayeredArtifact
    ): ByteArray {
        if (!base.allowsReading(now()) ||
            !layer.allowsReading(now())
        ) {
            throw IOException("Layered access expired")
        }
        stored(receipt)?.let { return it }
        val bytes = fetch(receipt, base, layer)
        kotlinx.coroutines.currentCoroutineContext().ensureActive()
        receipt.verify(bytes)
        atomicWrite(File(objects, receipt.sha256), bytes)
        return bytes
    }

    private fun stored(receipt: LayeredArtifact): ByteArray? {
        require(receipt.isValid(2 * 1024 * 1024))
        val file = File(objects, receipt.sha256)
        if (file.length() != receipt.byteSize.toLong()) return null
        val bytes = readBounded(file, receipt.byteSize) ?: return null
        return bytes.takeIf { runCatching { receipt.verify(it) }.isSuccess }
    }

    private fun recordFile(collection: String): File = File(root, "$collection.json")

    private fun read(collection: String): Releases? {
        require(LayeredContent.isId(collection))
        val file = recordFile(collection)
        if (!file.exists()) return null
        val limit = 4 * 1024 * 1024
        val bytes =
            requireNotNull(readBounded(file, limit)) {
                "Layered installation record exceeds maximum size"
            }
        return LayeredContent.json.decodeFromString<Releases>(
            bytes.decodeToString(throwOnInvalidSequence = true)
        )
    }

    private fun readBounded(file: File, limit: Int): ByteArray? = file.source().buffer().use {
        if (it.request(limit.toLong() + 1)) null else it.readByteArray()
    }

    private fun write(releases: Releases, collection: String) {
        val bytes = LayeredContent.json.encodeToString(releases).encodeToByteArray()
        require(bytes.size <= 4 * 1024 * 1024) {
            "Layered installation record exceeds maximum size"
        }
        atomicWrite(recordFile(collection), bytes)
        pruneSearch(collection, releases.active)
    }

    private fun atomicWrite(file: File, bytes: ByteArray) {
        val pending = Files.createTempFile(file.parentFile!!.toPath(), ".layered-", ".tmp")
        try {
            FileOutputStream(pending.toFile()).use { stream ->
                stream.write(bytes)
                stream.fd.sync()
            }
            Files.move(
                pending,
                file.toPath(),
                StandardCopyOption.REPLACE_EXISTING,
                StandardCopyOption.ATOMIC_MOVE
            )
        } finally {
            Files.deleteIfExists(pending)
        }
    }
}
