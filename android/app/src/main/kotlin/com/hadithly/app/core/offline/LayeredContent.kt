@file:kotlinx.serialization.UseSerializers(LayeredWireInt::class)

package com.hadithly.app.core.offline

import com.hadithly.app.core.data.ReadingPositionAnchor
import java.net.URI
import java.security.MessageDigest
import kotlinx.serialization.KSerializer
import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import kotlinx.serialization.SerializationException
import kotlinx.serialization.descriptors.PrimitiveKind
import kotlinx.serialization.descriptors.PrimitiveSerialDescriptor
import kotlinx.serialization.encodeToString
import kotlinx.serialization.encoding.Decoder
import kotlinx.serialization.encoding.Encoder
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonDecoder
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.doubleOrNull

internal object LayeredWireInt : KSerializer<Int> {
    override val descriptor = PrimitiveSerialDescriptor("LayeredWireInt", PrimitiveKind.INT)

    override fun deserialize(decoder: Decoder): Int {
        if (decoder !is JsonDecoder) return decoder.decodeInt()
        val primitive = decoder.decodeJsonElement() as? JsonPrimitive
        val number = primitive?.takeUnless { it.isString }?.doubleOrNull
        if (number == null || number !in Int.MIN_VALUE.toDouble()..Int.MAX_VALUE.toDouble() ||
            number % 1.0 != 0.0
        ) {
            throw SerializationException("Expected an integral layered content number")
        }
        return number.toInt()
    }

    override fun serialize(encoder: Encoder, value: Int) = encoder.encodeInt(value)
}

@Serializable
internal data class LayeredArtifact(val sha256: String, val byteSize: Int) {
    fun isValid(limit: Int): Boolean = LayeredContent.isDigest(sha256) && byteSize in 1..limit

    fun verify(bytes: ByteArray) {
        require(bytes.size == byteSize && LayeredContent.digest(bytes) == sha256) {
            "Invalid layered artifact digest or size"
        }
    }
}

@Serializable
data class LayeredEdition(
    val editionId: String,
    val publisher: String,
    val sourceUrl: String,
    val revision: String,
    val snapshotSHA256: String
)

@Serializable
internal data class LayeredLicense(
    val sourceKey: String,
    val sourceName: String,
    val sourceUrl: String,
    val terms: Terms
) {
    @Serializable
    data class Terms(
        val kind: String,
        val licenseName: String? = null,
        val licenseUrl: String? = null,
        val permitsDisplay: Boolean? = null,
        val permitsRedistribution: Boolean? = null,
        val permitsOfflineDistribution: Boolean? = null,
        val verifiedAt: Double? = null
    ) {
        val allowsOffline: Boolean
            get() = kind == "verified" && permitsDisplay == true &&
                permitsRedistribution == true && permitsOfflineDistribution == true &&
                licenseName?.let { LayeredContent.label(it, 512) } == true &&
                licenseUrl?.let(LayeredContent::isSourceUrl) == true &&
                (verifiedAt ?: 0.0) > 0.0
    }

    val allowsOffline: Boolean
        get() = LayeredContent.label(sourceKey, 160) && LayeredContent.label(sourceName, 512) &&
            LayeredContent.isSourceUrl(sourceUrl) && terms.allowsOffline
}

