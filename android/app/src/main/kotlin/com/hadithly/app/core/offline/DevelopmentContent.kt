package com.hadithly.app.core.offline

import com.hadithly.app.core.data.CollectionOutlineResult
import com.hadithly.app.core.data.OutlineVolume
import com.hadithly.app.core.data.ReaderHadith
import com.hadithly.app.core.data.ReaderPageResult
import com.hadithly.app.core.data.ReaderTranslation
import kotlinx.coroutines.flow.Flow
import kotlinx.serialization.Serializable

internal object DevelopmentContent {
    const val SLUG = "hadeethenc-pilot"
    const val NAME = "HadeethEnc · Curated pilot"
    const val RIGHTS_ID = "hadeethenc-free-pilot-2026-11-29"
    val collectionSlug = Regex("[a-z][a-z0-9-]{1,31}")
    val identity = Regex("[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}")
    val digest = Regex("[0-9a-f]{64}")
    val version = Regex("od2:[0-9a-f]{64}")
    private val localBackend = Regex("http://(?:127\\.0\\.0\\.1|localhost):[0-9]+/?")

    fun isLocalBackend(url: String): Boolean = localBackend.matches(url)

    fun objectOrigin(value: String?, kind: String, hash: String): String? {
        val url = value?.let { runCatching { java.net.URI(it) }.getOrNull() } ?: return null
        val host = url.host ?: return null
        val scheme = url.scheme ?: return null
        if (url.rawUserInfo != null || url.rawQuery != null || url.rawFragment != null ||
            url.rawPath != "/$kind-$hash.json" ||
            (scheme != "https" && !(scheme == "http" && host == "127.0.0.1" && url.port == 8745))
        ) {
            return null
        }
        return "$scheme://${url.rawAuthority}"
    }

    fun outline(count: Int, name: String) = CollectionOutlineResult(
        volumes = listOf(
            OutlineVolume(volumeId = "1", title = name, hadithCount = count.toDouble())
        )
    )

    fun page(hadith: ReaderHadith, index: Int, manifest: OfflineManifest) = ReaderPageResult(
        items = listOf(hadith),
        page = (index + 1).toDouble(),
        pageSize = 1.0,
        totalPages = manifest.chunks.size.toDouble(),
        hasMore = index + 1 < manifest.chunks.size,
        contentVersion = "cv1:${manifest.contentVersion.substring(4)}",
        paginationVersion = 1.0,
        pageKey = "pg1:${manifest.chunks[index].sha256}"
    )
}

@Serializable
data class DevelopmentContentChunk(
    val number: String,
    val canonicalId: String,
    val byteSize: Double,
    val sha256: String,
    val downloadUrl: String = "",
    val savedHadithId: String? = null,
    val packRecord: DevelopmentPackRecord? = null
)

@Serializable
data class DevelopmentPackRecord(val offset: Int, val byteSize: Int, val sha256: String)

@Serializable
data class DevelopmentContentIndex(
    val sha256: String,
    val byteSize: Double,
    val count: Double,
    val downloadUrl: String
)

@Serializable
data class DevelopmentSavedReferences(
    val sha256: String,
    val byteSize: Double,
    val downloadUrl: String
) {
    @Serializable
    data class Payload(val indexSHA256: String, val ids: List<String>)

    private val isLegacyLoopback: Boolean
        get() = downloadUrl == "http://127.0.0.1:8746/references-$sha256.json"

    private fun storageUrl(): java.net.URI? {
        val url = runCatching { java.net.URI(downloadUrl) }.getOrNull() ?: return null
        val isLoopback =
            url.scheme == "http" && (url.host == "127.0.0.1" || url.host == "localhost")
        return url.takeIf {
            (url.scheme == "https" || isLoopback) && url.host != null &&
                url.rawUserInfo == null && url.rawQuery == null && url.rawFragment == null &&
                url.rawPath.orEmpty().matches(Regex("/api/storage/[A-Za-z0-9_-]{20,}"))
        }
    }

    val isValid: Boolean
        get() = hasValidReceipt && (isLegacyLoopback || storageUrl() != null)

    val hasValidReceipt: Boolean
        get() = byteSize in 1.0..300_000.0 && byteSize % 1.0 == 0.0 &&
            DevelopmentContent.digest.matches(sha256)

    fun isAllowedOn(controlPlane: String?): Boolean {
        if (isLegacyLoopback) return controlPlane?.let(DevelopmentContent::isLocalBackend) == true
        val control =
            controlPlane?.let { runCatching { java.net.URI(it) }.getOrNull() } ?: return false
        val url = storageUrl() ?: return false
        return url.scheme == control.scheme && url.host == control.host && url.port == control.port
    }
}

