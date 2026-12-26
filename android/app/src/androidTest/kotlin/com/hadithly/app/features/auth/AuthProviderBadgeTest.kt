package com.hadithly.app.features.auth

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.theme.HadithlyTheme
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class AuthProviderBadgeTest {
    @get:Rule val compose = createComposeRule()

    @Test fun badgeDoesNotMoveButtonAndOnlyButtonHandlesAction() {
        val show = mutableStateOf(false)
        var clicks = 0
        compose.setContent {
            HadithlyTheme(ReaderTheme.DARK) {
                Column(Modifier.padding(28.dp)) {
                    ProviderButton(
                        "Continue with Google",
                        Color.Transparent,
                        Color.White,
                        busy = false,
                        googleMark = true,
                        lastUsed = show.value
                    ) { clicks++ }
                    ConnectedAuthProviderMarks(
                        listOf(AuthProviderIdentity.GOOGLE, AuthProviderIdentity.APPLE),
                        Modifier.padding(top = 24.dp)
                    )
                }
            }
        }
        val button = compose.onNodeWithTag("auth.provider.google")
        val before = button.fetchSemanticsNode().boundsInRoot
        compose.onNodeWithTag("auth.lastUsed").assertDoesNotExist()
        compose.runOnIdle { show.value = true }
        button.assert(
            SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, "Last used")
        )
        assertEquals(before, button.fetchSemanticsNode().boundsInRoot)
        compose.onNodeWithTag("auth.lastUsed").assertIsDisplayed()
        button.performClick()
        compose.runOnIdle { assertEquals(1, clicks) }
        compose.onNodeWithTag("account.provider.google").assertIsDisplayed()
        compose.onNodeWithTag("account.provider.apple").assertIsDisplayed()
    }

    @Test fun badgeMirrorsTrailingCornerInRtl() {
        compose.setContent {
            HadithlyTheme(ReaderTheme.DARK) {
                CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                    Column(Modifier.padding(28.dp)) {
                        ProviderButton(
                            "Continue with Google",
                            Color.Transparent,
                            Color.White,
                            busy = false,
                            googleMark = true,
                            lastUsed = true,
                            locale = "ar"
                        ) {}
                    }
                }
            }
        }
        val button = compose.onNodeWithTag("auth.provider.google").fetchSemanticsNode().boundsInRoot
        val badge = compose.onNodeWithTag("auth.lastUsed").fetchSemanticsNode().boundsInRoot
        assertTrue(badge.center.x < button.center.x)
    }
}
