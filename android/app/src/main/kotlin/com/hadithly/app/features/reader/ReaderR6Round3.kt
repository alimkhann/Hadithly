package com.hadithly.app.features.reader

import com.hadithly.app.core.data.OutlineChapter
import com.hadithly.app.core.data.OutlineVolume
import com.hadithly.app.core.data.ReaderHadith
import com.hadithly.app.core.data.ReaderPageResult

fun narratorForMode(hadith: ReaderHadith, arabicOnly: Boolean, locale: String): String? {
    val narrator = when {
        arabicOnly -> hadith.narratorAr
        locale == "en" -> hadith.narrator
        else -> null
    }
    return narrator?.takeIf(String::isNotBlank)
}

/**
 * Volume title for the visible layers. Arabic-only reading shows the
 * localized volume name (`localizedVolume` resolves e.g. values-ar
 * `reader_volume_title`) for `Volume N` outline titles; any other title
 * shape, any other mode, or a missing number keeps the source title as-is.
 */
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

/**
 * Chapter title for the visible layers. Arabic-only reading uses the
 * provider's `arabicTitle` when present, else the title. Mixed and
 * translation-only modes keep the title (the Arabic second line stays
 * governed by [visibleArabicChapterTitle]).
 */
fun chapterTitleForDisplay(chapter: OutlineChapter, arabicOnly: Boolean): String {
    if (!arabicOnly) return chapter.title
    return chapter.arabicTitle?.takeIf { it.isNotBlank() } ?: chapter.title
}

/** Display title variant for header call sites that already resolved the Arabic subtitle. */
fun chapterTitleForDisplay(title: String, arabicTitle: String?, arabicOnly: Boolean): String {
    if (!arabicOnly) return title
    return arabicTitle?.takeIf { it.isNotBlank() } ?: title
}

/**
 * Focused thin page bar fraction: the page index plus the intra-page scroll
 * fraction, over the backend-reported total. Fills and defills with page
 * scroll; null until the backend reports a total (the bar stays hidden).
 */
fun focusedProgressFraction(pageIndex: Int, totalPages: Int?, intraPageFraction: Float): Double? {
    if (totalPages == null || totalPages <= 0) return null
    val intra = intraPageFraction.coerceIn(0f, 1f).toDouble()
    return ((pageIndex.coerceAtLeast(0) + intra) / totalPages).coerceIn(0.0, 1.0)
}

/** Static volume bar fraction for the unfocused chrome; null when unknown. */
fun volumeProgressFraction(volumeCount: Int, selectedIndex: Int): Double? {
    if (volumeCount <= 0 || selectedIndex < 0 || selectedIndex >= volumeCount) return null
    return ((selectedIndex + 1).toDouble() / volumeCount).coerceIn(0.0, 1.0)
}

/**
 * Quiet relative-time label for reader Saved rows. `nowMs`/`thenMs` are
 * epoch milliseconds (Convex and guest stores both persist millis).
 */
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

/** Where the reader menu bookmark can land. */
enum class BookmarkPlacement { PAGE_START, POSITIONED }

/**
 * Bookmark placement targets for the menu choice sheet: the first hadith on
 * the current page and the positioned (R2 anchor) hadith. Null slots mean
 * the choice is unavailable (empty page / no position yet).
 */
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

fun volumeHeaderTitle(volume: OutlineVolume, arabicOnly: Boolean = false): String {
    sourceSectionTitle(volume, listOf("Volume", "Book", "Section"))?.let { return it }
    volume.firstChapterTitle?.trim()?.takeIf { it.isNotEmpty() }?.let { first ->
        val original = volume.chapters.firstOrNull()?.takeIf { it.title == first }?.arabicTitle
        return chapterTitleForDisplay(first, original, arabicOnly)
    }
    volume.chapters.firstOrNull()?.takeIf { it.title.isNotBlank() }?.let {
        return chapterTitleForDisplay(it, arabicOnly)
    }
    return volume.title.takeIf(String::isNotBlank)
        ?: volumeHeaderNumber(volume)?.let { "Volume $it" }.orEmpty()
}

/**
 * R6 reader fix round: the volume number behind the quiet "Volume N"
 * eyebrow (localized via `reader_volume_title` at the call site), the
 * corner label, and the volume-edge pills. Parsed from a `Volume N`
 * outline title first, then the volume id; null when neither carries a
 * number — the eyebrow then hides instead of guessing.
 */
fun volumeHeaderNumber(volume: OutlineVolume): Int? =
    ReaderViewModel.volumeTitleNumber(volume.title) ?: volume.volumeId.toIntOrNull()

internal object ReaderContentsBookNumber {
    data class Row(val chapter: OutlineChapter, val number: Int?, val untitled: Boolean)

    fun raw(chapter: OutlineChapter): Int? = chapter.chapterId?.takeIf {
        chapter.isBookHeading && chapter.isLayeredHeading && it.startsWith("book-")
    }?.removePrefix("book-")?.toIntOrNull()?.takeIf { it in 0 until Int.MAX_VALUE }

    fun untitled(title: String, raw: Int): Boolean =
        title.trim().let { it.isEmpty() || it == "Book $raw" }

    private fun display(raw: Int, namedZero: Boolean): Int? {
        if (raw < 0 || raw == Int.MAX_VALUE || (raw == 0 && !namedZero)) return null
        return if (namedZero) raw + 1 else raw
    }

    private fun missingTitle(chapter: OutlineChapter, raw: Int): Boolean =
        untitled(chapter.title, raw) && chapter.arabicTitle.isNullOrBlank()