@Serializable
internal data class LayeredManifest(
    val format: String,
    val schemaVersion: Int,
    val kind: String,
    val collectionId: String,
    val collectionName: String,
    val edition: LayeredEdition,
    val locale: String,
    val minAppVersion: String,
    val passageCount: Int,
    val license: LayeredLicense,
    val shards: List<PassageShard>,
    val outline: List<OutlineShard>? = null,
    val arabicContentSHA256: String? = null,
    val passageOrder: String? = null,
    val translatedOutline: List<TranslatedOutlineShard>? = null
) {
    @Serializable
    data class PassageShard(
        val volumeId: String,
        val count: Int,
        val index: LayeredArtifact,
        val pack: LayeredArtifact,
        val firstPosition: Int? = null,
        val arabicIndexSHA256: String? = null
    )

    @Serializable
    data class OutlineShard(val volumeId: String, val count: Int, val `object`: LayeredArtifact)

    @Serializable
    data class TranslatedOutlineShard(
        val volumeId: String,
        val arabicOutlineSHA256: String,
        val count: Int,
        val `object`: LayeredArtifact
    ) {
        fun matches(base: OutlineShard) =
            volumeId == base.volumeId && arabicOutlineSHA256 == base.`object`.sha256
    }

    fun validate(collection: String, appVersion: String) {
        require(
            format == "hadithly-offline-manifest" && schemaVersion == 3 &&
                collectionId == collection && LayeredContent.isId(collectionId) &&
                LayeredContent.label(
                    collectionName,
                    512
                ) && LayeredContent.isId(edition.editionId) &&
                LayeredContent.label(edition.publisher, 512) &&
                LayeredContent.isSourceUrl(edition.sourceUrl) &&
                LayeredContent.label(edition.revision, 160) &&
                LayeredContent.isDigest(edition.snapshotSHA256) &&
                appVersionPattern.matches(minAppVersion) && license.allowsOffline &&
                shards.size in 1..256 && passageCount in 1..(256 * 512)
        ) { "Invalid layered manifest" }
        require(OfflineModels.appVersionSatisfiesMinimum(appVersion, minAppVersion)) {
            "Layered manifest requires app version $minAppVersion"
        }
        require(LayeredContent.json.encodeToString(this).encodeToByteArray().size <= 128 * 1024) {
            "Layered manifest exceeds maximum size"
        }

        val base = kind == "base"
        if (base) {
            require(
                locale == "ar" && arabicContentSHA256 == null && outline != null &&
                    translatedOutline == null &&
                    (passageOrder == null || passageOrder == "source") &&
                    outline.size in 1..256 &&
                    outline.all {
                        LayeredContent.isId(it.volumeId) && it.count in 1..512 &&
                            it.`object`.isValid(256 * 1024)
                    }
            ) { "Invalid layered outline" }
        } else {
            require(
                kind == "pack" && locale.isNotEmpty() && locale.substringBefore('-') != "ar" &&
                    outline == null && passageOrder == null &&
                    arabicContentSHA256?.let(LayeredContent::isDigest) == true
            ) { "Invalid translation manifest" }
        }

        val indexes = mutableSetOf<String>()
        var count = 0
        for (shard in shards) {
            require(
                LayeredContent.isId(shard.volumeId) && shard.count in 1..512 &&
                    shard.index.isValid(128 * 1024) && shard.pack.isValid(2 * 1024 * 1024) &&
                    indexes.add(shard.index.sha256)
            ) { "Invalid layered shard" }
            if (base) {
                require(shard.firstPosition == count + 1 && shard.arabicIndexSHA256 == null) {
                    "Invalid Arabic shard order"
                }
            } else {
                require(
                    shard.firstPosition == null &&
                        shard.arabicIndexSHA256?.let(LayeredContent::isDigest) == true
                ) {
                    "Invalid translation shard dependency"
                }
            }
            count += shard.count
        }
        require(count == passageCount) { "Invalid layered passage count" }
    }

    private companion object {
        val appVersionPattern = Regex("[0-9]{1,4}\\.[0-9]{1,4}\\.[0-9]{1,4}")
    }
}

@Serializable
internal data class LayeredAccess(
    val manifestSHA256: String,
    val expiresAt: Double,
    val protectedAccountSubject: String? = null
) {
    fun allowsReading(now: Long): Boolean =
        LayeredContent.isDigest(manifestSHA256) && expiresAt.isFinite() && expiresAt > now
}

@Serializable
internal data class AuthorizedLayer(val manifest: LayeredManifest, val access: LayeredAccess)

