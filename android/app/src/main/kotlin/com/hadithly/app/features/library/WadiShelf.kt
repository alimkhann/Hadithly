package com.hadithly.app.features.library

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowRight
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.chromeTypeface
import com.hadithly.app.core.theme.rememberMotionAllowed
import com.hadithly.app.core.theme.wadiGlass

@Composable
internal fun WadiShelf(
    books: List<LibraryWorkCard>,
    modifier: Modifier,
    selectedWork: String? = null,
    onSelectedWork: (String) -> Unit = {},
    open: (LibraryWorkCard) -> Unit,
    editions: (LibraryWorkCard) -> Unit,
    canChooseEdition: (LibraryWorkCard) -> Boolean = { it.editions.size > 1 },
    coverage: ((LibraryWorkCard) -> Unit)? = null,
    canShowCoverage: (LibraryWorkCard) -> Boolean = { true },
    downloads: ((LibraryWorkCard) -> Unit)? = null,
    catalogContinuation: @Composable () -> Unit,
    unavailable: () -> Unit
) {
    if (books.isEmpty()) return
    var selection by rememberSaveable { mutableIntStateOf(0) }
    val selectedIndex = books.indexOfFirst { it.key == selectedWork }.takeIf { it >= 0 }
        ?: selection.coerceIn(books.indices)
    if (selectedIndex == books.lastIndex) catalogContinuation()
    val selectedBook = books[selectedIndex]
    val titles = remember(books) { books.map { it.title }.toTypedArray() }
    val context = LocalContext.current.applicationContext
    val covers = remember(books, context) {
        IntArray(books.size) {
            collectionCoverResource(CatalogBookArtwork.position(context, books[it].tag))
                ?: 0
        }
    }
    val textures = remember(books, context) {
        Array(books.size) { CatalogBookArtwork.entry(context, books[it].tag)?.texturePath }
    }
    val cloth = remember(books, context) {
        IntArray(books.size) { CatalogBookArtwork.cloth(context, books[it].tag) }
    }
    val latest by rememberUpdatedState(books)
    val openBook by rememberUpdatedState(open)
    val selectBook by rememberUpdatedState(onSelectedWork)
    val closeShelf by rememberUpdatedState(unavailable)
    val rtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    val motion = rememberMotionAllowed()
    val colors = LocalHadithlyColors.current
    val spineTypeface = chromeTypeface(FontWeight.Medium)
    var renderer by remember { mutableStateOf<ShelfView?>(null) }

    Column(
        modifier,
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.Center
    ) {
        Spacer(Modifier.weight(.35f))
        AndroidView(
            modifier = Modifier.fillMaxWidth().weight(
                4f
            ).heightIn(max = 490.dp).testTag("library.shelf"),
            factory = { context ->
                ShelfView(
                    context,
                    object : ShelfView.Listener {
                        override fun selected(index: Int) {
                            selection = index
                            latest.getOrNull(index)?.key?.let(selectBook)
                        }
                        override fun open(index: Int) {
                            latest.getOrNull(index)?.let(openBook)
                        }
                        override fun unavailable() {
                            closeShelf()
                        }
                    }
                ).also { renderer = it }
            },
            onReset = null,
            onRelease = { view -> view.stopMotion() },
            update = { view ->
                view.contentDescription = selectedBook.title
                view.bind(
                    titles,
                    covers,
                    textures,
                    cloth,
                    selectedIndex,
                    rtl,
                    motion,
                    spineTypeface
                )
            }
        )
        Row(
            Modifier.widthIn(max = 580.dp).fillMaxWidth().padding(horizontal = 16.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            IconButton(onClick = {
                renderer?.next(-1)
            }, modifier = Modifier.size(48.dp).wadiGlass(CircleShape)) {
                Icon(
                    Icons.AutoMirrored.Filled.KeyboardArrowLeft,
                    nativeText("Previous book"),
                    tint = colors.textPrimary
                )
            }
            Column(
                Modifier.weight(1f).wadiGlass().padding(top = 14.dp, start = 8.dp, end = 8.dp),
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                Text(
                    selectedBook.title,
                    style = ChromeType.title,
                    color = colors.textPrimary,
                    textAlign = TextAlign.Center
                )
                Row(verticalAlignment = Alignment.CenterVertically) {
                    TextButton(onClick = { open(selectedBook) }) {
                        Text(nativeText("Open in reader"), color = colors.textPrimary)
                    }
                    if (canChooseEdition(selectedBook)) {
                        TextButton(onClick = { editions(selectedBook) }) {
                            Text(nativeText("Editions"), color = colors.textPrimary)
                        }
                    }
                }
                val coverageAction = coverage?.takeIf { canShowCoverage(selectedBook) }
                if (coverageAction != null || downloads != null) {
                    var actions by remember(selectedBook.key) { mutableStateOf(false) }
                    Box {
                        TextButton(onClick = { actions = true }) {
                            Text(nativeText("Collection actions"), color = colors.textPrimary)
                        }
                        CollectionActionsMenu(
                            actions,
                            { actions = false },
                            null,
                            coverageAction?.let {
                                { it(selectedBook) }
                            },
                            downloads?.let { { it(selectedBook) } }
                        )
                    }
                }
            }
            IconButton(onClick = {
                renderer?.next(1)
            }, modifier = Modifier.size(48.dp).wadiGlass(CircleShape)) {
                Icon(
                    Icons.AutoMirrored.Filled.KeyboardArrowRight,
                    nativeText("Next book"),
                    tint = colors.textPrimary
                )
            }
        }
        Spacer(Modifier.weight(1f))
    }
}