    fun rows(chapters: List<OutlineChapter>): List<Row> {
        val namedZero = chapters.any { raw(it) == 0 && !missingTitle(it, 0) }
        val rows = mutableListOf<Row>()
        val unnamedZero = mutableListOf<Row>()
        for (chapter in chapters) {
            val raw = raw(chapter)
            if (raw == null) {
                rows.add(Row(chapter, null, false))
                continue
            }
            val missing = missingTitle(chapter, raw)
            if (raw == 0 && missing) {
                if (chapter.hadithCount > 0 || chapter.firstProviderHadithId.isNotEmpty()) {
                    unnamedZero.add(Row(chapter, null, true))
                }
            } else {
                rows.add(Row(chapter, display(raw, namedZero), missing))
            }
        }
        return rows + unnamedZero
    }
}

internal fun sourceSectionTitle(volume: OutlineVolume, placeholderLabels: List<String>): String? {
    val title = volume.title.trim()
    if (title.isEmpty() || title == volume.volumeId) return null
    val number = title.takeLastWhile { it.isDigit() }
    if (number.isEmpty()) return title
    val prefix = title.dropLast(number.length)
    if (prefix.isEmpty()) return null
    if (!prefix.last().isWhitespace()) return title
    return title.takeUnless {
        val label = prefix.trim().split(Regex("""\s+""")).joinToString(" ")
        placeholderLabels.any { it.equals(label, ignoreCase = true) }
    }
}

/**
 * Round 8: end-of-page pills for ONE pager slot, resolved from
 * already-cached synchronous sources (the slot's own index, the loaded
 * pages list, the outline). Unlike the settled-index pill state, this never
 * depends on which page the pager settled on — so a settle recomposes no
 * pill and neighbor slots always show their own correct labels from the
 * first frame. For the settled slot the result matches
 * `ReaderViewModel.pagePills()`.
 */
internal fun pagePillsForPage(
    pagerPageIndex: Int,
    pages: List<ReaderPageResult>,
    volumes: List<OutlineVolume>,
    selectedVolumeId: String?,
    skipEmptyVolumes: Boolean = false
): ReaderPagePills.State = ReaderPagePills.state(
    pageIndex = pagerPageIndex,
    hasPreviousPage = pagerPageIndex > 0,
    hasNextPage = pagerPageIndex < pages.size - 1 ||
        pages.getOrNull(pagerPageIndex)?.hasMore == true,
    atLoadedPage = pages.getOrNull(pagerPageIndex)?.isPlaceholder == false,
    volumes = volumes,
    selectedVolumeId = selectedVolumeId,
    skipEmptyVolumes = skipEmptyVolumes
)

/** One row of the centered bookmark-placement dialog. */
data class BookmarkDialogRow(
    val testTag: String,
    val title: String,
    val subtitle: String,
    val enabled: Boolean,
    val bookmarked: Boolean,
    /** The hadith choosing this row bookmarks; null for Cancel. */
    val target: ReaderHadith?,
)

/**
 * Round 8: the bookmark dialog always renders exactly three rows — title
 * plus Start-of-page, Current-hadith, and Cancel. Unavailable slots stay
 * visible but disabled (with a fallback subtitle), so the white card with
 * only a Cancel row the owner screenshotted cannot happen. Unit-pinned.
 */
fun bookmarkDialogRows(
    targets: BookmarkPlacementTargets,
    isBookmarked: (ReaderHadith) -> Boolean,
): List<BookmarkDialogRow> = listOf(
    BookmarkDialogRow(
        testTag = "reader.bookmarkSheet.pageStart",
        title = "Start of page",
        subtitle = targets.pageStart?.readingReference ?: "This page",
        enabled = targets.pageStart != null,
        bookmarked = targets.pageStart?.let(isBookmarked) == true,
        target = targets.pageStart,
    ),
    BookmarkDialogRow(
        testTag = "reader.bookmarkSheet.positioned",
        title = "Current hadith",
        subtitle = targets.positioned?.readingReference ?: "Positioned hadith",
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
/**
 * R6 reader fix round: the unfocused Page pill (`Page N`) fills with the
 * intra-page scroll fraction only — position within the current page.
 */
fun pagePillFillFraction(intraPageFraction: Float): Float =
    intraPageFraction.coerceIn(0f, 1f)

/** The model's single source of truth for vertical reader landing. */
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
    val waitForPublishedDisplay: Boolean = false
)

internal fun readerLandingPadding(shortfall: Int, viewportEnd: Int, contentEnd: Int?): Int {
    if (shortfall <= 0) return 0
    val unused = (viewportEnd - (contentEnd ?: viewportEnd)).coerceAtLeast(0)
    return shortfall + unused
}

internal fun readerHadithIndex(itemIndex: Int, hadithCount: Int): Int? =
    (itemIndex - 1).takeIf { it in 0 until hadithCount }

/**
 * R6 reader fix round: the unfocused Volume pill (`Volume N`) fills with
 * the current page fraction within the volume (page index plus intra-page
 * scroll over the backend-reported total). Null until the total is known.
 */
fun volumePillFillFraction(pageIndex: Int, totalPages: Int?, intraPageFraction: Float): Double? =
    focusedProgressFraction(pageIndex, totalPages, intraPageFraction)

/** Press durations at or below this still count as a tap for chrome-toggle. */
const val CONFIRMED_TAP_TIMEOUT_MILLIS = 500L

/**
 * Round 7 tap-vs-drag disambiguation for the chrome toggle. Only a confirmed
 * tap — finger up with minimal movement (within the platform touch slop)
 * and a short press duration — toggles chrome and fires its tick. A touch
 * that becomes a drag/swipe/scroll (movement beyond slop, a consumed gesture
 * that never reports an up, or a long hold) never toggles and never ticks.
 * Pure so unit tests can pin the rule.
 */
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
