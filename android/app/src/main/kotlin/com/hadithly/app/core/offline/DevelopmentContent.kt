package com.hadithly.app.core.offline

import com.hadithly.app.core.data.CollectionOutlineResult
import com.hadithly.app.core.data.OutlineVolume
import com.hadithly.app.core.data.ReaderHadith
import com.hadithly.app.core.data.ReaderPageResult
import com.hadithly.app.core.data.ReaderTranslation
import kotlinx.serialization.Serializable

internal object DevelopmentContent {
    const val SLUG = "hadeethenc-pilot"
    const val NAME = "HadeethEnc · Curated pilot"
    const val RIGHTS_ID = "hadeethenc-free-pilot-2026-11-29"
    val identity = Regex("[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}")
    val digest = Regex("[0-9a-f]{64}")
    val version = Regex("od2:[0-9a-f]{64}")
    private val localBackend = Regex("http://(?:127\\.0\\.0\\.1|localhost):[0-9]+/?")

    fun isLocalBackend(url: String): Boolean = localBackend.matches(url)

    fun objectUrl(url: String?, kind: String, hash: String): Boolean =
        url == "http://127.0.0.1:8745/$kind-$hash.json"

    fun outline(count: Int) = CollectionOutlineResult(
        volumes = listOf(OutlineVolume(volumeId = "1", title = NAME, hadithCount = count.toDouble())),
    )

    fun page(hadith: ReaderHadith, index: Int, manifest: OfflineManifest) = ReaderPageResult(
        items = listOf(hadith),
        page = (index + 1).toDouble(),
        pageSize = 1.0,
        totalPages = manifest.chunks.size.toDouble(),
        hasMore = index + 1 < manifest.chunks.size,
        contentVersion = "cv1:${manifest.contentVersion.substring(4)}",
        paginationVersion = 1.0,
        pageKey = "pg1:${manifest.chunks[index].sha256}",
    )
}

@Serializable
data class DevelopmentContentChunk(
    val number: String,
    val canonicalId: String,
    val byteSize: Double,
    val sha256: String,
    val downloadUrl: String,
)

@Serializable
data class PublisherEdition(
    val text: String? = null,
    val source: Source,
    val rights: Rights,
    val grades: List<Grade>,
) {
    @Serializable
    data class Source(
        val publisher: String,
        val edition: String,
        val version: String,
        val collection: String,
        val number: String,
        val url: String,
        val snapshotUrl: String,
        val snapshotSHA256: String,
    ) {
        val label: String get() = "$publisher $version"
    }

    @Serializable
    data class Rights(
        val id: String,
        val display: Boolean,
        val offline: Boolean,
        val freeAccess: Boolean,
        val terms: String,
        val policy: String,
    )

    @Serializable
    data class Grade(val scope: String, val label: String, val attributedTo: String)

    fun isValid(locale: String, number: String): Boolean =
        source.publisher == "HadeethEnc.com" && source.edition == "hadeethenc-$locale" &&
            source.collection == "encyclopedia" && source.number == number &&
            source.version.matches(Regex("v[0-9]+\\.[0-9]+\\.[0-9]+")) &&
            source.url == "https://hadeethenc.com/$locale/browse/hadith/$number" &&
            source.snapshotUrl == "https://hadeethenc.com/downloads/sqlite/$locale.sqlite.zip" &&
            DevelopmentContent.digest.matches(source.snapshotSHA256) &&
            rights.id == DevelopmentContent.RIGHTS_ID && rights.display && rights.offline && rights.freeAccess &&
            rights.terms == "https://hadeethenc.com/en/home" && rights.policy.startsWith("https://github.com/IslamHouse-API/") &&
            grades.isNotEmpty() && grades.all {
                it.scope == "editorial-entry" && it.label.isNotBlank() && it.attributedTo == source.publisher
            } && if (locale == "ar") text == null else !text.isNullOrBlank()

    fun translation(canonicalId: String): ReaderTranslation? {
        val content = text ?: return null
        return ReaderTranslation(
            translationId = "${source.edition}:${source.version}:$canonicalId",
            translation = content,
            source = "official",
            sourceLabel = source.label,
            sourceReferenceUrl = source.url,
            cached = true,
        )
    }
}
