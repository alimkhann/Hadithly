@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package com.hadithly.app.features.saved

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Bookmark
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.FilterList
import androidx.compose.material.icons.filled.Folder
import androidx.compose.material.icons.filled.FolderOff
import androidx.compose.material.icons.filled.KeyboardArrowDown
import androidx.compose.material.icons.filled.KeyboardArrowUp
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.clerk.api.Clerk
import com.hadithly.app.R
import com.hadithly.app.core.data.HadithRef
import com.hadithly.app.core.data.ReaderPrefetch
import com.hadithly.app.core.data.SavedItemEntry
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.session.currentLibrarySession
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.SkeletonBlock
import com.hadithly.app.core.theme.SkeletonLines
import com.hadithly.app.core.theme.Spacing
import com.hadithly.app.core.theme.rememberSkeletonShimmer
import com.hadithly.app.core.theme.wadiGlass
import com.hadithly.app.features.main.RootTabHeading
import com.hadithly.app.features.main.mainTabContentPadding
import com.hadithly.app.features.main.rememberApp
import com.hadithly.app.features.reader.ReaderOpenTarget
import com.hadithly.app.features.reader.rememberReaderCardOrigin
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
internal enum class SavedFilter(val titleRes: Int, val key: String) {
    All(R.string.saved_all, "all"),
    Bookmarks(R.string.saved_bookmarks, "bookmarks"),
    Favorites(R.string.saved_favorites, "favorites"),
    Notes(R.string.saved_notes, "notes")
}

private data class RemovalRequest(val facet: SavedFacet, val item: SavedItemEntry, val ref: HadithRef, val scope: String)

internal fun useSavedFilterAccessory(width: Dp, height: Dp, fontScale: Float): Boolean =
    width >= 360.dp && width < 600.dp && height >= 600.dp && height > width && fontScale < 1.3f

@Composable
internal fun SavedFilterAccessory(selected: SavedFilter, onSelect: (SavedFilter) -> Unit) {
    Box(
        modifier = Modifier.fillMaxWidth().padding(horizontal = Spacing.lg),
        contentAlignment = Alignment.Center
    ) {
        SavedFilterBar(
            selected = selected.ordinal,
            onSelect = { onSelect(SavedFilter.entries[it]) },
            tagPrefix = "saved.filter",
            modifier = Modifier.testTag("saved.filter.accessory"),
            dockAccessory = true
        )
    }
}

@Composable
fun SavedScreen(onOpenTarget: (ReaderOpenTarget) -> Unit) {
    var filter by rememberSaveable { mutableStateOf(SavedFilter.All) }
    SavedScreen(filter, { filter = it }, filterBelowHeading = false, onOpenTarget = onOpenTarget)
}

