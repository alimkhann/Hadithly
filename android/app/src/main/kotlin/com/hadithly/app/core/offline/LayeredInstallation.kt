package com.hadithly.app.core.offline

import com.hadithly.app.core.data.ReadingPositionAnchor
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import kotlinx.coroutines.Dispatchers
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
            read(collection)?.active?.selection(locale, now())?.also {
                it.validate(collection, locale, appVersion, now())
            }
        }

    /** Uncommitted objects may be reused on retry. Offline reading requires a committed receipt. */
    suspend fun install(
        selection: LayeredSelection,
        locale: String?,
        fetch: FetchLayeredArtifact,
        check: CheckLayeredAccess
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
            val missingArabic = missingBytes(listOf(base.manifest))
            val outline = base.manifest.outline.orEmpty()
            val digest = selection.arabicContentSHA256
            val needsArabic = missingArabic > 0 || current?.active?.arabicContentSHA256 != digest ||
                outline.indices.any { readContents(digest, it) == null }
            val need = missingArabic + missingBytes(listOfNotNull(selection.translation?.manifest))
            val available = availableBytes(root)
            if (available != null && available < need + 8 * 1024 * 1024) {
                throw IOException("Insufficient space for layered installation")
            }

            if (needsArabic) {
                val headings = outline.map { shard ->
                    val bytes = ensureObject(shard.`object`, base.access, base.access, fetch)
                    LayeredContent.headings(bytes, shard)
                }
                val summaries = mutableMapOf<String, MutableMap<String, LayeredHeadingSummary>>()
                for ((index, shard) in base.manifest.shards.withIndex()) {
                    val rows = verifyShard(shard, base.access, base.access, true, fetch)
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
                    verifyShard(shard, base.access, translation.access, false, fetch)
                }
            }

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
        recordWrites.withLock {
            val current = read(collection) ?: return@withLock null
            val checkedAt = now()

            fun renewed(edition: Edition?): Edition? {
                if (edition == null ||
                    edition.arabic.access.manifestSHA256 != base.access.manifestSHA256
                ) {
                    return edition
                }
                if (access == null || access.arabic.manifestSHA256 != base.access.manifestSHA256 ||
                    !access.arabic.allowsReading(checkedAt)
                ) {
                    return null
                }
                val translations = edition.translations.toMutableMap()
                if (locale != null && translation != null &&
                    translations[locale]?.access?.manifestSHA256 ==
                    translation.access.manifestSHA256
                ) {
                    val refreshed = access.translation?.takeIf {
                        it.manifestSHA256 == translation.access.manifestSHA256 &&
                            it.allowsReading(checkedAt)
                    }
                    if (refreshed == null) {
                        translations.remove(locale)
                    } else {
                        translations[locale] = translation.copy(access = refreshed)
                    }
                }
                return edition.copy(
                    arabic = edition.arabic.copy(access = access.arabic),
                    translations = translations
                )
            }

            val active = renewed(current.active)
            val previous = renewed(current.previous)
            if (active == null &&
                previous == null
            ) {
                Files.deleteIfExists(recordFile(collection).toPath())
            } else {
                write(Releases(active, previous), collection)
            }
            active?.takeIf { it.arabic.access.manifestSHA256 == base.access.manifestSHA256 }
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
                if (missingBytes(manifests) != 0L) return@withContext false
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
        val summaries = edition.arabic.manifest.outline.orEmpty().indices.mapTo(mutableSetOf()) {
            contentsName(edition.arabicContentSHA256, it)
        }
        return manifests.flatMapTo(summaries) { manifest ->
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
        readAlias(file, arabic)?.takeIf { it.legacyAnchor == anchor }
    }

    suspend fun savedCanonicalAlias(id: String, arabic: LayeredAccess): LayeredPassageLocation? =
        withContext(Dispatchers.IO) {
            val file = canonicalAliasFile(id, arabic) ?: return@withContext null
            readAlias(file, arabic)?.takeIf { it.canonicalId == id }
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
            !access.arabic.allowsReading(now())
        ) {
            return null
        }
        val translations = current?.takeIf {
            it.arabicContentSHA256 == selection.arabicContentSHA256
        }
            ?.translations.orEmpty().toMutableMap()
        selection.translation?.let { requested ->
            val receipt = access.translation ?: return null
            if (receipt.manifestSHA256 != requested.access.manifestSHA256 ||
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
        fetch: FetchLayeredArtifact
    ): List<LayeredPassage> {
        val index = ensureObject(shard.index, base, layer, fetch)
        val entries = LayeredContent.index(index, shard)
        val pack = ensureObject(shard.pack, base, layer, fetch)
        return entries.mapIndexed { position, entry ->
            LayeredContent.passage(
                pack,
                entry,
                endOfPack = position == entries.lastIndex,
                arabic = arabic
            )
        }
    }

    private fun missingBytes(manifests: List<LayeredManifest>): Long {
        val receipts = mutableSetOf<LayeredArtifact>()
        for (manifest in manifests) {
            for (shard in manifest.shards) {
                receipts.add(shard.index)
                receipts.add(shard.pack)
            }
            manifest.outline.orEmpty().mapTo(receipts) { it.`object` }
        }
        return receipts.sumOf { if (stored(it) == null) it.byteSize.toLong() else 0L }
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
