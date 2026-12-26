package com.hadithly.app.core.offline

internal class CollectionCoverageSplit private constructor(
    val total: Int,
    val published: Int,
    val publishedExact: Boolean,
    val aiExclusive: Int?
) {
    val missing: Int? get() = aiExclusive?.let { total - published - it }
    val unmeasured: Int get() = if (missing == null) total - published else 0

    companion object {
        fun create(
            total: Int,
            published: Int,
            publishedExact: Boolean,
            aiExclusive: Int? = null
        ): CollectionCoverageSplit? {
            if (total !in 1..131_072 || published !in 0..total ||
                (aiExclusive != null && (!publishedExact || aiExclusive !in 0..(total - published)))
            ) {
                return null
            }
            return CollectionCoverageSplit(
                total,
                published,
                publishedExact || published == total,
                if (published ==
                    total
                ) {
                    0
                } else {
                    aiExclusive
                }
            )
        }
    }
}

internal data class CollectionCoverageSnapshot(
    val arabicDigest: String,
    val total: Int,
    val packs: List<LayeredLocalePage.Coverage>,
    val installedOnly: Boolean,
    val expiresAt: Double,
    val publisherCoverage: List<LayeredLocalePage.PublisherCoverage> = emptyList()
) {
    val availableLocales: Set<String> get() = packs.map { it.locale }.toSet() - "ar"

    fun row(locale: String): CollectionCoverageSplit? {
        if (total !in 1..131_072) return null
        val compatible = packs.filter { it.locale == locale && it.passageCount in 1..total }
        val count = compatible.maxOfOrNull { it.passageCount } ?: 0
        val identities = compatible.map {
            it.manifestSHA256
                ?: "${it.locale}:${it.editionId}:${it.revision}"
        }.toSet()
        val aggregate = publisherCoverage.firstOrNull {
            it.locale == locale && it.validUntil >= expiresAt &&
                it.manifests.toSet() == identities && it.manifests.size == identities.size
        }?.publishedCount
        if (!installedOnly && aggregate != null &&
            aggregate in count..minOf(total, compatible.sumOf { it.passageCount })
        ) {
            return CollectionCoverageSplit.create(total, aggregate, true)
        }
        return CollectionCoverageSplit.create(
            total,
            count,
            !installedOnly && identities.size <= 1 && compatible.all { it.isDefault != null }
        )
    }
}
