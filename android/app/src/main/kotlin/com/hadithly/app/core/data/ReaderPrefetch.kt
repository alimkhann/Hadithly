package com.hadithly.app.core.data

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

object ReaderPrefetch {

    sealed interface EntryFetch {
        data class Outline(val collectionSlug: String) : EntryFetch
        data class FirstPage(val collectionSlug: String, val volumeId: String) : EntryFetch
    }

    fun entryPlan(progress: List<ProgressEntry>): List<EntryFetch> {
        val target = progress.filter { it.hadith != null }.maxByOrNull { it.updatedAt }
            ?: return emptyList()
        return buildList {
            add(EntryFetch.Outline(target.collectionSlug))
            target.hadith?.volumeId?.takeIf { it.isNotBlank() }?.let { volumeId ->
                add(EntryFetch.FirstPage(target.collectionSlug, volumeId))
            }
        }
    }

    fun adjacentVolumeIds(volumes: List<OutlineVolume>, selectedId: String?): List<String> {
        if (selectedId == null) return emptyList()
        val index = volumes.indexOfFirst { it.volumeId == selectedId }
        if (index < 0) return emptyList()
        return buildList {
            volumes.getOrNull(index - 1)?.let { add(it.volumeId) }
            volumes.getOrNull(index + 1)?.let { add(it.volumeId) }
        }
    }

    suspend fun warmEntryCache(
        repository: ConvexRepository,
        progress: List<ProgressEntry>,
        pages: ReaderPageContentStore? = null,
    ) = withContext(Dispatchers.IO) {
        val context = pages?.contextVersion()
        executePlan(
            plan = entryPlan(progress),
            fetchOutline = { slug -> repository.getCollectionOutline(slug) },
            fetchPage = { slug, volumeId ->
                if (pages != null) pages.load(ReaderPageContentStore.Request(slug, volumeId, 0), expectedVersion = context)
                else repository.getReaderPage(slug, volumeId, 0)
            },
        )
    }

    suspend fun executePlan(
        plan: List<EntryFetch>,
        fetchOutline: suspend (String) -> Unit,
        fetchPage: suspend (String, String) -> Unit,
    ) {
        for (fetch in plan) {
            runCatching {
                when (fetch) {
                    is EntryFetch.Outline -> fetchOutline(fetch.collectionSlug)
                    is EntryFetch.FirstPage -> fetchPage(fetch.collectionSlug, fetch.volumeId)
                }
            }
        }
    }

    suspend fun warmAdjacentVolumes(
        repository: ConvexRepository,
        collectionSlug: String,
        volumes: List<OutlineVolume>,
        selectedId: String?,
    ) = withContext(Dispatchers.IO) {
        for (volumeId in adjacentVolumeIds(volumes, selectedId)) {
            runCatching { repository.getReaderPage(collectionSlug, volumeId, 0) }
        }
    }
}
