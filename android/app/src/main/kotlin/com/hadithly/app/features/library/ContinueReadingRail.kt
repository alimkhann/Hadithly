package com.hadithly.app.features.library

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import com.hadithly.app.core.data.Collections
import com.hadithly.app.core.data.ProgressEntry
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.Spacing
import com.hadithly.app.features.reader.ReaderOpenTarget
import com.hadithly.app.features.reader.rememberReaderCardOrigin
@Composable
fun ContinueReadingRail(
    entries: List<ProgressEntry>,
    modifier: Modifier = Modifier,
    cardTagPrefix: String = "continue.card",
    onOpen: (ReaderOpenTarget) -> Unit,
) {
    if (entries.isEmpty()) return
    LazyRow(
        modifier = modifier,
        contentPadding = PaddingValues(horizontal = Spacing.lg),
        horizontalArrangement = Arrangement.spacedBy(Spacing.md)
    ) {
        itemsIndexed(entries, key = { _, entry -> entry.collectionSlug }) { _, entry ->
            val hadith = entry.hadith ?: return@itemsIndexed
            val origin = rememberReaderCardOrigin()
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier
                    .width(238.dp)
                    .then(origin.modifier)
                    .clip(ChromeShapes.panel)
                    .background(LocalHadithlyColors.current.surface)
                    .clickable { ReaderOpenTarget.resume(entry, origin.capture())?.let(onOpen) }
                    .padding(Spacing.md)
                    .testTag("$cardTagPrefix.${entry.collectionSlug}"),
            ) {
                CollectionCover(
                    Collections.all.indexOfFirst { it.first == entry.collectionSlug } + 1,
                    Modifier.size(width = 52.dp, height = 76.dp),
                )
                Spacer(Modifier.size(12.dp))
                Column(
                    Modifier.weight(1f),
                    verticalArrangement = Arrangement.spacedBy(Spacing.xs)
                ) {
                    Text(
                        hadith.collectionName,
                        style = ChromeType.body,
                        fontWeight = FontWeight.SemiBold,
                        color = LocalHadithlyColors.current.textPrimary,
                        maxLines = 2
                    )
                    Text(
                        hadith.referenceDisplay,
                        style = ChromeType.caption,
                        color = LocalHadithlyColors.current.textSecondary,
                        maxLines = 1
                    )
                }
            }
        }
    }
}

@Composable
fun SectionTitleRow(title: String, modifier: Modifier = Modifier) =
    Text(
        title,
        style = ChromeType.section,
        color = LocalHadithlyColors.current.textPrimary,
        modifier = modifier,
    )

fun continueReadingEntries(progress: List<ProgressEntry>): List<ProgressEntry> =
    progress.filter { it.hadith != null }.sortedByDescending { it.updatedAt }.take(3)
