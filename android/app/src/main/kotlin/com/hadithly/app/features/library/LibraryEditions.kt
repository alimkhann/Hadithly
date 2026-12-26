package com.hadithly.app.features.library

import com.hadithly.app.core.data.Collections
import com.hadithly.app.core.offline.OfflineStore.LayeredLibraryAvailability

internal enum class LibraryEditionSource {
    STANDARD,
    SAMT,
    MHASHIM,
    FAWAZ,
    FAWAZ_ALTERNATE,
    SUNNAH_COM
}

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

    fun mayHaveUnloadedEditions(catalogIncomplete: Boolean): Boolean =
        catalogIncomplete && workByEdition[editions.first().slug]?.editions?.keys?.any { slug ->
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
            if (available.toLong() > translated ||
                available.toLong() == translated && available * total > translated * size
            ) {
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
    fawaz: String? = null,
    sunnahCom: String? = null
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
        sunnahCom?.let { put("sunnah-com-$it", LibraryEditionSource.SUNNAH_COM) }
    }
)

private val verifiedWorks = listOf(
    work(
        "bukhari",
        "Sahih al-Bukhari",
        "bukhari",
        "samt-bukhari",
        "mhashim6-bukhari",
        "bukhari",
        sunnahCom = "bukhari"
    ),
    work(
        "muslim",
        "Sahih Muslim",
        "muslim",
        "samt-muslim",
        "mhashim6-muslim",
        "muslim",
        sunnahCom = "muslim"
    ),
    work(
        "sunan-nasai",
        "Sunan an-Nasa'i",
        "sunan-nasai",
        "samt-nasai",
        "mhashim6-nasai",
        "nasai",
        sunnahCom = "nasai"
    ),
    work(
        "abu-dawood",
        "Sunan Abu Dawud",
        "abu-dawood",
        "samt-abudawud",
        "mhashim6-abu-dawud",
        "abudawud",
        sunnahCom = "abudawud"
    ),
    work(
        "tirmidhi",
        "Jami` at-Tirmidhi",
        "tirmidhi",
        "samt-tirmidhi",
        "mhashim6-tirmidhi",
        "tirmidhi",
        sunnahCom = "tirmidhi"
    ),
    work(
        "ibn-majah",
        "Sunan Ibn Majah",
        "ibn-majah",
        "samt-ibnmajah",
        "mhashim6-ibn-majah",
        "ibnmajah",
        sunnahCom = "ibnmajah"
    ),
    work(
        "muwatta-malik",
        "Muwatta Malik",
        samt = "samt-muwatta-malik",
        mhashim = "mhashim6-muwatta",
        fawaz = "malik",
        sunnahCom = "malik"
    ),
    work("darimi", "Sunan al-Darimi", samt = "samt-darimi", mhashim = "mhashim6-darimi"),
    work(
        "musnad-ahmad",
        "Musnad Ahmad",
        samt = "samt-ahmad",
        mhashim = "mhashim6-musnad-ahmad",
        sunnahCom = "ahmad"
    ),
    work(
        "fawaz-ara-dehlawi",
        "Forty Hadith of Shah Waliullah Dehlawi",
        fawaz = "dehlawi",
        sunnahCom = "shahwaliullah40"
    ),
    work("fawaz-ara-nawawi", "Forty Hadith of an-Nawawi", fawaz = "nawawi", sunnahCom = "nawawi40"),
    work("fawaz-ara-qudsi", "Forty Hadith Qudsi", fawaz = "qudsi"),
    work(
        "mishkat-al-masabih",
        "Mishkat al-Masabih",
        standard = "mishkat-al-masabih",
        sunnahCom = "mishkat"
    ),
    work("samt-adabmufrad", "Al-Adab al-Mufrad", samt = "samt-adabmufrad", sunnahCom = "adab"),
    // The remaining provider titles are exact standalone works. In particular,
    // the aggregate forty and generic qudsi anthology do not alias other forty collections.
    work("sunnah-com-riyadussalihin", "Riyad as-Salihin", sunnahCom = "riyadussalihin"),
    work("sunnah-com-shamail", "Ash-Shama'il al-Muhammadiyah", sunnahCom = "shamail"),
    work("sunnah-com-bulugh", "Bulugh al-Maram", sunnahCom = "bulugh"),
    work("sunnah-com-forty", "Collections of Forty", sunnahCom = "forty"),
    work("sunnah-com-hisn", "Hisn al-Muslim", sunnahCom = "hisn"),
    work(
        "sunnah-com-virtues",
        "Special Virtues of the Qur'an's Chapters and Verses",
        sunnahCom = "virtues"
    ),
    work("sunnah-com-thulathiyyat", "Three-Narrator Ahadith", sunnahCom = "thulathiyyat"),
    work("sunnah-com-qudsi40", "Forty Hadith Qudsi", sunnahCom = "qudsi40")
)

