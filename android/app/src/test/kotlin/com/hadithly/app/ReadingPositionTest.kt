package com.hadithly.app

import com.hadithly.app.core.data.GuestReadingProgressDraft
import com.hadithly.app.core.data.GuestMergePlanner
import com.hadithly.app.core.data.ReadingLayout
import com.hadithly.app.core.data.ReadingPosition
import com.hadithly.app.core.data.ReadingPositionAnchor
import com.hadithly.app.core.data.ReadingPositionAnchorLocation
import com.hadithly.app.core.data.ReadingPositionPage
import com.hadithly.app.core.data.ReadingPositionResolver
import com.hadithly.app.core.data.ReadingPositionTopology
import com.hadithly.app.core.data.ReadingWidthClass
import com.hadithly.app.core.data.ReaderTarget
import com.hadithly.app.core.data.ReaderTargetResolver
import com.hadithly.app.core.data.ReaderTargetSource
import com.hadithly.app.core.data.toWireMap
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Test

class ReadingPositionTest {
    private val json = Json { ignoreUnknownKeys = true; encodeDefaults = true }

    private fun position(
        contentVersion: String = "cv1:content-a",
        layoutSignature: String = "ls1:layout-a",
        volumeId: String = "1",
        updatedAt: Double = 2_000.0,
    ) = ReadingPosition(
        anchor = ReadingPositionAnchor("sunnah_now", "bukhari", "50"),
        contentVersion = contentVersion,
        volumeId = volumeId,
        chapterId = "10",
        pageKey = "pg1:page-a",
        displayPageIndex = 2.0,
        rawPageOffset = 144.5,
        normalizedOffset = 0.375,
        layoutSignature = layoutSignature,
        updatedAt = updatedAt,
    )

    @Test
    fun `wire round trip uses Double numbers`() {
        val encoded = json.encodeToString(ReadingPosition.serializer(), position())
        val objectValue = json.parseToJsonElement(encoded).jsonObject
        assertEquals("1.0", objectValue.getValue("schemaVersion").jsonPrimitive.content)
        assertEquals("2.0", objectValue.getValue("displayPageIndex").jsonPrimitive.content)
        assertEquals(position(), json.decodeFromString<ReadingPosition>(encoded))
        assertEquals(1.0, position().toWireMap()["schemaVersion"])
        assertEquals(2.0, position().toWireMap()["displayPageIndex"])
    }

    @Test(expected = IllegalArgumentException::class)
    fun `decoder rejects an unsupported version`() {
        val encoded = json.encodeToString(ReadingPosition.serializer(), position())
            .replace("\"schemaVersion\":1.0", "\"schemaVersion\":2.0")
        json.decodeFromString<ReadingPosition>(encoded)
    }

    @Test
    fun `layout signature matches golden vector and changes with pagination`() {
        val base = ReadingLayout(
            locale = "ur-PK",
            arabicVisible = true,
            translationVisible = true,
            arabicFontId = "noto-naskh-arabic",
            arabicFontSize = 26.0,
            widthClass = ReadingWidthClass.COMPACT,
            paginationVersion = 1.0,
        )
        assertEquals("ls1:324f02d0222d25b14b33ac33e3f409d48d042d041e38bdf9b987b93a29ba7442", base.signature)
        assertEquals("ls1:5e6477f966a2823a901d1c220b3b49996345a4faf2a666ba4320f7ff3e5e997d", base.copy(arabicMargin = 12, translationMargin = 16).signature)
        assertNotEquals(base.signature, base.copy(paginationVersion = 2.0).signature)
        val custom = base.copy(arabicBold = true, arabicSpacing = -20, translationBold = true, translationSpacing = 40)
        assertEquals("ls1:3dc3bf86fd4d116ffe9d59e5532ae9acd4b10c6da4de10db9424aa2cb94f7867", custom.signature)
        assertNotEquals(base.signature, custom.signature)
        assertNotEquals(base.signature, base.copy(translationMargin = 12).signature)
        assertNotEquals(base.signature, base.copy(translationTracking = 8).signature)
        assertNotEquals(base.signature, base.copy(translationWordSpacing = 24).signature)
        assertEquals("ls1:ab78f84d4b04c2011f6bac355af370962ed42d215130c19fd13baab92ddc2721", base.copy(translationJustified = true).signature)
        assertEquals("ls1:55b8520f19a94dde67b6fa4f01c41f9cb2c86c9449fb5c4d6b615524209819c3", base.copy(arabicJustified = true).signature)
        assertEquals("ls1:93a03a87ea9480e94b16c62f0bf4f979102c3ad01cc9a244fd23e05edc43631d", base.copy(arabicWordSpacing = 24).signature)
        assertNotEquals(base.signature, base.copy(arabicMargin = 12).signature)
        assertNotEquals(base.copy(arabicMargin = 12).signature, base.copy(translationMargin = 12).signature)
    }

