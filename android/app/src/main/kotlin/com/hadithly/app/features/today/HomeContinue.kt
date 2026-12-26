package com.hadithly.app.features.today

import android.view.accessibility.AccessibilityManager
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.PagerDefaults
import androidx.compose.foundation.pager.PagerSnapDistance
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.key
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.hideFromAccessibility
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.hadithly.app.core.data.CollectionProgressSummary
import com.hadithly.app.core.data.Collections
import com.hadithly.app.core.data.ProgressEntry
import com.hadithly.app.core.data.latestContinueEntry
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.SkeletonBlock
import com.hadithly.app.core.theme.Spacing
import com.hadithly.app.core.theme.rememberSkeletonShimmer
import com.hadithly.app.features.library.CollectionCover
import com.hadithly.app.features.library.LIBRARY_COVER_ASPECT
import com.hadithly.app.features.library.ProgressSlot
import com.hadithly.app.features.library.collectionDisplayTitle
import com.hadithly.app.features.library.libraryWorkIdentity
import com.hadithly.app.features.reader.ReaderEntryOrigin
import com.hadithly.app.features.reader.ReaderOpenTarget
import com.hadithly.app.features.reader.rememberReaderCardOrigin
import kotlin.math.abs

internal fun validHomeReadingEntries(progress: List<ProgressEntry>): List<ProgressEntry> =
    progress.filter { entry ->
        entry.position?.anchor?.collectionSlug == entry.collectionSlug &&
            (entry.isUnavailable || ReaderOpenTarget.hasExactLibraryProgress(entry))
    }

internal fun lastHomeReadingEntry(progress: List<ProgressEntry>): ProgressEntry? =
    latestContinueEntry(validHomeReadingEntries(progress))

internal data class HomeReadingCard(
    val slug: String,
    val collectionName: String,
    val cardTag: String,
    val updatedAt: Double = 0.0,
    val unavailable: Boolean = false,
    val reference: String? = null,
    val progress: CollectionProgressSummary? = null,
    val onOpen: ((ReaderEntryOrigin?) -> Unit)? = null
)

internal fun recentHomeReadingCards(cards: List<HomeReadingCard>): List<HomeReadingCard> =
    cards.sortedWith(
        compareByDescending<HomeReadingCard> {
            it.updatedAt
        }.thenByDescending { it.unavailable }
    )
        .distinctBy { libraryWorkIdentity(it.slug) }.take(3)

internal val homeStartCollections = listOf(
    "bukhari" to "Sahih al-Bukhari",
    "muslim" to "Sahih Muslim",
    "abu-dawood" to "Sunan Abu Dawud"
)

internal fun availableHomeStartCollections(
    rows: List<Pair<String, String>>
): List<Triple<String, String, String>> {
    val works = com.hadithly.app.features.library.libraryWorkCards(rows).associateBy { it.tag }
    return homeStartCollections.mapNotNull { (work, label) ->
        works[work]?.defaultEdition?.let { Triple(work, it.slug, label) }
    }
}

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
private fun homeCoverWidth(available: Dp): Dp = minOf(available * .58f, HomeCoverWidth)

@Composable
private fun homeLabelLines(): Int = if (LocalDensity.current.fontScale >= 1.3f) 2 else 1

@Composable
private fun HomeReadingHeadline(label: String?, shimmer: State<Float>? = null) {
    val colors = LocalHadithlyColors.current
    Box(
        Modifier.fillMaxWidth().padding(horizontal = Spacing.lg),
        contentAlignment = Alignment.Center
    ) {
        // Measure the real labels, not an approximate fixed-height rectangle.
        for (placeholder in listOf(
            stringResource(com.hadithly.app.R.string.home_start_reading),
            nativeText("Continue reading")
        )) {
            Text(
                placeholder,
                style = ChromeType.section,
                textAlign = TextAlign.Center,
                modifier = Modifier.alpha(0f).clearAndSetSemantics { }
            )
        }
        if (label == null) {
            SkeletonBlock(Modifier.fillMaxWidth(.36f).height(12.dp), shimmer)
        } else {
            Text(
                label,
                style = ChromeType.section,
                color = colors.textPrimary,
                textAlign = TextAlign.Center,
                modifier = Modifier.semantics { heading() }
            )
        }
    }
}

