package com.hadithly.app

import com.hadithly.app.core.offline.LayeredAccess
import com.hadithly.app.core.offline.LayeredArtifact
import com.hadithly.app.core.offline.LayeredContent
import com.hadithly.app.core.offline.LayeredIndexEntry
import com.hadithly.app.core.offline.LayeredManifest
import kotlinx.serialization.encodeToString
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class LayeredContentTest {
    @Test
    fun verifiedRangeSeparatesRepeatedAndUnnumberedPassages() {
        val repeated = """
            {"canonicalId":"passage-a","sourceRecordId":"edition-a","text":"ص",
              "bookId":"book-1","grades":[],"printedNumbers":[{"scheme":"print","label":"7"}]}
        """.trimIndent()
        val duplicate = repeated.replace("passage-a", "passage-b").replace("edition-a", "edition-b")
        val unnumbered = """
            {"canonicalId":"passage-c","sourceRecordId":"edition-c","text":"نص",
              "bookId":"book-1","grades":[],"printedNumbers":[]}
        """.trimIndent()
        val rows = listOf(repeated, duplicate, unnumbered)
        val pack = rows.joinToString(",", "[", "]").encodeToByteArray()
        val index = indexData(rows)
        val shard = LayeredManifest.PassageShard(
            volumeId = "vol-2",
            count = 3,
            index = receipt(index),
            pack = receipt(pack),
            firstPosition = 1
        )

        val entries = LayeredContent.index(index, shard)
        val passages = entries.mapIndexed { position, entry ->
            LayeredContent.passage(pack, entry, endOfPack = position == 2, arabic = true)
        }
        assertEquals(listOf("passage-a", "passage-b", "passage-c"), passages.map { it.canonicalId })
        assertEquals(listOf("7", "7"), passages.flatMap { it.printedNumbers }.map { it.label })
        assertTrue(passages.all { it.grades?.isEmpty() == true })
        assertThrows(IllegalArgumentException::class.java) {
            LayeredContent.index(index.copyOf(index.size - 1), shard)
        }

        val corrupt = pack.copyOf()
        val changedByte = entries[1].offset + 5
        corrupt[changedByte] = (corrupt[changedByte].toInt() xor 1).toByte()
        assertThrows(IllegalArgumentException::class.java) {
            LayeredContent.passage(corrupt, entries[1], endOfPack = false, arabic = true)
        }
    }

    @Test
    fun convexDecimalIntegersDecodeWithoutTruncation() {
        val digest = "a".repeat(64)
        val receipt = LayeredContent.json.decodeFromString<LayeredArtifact>(
            """{"sha256":"$digest","byteSize":117.0}"""
        )
        assertEquals(117, receipt.byteSize)
        assertThrows(IllegalArgumentException::class.java) {
            LayeredContent.json.decodeFromString<LayeredArtifact>(
                """{"sha256":"$digest","byteSize":117.1}"""
            )
        }
    }

    @Test
    fun offlineGrantDeadlineIsExclusive() {
        val access = LayeredAccess(manifestSHA256 = "a".repeat(64), expiresAt = 2000.0)
        assertTrue(access.allowsReading(1000L))
        assertFalse(access.allowsReading(2000L))
    }

    private fun indexData(rows: List<String>): ByteArray {
        var offset = 1
        val entries = rows.mapIndexed { index, row ->
            val bytes = row.encodeToByteArray()
            val entry = LayeredIndexEntry(
                listOf("passage-a", "passage-b", "passage-c")[index],
                offset,
                bytes.size,
                LayeredContent.digest(bytes)
            )
            offset += bytes.size + 1
            entry
        }
        return LayeredContent.json.encodeToString(entries).encodeToByteArray()
    }

    private fun receipt(bytes: ByteArray) =
        LayeredArtifact(LayeredContent.digest(bytes), bytes.size)
}
