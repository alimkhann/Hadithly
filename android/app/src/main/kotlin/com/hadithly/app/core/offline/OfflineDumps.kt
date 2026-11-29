package com.hadithly.app.core.offline

import kotlinx.serialization.Serializable
import java.security.MessageDigest

/**
 * O1 offline dump decoders. Mirrors `backend/convex/lib/offlineDumps.ts`
 * and `ios/Hadithly/Core/Offline/OfflineDump.swift`.
 * Decode + fixture validation only; O2 owns download, activation, and UI.
 */
class OfflineDumpException(val code: String, message: String) : IllegalArgumentException(message)

@Serializable
data class OfflineLicenseTerms(
    val kind: String,
    val licenseName: String? = null,
    val licenseUrl: String? = null,
    val permitsDisplay: Boolean? = null,
    val permitsRedistribution: Boolean? = null,
    val permitsOfflineDistribution: Boolean? = null,
    val verifiedAt: Double? = null,
)

@Serializable
data class OfflineLicenseRecord(
    val sourceKey: String,
    val sourceName: String,
    val sourceUrl: String,
    val terms: OfflineLicenseTerms,
) {
    val permitsOfflineUse: Boolean
        get() = terms.kind == "verified" &&
            terms.permitsDisplay == true &&
            terms.permitsOfflineDistribution == true
}

@Serializable
data class OfflineAuthenticity(
    val kind: String,
    val normalizedGrade: String? = null,
    val claimScope: String,
    val sourceLabel: String,
    val sourceName: String,
    val sourceUrl: String,
    val verificationMethod: String,
)

@Serializable
data class OfflineDumpHadith(
    val canonicalId: String,
    val provider: String,
    val collectionSlug: String,
    val providerHadithId: String,
    val volumeId: String? = null,
    val chapterId: String? = null,
    val arabicText: String,
    val englishText: String? = null,
    val narrator: String? = null,
    val narratorAr: String? = null,
    val referenceDisplay: String,
    val collectionName: String,
    val bookName: String? = null,
    val chapterName: String? = null,
    val authenticity: OfflineAuthenticity,
    val sourceEditions: Map<String, List<PublisherEdition>>? = null
)

@Serializable
data class OfflineBaseDump(
    val format: String,
    val schemaVersion: Double,
    val collectionSlug: String,
    val collectionName: String,
    val contentVersion: String,
    val generatedAt: Double,
    val license: OfflineLicenseRecord,
    val hadiths: List<OfflineDumpHadith>,
)

@Serializable
data class OfflinePackEntry(
    val canonicalId: String,
    val language: String,
    val content: String,
    val source: String,
    val sourceLabel: String,
)

@Serializable
data class OfflineTranslationPack(
    val format: String,
    val schemaVersion: Double,
    val collectionSlug: String,
    val language: String,
    val baseContentVersion: String,
    val contentVersion: String,
    val generatedAt: Double,
    val license: OfflineLicenseRecord,
    val entries: List<OfflinePackEntry>,
)

@Serializable
data class OfflineManifest(
    val format: String,
    val schemaVersion: Double,
    val kind: String,
    val collectionSlug: String,
    val locale: String? = null,
    val contentVersion: String,
    val baseContentVersion: String? = null,
    val byteSize: Double,
    val sha256: String,
    val minAppVersion: String,
    val generatedAt: Double,
    val license: OfflineLicenseRecord,
    val compatiblePacks: List<String>,
    val downloadUrl: String? = null,
    val chunks: List<DevelopmentContentChunk> = emptyList()
)

object OfflineDumps {
    const val SCHEMA_VERSION = 1.0
    const val BASE_FORMAT = "hadithly-base-dump"
    const val PACK_FORMAT = "hadithly-translation-pack"
    const val MANIFEST_FORMAT = "hadithly-offline-manifest"

    private val collectionSlug = Regex("[a-z][a-z0-9-]{1,31}")
    // Mirrors the backend dump pattern, deliberately wider than the F3 link
    // pattern: Sunnah.now serves real content (e.g. Muslim's Muqaddimah)
    // under id "0", and R1 positions already accept the same shape.
    private val providerHadithId = Regex("[0-9]{1,12}(\\.[0-9]{1,12})*")
    private val sha256Hex = Regex("[0-9a-f]{64}")
    private val contentVersion = Regex("od1:[0-9a-f]{64}")
    private val validGrades = setOf("sahih", "hasan", "daif", "mawdu", "mixed", "unknown")
    private val validProviders = setOf("sunnah_now", "sunnah_com", "local_dump")

