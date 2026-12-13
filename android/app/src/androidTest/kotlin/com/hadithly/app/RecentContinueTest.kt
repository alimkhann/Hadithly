package com.hadithly.app

import android.content.ContextWrapper
import android.os.Process
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onAllNodesWithTag
import androidx.compose.ui.test.onFirst
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.lifecycle.ViewModelStore
import androidx.lifecycle.ViewModelStoreOwner
import androidx.lifecycle.viewmodel.compose.LocalViewModelStoreOwner
import androidx.test.platform.app.InstrumentationRegistry
import com.hadithly.app.core.data.GuestDataStore
import com.hadithly.app.core.data.ReaderTargetSource
import com.hadithly.app.core.data.ReadingPosition
import com.hadithly.app.core.data.UserLibraryModel
import com.hadithly.app.core.offline.OfflineStore
import com.hadithly.app.core.offline.PublishedContentCatalog
import com.hadithly.app.core.offline.PublishedContentProvider
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.theme.LocalizedPreview
import com.hadithly.app.features.library.ContinueReadingRail
import com.hadithly.app.features.reader.ReaderOpenTarget
import com.hadithly.app.features.reader.ReaderScreen
import com.hadithly.app.features.reader.ReaderViewModel
import java.io.File
import java.io.IOException
import java.util.UUID
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class RecentContinueTest {
    @get:Rule val compose = createComposeRule()
    private val app = InstrumentationRegistry.getInstrumentation().targetContext
        .applicationContext as HadithlyApplication
    private lateinit var corpus: RecentContinueCorpus
    private lateinit var root: File
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val owner = object : ViewModelStoreOwner {
        override val viewModelStore = ViewModelStore()
    }

    private fun library() = UserLibraryModel(
        GuestDataStore(
            object : ContextWrapper(app) {
                override fun getFilesDir() = root
            }
        ),
        scope
    )

    private val revoked = MutableStateFlow(false)
    private var revision = "a"

    private fun store() = OfflineStore(
        File(root, "offline"),
        publishedContentProvider = PublishedContentProvider(
            catalog = { PublishedContentCatalog(emptyList(), null) },
            manifest = {
                if (!corpus.online) throw IOException("Disconnected")
                corpus.manifest.copy(contentVersion = "od2:" + revision.repeat(64))
            },
            installedAccess = { _, _ ->
                flow {
                    revoked.first { it }
                    emit(null)
                }
            }
        )
    )

    private fun reader(target: ReaderOpenTarget, library: UserLibraryModel, store: OfflineStore) =
        ReaderViewModel(
            app,
            target.slug,
            target.volumeId,
            target.hadithNumber,
            target.position,
            target.source,
            library = library,
            offlineStore = store,
            hasDefaultNetwork = { corpus.online }
        ).also { owner.viewModelStore.put("reader-${target.instanceKey}", it) }

    private fun warmWindow(): ReaderViewModel {
        val store = store()
        assertTrue(runBlocking { store.refreshPublishedManifest(corpus.slug) })
        val library = library()
        val position = ReadingPosition.legacy(corpus.slug, "2", "1", 1.0, "local_dump")
        val target = ReaderOpenTarget(
            corpus.slug,
            "Synthetic",
            "1",
            "2",
            ReaderTargetSource.CONTINUE_READING,
            position
        )
        val model = compose.runOnIdle { reader(target, library, store) }
        compose.waitUntil(10_000) {
            model.state.value.pageIndex == 1 && !model.state.value.isLoadingPage
        }
        compose.runOnIdle { model.saveCurrentProgress() }
        compose.waitUntil(5000) { library.continueReading?.hadith?.hadithNumber == "2" }
        assertNull(store.recordFor(corpus.slug).activeBase)
        val expected = corpus.chunks.subList(1, 4).map { it.sha256 }.toSet()
        val cache = File(root, "offline/reading-cache")
        assertEquals(expected, cache.list().orEmpty().toSet())
        val index = checkNotNull(corpus.manifest.index)
        assertEquals(
            listOf("/index-${index.sha256}.json") + expected.map { "/chunk-$it.json" },
            corpus.requests
        )
        val bytes = cache.listFiles().orEmpty().sumOf { it.length() }
        println("Continue pid=${Process.myPid()} index=1 chunks=2,3,4 bytes=$bytes")
        return model
    }

    private fun seed() {
        warmWindow()
        compose.runOnIdle { owner.viewModelStore.clear() }
        File(root, "pid").writeText(Process.myPid().toString())
    }

    private fun resume() {
        corpus.online = false
        corpus.requests.clear()
        val library = library()
        val store = store()
        compose.runOnIdle { library.refresh() }
        compose.waitUntil(5000) { library.continueReading != null }
        val target = mutableStateOf<ReaderOpenTarget?>(null)
        lateinit var model: ReaderViewModel
        compose.setContent {
            CompositionLocalProvider(LocalViewModelStoreOwner provides owner) {
                LocalizedPreview(ReaderTheme.DARK, "en") {
                    val active = target.value
                    if (active == null) {
                        ContinueReadingRail(library.progress.collectAsState().value) {
                            model = reader(it, library, store)
                            target.value = it
                        }
                    } else {
                        ReaderScreen(
                            active.slug,
                            active.name,
                            active.volumeId,
                            active.hadithNumber,
                            active.position,
                            active.source,
                            active.instanceKey,
                            {}
                        )
                    }
                }
            }
        }
        compose.onNodeWithTag("continue.card.${corpus.slug}").performClick()
        fun landed(number: Int) {
            compose.waitUntil(10_000) {
                val state = model.state.value
                state.pageIndex == number - 1 && state.pendingTurn == null &&
                    state.verticalLanding == null && !state.isLoadingPage
            }
            val page = model.state.value.pages[number - 1]
            assertEquals(corpus.chunks[number - 1].canonicalId, page.items.single().canonicalId)
            compose.onNodeWithText("Synthetic passage $number", substring = true)
                .assertIsDisplayed()
        }
        fun next() {
            compose.onAllNodesWithTag("reader.nextPage").onFirst().performClick()
        }
        landed(2)
        next()
        landed(3)
        next()
        landed(4)
        next()
        compose.onNodeWithText("Retry").assertIsDisplayed()
        assertEquals(3, model.state.value.pageIndex)
        assertTrue(corpus.requests.isEmpty())
        println("Continue pid=${Process.myPid()} offline=2,3,4 requests=0 retry=5")
        corpus.online = true
        compose.onNodeWithText("Retry").performClick()
        landed(5)
        assertEquals(listOf("/chunk-${corpus.chunks.last().sha256}.json"), corpus.requests)
        assertNull(store.recordFor(corpus.slug).activeBase)
    }

    @Test
    fun withdrawalThenRetryRebindsTheRetainedPassageToTheNewRevision() {
        root = File(app.cacheDir, "recent-${UUID.randomUUID()}")
        check(root.mkdir())
        RecentContinueCorpus().use {
            corpus = it
            try {
                val model = warmWindow()
                revoked.value = true
                compose.waitUntil(5000) {
                    model.state.value.phase is ReaderViewModel.Phase.Failed
                }
                assertTrue(model.state.value.pages.isEmpty())
                compose.runOnIdle {
                    revoked.value = false
                    revision = "c"
                    model.retryOpening()
                }
                compose.waitUntil(10_000) {
                    val state = model.state.value
                    state.pages.getOrNull(1)?.isPlaceholder == false && !state.isLoadingPage
                }
                assertEquals(
                    "cv1:" + revision.repeat(64),
                    model.state.value.pages[1].contentVersion
                )
            } finally {
                compose.runOnIdle {
                    owner.viewModelStore.clear()
                    scope.cancel()
                }
                root.deleteRecursively()
            }
        }
    }

    @Test
    fun coldContinueKeepsTwoUnreadPassagesAndRetriesTheBoundary() {
        val args = InstrumentationRegistry.getArguments()
        val phase = args.getString("continuePhase")
        val run = args.getString("continueRun")?.let(UUID::fromString) ?: UUID.randomUUID()
        if (phase != null) {
            require(phase in setOf("seed", "resume") && args.containsKey("continueRun"))
        }
        root = File(app.cacheDir, "recent-$run")
        if (phase != "resume") check(root.mkdir())
        val original = app.preferences.preferences.value
        RecentContinueCorpus().use {
            corpus = it
            try {
                compose.runOnIdle {
                    app.preferences.adoptServer(
                        original.copy(
                            uiLocale = "en",
                            translationLocale = "en",
                            translationVisible = true,
                            updatedAt = original.updatedAt + 1
                        )
                    )
                }
                if (phase != "resume") seed()
                if (phase == "resume") {
                    assertNotEquals(Process.myPid(), File(root, "pid").readText().toInt())
                }
                if (phase != "seed") resume()
            } finally {
                compose.runOnIdle {
                    owner.viewModelStore.clear()
                    scope.cancel()
                    val now = app.preferences.preferences.value.updatedAt
                    app.preferences.adoptServer(original.copy(updatedAt = now + 1))
                }
                if (phase != "seed") root.deleteRecursively()
            }
        }
    }
}
