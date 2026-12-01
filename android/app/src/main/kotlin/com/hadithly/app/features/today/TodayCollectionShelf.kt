package com.hadithly.app.features.today

import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.hadithly.app.core.data.CollectionProgressSummary
import com.hadithly.app.core.data.Collections
import com.hadithly.app.core.data.ProgressEntry
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.theme.ContentSkeleton
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.SkeletonKind
import com.hadithly.app.features.library.CollectionCover
import com.hadithly.app.features.library.CollectionTitle
import com.hadithly.app.features.library.collectionShelfTitleLines
import com.hadithly.app.features.reader.ReaderOpenTarget
import com.hadithly.app.features.reader.rememberReaderCardOrigin
import java.text.NumberFormat

private val TileWidth = 142.dp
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
                CollectionCover(
                    index + 1,
                    Modifier.fillMaxWidth().aspectRatio(ARTWORK_ASPECT).then(origin.modifier)
                        .testTag("today.library.cover.$slug"),
                    contentScale = ContentScale.Fit
                )
                CollectionTitle(index + 1, name, minLines = titleLines)
                HomeCollectionProgress(
                    summaries[slug],
                    loading,
                    Modifier.testTag("today.library.progress.$slug")
                )
            }
        }
    }
}

@Composable
private fun HomeCollectionProgress(
    summary: CollectionProgressSummary?,
    loading: Boolean,
    modifier: Modifier
) {
    if (summary == null && loading) {
        ContentSkeleton(
            SkeletonKind.Compact,
            label = "Loading reading progress",
            modifier = modifier
        )
        return
    }
    val colors = LocalHadithlyColors.current
    val fraction = summary?.takeIf { it.state == "in_progress" && (it.totalHadiths ?: 0.0) > 0.0 }
        ?.let { ((it.readOrdinal ?: 0.0) / (it.totalHadiths ?: 1.0)).coerceIn(0.0, 1.0) }
    Column(modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Box(
            Modifier.fillMaxWidth().height(3.dp)
                .background(colors.surfaceElevated, RoundedCornerShape(99.dp))
        ) {
            if (fraction != null) {
                Box(
                    Modifier.fillMaxWidth(fraction.toFloat()).height(3.dp)
                        .background(colors.accent, RoundedCornerShape(99.dp))
                )
            }
        }
        val number = NumberFormat.getIntegerInstance(LocalConfiguration.current.locales[0])
        val label = if (summary?.state == "in_progress") {
            if (summary.readOrdinal != null && (summary.totalHadiths ?: 0.0) > 0.0) {
                nativeText(
                    "Hadith %1$@ of %2$@",
                    number.format(summary.readOrdinal.toInt()),
                    number.format(summary.totalHadiths?.toInt())
                )
            } else {
                nativeText("Continue reading")
            }
        } else {
            nativeText("Not started")
        }
        Text(label, fontSize = 11.sp, color = colors.textSecondary)
    }
}