    fun sha256Hex(bytes: ByteArray): String {
        val digest = MessageDigest.getInstance("SHA-256").digest(bytes)
        return digest.joinToString("") { "%02x".format(it) }
    }

    fun validateBaseDump(dump: OfflineBaseDump) {
        if (dump.schemaVersion == 2.0) {
            validateDevelopmentDump(dump)
            return
        }
        if (dump.format !=
            BASE_FORMAT
        ) {
            throw OfflineDumpException("bad_reference", "base dump format")
        }
        if (dump.schemaVersion !=
            SCHEMA_VERSION
        ) {
            throw OfflineDumpException("bad_reference", "base dump schema")
        }
        if (!collectionSlug.matches(
                dump.collectionSlug
            )
        ) {
            throw OfflineDumpException("bad_reference", "slug")
        }
        if (!contentVersion.matches(
                dump.contentVersion
            )
        ) {
            throw OfflineDumpException("bad_reference", "content version")
        }
        for (hadith in dump.hadiths) {
            if (hadith.provider !in validProviders ||
                !collectionSlug.matches(hadith.collectionSlug) ||
                !providerHadithId.matches(hadith.providerHadithId) ||
                hadith.canonicalId !=
                "${hadith.provider}:${hadith.collectionSlug}:${hadith.providerHadithId}" ||
                hadith.arabicText.isEmpty() || hadith.sourceEditions != null ||
                hadith.collectionSlug != dump.collectionSlug
            ) {
                throw OfflineDumpException("bad_reference", "drifted identity for ${hadith.providerHadithId}")
            }
            val grade = if (hadith.authenticity.kind == "unverified") "unknown" else hadith.authenticity.normalizedGrade
            if (grade !in validGrades) throw OfflineDumpException("bad_reference", "unknown grade")
        }
    }

    private fun validateDevelopmentDump(dump: OfflineBaseDump) {
        val valid =
            dump.format == "hadithly-content" && dump.collectionSlug == DevelopmentContent.SLUG &&
                DevelopmentContent.version.matches(dump.contentVersion) &&
                dump.license.sourceKey == DevelopmentContent.RIGHTS_ID &&
                dump.license.permitsOfflineUse && dump.hadiths.isNotEmpty() &&
                dump.hadiths.map { it.canonicalId }.toSet().size == dump.hadiths.size &&
                dump.hadiths.all { row ->
                    val editions = row.sourceEditions
                    row.provider == "local_dump" && row.collectionSlug == dump.collectionSlug &&
                        row.volumeId == "1" &&
                        DevelopmentContent.identity.matches(row.canonicalId) &&
                        providerHadithId.matches(row.providerHadithId) &&
                        row.arabicText.isNotBlank() && row.englishText == null &&
                        editions?.get("ar")?.size == 1 &&
                        editions.all { (locale, variants) ->
                            variants.isNotEmpty() &&
                                variants.all { it.isValid(locale, dump.license.sourceKey) }
                        }
                }
        if (!valid) throw OfflineDumpException("bad_reference", "development content data")
    }

    fun validatePack(pack: OfflineTranslationPack) {
        if (pack.format != PACK_FORMAT) throw OfflineDumpException("bad_reference", "pack format")
        if (pack.schemaVersion != SCHEMA_VERSION) throw OfflineDumpException("bad_reference", "pack schema")
        if (!collectionSlug.matches(pack.collectionSlug)) throw OfflineDumpException("bad_reference", "slug")
        if (!contentVersion.matches(pack.baseContentVersion)) throw OfflineDumpException("bad_reference", "pack base version")
        if (!contentVersion.matches(pack.contentVersion)) throw OfflineDumpException("bad_reference", "pack version")
        if (pack.language.isEmpty() || pack.entries.isEmpty()) throw OfflineDumpException("bad_reference", "pack contents")
        val ids = pack.entries.map { it.canonicalId }
        if (ids.toSet().size != ids.size) throw OfflineDumpException("duplicate_provider_id", "duplicate pack entry")
        for (entry in pack.entries) {
            if (!entry.canonicalId.startsWith("sunnah_now:${pack.collectionSlug}:") || entry.content.isEmpty()) {
                throw OfflineDumpException("bad_reference", "pack entry ${entry.canonicalId}")
            }
        }
    }

