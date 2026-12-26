package com.hadithly.app.features.main

import org.junit.Assert.assertEquals
import org.junit.Test

class TelemetryConsentPromptTest {
    @Test fun consentRequiresFirstPendingHomeWithoutAnyPriorChoiceOrOtherPrompt() {
        for (pending in listOf(false, true)) {
            for (home in listOf(false, true)) {
                for (busy in listOf(false, true)) {
                    for (usage in listOf(false, true)) {
                        for (crash in listOf(false, true)) {
                            assertEquals(
                                pending && home && !busy && !usage && !crash,
                                shouldOfferTelemetryConsent(pending, home, busy, usage, crash)
                            )
                        }
                    }
                }
            }
        }
    }
}
