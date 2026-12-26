package com.hadithly.app.features.main

import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class ProfileCoveredHomeLifecycleTest {
    @get:Rule val compose = createComposeRule()

    @Test fun retainingHomePausesItsLifecycleWithoutDisposingItsContent() {
        var visible by mutableStateOf(true)
        var creates = 0
        var disposes = 0
        lateinit var child: Lifecycle
        compose.setContent {
            ProfileCoveredHomeLifecycle(visible) {
                child = LocalLifecycleOwner.current.lifecycle
                DisposableEffect(Unit) {
                    creates++
                    onDispose { disposes++ }
                }
            }
        }
        compose.runOnIdle {
            assertTrue(child.currentState.isAtLeast(Lifecycle.State.STARTED))
            assertEquals(1, creates)
            visible = false
        }
        compose.runOnIdle {
            assertEquals(Lifecycle.State.CREATED, child.currentState)
            assertEquals(1, creates)
            assertEquals(0, disposes)
            visible = true
        }
        compose.runOnIdle {
            assertTrue(child.currentState.isAtLeast(Lifecycle.State.STARTED))
            assertEquals(1, creates)
            assertEquals(0, disposes)
        }
    }
}
