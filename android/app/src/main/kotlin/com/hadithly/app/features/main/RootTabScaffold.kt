package com.hadithly.app.features.main

import android.view.HapticFeedbackConstants
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animate
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.absoluteOffset
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Bookmark
import androidx.compose.material.icons.filled.BookmarkBorder
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.outlined.Home
import androidx.compose.material3.Icon
import androidx.compose.material3.Scaffold
import androidx.compose.material3.ScaffoldDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.ripple
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.res.vectorResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.hadithly.app.R
import com.hadithly.app.core.settings.performAppHapticFeedback
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.InterfaceMotion
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.ProvideFlatBackdrop
import com.hadithly.app.core.theme.RootScenicBackdrop
import com.hadithly.app.core.theme.WadiBackdropProfile
import com.hadithly.app.core.theme.dockGlass
import com.hadithly.app.core.theme.rememberDockBackdrop
import com.hadithly.app.core.theme.rememberMotionAllowed
import com.hadithly.app.core.theme.rememberScenicParallax
import com.hadithly.app.core.theme.rootTabScrollEdge
import kotlin.math.roundToInt
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
private val DockCornerRadius = 27.dp
private val DockCellHeight = 54.dp
private val DockMaxWidth = 244.dp
private val DockSelectionInset = 3.dp
private val NoTabDock = PaddingValues(0.dp)
private val LocalTabDock = staticCompositionLocalOf { NoTabDock }

private class TabViewportPadding(measured: PaddingValues) : PaddingValues by measured {
    override fun calculateTopPadding() = 0.dp
    override fun calculateBottomPadding() = 0.dp
}

private class TabConsumedInsets(measured: PaddingValues) : PaddingValues by measured {
    override fun calculateBottomPadding() = 0.dp
}

private class TabContentPadding(
    private val content: PaddingValues,
    private val measuredDock: PaddingValues
) : PaddingValues by content {
    override fun calculateTopPadding() =
        content.calculateTopPadding() + measuredDock.calculateTopPadding()
    override fun calculateBottomPadding() =
        content.calculateBottomPadding() + measuredDock.calculateBottomPadding() + 8.dp
}

/**
 * Use this inside the actual scroll container (not on its viewport). The bottom
 * value is read at measure time, including a transient undo banner exactly once.
 */
@Composable
internal fun mainTabContentPadding(content: PaddingValues = NoTabDock): PaddingValues {
    val dock = LocalTabDock.current
    return remember(content, dock) {
        if (dock === NoTabDock) content else TabContentPadding(content, dock)
    }
}

@Composable
internal fun RootTabHeading(title: String, modifier: Modifier = Modifier) {
    Box(
        modifier.heightIn(min = 44.dp).semantics { heading() },
        contentAlignment = Alignment.CenterStart
    ) {
        Text(
            title,
            style = ChromeType.rootHeading,
            color = LocalHadithlyColors.current.textPrimary
        )
    }
}

@Composable
internal fun RootTabScaffold(
    selected: Int,
    onSelect: (Int) -> Unit,
    modifier: Modifier = Modifier,
    aboveDock: @Composable () -> Unit = {},
    contentWindowInsets: WindowInsets = ScaffoldDefaults.contentWindowInsets,
    showLabels: Boolean = false,
    content: @Composable () -> Unit
) {
    val blur = rememberDockBackdrop()
    val profile = when (selected) {
        0 -> WadiBackdropProfile.Home
        1 -> WadiBackdropProfile.Library
        else -> WadiBackdropProfile.Flat
    }
    val parallax = rememberScenicParallax()
    RootScenicBackdrop(profile, parallax = parallax)
    ProvideFlatBackdrop(enabled = selected == 2) {
        Scaffold(
            modifier = modifier,
            containerColor = Color.Transparent,
            contentWindowInsets = contentWindowInsets,
            bottomBar = {
                Box {
                    Column {
                        aboveDock()
                        HadithlyBottomNavigation(selected, blur, showLabels, onSelect)
                    }
                }
            }
        ) { measuredDock ->
            val viewportPadding = remember(measuredDock) { TabViewportPadding(measuredDock) }
            val consumedInsets = remember(measuredDock) { TabConsumedInsets(measuredDock) }
            Box(
                modifier = Modifier
                    .fillMaxSize()
                    .padding(viewportPadding)
                    .consumeWindowInsets(consumedInsets)
                    .imePadding()
                    .rootTabScrollEdge(blur, measuredDock.calculateTopPadding())
                    .then(
                        if (selected != 2 &&
                            parallax.enabled
                        ) {
                            Modifier.nestedScroll(parallax)
                        } else {
                            Modifier
                        }
                    )
                    .testTag("tabs.viewport")
            ) {
                CompositionLocalProvider(LocalTabDock provides measuredDock) {
                    content()
                }
            }
        }
    }
}

