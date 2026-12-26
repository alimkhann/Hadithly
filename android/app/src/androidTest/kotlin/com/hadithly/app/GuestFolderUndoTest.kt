package com.hadithly.app

import android.content.ContextWrapper
import androidx.test.platform.app.InstrumentationRegistry
import com.hadithly.app.core.data.GuestBookmarkDraft
import com.hadithly.app.core.data.GuestDataStore
import com.hadithly.app.core.data.GuestFavoriteDraft
import com.hadithly.app.core.data.GuestFolderDeletion
import com.hadithly.app.core.data.GuestNoteDraft
import com.hadithly.app.core.data.UserLibraryModel
import java.io.File
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import org.junit.Assert.assertEquals
import org.junit.Test

class GuestFolderUndoTest {
    @Test
    fun undoRestoresUnfiledFacetsAndPreservesNewerMovesAcrossReopen() = runBlocking {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val directory = File(context.cacheDir, "guest-folder-undo-${System.nanoTime()}").apply {
            mkdirs()
        }
        val localContext = object : ContextWrapper(context) {
            override fun getFilesDir(): File = directory
            override fun getCacheDir(): File = File(directory, "cache").apply { mkdirs() }
        }
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
        val store = GuestDataStore(localContext)
        val model = UserLibraryModel(store, scope)
        try {
            val original = store.createSavedFolder("Original")
            val other = store.createSavedFolder("Other")
            val targets = listOf("العربية", "moved", "removed", "🌙", "note-only")
            for (id in listOf("العربية", "moved", "removed", "unrelated")) {
                store.addBookmark(GuestBookmarkDraft(id, 1_000.0))
            }
            store.addFavorite(GuestFavoriteDraft("🌙", 1_000.0))
            store.restoreNote(GuestNoteDraft("note-only", "Local note", 1_000.0, 1_000.0))
            for (id in targets) store.assignSavedFolder(id, original.localId)

            withContext(Dispatchers.Main) { model.refresh() }
            val folder = withTimeout(3_000) { model.folders.first { it.size == 2 } }
                .single { it.id == original.localId }
            withContext(Dispatchers.Main) {
                model.deleteFolder(folder, "Folder deleted", model.actionScope)
            }
            withTimeout(3_000) { model.undo.notice.first { it != null } }
            store.assignSavedFolder("moved", other.localId)
            store.removeBookmark("removed")
            withContext(Dispatchers.Main) { model.undo.undo() }
            withTimeout(3_000) {
                model.folders.first { it.any { row -> row.id == original.localId } }
            }

            val reopened = GuestDataStore(localContext)
            val restored = reopened.snapshots()
            assertEquals(listOf(other, original), restored.savedFolders)
            assertEquals(
                listOf(
                    "moved" to other.localId,
                    "العربية" to original.localId,
                    "🌙" to original.localId,
                    "note-only" to original.localId
                ),
                restored.savedMemberships.map { it.hadithId to it.folderLocalId }
            )
            reopened.restoreSavedFolder(GuestFolderDeletion(original, targets))
            assertEquals(restored, reopened.snapshots())
        } finally {
            scope.cancel()
            directory.deleteRecursively()
        }
    }
}
