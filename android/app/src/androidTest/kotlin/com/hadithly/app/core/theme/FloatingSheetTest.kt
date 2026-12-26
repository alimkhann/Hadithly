package com.hadithly.app.core.theme

import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.Text
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipe
import androidx.compose.ui.test.swipeLeft
import androidx.compose.ui.test.swipeUp
import androidx.compose.ui.unit.dp
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class FloatingSheetTest {
    @get:Rule val compose = createComposeRule()

    @Test fun opensAndClosesThenHandsOffExactlyOnce() {
        var dismissals = 0
        var handoffs = 0
        compose.setContent {
            HadithlyTheme {
                var open by remember { mutableStateOf(false) }
                Button(onClick = {
                    open = true
                }, modifier = Modifier.testTag("test.open")) { Text("Open") }
                if (open) {
                    FloatingSheet(.66f, onDismiss = {
                        dismissals++
                        open = false
                    }) { close, closeThen ->
                        Column {
                            Button(onClick = close, modifier = Modifier.testTag("test.close")) {
                                Text("Close")
                            }
                            Button(onClick = {
                                closeThen {
                                    handoffs++
                                    open = false
                                }
                            }, modifier = Modifier.testTag("test.handoff")) { Text("Next") }
                        }
                    }
                }
            }
        }
        compose.onNodeWithTag("test.open").performClick()
        compose.onNodeWithTag("floatingSheet.surface").assertIsDisplayed()
        compose.onNodeWithTag("test.close").performClick()
        compose.onNodeWithTag("floatingSheet.surface").assertDoesNotExist()
        compose.runOnIdle {
            assertEquals(1, dismissals)
            assertEquals(0, handoffs)
        }
        compose.onNodeWithTag("test.open").performClick()
        compose.onNodeWithTag("floatingSheet.surface").assertIsDisplayed()
        compose.onNodeWithTag("test.handoff").performClick()
        compose.onNodeWithTag("floatingSheet.surface").assertDoesNotExist()
        compose.runOnIdle {
            assertEquals(1, dismissals)
            assertEquals(1, handoffs)
        }
    }

    @Test fun shortDirectPullReturnsAndLongPullDismisses() {
        var dismissals = 0
        compose.setContent {
            HadithlyTheme {
                var open by remember { mutableStateOf(true) }
                if (open) {
                    FloatingSheet(.66f, onDismiss = {
                        dismissals++
                        open = false
                    }) { _, _ ->
                        Column(Modifier.fillMaxSize()) {
                            Box(Modifier.fillMaxWidth().height(80.dp).testTag("pan.header")) {
                                Text("Header")
                            }
                        }
                    }
                }
            }
        }
        val header = compose.onNodeWithTag("pan.header")
        val settled = header.fetchSemanticsNode().boundsInRoot
        header.performTouchInput {
            val start = center
            swipe(start, start + Offset(0f, height * .39f), durationMillis = 450)
        }
        compose.onNodeWithTag("floatingSheet.surface").assertIsDisplayed()
        assertEquals(settled.top, header.fetchSemanticsNode().boundsInRoot.top, 2f)
        compose.runOnIdle { assertEquals(0, dismissals) }
        header.performTouchInput {
            val start = center
            swipe(start, start + Offset(0f, height * 2.2f), durationMillis = 500)
        }
        compose.onNodeWithTag("floatingSheet.surface").assertDoesNotExist()
        compose.runOnIdle { assertEquals(1, dismissals) }
    }

    @Test fun scrollAtTopHandsOffButAwayFromTopAndHorizontalPickerNeverDismiss() {
        var dismissals = 0
        lateinit var bodyScroll: ScrollState
        lateinit var horizontalScroll: ScrollState
        compose.setContent {
            HadithlyTheme {
                var open by remember { mutableStateOf(true) }
                if (open) {
                    FloatingSheet(.70f, onDismiss = {
                        dismissals++
                        open = false
                    }) { _, _ ->
                        Column(Modifier.fillMaxSize()) {
                            Text("Header", modifier = Modifier.padding(16.dp))
                            horizontalScroll = rememberScrollState()
                            Row(
                                Modifier.fillMaxWidth().height(
                                    80.dp
                                ).horizontalScroll(horizontalScroll).testTag("pan.picker")
                            ) {
                                repeat(8) {
                                    Text("Option $it", Modifier.width(110.dp).padding(8.dp))
                                }
                            }
                            bodyScroll = rememberScrollState()
                            Column(
                                Modifier.weight(
                                    1f
                                ).fillMaxWidth().verticalScroll(bodyScroll).testTag("pan.body")
                            ) {
                                repeat(40) {
                                    Text(
                                        "Row $it",
                                        Modifier.fillMaxWidth().height(44.dp).padding(8.dp)
                                    )
                                }
                            }
                        }
                    }
                }
            }
        }
        compose.onNodeWithTag("pan.picker").performTouchInput { swipeLeft() }
        compose.runOnIdle {
            assertTrue(horizontalScroll.value > 0)
            assertEquals(0, dismissals)
        }
        val body = compose.onNodeWithTag("pan.body")
        body.performTouchInput { swipeUp(durationMillis = 500) }
        compose.runOnIdle { assertTrue(bodyScroll.value > 0) }
        body.performTouchInput {
            val start = Offset(center.x, height * .20f)
            swipe(start, start + Offset(0f, height * .18f), durationMillis = 450)
        }
        compose.onNodeWithTag("floatingSheet.surface").assertIsDisplayed()
        compose.runOnIdle {
            assertTrue(bodyScroll.value > 0)
            assertEquals(0, dismissals)
        }
        // Scroll back to top by using only the remaining amount; any small
        // leftover pull must return rather than dismissing the sheet.
        val remaining = compose.runOnIdle { bodyScroll.value }
        body.performTouchInput {
            val start = Offset(center.x, height * .07f)
            swipe(start, start + Offset(0f, remaining.toFloat() + 8f), durationMillis = 700)
        }
        compose.waitUntil(5_000) { bodyScroll.value == 0 }
        compose.onNodeWithTag("floatingSheet.surface").assertIsDisplayed()
        body.performTouchInput {
            val start = Offset(center.x, height * .20f)
            swipe(start, start + Offset(0f, height * .08f), durationMillis = 420)
        }
        compose.onNodeWithTag("floatingSheet.surface").assertIsDisplayed()
        body.performTouchInput {
            val start = Offset(center.x, height * .20f)
            swipe(start, start + Offset(0f, height * .55f), durationMillis = 550)
        }
        compose.onNodeWithTag("floatingSheet.surface").assertDoesNotExist()
        compose.runOnIdle { assertEquals(1, dismissals) }
    }

    @Test fun fastShortFlickAtTopDismissesWithoutLongPull() {
        var dismissals = 0
        compose.setContent {
            HadithlyTheme {
                var open by remember { mutableStateOf(true) }
                if (open) {
                    FloatingSheet(.70f, onDismiss = {
                        dismissals++
                        open = false
                    }) { _, _ ->
                        val scroll = rememberScrollState()
                        Column(Modifier.fillMaxSize().verticalScroll(scroll).testTag("pan.flick")) {
                            repeat(40) {
                                Text("Row $it", Modifier.fillMaxWidth().height(44.dp).padding(8.dp))
                            }
                        }
                    }
                }
            }
        }
        // This travels much less than the 18% detent threshold, but with
        // deliberate positive velocity from the body's top.
        compose.onNodeWithTag("pan.flick").performTouchInput {
            val start = Offset(center.x, height * .25f)
            swipe(start, start + Offset(0f, height * .11f), durationMillis = 40)
        }
        compose.onNodeWithTag("floatingSheet.surface").assertDoesNotExist()
        compose.runOnIdle { assertEquals(1, dismissals) }
    }
}
