package com.hadithly.app.core.offline

import com.hadithly.app.core.data.ReaderHadith
import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

@Serializable
data class GuestLayeredContinue(
    val collectionId: String,
    val editionId: String,
    val manifestSHA256: String,
    val canonicalId: String,
    val volumeId: String,
    val indexSHA256: String,
    val normalizedOffset: Double,
    val updatedAt: Long,
    val arabicContentSHA256: String,
    val readingLanguage: String,
    val showsArabic: Boolean,
    val translation: GuestPublishedTranslation?
) {
    init {
        require(LayeredContent.isId(collectionId) && LayeredContent.isId(editionId))
        require(LayeredContent.isId(canonicalId) && LayeredContent.isId(volumeId))
        require(LayeredContent.isDigest(manifestSHA256) && LayeredContent.isDigest(indexSHA256))
        require(LayeredContent.isDigest(arabicContentSHA256))
        require(normalizedOffset in 0.0..1.0 && updatedAt > 0)
        require(readingLanguage.isNotBlank() && readingLanguage.length <= 64)
        require(translation?.locale == null || translation.locale == readingLanguage)
        require(translation != null || showsArabic)
    }

    internal fun acceptsDisplay(
        language: String,
        arabic: Boolean,
        translated: Boolean,
        preferredDigest: String?,
        compares: Boolean,
        allowsFallback: Boolean = false
    ): Boolean = language == readingLanguage && arabic == showsArabic && !compares &&
        translated == (translation != null) &&
        (!translated || preferredDigest == translation?.preferredDigest) &&
        (translation?.filledFromAlternative != true || allowsFallback)

    @Serializable
    data class GuestPublishedTranslation(
        val locale: String,
        val editionId: String,
        val revision: String,
        val manifestSHA256: String,
        val missingText: Boolean,
        val preferredDigest: String? = null,
        val filledFromAlternative: Boolean = false
    ) {
        init {
            require(locale.isNotBlank() && locale != "ar" && locale.length <= 64)
            require(LayeredContent.isId(editionId) && LayeredContent.label(revision, 160))
            require(LayeredContent.isDigest(manifestSHA256))
            require(preferredDigest == null || LayeredContent.isDigest(preferredDigest))
            require(!filledFromAlternative || (!missingText && preferredDigest != manifestSHA256))
            if (!filledFromAlternative && preferredDigest != null) {
                require(preferredDigest == manifestSHA256)
            }
        }

        internal fun matches(result: LayeredReadingTranslation): Boolean {
            val option = when (result) {
                is LayeredReadingTranslation.Available -> result.option.takeUnless { missingText }
                is LayeredReadingTranslation.MissingText -> result.option.takeIf { missingText }
                else -> null
            } ?: return false
            return option.locale == locale && option.editionId == editionId &&
                option.revision == revision && option.manifestDigest == manifestSHA256
        }
    }

    internal fun matchesBase(
        collection: String,
        edition: String,
        access: LayeredAccess,
        now: Long
    ): Boolean = collectionId == collection && editionId == edition &&
        manifestSHA256 == access.manifestSHA256 && access.protectedAccountSubject == null &&
        access.allowsReading(now)

    internal fun matchesLocation(location: LayeredPassageLocation): Boolean =
        canonicalId == location.canonicalId && volumeId == location.volumeId &&
            indexSHA256 == location.indexSHA256

    internal fun matchesPassage(passage: ReaderHadith): Boolean =
        passage.provider == "layered" && passage.collectionSlug == collectionId &&
            passage.layeredArabicEdition?.editionId == editionId &&
            passage.canonicalId == canonicalId && passage.volumeId == volumeId &&
            passage.layeredArabicIndexSHA256 == indexSHA256
}

internal class GuestLayeredContinueStore(noBackupDirectory: File, backendNamespace: String) {
    private val namespaceDigest = LayeredContent.digest(backendNamespace.encodeToByteArray())
    private val record = File(noBackupDirectory, "guest-layered-continue-v1-$namespaceDigest.json")

    @Synchronized
    fun read(): GuestLayeredContinue? = readRecent().firstOrNull()

    @Synchronized
    fun readRecent(): List<GuestLayeredContinue> {
        if (record.length() !in 1L..MAX_BYTES) return emptyList()
        return try {
            val encoded = record.readText()
            // Existing single-position records are migrated lazily, with no change to their receipt.
            val positions = if (encoded.trimStart().startsWith('[')) {
                Json.decodeFromString<List<GuestLayeredContinue>>(encoded)
            } else {
                listOf(Json.decodeFromString<GuestLayeredContinue>(encoded))
            }
            positions.sortedByDescending { it.updatedAt }.distinctBy { it.collectionId }
                .take(MAX_RECENT)
        } catch (_: IOException) {
            emptyList()
        } catch (_: IllegalArgumentException) {
            emptyList()
        }
    }

    @Synchronized
    fun record(
        position: GuestLayeredContinue,
        commit: (() -> Unit) -> Boolean = { publish ->
            publish()
            true
        }
    ): Boolean {
        val prior = readRecent()
        if (prior.firstOrNull()?.updatedAt?.let { it >= position.updatedAt } == true) return false
        val recent = (
            listOf(position) +
                prior.filterNot { it.collectionId == position.collectionId }
            )
            .take(MAX_RECENT)
        val pending = File(record.path + ".pending")
        try {
            pending.outputStream().use { out ->
                val encoded = if (recent.size == 1) {
                    Json.encodeToString(position)
                } else {
                    Json.encodeToString(recent)
                }
                val bytes = encoded.encodeToByteArray()
                if (bytes.size >
                    MAX_BYTES
                ) {
                    throw IOException("Guest reading history exceeds its size limit")
                }
                out.write(bytes)
                out.fd.sync()
            }
            return commit {
                Files.move(
                    pending.toPath(),
                    record.toPath(),
                    StandardCopyOption.ATOMIC_MOVE,
                    StandardCopyOption.REPLACE_EXISTING
                )
            }
        } finally {
            pending.delete()
        }
    }

    private companion object {
        const val MAX_RECENT = 8
        const val MAX_BYTES = 16_416L
    }
}