@Serializable
internal data class LayeredSelection(
    val arabic: AuthorizedLayer,
    val arabicContentSHA256: String,
    val translation: AuthorizedLayer? = null,
    val artifactPath: String
) {
    fun canRefreshLocalTitleVariant(locale: String, hasExplicitTranslation: Boolean): Boolean {
        val pack = translation ?: return false
        val subject = arabic.access.protectedAccountSubject ?: return false
        val base = arabic.manifest.edition
        return !hasExplicitTranslation && locale == "en" &&
            pack.manifest.translatedOutline == null &&
            arabic.manifest.collectionId == "bukhari" && pack.manifest.collectionId == "bukhari" &&
            pack.manifest.locale == "en" && base.editionId == "sunnah-now-bukhari-ar" &&
            base.publisher == "Sunnah.now" && base.revision == "v0.1.1" &&
            pack.manifest.edition == base.copy(editionId = "sunnah-now-bukhari-en") &&
            pack.manifest.arabicContentSHA256 == arabicContentSHA256 &&
            pack.access.protectedAccountSubject == subject
    }

    fun adoptingLocalTitleVariant(candidate: AuthorizedLayer): LayeredSelection? {
        val classic = translation ?: return null
        if (!canRefreshLocalTitleVariant("en", false) ||
            candidate.manifest.translatedOutline.isNullOrEmpty() ||
            candidate.access.protectedAccountSubject != classic.access.protectedAccountSubject ||
            candidate.access.manifestSHA256 == classic.access.manifestSHA256 ||
            candidate.manifest.edition != classic.manifest.edition ||
            candidate.manifest.collectionId != classic.manifest.collectionId ||
            candidate.manifest.locale != classic.manifest.locale ||
            candidate.manifest.kind != classic.manifest.kind ||
            candidate.manifest.arabicContentSHA256 != arabicContentSHA256 ||
            candidate.manifest.license != classic.manifest.license ||
            candidate.manifest.passageCount != classic.manifest.passageCount ||
            candidate.manifest.shards != classic.manifest.shards
        ) {
            return null
        }
        return copy(translation = candidate)
    }

    fun validate(collection: String, locale: String?, appVersion: String, now: Long) {
        require(
            arabic.manifest.kind == "base" && LayeredContent.isDigest(arabicContentSHA256) &&
                artifactPath == "/content/layered/"
        ) { "Invalid Arabic selection" }
        arabic.manifest.validate(collection, appVersion)
        require(arabic.access.allowsReading(now)) { "Arabic delivery grant expired" }

        val selected = translation ?: return
        selected.manifest.validate(collection, appVersion)
        require(
            selected.manifest.kind == "pack" && selected.manifest.locale == locale &&
                selected.manifest.arabicContentSHA256 == arabicContentSHA256
        ) { "Translation does not match the Arabic selection" }
        require(selected.access.allowsReading(now)) { "Translation delivery grant expired" }

        selected.manifest.translatedOutline?.let { titles ->
            val base = arabic.manifest.edition
            val edition = selected.manifest.edition
            val subject = requireNotNull(arabic.access.protectedAccountSubject)
            require(
                locale == "en" && collection == "bukhari" &&
                    selected.access.protectedAccountSubject == subject &&
                    base.editionId == "sunnah-now-bukhari-ar" && base.publisher == "Sunnah.now" &&
                    base.revision == "v0.1.1" &&
                    edition == base.copy(editionId = "sunnah-now-bukhari-en") &&
                    titles.size in 1..256
            )
            val outline = arabic.manifest.outline.orEmpty()
            var previous = -1
            val objects = selected.manifest.shards.flatMap {
                listOf(it.pack.sha256, it.index.sha256)
            }.toMutableSet()
            for (title in titles) {
                val index = outline.indexOfFirst(title::matches)
                require(
                    index > previous && title.count in 1..outline[index].count &&
                        title.`object`.isValid(256 * 1024) && objects.add(title.`object`.sha256)
                )
                previous = index
            }
        }

        val arabicIndexes = arabic.manifest.shards.associateBy { it.index.sha256 }
        val translatedCounts = mutableMapOf<String, Int>()
        for (shard in selected.manifest.shards) {
            val index = requireNotNull(shard.arabicIndexSHA256)
            val base = requireNotNull(arabicIndexes[index])
            val translated = translatedCounts.getOrDefault(index, 0) + shard.count
            require(base.volumeId == shard.volumeId && translated <= base.count) {
                "Translation shard does not match the Arabic index"
            }
            translatedCounts[index] = translated
        }
    }
}

