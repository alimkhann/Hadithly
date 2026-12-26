package com.hadithly.app.features.library

import com.hadithly.app.HadithlyApplication
import com.hadithly.app.core.data.ProgressEntry
import com.hadithly.app.core.preferences.ReaderPreferences
import com.hadithly.app.core.preferences.UnifiedReadingProfile
import com.hadithly.app.core.session.currentLibrarySession
import com.hadithly.app.features.reader.ReaderOpenTarget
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
    val work = libraryWorkIdentity(slug)
    val session = currentLibrarySession()
    val owner = library.actionScope
    if (!library.isActionCurrent(owner)) return null
    val profile = preferences.readingProfile(work, session?.subject)
    val settings = preferences.preferences.value
    val language = settings.translationLocale
    val visible = profile.translationVisible ?: settings.translationVisible

    fun card() = libraryWorkCards(rows())
        .firstOrNull { group -> group.tag == work }

    fun current() = library.isActionCurrent(owner) && session == currentLibrarySession() &&
        settings == preferences.preferences.value &&
        profile == preferences.readingProfile(work, session?.subject)

    val pinned = profile.pinnedReference(language)
    val initial = card() ?: return original.takeIf {
        pinned == null && !offline.usesAuthoritativeReaderCatalog
    }
    if (pinned != null) {
        initial.editions.firstOrNull { it.slug == pinned }?.let { return it }
        if (initial.mayHaveUnloadedEditions(
                offline.layeredCatalogIncomplete
            )
        ) {
            offline.discoverSettingsSources()
        }
        if (!current()) return null
        return card()?.editions?.firstOrNull { it.slug == pinned }
    }
    val guest = guestContinue.recentEntries.value.firstNotNullOfOrNull { entry ->
        guestContinue.targetFor(entry)?.takeIf { it.collectionId == slug }
    }
    val hasGuestReceipt = guest?.takeIf { it.collectionId == slug }
        ?.matchesReaderDisplay(language, profile.forReference(slug), settings) == true
    if (hasGuestReceipt || library.progress.value.any {
            it.collectionSlug == slug && ReaderOpenTarget.hasExactLibraryProgress(it)
        }
    ) {
        initial.editions.firstOrNull { it.slug == slug }?.let { return it }
    }
    if (initial.editions.size == 1 &&
        !initial.mayHaveUnloadedEditions(offline.layeredCatalogIncomplete)
    ) {
        return initial.editions.single()
    }
    val initialEdition = initial.editions.firstOrNull { it.slug == slug } ?: initial.defaultEdition
    if (!visible || language == "ar") {
        if (!offline.layeredCatalogOffline) return initialEdition
        return initial.offlineFallback(initialEdition) {
            offline.layeredLibraryAvailability(it, "ar")?.availableOffline == true
        }
    }
    if (profile.preferredFor(language) != null) return initialEdition
    fun fallback(card: LibraryWorkCard): LibraryEdition {
        val choice = libraryFallback(card, profile, language, settings, library.progress.value) {
            offline.hasLayeredTranslation(it, language)
        }
        if (!offline.layeredCatalogOffline) return choice
        return card.offlineFallback(choice) {
            offline.layeredLibraryAvailability(it, "ar")?.availableOffline == true
        }
    }
    if (initial.mayHaveUnloadedEditions(
            offline.layeredCatalogIncomplete
        )
    ) {
        offline.discoverSettingsSources()
    }
    currentCoroutineContext().ensureActive()
    if (!current()) return null
    val group = card() ?: return null
    val preferred = fallback(group)
    if (library.progress.value.any {
            it.collectionSlug == preferred.slug && ReaderOpenTarget.hasExactLibraryProgress(it)
        }
    ) {
        return preferred
    }
    val coverage = offline.localReadingCoverage(
        listOf(preferred.slug) + group.editions.map { it.slug }.filterNot { it == preferred.slug },
        language
    )
    currentCoroutineContext().ensureActive()
    if (!current()) return null
    val live = card() ?: return null
    val currentPreferred = fallback(live)
    if (library.progress.value.any {
            it.collectionSlug == currentPreferred.slug &&
                ReaderOpenTarget.hasExactLibraryProgress(it)
        }
    ) {
        return currentPreferred
    }
    return live.freshEdition(currentPreferred, coverage::get)
}

internal fun UnifiedReadingProfile.pinnedReference(language: String): String? =
    referenceEdition ?: sourceReferenceEdition?.takeIf { preferredFor(language) != null }

internal fun recentEdition(work: LibraryWorkCard, entries: List<ProgressEntry>): LibraryEdition? {
    val choices = work.editions.associateBy(LibraryEdition::slug)
    return entries.filter { entry ->
        ReaderOpenTarget.hasExactLibraryProgress(entry) && entry.collectionSlug in choices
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
        profile.pinnedReference(language),
        recent?.slug,
        standardMatches,
        offlineBase,
        downloaded
    )
}
