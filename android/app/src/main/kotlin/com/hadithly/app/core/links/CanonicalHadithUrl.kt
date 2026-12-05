package com.hadithly.app.core.links

object CanonicalHadithUrl {
    private const val BASE = "https://hadithly.app/hadith/"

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
