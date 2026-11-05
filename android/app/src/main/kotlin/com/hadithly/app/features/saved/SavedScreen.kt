@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package com.hadithly.app.features.saved

import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.R

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Bookmark
import androidx.compose.material.icons.filled.EditNote
import androidx.compose.material.icons.filled.DeleteOutline
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.Folder
import androidx.compose.material.icons.filled.FolderOff
import androidx.compose.material.icons.filled.Undo
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.hadithly.app.core.data.HadithRef
import com.hadithly.app.core.data.ReaderPrefetch
import com.hadithly.app.core.data.ReaderTargetSource
import com.hadithly.app.core.data.SavedItemEntry
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.features.main.ReaderOpenTarget
import com.hadithly.app.features.reader.rememberReaderCardOrigin
import com.hadithly.app.features.main.rememberApp
import kotlinx.coroutines.launch
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent

private enum class SavedFilter { All, Bookmarks, Favorites, Notes }
private data class RemovalRequest(val facet: SavedFacet, val item: SavedItemEntry, val ref: HadithRef, val scope: String)

@Composable
fun SavedScreen(onOpenTarget: (ReaderOpenTarget) -> Unit) {
    val app = rememberApp()
    val writeScope = rememberCoroutineScope()
    val actionScope = app.library.actionScope
    val context = LocalContext.current
    val colors = LocalHadithlyColors.current
    val preferences by app.preferences.preferences.collectAsStateWithLifecycle()
    val saved by app.library.savedItems.collectAsStateWithLifecycle()
    val loadState by app.library.loadState.collectAsStateWithLifecycle()
    val folders by app.library.folders.collectAsStateWithLifecycle()
    val bookmarkRemoved = stringResource(R.string.saved_bookmark_removed)
    val favoriteRemoved = stringResource(R.string.saved_favorite_removed)
    val noteDeleted = stringResource(R.string.saved_note_deleted)
    var filter by remember { mutableStateOf(SavedFilter.All) }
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
    fun filterTitle(value: SavedFilter) = when (value) { SavedFilter.All -> R.string.saved_all; SavedFilter.Bookmarks -> R.string.saved_bookmarks; SavedFilter.Favorites -> R.string.saved_favorites; SavedFilter.Notes -> R.string.saved_notes }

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
    Column(Modifier.fillMaxSize().background(colors.background).padding(16.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
            Text(stringResource(R.string.saved_title), fontSize = 30.sp, fontWeight = FontWeight.Bold, color = colors.textPrimary, modifier = Modifier.weight(1f))
            IconButton(onClick = { createScope = actionScope; showCreateFolder = true }, modifier = Modifier.testTag("saved.createFolder")) { Icon(Icons.Filled.Folder, stringResource(R.string.saved_create_folder), tint = colors.accent) }
        }
        if (folders.isNotEmpty()) {
        Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            TextButton(onClick = { folderId = null }) { Icon(Icons.Filled.FolderOff, null, tint = if (folderId == null) colors.accent else colors.textSecondary); Spacer(Modifier.width(4.dp)); Text(stringResource(R.string.saved_all_folders), color = if (folderId == null) colors.accent else colors.textSecondary) }
            folders.forEach { folder ->
                val selected = folderId == folder.id
                Row(Modifier.combinedClickable(onClick = { folderId = folder.id }, onLongClick = { folderMenuScope = actionScope; folderMenu = folder }).background(if (selected) colors.accentSoft else colors.surfaceElevated, RoundedCornerShape(50)).padding(horizontal = 12.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) { Icon(Icons.Filled.Folder, null, tint = if (selected) colors.accent else colors.textSecondary); Spacer(Modifier.width(4.dp)); Text(folder.name, color = if (selected) colors.accent else colors.textSecondary) }
                DropdownMenu(expanded = folderMenu?.id == folder.id, onDismissRequest = { folderMenu = null }) {
                    DropdownMenuItem(text = { Text(stringResource(R.string.saved_delete_folder)) }, onClick = { val message = folderDeletedMessage(folder.name); if (folderId == folder.id) folderId = null; folderMenuScope?.let { app.library.deleteFolder(folder, message, it) }; folderMenu = null })
                }
            }
        }
        }
        Box(Modifier.weight(1f).fillMaxWidth()) {
        if (saved.isEmpty() && loadState == com.hadithly.app.core.data.UserLibraryModel.LoadState.Loading) {
            com.hadithly.app.core.theme.ContentSkeleton(com.hadithly.app.core.theme.SkeletonKind.Rows, label = "Loading saved items", modifier = Modifier.padding(top = 20.dp))
        } else if (saved.isEmpty() && loadState == com.hadithly.app.core.data.UserLibraryModel.LoadState.Failed) {
            Column(Modifier.padding(top = 32.dp)) {
                Text(nativeText("Saved items could not load"), color = colors.textPrimary)
                TextButton(onClick = app.library::refresh) { Text(nativeText("Try again"), color = colors.interactive) }
            }
        } else if (visible.isEmpty()) {
            SavedEmptyState(filter.ordinal, folderId != null, Icons.Filled.Bookmark, Modifier.fillMaxSize())
        } else {
            LazyColumn(verticalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxSize().testTag("saved.list")) {
                items(visible, key = { it.hadithId }) { item ->
                    val origin = rememberReaderCardOrigin()
                    Box(Modifier.animateItem().then(origin.modifier)) {
                        val open: (HadithRef) -> Unit = { ref ->
                            onOpenTarget(ReaderOpenTarget(ref.collectionSlug, ref.collectionName, ref.volumeId,
                                ref.hadithNumber, ReaderTargetSource.SAVED, entryOrigin = origin.capture()))
                        }
                        SharedSavedItemRow(
                            item = item,
                            folders = folders,
                            showFolder = folderId == null,
                            onOpen = open,
                            onRemove = ::requestRemoval,
                            onMove = { app.library.assignFolder(item.hadithId, it, actionScope) },
                            onCopy = { ref ->
                                val text = listOfNotNull(ref.arabicText, ref.englishText, ref.referenceDisplay).joinToString("\n\n")
                                (context.getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager)
                                    .setPrimaryClip(ClipData.newPlainText(ref.referenceDisplay, text))
                            },
                            onShare = { ref ->
                                val intent = Intent(Intent.ACTION_SEND).setType("text/plain")
                                    .putExtra(Intent.EXTRA_TEXT, "https://hadithly.app/hadith/${ref.collectionSlug}/${ref.hadithNumber}")
                                context.startActivity(Intent.createChooser(intent, null))
                            },
                            onSuggestTranslation = open,
                            loadPreview = app.repository::loadSavedPreview,
                            preferences = preferences,
                            loadTranslation = app.repository::savedPreviewTranslation,
                        )
                    }
                }
            }
        }
        }
        SavedFilterBar(filter.ordinal, { filter = SavedFilter.entries[it] }, "saved.filter", Modifier.padding(top = 8.dp))
    }

    if (showCreateFolder) AlertDialog(
        onDismissRequest = { showCreateFolder = false },
        title = { Text(stringResource(R.string.saved_new_folder)) },
        text = { OutlinedTextField(folderName, { folderName = it }, label = { Text(stringResource(R.string.saved_folder_name)) }, singleLine = true) },
        confirmButton = { Button(onClick = { createScope?.let { app.library.createFolder(folderName, it) }; folderName = ""; showCreateFolder = false }) { Text(stringResource(R.string.saved_create)) } },
        dismissButton = { TextButton(onClick = { showCreateFolder = false }) { Text(stringResource(R.string.saved_cancel)) } },
    )
    removal?.let { request -> AlertDialog(onDismissRequest = { removal = null }, title = { Text(stringResource(R.string.saved_remove_title)) }, text = { Text(stringResource(R.string.saved_removal_undo_message)) }, confirmButton = { TextButton(onClick = { performRemoval(request); removal = null }) { Text(stringResource(R.string.saved_remove)) } }, dismissButton = { Column { TextButton(onClick = { app.savedSafety.confirmsRemoval = false; performRemoval(request); removal = null }) { Text(stringResource(R.string.saved_remove_dont_ask)) }; TextButton(onClick = { removal = null }) { Text(stringResource(R.string.saved_cancel)) } } }) }
}