@Composable
internal fun SavedScreen(
    filter: SavedFilter,
    onFilterSelect: (SavedFilter) -> Unit,
    filterBelowHeading: Boolean,
    onOpenTarget: (ReaderOpenTarget) -> Unit,
    onOpenLibrary: (() -> Unit)? = null
) {
    val app = rememberApp()
    val writeScope = rememberCoroutineScope()
    val actionScope = app.library.actionScope
    val context = LocalContext.current
    val colors = LocalHadithlyColors.current
    val preferences by app.preferences.preferences.collectAsStateWithLifecycle()
    val savedSnapshot by app.library.savedItems.collectAsStateWithLifecycle()
    val modelLoadState by app.library.loadState.collectAsStateWithLifecycle()
    val folderSnapshot by app.library.folders.collectAsStateWithLifecycle()
    val authReady by Clerk.isInitialized.collectAsStateWithLifecycle()
    val session by Clerk.sessionFlow.collectAsStateWithLifecycle()
    val authKnown =
        (authReady && session == null && Clerk.user == null) || currentLibrarySession() != null
    val current = authKnown && app.library.isActionCurrent(actionScope)
    var authTimedOut by remember(current) { mutableStateOf(false) }
    androidx.compose.runtime.LaunchedEffect(current) {
        if (!current) {
            delay(18_000)
            authTimedOut = true
        }
    }
    val saved = if (current) savedSnapshot else emptyList()
    val folders = if (current) folderSnapshot else emptyList()
    val loadState = if (current) {
        modelLoadState
    } else if (authTimedOut) {
        com.hadithly.app.core.data.UserLibraryModel.LoadState.Failed
    } else {
        com.hadithly.app.core.data.UserLibraryModel.LoadState.Loading
    }
    val bookmarkRemoved = stringResource(R.string.saved_bookmark_removed)
    val favoriteRemoved = stringResource(R.string.saved_favorite_removed)
    val noteDeleted = stringResource(R.string.saved_note_deleted)
    var folderId by remember { mutableStateOf<String?>(null) }
    var showCreateFolder by remember { mutableStateOf(false) }
    var createScope by remember { mutableStateOf<String?>(null) }
    var folderName by remember { mutableStateOf("") }
    var folderMenu by remember { mutableStateOf<com.hadithly.app.core.data.SavedFolder?>(null) }
    var folderMenuScope by remember { mutableStateOf<String?>(null) }
    var removal by remember { mutableStateOf<RemovalRequest?>(null) }
    val folderDeletedTemplate = stringResource(R.string.saved_folder_deleted, "%1\$s")
    androidx.compose.runtime.LaunchedEffect(actionScope) {
        removal = null; folderMenu = null; folderMenuScope = null; folderId = null
        showCreateFolder = false; folderName = ""; createScope = null
    }
    val visible = saved.filter { item ->
        val matches = when (filter) { SavedFilter.All -> true; SavedFilter.Bookmarks -> item.bookmarkCreatedAt != null; SavedFilter.Favorites -> item.favoriteCreatedAt != null; SavedFilter.Notes -> item.noteContent != null }
        matches && (folderId == null || item.folderId == folderId)
    }.sortedByDescending { it.sortDate }

    fun performRemoval(request: RemovalRequest) {
        if (!app.library.isActionCurrent(request.scope)) return
        writeScope.launch {
        when (request.facet) {
            SavedFacet.BOOKMARK -> request.item.bookmarkCreatedAt?.let { at -> if (app.library.removeBookmark(request.ref, request.scope).await()) app.library.undo.show(bookmarkRemoved) { app.library.restoreBookmark(request.ref, at) } }
            SavedFacet.FAVORITE -> request.item.favoriteCreatedAt?.let { at -> if (app.library.removeFavorite(request.ref, request.scope).await()) app.library.undo.show(favoriteRemoved) { app.library.restoreFavorite(request.ref, at) } }
            SavedFacet.NOTE -> request.item.noteContent?.let { content -> if (app.library.deleteNote(request.ref, request.scope).await()) app.library.undo.show(noteDeleted) { app.library.restoreNote(request.ref, content, request.item.createdAt, request.item.updatedAt) } }
        }
        }
    }
    fun folderDeletedMessage(name: String): String =
        folderDeletedTemplate.replace("%1\$s", name).ifBlank { "Folder $name deleted" }

    fun requestRemoval(facet: SavedFacet, item: SavedItemEntry, ref: HadithRef) {
        val request = RemovalRequest(facet, item, ref, actionScope)
        if (app.savedSafety.confirmsRemoval) removal = request else performRemoval(request)
    }

    androidx.compose.runtime.LaunchedEffect(Unit) {
        withContext(Dispatchers.IO) { ReaderPrefetch.warmEntryCache(app.repository, app.library.progress.value, app.readerPages) }
    }
    SavedScrollableContent(
        filter = filter,
        onFilterSelect = onFilterSelect,
        filterBelowHeading = filterBelowHeading,
        onCreateFolder = {
            createScope = actionScope
            showCreateFolder = true
        }
    ) { viewportHeight ->
        if (folders.isNotEmpty()) {
            item(key = "saved-folders", contentType = "folders") {
                val folderCounts = remember(saved) { saved.groupingBy { it.folderId }.eachCount() }
                Row(
                    Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
                    horizontalArrangement = Arrangement.spacedBy(Spacing.sm),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Column(
                        Modifier.width(144.dp).wadiGlass()
                            .border(
                                1.dp,
                                if (folderId == null) {
                                    colors.textPrimary
                                } else {
                                    androidx.compose.ui.graphics.Color.Transparent
                                },
                                ChromeShapes.panel
                            )
                            .combinedClickable(onClick = { folderId = null })
                            .semantics { selected = folderId == null }
                            .padding(Spacing.md),
                        verticalArrangement = Arrangement.spacedBy(Spacing.sm)
                    ) {
                        Row(
                            Modifier.fillMaxWidth(),
                            horizontalArrangement = Arrangement.SpaceBetween
                        ) {
                            Icon(Icons.Filled.FolderOff, null, tint = colors.textPrimary)
                            Text(saved.size.toString(), color = colors.textPrimary)
                        }
                        Text(stringResource(R.string.saved_all_folders), color = colors.textPrimary)
                    }
                    folders.forEach { folder ->
                        val isSelected = folderId == folder.id
                        Box {
                            Column(
                                Modifier.width(144.dp).wadiGlass()
                                    .border(
                                        1.dp,
                                        if (isSelected) {
                                            colors.textPrimary
                                        } else {
                                            androidx.compose.ui.graphics.Color.Transparent
                                        },
                                        ChromeShapes.panel
                                    )
                                    .combinedClickable(
                                        onClick = { folderId = folder.id },
                                        onLongClick = {
                                            folderMenuScope = actionScope
                                            folderMenu = folder
                                        }
                                    )
                                    .semantics { selected = isSelected }
                                    .padding(Spacing.md),
                                verticalArrangement = Arrangement.spacedBy(Spacing.sm)
                            ) {
                                Row(
                                    Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.SpaceBetween
                                ) {
                                    Icon(Icons.Filled.Folder, null, tint = colors.textPrimary)
                                    Text(
                                        (folderCounts[folder.id] ?: 0).toString(),
                                        color = colors.textPrimary
                                    )
                                }
                                Text(
                                    folder.name,
                                    color = colors.textPrimary,
                                    maxLines = 1,
                                    overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis
                                )
                            }
                            DropdownMenu(
                                expanded = folderMenu?.id == folder.id,
                                onDismissRequest = { folderMenu = null }
                            ) {
                                DropdownMenuItem(
                                    text = { Text(stringResource(R.string.saved_delete_folder)) },
                                    onClick = {
                                        val message = folderDeletedMessage(folder.name)
                                        if (folderId == folder.id) folderId = null
                                        folderMenuScope?.let {
                                            app.library.deleteFolder(folder, message, it)
                                        }
                                        folderMenu = null
                                    }
                                )
                            }
                        }
                    }
                }
            }
        }
        when {
            saved.isEmpty() &&
                loadState == com.hadithly.app.core.data.UserLibraryModel.LoadState.Loading -> {
                item(key = "saved-loading") {
                    SavedRowsSkeleton()
                }
            }
            saved.isEmpty() &&
                loadState == com.hadithly.app.core.data.UserLibraryModel.LoadState.Failed -> {
                item(key = "saved-load-error") {
                    Column(Modifier.padding(top = Spacing.xxl)) {
                        Text(nativeText("Saved items could not load"), color = colors.textPrimary)
                        TextButton(onClick = {
                            app.library.retryLoading()
                            writeScope.launch { app.session.completeSignIn() }
                        }) {
                            Text(nativeText("Try again"), color = colors.interactive)
                        }
                    }
                }
            }
            visible.isEmpty() -> {
                item(key = "saved-empty") {
                    if (filter == SavedFilter.All && folderId == null && onOpenLibrary != null) {
                        EmptySavedLibraryCard(viewportHeight, folders.isNotEmpty(), onOpenLibrary)
                    } else {
                        SavedEmptyState(
                            filter.ordinal,
                            folderId != null,
                            Icons.Filled.Bookmark,
                            Modifier.padding(top = Spacing.lg).wadiGlass()
                        )
                    }
                }
            }
            else -> items(visible, key = {
                "saved-hadith-${it.hadithId}"
            }, contentType = { "saved-hadith" }) { item ->
                val origin = rememberReaderCardOrigin()
                Box(Modifier.animateItem().then(origin.modifier)) {
                    val open: (HadithRef) -> Unit = { ref ->
                        onOpenTarget(ReaderOpenTarget.saved(ref, origin.capture()))
                    }
                    SharedSavedItemRow(
                        item = item,
                        folders = folders,
                        showFolder = folderId == null,
                        onOpen = open,
                        onRemove = ::requestRemoval,
                        onMove = { app.library.assignFolder(item.hadithId, it, actionScope) },
                        onCopy = { text ->
                            if (app.library.isActionCurrent(actionScope)) {
                                val clipboard = context.getSystemService(
                                    Context.CLIPBOARD_SERVICE
                                ) as ClipboardManager
                                clipboard.setPrimaryClip(
                                    ClipData.newPlainText(item.hadith?.referenceDisplay, text)
                                )
                            }
                        },
                        onShare = { url ->
                            val intent = Intent(Intent.ACTION_SEND).setType("text/plain")
                                .putExtra(
                                    Intent.EXTRA_TEXT,
                                    url
                                )
                            context.startActivity(Intent.createChooser(intent, null))
                        },
                        onOpenReader = open,
                        loadPreview = app.repository::loadSavedPreview,
                        preferences = preferences,
                        loadTranslation = app.repository::savedPreviewTranslation,
                        actionScope = actionScope,
                        isActionCurrent = { captured ->
                            app.library.isActionCurrent(captured) &&
                                app.library.savedItems.value.any {
                                    it.hadithId == item.hadithId &&
                                        it.hadith == item.hadith
                                }
                        },
                        onAddBookmark = { ref ->
                            if (app.library.isActionCurrent(actionScope) &&
                                !app.library.isBookmarked(ref.hadithId)
                            ) {
                                app.library.toggleBookmark(ref)
                            }
                        },
                        onAddFavorite = { ref ->
                            if (app.library.isActionCurrent(actionScope) &&
                                !app.library.isFavorite(ref.hadithId)
                            ) {
                                app.library.toggleFavorite(ref)
                            }
                        },
                        onSaveNote = { ref, content ->
                            app.library.isActionCurrent(actionScope) &&
                                app.library.saveNote(ref, content).await()
                        },
                        loadSource = app.repository::loadSavedSource
                    )
                }
            }
        }
    }

    if (showCreateFolder) {
        SavedFolderDialog(
            draft = folderName,
            onDraftChange = { folderName = it },
            onDismiss = { showCreateFolder = false },
            onCreate = {
                createScope?.let { app.library.createFolder(folderName, it) }
                folderName = ""
                showCreateFolder = false
            }
        )
    }
    removal?.let { request ->
        AlertDialog(onDismissRequest = {
            removal = null
        }, title = {
            Text(stringResource(R.string.saved_remove_title))
        }, text = { Text(stringResource(R.string.saved_removal_undo_message)) }, confirmButton = {
            TextButton(onClick = {
                performRemoval(request)
                removal =
                    null
            }) { Text(stringResource(R.string.saved_remove)) }
        }, dismissButton = {
            Column {
                TextButton(onClick = {
                    app.savedSafety.confirmsRemoval =
                        false
                    performRemoval(request)
                    removal = null
                }) { Text(stringResource(R.string.saved_remove_dont_ask)) }
                TextButton(onClick = {
                    removal =
                        null
                }) { Text(stringResource(R.string.saved_cancel)) }
            }
        })
    }
}