@Composable
private fun HomeReadingMetadata(
    card: HomeReadingCard?,
    loading: Boolean,
    shimmer: State<Float>? = null
) {
    val colors = LocalHadithlyColors.current
    val lines = homeLabelLines()
    Column(
        Modifier.fillMaxWidth().padding(horizontal = Spacing.lg),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(Spacing.sm)
    ) {
        Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
            Text(
                card?.let { collectionDisplayTitle(it.slug, it.collectionName) } ?: "Collection",
                style = ChromeType.section,
                color = colors.textPrimary,
                textAlign = TextAlign.Center,
                minLines = lines,
                maxLines = lines,
                overflow = TextOverflow.Ellipsis,
                modifier = if (card ==
                    null
                ) {
                    Modifier.alpha(0f).clearAndSetSemantics { }
                } else {
                    Modifier
                }
            )
            if (loading) SkeletonBlock(Modifier.fillMaxWidth(.46f).height(12.dp), shimmer)
        }
        Box(Modifier.width(HomeCoverWidth), contentAlignment = Alignment.BottomCenter) {
            // Same measured progress track, gap and caption block for every state,
            // including a new reader with no progress yet.
            ProgressSlot(
                null,
                loading = false,
                modifier = Modifier.fillMaxWidth()
                    .alpha(0f).clearAndSetSemantics { },
                labelLines = lines
            )
            when {
                loading -> Column(
                    Modifier.fillMaxWidth(),
                    verticalArrangement = Arrangement.spacedBy(Spacing.xs)
                ) {
                    SkeletonBlock(Modifier.fillMaxWidth().height(3.dp), shimmer)
                    Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                        Text(
                            "Reference",
                            style = ChromeType.caption,
                            minLines = lines,
                            maxLines = lines,
                            modifier = Modifier.alpha(0f).clearAndSetSemantics { }
                        )
                        SkeletonBlock(Modifier.fillMaxWidth(.55f).height(9.dp), shimmer)
                    }
                }
                card?.progress != null -> ProgressSlot(
                    card.progress,
                    loading = false,
                    modifier = Modifier.fillMaxWidth(),
                    labelLines = lines
                )
                card != null && !card.reference.isNullOrBlank() -> Text(
                    card.reference,
                    style = ChromeType.caption,
                    color = colors.textSecondary,
                    textAlign = TextAlign.Center,
                    minLines = lines,
                    maxLines = lines,
                    overflow = TextOverflow.Ellipsis,
                    modifier = if (card.unavailable) {
                        Modifier.testTag(
                            "today.continueUnavailable"
                        )
                    } else {
                        Modifier
                    }
                )
                else -> Unit
            }
        }
    }
}

@Composable
internal fun HomeReadingCarouselSkeleton(modifier: Modifier = Modifier) {
    val shimmer = rememberSkeletonShimmer()
    val label = nativeText("Loading reading progress")
    Column(
        modifier.fillMaxWidth().testTag("today.readingCarouselLoading")
            .clearAndSetSemantics { contentDescription = label },
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(Spacing.sm)
    ) {
        HomeReadingHeadline(null, shimmer)
        BoxWithConstraints(Modifier.fillMaxWidth().clipToBounds()) {
            val width = homeCoverWidth(maxWidth)
            val height = width / LIBRARY_COVER_ASPECT
            Box(Modifier.fillMaxWidth().height(height), contentAlignment = Alignment.Center) {
                // Same measured cover width and side peeks as the real pager.
                for (side in listOf(-1, 1)) {
                    SkeletonBlock(
                        Modifier.offset(x = (width + 12.dp) * side.toFloat())
                            .size(width, height).graphicsLayer {
                                scaleX = .86f
                                scaleY = .86f
                                alpha = .75f
                            },
                        shimmer,
                        shape = androidx.compose.foundation.shape.RoundedCornerShape(5.dp)
                    )
                }
                SkeletonBlock(
                    Modifier.size(width, height),
                    shimmer,
                    shape = androidx.compose.foundation.shape.RoundedCornerShape(5.dp)
                )
            }
        }
        HomeReadingMetadata(card = null, loading = true, shimmer = shimmer)
    }
}