@Serializable
internal data class LayeredIndexEntry(
    val canonicalId: String,
    val offset: Int,
    val byteSize: Int,
    val sha256: String
)

@Serializable
internal data class LayeredHeading(
    val kind: Kind,
    val id: String,
    val title: String,
    val bookId: String? = null
) {
    @Serializable
    enum class Kind {
        @SerialName("volume")
        VOLUME,

        @SerialName("book")
        BOOK,

        @SerialName("chapter")
        CHAPTER
    }
}

@Serializable
data class LayeredPublisherDetails(
    val title: String,
    val explanation: String,
    val gradeLabel: String,
    val attribution: String,
    val hints: String? = null,
    val wordMeanings: String? = null,
    val reference: String? = null,
    val sourceUrl: String? = null,
    val sourceOrder: Int? = null,
    val arabicRevision: Int? = null,
    val normalizedTitle: String? = null,
    val normalizedText: String? = null,
    val normalizedExplanation: String? = null,
    val sourceCurrentFlag: Int? = null,
    val categories: List<Category>
) {
    @Serializable
    data class Category(
        val id: Int,
        val title: String,
        val parentId: Int? = null,
        val order: Int? = null
    )

    val sourceLines: List<String>
        get() = (
            listOfNotNull(gradeLabel, attribution, reference, explanation) +
                publisherLines(hints) + publisherLines(wordMeanings)
            ).filter { it.isNotBlank() }

    private fun publisherLines(raw: String?): List<String> {
        if (raw.isNullOrBlank()) return emptyList()
        val parsed = runCatching { LayeredContent.json.parseToJsonElement(raw) }.getOrNull()
        if (parsed !is JsonArray) return listOf(raw)
        return parsed.mapNotNull { value ->
            when (value) {
                is JsonPrimitive -> value.takeIf { it.isString }?.content
                is JsonObject -> {
                    val word = (value["word"] as? JsonPrimitive)?.takeIf { it.isString }?.content
                    val meaning = (value["meaning"] as? JsonPrimitive)?.takeIf {
                        it.isString
                    }?.content
                    if (word == null || meaning == null) null else "$word — $meaning"
                }
                else -> null
            }
        }.takeIf { it.size == parsed.size } ?: listOf(raw)
    }
}

private val primaryNumberSchemes = setOf(
    "fawaz", "sunnah-now", "sunnah-com", "hadeethenc", "mhashim6", "openiti-edition-number",
    "rowad-kk-forty", "nauan-riyadh-2015", "mukhtasar-print", "tajrid-print"
)

internal fun Iterable<LayeredPassage.PrintedNumber>.primaryPrintedNumber(): String? {
    var primary: LayeredPassage.PrintedNumber? = null
    for (number in this) {
        if (number.scheme !in primaryNumberSchemes) continue
        if (primary != null && primary != number) return null
        primary = number
    }
    return primary?.label
}

@Serializable
internal data class LayeredPassage(
    val canonicalId: String,
    val sourceRecordId: String,
    val text: String,
    val printedNumbers: List<PrintedNumber>,
    val bookId: String? = null,
    val chapterId: String? = null,
    val grades: List<LayeredPassageGrade>? = null,
    val publisherDetails: LayeredPublisherDetails? = null
) {
    @Serializable
    data class PrintedNumber(val scheme: String, val label: String)

    val primaryPrintedNumber: String?
        get() = printedNumbers.primaryPrintedNumber()

    fun readerGrades(publisher: String): List<LayeredPassageGrade> {
        if (grades == null || grades.isNotEmpty()) return grades.orEmpty()
        val details = publisherDetails ?: return grades
        val url = details.sourceUrl ?: return grades
        if (!LayeredContent.label(details.gradeLabel, 256_000) ||
            !LayeredContent.label(publisher, 512) || !LayeredContent.isSourceUrl(url)
        ) {
            return grades
        }
        return listOf(LayeredPassageGrade("unknown", details.gradeLabel, publisher, url))
    }
}