@Composable
internal fun SavedRowsSkeleton(modifier: Modifier = Modifier) {
    val shimmer = rememberSkeletonShimmer()
    val label = nativeText("Loading saved items")
    Column(
        modifier.fillMaxWidth().testTag("saved.rowsLoading")
            .clearAndSetSemantics { contentDescription = label },
        verticalArrangement = Arrangement.spacedBy(Spacing.sm)
    ) {
        repeat(3) {
            Row(
                Modifier.fillMaxWidth().wadiGlass().padding(Spacing.md),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Column(
                    Modifier.weight(1f).heightIn(min = 48.dp),
                    verticalArrangement = Arrangement.Center
                ) {
                    SkeletonLines(listOf(.78f, .39f), 10.dp, Spacing.sm, shimmer)
                }
                repeat(2) {
                    Box(Modifier.size(48.dp), contentAlignment = Alignment.Center) {
                        SkeletonBlock(Modifier.size(18.dp, 7.dp), shimmer)
                    }
                }
            }
        }
    }
}

@Composable
internal fun SavedScrollableContent(
    filter: SavedFilter,
    onFilterSelect: (SavedFilter) -> Unit,
    onCreateFolder: () -> Unit,
    state: LazyListState = rememberLazyListState(),
    filterBelowHeading: Boolean = false,
    content: LazyListScope.(Dp) -> Unit
) {
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val padding = mainTabContentPadding(PaddingValues(Spacing.lg))
        val safeTop = (padding.calculateTopPadding() - Spacing.lg).coerceAtLeast(0.dp)
        val viewportHeight = (maxHeight - safeTop).coerceAtLeast(0.dp)
        LazyColumn(
            state = state,
            modifier = Modifier.fillMaxSize().testTag("saved.list"),
            contentPadding = padding,
            verticalArrangement = Arrangement.spacedBy(Spacing.sm)
        ) {
            item(key = "saved-toolbar", contentType = "heading") {
                if (filterBelowHeading) {
                    Box(
                        modifier = Modifier.fillMaxWidth()
                            .padding(end = 48.dp, bottom = Spacing.sm)
                            .heightIn(min = 48.dp),
                        contentAlignment = Alignment.CenterStart
                    ) {
                        SavedHeading()
                    }
                } else {
                    SavedToolbar(filter, onFilterSelect, onCreateFolder)
                }
            }
            if (filterBelowHeading) {
                item(key = "saved-filter", contentType = "filter") {
                    SavedFilterAccessory(filter, onFilterSelect)
                }
            }
            content(viewportHeight)
        }
        if (filterBelowHeading) {
            SavedFolderAction(
                onCreateFolder,
                Modifier.align(
                    Alignment.TopEnd
                ).padding(top = padding.calculateTopPadding(), end = Spacing.lg)
            )
        }
    }
}

