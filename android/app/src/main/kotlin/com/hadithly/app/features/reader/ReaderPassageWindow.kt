package com.hadithly.app.features.reader

import com.hadithly.app.core.data.ReaderHadith
import com.hadithly.app.core.data.ReaderPageResult
import com.hadithly.app.core.data.ReadingPositionAnchor
import com.hadithly.app.core.offline.LayeredContent
import java.util.Collections

internal class ReaderPassageWindow private constructor(private val pages: List<ReaderPageResult>) {
    val origin: ReaderPageResult get() = pages.first()
    val rows: List<ReaderHadith> = Collections.unmodifiableList(pages.map { it.items.single() })
    val lastIndex get() = pages.last().pageNumber - 1
    val nextIndex: Int?
        get() = if (pages.size < MAXIMUM_RESIDENT_PAGES &&
            pages.last().hasMore
        ) {
            pages.last().pageNumber
        } else {
            null
        }

    fun pageFor(row: ReaderHadith): ReaderPageResult? = pages.getOrNull(rows.indexOf(row))

    fun pageFor(anchor: ReadingPositionAnchor): ReaderPageResult? = pages.singleOrNull {
        val row = it.items.single()
        val canonical = anchor.provider == row.provider &&
            anchor.collectionSlug == row.collectionSlug &&
            anchor.providerHadithId == row.canonicalId
        canonical || row.layeredLegacyAnchor == anchor
    }

    fun appending(candidate: ReaderPageResult): ReaderPassageWindow? {
        val index = nextIndex ?: return null
        val page = candidate.singletonPage() ?: return null
        val row = page.items.single()
        val first = rows.first()
        if (page.pageNumber != index + 1 || page.totalPages != origin.totalPages ||
            page.contentVersion != origin.contentVersion ||
            row.collectionSlug != first.collectionSlug ||
            row.volumeId != first.volumeId ||
            row.layeredArabicEdition != first.layeredArabicEdition ||
            pages.any { it.pageKey == page.pageKey } ||
            rows.any { it.internalId == row.internalId || it._id == row._id } ||
            (row.layeredLegacyAnchor != null && pageFor(row.layeredLegacyAnchor) != null)
        ) {
            return null
        }
        return ReaderPassageWindow(pages + page)
    }

    data class Layout(val width: Int, val viewport: Int, val revision: String) {
        fun hasRoom(firstHeight: Int, contentHeight: Int): Boolean =
            width > 0 && viewport > 0 && firstHeight > 0 && contentHeight >= firstHeight &&
                contentHeight.toLong() < MAXIMUM_VIEWPORTS * viewport

        fun accepts(height: Int, contentHeight: Int): Boolean =
            width > 0 && viewport > 0 && height > 0 && contentHeight >= 0 &&
                contentHeight.toLong() + height <= MAXIMUM_VIEWPORTS * viewport
    }

    class Turns {
        private val starts = java.util.TreeSet<Int>()

        private val groups = linkedMapOf<Int, ReaderPassageWindow>()
        private val previews =
            mutableMapOf<ReaderPassageWindow, Map<String, LayeredPublishedPassage>>()

        fun clear() {
            previews.clear()
            groups.clear()
            starts.clear()
        }

        fun returningTo(page: ReaderPageResult): ReaderPassageWindow? =
            groups[page.pageNumber - 1]?.takeIf { it.origin == page }

        fun accepts(
            request: ReaderVerticalLandingRequest,
            original: ReaderVerticalLandingRequest
        ): Boolean {
            val group = groups[request.page.pageIndex] ?: return false
            return request.page.volumeId == original.page.volumeId &&
                original.page.pageIndex in request.page.pageIndex..group.lastIndex &&
                request == original.copy(page = request.page)
        }

        fun preview(window: ReaderPassageWindow) = previews[window].orEmpty()

        fun previewBlocks() = previews.values.flatMap { it.values }

        fun discardTranslations() = previews.clear()

        fun record(
            window: ReaderPassageWindow,
            index: Int,
            published: Map<String, LayeredPublishedPassage> = emptyMap()
        ) {
            val start = window.origin.pageNumber - 1
            val previous = previous(start)
            if (index != window.lastIndex + 1 && index != previous) {
                clear()
                return
            }
            groups.remove(start)?.let { previews.remove(it) }
            if (window.rows.size > 1) {
                groups[start] = window
                if (window.rows.all { row ->
                        published[row.internalId]?.let {
                            it.privateResult ==
                                null
                        } ==
                            true
                    }
                ) {
                    previews[window] =
                        published.filterKeys { id -> window.rows.any { it.internalId == id } }
                }
            }
            if (groups.size > 4) groups.remove(groups.keys.first())?.let { previews.remove(it) }
            starts.add(start)
            starts.add(index)
            if (starts.size > 32) {
                if (index > start) starts.pollFirst() else starts.pollLast()
            }
        }

        fun previous(index: Int): Int = starts.lower(index) ?: index - 1

        fun allows(window: ReaderPassageWindow): Boolean {
            val next = window.nextIndex ?: return false
            return next < (starts.higher(window.origin.pageNumber - 1) ?: Int.MAX_VALUE)
        }
    }

    companion object {
        private const val MAXIMUM_RESIDENT_PAGES = 20
        private const val MAXIMUM_VIEWPORTS = 6L

        fun startingAt(page: ReaderPageResult): ReaderPassageWindow? =
            page.singletonPage()?.let { ReaderPassageWindow(listOf(it)) }

        private fun ReaderPageResult.singletonPage(): ReaderPageResult? {
            val row = items.singleOrNull() ?: return null
            if (paginationVersion != 3.0 || pageSize != 1.0 ||
                page != pageNumber.toDouble() || totalPages != totalPagesInt.toDouble() ||
                pageNumber !in 1..totalPagesInt || hasMore != (page < totalPages) ||
                !contentVersion.isLayeredKey("cv1:layered:") ||
                !pageKey.isLayeredKey("pg1:layered:") || !row.hasLayeredIdentity()
            ) {
                return null
            }
            return copy(items = listOf(row))
        }

        private fun ReaderHadith.hasLayeredIdentity(): Boolean {
            val edition = layeredArabicEdition ?: return false
            return provider == "layered" && canonicalId == providerHadithId &&
                _id.isNotBlank() && arabicText.isNotBlank() && LayeredContent.isId(canonicalId) &&
                LayeredContent.isId(collectionSlug) && LayeredContent.isId(volumeId.orEmpty()) &&
                LayeredContent.isId(edition.editionId) && edition.revision.isNotBlank() &&
                LayeredContent.isDigest(edition.snapshotSHA256) &&
                LayeredContent.isDigest(layeredArabicIndexSHA256.orEmpty())
        }

        private fun String.isLayeredKey(prefix: String): Boolean =
            startsWith(prefix) && LayeredContent.isDigest(removePrefix(prefix))
    }
}
