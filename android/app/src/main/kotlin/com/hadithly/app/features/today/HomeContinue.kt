package com.hadithly.app.features.today

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.MenuBook
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import com.hadithly.app.core.data.CollectionProgressSummary
import com.hadithly.app.core.data.Collections
import com.hadithly.app.core.data.ProgressEntry
import com.hadithly.app.core.data.latestContinueEntry
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.Spacing
import com.hadithly.app.core.theme.wadiGlass
import com.hadithly.app.features.library.CollectionCover
import com.hadithly.app.features.library.LIBRARY_COVER_ASPECT
import com.hadithly.app.features.library.ProgressSlot
import com.hadithly.app.features.reader.ReaderEntryOrigin
import com.hadithly.app.features.reader.rememberReaderCardOrigin

internal fun lastHomeReadingEntry(progress: List<ProgressEntry>): ProgressEntry? =
    latestContinueEntry(
        progress.filter { entry ->
            entry.position?.anchor?.collectionSlug == entry.collectionSlug &&
                (entry.isUnavailable || entry.hadith?.collectionSlug == entry.collectionSlug)
        }
    )

internal fun homeReadingProgress(
    entry: ProgressEntry,
    summary: CollectionProgressSummary?
): CollectionProgressSummary? {
    val hadith = entry.hadith ?: return null
    val anchor = entry.position?.anchor
    if (hadith.collectionSlug != entry.collectionSlug ||
        (anchor?.collectionSlug ?: hadith.collectionSlug) != entry.collectionSlug ||
        (anchor?.provider ?: hadith.provider) != "sunnah_now"
    ) {
        return null
    }
    val printedNumber = anchor?.providerHadithId ?: hadith.hadithNumber ?: return null
    val ordinal = printedNumber.takeIf { it.all { digit -> digit in '0'..'9' } }
        ?.toIntOrNull()?.takeIf { it > 0 }?.toDouble() ?: return null
    val total = summary?.totalHadiths ?: return null
    val accurateStoredPosition =
        summary.state in setOf("in_progress", "completed") && summary.readOrdinal == ordinal
    val guestPosition = summary.state == "unopened" && summary.readOrdinal == null
    if (summary.collectionSlug != entry.collectionSlug || total != total.toInt().toDouble() ||
        ordinal > total || (!accurateStoredPosition && !guestPosition)
    ) {
        return null
    }
    return summary.copy(state = "in_progress", readOrdinal = ordinal)
}

private val HomeCoverWidth = 212.dp

@Composable
internal fun HomeContinueSection(
    slug: String,
    collectionName: String,
    cardTag: String,
    reference: String? = null,
    progress: CollectionProgressSummary? = null,
    onOpen: (ReaderEntryOrigin?) -> Unit
) {
    val colors = LocalHadithlyColors.current
    val continueLabel = nativeText("Continue reading")
    val position = Collections.all.indexOfFirst { it.first == slug } + 1
    val origin = rememberReaderCardOrigin(5.dp)
    val coverWidth = if (LocalDensity.current.fontScale > 1.5f) 200.dp else HomeCoverWidth
    Column(
        modifier = Modifier.fillMaxWidth().padding(horizontal = Spacing.lg),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(Spacing.sm)
    ) {
        Text(
            continueLabel,
            style = ChromeType.section,
            color = colors.textPrimary,
            textAlign = TextAlign.Center,
            modifier = Modifier.semantics { heading() }
        )
        Column(
            modifier = Modifier.widthIn(max = coverWidth).fillMaxWidth().testTag(cardTag)
                .clickable(onClickLabel = continueLabel, role = Role.Button) {
                    onOpen(origin.capture())
                },
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(Spacing.sm)
        ) {
            val artwork = Modifier.fillMaxWidth().aspectRatio(LIBRARY_COVER_ASPECT)
                .testTag("today.continueCover").then(origin.modifier)
            if (position > 0) {
                CollectionCover(position, artwork)
            } else {
                Box(artwork.wadiGlass(ChromeShapes.control), contentAlignment = Alignment.Center) {
                    Icon(
                        Icons.AutoMirrored.Filled.MenuBook,
                        contentDescription = null,
                        modifier = Modifier.size(40.dp),
                        tint = colors.textSecondary
                    )
                }
            }
            Text(
                collectionName,
                style = ChromeType.section,
                color = colors.textPrimary,
                textAlign = TextAlign.Center
            )
            if (progress != null) {
                ProgressSlot(progress, loading = false, modifier = Modifier.fillMaxWidth())
            } else if (!reference.isNullOrBlank()) {
                Text(
                    reference,
                    style = ChromeType.caption,
                    color = colors.textSecondary,
                    textAlign = TextAlign.Center
                )
            }
        }
    }
}