@Composable
internal fun HadithlyBottomNavigation(
    selected: Int,
    showLabels: Boolean = false,
    onSelect: (Int) -> Unit
) {
    HadithlyBottomNavigation(selected, null, showLabels, onSelect)
}

@Composable
private fun HadithlyBottomNavigation(
    selected: Int,
    blur: com.hadithly.app.core.theme.DockBackdrop?,
    showLabels: Boolean,
    onSelect: (Int) -> Unit
) {
    val colors = LocalHadithlyColors.current
    val destinations = listOf(
        RootDestination(
            stringResource(R.string.app_today),
            Icons.Outlined.Home,
            "tabs.today",
            activeIcon = Icons.Filled.Home
        ),
        RootDestination(
            stringResource(R.string.app_library),
            ImageVector.vectorResource(R.drawable.ic_tab_library),
            "tabs.library"
        ),
        RootDestination(
            stringResource(R.string.app_saved),
            Icons.Filled.BookmarkBorder,
            "tabs.saved",
            activeIcon = Icons.Filled.Bookmark
        )
    )
    val density = LocalDensity.current
    val labelStyle = ChromeType.caption.copy(fontSize = 11.sp, lineHeight = 13.sp)
    val measurer = rememberTextMeasurer()
    val labelCellWidth = if (showLabels) {
        with(density) {
            maxOf(
                48.dp,
                destinations.maxOf { measurer.measure(it.title, labelStyle).size.width }.toDp() +
                    12.dp
            )
        }
    } else {
        48.dp
    }
    val actualSelection by rememberUpdatedState(selected)
    val selectTab by rememberUpdatedState(onSelect)
    val hapticView = LocalView.current
    fun commitTab(index: Int) {
        if (index !=
            actualSelection
        ) {
            hapticView.performAppHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
        }
        selectTab(index)
    }
    val hitTargets = remember { RootDockHitTargets(destinations.size) }
    var preview by remember { mutableStateOf<Int?>(null) }
    var pillX by remember { mutableFloatStateOf(0f) }
    var pillMoving by remember { mutableStateOf(false) }
    var settleJob by remember { mutableStateOf<Job?>(null) }
    val scope = rememberCoroutineScope()
    val allowMotion by rememberUpdatedState(rememberMotionAllowed())
    BoxWithConstraints(
        modifier = Modifier
            .fillMaxWidth()
            .navigationBarsPadding()
            .padding(start = 20.dp, top = 8.dp, end = 20.dp, bottom = 6.dp),
        contentAlignment = Alignment.Center
    ) {
        // Preserve existing compact targets; labels may widen the dock, especially at large text sizes.
        val singleRow = maxWidth >= labelCellWidth * destinations.size
        val columns = if (singleRow) destinations.size else 2
        val dockShape = RoundedCornerShape(DockCornerRadius)
        Surface(
            modifier = Modifier
                .widthIn(max = maxOf(DockMaxWidth, labelCellWidth * destinations.size))
                .fillMaxWidth()
                .dockGlass(dockShape, blur)
                .testTag("tabs.bar"),
            shape = dockShape,
            color = Color.Transparent
        ) {
            Box {
                val travelling = singleRow && pillMoving
                if (travelling) {
                    TravellingDockPill(
                        hitTargets,
                        preview ?: selected,
                        { pillX },
                        colors.interactiveSoft,
                        colors.textPrimary.copy(alpha = 0.15f),
                        Modifier.matchParentSize()
                    )
                }
                Column(
                    with(hitTargets) {
                        Modifier
                            .selectableGroup()
                            .rootTabDrag(
                                singleRow,
                                DockCornerRadius,
                                { actualSelection },
                                { preview = it },
                                onTrack = { x ->
                                    settleJob?.cancel()
                                    pillX = x
                                    pillMoving = true
                                },
                                onRelease = { destination, velocity ->
                                    settleJob?.cancel()
                                    val end = hitTargets.boundsFor(destination)?.center?.x
                                    if (!allowMotion || end == null || !pillMoving) {
                                        pillMoving = false
                                    } else {
                                        settleJob = scope.launch {
                                            animate(
                                                initialValue = pillX,
                                                targetValue = end,
                                                initialVelocity = velocity.coerceIn(-2600f, 2600f),
                                                animationSpec = spring(
                                                    dampingRatio = 0.82f,
                                                    stiffness = Spring.StiffnessMediumLow
                                                )
                                            ) { x, _ -> pillX = x }
                                            pillMoving = false
                                        }
                                    }
                                },
                                onCommit = ::commitTab
                            )
                    }
                ) {
                    destinations.chunked(columns).forEachIndexed { rowIndex, row ->
                        Row(Modifier.fillMaxWidth()) {
                            row.forEachIndexed { column, destination ->
                                val index = rowIndex * columns + column
                                RootTabCell(
                                    destination = destination,
                                    showLabels = showLabels,
                                    labelStyle = labelStyle,
                                    selected = selected == index,
                                    highlighted = (preview ?: selected) == index,
                                    paintPill = !travelling,
                                    onSelect = {
                                        if (index != actualSelection) {
                                            val start = if (pillMoving) {
                                                pillX
                                            } else {
                                                hitTargets.boundsFor(
                                                    actualSelection
                                                )?.center?.x
                                            }
                                            val end = hitTargets.boundsFor(index)?.center?.x
                                            settleJob?.cancel()
                                            if (allowMotion && singleRow && start != null &&
                                                end != null
                                            ) {
                                                pillX = start
                                                pillMoving = true
                                                settleJob = scope.launch {
                                                    animate(
                                                        initialValue = start,
                                                        targetValue = end,
                                                        animationSpec = tween(
                                                            InterfaceMotion.STEP,
                                                            easing = FastOutSlowInEasing
                                                        )
                                                    ) { x, _ -> pillX = x }
                                                    pillMoving = false
                                                }
                                            } else {
                                                pillMoving = false
                                            }
                                        }
                                        commitTab(index)
                                    },
                                    modifier = with(hitTargets) {
                                        Modifier.weight(1f).recordTab(index)
                                    }
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun TravellingDockPill(
    targets: RootDockHitTargets,
    tab: Int,
    centerX: () -> Float,
    color: Color,
    rim: Color,
    modifier: Modifier
) {
    val density = LocalDensity.current
    val bounds = targets.boundsFor(tab) ?: return
    val inset = with(density) { DockSelectionInset.toPx() }
    val width = bounds.width - inset * 2
    val height = bounds.height - inset * 2
    if (width <= 0f || height <= 0f) return
    Box(modifier) {
        Box(
            Modifier.absoluteOffset {
                val left = (centerX() - width / 2).coerceIn(
                    inset,
                    (targets.dockWidth() - width - inset).coerceAtLeast(inset)
                )
                IntOffset(left.roundToInt(), (bounds.top + inset).roundToInt())
            }.size(
                with(density) { width.toDp() },
                with(density) { height.toDp() }
            ).background(color, CircleShape)
                .border(0.5.dp, rim, CircleShape)
                .testTag("tabs.travellingPill")
        )
    }
}

@Composable
private fun RootTabCell(
    destination: RootDestination,
    showLabels: Boolean,
    labelStyle: androidx.compose.ui.text.TextStyle,
    selected: Boolean,
    highlighted: Boolean,
    paintPill: Boolean,
    onSelect: () -> Unit,
    modifier: Modifier
) {
    val colors = LocalHadithlyColors.current
    val cellClip = RoundedCornerShape(DockCornerRadius)
    val tint = if (highlighted) colors.textPrimary else colors.textPrimary.copy(alpha = 0.87f)
    val capsule = colors.interactiveSoft
    Box(
        modifier
            .sizeIn(minWidth = 48.dp)
            .heightIn(min = DockCellHeight)
            .clip(cellClip)
            .selectable(
                selected = selected,
                interactionSource = null,
                indication = ripple(),
                role = Role.Tab,
                onClick = onSelect
            )
            .semantics { contentDescription = destination.title }
            .testTag(destination.tag),
        contentAlignment = Alignment.Center
    ) {
        // Paint the measured cell, without letting the highlight change layout or touch bounds.
        if (highlighted && paintPill) {
            Box(Modifier.matchParentSize().padding(DockSelectionInset)) {
                Box(
                    Modifier.fillMaxSize()
                        .background(capsule, CircleShape)
                        .testTag("${destination.tag}.pill")
                )
            }
        }
        Column(
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(2.dp),
            modifier = Modifier.padding(horizontal = 4.dp, vertical = 4.dp)
        ) {
            Icon(
                destination.activeIcon.takeIf { selected } ?: destination.icon,
                contentDescription = null,
                modifier = Modifier.size(25.dp).testTag("${destination.tag}.icon"),
                tint = tint
            )
            if (showLabels) {
                Text(
                    destination.title,
                    style = labelStyle,
                    color = tint,
                    textAlign = TextAlign.Center,
                    maxLines = 2,
                    modifier = Modifier.testTag("${destination.tag}.label").clearAndSetSemantics {
                    }
                )
            }
        }
    }
}

private data class RootDestination(
    val title: String,
    val icon: ImageVector,
    val tag: String,
    val activeIcon: ImageVector? = null
)
