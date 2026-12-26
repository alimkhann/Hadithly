package com.hadithly.app.features.main

import androidx.compose.ui.test.assertIsOff
import androidx.compose.ui.test.assertIsOn
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import com.hadithly.app.core.theme.HadithlyTheme
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Rule
import org.junit.Test

class TelemetryConsentPromptUiTest {
    @get:Rule val compose = createComposeRule()

    @Test fun suggestedSwitchesDoNotCommitBeforeShare() {
        var decision: Pair<Boolean, Boolean>? = null
        compose.setContent {
            HadithlyTheme {
                TelemetryConsentPrompt({ usage, crashes -> decision = usage to crashes }, {
                    decision =
                        false to false
                }, {})
            }
        }
        compose.onNodeWithTag("telemetry.usage").assertIsOn().performClick().assertIsOff()
        compose.onNodeWithTag("telemetry.crashes").assertIsOn()
        compose.runOnIdle { assertNull(decision) }
        compose.onNodeWithTag("telemetry.share").performClick()
        compose.runOnIdle { assertEquals(false to true, decision) }
    }

    @Test fun dontShareOverridesBothSuggestedOptions() {
        var decision: Pair<Boolean, Boolean>? = null
        compose.setContent {
            HadithlyTheme {
                TelemetryConsentPrompt({ usage, crashes -> decision = usage to crashes }, {
                    decision =
                        false to false
                }, {})
            }
        }
        compose.onNodeWithTag("telemetry.usage").assertIsOn()
        compose.onNodeWithTag("telemetry.crashes").assertIsOn()
        compose.onNodeWithTag("telemetry.dontShare").performClick()
        compose.runOnIdle { assertEquals(false to false, decision) }
    }
}
