package com.hadithly.app.features.today

import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import com.hadithly.app.core.data.CollectionProgressSummary
import com.hadithly.app.core.data.Collections
import com.hadithly.app.core.data.ProgressEntry
import com.hadithly.app.features.library.CollectionCover
import com.hadithly.app.features.library.CollectionTitle
import com.hadithly.app.features.library.ProgressSlot
import com.hadithly.app.features.library.collectionShelfTitleLines
import com.hadithly.app.features.reader.ReaderOpenTarget
import com.hadithly.app.features.reader.rememberReaderCardOrigin

private val TileWidth = 142.dp
private val ArtworkSlotWidth = 126.dp
private val ArtworkHeight = 164.dp
private const val ARTWORK_ASPECT = 2f / 3f
private val CollectionNames = Collections.all.map { it.second }

@Composable
internal fun TodayCollectionShelf(
    progress: List<ProgressEntry>,
    summaries: Map<String, CollectionProgressSummary>,
    loading: Boolean,
    onOpenTarget: (ReaderOpenTarget) -> Unit
) {
    val titleLines = collectionShelfTitleLines(CollectionNames, TileWidth)
    LazyRow(
        modifier = Modifier.testTag("today.library.shelf"),
        contentPadding = PaddingValues(horizontal = 16.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.Top
    ) {
        itemsIndexed(Collections.all, key = { _, collection ->
            collection.first
        }) { index, (slug, name) ->
            val origin = rememberReaderCardOrigin(5.dp)
            Column(
                verticalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier
                    .width(TileWidth)
                    .combinedClickable(onClick = {
                        onOpenTarget(
                            ReaderOpenTarget.collection(slug, name, progress, origin.capture())
                        )
                    })
                    .testTag("today.library.$slug")
            ) {
                Box(
                    Modifier.width(ArtworkSlotWidth).height(ArtworkHeight),
                    contentAlignment = Alignment.Center
                ) {
                    CollectionCover(
                        index + 1,
                        Modifier.height(ArtworkHeight).aspectRatio(
                            ARTWORK_ASPECT,
                            matchHeightConstraintsFirst = true
                        ).then(origin.modifier).testTag("today.library.cover.$slug"),
                        contentScale = ContentScale.Fit
                    )
                }
                CollectionTitle(index + 1, name, minLines = titleLines)
                ProgressSlot(
                    summaries[slug],
                    loading,
                    Modifier.testTag("today.library.progress.$slug")
                )
            }
        }
    }
}
