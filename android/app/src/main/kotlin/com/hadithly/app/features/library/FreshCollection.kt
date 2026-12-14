package com.hadithly.app.features.library

import com.hadithly.app.HadithlyApplication
import com.hadithly.app.core.data.Collections
import com.hadithly.app.core.data.ProgressEntry
import com.hadithly.app.core.preferences.ReaderPreferences
import com.hadithly.app.core.preferences.UnifiedReadingProfile
import com.hadithly.app.core.session.currentLibrarySession
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive

internal suspend fun HadithlyApplication.freshCollection(
    slug: String,
    name: String
): LibraryEdition? {
    val original = LibraryEdition(slug, name)
    if (!offline.permitsLocalLayeredDiscovery) return original
    val work = libraryWorkIdentity(slug)
    val session = currentLibrarySession()
    val profile = preferences.readingProfile(work, session?.subject)
    val settings = preferences.preferences.value
    val language = settings.translationLocale
    val visible = profile.translationVisible ?: settings.translationVisible

    fun card() = libraryWorkCards(Collections.all + offline.curatedCollections())
        .firstOrNull { group -> group.editions.any { it.slug == slug } }

    fun current() = session == currentLibrarySession() &&
        settings == preferences.preferences.value &&
        profile == preferences.readingProfile(work, session?.subject)

    val initial = card() ?: return null
    val pinned = profile.referenceEdition ?: profile.sourceReferenceEdition?.takeIf {
        profile.preferredFor(language) != null
    }
    if (pinned != null) {
        initial.editions.firstOrNull { it.slug == pinned }?.let { return it }
        if (initial.mayHaveUnloadedEditions) offline.prepareLocalReadingCatalog()
        if (!current()) return null
        return card()?.editions?.firstOrNull { it.slug == pinned } ?: original
    }
    if (initial.editions.size == 1 && !initial.mayHaveUnloadedEditions) return original
    if (!visible || language == "ar") {
        if (!offline.layeredCatalogOffline) return original
        return initial.offlineFallback(original) {
            offline.layeredLibraryAvailability(it, "ar")?.availableOffline == true
        }
    }
    if (profile.preferredFor(language) != null) return original
    fun fallback(card: LibraryWorkCard): LibraryEdition {
        val choice = libraryFallback(card, profile, language, settings, library.progress.value) {
            offline.hasLayeredTranslation(it, language)
        }
        if (!offline.layeredCatalogOffline) return choice
        return card.offlineFallback(choice) {
            offline.layeredLibraryAvailability(it, "ar")?.availableOffline == true
        }
    }
    val preferred = fallback(initial)
    val installed = offline.layeredLibraryAvailability(preferred.slug, language)
    if (installed?.availableOffline == true && installed.translatedCount != null &&
        installed.translatedCount == installed.arabicCount
    ) {
        return preferred
    }
    if (initial.mayHaveUnloadedEditions) offline.prepareLocalReadingCatalog()
    currentCoroutineContext().ensureActive()
    if (!current()) return null
    val group = card() ?: return null
    val coverage = offline.localReadingCoverage(group.editions.map { it.slug }, language)
    currentCoroutineContext().ensureActive()
    if (!current()) return null
    val live = card() ?: return null
    return live.freshEdition(fallback(live), coverage::get)
}

internal fun HadithlyApplication.libraryFallback(
    work: LibraryWorkCard,
    profile: UnifiedReadingProfile,
    language: String,
    readerPreferences: ReaderPreferences,
    progress: List<ProgressEntry>,
    downloaded: (String) -> Boolean
): LibraryEdition {
    val recent = progress.asSequence().filter { entry ->
        entry.hadith != null && entry.position != null &&
            work.editions.any { it.slug == entry.collectionSlug }
    }.maxByOrNull { it.updatedAt }
    val arabic = profile.arabicVisible ?: readerPreferences.arabicVisible
    val matchesGlobal = language == readerPreferences.translationLocale &&
        readerPreferences.translationVisible && arabic == readerPreferences.arabicVisible
    val standardMatches = matchesGlobal || offline.isLayeredCollection(work.tag)
    val offlineBase = if (offline.layeredCatalogOffline) {
        work.editions.firstOrNull {
            offline.layeredLibraryAvailability(it.slug, "ar")?.availableOffline == true
        }?.slug
    } else {
        null
    }
    return work.readingEdition(
        language,
        profile.referenceEdition,
        recent?.collectionSlug,
        standardMatches,
        offlineBase,
        downloaded
    )
}