    fun validateManifest(manifest: OfflineManifest) {
        if (manifest.format !=
            MANIFEST_FORMAT
        ) {
            throw OfflineDumpException("bad_reference", "manifest format")
        }
        if (manifest.kind != "base" &&
            manifest.kind != "pack"
        ) {
            throw OfflineDumpException("bad_reference", "manifest kind")
        }
        if (manifest.schemaVersion == 2.0 && manifest.collectionSlug == DevelopmentContent.SLUG) {
            validateDevelopmentManifest(manifest)
            return
        }
        if (manifest.schemaVersion != SCHEMA_VERSION || manifest.chunks.isNotEmpty()) {
            throw OfflineDumpException("unsupported_schema", "schema ${manifest.schemaVersion}")
        }
        if (!collectionSlug.matches(manifest.collectionSlug)) throw OfflineDumpException("bad_reference", "slug")
        if (!contentVersion.matches(manifest.contentVersion)) throw OfflineDumpException("bad_reference", "content version")
        if (!sha256Hex.matches(manifest.sha256)) throw OfflineDumpException("bad_reference", "sha256")
        if (manifest.byteSize <= 0) throw OfflineDumpException("bad_reference", "byte size")
        if (manifest.kind == "pack" &&
            (manifest.baseContentVersion == null || !contentVersion.matches(manifest.baseContentVersion))
        ) {
            throw OfflineDumpException("incompatible_pack", "pack manifest without a base content version")
        }
    }

    private fun validateDevelopmentManifest(manifest: OfflineManifest) {
        val valid = manifest.kind == "base" && manifest.collectionSlug == DevelopmentContent.SLUG &&
            DevelopmentContent.version.matches(manifest.contentVersion) &&
            sha256Hex.matches(manifest.sha256) &&
            manifest.byteSize in 1.0..1_000_000.0 && manifest.byteSize % 1.0 == 0.0 &&
            manifest.license.sourceKey == DevelopmentContent.RIGHTS_ID &&
            manifest.license.permitsOfflineUse &&
            manifest.license.terms.permitsRedistribution == true &&
            DevelopmentContent.objectUrl(manifest.downloadUrl, "pack", manifest.sha256) &&
            manifest.chunks.size in 1..128 &&
            manifest.chunks.map { it.number }.toSet().size == manifest.chunks.size &&
            manifest.chunks.map { it.canonicalId }.toSet().size == manifest.chunks.size &&
            manifest.chunks.all {
                providerHadithId.matches(it.number) && sha256Hex.matches(it.sha256) &&
                    it.byteSize in 1.0..256_000.0 &&
                    it.byteSize % 1.0 == 0.0 &&
                    DevelopmentContent.identity.matches(it.canonicalId) &&
                    DevelopmentContent.objectUrl(it.downloadUrl, "chunk", it.sha256)
            }
        if (!valid) throw OfflineDumpException("bad_reference", "development content manifest")
    }

    /**
     * Activation gate: schema, license, checksum, then pack compatibility.
     * Throws so callers cannot ignore the reason. O2 calls this pre-activation.
     */
    fun assertValidForBytes(
        manifest: OfflineManifest,
        bytes: ByteArray,
        expectedBaseContentVersion: String? = null,
    ) {
        validateManifest(manifest)
        if (manifest.license.sourceKey.isEmpty()) {
            throw OfflineDumpException("missing_license", manifest.collectionSlug)
        }
        if (!manifest.license.permitsOfflineUse) {
            if (manifest.license.terms.kind != "verified") {
                throw OfflineDumpException("missing_license", manifest.license.sourceKey)
            }
            throw OfflineDumpException("unlicensed_source", manifest.license.sourceKey)
        }
        if (bytes.size.toLong() != manifest.byteSize.toLong()) {
            throw OfflineDumpException("checksum_mismatch", "byte size for ${manifest.collectionSlug}")
        }
        if (sha256Hex(bytes) != manifest.sha256) {
            throw OfflineDumpException("checksum_mismatch", "SHA-256 for ${manifest.collectionSlug}")
        }
        if (manifest.kind == "pack" && expectedBaseContentVersion != null &&
            manifest.baseContentVersion != expectedBaseContentVersion
        ) {
            throw OfflineDumpException(
                "incompatible_pack",
                "pack targets ${manifest.baseContentVersion}, base is $expectedBaseContentVersion",
            )
        }
    }
}
