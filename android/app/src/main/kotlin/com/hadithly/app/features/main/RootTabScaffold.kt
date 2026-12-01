package com.hadithly.app.features.main

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsBottomHeight
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.BookmarkBorder
import androidx.compose.material.icons.filled.CollectionsBookmark
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.WbSunny
import androidx.compose.material3.Icon
import androidx.compose.material3.NavigationItemIconPosition
import androidx.compose.material3.Scaffold
import androidx.compose.material3.ShortNavigationBar
import androidx.compose.material3.ShortNavigationBarItem
import androidx.compose.material3.ShortNavigationBarItemDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.hadithly.app.R
import com.hadithly.app.core.theme.LocalHadithlyColors

private val NoTabDock = PaddingValues(0.dp)
private val LocalTabDock = staticCompositionLocalOf { NoTabDock }

private class TabViewportPadding(measured: PaddingValues) : PaddingValues by measured {
    override fun calculateBottomPadding() = 0.dp
}

private class TabContentPadding(
    private val content: PaddingValues,
    private val measuredDock: PaddingValues
) : PaddingValues by content {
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
internal fun RootTabScaffold(
    selected: Int,
    onSelect: (Int) -> Unit,
    modifier: Modifier = Modifier,
    contentUnderDock: Boolean = true,
    aboveDock: @Composable () -> Unit = {},
    content: @Composable () -> Unit
) {
    val background = LocalHadithlyColors.current.background
    Scaffold(
        modifier = modifier,
        containerColor = background,
        bottomBar = {
            Box {
                // The shelf can show content through it; Android's gesture handle still needs
                // the stable screen background, independently of any scrolling book cover.
                Spacer(
                    Modifier.align(Alignment.BottomCenter).fillMaxWidth()
                        .windowInsetsBottomHeight(WindowInsets.navigationBars)
                        .background(background)
                )
                Column {
                    aboveDock()
                    HadithlyBottomNavigation(selected, onSelect)
                }
            }
        }
    ) { measuredDock ->
        val viewportPadding = remember(measuredDock, contentUnderDock) {
            if (contentUnderDock) TabViewportPadding(measuredDock) else measuredDock
        }
        Box(
            modifier = Modifier
                .fillMaxSize()
                .padding(viewportPadding)
                .consumeWindowInsets(viewportPadding)
                .imePadding()
                .testTag("tabs.viewport")
        ) {
            CompositionLocalProvider(
                LocalTabDock provides if (contentUnderDock) measuredDock else NoTabDock
            ) {
                content()
            }
        }
    }
}

@Composable
internal fun HadithlyBottomNavigation(selected: Int, onSelect: (Int) -> Unit) {
    val colors = LocalHadithlyColors.current
    val destinations = listOf(
        RootDestination(stringResource(R.string.app_today), Icons.Filled.WbSunny, "tabs.today"),
        RootDestination(
            stringResource(R.string.app_library),
            Icons.Filled.CollectionsBookmark,
            "tabs.library"
        ),
        RootDestination(
            stringResource(R.string.app_saved),
            Icons.Filled.BookmarkBorder,
            "tabs.saved"
        ),
        RootDestination(
            stringResource(R.string.app_settings),
            Icons.Filled.Settings,
            "tabs.settings"
        )
    )
    val largeText = LocalDensity.current.fontScale > 1.5f
    val dark = colors.surface.luminance() < 0.5f
    BoxWithConstraints(
        modifier = Modifier
            .fillMaxWidth()
            .navigationBarsPadding()
            .padding(horizontal = 16.dp, vertical = 8.dp),
        contentAlignment = Alignment.Center
    ) {
        // Keep real type size. On a wide short window there is room for the
        // full labels alongside icons, so don't spend a second row of height.
        val singleRow = !largeText || (maxWidth >= 720.dp && maxHeight < 480.dp)
        val columns = if (singleRow) 4 else 2
        val iconPosition = if (largeText) {
            NavigationItemIconPosition.Start
        } else {
            NavigationItemIconPosition.Top
        }
        Surface(
            modifier = Modifier.widthIn(max = 840.dp).fillMaxWidth().testTag("tabs.bar"),
            shape = RoundedCornerShape(28.dp),
            color = colors.surface.copy(alpha = if (dark) 0.92f else 0.94f),
            border = BorderStroke(0.5.dp, colors.divider.copy(alpha = 0.55f))
        ) {
            Column {
                destinations.chunked(columns).forEachIndexed { rowIndex, row ->
                    ShortNavigationBar(
                        containerColor = Color.Transparent,
                        contentColor = colors.textPrimary,
                        windowInsets = WindowInsets(0, 0, 0, 0)
                    ) {
                        row.forEachIndexed { column, destination ->
                            val index = rowIndex * columns + column
                            val active = selected == index
                            val labelWeight = if (active) FontWeight.SemiBold else FontWeight.Normal
                            ShortNavigationBarItem(
                                selected = active,
                                onClick = { onSelect(index) },
                                modifier = Modifier.testTag(destination.tag),
                                iconPosition = iconPosition,
                                icon = { Icon(destination.icon, null, Modifier.size(22.dp)) },
                                label = {
                                    Text(
                                        destination.title,
                                        fontSize = 11.sp,
                                        fontWeight = labelWeight,
                                        maxLines = 2
                                    )
                                },
                                colors = ShortNavigationBarItemDefaults.colors(
                                    selectedIconColor = colors.textPrimary,
                                    selectedTextColor = colors.textPrimary,
                                    selectedIndicatorColor = colors.interactiveSoft,
                                    unselectedIconColor = colors.textSecondary,
                                    unselectedTextColor = colors.textSecondary
                                )
                            )
                        }
                    }
                }
            }
        }
    }
}

private data class RootDestination(val title: String, val icon: ImageVector, val tag: String)
