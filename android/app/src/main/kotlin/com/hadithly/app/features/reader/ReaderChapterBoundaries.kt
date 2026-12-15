package com.hadithly.app.features.reader

import com.hadithly.app.core.data.OutlineChapter
import com.hadithly.app.core.data.ReaderHadith

object ReaderChapterBoundaries {

    fun openingIndices(hadiths: List<ReaderHadith>): Set<Int> {
        val openings = mutableSetOf<Int>()
        var previous: ReaderHadith? = null
        hadiths.forEachIndexed { index, hadith ->
            val name = hadith.chapterName?.trim().orEmpty()
            if (name.isEmpty()) return@forEachIndexed
            val prior = previous
            val priorId = prior?.chapterId
            val newId = hadith.chapterId
            val differentId = newId != null && priorId != null && newId != priorId
            if (name != prior?.chapterName?.trim() || differentId) {
                openings.add(index)
            }
            previous = hadith
        }
        return openings
    }

    fun arabicTitleFor(
        chapters: List<OutlineChapter>,
        chapterName: String,
        chapterId: String? = null
    ): String? {
        val title = chapterName.trim()
        val match = chapters.singleOrNull {
            it.title.trim() == title && (chapterId == null || it.chapterId == chapterId)
        } ?: return null
        val arabic = match.arabicTitle?.trim().orEmpty()
        return arabic.takeIf { it.isNotEmpty() && it != chapterName }
    }
}
