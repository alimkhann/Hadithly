package com.hadithly.app.features.widgets

import com.hadithly.app.core.data.ReaderEntryPassage
import com.hadithly.app.core.widgets.DailyWidgetSnapshot

internal fun dailyWidgetAction(snapshot: DailyWidgetSnapshot): String? =
    snapshot.exactReaderTarget()?.widgetAction

internal fun dailyWidgetTapTarget(
    renderedAction: String?,
    current: DailyWidgetSnapshot?
): ReaderEntryPassage? = current?.exactReaderTarget()?.takeIf { renderedAction == it.widgetAction }

private val ReaderEntryPassage.widgetAction: String
    get() = "com.hadithly.app.widget.DAILY:$canonicalId"

private fun DailyWidgetSnapshot.exactReaderTarget(): ReaderEntryPassage? =
    (readerTarget ?: ReaderEntryPassage.legacyDaily(collectionSlug, providerHadithId))
        ?.takeIf {
            it.isValid() && it.reference.collectionSlug == collectionSlug &&
                it.reference.providerHadithId == providerHadithId
        }
