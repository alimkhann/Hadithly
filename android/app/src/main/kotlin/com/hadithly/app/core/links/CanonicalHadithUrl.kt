package com.hadithly.app.core.links

import com.hadithly.app.core.data.HadithRef
import com.hadithly.app.core.data.ReadingPositionAnchor

object CanonicalHadithUrl {
    private const val BASE = "https://hadithly.app/hadith/"

    fun share(ref: HadithRef): String? {
        val provider = ref.provider ?: return null
        val number = ref.hadithNumber ?: return null
        if (provider !in ReadingPositionAnchor.providers ||
            !CanonicalHadithLink.isValidCollectionSlug(ref.collectionSlug) ||
            !CanonicalHadithLink.isValidProviderHadithId(number, ref.collectionSlug)
        ) {
            return null
        }
        return "$BASE$provider/${ref.collectionSlug}/$number"
    }

    fun build(collectionSlug: String, providerHadithId: String): String {
        require(CanonicalHadithLink.isValidCollectionSlug(collectionSlug)) {
            "Invalid collection slug for canonical URL: $collectionSlug"
        }
        require(CanonicalHadithLink.isValidProviderHadithId(providerHadithId, collectionSlug)) {
            "Invalid provider hadith id for canonical URL: $providerHadithId"
        }
        return "$BASE$collectionSlug/$providerHadithId"
    }
}