@Composable
internal fun HomeReadingCarousel(
    label: String,
    cards: List<HomeReadingCard>,
    modifier: Modifier = Modifier
) {
    if (cards.isEmpty()) return
    val identity = cards.map { it.slug }
    val finite = LocalContext.current.getSystemService(AccessibilityManager::class.java)
        ?.isTouchExplorationEnabled == true
    key(identity, finite) {
        val count = cards.size
        val loop = count > 1 && !finite
        val pager = rememberPagerState(initialPage = if (loop) count * 500 else 0) {
            if (loop) count * 1001 else count
        }
        // A manual carousel on Home must not move a book the reader is trying to open.
        LaunchedEffect(pager, loop, count) {
            if (!loop) return@LaunchedEffect
            snapshotFlow { pager.settledPage }.collect { page ->
                if (page < count || page >= pager.pageCount - count) {
                    pager.scrollToPage(count * 500 + page % count)
                }
            }
        }
        Column(
            modifier.fillMaxWidth(),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(Spacing.sm)
        ) {
            HomeReadingHeadline(label)
            BoxWithConstraints(Modifier.fillMaxWidth()) {
                val width = homeCoverWidth(maxWidth)
                HorizontalPager(
                    pager,
                    contentPadding = PaddingValues(horizontal = (maxWidth - width) / 2),
                    pageSpacing = 12.dp,
                    flingBehavior = PagerDefaults.flingBehavior(
                        state = pager,
                        pagerSnapDistance = PagerSnapDistance.atMost(1)
                    ),
                    modifier = Modifier.fillMaxWidth().testTag("today.readingCarousel")
                ) { page ->
                    val card = cards[page % count]
                    val centered = page == pager.currentPage
                    val tag = if (centered) card.cardTag else "${card.cardTag}.peek.$page"
                    val origin = rememberReaderCardOrigin(5.dp)
                    val artwork = Modifier.fillMaxWidth().aspectRatio(LIBRARY_COVER_ASPECT)
                        .testTag(if (centered) "today.continueCover" else "$tag.cover")
                        .then(origin.modifier)
                    Box(
                        modifier = Modifier.width(width)
                            .then(
                                if (centered) {
                                    Modifier.semantics {
                                        contentDescription =
                                            card.collectionName
                                    }
                                } else {
                                    Modifier.semantics { hideFromAccessibility() }
                                }
                            )
                            .testTag(tag)
                            .then(
                                if (card.onOpen != null) {
                                    Modifier.clickable(
                                        onClickLabel = label,
                                        role = Role.Button
                                    ) { card.onOpen.invoke(origin.capture()) }
                                } else {
                                    Modifier
                                }
                            ),
                        contentAlignment = Alignment.Center
                    ) {
                        Box(
                            Modifier.fillMaxWidth().graphicsLayer {
                                val distance = abs(
                                    page - pager.currentPage - pager.currentPageOffsetFraction
                                )
                                    .coerceIn(0f, 1f)
                                val scale = 1f - .14f * distance
                                scaleX = scale
                                scaleY = scale
                                alpha = 1f - .25f * distance
                            }
                        ) {
                            CollectionCover(card.slug, artwork)
                        }
                    }
                }
                // Only the centered book gets a title and reading detail, as in the welcome shelf.
            }
            val current = cards[pager.settledPage % count]
            HomeReadingMetadata(current, loading = false)
        }
    }
}
