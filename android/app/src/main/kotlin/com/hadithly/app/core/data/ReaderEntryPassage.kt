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
            provider in ReadingPositionAnchor.providers &&
            CanonicalHadithLink.isValidCollectionSlug(collectionSlug) &&
            CanonicalHadithLink.isValidProviderHadithId(providerHadithId, collectionSlug)
    }

    fun isValid() = reference.isValid() && canonicalId.length <= 128 &&
        canonicalId ==
        "${reference.provider}:${reference.collectionSlug}:${reference.providerHadithId}"

    internal fun matchesLanding(page: ReaderPageResult, target: String?): Boolean {
        val row = page.items.singleOrNull { it.providerHadithId == target } ?: return false
        return matches(row)
    }

    fun matches(row: ReaderHadith): Boolean {
        if (!isValid() || row.collectionSlug != reference.collectionSlug) return false
        if (row.provider == "layered") return row.layeredLegacyAnchor == reference.anchor
        return row.provider == reference.provider &&
            row.providerHadithId == reference.providerHadithId && row.canonicalId == canonicalId
    }

    companion object {
        internal fun daily(
            collectionSlug: String,
            providerHadithId: String,
            provider: String,
            canonicalId: String
        ): ReaderEntryPassage? {
            val ref = ProviderReference("provider", provider, collectionSlug, providerHadithId)
            return ReaderEntryPassage(canonicalId, ref).takeIf { it.isValid() }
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
    return page.items.count { row ->
        (!layered || row.provider == "layered") && row.collectionSlug == anchor.collectionSlug &&
            if (row.provider == "layered") {
                row.layeredLegacyAnchor == anchor
            } else {
                row.provider == anchor.provider &&
                    row.providerHadithId == anchor.providerHadithId &&
                    row.canonicalId ==
                    "${anchor.provider}:${anchor.collectionSlug}:${anchor.providerHadithId}"
            }
    } == 1
}

internal fun ReaderHadith.matchesSavedEntry(
    id: String,
    collection: String,
    number: String,
    provider: String?
): Boolean {
    val anchor = if (this.provider == "layered") {
        layeredLegacyAnchor
    } else if (canonicalId == "${this.provider}:$collectionSlug:$providerHadithId") {
        ReadingPositionAnchor(this.provider, collectionSlug, providerHadithId)
    } else {
        null
    }
    if (anchor == null || anchor.collectionSlug != collection ||
        anchor.providerHadithId != number ||
        (provider != null && anchor.provider != provider)
    ) {
        return false
    }
    return _id == id || this.provider != "layered" && provider != null && _id == canonicalId
}