@Serializable
data class DevelopmentContentLocale(val locale: String, val version: String, val count: Double)

@Serializable
data class PublishedContentCollection(
    val collectionSlug: String,
    val collectionName: String,
    val contentVersion: String,
    val passageCount: Double,
    val byteSize: Double,
    val offlineAccessUntil: Double,
    val locales: List<DevelopmentContentLocale>,
    val protectedAccountSubject: String? = null
) {
    val isAvailable: Boolean
        get() = DevelopmentContent.collectionSlug.matches(collectionSlug) &&
            System.currentTimeMillis() < offlineAccessUntil
}

@Serializable
data class PublishedContentCatalog(val items: List<PublishedContentCollection>, val next: String?)

data class PublishedContentProvider(
    val catalog: suspend (String?) -> PublishedContentCatalog,
    val manifest: suspend (String) -> OfflineManifest?,
    val installedAccess: (String, String) -> Flow<InstalledContentAccess?>,
    val translationOverlay: (
        suspend (String, String, String, String?) -> OfflineTranslationOverlayResponse
    )? = null,
    val accountSubject: (() -> String?)? = null,
    val accountToken: (suspend (String) -> String?)? = null
)

internal object ProtectedContentOrigin {
    private const val WORKER = "https://content-dev.hadithly.app"

    fun permitsObject(url: String, kind: String, digest: String): Boolean =
        DevelopmentContent.objectOrigin(url, kind, digest) == WORKER

    fun permitsSaved(value: String, deployment: String?, slug: String, version: String): Boolean {
        val cloud = deployment?.let { runCatching { java.net.URI(it) }.getOrNull() } ?: return false
        val host = cloud.host ?: return false
        if (cloud.scheme != "https" || cloud.port != -1 ||
            !host.endsWith(".convex.cloud")
        ) {
            return false
        }
        val saved = runCatching { java.net.URI(value) }.getOrNull() ?: return false
        return saved.scheme == "https" && saved.port == -1 && saved.rawUserInfo == null &&
            saved.host == host.removeSuffix(".cloud") + ".site" && saved.rawFragment == null &&
            saved.rawPath == "/content/v2/saved" && saved.query?.split("&")?.toSet() ==
            setOf("collectionSlug=$slug", "contentVersion=$version")
    }
}

@Serializable
data class ContentReleaseEdition(
    val locale: String,
    val edition: String,
    val version: String,
    val snapshotSHA256: String,
    val count: Double
) {
    fun permits(translation: PublisherEdition, rightsId: String): Boolean =
        translation.source.edition == edition &&
            translation.source.version == version &&
            translation.source.snapshotSHA256 == snapshotSHA256 &&
            translation.isValid(locale, rightsId)
}

@Serializable
data class InstalledContentAccess(
    val indexSHA256: String,
    val packSHA256: String,
    val offlineAccessUntil: Double
) {
    fun matches(manifest: OfflineManifest): Boolean = indexSHA256 == manifest.index?.sha256 &&
        packSHA256 == manifest.sha256 &&
        offlineAccessUntil == manifest.offlineAccessUntil
}

@Serializable
data class PublisherEdition(
    val text: String? = null,
    val source: Source,
    val rights: Rights,
    val grades: List<Grade>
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
        val snapshotSHA256: String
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
        val policy: String
    )

    @Serializable
    data class Grade(val scope: String, val label: String, val attributedTo: String)

    fun isValid(locale: String, rightsId: String): Boolean =
        locale.matches(Regex("[a-z]{2,3}(?:-[A-Za-z0-9]{2,8})*")) &&
            listOf(
                source.publisher,
                source.edition,
                source.collection,
                source.number,
                source.version
            ).none {
                it.isBlank()
            } &&
            listOf(source.url, source.snapshotUrl, rights.terms, rights.policy).all { value ->
                runCatching { java.net.URI(value) }.getOrNull()?.let {
                    it.scheme == "https" && it.host != null
                } == true
            } &&
            DevelopmentContent.digest.matches(source.snapshotSHA256) &&
            rights.id == rightsId && rights.display && rights.offline && rights.freeAccess &&
            grades.isNotEmpty() && grades.all {
                it.scope.isNotBlank() && it.label.isNotBlank() && it.attributedTo.isNotBlank()
            } && if (locale == "ar") text == null else !text.isNullOrBlank()

    fun translation(canonicalId: String): ReaderTranslation? {
        val content = text ?: return null
        return ReaderTranslation(
            translationId = "${source.edition}:${source.version}:$canonicalId",
            translation = content,
            source = "official",
            sourceLabel = source.label,
            sourceReferenceUrl = source.url,
            cached = true
        )
    }
}
