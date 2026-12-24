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
import kotlinx.coroutines.NonCancellable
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

class ReviewedTopicLanding internal constructor(
    internal val scope: InstalledPublisherTopics.Scope,
    internal val location: LayeredPassageLocation
) {
    internal fun matches(location: LayeredPassageLocation?) =
        location != null && location.canonicalId == this.location.canonicalId &&
            location.volumeId == this.location.volumeId && location.shard == this.location.shard &&
            location.row == this.location.row && location.indexSHA256 == this.location.indexSHA256
}

internal data class InstalledPublisherTopics(
    val scope: Scope,
    val expiresAt: Double,
    val topics: List<Topic>
) {
    data class Scope(
        val collection: String,
        val arabicDigest: String,
        val locale: String,
        val topicDigest: String,
        val accountEpoch: String
    ) {
        val requiredTranslationDigest: String?
            get() = topicDigest.takeUnless { locale == "ar" }

        fun layer(selection: LayeredSelection): AuthorizedLayer? {
            val base = selection.arabic
            val layer = if (locale == "ar") base else selection.translation
            return layer?.takeIf {
                base.manifest.collectionId == collection &&
                    base.access.manifestSHA256 == arabicDigest &&
                    base.manifest.edition.publisher == "HadeethEnc.com" &&
                    it.manifest.edition.publisher == "HadeethEnc.com" &&
                    it.manifest.locale == locale &&
                    it.access.manifestSHA256 == topicDigest
            }
        }
    }

    data class Passage(val id: String, val number: String)
    data class Topic(val category: LayeredPublisherDetails.Category, val passages: List<Passage>)
}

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

    private val recentFile = File(root, "recent-window-v1")
    private val recentWrites = Mutex()

    suspend fun markDenied(digest: String) {
        if (!deniedDigests.add(digest)) return
        withContext(NonCancellable + Dispatchers.IO) {
            recentWrites.withLock {
                if (readRecent()?.uses(digest) == true) recentFile.delete()
            }
        }
    }

    private fun readRecent(): RecentLayeredWindow? {
        if (!recentFile.isFile) return null
        return runCatching {
            val bytes = requireNotNull(readBounded(recentFile, RecentLayeredWindow.FILE_LIMIT))
            RecentLayeredWindow.decode(bytes)
        }.getOrNull()
    }

    fun allowsRecent(window: RecentLayeredWindow): Boolean =
        now() < window.deadline && deniedDigests.none(window::uses)

    suspend fun recentWindow(): RecentLayeredWindow? = withContext(Dispatchers.IO) {
        recentWrites.withLock {
            val recent = readRecent() ?: return@withLock null
            if (allowsRecent(recent)) return@withLock recent
            recentFile.delete()
            null
        }
    }

    suspend fun saveRecent(window: RecentLayeredWindow, stillGuest: () -> Boolean) {
        val bytes = window.encode()
        recentWrites.withLock {
            if ((readRecent()?.capturedAt ?: 0L) > window.capturedAt) return
            if (!allowsRecent(window) || !stillGuest()) return
            if (!root.mkdirs() && !root.isDirectory) return
            atomicWrite(recentFile, bytes)
        }
    }

    @Serializable
    private data class Edition(
        val arabic: AuthorizedLayer,
        val arabicContentSHA256: String,
        val translations: Map<String, AuthorizedLayer>,
        val defaults: Map<String, String>? = null,
        val previousTranslations: Map<String, AuthorizedLayer> = emptyMap()
    ) {
        fun normalize(): Edition {
            if (defaults != null) return this
            val installed = translations.values.associateBy {
                slot(it.manifest.locale, it.manifest.edition.editionId)
            }
            require(installed.size == translations.size)
            return copy(
                translations = installed,
                defaults = translations.mapValues {
                    slot(it.value.manifest.locale, it.value.manifest.edition.editionId)
                }
            )
        }

        fun translation(locale: String?, digest: String?): AuthorizedLayer? = if (digest == null) {
            translations[defaults?.get(locale)]
        } else {
            translations.values.firstOrNull { it.matches(locale, digest) }
                ?: previousTranslations.values.firstOrNull { it.matches(locale, digest) }
        }

        private fun AuthorizedLayer.matches(locale: String?, digest: String): Boolean =
            manifest.locale == locale && access.manifestSHA256 == digest

        fun selection(locale: String?, now: Long, digest: String? = null): LayeredSelection? {
            if (!arabic.access.allowsReading(now)) return null
            val translation = translation(locale, digest)?.takeIf { it.access.allowsReading(now) }
            if (digest != null && translation == null) return null
            return LayeredSelection(arabic, arabicContentSHA256, translation, "/content/layered/")
        }

        companion object {
            fun slot(locale: String, editionId: String): String = "$locale:$editionId"
        }
    }

    @Serializable
    private data class Releases(val active: Edition?, val previous: Edition? = null)

    suspend fun active(
        collection: String,
        locale: String?,
        translationDigest: String? = null
    ): LayeredSelection? = withContext(Dispatchers.IO) {
        recordWrites.withLock {
            readableSelection(read(collection)?.active, locale, translationDigest)?.also {
                it.validate(collection, locale, appVersion, now())
            }
        }
    }

    suspend fun installedTopicSelection(scope: InstalledPublisherTopics.Scope): LayeredSelection? =
        active(scope.collection, scope.locale, scope.requiredTranslationDigest)?.takeIf {
            scope.layer(it) !=
                null
        }

    suspend fun installedPublisherTopics(
        scope: InstalledPublisherTopics.Scope
    ): InstalledPublisherTopics? = withContext(Dispatchers.IO) {
        val selection = installedTopicSelection(scope) ?: return@withContext null
        val layer = scope.layer(selection) ?: return@withContext null
        // This on-demand view is deliberately bounded to the current curated publisher layer.
        if (layer.manifest.passageCount > 10_000) return@withContext null
        var membershipCount = 0
        var remainingBytes = 26 * 1_024 * 1_024
        fun charge(bytes: Int) {
            require(bytes <= remainingBytes) { "Publisher topic read budget exceeded" }
            remainingBytes -= bytes
        }
        val topics = linkedMapOf<Int, LayeredPublisherDetails.Category>()
        val passages = linkedMapOf<Int, MutableList<InstalledPublisherTopics.Passage>>()
        for (shard in layer.manifest.shards) {
            coroutineContext.ensureActive()
            charge(shard.pack.byteSize + shard.index.byteSize)
            val pack = readObject(shard.pack)
            val index = LayeredContent.index(readObject(shard.index), shard)
            if (scope.locale != "ar") {
                val base = requireNotNull(
                    selection.arabic.manifest.shards.firstOrNull {
                        it.index.sha256 == shard.arabicIndexSHA256 && it.volumeId == shard.volumeId
                    }
                )
                charge(base.index.byteSize)
                val identities = LayeredContent.index(readObject(base.index), base).map {
                    it.canonicalId
                }.toSet()
                require(
                    index.all {
                        it.canonicalId in identities
                    }
                ) { "Unmatched publisher topic passage" }
            }
            for ((offset, entry) in index.withIndex()) {
                if (offset % 32 == 0) coroutineContext.ensureActive()
                val row = LayeredContent.passage(
                    pack,
                    entry,
                    endOfPack = offset == index.lastIndex,
                    arabic =
                    scope.locale == "ar"
                )
                val details = row.publisherDetails ?: continue
                if (details.categories.isEmpty()) continue
                val number = row.sourceRecordId
                require(
                    number.all { it in '0'..'9' } &&
                        details.sourceUrl ==
                        "https://hadeethenc.com/${scope.locale}/browse/hadith/$number"
                ) { "Publisher topic source identity differs" }
                val target = InstalledPublisherTopics.Passage(row.canonicalId, number)
                for (category in details.categories) {
                    val previous = topics.putIfAbsent(category.id, category)
                    require(previous == null || previous == category) {
                        "Conflicting publisher category"
                    }
                    val list = passages.getOrPut(category.id) { mutableListOf() }
                    if (list.lastOrNull()?.id != target.id) {
                        membershipCount++
                        require(membershipCount <= 50_000 && topics.size <= 2_048) {
                            "Publisher topic budget exceeded"
                        }
                        list.add(target)
                    }
                }
            }
        }
        coroutineContext.ensureActive()
        val current = installedTopicSelection(scope) ?: return@withContext null
        val currentLayer = scope.layer(current) ?: return@withContext null
        InstalledPublisherTopics(
            scope,
            minOf(current.arabic.access.expiresAt, currentLayer.access.expiresAt),
            topics.keys.sorted().map {
                InstalledPublisherTopics.Topic(topics.getValue(it), passages.getValue(it))
            }
        )
    }

    private fun searchSelection(
        collection: String,
        arabicDigest: String,
        locale: String,
        translationDigest: String?
    ): LayeredSelection? {
        val edition = read(collection)?.active
        pruneSearch(collection, edition)
        val selected = readableSelection(edition, locale, translationDigest)
            ?: readableSelection(edition, null) ?: return null
        if (selected.arabic.access.manifestSHA256 != arabicDigest) return null
        selected.validate(collection, locale, appVersion, now())
        return selected
    }

    private fun readableSelection(
        edition: Edition?,
        locale: String?,
        translationDigest: String? = null
    ): LayeredSelection? {
        val selected = edition?.selection(locale, now(), translationDigest) ?: return null
        if (selected.arabic.access.manifestSHA256 in deniedDigests) return null
        if (selected.translation?.access?.manifestSHA256?.let(::isDenied) == true) {
            return if (translationDigest == null) selected.copy(translation = null) else null
        }
        return selected
    }

    suspend fun searchCoverage(
        collection: String,
        arabicDigest: String,
        locale: String,
        translationDigest: String? = null
    ): List<String> = withContext(Dispatchers.IO) {
        recordWrites.withLock {
            val selection =
                searchSelection(collection, arabicDigest, locale, translationDigest)
                    ?: return@withLock emptyList()
            listOfNotNull(
                selection.arabic.manifest.locale,
                selection.translation?.takeUnless {
                    isDenied(it.access.manifestSHA256)
                }?.manifest?.locale
            )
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
                searchSelection(collection, arabicDigest, locale, source) ?: return@withLock false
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
                    val selection =
                        searchSelection(collection, arabicDigest, locale, translationDigest)
                            ?: throw IOException("Collection is not installed")
                    val layers = listOfNotNull(selection.arabic, selection.translation)
                    val unavailable = layers.filterNot { searchFile(it).isFile }
                    if (unavailable.isNotEmpty()) {
                        for (layer in layers - unavailable.toSet()) {
                            searchFile(layer).setLastModified(now())
                        }
                        return@withLock unavailable
                    }
                    try {
                        return@searchLock search(
                            selection,
                            collection,
                            text,
                            limit,
                            referencesOnly,
                            foldPrintedDigits = locale == "ar" && selection.translation == null
                        )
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
                    buildSearchIndex(layer, collection, arabicDigest, locale, translationDigest)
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
        foldPrintedDigits: Boolean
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
                            searchLocale = layer.manifest.locale,
                            topicCaptions = ReadingTopics.captions(
                                base.access.manifestSHA256,
                                hit.id
                            ),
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
                    append(translated.exact(text, limit), translation)
                }
                if (results.size < limit) {
                    append(arabic.exact(text, limit, referencesOnly, foldPrintedDigits), base)
                }
                if (!referencesOnly && results.isEmpty()) {
                    if (translated != null && translation != null) {
                        append(translated.lexical(text, limit), translation)
                    }
                    if (results.size < limit) append(arabic.lexical(text, limit), base)
                    if (results.isEmpty()) {
                        LayeredSearchIndex.arabicTopic(text)?.let {
                            append(arabic.lexical(it, limit), base)
                        }
                    }
                }
                if (!referencesOnly && results.size < limit) {
                    val ids = ReadingTopics.matches(base.access.manifestSHA256, text)
                    append(ids.filterNot(seen::contains).mapNotNull(arabic::location), base)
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
        foldPrintedDigits: Boolean = false,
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
                        it.portableMatches(
                            text,
                            edition.locale,
                            limit,
                            referencesOnly,
                            foldPrintedDigits,
                            edition.access.manifestSHA256
                        )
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
        locale: String,
        translationDigest: String?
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
                database.build(layer.manifest, digest) { receipt ->
                    if (isDenied(arabicDigest) || isDenied(digest)) {
                        throw SearchLayerWithdrawn()
                    }
                    requireNotNull(stored(receipt))
                }
            }
            recordWrites.withLock {
                coroutineContext.ensureActive()
                val current = searchSelection(collection, arabicDigest, locale, translationDigest)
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
            if (!index.matches(layer.access.manifestSHA256)) throw StaleSearchIndex(layer)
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
            for (layer in active.translations.values + active.previousTranslations.values) {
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
                for (title in translation.manifest.translatedOutline.orEmpty()) {
                    val anchor = outline.first(title::matches)
                    val headings = LayeredContent.headings(readObject(anchor.`object`), anchor)
                    val bytes = ensureObject(title.`object`, base.access, translation.access, fetch)
                    LayeredContent.chapterTitles(bytes, title, headings)
                    verifyProgress(title.`object`)
                }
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
                val replacedArabic = latest?.active?.arabic?.access?.manifestSHA256 !=
                    edition.arabic.access.manifestSHA256
                val previous = if (replacedArabic) {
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
        translationDigest: String? = null,
        check: CheckLayeredAccess
    ): LayeredSelection? = withContext(Dispatchers.IO) {
        val pinned = read(collection)?.active ?: return@withContext null
        val base = pinned.arabic
        if (expectedArabic != null &&
            expectedArabic != base.access.manifestSHA256
        ) {
            return@withContext null
        }
        val translation = pinned.translation(locale, translationDigest)
        if (translationDigest != null && translation == null) return@withContext null
        val access = check(base.access.manifestSHA256, translation?.access?.manifestSHA256)
        ensureActive()
        val refreshed = recordAuthorization(
            collection,
            locale,
            base.access.manifestSHA256,
            translation?.access?.manifestSHA256,
            access
        )
        if (refreshed == null && translationDigest == null) {
            active(collection, null)?.takeIf {
                it.arabic.access.manifestSHA256 ==
                    base.access.manifestSHA256
            }
        } else {
            refreshed
        }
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
            if (refreshedArabic == null) markDenied(arabicDigest)
            val refreshedTranslation = if (refreshedArabic != null && translationDigest != null) {
                val refreshed = access.translation?.takeIf {
                    it.manifestSHA256 == translationDigest && it.allowsReading(checkedAt) &&
                        translationDigest !in deniedDigests
                }
                if (refreshed == null) markDenied(translationDigest)
                refreshed
            } else {
                null
            }
            val current = read(collection) ?: return@withLock null

            fun renewed(edition: Edition?): Edition? {
                if (edition == null) return null
                val sameArabic = edition.arabic.access.manifestSHA256 == arabicDigest
                if (sameArabic && refreshedArabic == null) return null
                fun renewLayers(
                    values: Map<String, AuthorizedLayer>
                ): Map<String, AuthorizedLayer> = values.mapNotNull { (id, layer) ->
                    if (translationDigest == null ||
                        layer.access.manifestSHA256 != translationDigest
                    ) {
                        id to layer
                    } else if (refreshedTranslation == null) {
                        null
                    } else {
                        id to
                            layer.copy(
                                access =
                                refreshedTranslation.takeIf { sameArabic } ?: layer.access
                            )
                    }
                }.toMap()
                return edition.copy(
                    arabic = edition.arabic.copy(
                        access = refreshedArabic?.takeIf { sameArabic } ?: edition.arabic.access
                    ),
                    translations = renewLayers(edition.translations),
                    previousTranslations = renewLayers(edition.previousTranslations)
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
                ?.selection(locale, checkedAt, translationDigest)
        }
    }

    suspend fun rollback(
        collection: String,
        locale: String?,
        translationEditionId: String? = null,
        expectedDigest: String? = null,
        check: CheckLayeredAccess
    ): Boolean = withContext(Dispatchers.IO) {
        if (!changes.tryLock()) throw IOException("Another layered installation is running")
        try {
            val saved = read(collection) ?: return@withContext false
            val current = saved.active
            val slot = if (translationEditionId == null) {
                current?.defaults?.get(locale)
            } else {
                Edition.slot(requireNotNull(locale), translationEditionId)
            }
            val candidate = current?.previousTranslations?.get(slot)
            if (expectedDigest != null && expectedDigest !=
                (
                    current?.translations?.get(slot)?.takeIf {
                        it.access.allowsReading(now()) && !isDenied(it.access.manifestSHA256)
                    } ?: candidate
                    )?.access?.manifestSHA256
            ) {
                return@withContext false
            }
            val exact = if (candidate != null && current != null) {
                current.copy(
                    translations =
                    current.translations + (requireNotNull(slot) to candidate)
                )
                    .selection(locale, now(), candidate.access.manifestSHA256)
            } else {
                if (translationEditionId != null) return@withContext false
                saved.previous?.selection(locale, now())
            } ?: return@withContext false
            exact.validate(collection, locale, appVersion, now())
            val manifests = listOfNotNull(exact.arabic.manifest, exact.translation?.manifest)
            if (manifests.any { missingObjects(it).isNotEmpty() }) return@withContext false
            val access =
                check(exact.arabic.access.manifestSHA256, exact.translation?.access?.manifestSHA256)
                    ?: return@withContext false
            ensureActive()
            recordWrites.withLock {
                val latest = read(collection) ?: return@withLock false
                if (candidate != null) {
                    val active = latest.active ?: return@withLock false
                    if (active.arabic.access.manifestSHA256 != exact.arabic.access.manifestSHA256 ||
                        active.previousTranslations[slot] != candidate ||
                        active.translations[slot] != current?.translations?.get(slot)
                    ) {
                        return@withLock false
                    }
                    val restored = confirmed(exact, access, active) ?: return@withLock false
                    write(latest.copy(active = restored), collection)
                } else {
                    val previous = latest.previous ?: return@withLock false
                    if (previous.selection(locale, now()) != exact ||
                        latest.active?.arabic?.access?.manifestSHA256 !=
                        current?.arabic?.access?.manifestSHA256
                    ) {
                        return@withLock false
                    }
                    val restored = confirmed(exact, access, previous) ?: return@withLock false
                    write(Releases(restored, latest.active), collection)
                }
                true
            }
        } finally {
            changes.unlock()
        }
    }

    data class RetainedCollection(
        val slug: String,
        val name: String,
        val active: LayeredSelection?,
        val translations: List<InstalledTranslation>
    )

    suspend fun retainedCollections(): List<RetainedCollection> = withContext(Dispatchers.IO) {
        root.listFiles().orEmpty().mapNotNull { file ->
            val slug = file.nameWithoutExtension
            if (file.extension != "json" || !LayeredContent.isId(slug)) return@mapNotNull null
            val releases = runCatching { read(slug) }.getOrNull() ?: return@mapNotNull null
            val available = listOfNotNull(releases.active, releases.previous).firstOrNull {
                it.arabic.access.allowsReading(now())
            } ?: return@mapNotNull null
            val active = releases.active
            val selection = readableSelection(active, null)?.takeIf {
                runCatching { it.validate(slug, null, appVersion, now()) }.isSuccess
            }
            RetainedCollection(
                slug,
                available.arabic.manifest.collectionName,
                selection,
                if (active != null && selection != null) {
                    installedTranslations(active, includeBackups = true)
                } else {
                    emptyList()
                }
            )
        }.sortedBy { it.slug }
    }

    suspend fun hasPrevious(collection: String): Boolean = withContext(Dispatchers.IO) {
        read(collection)?.previous?.arabic?.access?.allowsReading(now()) == true
    }

    suspend fun remove(
        collection: String,
        locale: String? = null,
        translationEditionId: String? = null,
        expectedDigest: String? = null
    ): Unit = withContext(Dispatchers.IO) {
        if (!changes.tryLock()) throw IOException("Another layered installation is running")
        try {
            val existing = recordWrites.withLock {
                val saved = read(collection) ?: return@withLock null
                if (translationEditionId == null) {
                    Files.deleteIfExists(recordFile(collection).toPath())
                    pruneSearch(collection, null)
                } else {
                    val slot = Edition.slot(requireNotNull(locale), translationEditionId)
                    val active = saved.active ?: return@withLock null
                    val selected = active.translations[slot]?.takeIf {
                        it.access.allowsReading(now()) && !isDenied(it.access.manifestSHA256)
                    } ?: active.previousTranslations[slot]
                    if (selected == null || expectedDigest != null &&
                        selected.access.manifestSHA256 != expectedDigest
                    ) {
                        throw IOException("Installed translation changed")
                    }
                    val updated = active.copy(
                        translations = active.translations - slot,
                        previousTranslations = active.previousTranslations - slot
                    )
                    write(Releases(updated, saved.previous), collection)
                }
                saved
            } ?: return@withContext
            runCatching { pruneObjects(digests(existing.active) + digests(existing.previous)) }
        } finally {
            changes.unlock()
        }
    }

    private fun digests(edition: Edition?): Set<String> {
        if (edition == null) return emptySet()
        val manifests = listOf(edition.arabic.manifest) +
            (edition.translations.values + edition.previousTranslations.values).map { it.manifest }
        val names = edition.arabic.manifest.outline.orEmpty().indices.mapTo(mutableSetOf()) {
            contentsName(edition.arabicContentSHA256, it)
        }
        names.add(edition.arabic.access.manifestSHA256)
        return manifests.flatMapTo(names) { manifest ->
            manifest.shards.flatMap { listOf(it.index.sha256, it.pack.sha256) } +
                manifest.outline.orEmpty().map { it.`object`.sha256 } +
                manifest.translatedOutline.orEmpty().map { it.`object`.sha256 }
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

    data class InstalledTranslation(
        val installation: LayeredInstallation,
        val layer: AuthorizedLayer,
        val isDefault: Boolean,
        val canRollback: Boolean,
        val isInstalled: Boolean
    )

    suspend fun activeTranslations(
        collection: String,
        arabicDigest: String,
        includeBackups: Boolean = false
    ): List<InstalledTranslation> = withContext(Dispatchers.IO) {
        val active = read(collection)?.active ?: return@withContext emptyList()
        if (active.arabic.access.manifestSHA256 != arabicDigest ||
            readableSelection(active, null) == null
        ) {
            return@withContext emptyList()
        }
        installedTranslations(active, includeBackups)
    }

    private fun installedTranslations(
        active: Edition,
        includeBackups: Boolean
    ): List<InstalledTranslation> {
        val base = readableSelection(active, null) ?: return emptyList()
        val readable = active.translations.filterValues {
            it.access.allowsReading(now()) && !isDenied(it.access.manifestSHA256)
        }
        val backups = active.previousTranslations.filterValues {
            it.access.allowsReading(now()) && !isDenied(it.access.manifestSHA256)
        }
        val entries = if (includeBackups) backups + readable else readable
        return entries.mapNotNull { (slot, layer) ->
            val compatible = runCatching {
                base.copy(translation = layer).validate(
                    base.arabic.manifest.collectionId,
                    layer.manifest.locale,
                    appVersion,
                    now()
                )
            }
            if (compatible.isFailure) return@mapNotNull null
            InstalledTranslation(
                this@LayeredInstallation,
                layer,
                active.defaults?.get(layer.manifest.locale) == slot,
                slot in backups,
                slot in readable
            )
        }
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
        val compatible = current?.takeIf {
            it.arabicContentSHA256 == selection.arabicContentSHA256
        }
        val translations = compatible?.translations.orEmpty()
            .filterValues { it.access.manifestSHA256 !in deniedDigests }.toMutableMap()
        val defaults = compatible?.defaults.orEmpty().toMutableMap()
        val previousTranslations = compatible?.previousTranslations.orEmpty()
            .filterValues { it.access.manifestSHA256 !in deniedDigests }.toMutableMap()
        selection.translation?.let { requested ->
            val receipt = access.translation ?: return null
            if (receipt.manifestSHA256 != requested.access.manifestSHA256 ||
                receipt.manifestSHA256 in deniedDigests ||
                !receipt.allowsReading(now())
            ) {
                return null
            }
            val slot = Edition.slot(requested.manifest.locale, requested.manifest.edition.editionId)
            val old = translations[slot]
            if (old != null && old.access.manifestSHA256 != receipt.manifestSHA256) {
                previousTranslations[slot] = old
            } else if (previousTranslations[slot]?.access?.manifestSHA256 ==
                receipt.manifestSHA256
            ) {
                previousTranslations.remove(slot)
            }
            translations[slot] = requested.copy(access = receipt)
            defaults.putIfAbsent(requested.manifest.locale, slot)
        }
        return Edition(
            selection.arabic.copy(access = access.arabic),
            selection.arabicContentSHA256,
            translations,
            defaults,
            previousTranslations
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
        manifest.translatedOutline.orEmpty().mapTo(receipts) { it.`object` }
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
        val decoded = LayeredContent.json.decodeFromString<Releases>(
            bytes.decodeToString(throwOnInvalidSequence = true)
        )
        val active = decoded.active?.normalize()
        val previous = decoded.previous?.normalize()
        if (decoded.active?.defaults == null && active != null && previous != null &&
            active.arabic.access.manifestSHA256 == previous.arabic.access.manifestSHA256
        ) {
            val revisions = previous.translations.filter { (id, layer) ->
                active.translations[id]?.access?.manifestSHA256 != layer.access.manifestSHA256
            }
            return Releases(active.copy(previousTranslations = revisions), null)
        }
        return Releases(active, previous)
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
