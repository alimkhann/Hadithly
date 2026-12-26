package com.hadithly.app.features.library

import com.hadithly.app.HadithlyApplication
import com.hadithly.app.core.data.ProgressEntry
import com.hadithly.app.core.preferences.ReaderPreferences
import com.hadithly.app.core.preferences.UnifiedReadingProfile
import com.hadithly.app.core.session.currentLibrarySession
import com.hadithly.app.features.reader.matchesReaderDisplay
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive

internal suspend fun HadithlyApplication.freshCollection(
    slug: String,
    name: String
): LibraryEdition? {
    val original = LibraryEdition(slug, name)
    fun rows() =
        readerCatalogRows(offline.curatedCollections(), offline.usesAuthoritativeReaderCatalog)
    if (!offline.permitsLocalLayeredDiscovery) {
        return original.takeIf {
            !offline.usesAuthoritativeReaderCatalog ||
                rows().any { row -> row.first == slug }
        }
    }
    val work = libraryWorkIdentity(slug)
    val session = currentLibrarySession()
    val profile = preferences.readingProfile(work, session?.subject)
    val settings = preferences.preferences.value
    val language = settings.translationLocale
    val visible = profile.translationVisible ?: settings.translationVisible

    fun card() = libraryWorkCards(rows())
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
        if (initial.mayHaveUnloadedEditions(
                offline.layeredCatalogIncomplete
            )
        ) {
            offline.prepareLocalReadingCatalog()
        }
        if (!current()) return null
        return card()?.editions?.firstOrNull { it.slug == pinned }
    }
    val guest = guestContinue.recentEntries.value.firstNotNullOfOrNull { entry ->
        guestContinue.targetFor(entry)?.takeIf { it.collectionId == slug }
    }
    val hasGuestReceipt = guest?.takeIf { it.collectionId == slug }
        ?.matchesReaderDisplay(language, profile.forReference(slug), settings) == true
    if (hasGuestReceipt) {
        initial.editions.firstOrNull { it.slug == slug }?.let { return it }
    }
    recentEdition(initial, library.progress.value)?.let { return it }
    if (initial.editions.size == 1 &&
        !initial.mayHaveUnloadedEditions(offline.layeredCatalogIncomplete)
    ) {
        return original
    }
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
    if (initial.mayHaveUnloadedEditions(
            offline.layeredCatalogIncomplete
        )
    ) {
        offline.prepareLocalReadingCatalog()
    }
    currentCoroutineContext().ensureActive()
    if (!current()) return null
    val group = card() ?: return null
    recentEdition(group, library.progress.value)?.let { return it }
    val coverage = offline.localReadingCoverage(group.editions.map { it.slug }, language)
    currentCoroutineContext().ensureActive()
    if (!current()) return null
    val live = card() ?: return null
    return recentEdition(live, library.progress.value)
        ?: live.freshEdition(fallback(live), coverage::get)
}

internal fun recentEdition(work: LibraryWorkCard, entries: List<ProgressEntry>): LibraryEdition? {
    val choices = work.editions.associateBy(LibraryEdition::slug)
    return entries.filter { entry ->
        entry.hadith?.collectionSlug == entry.collectionSlug &&
            entry.position?.anchor?.collectionSlug == entry.collectionSlug &&
            entry.collectionSlug in choices
    }.maxByOrNull(ProgressEntry::updatedAt)?.collectionSlug?.let(choices::get)
}

internal fun HadithlyApplication.libraryFallback(
    work: LibraryWorkCard,
    profile: UnifiedReadingProfile,
    language: String,
    readerPreferences: ReaderPreferences,
    progress: List<ProgressEntry>,
    downloaded: (String) -> Boolean
): LibraryEdition {
    val recent = recentEdition(work, progress)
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
        recent?.slug,
        standardMatches,
        offlineBase,
        downloaded
    )
}
