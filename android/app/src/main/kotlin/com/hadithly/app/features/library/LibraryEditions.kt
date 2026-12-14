package com.hadithly.app.features.library

import com.hadithly.app.core.offline.OfflineStore.LayeredLibraryAvailability

internal enum class LibraryEditionSource { STANDARD, SAMT, MHASHIM, FAWAZ, FAWAZ_ALTERNATE }

internal data class LibraryEdition(
    val slug: String,
    val name: String,
    val source: LibraryEditionSource? = null
)

internal data class LibraryWorkCard(
    val key: String,
    val tag: String,
    val title: String,
    val editions: List<LibraryEdition>
) {
    fun readingEdition(
        language: String,
        preferred: String?,
        recent: String?,
        supportsStandard: Boolean = true,
        offlineBase: String? = null,
        downloaded: (String) -> Boolean
    ): LibraryEdition {
        editions.firstOrNull { it.slug == preferred }?.let { return it }
        editions.firstOrNull { it.slug == recent }?.let { return it }
        if (language != "ar") editions.firstOrNull { downloaded(it.slug) }?.let { return it }
        editions.firstOrNull { it.slug == offlineBase }?.let { return it }
        if (language == "en" && supportsStandard) {
            editions.firstOrNull { it.source == LibraryEditionSource.STANDARD }?.let { return it }
        }
        val fallback = defaultEdition
        if (!supportsStandard && fallback.source == LibraryEditionSource.STANDARD) {
            editions.firstOrNull { it.source != LibraryEditionSource.STANDARD }?.let { return it }
        }
        return fallback
    }

    val mayHaveUnloadedEditions: Boolean
        get() = workByEdition[editions.first().slug]?.editions?.keys?.any { slug ->
            editions.none { it.slug == slug }
        } == true

    fun offlineFallback(choice: LibraryEdition, installed: (String) -> Boolean): LibraryEdition {
        if (installed(choice.slug)) return choice
        return editions.firstOrNull { installed(it.slug) } ?: choice
    }

    fun freshEdition(
        fallback: LibraryEdition,
        counts: (String) -> LayeredLibraryAvailability?
    ): LibraryEdition {
        var best = fallback
        var translated = 0L
        var total = 1L
        for (edition in listOf(fallback) + editions.filterNot { it == fallback }) {
            val coverage = counts(edition.slug) ?: continue
            val size = coverage.arabicCount ?: continue
            val available = coverage.translatedCount ?: continue
            if (size !in 1..131_072 || available !in 1..size) continue
            if (available * total > translated * size) {
                best = edition
                translated = available.toLong()
                total = size.toLong()
            }
        }
        return best
    }

    val defaultEdition: LibraryEdition
        get() = editions.firstOrNull { it.source == LibraryEditionSource.FAWAZ } ?: editions.first()
}

private data class Work(
    val id: String,
    val title: String,
    val editions: Map<String, LibraryEditionSource>
)

private fun work(
    id: String,
    title: String,
    standard: String? = null,
    samt: String? = null,
    mhashim: String? = null,
    fawaz: String? = null
) = Work(
    id,
    title,
    buildMap {
        standard?.let { put(it, LibraryEditionSource.STANDARD) }
        samt?.let { put(it, LibraryEditionSource.SAMT) }
        mhashim?.let { put(it, LibraryEditionSource.MHASHIM) }
        fawaz?.let {
            put("fawaz-ara-$it", LibraryEditionSource.FAWAZ)
            put("fawaz-ara-${it}1", LibraryEditionSource.FAWAZ_ALTERNATE)
        }
    }
)

private val verifiedWorks = listOf(
    work("bukhari", "Sahih al-Bukhari", "bukhari", "samt-bukhari", "mhashim6-bukhari", "bukhari"),
    work("muslim", "Sahih Muslim", "muslim", "samt-muslim", "mhashim6-muslim", "muslim"),
    work("sunan-nasai", "Sunan an-Nasa'i", "sunan-nasai", "samt-nasai", "mhashim6-nasai", "nasai"),
    work(
        "abu-dawood",
        "Sunan Abu Dawud",
        "abu-dawood",
        "samt-abudawud",
        "mhashim6-abu-dawud",
        "abudawud"
    ),
    work(
        "tirmidhi",
        "Jami` at-Tirmidhi",
        "tirmidhi",
        "samt-tirmidhi",
        "mhashim6-tirmidhi",
        "tirmidhi"
    ),
    work(
        "ibn-majah",
        "Sunan Ibn Majah",
        "ibn-majah",
        "samt-ibnmajah",
        "mhashim6-ibn-majah",
        "ibnmajah"
    ),
    work(
        "muwatta-malik",
        "Muwatta Malik",
        samt = "samt-muwatta-malik",
        mhashim = "mhashim6-muwatta",
        fawaz = "malik"
    ),
    work("darimi", "Sunan al-Darimi", samt = "samt-darimi", mhashim = "mhashim6-darimi"),
    work("musnad-ahmad", "Musnad Ahmad", samt = "samt-ahmad", mhashim = "mhashim6-musnad-ahmad"),
    work("fawaz-ara-dehlawi", "Forty Hadith of Shah Waliullah Dehlawi", fawaz = "dehlawi"),
    work("fawaz-ara-nawawi", "Forty Hadith of an-Nawawi", fawaz = "nawawi"),
    work("fawaz-ara-qudsi", "Forty Hadith Qudsi", fawaz = "qudsi")
)

private val workByEdition = buildMap {
    for (work in verifiedWorks) {
        for (edition in work.editions.keys) check(put(edition, work) == null)
    }
}

internal fun libraryWorkIdentity(slug: String): String = workByEdition[slug]?.id ?: slug

internal fun libraryWorkCards(rows: List<Pair<String, String>>): List<LibraryWorkCard> =
    rows.distinctBy { it.first }.groupBy { (slug, _) ->
        val work = workByEdition[slug]
        if (work == null) {
            slug
        } else if (work.id in work.editions) {
            work.id
        } else {
            "work:${work.id}"
        }
    }.map { (key, rowsInWork) ->
        val (firstSlug, firstName) = rowsInWork.first()
        val work = workByEdition[firstSlug]
        LibraryWorkCard(
            key = key,
            tag = work?.id ?: firstSlug,
            title = if (rowsInWork.size > 1) work?.title ?: firstName else firstName,
            editions = rowsInWork.map { (slug, name) ->
                LibraryEdition(slug, name, work?.editions?.get(slug))
            }.sortedBy { it.source?.ordinal }
        )
    }