@Serializable
data class LayeredPassageGrade(
    val grade: String,
    val label: String,
    val authority: String,
    val sourceUrl: String
)

internal object LayeredContent {
    val json = Json
    private val stableId = Regex("[a-z0-9][a-z0-9-]{0,79}")
    private val sha256 = Regex("[0-9a-f]{64}")
    private val hex = "0123456789abcdef"

    fun isDigest(value: String): Boolean = sha256.matches(value)
    fun isId(value: String): Boolean = stableId.matches(value)
    fun isSourceUrl(value: String): Boolean {
        val url = runCatching { URI(value) }.getOrNull() ?: return false
        return value.length <= 2048 && url.scheme == "https" && !url.host.isNullOrEmpty() &&
            url.rawUserInfo == null
    }

    fun label(value: String, limit: Int): Boolean =
        value.length <= limit && '\u0000' !in value && value.isNotBlank()

    fun digest(bytes: ByteArray): String {
        val hash = MessageDigest.getInstance("SHA-256").digest(bytes)
        return buildString(hash.size * 2) {
            for (byte in hash) {
                val value = byte.toInt() and 0xff
                append(hex[value ushr 4])
                append(hex[value and 0x0f])
            }
        }
    }

    fun index(bytes: ByteArray, shard: LayeredManifest.PassageShard): List<LayeredIndexEntry> {
        shard.index.verify(bytes)
        val rows = json.decodeFromString<List<LayeredIndexEntry>>(
            bytes.decodeToString(throwOnInvalidSequence = true)
        )
        require(rows.size == shard.count) { "Invalid layered index count" }
        val ids = mutableSetOf<String>()
        var expectedOffset = 1
        for (row in rows) {
            require(
                isId(row.canonicalId) && ids.add(row.canonicalId) && isDigest(row.sha256) &&
                    row.byteSize in 1..256_000 && row.offset == expectedOffset &&
                    row.byteSize < shard.pack.byteSize - expectedOffset
            ) { "Invalid layered byte range" }
            expectedOffset += row.byteSize + 1
        }
        require(expectedOffset == shard.pack.byteSize) { "Invalid layered pack framing" }
        return rows
    }

    fun passage(
        pack: ByteArray,
        entry: LayeredIndexEntry,
        endOfPack: Boolean,
        arabic: Boolean
    ): LayeredPassage {
        require(
            entry.offset in 1 until pack.size &&
                entry.byteSize in 1 until pack.size - entry.offset &&
                pack.first() == '['.code.toByte() && pack.last() == ']'.code.toByte()
        ) { "Invalid layered passage range" }
        val start = entry.offset
        val end = start + entry.byteSize
        require(
            pack[start - 1] == (if (start == 1) '[' else ',').code.toByte() &&
                pack[end] == (if (endOfPack) ']' else ',').code.toByte()
        ) { "Invalid layered passage framing" }
        val bytes = pack.copyOfRange(start, end)
        require(digest(bytes) == entry.sha256) { "Invalid layered passage digest" }
        val row = json.decodeFromString<LayeredPassage>(
            bytes.decodeToString(throwOnInvalidSequence = true)
        )
        val validKind = if (arabic) {
            row.bookId?.let(::isId) == true && row.grades != null
        } else {
            row.bookId == null && row.chapterId == null && row.grades == null
        }
        require(
            row.canonicalId == entry.canonicalId && label(row.sourceRecordId, 256) &&
                label(
                    row.text,
                    256_000
                ) && '\uFFFD' !in row.text && row.printedNumbers.size <= 16 &&
                row.printedNumbers.all { label(it.scheme, 80) && label(it.label, 128) } &&
                validKind && row.chapterId?.let(::isId) != false
        ) { "Invalid layered passage" }
        return row
    }

    @Serializable
    private data class ChapterTitle(val headingId: String, val title: String)

