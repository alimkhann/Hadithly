package com.hadithly.app

import com.hadithly.app.core.theme.NativeLaunchStudy
import com.hadithly.app.core.theme.NativeLaunchStudyGate
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class NativeLaunchStudyTest {
    @Test
    fun eachFreshProcessCanDrawAnyOfTheThreeStudiesButOnlyOnce() {
        for (expected in NativeLaunchStudy.entries) {
            val launch = NativeLaunchStudyGate()
            var draws = 0
            assertEquals(
                expected,
                launch.take(eligible = true) {
                    draws++
                    expected
                },
            )
            assertNull(launch.take(eligible = true) { error("Warm entry attempted a second draw") })
            assertEquals(1, draws)
        }
    }

    @Test
    fun skippedInitialEntryDoesNotPlayArtworkOnTheNextActivity() {
        val launch = NativeLaunchStudyGate()
        assertNull(launch.take(eligible = false) { error("Ineligible entry attempted a draw") })
        assertNull(launch.take(eligible = true) { error("Warm entry attempted a draw") })
    }
}
