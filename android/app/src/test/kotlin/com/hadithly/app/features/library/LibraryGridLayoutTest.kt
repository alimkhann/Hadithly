package com.hadithly.app.features.library

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class LibraryGridLayoutTest {
    @Test
    fun libraryTitleOnlyFadesAnOverflowingCompactLineAtItsParagraphTrailingEdge() {
        assertNull(collectionTitleFadeEdge(true, 1f, false, false))
        assertNull(collectionTitleFadeEdge(true, 1f, false, true))
        assertEquals(CollectionTitleFadeEdge.RIGHT, collectionTitleFadeEdge(true, 1f, true, false))
        assertEquals(CollectionTitleFadeEdge.LEFT, collectionTitleFadeEdge(true, 1f, true, true))
        assertNull(collectionTitleFadeEdge(true, 1.3f, true, false))
        assertNull(collectionTitleFadeEdge(true, 2f, true, true))
        assertNull(collectionTitleFadeEdge(false, 1f, true, false))
    }

    @Test
    fun phoneKeepsTwoColumnsWithModeratelyEnlargedText() {
        assertEquals(2, compactLibraryGridColumns(twoColumnCardWidthDp = 156f, fontScale = 1f))
        assertEquals(2, compactLibraryGridColumns(twoColumnCardWidthDp = 156f, fontScale = 1.4f))
        assertEquals(2, compactLibraryGridColumns(twoColumnCardWidthDp = 181f, fontScale = 1.5f))
    }

    @Test
    fun narrowWindowsAndVeryLargeTextGetOneColumnForLegibility() {
        assertEquals(1, compactLibraryGridColumns(twoColumnCardWidthDp = 131f, fontScale = 1f))
        assertEquals(1, compactLibraryGridColumns(twoColumnCardWidthDp = 181f, fontScale = 2f))
        assertEquals(2, compactLibraryGridColumns(twoColumnCardWidthDp = 132f, fontScale = 1f))
    }
}
