package com.hadithly.app.core.data

internal fun GuestBookmarkDraft.toRef() = HadithRef(
    hadithId = hadithId,
    collectionSlug = collectionSlug ?: Collections.slugForName(collectionName),
    collectionName = collectionName ?: "Saved hadith",
    volumeId = volumeId,
    hadithNumber = hadithNumber,
    arabicText = arabicText,
    englishText = englishText,
    referenceDisplay = referenceDisplay ?: "",
    provider = provider.takeIf { collectionSlug != null }
)

internal fun GuestFavoriteDraft.toRef() = HadithRef(
    hadithId = hadithId,
    collectionSlug = collectionSlug ?: Collections.slugForName(collectionName),
    collectionName = collectionName ?: "Saved hadith",
    volumeId = volumeId,
    hadithNumber = hadithNumber,
    arabicText = arabicText,
    englishText = englishText,
    referenceDisplay = referenceDisplay ?: "",
    provider = provider.takeIf { collectionSlug != null }
)

internal fun GuestNoteDraft.toRef() = HadithRef(
    hadithId = hadithId,
    collectionSlug = collectionSlug ?: Collections.slugForName(collectionName),
    collectionName = collectionName ?: "Saved hadith",
    volumeId = volumeId,
    hadithNumber = hadithNumber,
    arabicText = arabicText,
    englishText = englishText,
    referenceDisplay = referenceDisplay ?: "",
    provider = provider.takeIf { collectionSlug != null }
)

internal fun HadithRef.toBookmark(createdAt: Double) = GuestBookmarkDraft(
    hadithId,
    createdAt,
    collectionName,
    referenceDisplay,
    volumeId,
    hadithNumber,
    collectionSlug,
    arabicText,
    englishText,
    provider
)

internal fun HadithRef.toFavorite(createdAt: Double) = GuestFavoriteDraft(
    hadithId,
    createdAt,
    collectionName,
    referenceDisplay,
    volumeId,
    hadithNumber,
    collectionSlug,
    arabicText,
    englishText,
    provider
)

internal fun SyncHadithSummary.reference() = HadithRef(
    _id,
    collectionSlug,
    collectionName,
    volumeId,
    providerHadithId,
    arabicText,
    englishText,
    referenceDisplay,
    provider
)

val LibraryLocalSource.reference: HadithRef? get() = when (this) {
    is LibraryLocalSource.Account -> reference
    is LibraryLocalSource.Bookmark -> value.toRef()
    is LibraryLocalSource.Favorite -> value.toRef()
    is LibraryLocalSource.Note -> value.toRef()
    is LibraryLocalSource.Position -> value.let { HadithRef(it.hadithId, it.collectionSlug, it.collectionName, it.volumeId, it.hadithNumber, it.arabicText, it.englishText, it.referenceDisplay ?: "") }
    is LibraryLocalSource.Folder, is LibraryLocalSource.Membership -> null
}