private val workByEdition = buildMap {
    for (work in verifiedWorks) {
        for (edition in work.editions.keys) check(put(edition, work) == null)
    }
}

// BEGIN collection display titles (generated; scripts/content/collection_titles.py)
internal fun collectionDisplayTitle(slug: String, original: String): String = when (slug) {
    "bukhari",
    "samt-bukhari",
    "mhashim6-bukhari",
    "fawaz-ara-bukhari",
    "fawaz-ara-bukhari1",
    "sunnah-com-bukhari" -> "Sahih al-Bukhari"
    "muslim",
    "sahih-muslim",
    "samt-muslim",
    "mhashim6-muslim",
    "fawaz-ara-muslim",
    "fawaz-ara-muslim1",
    "sunnah-com-muslim" -> "Sahih Muslim"
    "nasai",
    "sunan-nasai",
    "samt-nasai",
    "samt-sunan-nasai",
    "mhashim6-nasai",
    "fawaz-ara-nasai",
    "fawaz-ara-nasai1",
    "sunnah-com-nasai" -> "Sunan an-Nasa'i"
    "abudawud",
    "abu-dawood",
    "samt-abudawud",
    "samt-abu-dawood",
    "mhashim6-abu-dawud",
    "fawaz-ara-abudawud",
    "fawaz-ara-abudawud1",
    "sunnah-com-abudawud" -> "Sunan Abu Dawud"
    "tirmidhi",
    "samt-tirmidhi",
    "mhashim6-tirmidhi",
    "fawaz-ara-tirmidhi",
    "fawaz-ara-tirmidhi1",
    "sunnah-com-tirmidhi" -> "Jami` at-Tirmidhi"
    "ibnmajah",
    "ibn-majah",
    "samt-ibnmajah",
    "samt-ibn-majah",
    "mhashim6-ibn-majah",
    "fawaz-ara-ibnmajah",
    "fawaz-ara-ibnmajah1",
    "sunnah-com-ibnmajah" -> "Sunan Ibn Majah"
    "malik",
    "muwatta-malik",
    "samt-malik",
    "samt-muwatta-malik",
    "mhashim6-muwatta",
    "fawaz-ara-malik",
    "fawaz-ara-malik1",
    "sunnah-com-malik" -> "Muwatta Malik"
    "darimi", "samt-darimi", "mhashim6-darimi" -> "Sunan al-Darimi"
    "ahmad",
    "musnad-ahmad",
    "samt-ahmad",
    "mhashim6-musnad-ahmad",
    "sunnah-com-ahmad" -> "Musnad Ahmad"
    "fawaz-ara-dehlawi",
    "fawaz-ara-dehlawi1",
    "sunnah-com-shahwaliullah40" -> "Forty Hadith of Shah Waliullah Dehlawi"
    "nawawi40",
    "fawaz-ara-nawawi",
    "fawaz-ara-nawawi1",
    "sunnah-com-nawawi40" -> "Forty Hadith of an-Nawawi"
    "qudsi40", "fawaz-ara-qudsi", "fawaz-ara-qudsi1", "sunnah-com-qudsi40" -> "Forty Hadith Qudsi"
    "mishkat", "mishkat-al-masabih", "sunnah-com-mishkat" -> "Mishkat al-Masabih"
    "abdurrazzaq", "samt-abdurrazzaq" -> "Musannaf Abd al-Razzaq"
    "samt-abuyala" -> "Musnad Abu Ya'la"
    "adab", "samt-adabmufrad", "sunnah-com-adab" -> "Al-Adab al-Mufrad"
    "bayhaqi", "samt-bayhaqi" -> "Al-Sunan al-Kubra (al-Bayhaqi)"
    "samt-bazzar" -> "Musnad al-Bazzar"
    "daraqutni", "samt-daraqutni" -> "Sunan al-Daraqutni"
    "hakim", "samt-hakim" -> "Al-Mustadrak (al-Hakim)"
    "samt-humaydi" -> "Musnad al-Humaydi"
    "ibnabishayba", "samt-ibnabishaybah" -> "Musannaf Ibn Abi Shaybah"
    "ibnhibban", "samt-ibnhibban" -> "Sahih Ibn Hibban"
    "samt-ibnjarud" -> "Al-Muntaqa (Ibn al-Jarud)"
    "ibnkhuzayma", "samt-ibnkhuzaymah" -> "Sahih Ibn Khuzaymah"
    "nasaikubra", "samt-nasaikubra" -> "Al-Sunan al-Kubra (an-Nasa'i)"
    "samt-tabaraniawsat" -> "Al-Mu'jam al-Awsat (at-Tabarani)"
    "samt-tabaranikabir" -> "Al-Mu'jam al-Kabir (at-Tabarani)"
    "samt-tabaranisaghir" -> "Al-Mu'jam al-Saghir (at-Tabarani)"
    "samt-tahawi" -> "Sharh Ma'ani al-Athar (at-Tahawi)"
    "samt-tayalisi" -> "Musnad al-Tayalisi"
    "shamail", "sunnah-com-shamail" -> "Ash-Shama'il al-Muhammadiyah"
    "riyadussalihin", "riyadh-jaguar16-v1", "sunnah-com-riyadussalihin" -> "Riyad as-Salihin"
    "bulugh", "sunnah-com-bulugh" -> "Bulugh al-Maram"
    "forty", "sunnah-com-forty" -> "Collections of Forty"
    "hisn", "sunnah-com-hisn" -> "Hisn al-Muslim"
    "virtues", "sunnah-com-virtues" -> "Special Virtues of the Qur'an's Chapters and Verses"
    "hadeethenc", "hadeethenc-pilot" -> "Encyclopedia of Prophetic Hadiths"
    "rowad-nawawi-appendix" -> "Forty Hadith Appendix (Ibn Rajab)"
    "sunnah-com-thulathiyyat" -> "Three-Narrator Ahadith"
    else -> original
}
// END collection display titles

