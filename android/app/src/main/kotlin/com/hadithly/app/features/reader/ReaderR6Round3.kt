package com.hadithly.app.features.reader

import com.hadithly.app.core.data.OutlineChapter
import com.hadithly.app.core.data.OutlineVolume
import com.hadithly.app.core.data.ReaderHadith
import com.hadithly.app.core.data.ReaderPageResult


fun narratorForMode(hadith: ReaderHadith, arabicOnly: Boolean): String? =
    if (arabicOnly) hadith.narratorAr?.takeIf { it.isNotBlank() }
    else hadith.narrator?.takeIf { it.isNotBlank() }

fun volumeTitleForDisplay(
    title: String,
    arabicOnly: Boolean,
    localizedVolume: (Int) -> String,
): String {
    if (!arabicOnly) return title
    val number = ReaderViewModel.volumeTitleNumber(title) ?: return title
    return localizedVolume(number)
}

fun volumeCornerTitle(title: String, localizedVolume: (Int) -> String): String {
    val number = ReaderViewModel.volumeTitleNumber(title) ?: return title
    return localizedVolume(number)
}

fun chapterTitleForDisplay(chapter: OutlineChapter, arabicOnly: Boolean): String {
    if (!arabicOnly) return chapter.title
    return chapter.arabicTitle?.takeIf { it.isNotBlank() } ?: chapter.title
}

fun chapterTitleForDisplay(title: String, arabicTitle: String?, arabicOnly: Boolean): String {
    if (!arabicOnly) return title
    return arabicTitle?.takeIf { it.isNotBlank() } ?: title
}

fun focusedProgressFraction(pageIndex: Int, totalPages: Int?, intraPageFraction: Float): Double? {
    if (totalPages == null || totalPages <= 0) return null
    val intra = intraPageFraction.coerceIn(0f, 1f).toDouble()
    return ((pageIndex.coerceAtLeast(0) + intra) / totalPages).coerceIn(0.0, 1.0)
}

fun volumeProgressFraction(volumeCount: Int, selectedIndex: Int): Double? {
    if (volumeCount <= 0 || selectedIndex < 0 || selectedIndex >= volumeCount) return null
    return ((selectedIndex + 1).toDouble() / volumeCount).coerceIn(0.0, 1.0)
}

fun relativeTimeLabel(nowMs: Long, thenMs: Double): String {
    val deltaSec = ((nowMs - thenMs.toLong()) / 1000).coerceAtLeast(0)
    return when {
        deltaSec < 60 -> "Just now"
        deltaSec < 3600 -> "${deltaSec / 60}m ago"
        deltaSec < 86400 -> "${deltaSec / 3600}h ago"
        deltaSec < 7 * 86400 -> "${deltaSec / 86400}d ago"
        else -> "${deltaSec / (7 * 86400)}w ago"
    }
}

enum class BookmarkPlacement { PAGE_START, POSITIONED }

data class BookmarkPlacementTargets(
    val pageStart: ReaderHadith?,
    val positioned: ReaderHadith?,
)

fun bookmarkPlacementTargets(
    pageHadiths: List<ReaderHadith>,
    positioned: ReaderHadith?,
): BookmarkPlacementTargets = BookmarkPlacementTargets(
    pageStart = pageHadiths.firstOrNull(),
    positioned = positioned,
)

fun volumeHeaderTitle(volume: OutlineVolume): String {
    volume.firstChapterTitle?.trim()?.takeIf { it.isNotEmpty() }?.let { return it }
    volume.chapters.firstOrNull()?.title?.trim()?.takeIf { it.isNotEmpty() }?.let { return it }
    return volume.displayTitle
}

fun volumeHeaderNumber(volume: OutlineVolume): Int? =
    ReaderViewModel.volumeTitleNumber(volume.title) ?: volume.volumeId.toIntOrNull()

