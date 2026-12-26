package com.hadithly.app.core.offline

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class CollectionTranslationCoverageTest {
    @Test
    fun overlappingPublisherPacksNeverSumAndUnknownIsNeverMissing() {
        val packs = listOf(
            LayeredLocalePage.Coverage("en", "a", "A", "1", 60, "digest-a"),
            LayeredLocalePage.Coverage("en", "b", "B", "1", 50, "digest-b")
        )
        val row =
            requireNotNull(CollectionCoverageSnapshot("base", 100, packs, false, 1.0).row("en"))
        assertEquals(60, row.published)
        assertEquals(false, row.publishedExact)
        assertEquals(40, row.unmeasured)
        assertNull(row.aiExclusive)
        assertNull(row.missing)
    }

    @Test
    fun acceptsOnlyTheObservedExactPublisherUnionAndKeepsAIUnknown() {
        val packs = listOf(
            LayeredLocalePage.Coverage("en", "a", "A", "1", 60, "digest-a"),
            LayeredLocalePage.Coverage("en", "b", "B", "1", 50, "digest-b")
        )
        val aggregate = LayeredLocalePage.PublisherCoverage(
            "en",
            listOf("digest-a", "digest-b"),
            2.0,
            85
        )
        val snapshot = CollectionCoverageSnapshot("base", 100, packs, false, 1.0, listOf(aggregate))
        val row = requireNotNull(snapshot.row("en"))
        assertEquals(85, row.published)
        assertEquals(true, row.publishedExact)
        assertEquals(15, row.unmeasured)
        assertNull(row.aiExclusive)
        assertNull(row.missing)
        for (unusable in listOf(
            aggregate.copy(manifests = listOf("digest-a")),
            aggregate.copy(validUntil = 0.0)
        )) {
            assertEquals(
                60,
                snapshot.copy(publisherCoverage = listOf(unusable)).row("en")?.published
            )
        }
        assertEquals(false, snapshot.copy(installedOnly = true).row("en")?.publishedExact)
    }

    @Test
    fun exactExclusiveCountsPartitionCanonicalDenominator() {
        val row = requireNotNull(CollectionCoverageSplit.create(100, 60, true, 17))
        assertEquals(23, row.missing)
        assertEquals(0, row.unmeasured)
        assertNull(CollectionCoverageSplit.create(100, 60, true, 41))
        assertNull(CollectionCoverageSplit.create(100, 60, false, 17))
        val full = requireNotNull(CollectionCoverageSplit.create(100, 100, false))
        assertEquals(0, full.aiExclusive)
        assertEquals(0, full.missing)
    }
}
