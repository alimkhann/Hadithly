package com.hadithly.app.features.library

import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollToKey
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.theme.LocalizedPreview
import java.util.concurrent.CopyOnWriteArrayList
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test

class LibraryEditionChooserTest {
    @get:Rule val compose = createComposeRule()

    @Test
    fun shelfReachesBothCatalogsAndContinuesWhenAnEditionMergesIntoAnEarlierBook() {
        val published = mutableStateOf<String?>(null)
        val layered = mutableStateOf<String?>(null)
        val catalog = mutableStateOf(emptyList<Pair<String, String>>())
        val requested = CopyOnWriteArrayList<String>()
        val layout = mutableStateOf(LibraryLayout.LIST)
        compose.setContent {
            LocalizedPreview(ReaderTheme.DARK, "en") {
                LibraryContent(
                    progress = emptyList(),
                    summaries = emptyMap(),
                    loading = false,
                    layout = layout.value,
                    onLayoutChange = { layout.value = it },
                    curatedCollections = catalog.value,
                    publishedCursor = published.value,
                    onPublishedContinuation = {
                        requested += it
                        if (it == "page-one") {
                            catalog.value += "fawaz-ara-bukhari" to "Sahih al Bukhari"
                            published.value = "page-two"
                        } else {
                            published.value = null
                        }
                    },
                    layeredCursor = layered.value,
                    onLayeredContinuation = { requested += it },
                    onOpenCollection = { _, _, _ -> }
                )
            }
        }
        compose.onNodeWithTag("library.layoutToggle").performClick()
        compose.onNodeWithTag("library.shelf").assertIsDisplayed()
        compose.runOnIdle {
            published.value = "page-one"
            layered.value = "layered"
        }
        compose.runOnIdle { assertEquals(0, requested.size) }
        compose.onNodeWithContentDescription("Previous book").performClick()
        compose.waitUntil(timeoutMillis = 5_000) { requested.size >= 3 }
        compose.runOnIdle {
            assertEquals(listOf("layered", "page-one", "page-two"), requested.sorted())
        }
    }

    @Test
    fun ordinaryTapOpensOriginalAndSecondaryChooserPreservesAlternativeRoute() {
        val catalog = mutableStateOf(listOf("fawaz-ara-bukhari" to "Sahih al Bukhari"))
        val cursor = mutableStateOf<String?>("page-one")
        val requested = mutableListOf<String>()
        var opened: Pair<String, String>? = null
        val preferred = mutableStateOf(emptyMap<String, String>())
        var writes = 0
        compose.setContent {
            LocalizedPreview(ReaderTheme.DARK, "en") {
                LibraryContent(
                    progress = emptyList(),
                    summaries = emptyMap(),
                    loading = false,
                    layout = LibraryLayout.LIST,
                    onLayoutChange = {},
                    curatedCollections = catalog.value,
                    publishedCursor = cursor.value,
                    onPublishedContinuation = {
                        requested += it
                        if (it == "page-one") {
                            catalog.value += "fawaz-ara-bukhari1" to "Sahih al Bukhari"
                            cursor.value = "page-two"
                        } else {
                            cursor.value = null
                        }
                    },
                    layeredCursor = "layered-cursor",
                    onLayeredContinuation = { requested += it },
                    preferredEditions = preferred.value,
                    onRememberEdition = { tag, slug ->
                        preferred.value += tag to slug
                        writes++
                    },
                    onOpenCollection = { slug, name, _ -> opened = slug to name }
                )
            }
        }
        val list = compose.onNodeWithTag("library.list")
        list.performScrollToKey("mishkat-al-masabih")
        compose.runOnIdle {
            assertEquals(setOf("page-one", "page-two", "layered-cursor"), requested.toSet())
        }

        list.performScrollToKey("bukhari")
        compose.onNodeWithTag("library.collection.bukhari").performClick()
        compose.runOnIdle { assertEquals("fawaz-ara-bukhari" to "Sahih al Bukhari", opened) }
        compose.onNodeWithTag("library.editions").assertDoesNotExist()

        compose.onNodeWithTag("library.editions.open.bukhari").performClick()
        compose.onNodeWithTag("library.editions").assertIsDisplayed()
        compose.onNodeWithTag("library.edition.fawaz-ara-bukhari").assertIsSelected()
        compose.onNodeWithTag("library.edition.fawaz-ara-bukhari1").performClick()
        compose.onNodeWithTag("library.edition.fawaz-ara-bukhari1").assertIsSelected()
        compose.runOnIdle { assertEquals(0, writes) }
        compose.onNodeWithContentDescription("Cancel").performClick()
        compose.onNodeWithTag("library.editions").assertDoesNotExist()
        compose.onNodeWithTag("library.editions.open.bukhari").performClick()
        compose.onNodeWithTag("library.edition.fawaz-ara-bukhari").assertIsSelected()
        compose.onNodeWithTag("library.edition.fawaz-ara-bukhari1").performClick()
        compose.onNodeWithTag("library.editions.save").performClick()
        compose.onNodeWithTag("library.editions").assertDoesNotExist()
        compose.runOnIdle {
            assertEquals(1, writes)
            assertEquals("fawaz-ara-bukhari1", preferred.value["bukhari"])
            assertEquals("fawaz-ara-bukhari" to "Sahih al Bukhari", opened)
        }
        compose.onNodeWithTag("library.collection.bukhari").performClick()
        compose.runOnIdle { assertEquals("fawaz-ara-bukhari1" to "Sahih al Bukhari", opened) }
    }
}