internal fun pagePillsForPage(
    pagerPageIndex: Int,
    pages: List<ReaderPageResult>,
    volumes: List<OutlineVolume>,
    selectedVolumeId: String?,
): ReaderPagePills.State = ReaderPagePills.state(
    pageIndex = pagerPageIndex,
    hasPreviousPage = pagerPageIndex > 0,
    hasNextPage = pagerPageIndex < pages.size - 1 ||
        pages.getOrNull(pagerPageIndex)?.hasMore == true,
    atLoadedPage = pages.getOrNull(pagerPageIndex)?.isPlaceholder == false,
    volumes = volumes,
    selectedVolumeId = selectedVolumeId,
)

data class BookmarkDialogRow(
    val testTag: String,
    val title: String,
    val subtitle: String,
    val enabled: Boolean,
    val bookmarked: Boolean,
    val target: ReaderHadith?,
)

fun bookmarkDialogRows(
    targets: BookmarkPlacementTargets,
    isBookmarked: (ReaderHadith) -> Boolean,
): List<BookmarkDialogRow> = listOf(
    BookmarkDialogRow(
        testTag = "reader.bookmarkSheet.pageStart",
        title = "Start of page",
        subtitle = targets.pageStart?.referenceDisplay ?: "This page",
        enabled = targets.pageStart != null,
        bookmarked = targets.pageStart?.let(isBookmarked) == true,
        target = targets.pageStart,
    ),
    BookmarkDialogRow(
        testTag = "reader.bookmarkSheet.positioned",
        title = "Current hadith",
        subtitle = targets.positioned?.referenceDisplay ?: "Positioned hadith",
        enabled = targets.positioned != null,
        bookmarked = targets.positioned?.let(isBookmarked) == true,
        target = targets.positioned,
    ),
    BookmarkDialogRow(
        testTag = "reader.bookmarkSheet.cancel",
        title = "Cancel",
        subtitle = "",
        enabled = true,
        bookmarked = false,
        target = null,
    ),
)
fun pagePillFillFraction(intraPageFraction: Float): Float =
    intraPageFraction.coerceIn(0f, 1f)

data class ReaderVerticalLandingPage(
    val volumeId: String,
    val pageIndex: Int,
)

sealed interface ReaderVerticalLanding {
    data object Header : ReaderVerticalLanding
    data class Semantic(
        val providerHadithId: String,
        val normalizedOffset: Double,
    ) : ReaderVerticalLanding
}

data class ReaderViewportLayout(
    val projection: String,
    val width: Int,
    val height: Int,
    val hadiths: List<com.hadithly.app.core.data.ReaderHadith>,
    val volume: com.hadithly.app.core.data.OutlineVolume?,
    val translations: List<TranslationUiState?>,
    val allowances: List<com.hadithly.app.core.data.TranslationAllowance?>,
)

data class ReaderViewportSnapshot(
    val layout: ReaderViewportLayout,
    val firstItemIndex: Int,
    val firstItemOffset: Int,
)

data class ReaderVerticalLandingRequest(
    val token: Int,
    val page: ReaderVerticalLandingPage,
    val landing: ReaderVerticalLanding,
    val viewport: ReaderViewportSnapshot? = null,
)

internal fun readerHadithIndex(itemIndex: Int, hadithCount: Int): Int? =
    (itemIndex - 1).takeIf { it in 0 until hadithCount }

fun volumePillFillFraction(pageIndex: Int, totalPages: Int?, intraPageFraction: Float): Double? =
    focusedProgressFraction(pageIndex, totalPages, intraPageFraction)

const val CONFIRMED_TAP_TIMEOUT_MILLIS = 500L

fun isConfirmedTap(
    downX: Float,
    downY: Float,
    upX: Float,
    upY: Float,
    durationMillis: Long,
    slopPx: Float,
    timeoutMillis: Long = CONFIRMED_TAP_TIMEOUT_MILLIS,
): Boolean {
    if (durationMillis < 0 || durationMillis > timeoutMillis) return false
    val dx = upX - downX
    val dy = upY - downY
    return dx * dx + dy * dy <= slopPx * slopPx
}
