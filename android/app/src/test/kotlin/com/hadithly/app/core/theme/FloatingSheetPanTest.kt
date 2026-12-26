package com.hadithly.app.core.theme

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class FloatingSheetPanTest {
    @Test fun shortSlowPullReturnsAndLongOrFastDownwardPanCloses() {
        assertFalse(shouldDismissFloatingSheet(80f, 1200f, 200f, 2f))
        assertTrue(shouldDismissFloatingSheet(230f, 1200f, 0f, 2f))
        assertTrue(shouldDismissFloatingSheet(50f, 1200f, 1800f, 2f))
        assertFalse(shouldDismissFloatingSheet(15f, 1200f, 3000f, 2f))
        assertFalse(shouldDismissFloatingSheet(50f, 1200f, -3000f, 2f))
    }
}
