package com.hadithly.app.features.reader

object ReaderShare {

    fun formatCopyText(
        arabicText: String?,
        translationText: String?,
        translationIsAi: Boolean,
        collectionName: String,
        providerHadithId: String,
        sourceName: String,
        hadithLabel: String,
        aiLabel: String,
    ): String {
        val body = listOfNotNull(
            arabicText?.takeIf { it.isNotBlank() },
            translationText?.takeIf { it.isNotBlank() },
        ).joinToString("\n\n")
        val sourceLine = CopyAttribution.line(collectionName, providerHadithId, sourceName, translationText != null && translationIsAi, hadithLabel, aiLabel)
        return if (body.isEmpty()) sourceLine else "$body\n\n$sourceLine"
    }
}

internal object CopyAttribution {
    fun line(collection: String, id: String, source: String, isAi: Boolean, hadithLabel: String, aiLabel: String): String =
        "— $collection · $hadithLabel $id · $source" + if (isAi) " · $aiLabel" else ""
}
