package com.hadithly.app.core.offline

import com.hadithly.app.core.data.ReadingPosition
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import okio.Buffer

internal class RecentLayeredWindow private constructor(
    private val header: Header,
    private val objects: Map<String, ByteArray>
) {
    @Serializable
    private data class Header(
        val selection: LayeredSelection,
        val location: LayeredPassageLocation,
        val capturedAt: Long
    )

    val selection get() = header.selection
    val location get() = header.location
    val capturedAt get() = header.capturedAt
    val deadline = minOf(
        capturedAt.toDouble() + 86_400_000,
        selection.arabic.access.expiresAt,
        selection.translation?.access?.expiresAt ?: Double.MAX_VALUE
    )

    fun uses(digest: String) = digest == selection.arabic.access.manifestSHA256 ||
        digest == selection.translation?.access?.manifestSHA256

    fun contains(shard: Int, row: Int, volume: String) =
        location.shard == shard && location.row == row && location.volumeId == volume

    fun read(receipt: LayeredArtifact) =
        requireNotNull(objects[receipt.sha256]).also(receipt::verify)

    fun validate(position: ReadingPosition, locale: String?, appVersion: String, now: Long) {
        require(capturedAt in 1..now && now < deadline)
        require(selection.arabic.access.protectedAccountSubject == null)
        require(selection.translation?.access?.protectedAccountSubject == null)
        require(selection.translation?.manifest?.locale == locale)
        require(location.legacyAnchor == position.anchor && location.savedHadithId != null)
        require(location.volumeId == position.volumeId)
        require(position.contentVersion == "cv1:layered:" + selection.arabicContentSHA256)
        selection.validate(position.anchor.collectionSlug, locale, appVersion, now)
        val required = receipts(header, objects)
        require(required.size == objects.size)
        required.forEach { read(it) }
        val shard = selection.arabic.manifest.shards[location.shard]
        val index = LayeredContent.index(read(shard.index), shard)
        val row = requireNotNull(index.getOrNull(location.row))
        require(row.canonicalId == location.canonicalId)
        require(position.pageKey == "pg1:layered:" + row.sha256)
    }

    fun encode(): ByteArray {
        val metadata = LayeredContent.json.encodeToString(header).encodeToByteArray()
        val buffer = Buffer().writeInt(metadata.size).write(metadata)
        objects.values.forEach { buffer.writeInt(it.size).write(it) }
        require(buffer.size + 64 <= FILE_LIMIT)
        val payload = buffer.readByteArray()
        return Buffer().writeUtf8(LayeredContent.digest(payload)).write(payload).readByteArray()
    }

    companion object {
        const val MAX_BYTES = 4 * 1024 * 1024
        const val FILE_LIMIT = 6 * 1024 * 1024

        fun decode(bytes: ByteArray): RecentLayeredWindow {
            val buffer = Buffer().write(bytes)
            val digest = buffer.readUtf8(64)
            require(digest == LayeredContent.digest(buffer.snapshot().toByteArray()))
            val length = buffer.readInt()
            require(length in 1..FILE_LIMIT)
            val encoded = buffer.readUtf8(length.toLong())
            val header = LayeredContent.json.decodeFromString<Header>(encoded)
            val objects = mutableMapOf<String, ByteArray>()
            var remaining = MAX_BYTES
            while (!buffer.exhausted()) {
                val size = buffer.readInt()
                require(objects.size < 8 && size in 1..remaining)
                remaining -= size
                val data = buffer.readByteArray(size.toLong())
                require(objects.put(LayeredContent.digest(data), data) == null)
            }
            return RecentLayeredWindow(header, objects)
        }

        fun capture(
            selection: LayeredSelection,
            location: LayeredPassageLocation,
            capturedAt: Long,
            available: Map<String, ByteArray>
        ): RecentLayeredWindow {
            val header = Header(selection, location, capturedAt)
            val objects = receipts(header, available).associate { receipt ->
                receipt.sha256 to requireNotNull(available[receipt.sha256])
            }
            return RecentLayeredWindow(header, objects)
        }

        private fun receipts(
            header: Header,
            available: Map<String, ByteArray>
        ): List<LayeredArtifact> {
            val location = header.location
            val manifest = header.selection.arabic.manifest
            val shard = requireNotNull(manifest.shards.getOrNull(location.shard))
            require(shard.volumeId == location.volumeId)
            require(shard.index.sha256 == location.indexSHA256)
            val outline = requireNotNull(
                manifest.outline?.firstOrNull { it.volumeId == location.volumeId }
            )
            val result = mutableListOf(outline.`object`, shard.index, shard.pack)
            header.selection.translation?.let { pack ->
                val translated = pack.manifest.shards.asSequence().filter {
                    it.volumeId == location.volumeId && it.arabicIndexSHA256 == location.indexSHA256
                }.take(4).firstOrNull { candidate ->
                    result.add(candidate.index)
                    val bytes = requireNotNull(available[candidate.index.sha256])
                    val entries = LayeredContent.index(bytes, candidate)
                    entries.any { it.canonicalId == location.canonicalId }
                }
                result.add(requireNotNull(translated).pack)
            }
            require(result.sumOf { it.byteSize.toLong() } <= MAX_BYTES)
            require(result.distinctBy { it.sha256 }.size == result.size)
            return result
        }
    }
}

internal class RecentLayeredArtifacts {
    private val objects = linkedMapOf<String, ByteArray>()
    private var retainedBytes = 0

    @Synchronized
    fun remember(receipt: LayeredArtifact, bytes: ByteArray) {
        if (receipt.sha256 in objects || bytes.size > RecentLayeredWindow.MAX_BYTES) return
        while (retainedBytes + bytes.size > RecentLayeredWindow.MAX_BYTES) {
            retainedBytes -= objects.remove(objects.keys.first())!!.size
        }
        retainedBytes += bytes.size
        objects[receipt.sha256] = bytes
    }

    @Synchronized
    fun snapshot() = objects.toMap()
}
