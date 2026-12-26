package com.hadithly.app.features.settings

import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.unit.LayoutDirection
import com.hadithly.app.core.preferences.ReaderPreferences
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.theme.HadithlyTheme
import com.hadithly.app.core.theme.LocalAppScenery
import com.hadithly.app.core.theme.LocalEditScenery
import com.hadithly.app.core.theme.LocalReaderScenery
import com.hadithly.app.core.theme.Scenery
import com.hadithly.app.core.theme.WadiScene
import org.junit.Rule
import org.junit.Test

class AppearanceOptionsTest {
    @get:Rule val compose = createComposeRule()

    @Test
    fun inheritedReaderDimChangesOnlyReaderStateAndFollowsNewAppScene() {
        val writes = mutableListOf<Pair<Boolean, Scenery>>()
        val initialReader = Scenery(WadiScene.MUSANDAM, false, .35f)
        compose.setContent {
            var app by remember { mutableStateOf(Scenery(WadiScene.PETRA, true, .1f)) }
            var reader by remember { mutableStateOf(initialReader) }
            var preferences by remember { mutableStateOf(ReaderPreferences()) }
            HadithlyTheme {
                CompositionLocalProvider(
                    LocalAppScenery provides app,
                    LocalReaderScenery provides reader,
                    LocalEditScenery provides { isReader, value ->
                        writes += isReader to value
                        if (isReader) reader = value else app = value
                    }
                ) {
                    AppearanceOptions(
                        preferences,
                        {
                            preferences = preferences.copy(appTheme = it)
                        },
                        { preferences = preferences.copy(usesSeparateReaderTheme = it) },
                        { preferences = preferences.copy(readerTheme = it) }
                    )
                }
            }
        }
        val dim = compose.onNodeWithTag("settings.appearance.reader.dimming").performScrollTo()
        dim.performSemanticsAction(SemanticsActions.SetProgress) { it(.6f) }
        compose.runOnIdle {
            org.junit.Assert.assertEquals(initialReader.copy(dim = .6f), writes.last().second)
            org.junit.Assert.assertTrue(writes.last().first)
        }
        compose.onNodeWithTag("settings.appearance.separateReader").performScrollTo().assertIsOff()
        compose.onNodeWithTag("settings.appearance.scenes").performScrollTo()
        val nextScene = compose.onNodeWithTag("settings.appearance.scene.SINAI")
        nextScene.assertIsDisplayed().performClick()
        nextScene.assertIsSelected()
        val readerPreview = hasTestTag("settings.appearance.reader.phonePreview")
        compose.onNode(readerPreview).performScrollTo()
        compose.onNode(
            hasAnyAncestor(readerPreview) and
                hasContentDescription(WadiScene.SINAI.title, substring = true),
            useUnmergedTree = true
        ).assertExists()
        compose.onNodeWithTag("settings.appearance.reader.dimming").performScrollTo()
            .assertRangeInfoEquals(androidx.compose.ui.semantics.ProgressBarRangeInfo(.6f, 0f..1f))
        compose.runOnIdle {
            org.junit.Assert.assertEquals(
                initialReader.copy(dim = .6f),
                writes.last {
                    it.first
                }.second
            )
        }
        compose.onNodeWithTag("settings.appearance.separateReader").performScrollTo().assertIsOff()
    }

    @Test
    fun readerThemeChoicesAreASeparateConditionalGroup() {
        compose.setContent {
            var preferences by remember {
                mutableStateOf(
                    ReaderPreferences(
                        appTheme = ReaderTheme.LIGHT,
                        readerTheme = ReaderTheme.PAPER,
                        usesSeparateReaderTheme = false,
                    ),
                )
            }
            HadithlyTheme {
                AppearanceOptions(
                    preferences = preferences,
                    onAppTheme = { preferences = preferences.copy(appTheme = it) },
                    onSeparateReaderTheme = { preferences = preferences.copy(usesSeparateReaderTheme = it) },
                    onReaderTheme = { preferences = preferences.copy(readerTheme = it) },
                )
            }
        }

        compose.onNodeWithTag("settings.appearance.light").performScrollTo().assertIsSelected()
        compose.onNodeWithTag("settings.appearance.reader.paper").assertDoesNotExist()
        compose.onNodeWithTag(
            "settings.appearance.reader.dimming"
        ).performScrollTo().assertIsDisplayed()
        compose.onNodeWithTag("settings.appearance.separateReader").performScrollTo().assertIsOff()
        compose.onNodeWithTag("settings.appearance.separateReader").performClick()
        compose.onNodeWithTag(
            "settings.appearance.reader.paper"
        ).performScrollTo().assertIsSelected()
        compose.onNodeWithTag("settings.appearance.reader.dark").performScrollTo().performClick()
        compose.onNodeWithTag("settings.appearance.reader.dark").assertIsSelected()
        compose.onNodeWithTag("settings.appearance.separateReader").performScrollTo().performClick()
        compose.onNodeWithTag("settings.appearance.reader.dark").assertDoesNotExist()
        compose.onNodeWithTag("settings.appearance.light").performScrollTo().assertIsSelected()
    }

