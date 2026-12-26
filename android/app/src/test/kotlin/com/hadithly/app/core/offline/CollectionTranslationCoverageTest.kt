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
