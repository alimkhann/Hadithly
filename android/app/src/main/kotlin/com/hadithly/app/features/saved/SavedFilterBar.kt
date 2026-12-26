package com.hadithly.app.features.saved

import android.view.HapticFeedbackConstants
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Notes
import androidx.compose.material.icons.filled.Bookmark
import androidx.compose.material.icons.filled.BookmarkBorder
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.FavoriteBorder
import androidx.compose.material.icons.filled.Layers
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.ripple
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.res.vectorResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.hadithly.app.R
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.settings.performAppHapticFeedback
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.QuietDestination
import com.hadithly.app.core.theme.QuietNavigationBar
import com.hadithly.app.core.theme.Spacing
import com.hadithly.app.core.theme.quietNavigationUsesTwoColumns
import com.hadithly.app.core.theme.wadiGlass
import com.hadithly.app.features.library.CollectionCover
internal fun savedEmptyMessage(filterIndex: Int): String = listOf(
    "Hold a hadith while reading to bookmark it, favorite it, or add a note.",
    "Hold a hadith and choose Bookmark to keep your place here.",
    "Hold a hadith and choose Favorite to find it here.",
    "Hold a hadith and choose Add note to keep your thoughts here.",
)[filterIndex]

@Composable
internal fun SavedEmptyState(
    filterIndex: Int,
    isFolder: Boolean,
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    modifier: Modifier = Modifier
) {
    val title = if (isFolder) "This folder is empty" else listOf("Nothing saved yet", "No bookmarks yet", "No favorites yet", "No notes yet")[filterIndex]
    val message = if (isFolder) "Move saved hadiths into this folder from their menu." else savedEmptyMessage(filterIndex)
    val large = androidx.compose.ui.platform.LocalDensity.current.fontScale >= 1.3f
    androidx.compose.foundation.layout.BoxWithConstraints(modifier) {
        val content = if (large && constraints.hasBoundedHeight) Modifier.verticalScroll(rememberScrollState()) else Modifier
        com.hadithly.app.core.theme.QuietEmptyState(
            title,
            message,
            icon,
            content,
            artwork = if (filterIndex == 0 && !isFolder) R.drawable.entry_saved else null
        )
    }
}

@Composable
internal fun EmptySavedLibraryCard(
    viewportHeight: Dp,
    hasFolders: Boolean,
    onOpenLibrary: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    val showCovers = LocalDensity.current.fontScale < 1.3f
    val centerHeight = if (hasFolders) viewportHeight * 0.50f else viewportHeight * 0.70f
    Box(
        modifier = Modifier.fillMaxWidth().heightIn(min = centerHeight),
        contentAlignment = Alignment.Center
    ) {
        Column(
            modifier = Modifier.widthIn(max = 360.dp).fillMaxWidth()
                .savedGlass(ChromeShapes.panel, highlight = 0.09f)
                .padding(Spacing.xl),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(Spacing.lg)
        ) {
            if (showCovers) {
                Row(
                    modifier = Modifier.padding(bottom = Spacing.xs),
                    horizontalArrangement = Arrangement.spacedBy(Spacing.xs),
                    verticalAlignment = Alignment.Bottom
                ) {
                    CollectionCover(2, Modifier.height(88.dp).widthIn(max = 64.dp))
                    CollectionCover(1, Modifier.height(112.dp).widthIn(max = 80.dp))
                    CollectionCover(4, Modifier.height(88.dp).widthIn(max = 64.dp))
                }
            } else {
                Icon(
                    Icons.Filled.Bookmark,
                    contentDescription = null,
                    modifier = Modifier.size(30.dp),
                    tint = colors.textPrimary
                )
            }
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(Spacing.sm)
            ) {
                Text(
                    nativeText("Nothing saved yet"),
                    style = MaterialTheme.typography.titleLarge,
                    fontWeight = FontWeight.Bold,
                    textAlign = TextAlign.Center,
                    color = colors.textPrimary
                )
                Text(
                    nativeText(savedEmptyMessage(0)),
                    style = MaterialTheme.typography.bodyMedium,
                    lineHeight = 21.sp,
                    textAlign = TextAlign.Center,
                    color = colors.textPrimary.copy(alpha = 0.84f)
                )
            }
            FilledTonalButton(
                onClick = onOpenLibrary,
                modifier = Modifier.heightIn(min = 48.dp)
                    .savedGlass(CircleShape, highlight = 0.17f)
                    .testTag("saved.openLibrary"),
                colors = ButtonDefaults.filledTonalButtonColors(
                    containerColor = Color.Transparent,
                    contentColor = colors.textPrimary
                )
            ) {
                Icon(
                    ImageVector.vectorResource(R.drawable.ic_tab_library),
                    contentDescription = null,
                    modifier = Modifier.size(20.dp)
                )
                Text(
                    stringResource(R.string.app_library),
                    modifier = Modifier.padding(start = Spacing.sm),
                    style = MaterialTheme.typography.bodyLarge,
                    fontWeight = FontWeight.SemiBold
                )
            }
        }
    }
}

@Composable
private fun Modifier.savedGlass(shape: Shape, highlight: Float): Modifier {
    val colors = LocalHadithlyColors.current
    val sheen = Brush.verticalGradient(
        listOf(
            colors.textPrimary.copy(alpha = highlight),
            colors.textPrimary.copy(alpha = highlight * 0.40f)
        )
    )
    return wadiGlass(shape, translucentFallback = true)
        .background(sheen, shape)
        .border(0.5.dp, colors.textPrimary.copy(alpha = 0.18f), shape)
}

