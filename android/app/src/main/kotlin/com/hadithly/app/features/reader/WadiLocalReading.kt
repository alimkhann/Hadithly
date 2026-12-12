package com.hadithly.app.features.reader

import com.hadithly.app.BuildConfig
import com.hadithly.app.HadithlyApplication
import com.hadithly.app.core.data.CollectionOutlineResult
import com.hadithly.app.core.data.FirstReadingResult
import com.hadithly.app.core.data.OutlineChapter
import com.hadithly.app.core.data.OutlineVolume
import com.hadithly.app.core.data.ReaderHadith
import com.hadithly.app.core.data.ReaderPageResult
import com.hadithly.app.core.data.ReaderTargetSource
import com.hadithly.app.features.onboarding.firstReadingSource
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.first

internal fun localReadingModel(
    app: HadithlyApplication,
    source: ReaderTargetSource
): ReaderViewModel {
    check(BuildConfig.AUTOMATION)
    return ReaderViewModel(
        app, "bukhari", "1", "1", null, source,
        outlineLoader = {
            CollectionOutlineResult(
                listOf(
                    OutlineVolume(
                        volumeId = "1",
                        title = "Revelation",
                        hadithCount = 1.0,
                        chapters = listOf(
                            OutlineChapter("1", "Revelation", "كتاب بدء الوحى", 1.0, "1")
                        ),
                        minProviderHadithId = "1",
                        maxProviderHadithId = "1"
                    )
                )
            )
        },
        pageLoader = { volume, index, target ->
            require(volume == "1" && index == 0 && (target == null || target == "1"))
            val entry = (
                app.firstReadingSource(
                    "en",
                    true
                ).first() as FirstReadingResult.Ready
                ).reading
            ReaderPageResult(
                items = listOf(
                    ReaderHadith(
                        "wadi-local-sample",
                        entry.provider,
                        entry.canonicalId,
                        entry.providerHadithId,
                        entry.collectionSlug,
                        entry.volumeId,
                        "1",
                        entry.arabicText,
                        entry.text.text,
                        referenceDisplay = entry.referenceDisplay,
                        collectionName = entry.collectionName,
                        chapterName = "Revelation",
                        authenticity = entry.authenticity
                    )
                ),
                page = 1.0,
                pageSize = 1.0,
                totalPages = 1.0
            )
        },
        translationReads = ReaderTranslationReads(
            defaults = { _, _ -> emptyList() },
            publications = { emptyFlow() }
        )
    )
}
