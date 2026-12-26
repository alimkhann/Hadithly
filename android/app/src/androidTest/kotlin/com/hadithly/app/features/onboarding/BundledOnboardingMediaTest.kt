package com.hadithly.app.features.onboarding

import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.assertTrue
import org.junit.Test

class BundledOnboardingMediaTest {
    @Test fun releaseMediaArePackagedAsSeekableAssets() {
        val assets = InstrumentationRegistry.getInstrumentation().targetContext.assets
        for (name in listOf(
            "WadiRum.mp4",
            "ErgChebbi.mp4",
            "AlAhsa.mp4",
            "Petra.mp4",
            "Sinai.mp4",
            "Musandam.mp4",
            "hadithly-ambiment.m4a"
        )) {
            assets.openFd(name).use { descriptor ->
                assertTrue("$name is missing or empty", descriptor.length > 0)
            }
        }
        for (name in listOf(
            "bukhari",
            "muslim",
            "sunan_nasai",
            "abu_dawood",
            "tirmidhi",
            "ibn_majah",
            "mishkat"
        )) {
            assets.open("preview_books/$name.png").use { stream ->
                assertTrue("$name cover is missing or empty", stream.read() >= 0)
            }
        }
    }
}
