package com.hadithly.app.core.push

import com.hadithly.app.core.links.CanonicalHadithLink

data class NotificationHadithTarget(
    val collectionSlug: String,
    val collectionName: String,
    val providerHadithId: String,
    val volumeId: String?,
)

fun notificationHadithTarget(extras: Map<String, String?>): NotificationHadithTarget? {
    val slug = extras["collectionSlug"] ?: return null
    val hadithNumber = extras["providerHadithId"] ?: return null
    val link = CanonicalHadithLink.parse(
        "https",
        CanonicalHadithLink.HOST,
        "/hadith/$slug/$hadithNumber",
    ) ?: return null
    return NotificationHadithTarget(
        collectionSlug = link.collectionSlug,
        collectionName = link.collectionName,
        providerHadithId = link.providerHadithId,
        volumeId = extras["volumeId"],
    )
}
