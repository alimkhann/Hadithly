package com.hadithly.app

import com.hadithly.app.core.offline.LayeredAccess
import com.hadithly.app.core.offline.LayeredArtifact
import com.hadithly.app.core.offline.LayeredContent
import com.hadithly.app.core.offline.LayeredIndexEntry
import com.hadithly.app.core.offline.LayeredManifest
import com.hadithly.app.core.offline.LayeredPassage
import com.hadithly.app.core.offline.LayeredPassageGrade
import kotlinx.serialization.encodeToString
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class LayeredContentTest {
    @Test
    fun readerKeepsLongPublisherAssessmentsWithoutNormalizingThem() {
        val label = "نص ".repeat(60)
        val source = "https://example.invalid/assessment"
        val row = """
            {"canonicalId":"sample","sourceRecordId":"1","text":"نص","bookId":"book",
             "grades":[],"printedNumbers":[],"publisherDetails":{"title":"","explanation":"",
             "gradeLabel":"$label","sourceUrl":"$source","attribution":"credit","categories":[]}}
        """.trimIndent()
        val passage = LayeredContent.json.decodeFromString<LayeredPassage>(row)
        val expected = LayeredPassageGrade("unknown", label, "Publisher", source)
        assertEquals(listOf(expected), passage.readerGrades("Publisher"))
        assertTrue(passage.grades?.isEmpty() == true)
        assertTrue(passage.readerGrades(" ").isEmpty())
        assertTrue(passage.copy(grades = null).readerGrades("Publisher").isEmpty())
        val existing = listOf(expected.copy(authority = "Named assessor"))
        assertEquals(existing, passage.copy(grades = existing).readerGrades("Publisher"))
        val invalidRows = listOf(
            row.replace(source, "http://example.invalid"),
            row.replace(label, " ")
        )
        for (invalid in invalidRows) {
            val decoded = LayeredContent.json.decodeFromString<LayeredPassage>(invalid)
            assertTrue(decoded.readerGrades("Publisher").isEmpty())
        }
    }

    @Test
    fun verifiedRangeSeparatesRepeatedAndUnnumberedPassages() {
        val repeated = """
            {"canonicalId":"passage-a","sourceRecordId":"edition-a","text":"ص",
              "bookId":"book-1","grades":[],"printedNumbers":[{"scheme":"print","label":"7"}]}
        """.trimIndent()
        val duplicate = repeated.replace("passage-a", "passage-b").replace("edition-a", "edition-b")
        val unnumbered = """
            {"canonicalId":"passage-c","sourceRecordId":"edition-c","text":"نص",
              "bookId":"book-1","grades":[],"printedNumbers":[],
              "publisherDetails":{"title":"العنوان","explanation":"شرح","gradeLabel":"صحيح",
              "attribution":"الناشر","sourceOrder":3,"hints":"[\"\\u5b66\\u3073\"]","wordMeanings":"[{\"word\":\"لفظ\",\"meaning\":\"معنى\"}]",
              "categories":[{"id":4,"title":"باب","parentId":2}]}}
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
        assertEquals(null, passages[0].publisherDetails)
        assertEquals(
            listOf("صحيح", "الناشر", "شرح", "学び", "لفظ — معنى"),
            passages[2].publisherDetails?.sourceLines
        )
        assertEquals(2, passages[2].publisherDetails?.categories?.first()?.parentId)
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
    fun sourceOrderArabicManifestRetainsPublisherOrderDeclaration() {
        val digest = "a".repeat(64)
        val artifact = """{"sha256":"$digest","byteSize":1}"""
        val payload = """
            {"format":"hadithly-offline-manifest","schemaVersion":3,"kind":"base",
              "collectionId":"source-order","collectionName":"Synthetic source order","locale":"ar",
              "edition":{"editionId":"sample","publisher":"Synthetic publisher","revision":"1",
                "sourceUrl":"https://example.invalid/edition","snapshotSHA256":"$digest"},
              "minAppVersion":"0.1.0","passageCount":3,"passageOrder":"source",
              "license":{"sourceKey":"synthetic","sourceName":"Synthetic publisher",
                "sourceUrl":"https://example.invalid/terms","terms":{"kind":"verified",
                  "licenseName":"Synthetic fixture","licenseUrl":"https://example.invalid/terms",
                  "permitsDisplay":true,"permitsRedistribution":true,
                  "permitsOfflineDistribution":true,"verifiedAt":1}},
              "outline":[{"volumeId":"volume-1","count":3,"object":$artifact}],
              "shards":[{"volumeId":"volume-1","count":3,"firstPosition":1,
                "index":$artifact,"pack":$artifact}]}
        """.trimIndent()

        val manifest = LayeredContent.json.decodeFromString<LayeredManifest>(payload)
        manifest.validate("source-order", "0.1.0")
        assertTrue(
            LayeredContent.json.encodeToString(manifest).contains("\"passageOrder\":\"source\"")
        )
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
