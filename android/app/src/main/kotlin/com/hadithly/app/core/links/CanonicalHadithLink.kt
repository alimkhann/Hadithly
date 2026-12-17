package com.hadithly.app.core.links

import com.hadithly.app.core.data.Collections
import com.hadithly.app.core.data.ReadingPositionAnchor

data class CanonicalHadithLink(
    val collectionSlug: String,
    val providerHadithId: String,
    val provider: String? = null
) {
    /** Display name from the seven-collection catalog; falls back to the slug. */
    val collectionName: String =
        Collections.all.firstOrNull { it.first == collectionSlug }?.second
            ?: collectionSlug

    companion object {
        const val HOST = "hadithly.app"
        const val PATH_PREFIX = "/hadith/"
        const val PATH_SEGMENT = "hadith"

        private val COLLECTION_SLUG = Regex("[a-z][a-z0-9-]{1,31}")
        private val PROVIDER_HADITH_ID = Regex("[1-9][0-9]{0,11}(\\.[0-9]{1,12})*")

        /**
         * Validates a jump-to-reference / share input against the canonical
         * hadith-id contract. Muslim's source introduction uses ID 0.
         */
        fun isValidProviderHadithId(id: String, collectionSlug: String = "bukhari"): Boolean =
            collectionSlug == "muslim" && id == "0" || PROVIDER_HADITH_ID.matches(id)

        fun isValidCollectionSlug(slug: String): Boolean = COLLECTION_SLUG.matches(slug)

        /**
         * Parses an inbound https App Link. Callers pass the pieces of the
         * resolved `Uri` so this stays framework-free and unit-testable.
         * Returns null for any foreign, truncated, or malformed link.
         */
        fun parse(
            scheme: String?,
            host: String?,
            path: String?,
            encodedPath: String? = path,
            encodedQuery: String? = null
        ): CanonicalHadithLink? {
            if (scheme != "https" || host != HOST || path != encodedPath) return null
            if (path == null || !path.startsWith(PATH_PREFIX)) return null
            val normalizedPath = path.removeSuffix("/")
            if (normalizedPath.endsWith("/")) return null
            val segments = normalizedPath
                .removePrefix(PATH_PREFIX)
                .split("/")
            if (segments.size !in 2..3) return null
            var provider = segments.first().takeIf { segments.size == 3 }
            if (provider != null && provider !in ReadingPositionAnchor.providers) return null
            val (slug, id) = segments.takeLast(2)
            if (!COLLECTION_SLUG.matches(slug)) return null
            if (!isValidProviderHadithId(id, slug)) return null
            try {
                for (pair in encodedQuery.orEmpty().split('&')) {
                    if (java.net.URLDecoder.decode(pair.substringBefore('='), "UTF-8") !=
                        "provider"
                    ) {
                        continue
                    }
                    if (provider != null) return null
                    provider = java.net.URLDecoder.decode(pair.substringAfter('=', ""), "UTF-8")
                    if (provider !in ReadingPositionAnchor.providers) return null
                }
            } catch (_: IllegalArgumentException) {
                return null
            }
            return CanonicalHadithLink(slug, id, provider)
        }
    }
}
