package com.hadithly.app.features.reader

import com.hadithly.app.core.data.OutlineChapter
import com.hadithly.app.core.data.ReaderHadith

object ReaderChapterBoundaries {

    fun openingIndices(hadiths: List<ReaderHadith>): Set<Int> {
        val openings = mutableSetOf<Int>()
        var previousName: String? = null
        hadiths.forEachIndexed { index, hadith ->
            val name = hadith.chapterName?.trim().orEmpty()
            if (name.isNotEmpty() && name != previousName) {
                openings.add(index)
            }
            if (name.isNotEmpty()) previousName = name
        }
        return openings
    }

    fun arabicTitleFor(chapters: List<OutlineChapter>, chapterName: String): String? {
        val match = chapters.firstOrNull { it.title == chapterName } ?: return null
        val arabic = match.arabicTitle?.trim().orEmpty()
        return arabic.takeIf { it.isNotEmpty() && it != chapterName }
    }
}
