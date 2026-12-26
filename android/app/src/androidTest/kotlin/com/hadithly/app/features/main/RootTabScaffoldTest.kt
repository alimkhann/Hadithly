package com.hadithly.app.features.main

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.Text
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.DeviceConfigurationOverride
import androidx.compose.ui.test.FontScale
import androidx.compose.ui.test.ForcedSize
import androidx.compose.ui.test.SemanticsMatcher
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.click
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToIndex
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.swipe
import androidx.compose.ui.test.then
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.theme.LocalizedPreview
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class RootTabScaffoldTest {
    @get:Rule
    val compose = createComposeRule()

    @Test
    fun tabLabelPreferenceKeepsSelectedTabAndNormalDockHeight() {
        var showLabels by mutableStateOf(false)
        var selected by mutableIntStateOf(1)
        compose.setContent {
            LocalizedPreview(ReaderTheme.DARK, "en") {
                RootTabScaffold(selected = selected, onSelect = {
                    selected = it
                }, showLabels = showLabels) {
                    Box(Modifier.fillMaxSize())
                }
            }
        }
        compose.onNode(hasTestTag("tabs.library")).assertIsSelected()
        val compact = bounds("tabs.bar")
        compose.onNode(
            hasTestTag("tabs.library.label"),
            useUnmergedTree = true
        ).assertDoesNotExist()
        compose.runOnIdle { showLabels = true }
        compose.onNode(hasTestTag("tabs.library.label"), useUnmergedTree = true).assertExists()
        compose.onNode(hasTestTag("tabs.library")).assertIsSelected()
        assertEquals(compact.height, bounds("tabs.bar").height, 1f)
        compose.onNode(hasTestTag("tabs.saved")).performClick()
        compose.onNode(hasTestTag("tabs.saved")).assertIsSelected()
        compose.runOnIdle { showLabels = false }
        compose.onNode(hasTestTag("tabs.saved.label"), useUnmergedTree = true).assertDoesNotExist()
        compose.onNode(hasTestTag("tabs.saved")).assertIsSelected()
    }

    @Test
    fun scrollViewportExtendsBehindDockButFinalActionClearsIt() {
        var finalClicks = 0
        lateinit var visibleList: LazyListState
        compose.setContent {
            LocalizedPreview(ReaderTheme.DARK, "en") {
                val list = rememberLazyListState()
                visibleList = list
                RootTabScaffold(selected = 0, onSelect = {}) {
                    LazyColumn(
                        modifier = Modifier.fillMaxSize().testTag("fixture.list"),
                        state = list,
                        contentPadding = mainTabContentPadding()
                    ) {
                        items((0..29).toList(), key = { it }) { row ->
                            Text(
                                text = "Content row $row",
                                modifier = Modifier
                                    .fillMaxWidth()
                                    .height(72.dp)
                                    .testTag("fixture.row")
                                    .clickable { if (row == 29) finalClicks++ }
                            )
                        }
                        item { Box(Modifier.fillMaxWidth().height(1.dp).testTag("fixture.end")) }
                    }
                }
            }
        }

        val listBounds = bounds("fixture.list")
        val dock = bounds("tabs.bar")
        assertTrue(
            "The list viewport reaches beyond the floating dock",
            listBounds.bottom > dock.bottom
        )
        assertTrue(
            "An actual visible row crosses the dock, not just its layout bounds",
            compose.onAllNodes(hasTestTag("fixture.row")).fetchSemanticsNodes()
                .map { it.boundsInRoot }.any { it.top < dock.bottom && it.bottom > dock.top }
        )
        val gutter = (dock.left - listBounds.left) / 2f
        val dockCenterInList = dock.center.y - listBounds.top
        val scroller = compose.onNode(hasTestTag("fixture.list"))
        scroller.performTouchInput {
            swipe(
                start = Offset(gutter, dockCenterInList),
                end = Offset(
                    gutter,
                    dockCenterInList / 2f
                )
            )
        }
        compose.runOnIdle {
            assertTrue(
                "The side gutter still passes vertical gestures to content",
                visibleList.firstVisibleItemIndex > 0
            )
        }

        scroller.performScrollToIndex(30)
        val lastRow = compose.onNode(hasTestTag("fixture.row") and hasText("Content row 29"))
        assertTrue(
            "The final row scrolls wholly clear of the dock",
            lastRow.fetchSemanticsNode().boundsInRoot.bottom <= dock.top
        )
        lastRow.performClick()
        compose.runOnIdle { assertEquals(1, finalClicks) }
    }

    @Test
    fun topInsetBelongsToScrollableContentNotTheViewport() {
        lateinit var list: LazyListState
        lateinit var scope: CoroutineScope
        compose.setContent {
            LocalizedPreview(ReaderTheme.DARK, "en") {
                list = rememberLazyListState()
                scope = rememberCoroutineScope()
                RootTabScaffold(
                    selected = 0,
                    onSelect = {},
                    contentWindowInsets = WindowInsets(top = 24.dp)
                ) {
                    LazyColumn(
                        state = list,
                        modifier = Modifier.fillMaxSize().testTag("edge.list"),
                        contentPadding = mainTabContentPadding()
                    ) {
                        items((0..10).toList()) { row ->
                            Box(Modifier.fillMaxWidth().height(80.dp).testTag("edge.row.$row"))
                        }
                    }
                }
            }
        }
        val viewport = bounds("edge.list")
        val safe = with(compose.density) { 24.dp.toPx() }
        val start = bounds("edge.row.0")
        assertEquals(viewport.top + safe, start.top, 1.5f)
        compose.runOnIdle {
            scope.launch { list.scrollToItem(0, (safe / 2).toInt()) }
        }
        compose.waitForIdle()
        val moved = bounds("edge.row.0")
        assertTrue(moved.top < viewport.top + safe)
        assertTrue(moved.top > viewport.top)
    }

    @Test
    fun realUnderlayTintAndMaterialSelectionKeepAccessibleTargets() {
        compose.setContent {
            LocalizedPreview(ReaderTheme.DARK, "en") {
                var selected by remember { mutableIntStateOf(1) }
                RootTabScaffold(selected = selected, onSelect = { selected = it }) {
                    Row(Modifier.fillMaxSize()) {
                        Box(Modifier.weight(1f).fillMaxHeight().background(Color.White))
                        Box(Modifier.weight(1f).fillMaxHeight().background(Color.Black))
                    }
                }
            }
        }

        val image = compose.onRoot().captureToImage().asAndroidBitmap()
        val dock = bounds("tabs.bar")
        with(compose.density) {
            assertEquals(54.dp.toPx(), dock.height, 1.5f)
            val viewport = bounds("tabs.viewport")
            assertEquals(minOf(244.dp.toPx(), viewport.width - 40.dp.toPx()), dock.width, 1.5f)
            assertEquals(viewport.center.x, dock.center.x, 1.5f)
        }
        val y = (dock.top + dock.height * 0.46f).toInt()
        val lightUnderlay = Color(image.getPixel((dock.left + dock.width * 0.07f).toInt(), y))
        val darkUnderlay = Color(image.getPixel((dock.right - dock.width * 0.07f).toInt(), y))
        assertTrue(
            "The same dock tint composes differently over genuine light and dark content",
            lightUnderlay.luminance() - darkUnderlay.luminance() > 0.006f
        )
        val appGap = (dock.bottom + with(compose.density) { 3.dp.toPx() }).toInt()
        val gutterX = (dock.left / 2f).toInt()
        // Verify app gutters have no tint at all; only the floating surface receives alpha.
        assertEquals(Color.White, Color(image.getPixel(gutterX, y)))
        assertEquals(Color.White, Color(image.getPixel(gutterX, appGap)))
        assertPillEncloses("tabs.library")

        for ((tag, title) in listOf(
            "today" to "Home",
            "library" to "Library",
            "saved" to "Saved"
        )) {
            compose.onNode(hasTestTag("tabs.$tag")).assert(
                SemanticsMatcher.expectValue(SemanticsProperties.ContentDescription, listOf(title))
            )
            compose.onNode(
                hasTestTag("tabs.$tag.label"),
                useUnmergedTree = true
            ).assertDoesNotExist()
        }
        val minimumTarget = with(compose.density) { 48.dp.toPx() }
        for (tag in listOf("tabs.today", "tabs.library", "tabs.saved")) {
            val target = bounds(tag)
            assertTrue("$tag width", target.width + 1 >= minimumTarget)
            assertTrue("$tag height", target.height + 1 >= minimumTarget)
        }
        compose.onNode(hasTestTag("tabs.library")).assertIsSelected()
        compose.onNode(hasTestTag("tabs.saved")).performClick().assertIsSelected()
        compose.onNode(hasTestTag("tabs.library")).assertIsNotSelected()
    }

    @Test
    fun ordinaryTouchCommitsAndSlidesThePillWithoutMovingTouchTargets() {
        val commits = mutableListOf<Int>()
        compose.setContent {
            LocalizedPreview(ReaderTheme.DARK, "en") {
                var selected by remember { mutableIntStateOf(0) }
                RootTabScaffold(selected = selected, onSelect = {
                    commits += it
                    selected = it
                }) {}
            }
        }
        val before = bounds("tabs.today")
        val destination = bounds("tabs.saved")
        compose.mainClock.autoAdvance = false
        try {
            compose.onRoot().performTouchInput { click(destination.center) }
            compose.mainClock.advanceTimeBy(112)
            val x = bounds("tabs.travellingPill").center.x
            assertTrue(x > before.center.x + 2f && x < destination.center.x - 2f)
            assertEquals(destination, bounds("tabs.saved"))
            compose.onNode(hasTestTag("tabs.saved")).assertIsSelected()
            compose.mainClock.advanceTimeBy(400)
            compose.onNode(hasTestTag("tabs.travellingPill")).assertDoesNotExist()
            assertPillEncloses("tabs.saved")
            compose.runOnIdle { assertEquals(listOf(2), commits) }
        } finally {
            compose.mainClock.autoAdvance = true
        }
    }

    @Test
    fun singleRowPillTracksBetweenTabsBeforeTheReleaseCommits() {
        val commits = mutableListOf<Int>()
        compose.setContent {
            LocalizedPreview(ReaderTheme.DARK, "en") {
                var selected by remember { mutableIntStateOf(0) }
                RootTabScaffold(selected = selected, onSelect = {
                    commits += it
                    selected = it
                }) {}
            }
        }

        val first = bounds("tabs.today").center
        val second = bounds("tabs.library").center
        val halfway = Offset((first.x + second.x) / 2f, first.y)
        val root = compose.onRoot()
        root.performTouchInput {
            down(first)
            moveTo(halfway)
        }
        assertEquals(halfway.x, bounds("tabs.travellingPill").center.x, 2f)
        compose.onNode(hasTestTag("tabs.today")).assertIsSelected()
        compose.runOnIdle { assertTrue(commits.isEmpty()) }

        root.performTouchInput {
            moveTo(second)
            up()
        }
        compose.onNode(hasTestTag("tabs.library")).assertIsSelected()
        compose.runOnIdle { assertEquals(listOf(1), commits) }
        assertPillEncloses("tabs.library")
    }

    @Test
    fun twoRowRtlDragPreviewsThenCommitsExactlyOnceFromMeasuredTargets() {
        val commits = mutableListOf<Int>()
        setRtlLargeDock(commits)
        val dock = bounds("tabs.bar")
        val today = bounds("tabs.today")
        val saved = bounds("tabs.saved")
        assertTrue(
            "Fixture actually wraps to two measured rows",
            saved.center.y > today.center.y
        )
        val group = SemanticsMatcher.keyIsDefined(SemanticsProperties.SelectableGroup)
        val groups = compose.onAllNodes(
            group and hasAnyAncestor(hasTestTag("tabs.bar")),
            useUnmergedTree = true
        ).fetchSemanticsNodes()
        assertEquals(1, groups.size)
        for (tag in listOf("today", "library", "saved")) {
            compose.onNode(hasTestTag("tabs.$tag"))
                .assert(SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.Tab))
        }

        val root = compose.onRoot()
        root.performTouchInput {
            down(today.center)
            moveTo(saved.center)
        }
        compose.onNode(hasTestTag("tabs.today")).assertIsSelected()
        compose.onNode(hasTestTag("tabs.saved")).assertIsNotSelected()
        assertPillEncloses("tabs.saved")
        compose.runOnIdle { assertTrue("Preview must not navigate", commits.isEmpty()) }

        root.performTouchInput { up() }
        compose.onNode(hasTestTag("tabs.saved")).assertIsSelected()
        compose.runOnIdle { assertEquals(listOf(2), commits) }
        assertTrue("The measured target remained inside the dock", dock.contains(saved.center))

        // A regular physical tap still goes through selectable, not the scrub recognizer.
        val libraryCenter = bounds("tabs.library").center
        root.performTouchInput { click(libraryCenter) }
        compose.onNode(hasTestTag("tabs.library")).assertIsSelected()
        compose.runOnIdle { assertEquals(listOf(2, 1), commits) }
    }

    @Test
    fun scrubReleasedOffDockOrCanceledRestoresCommittedPill() {
        val commits = mutableListOf<Int>()
        setRtlLargeDock(commits)
        val root = compose.onRoot()
        val dock = bounds("tabs.bar")
        val from = bounds("tabs.today").center
        val over = bounds("tabs.saved").center
        val outside = Offset(dock.center.x, dock.top - 16f)
        root.performTouchInput {
            down(from)
            moveTo(over)
            moveTo(outside)
            up()
        }
        compose.onNode(hasTestTag("tabs.today")).assertIsSelected()
        assertPillEncloses("tabs.today")
        compose.runOnIdle { assertTrue(commits.isEmpty()) }

        root.performTouchInput {
            down(from)
            moveTo(over)
        }
        assertPillEncloses("tabs.saved")
        root.performTouchInput { cancel() }
        compose.onNode(hasTestTag("tabs.today")).assertIsSelected()
        assertPillEncloses("tabs.today")
        compose.runOnIdle { assertTrue(commits.isEmpty()) }
    }

    @Test
    fun wideRtlLargeDockCapsuleFillsItsSegmentWithoutMovingHitTargets() {
        val commits = mutableListOf<Int>()
        lateinit var layoutDensity: Density
        compose.setContent {
            DeviceConfigurationOverride(
                DeviceConfigurationOverride.ForcedSize(DpSize(820.dp, 375.dp)) then
                    DeviceConfigurationOverride.FontScale(2f)
            ) {
                LocalizedPreview(ReaderTheme.DARK, "ar") {
                    layoutDensity = LocalDensity.current
                    var tab by remember { mutableIntStateOf(1) }
                    RootTabScaffold(selected = tab, onSelect = {
                        commits += it
                        tab = it
                    }) {}
                }
            }
        }

        val tags = listOf("tabs.today", "tabs.library", "tabs.saved")
        val before = tags.map(::bounds)
        assertTrue(before.zipWithNext().all { (start, end) -> start.left > end.left })
        assertTrue(before.all { it.center.y == before.first().center.y })
        val group = SemanticsMatcher.keyIsDefined(SemanticsProperties.SelectableGroup)
        assertEquals(
            1,
            compose.onAllNodes(
                group and hasAnyAncestor(hasTestTag("tabs.bar")),
                useUnmergedTree = true
            ).fetchSemanticsNodes().size
        )
        assertPillEncloses("tabs.library", layoutDensity)

        val root = compose.onRoot()
        root.performTouchInput { click(before.last().center) }
        compose.onNode(hasTestTag("tabs.saved")).assertIsSelected()
        assertPillEncloses("tabs.saved", layoutDensity)
        assertEquals(before, tags.map(::bounds))
        compose.runOnIdle { assertEquals(listOf(2), commits) }
    }

    private fun setRtlLargeDock(commits: MutableList<Int>) {
        compose.setContent {
            LocalizedPreview(ReaderTheme.DARK, "ar") {
                DeviceConfigurationOverride(
                    DeviceConfigurationOverride.ForcedSize(DpSize(176.dp, 375.dp)) then
                        DeviceConfigurationOverride.FontScale(2f)
                ) {
                    var tab by remember { mutableIntStateOf(0) }
                    RootTabScaffold(selected = tab, onSelect = {
                        commits += it
                        tab = it
                    }) {}
                }
            }
        }
    }

    private fun assertPillEncloses(tag: String, density: Density = compose.density) {
        fun exact(suffix: String) =
            compose.onNode(hasTestTag("$tag.$suffix"), useUnmergedTree = true)
                .fetchSemanticsNode().boundsInRoot
        val pill = exact("pill")
        val cell = bounds(tag)
        val inset = with(density) { 3.dp.toPx() }
        assertEquals(inset, pill.left - cell.left, 1.5f)
        assertEquals(inset, cell.right - pill.right, 1.5f)
        assertEquals(inset, pill.top - cell.top, 1.5f)
        assertEquals(inset, cell.bottom - pill.bottom, 1.5f)
        val icon = exact("icon")
        assertTrue(
            "Pill encloses icon",
            icon.left >= pill.left && icon.right <= pill.right &&
                icon.top >= pill.top && icon.bottom <= pill.bottom
        )
    }

    private fun bounds(tag: String): Rect =
        compose.onNode(hasTestTag(tag)).fetchSemanticsNode().boundsInRoot
}