@Composable
private fun SavedToolbar(
    filter: SavedFilter,
    onFilterSelect: (SavedFilter) -> Unit,
    onCreateFolder: () -> Unit
) {
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        if (maxWidth >= 600.dp) {
            val actionWidth = maxWidth * 0.65f
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(Spacing.md)
            ) {
                SavedHeading(Modifier.weight(1f))
                SavedToolbarActions(
                    filter,
                    onFilterSelect,
                    onCreateFolder,
                    Modifier.widthIn(max = actionWidth)
                )
            }
        } else {
            val showHeaderAction = maxWidth >= 280.dp && LocalDensity.current.fontScale < 1.3f
            Column(verticalArrangement = Arrangement.spacedBy(Spacing.sm)) {
                if (showHeaderAction) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        SavedHeading(Modifier.weight(1f))
                        SavedFilterDropdown(filter, onFilterSelect)
                        Spacer(Modifier.width(Spacing.xs))
                        SavedFolderAction(onCreateFolder)
                    }
                } else {
                    SavedHeading()
                    SavedToolbarActions(filter, onFilterSelect, onCreateFolder)
                }
            }
        }
    }
}

@Composable
private fun SavedHeading(modifier: Modifier = Modifier) =
    RootTabHeading(stringResource(R.string.saved_title), modifier)