@Composable
internal fun SavedFilterBar(
    selected: Int,
    onSelect: (Int) -> Unit,
    tagPrefix: String,
    modifier: Modifier = Modifier,
    dockAccessory: Boolean = false
) {
    val labels = listOf(
        R.string.saved_all,
        R.string.saved_bookmarks,
        R.string.saved_favorites,
        R.string.saved_notes,
    ).map { stringResource(it) }
    val icons = listOf(
        Icons.Filled.Layers,
        Icons.Filled.BookmarkBorder,
        Icons.Filled.FavoriteBorder,
        Icons.AutoMirrored.Filled.Notes,
    )
    val selectedIcons = listOf(
        Icons.Filled.Layers,
        Icons.Filled.Bookmark,
        Icons.Filled.Favorite,
        Icons.AutoMirrored.Filled.Notes,
    )
    val destinations = remember(labels, tagPrefix) {
        labels.mapIndexed { index, label ->
            QuietDestination(
                label,
                icons[index],
                selectedIcons[index],
                "$tagPrefix.${listOf("all", "bookmarks", "favorites", "notes")[index]}",
            )
        }
    }
    val layoutDirection = LocalLayoutDirection.current
    val largeText = quietNavigationUsesTwoColumns(LocalDensity.current.fontScale)
    val columns = if (!dockAccessory && largeText) 2 else destinations.size
    val hapticView = LocalView.current
    val currentOnSelect = rememberUpdatedState(onSelect)
    val currentSelected = rememberUpdatedState(selected)
    val tapSelect: (Int) -> Unit = { index ->
        if (index !=
            selected
        ) {
            hapticView.performAppHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
        }
        onSelect(index)
    }
    val scrub = Modifier.pointerInput(
        destinations.size,
        columns,
        layoutDirection,
        dockAccessory,
        hapticView
    ) {
        val edge = if (dockAccessory) 4.dp.roundToPx() else 0
        fun indexAt(position: Offset): Int? {
            if (size.width <= edge * 2 || size.height <= 0) return null
            val rowCount = (destinations.size + columns - 1) / columns
            val rowFraction = (position.y / size.height).coerceIn(0f, 0.9999f)
            val first = (rowFraction * rowCount).toInt() * columns
            val rowSize = minOf(columns, destinations.size - first)
            val x = (position.x - edge) / (size.width - edge * 2)
            val column = (x.coerceIn(0f, 0.9999f) * rowSize).toInt()
            val index = first + if (layoutDirection == LayoutDirection.Rtl) {
                rowSize - 1 - column
            } else {
                column
            }
            return index
        }
        awaitEachGesture {
            val down = awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
            val initial = currentSelected.value
            var lastSelection = initial
            var dragged = false
            var singlePointer = true
            while (true) {
                val event = awaitPointerEvent(PointerEventPass.Initial)
                if (event.changes.any { it.id != down.id && it.pressed }) singlePointer = false
                val change = event.changes.firstOrNull { it.id == down.id } ?: break
                if (!change.pressed) {
                    if (dragged && singlePointer && lastSelection != initial) {
                        hapticView.performAppHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
                    }
                    break
                }
                val delta = change.position - down.position
                if (kotlin.math.abs(delta.x) > viewConfiguration.touchSlop &&
                    kotlin.math.abs(delta.x) > kotlin.math.abs(delta.y)
                ) {
                    dragged = true
                    indexAt(change.position)?.let { index ->
                        if (lastSelection != index) {
                            lastSelection = index
                            currentOnSelect.value(index)
                        }
                    }
                    change.consume()
                }
            }
        }
    }
    if (dockAccessory) {
        SavedDockSegments(destinations, selected, tapSelect, modifier.fillMaxWidth().then(scrub))
    } else {
        QuietNavigationBar(
            destinations = destinations,
            selected = selected,
            onSelect = tapSelect,
            modifier = modifier
                .padding(horizontal = Spacing.sm)
                .widthIn(max = 360.dp)
                .fillMaxWidth()
                .then(scrub)
        )
    }
}

@Composable
private fun SavedDockSegments(
    destinations: List<QuietDestination>,
    selected: Int,
    onSelect: (Int) -> Unit,
    modifier: Modifier
) {
    val colors = LocalHadithlyColors.current
    Surface(
        modifier = modifier,
        shape = CircleShape,
        color = colors.surfaceElevated.copy(alpha = 0.86f),
        border = BorderStroke(0.5.dp, colors.divider.copy(alpha = 0.65f))
    ) {
        Row(
            modifier = Modifier.selectableGroup().padding(Spacing.xs),
            horizontalArrangement = Arrangement.spacedBy(2.dp)
        ) {
            destinations.forEachIndexed { index, destination ->
                val isSelected = index == selected
                val tint = if (isSelected) colors.textPrimary else colors.textSecondary
                val cell = Modifier
                    .weight(1f)
                    .heightIn(min = 48.dp)
                    .clip(CircleShape)
                    .selectable(
                        selected = isSelected,
                        interactionSource = null,
                        indication = ripple(),
                        role = Role.Tab,
                        onClick = { onSelect(index) }
                    )
                    .testTag(destination.tag)
                Column(
                    modifier = if (isSelected) cell.background(colors.interactiveSoft) else cell,
                    verticalArrangement = Arrangement.spacedBy(
                        Spacing.xs,
                        Alignment.CenterVertically
                    ),
                    horizontalAlignment = Alignment.CenterHorizontally
                ) {
                    val icon = if (isSelected) destination.selectedIcon else destination.icon
                    Icon(
                        imageVector = icon,
                        contentDescription = null,
                        modifier = Modifier.size(18.dp),
                        tint = tint
                    )
                    Text(
                        destination.title,
                        color = tint,
                        style = ChromeType.caption,
                        fontWeight = if (isSelected) FontWeight.SemiBold else FontWeight.Normal,
                        maxLines = 2,
                        textAlign = TextAlign.Center
                    )
                }
            }
        }
    }
}