    @Test
    fun currentSceneIsSelectedAndSwipingCommitsOnlyTheSettledScene() {
        val saved = mutableListOf<Scenery>()
        compose.setContent {
            var scenery by remember { mutableStateOf(Scenery(WadiScene.ERG_CHEBBI)) }
            var prefs by remember { mutableStateOf(ReaderPreferences(appTheme = ReaderTheme.DARK)) }
            HadithlyTheme {
                CompositionLocalProvider(
                    LocalLayoutDirection provides LayoutDirection.Ltr,
                    LocalAppScenery provides scenery,
                    LocalEditScenery provides { reader, updated ->
                        if (!reader) {
                            scenery = updated
                            saved += updated
                        }
                    }
                ) {
                    AppearanceOptions(
                        prefs,
                        { prefs = prefs.copy(appTheme = it) },
                        { prefs = prefs.copy(usesSeparateReaderTheme = it) },
                        { prefs = prefs.copy(readerTheme = it) }
                    )
                }
            }
        }
        compose.onNodeWithTag(
            "settings.appearance.phonePreview"
        ).performScrollTo().assertIsDisplayed()
        val scenes = compose.onNodeWithTag("settings.appearance.scenes").performScrollTo()
        val initial = compose.onNodeWithTag(
            "settings.appearance.scene.ERG_CHEBBI"
        ).assertIsSelected()
        // The lane is much wider than one thumbnail. One physical page stride,
        // including spacing, is distinct from a full-lane multi-page drag.
        val stride = initial.fetchSemanticsNode().size.width * 1.20f
        scenes.performTouchInput {
            swipe(start = center, end = Offset(center.x - stride, center.y), durationMillis = 420)
        }
        compose.onNodeWithTag("settings.appearance.scene.AL_AHSA").assertIsSelected()
        compose.onNodeWithTag(
            "settings.appearance.selectedScene"
        ).assertTextEquals(WadiScene.AL_AHSA.title)
        compose.runOnIdle {
            org.junit.Assert.assertEquals(listOf(WadiScene.AL_AHSA), saved.map { it.scene })
        }

        // A deliberate long drag may cross more than one tile, but an intermediate
        // visible tile must never be persisted. Verify exact selected + saved identity.
        scenes.performTouchInput { swipeLeft() }
        val settled = compose.runOnIdle {
            org.junit.Assert.assertEquals(2, saved.size)
            saved.last().scene.also {
                org.junit.Assert.assertTrue(it.ordinal > WadiScene.AL_AHSA.ordinal)
            }
        }
        compose.onNodeWithTag("settings.appearance.scene." + settled.name).assertIsSelected()
        compose.onNodeWithTag("settings.appearance.selectedScene").assertTextEquals(settled.title)
        compose.onNodeWithTag("settings.appearance.background").performScrollTo().performClick()
        compose.onNodeWithTag("settings.appearance.dimming").assertDoesNotExist()
        compose.runOnIdle { org.junit.Assert.assertFalse(saved.last().visible) }
        compose.onNodeWithTag("settings.appearance.background").performClick()
        compose.onNodeWithTag("settings.appearance.dimming").performScrollTo().assertIsDisplayed()
        compose.runOnIdle { org.junit.Assert.assertTrue(saved.last().visible) }
        compose.onNodeWithTag(
            "settings.appearance.system"
        ).performScrollTo().performClick().assertIsSelected()
    }
}