/** UI only: do not rewrite reference metadata or infer a printed number. */
internal fun collectionDisplayReference(slug: String, original: String, reference: String): String {
    val title = collectionDisplayTitle(slug, original)
    if (reference.isBlank()) return title
    if (title == original || original.isBlank()) return reference
    if (reference == original) return title
    val suffix =
        reference.takeIf { it.startsWith(original) }?.removePrefix(original) ?: return reference
    return if (suffix.startsWith(" · ") || suffix.startsWith(" – ") ||
        suffix.startsWith(": ") ||
        suffix.startsWith(" ") && suffix.drop(1).firstOrNull()?.isDigit() == true
    ) {
        title + suffix
    } else {
        reference
    }
}

internal fun libraryWorkIdentity(slug: String): String = workByEdition[slug]?.id ?: slug

internal fun readerCatalogRows(
    admitted: List<Pair<String, String>>,
    authoritativeCatalog: Boolean
): List<Pair<String, String>> {
    if (!authoritativeCatalog) return Collections.all + admitted
    val order = Collections.all.mapIndexed { i, row -> row.first to i }.toMap()
    return admitted.sortedBy { order[libraryWorkIdentity(it.first)] ?: Int.MAX_VALUE }
}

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
            title = work?.title ?: collectionDisplayTitle(firstSlug, firstName),
            editions = rowsInWork.map { (slug, name) ->
                LibraryEdition(slug, name, work?.editions?.get(slug))
            }.sortedBy { it.source?.ordinal }
        )
    }