    @Test fun oldGeometryAndTranslationSizeUseSemanticAnchorWithoutRewritingPosition() {
        val small = ReadingLayout("ur-PK", true, true, "noto-naskh-arabic", 26.0, ReadingWidthClass.COMPACT, 1.0, 14.0)
        val large = small.copy(translationFontSize = 22.0)
        val otherFont = large.copy(translationFontId = "literata")
        assertNotEquals(small.signature, large.signature)
        assertNotEquals(large.signature, otherFont.signature)
        assertEquals("ls1:389ae8670db5f8169ecaf67324ffaa6df9c8c2a4fadfdad80a22f511d4519dd8", otherFont.signature)
        val legacy = position(layoutSignature = "ls1:7bfbec6f3b66f12f662f28de140565cff6e4b521c0cd3f1c6deac9fb49b31b0d")
        val page = ReadingPositionPage(legacy.pageKey, legacy.displayPageIndex, listOf(ReadingPositionAnchorLocation(legacy.anchor, "1", "10")))
        for (signature in listOf(small.signature, large.signature, otherFont.signature)) {
            val result = ReadingPositionResolver.resolve(legacy, ReadingPositionTopology(legacy.contentVersion, signature, listOf(page)))
            assertEquals(ReadingPositionResolver.Kind.SEMANTIC, result.kind)
            assertEquals(legacy.anchor, result.anchor)
            assertEquals(legacy.normalizedOffset, result.normalizedOffset, 0.0)
            assertEquals(0.0, result.rawPageOffset, 0.0)
        }
        assertEquals(144.5, legacy.rawPageOffset, 0.0)
    }

    @Test
    fun `content and layout changes use the semantic anchor`() {
        val page = ReadingPositionPage(
            pageKey = "pg1:page-a",
            displayPageIndex = 4.0,
            anchors = listOf(ReadingPositionAnchorLocation(position().anchor, "1", "10")),
        )
        val changedContent = ReadingPositionResolver.resolve(
            position(), ReadingPositionTopology("cv1:content-b", "ls1:layout-a", listOf(page)),
        )
        val changedLayout = ReadingPositionResolver.resolve(
            position(), ReadingPositionTopology("cv1:content-a", "ls1:layout-b", listOf(page)),
        )
        assertEquals(ReadingPositionResolver.Kind.SEMANTIC, changedContent.kind)
        assertEquals(4.0, changedContent.displayPageIndex, 0.0)
        assertEquals(0.375, changedContent.normalizedOffset, 0.0)
        assertEquals(ReadingPositionResolver.Kind.SEMANTIC, changedLayout.kind)
    }

    @Test
    fun `missing anchor chooses nearest and resets offset`() {
        val anchors = listOf("1", "49", "80").map {
            ReadingPositionAnchorLocation(
                ReadingPositionAnchor("sunnah_now", "bukhari", it),
                if (it == "1") "1" else "2",
                null,
            )
        }
        val resolved = ReadingPositionResolver.resolve(
            position(volumeId = "2"),
            ReadingPositionTopology(
                "changed", "changed",
                listOf(ReadingPositionPage("pg1:new", 3.0, anchors)),
            ),
        )
        assertEquals(ReadingPositionResolver.Kind.NEAREST, resolved.kind)
        assertEquals("49", resolved.anchor?.providerHadithId)
        assertEquals(0.0, resolved.normalizedOffset, 0.0)
    }

    @Test
    fun `legacy guest progress migrates at offset zero`() {
        val legacy = GuestReadingProgressDraft(
            collectionSlug = "bukhari",
            collectionName = "Bukhari",
            hadithId = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
            volumeId = "2",
            hadithNumber = "57",
            updatedAt = 5_000.0,
        )
        val migrated = legacy.readingPosition
        assertEquals("57", migrated?.anchor?.providerHadithId)
        assertEquals("2", migrated?.volumeId)
        assertEquals(0.0, migrated?.rawPageOffset ?: -1.0, 0.0)
        assertEquals(5_000.0, migrated?.updatedAt ?: -1.0, 0.0)
        assertEquals(
            "0",
            ReadingPosition.legacy("muslim", "0", "1", 5_000.0)?.anchor?.providerHadithId,
        )
    }

    @Test
    fun `guest merge carries the complete newest V1 position`() {
        val older = position(updatedAt = 1_000.0)
        val newer = position(contentVersion = "cv1:content-b", updatedAt = 2_000.0)
        val payload = GuestMergePlanner.makePayload(
            progress = listOf(
                GuestReadingProgressDraft(
                    collectionSlug = "bukhari",
                    collectionName = "Bukhari",
                    hadithId = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
                    updatedAt = 1_000.0,
                    position = older,
                ),
                GuestReadingProgressDraft(
                    collectionSlug = "bukhari",
                    collectionName = "Bukhari",
                    hadithId = "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
                    updatedAt = 2_000.0,
                    position = newer,
                ),
            ),
        )
        assertEquals(listOf(newer), payload.readingProgress.mapNotNull { it.readingPosition })
    }

    @Test
    fun `target resolver restores only a matching private position`() {
        val restored = ReaderTargetResolver.resolve(
            ReaderTarget(ReaderTargetSource.CONTINUE_READING, "bukhari", "1", position()),
        )
        assertEquals("50", restored.hadithNumber)
        assertEquals(0.375, restored.position?.normalizedOffset ?: -1.0, 0.0)

        val publicTarget = ReaderTargetResolver.resolve(
            ReaderTarget(ReaderTargetSource.TODAY, "muslim", "7", position()),
        )
        assertEquals("7", publicTarget.hadithNumber)
        assertEquals(null, publicTarget.position)

        val sameCollectionDaily = ReaderTargetResolver.resolve(
            ReaderTarget(ReaderTargetSource.TODAY, "bukhari", "7", position())
        )
        assertEquals("7", sameCollectionDaily.hadithNumber)
        assertEquals(null, sameCollectionDaily.position)
    }
}