    fun chapterTitles(
        bytes: ByteArray,
        shard: LayeredManifest.TranslatedOutlineShard,
        headings: List<LayeredHeading>
    ): Map<String, String> {
        shard.`object`.verify(bytes)
        val titles = json.decodeFromString<List<ChapterTitle>>(
            bytes.decodeToString(throwOnInvalidSequence = true)
        )
        require(titles.size == shard.count)
        val chapters = headings.filter { it.kind == LayeredHeading.Kind.CHAPTER }.iterator()
        return titles.associate { row ->
            require(label(row.title, 512) && chapters.asSequence().any { it.id == row.headingId })
            row.headingId to row.title
        }
    }

    fun headings(bytes: ByteArray, shard: LayeredManifest.OutlineShard): List<LayeredHeading> {
        shard.`object`.verify(bytes)
        val rows = json.decodeFromString<List<LayeredHeading>>(
            bytes.decodeToString(throwOnInvalidSequence = true)
        )
        require(
            rows.size == shard.count && rows.all {
                val validParent = if (it.kind ==
                    LayeredHeading.Kind.CHAPTER
                ) {
                    it.bookId?.let(::isId) == true
                } else {
                    it.bookId == null
                }
                isId(it.id) && label(it.title, 512) && validParent
            }
        ) { "Invalid layered headings" }
        return rows
    }
}

@Serializable
internal data class LayeredCatalogPage(val items: List<Item>, val next: String? = null) {
    @Serializable
    data class Item(
        val collectionId: String,
        val collectionName: String,
        val editionId: String,
        val manifestSHA256: String,
        val passageCount: Int,
        val offlineAccessUntil: Double,
        val protectedAccountSubject: String? = null
    )
}

@Serializable
internal data class LayeredLocalePage(
    val items: List<Coverage>,
    val next: String? = null,
    val coverage: List<PublisherCoverage>? = null
) {
    @Serializable
    data class PublisherCoverage(
        val locale: String,
        val manifests: List<String>,
        val validUntil: Double,
        val publishedCount: Int? = null
    )

    @Serializable
    data class Coverage(
        val locale: String,
        val editionId: String,
        val publisher: String,
        val revision: String,
        val passageCount: Int,
        val manifestSHA256: String? = null,
        val isDefault: Boolean? = null
    )
}

@Serializable
internal data class LayeredReadingCoverage(
    val collectionId: String,
    val locale: String,
    val arabicAccess: LayeredAccess,
    val translationAccess: LayeredAccess,
    val total: Int,
    val translated: Int,
    val arabicMinAppVersion: String,
    val translationMinAppVersion: String
)

@Serializable
internal data class LayeredHostedSearch(
    val index: Index,
    val access: LayeredAccess,
    val locale: String,
    val publisher: String
) {
    @Serializable
    data class Index(
        val searchSchemaVersion: Int,
        val manifestSHA256: String,
        val indexSHA256: String,
        val byteSize: Int,
        val chunks: List<LayeredArtifact>
    ) {
        fun validate() {
            val block = 2 * 1024 * 1024
            require(
                searchSchemaVersion == 1 && LayeredContent.isDigest(manifestSHA256) &&
                    LayeredContent.isDigest(indexSHA256) && byteSize in 4096..(32 * 1024 * 1024) &&
                    chunks.size == (byteSize + block - 1) / block &&
                    chunks.withIndex().all { (offset, chunk) ->
                        chunk.isValid(block) &&
                            chunk.byteSize == minOf(block, byteSize - offset * block)
                    }
            ) { "Invalid hosted search index" }
        }
    }
}

@Serializable
data class LayeredPassageLocation(
    val canonicalId: String,
    val shard: Int,
    val row: Int,
    val indexSHA256: String,
    val volumeId: String,
    val savedHadithId: String? = null,
    val legacyAnchor: ReadingPositionAnchor? = null
)

@Serializable
internal data class LayeredHeadingSummary(
    val headingId: String,
    var count: Int,
    val first: Position
) {
    @Serializable
    data class Position(val canonicalId: String, val shard: Int, val row: Int)
}

@Serializable
internal data class LayeredReviewPage(val items: List<Item>, val next: String? = null) {
    @Serializable
    data class Item(val location: LayeredPassageLocation, val canonical: Boolean)
}
