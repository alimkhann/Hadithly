package com.hadithly.app.core.theme

import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp

internal fun quietNavigationUsesTwoColumns(fontScale: Float): Boolean = fontScale > 1.5f

data class QuietDestination(
    val title: String,
    val icon: ImageVector,
    val selectedIcon: ImageVector = icon,
    val tag: String
)

@Composable
fun QuietNavigationBar(
    destinations: List<QuietDestination>,
    selected: Int,
    onSelect: (Int) -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = LocalHadithlyColors.current
    val largeText = quietNavigationUsesTwoColumns(LocalDensity.current.fontScale)
    Surface(
        modifier,
        shape = ChromeShapes.panel,
        color = colors.surface.copy(alpha = ChromeOpacity.GLASS),
        border = BorderStroke(.5.dp, colors.divider.copy(alpha = .55f))
    ) {
        val columns = if (largeText) 2 else destinations.size.coerceAtLeast(1)
        Column(Modifier.selectableGroup()) {
            destinations.withIndex().toList().chunked(columns).forEach { row ->
                Row(Modifier.fillMaxWidth().height(IntrinsicSize.Max)) {
                    row.forEach { (index, destination) ->
                        val active = index == selected
                        val ink = if (active) colors.textPrimary else colors.textSecondary
                        val background = if (active) colors.interactiveSoft else Color.Transparent
                        Column(
                            modifier = Modifier.weight(1f).fillMaxHeight()
                                .heightIn(min = 48.dp)
                                .clip(ChromeShapes.control)
                                .background(background)
                                .selectable(
                                    selected = active,
                                    role = Role.Tab,
                                    onClick = { onSelect(index) }
                                )
                                .testTag(destination.tag)
                                .padding(horizontal = Spacing.xs, vertical = Spacing.sm),
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.Center
                        ) {
                            Icon(
                                if (active) destination.selectedIcon else destination.icon,
                                contentDescription = null,
                                tint = ink,
                                modifier = Modifier.size(22.dp)
                            )
                            Text(
                                destination.title,
                                style = ChromeType.caption,
                                color = ink,
                                textAlign = TextAlign.Center
                            )
                        }
                    }
                }
            }
        }
    }
}