@Composable
private fun SavedFolderAction(onCreateFolder: () -> Unit, modifier: Modifier = Modifier) {
    val colors = LocalHadithlyColors.current
    IconButton(
        onClick = onCreateFolder,
        modifier = modifier.size(48.dp).testTag("saved.createFolder")
    ) {
        Box(
            modifier = Modifier.size(44.dp)
                .wadiGlass(CircleShape)
                .border(0.5.dp, colors.divider.copy(alpha = 0.7f), CircleShape),
            contentAlignment = Alignment.Center
        ) {
            Icon(
                Icons.Filled.Folder,
                contentDescription = stringResource(R.string.saved_new_folder),
                modifier = Modifier.size(18.dp),
                tint = colors.textPrimary
            )
        }
    }
}

@Composable
private fun SavedToolbarActions(
    filter: SavedFilter,
    onFilterSelect: (SavedFilter) -> Unit,
    onCreateFolder: () -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = LocalHadithlyColors.current
    FlowRow(modifier, horizontalArrangement = Arrangement.spacedBy(Spacing.sm)) {
        SavedFilterDropdown(filter, onFilterSelect)
        TextButton(
            onClick = onCreateFolder,
            colors = ButtonDefaults.textButtonColors(contentColor = colors.interactive),
            modifier = Modifier.heightIn(min = 48.dp).testTag("saved.createFolder")
        ) {
            Icon(Icons.Filled.Folder, contentDescription = null, modifier = Modifier.size(18.dp))
            Spacer(Modifier.width(8.dp))
            Text(stringResource(R.string.saved_new_folder))
        }
    }
}

@Composable
private fun SavedFilterDropdown(filter: SavedFilter, onSelect: (SavedFilter) -> Unit) {
    val colors = LocalHadithlyColors.current
    var expanded by remember { mutableStateOf(false) }
    val description = nativeText("Saved filter")
    val expansion = nativeText(if (expanded) "Expanded" else "Collapsed")
    Box {
        val selectedFilter = stringResource(filter.titleRes)
        IconButton(
            onClick = { expanded = !expanded },
            modifier = Modifier.size(48.dp).testTag("saved.filter.trigger").semantics {
                contentDescription = description
                stateDescription = "$selectedFilter, $expansion"
            }
        ) {
            Box(Modifier.size(44.dp).wadiGlass(CircleShape), contentAlignment = Alignment.Center) {
                Icon(
                    Icons.Filled.FilterList,
                    null,
                    tint = colors.textPrimary,
                    modifier = Modifier.size(19.dp)
                )
            }
        }
        DropdownMenu(expanded = expanded, onDismissRequest = { expanded = false }) {
            SavedFilter.entries.forEach { option ->
                val isSelected = option == filter
                DropdownMenuItem(
                    text = { Text(stringResource(option.titleRes)) },
                    leadingIcon = {
                        if (isSelected) {
                            Icon(
                                Icons.Filled.Check,
                                contentDescription = null,
                                modifier = Modifier.size(24.dp)
                            )
                        } else {
                            Spacer(Modifier.size(24.dp))
                        }
                    },
                    modifier = Modifier.testTag("saved.filter.${option.key}").semantics {
                        selected =
                            isSelected
                    },
                    onClick = {
                        expanded = false
                        onSelect(option)
                    }
                )
            }
        }
    }
}
