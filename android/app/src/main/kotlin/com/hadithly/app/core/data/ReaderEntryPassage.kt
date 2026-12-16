package com.hadithly.app.core.data

import com.hadithly.app.core.links.CanonicalHadithLink
import kotlinx.serialization.Serializable

@Serializable
data class ReaderEntryPassage(val canonicalId: String, val reference: ProviderReference) {
    @Serializable
    data class ProviderReference(
        val kind: String,
        val provider: String,
        val collectionSlug: String,
        val providerHadithId: String
    ) {
        val anchor: ReadingPositionAnchor
            get() = ReadingPositionAnchor(provider, collectionSlug, providerHadithId)

        fun isValid() = kind == "provider" &&
            provider in setOf("sunnah_now", "sunnah_com", "local_dump") &&
            CanonicalHadithLink.isValidCollectionSlug(collectionSlug) &&
            CanonicalHadithLink.isValidProviderHadithId(providerHadithId, collectionSlug)
    }

    fun matches(row: ReaderHadith): Boolean =
        row.collectionSlug == reference.collectionSlug && if (row.provider == "layered") {
            row.layeredLegacyAnchor == reference.anchor
        } else {
            row.provider == reference.provider &&
                row.providerHadithId == reference.providerHadithId &&
                row.canonicalId == canonicalId
        }

    companion object {
        internal fun daily(
            collectionSlug: String,
            providerHadithId: String,
            provider: String,
            canonicalId: String
        ): ReaderEntryPassage? {
            val ref = ProviderReference("provider", provider, collectionSlug, providerHadithId)
            if (!ref.isValid() || canonicalId.isBlank() || canonicalId.length > 128) return null
            return ReaderEntryPassage(canonicalId, ref)
        }

        internal fun legacyDaily(collectionSlug: String, number: String) =
            daily(collectionSlug, number, "sunnah_now", "sunnah_now:$collectionSlug:$number")
    }
}

internal fun ReadingPosition.matchesEntryPage(page: ReaderPageResult): Boolean {
    val layered = contentVersion.startsWith("cv1:layered:")
    if (layered && (page.contentVersion != contentVersion || page.pageKey != pageKey)) {
        return false
    }
    return page.items.any { row ->
        (!layered || row.provider == "layered") && row.collectionSlug == anchor.collectionSlug &&
            if (row.provider == "layered") {
                row.layeredLegacyAnchor == anchor
            } else {
                row.provider == anchor.provider && row.providerHadithId == anchor.providerHadithId
            }
    }
}