class LibraryProjection(state: LibraryPartitionState, owner: LibrarySyncOwner, observed: LibrarySavedObservation) {
    val hasSavedBase = state.savedSnapshot != null
    val hasPositionsBase = state.positionsSnapshot != null
    val items: List<SavedItemEntry>
    val folders: List<SavedFolder>
    val progress: List<ProgressEntry>
    init {
        val byId = state.savedSnapshot?.items.orEmpty().associate { value -> value.hadithId to SavedItemEntry(value.hadithId, value.createdAt, value.updatedAt,
            value.bookmarkCreatedAt, value.favoriteCreatedAt, value.noteContent, value.folderId, value.hadith.reference(), value.noteCreatedAt, value.noteUpdatedAt) }.toMutableMap()
        val byFolder = state.savedSnapshot?.folders.orEmpty().associate { it._id to SavedFolder(it._id, it.name, it.createdAt) }.toMutableMap()
        val byCollection = state.positionsSnapshot?.rows.orEmpty().associate { row ->
            val target = row.readerTarget?.asReaderEntryPassage()
            val position = row.position
            val reference = row.hadith.reference().takeIf {
                target == null || target.isValid() &&
                    target.reference.anchor == position?.anchor &&
                    target.reference.collectionSlug == it.collectionSlug &&
                    target.reference.providerHadithId == it.hadithNumber
            }
            row.collectionSlug to
                ProgressEntry(row.collectionSlug, reference, position, row.updatedAt)
        }.toMutableMap()
        state.positionsSnapshot?.unavailableTargets.orEmpty().forEach { unavailable ->
            val position = unavailable.position
            val slug = position.anchor.collectionSlug
            if (position.updatedAt >= (byCollection[slug]?.updatedAt ?: -1.0)) {
                byCollection[slug] = ProgressEntry(slug, null, position, position.updatedAt)
            }
        }
        fun projectPosition(entry: ProgressEntry) {
            val current = byCollection[entry.collectionSlug]
            if (current?.isUnavailable == true && current.updatedAt >= entry.updatedAt) return
            byCollection[entry.collectionSlug] = entry
        }
        fun folderId(value: SyncFolderReference): String? = when (value) {
            SyncFolderReference.None -> null
            is SyncFolderReference.Server -> value.id
            is SyncFolderReference.Local -> state.folderMappings[value.key] ?: "local:${value.key}"
        }
        fun initial(id: String, change: LibraryLocalChange) = byId[id] ?: SavedItemEntry(id, change.operation.at, change.operation.at, hadith = change.source.reference)
        val removedBy = mutableMapOf<String, String>()
        fun hasSavedFacet(item: SavedItemEntry) = item.bookmarkCreatedAt != null || item.favoriteCreatedAt != null || item.noteContent != null
        val changes: List<Pair<LibraryLocalChange, SyncOutcome?>> = state.confirmed.map { it.change to it.outcome } + state.projectedFrozenChanges(owner, observed).map { it to null } + state.pending.map { it to null }
        for ((change, outcome) in changes) {
            val at = change.operation.at
            when (val command = change.operation.command) {
                is SyncCommand.BookmarkAdd -> initial(command.hadithId, change).let { byId[command.hadithId] = it.copy(bookmarkCreatedAt = minOf(it.bookmarkCreatedAt ?: command.createdAt, command.createdAt), updatedAt = maxOf(it.updatedAt, at)) }
                is SyncCommand.BookmarkRemove -> byId[command.hadithId]?.let { byId[command.hadithId] = it.copy(bookmarkCreatedAt = null, updatedAt = maxOf(it.updatedAt, at)); if (byId[command.hadithId]?.let(::hasSavedFacet) != true) removedBy.remove(command.hadithId) }
                is SyncCommand.FavoriteAdd -> initial(command.hadithId, change).let { byId[command.hadithId] = it.copy(favoriteCreatedAt = minOf(it.favoriteCreatedAt ?: command.createdAt, command.createdAt), updatedAt = maxOf(it.updatedAt, at)) }
                is SyncCommand.FavoriteRemove -> byId[command.hadithId]?.let { byId[command.hadithId] = it.copy(favoriteCreatedAt = null, updatedAt = maxOf(it.updatedAt, at)); if (byId[command.hadithId]?.let(::hasSavedFacet) != true) removedBy.remove(command.hadithId) }
                is SyncCommand.NotePut -> initial(command.hadithId, change).let { byId[command.hadithId] = it.copy(noteContent = command.content, noteCreatedAt = it.noteCreatedAt ?: command.createdAt, noteUpdatedAt = command.updatedAt, updatedAt = maxOf(it.updatedAt, command.updatedAt)) }
                is SyncCommand.NoteRemove -> byId[command.hadithId]?.let { byId[command.hadithId] = it.copy(noteContent = null, noteCreatedAt = null, noteUpdatedAt = null, updatedAt = maxOf(it.updatedAt, at)); if (byId[command.hadithId]?.let(::hasSavedFacet) != true) removedBy.remove(command.hadithId) }
                is SyncCommand.MembershipPut -> if (command.mode != "claim_if_unset" || outcome != null) {
                    byId[command.hadithId]?.let { byId[command.hadithId] = it.copy(folderId = folderId(command.folder), updatedAt = maxOf(it.updatedAt, at)) }
                    removedBy.remove(command.hadithId)
                }
                is SyncCommand.FolderCreate -> {
                    val id = state.folderMappings[command.key] ?: "local:${command.key}"
                    byFolder.putIfAbsent(id, SavedFolder(id, command.name, at))
                }
                is SyncCommand.FolderDelete -> folderId(command.folder)?.let { id ->
                    byFolder.remove(id)
                    for ((key, item) in byId.toMap()) if (item.folderId == id) { removedBy[key] = change.operation.id; byId[key] = item.copy(folderId = null, updatedAt = maxOf(item.updatedAt, at)) }
                }
                is SyncCommand.FolderRestore -> {
                    val id: String
                    val restored: List<String>
                    if (outcome is SyncOutcome.FolderRestored) { id = outcome.folderId; restored = outcome.restored }
                    else { id = byFolder.values.firstOrNull { it.name.lowercase(java.util.Locale.ROOT) == command.name.lowercase(java.util.Locale.ROOT) }?.id ?: state.folderMappings["restore:${command.deletionId}"] ?: "local:restore:${command.deletionId}"; restored = command.hadithIds }
                    byFolder.putIfAbsent(id, SavedFolder(id, command.name, at))
                    if (outcome == null && command.hadithIds.isEmpty()) {
                        for ((key, item) in byId.toMap()) if (removedBy[key] == command.deletionId && item.folderId == null && hasSavedFacet(item)) {
                            byId[key] = item.copy(folderId = id, updatedAt = maxOf(item.updatedAt, at)); removedBy.remove(key)
                        }
                    } else for (key in restored) byId[key]?.let { byId[key] = it.copy(folderId = id, updatedAt = maxOf(it.updatedAt, at)); removedBy.remove(key) }
                }
                is SyncCommand.FacetRestore -> {
                    val item = initial(command.hadithId, change)
                    byId[command.hadithId] = when (val value = command.value) {
                        is SyncCommandFacetRestoreValue.Bookmark -> item.copy(bookmarkCreatedAt = item.bookmarkCreatedAt ?: value.createdAt, updatedAt = maxOf(item.updatedAt, at))
                        is SyncCommandFacetRestoreValue.Favorite -> item.copy(favoriteCreatedAt = item.favoriteCreatedAt ?: value.createdAt, updatedAt = maxOf(item.updatedAt, at))
                        is SyncCommandFacetRestoreValue.Note -> item.copy(noteContent = value.content, noteCreatedAt = value.createdAt, noteUpdatedAt = at, updatedAt = maxOf(item.updatedAt, at))
                    }
                }
                is SyncCommand.PositionPut -> {
                    val position = command.position
                    projectPosition(
                        ProgressEntry(
                            position.anchor.collectionSlug,
                            change.source.reference,
                            position,
                            position.updatedAt
                        )
                    )
                }
                is SyncCommand.LegacyPositionPut -> change.source.reference?.let { source ->
                    val position = if (outcome is SyncOutcome.ResolvedPosition) outcome.position else (change.source as? LibraryLocalSource.Position)?.value?.readingPosition
                    projectPosition(
                        ProgressEntry(source.collectionSlug, source, position, command.updatedAt)
                    )
                }
            }
        }
        items = byId.values.filter { it.bookmarkCreatedAt != null || it.favoriteCreatedAt != null || it.noteContent != null }.sortedByDescending { it.sortDate }
        folders = byFolder.values.sortedBy { it.createdAt }
        progress = byCollection.values.sortedByDescending { it.updatedAt }
    }
}

private fun SyncPositionRowReaderTarget.asReaderEntryPassage(): ReaderEntryPassage =
    ReaderEntryPassage(
        canonicalId,
        ReaderEntryPassage.ProviderReference(
            reference.kind,
            when (reference.provider) {
                SyncPositionRowReaderTargetReferenceProvider.SUNNAH_NOW -> "sunnah_now"
                SyncPositionRowReaderTargetReferenceProvider.SUNNAH_COM -> "sunnah_com"
                SyncPositionRowReaderTargetReferenceProvider.LOCAL_DUMP -> "local_dump"
            },
            reference.collectionSlug,
            reference.providerHadithId
        )
    )
