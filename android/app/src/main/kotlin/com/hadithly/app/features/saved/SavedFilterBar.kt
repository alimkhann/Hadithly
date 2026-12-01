package com.hadithly.app.features.saved

import androidx.compose.foundation.verticalScroll
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.Notes
import androidx.compose.material.icons.filled.Bookmark
import androidx.compose.material.icons.filled.BookmarkBorder
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.FavoriteBorder
import androidx.compose.material.icons.filled.Layers
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.hadithly.app.R
import com.hadithly.app.core.theme.QuietDestination
import com.hadithly.app.core.theme.QuietNavigationBar
import com.hadithly.app.core.theme.quietNavigationUsesTwoColumns

internal fun savedEmptyMessage(filterIndex: Int): String = listOf(
    "Hold a hadith while reading to bookmark it, favorite it, or add a note.",
    "Hold a hadith and choose Bookmark to keep your place here.",
    "Hold a hadith and choose Favorite to find it here.",
    "Hold a hadith and choose Add note to keep your thoughts here.",
)[filterIndex]

@Composable
internal fun SavedEmptyState(filterIndex: Int, isFolder: Boolean, icon: androidx.compose.ui.graphics.vector.ImageVector, modifier: Modifier = Modifier) {
    val title = if (isFolder) "This folder is empty" else listOf("Nothing saved yet", "No bookmarks yet", "No favorites yet", "No notes yet")[filterIndex]
    val message = if (isFolder) "Move saved hadiths into this folder from their menu." else savedEmptyMessage(filterIndex)
    val large = androidx.compose.ui.platform.LocalDensity.current.fontScale >= 1.3f
    androidx.compose.foundation.layout.BoxWithConstraints(modifier) {
        val content = if (large && constraints.hasBoundedHeight) Modifier.verticalScroll(rememberScrollState()) else Modifier
        com.hadithly.app.core.theme.QuietEmptyState(title, message, icon, content)
    }
}

@Composable
internal fun SavedFilterBar(
    selected: Int,
    onSelect: (Int) -> Unit,
    tagPrefix: String,
    modifier: Modifier = Modifier,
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
    val destinations = remember(labels) {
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
    val columns = if (quietNavigationUsesTwoColumns(LocalDensity.current.fontScale)) {
        2
    } else {
        destinations.size
    }
    val currentOnSelect = rememberUpdatedState(onSelect)
    val currentSelected = rememberUpdatedState(selected)
    QuietNavigationBar(
        destinations = destinations,
        selected = selected,
        onSelect = onSelect,
        modifier = modifier
            .padding(horizontal = 6.dp)
            .widthIn(max = 360.dp)
            .fillMaxWidth()
            .pointerInput(destinations.size, columns, layoutDirection) {
                fun selectAt(position: Offset) {
                    if (size.width <= 0 || size.height <= 0) return
                    val rowCount = (destinations.size + columns - 1) / columns
                    val rowFraction = (position.y / size.height).coerceIn(0f, 0.9999f)
                    val first = (rowFraction * rowCount).toInt() * columns
                    val rowSize = minOf(columns, destinations.size - first)
                    val xFraction = (position.x / size.width).coerceIn(0f, 0.9999f)
                    val column = (xFraction * rowSize).toInt()
                    val index = first + if (layoutDirection == LayoutDirection.Rtl) {
                        rowSize - 1 - column
                    } else {
                        column
                    }
                    if (index != currentSelected.value) {
                        currentOnSelect.value(index)
                    }
                }
                awaitEachGesture {
                    val down = awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
                    while (true) {
                        val event = awaitPointerEvent(PointerEventPass.Initial)
                        val change = event.changes.firstOrNull { it.id == down.id } ?: break
                        if (!change.pressed) break
                        val delta = change.position - down.position
                        if (kotlin.math.abs(delta.x) > viewConfiguration.touchSlop &&
                            kotlin.math.abs(delta.x) > kotlin.math.abs(delta.y)
                        ) {
                            selectAt(change.position)
                            change.consume()
                        }
                    }
                }
            },
    )
}
