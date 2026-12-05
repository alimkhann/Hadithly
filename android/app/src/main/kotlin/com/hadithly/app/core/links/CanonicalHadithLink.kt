package com.hadithly.app.core.links

import com.hadithly.app.core.data.Collections

data class CanonicalHadithLink(
    val collectionSlug: String,
    val providerHadithId: String,
) {
    val collectionName: String =
        Collections.all.firstOrNull { it.first == collectionSlug }?.second
            ?: collectionSlug

    companion object {
        const val HOST = "hadithly.app"
        const val PATH_PREFIX = "/hadith/"
        const val PATH_SEGMENT = "hadith"

        private val COLLECTION_SLUG = Regex("[a-z][a-z0-9-]{1,31}")
        private val PROVIDER_HADITH_ID = Regex("[1-9][0-9]{0,11}(\\.[0-9]{1,12})*")

        fun isValidProviderHadithId(id: String, collectionSlug: String = "bukhari"): Boolean =
            collectionSlug == "muslim" && id == "0" || PROVIDER_HADITH_ID.matches(id)

        fun isValidCollectionSlug(slug: String): Boolean = COLLECTION_SLUG.matches(slug)

        fun parse(
            scheme: String?,
            host: String?,
            path: String?,
            encodedPath: String? = path,
        ): CanonicalHadithLink? {
            if (scheme != "https" || host != HOST || path != encodedPath) return null
            if (path == null || !path.startsWith(PATH_PREFIX)) return null
            val normalizedPath = path.removeSuffix("/")
            if (normalizedPath.endsWith("/")) return null
            val segments = normalizedPath
                .removePrefix(PATH_PREFIX)
                .split("/")
            if (segments.size != 2) return null
            val (slug, id) = segments
            if (!COLLECTION_SLUG.matches(slug)) return null
            if (!isValidProviderHadithId(id, slug)) return null
            return CanonicalHadithLink(slug, id)
        }
    }
}
