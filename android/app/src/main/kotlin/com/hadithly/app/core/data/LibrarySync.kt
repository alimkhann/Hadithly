package com.hadithly.app.core.data

import java.util.UUID
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.withContext
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json

@Serializable
data class LibrarySyncOwner(
    val key: String,
    val subject: String,
    val namespace: String = "fixture"
) {
    val storageKey: String get() = "$namespace|$key"
    val recentReadingKey: String get() = "account|$storageKey"
}

@Serializable
sealed interface LibraryLocalSource {
    @Serializable data class Bookmark(val value: GuestBookmarkDraft) : LibraryLocalSource
    @Serializable data class Favorite(val value: GuestFavoriteDraft) : LibraryLocalSource
    @Serializable data class Note(val value: GuestNoteDraft) : LibraryLocalSource
    @Serializable data class Folder(val value: GuestSavedFolderDraft) : LibraryLocalSource
    @Serializable data class Membership(val value: GuestSavedMembership) : LibraryLocalSource
    @Serializable data class Position(val value: GuestReadingProgressDraft) : LibraryLocalSource
    @Serializable data class Account(val reference: HadithRef?) : LibraryLocalSource
}

@Serializable
data class LibraryLocalChange(val operation: SyncOperation, val source: LibraryLocalSource) {
    constructor(command: SyncCommand, at: Double, source: LibraryLocalSource) : this(
        SyncOperation(UUID.randomUUID().toString(), UUID.randomUUID().toString(), at, command), source,
    )
}

@Serializable
data class LibraryFrozenBatch(val batch: SyncBatch, val changes: List<LibraryLocalChange>)

@Serializable
sealed interface LibraryRecovery {
    @Serializable data class Invalid(val source: LibraryLocalSource) : LibraryRecovery
    @Serializable data class Server(val change: LibraryLocalChange, val outcome: SyncOutcome) : LibraryRecovery
    @Serializable data class Historical(val change: LibraryLocalChange) : LibraryRecovery
    @Serializable data class Rejected(val change: LibraryLocalChange) : LibraryRecovery
    @Serializable data class Outcome(val authority: LibraryOutcomeAuthority, val checkpoint: LibraryOutcomeCheckpoint, val original: LibraryLocalChange?) : LibraryRecovery
}

@Serializable
data class LibraryRecentReceipt(val receipt: SyncReceipt, val expiresAt: Double)

@Serializable
data class LibrarySyncPartition(val ownerKey: String, val subject: String, val state: LibraryPartitionState)

object LibrarySyncAdmission {
    fun accepts(frozen: LibraryFrozenBatch, now: Double = System.currentTimeMillis().toDouble()): Boolean {
        if (!accepts(frozen.batch, now) || frozen.changes.map { it.operation } != frozen.batch.operations) return false
        return frozen.changes.all { change ->
            val source = change.source
            val command = change.operation.command
            source !is LibraryLocalSource.Membership || source.value.updatedAt != null || command !is SyncCommand.MembershipPut || command.mode == "claim_if_unset"
        }
    }

    fun accepts(batch: SyncBatch, now: Double = System.currentTimeMillis().toDouble()): Boolean {
        fun identifier(value: String) = value.matches(Regex("^[A-Za-z0-9][A-Za-z0-9_.:-]{0,127}$"))
        if (!identifier(batch.id) || batch.operations.isEmpty() || batch.operations.size > LibrarySyncLimits.operations ||
            batch.operations.map { it.id }.distinct().size != batch.operations.size || Json.encodeToString(batch).toByteArray(Charsets.UTF_8).size > LibrarySyncLimits.bytes) return false
        if (batch.operations.count { it.command is SyncCommand.FolderDelete || it.command is SyncCommand.FolderRestore } > LibrarySyncLimits.fanoutOperations) return false
        return batch.operations.all { identifier(it.id) && identifier(it.revision) && accepts(it.command, it.at, now) }
    }

    fun accepts(command: SyncCommand, at: Double, now: Double = System.currentTimeMillis().toDouble()): Boolean {
        fun time(value: Double) = value.isFinite() && value >= 0 && value <= now + 300_000
        fun target(value: String) = value.isNotEmpty() && value.length <= 128
        fun key(value: String) = value.matches(Regex("^[A-Za-z0-9][A-Za-z0-9_.:-]{0,127}$"))
        fun note(value: String) = value.isNotEmpty() && value.toByteArray(Charsets.UTF_8).size <= LibrarySyncLimits.noteBytes
        fun folder(value: SyncFolderReference) = when (value) { SyncFolderReference.None -> true; is SyncFolderReference.Server -> target(value.id); is SyncFolderReference.Local -> key(value.key) }
        if (!time(at)) return false
        return when (command) {
            is SyncCommand.BookmarkAdd -> target(command.hadithId) && time(command.createdAt)
            is SyncCommand.FavoriteAdd -> target(command.hadithId) && time(command.createdAt)
            is SyncCommand.BookmarkRemove -> target(command.hadithId)
            is SyncCommand.FavoriteRemove -> target(command.hadithId)
            is SyncCommand.NotePut -> target(command.hadithId) && note(command.content) && time(command.createdAt) && time(command.updatedAt)
            is SyncCommand.NoteRemove -> target(command.hadithId)
            is SyncCommand.FolderCreate -> key(command.key) && GuestMergePlanner.isValidFolderName(command.name)
            is SyncCommand.FolderDelete -> command.folder != SyncFolderReference.None && folder(command.folder)
            is SyncCommand.MembershipPut -> target(command.hadithId) && folder(command.folder) &&
                (command.mode == null || command.mode == "claim_if_unset" && command.folder != SyncFolderReference.None)
            is SyncCommand.PositionPut -> time(command.position.updatedAt)
            is SyncCommand.LegacyPositionPut -> target(command.hadithId) && time(command.updatedAt)
            is SyncCommand.FacetRestore -> target(command.hadithId) && key(command.deletionId) && when (val value = command.value) {
                is SyncCommandFacetRestoreValue.Bookmark -> time(value.createdAt)
                is SyncCommandFacetRestoreValue.Favorite -> time(value.createdAt)
                is SyncCommandFacetRestoreValue.Note -> note(value.content) && time(value.createdAt) && time(value.updatedAt)
            }
            is SyncCommand.FolderRestore -> key(command.deletionId) && GuestMergePlanner.isValidFolderName(command.name) && command.hadithIds.size <= 500 && command.hadithIds.distinct().size == command.hadithIds.size && command.hadithIds.all(::target)
        }
    }
}

@Serializable
data class LibraryConfirmedChange(val change: LibraryLocalChange, val outcome: SyncOutcome, val version: Double)

val SyncCommand.isPositionChange: Boolean get() = this is SyncCommand.PositionPut || this is SyncCommand.LegacyPositionPut

val SyncOutstanding.committedValue: SyncCommitted? get() = when (this) { is SyncOutstanding.Committed -> committed; is SyncOutstanding.Pending -> null }
val SyncOutstanding.pendingValue: SyncPending? get() = when (this) { is SyncOutstanding.Pending -> pending; is SyncOutstanding.Committed -> null }
fun SyncPending.matches(other: SyncPending) = clientKey == other.clientKey && sequence == other.sequence && batchId == other.batchId && digest == other.digest && intentDigest == other.intentDigest && manifestId == other.manifestId && generation == other.generation

enum class LibraryOutcomeSettlement { Collecting, AwaitingSaved, ProofUnavailable, Settled }

@Serializable
data class LibraryPartitionState(
    var pending: List<LibraryLocalChange> = emptyList(),
    var frozen: LibraryFrozenBatch? = null,
    var recovery: List<LibraryRecovery> = emptyList(),
    var recent: List<LibraryRecentReceipt> = emptyList(),
    val clientKey: String = UUID.randomUUID().toString(),
    var nextSequence: Double = 1.0,
    var acknowledgement: SyncAcknowledgement? = null,
    var waiting: SyncPending? = null,
    var collectingOutcome: LibraryPendingOutcome? = null,
    var manifestAckLink: LibraryOutcomeAuthority? = null,
    var outcomeRetentionCursor: String? = null,
    var confirmed: List<LibraryConfirmedChange> = emptyList(),
    var folderMappings: Map<String, String> = emptyMap(),
    var savedSnapshot: SyncSavedSnapshot? = null,
    var positionsSnapshot: SyncPositionsSnapshot? = null,
) {
    fun append(source: LibraryLocalSource, command: SyncCommand?, at: Double) {
        if (command == null || !LibrarySyncAdmission.accepts(command, at)) recovery = recovery + LibraryRecovery.Invalid(source)
        else pending = pending + LibraryLocalChange(command, at, source)
    }
    fun freeze(): SyncFrame? {
        if (acknowledgement != null || waiting != null || collectingOutcome != null || manifestAckLink != null) throw LibrarySyncFailure.InvalidReceipt
        frozen?.let {
            if (it.changes.map { change -> change.operation } != it.batch.operations) throw LibrarySyncFailure.InvalidReceipt
            return SyncFrame(clientKey, nextSequence, it.batch)
        }
        if (pending.isEmpty()) return null
        val id = UUID.randomUUID().toString()
        val selected = mutableListOf<LibraryLocalChange>()
        var inspected = 0
        while (pending.isNotEmpty() && inspected < LibrarySyncLimits.operations) {
            inspected++
            val change = pending.first()
            if (!LibrarySyncAdmission.accepts(change.operation.command, change.operation.at)) {
                recovery = recovery + LibraryRecovery.Rejected(change); pending = pending.drop(1); continue
            }
            val extra = when (change.operation.command) { is SyncCommand.FolderDelete, is SyncCommand.FolderRestore -> 1; else -> 0 }
            if (extra > 0 && selected.isNotEmpty()) break
            val candidate = SyncBatch(id, (selected + change).map { it.operation })
            if (Json.encodeToString(candidate).toByteArray(Charsets.UTF_8).size > LibrarySyncLimits.bytes) {
                if (selected.isEmpty()) { recovery = recovery + LibraryRecovery.Rejected(change); pending = pending.drop(1); continue }
                break
            }
            selected.add(change); pending = pending.drop(1)
            if (extra > 0) break
        }
        if (selected.isEmpty()) return null
        val batch = SyncBatch(id, selected.map { it.operation })
        frozen = LibraryFrozenBatch(batch, selected)
        return SyncFrame(clientKey, nextSequence, batch)
    }
    private fun settleReceipts(reply: SyncReply, now: Double) {
        val captured = frozen ?: throw LibrarySyncFailure.InvalidReceipt
        if (captured.batch.id != reply.batchId || reply.receipts.size != captured.changes.size) throw LibrarySyncFailure.InvalidReceipt
        val byId = captured.changes.associateBy { it.operation.id }.toMutableMap()
        val stagedRecovery = mutableListOf<LibraryRecovery>()
        val stagedRecent = mutableListOf<LibraryRecentReceipt>()
        for (receipt in reply.receipts) {
            val change = byId.remove(receipt.id) ?: throw LibrarySyncFailure.InvalidReceipt
            if (change.operation.revision != receipt.revision) throw LibrarySyncFailure.InvalidReceipt
            when (receipt.outcome) {
                SyncOutcome.BatchRequiresSplit, is SyncOutcome.FolderDeletedManifest, is SyncOutcome.FolderRestoredManifest -> throw LibrarySyncFailure.InvalidReceipt
                SyncOutcome.Preserved, is SyncOutcome.Folder, is SyncOutcome.FolderDeleted -> Unit
                is SyncOutcome.FolderRestored -> if (receipt.outcome.superseded.isNotEmpty() || receipt.outcome.missing.isNotEmpty()) stagedRecovery.add(LibraryRecovery.Server(change, receipt.outcome))
                is SyncOutcome.Superseded, is SyncOutcome.Unresolved, is SyncOutcome.ResolvedPosition -> stagedRecovery.add(LibraryRecovery.Server(change, receipt.outcome))
            }
            when (change.operation.command) {
                is SyncCommand.BookmarkRemove, is SyncCommand.FavoriteRemove, is SyncCommand.NoteRemove, is SyncCommand.FolderDelete -> {
                    val expiry = change.operation.at + 5_000
                    if (expiry > now) stagedRecent.add(LibraryRecentReceipt(receipt, expiry))
                }
                else -> Unit
            }
        }
        if (byId.isNotEmpty()) throw LibrarySyncFailure.InvalidReceipt
        recovery = recovery + stagedRecovery
        recent = recent.filter { it.expiresAt > now } + stagedRecent
        frozen = null
        nextSequence++
    }
    fun projectedFrozenChanges(owner: LibrarySyncOwner, observed: LibrarySavedObservation): List<LibraryLocalChange> {
        val version = observed.versionFor(owner)
        val collection = collectingOutcome ?: return frozen?.changes.orEmpty()
        return frozen?.changes.orEmpty().filter { it.operation.command is SyncCommand.FolderDelete && (version ?: -1.0) < collection.committed.revision.saved }
    }
    fun pruneConfirmed(owner: LibrarySyncOwner, observed: LibrarySavedObservation) {
        val savedVersion = observed.versionFor(owner)
        confirmed = confirmed.filter { value ->
            val version = if (value.change.operation.command.isPositionChange) positionsSnapshot?.version else savedVersion
            (version ?: -1.0) < value.version
        }
    }
    fun settleCollectedOutcome(expected: LibraryPendingOutcome, binding: LibraryOutcomeBinding, checkpoint: LibraryOutcomeCheckpoint, observed: LibrarySavedObservation, now: Double): LibraryOutcomeSettlement {
        val committed = expected.committed; val proof = LibraryManifestProof(committed)
        val ack = SyncAcknowledgement(committed.clientKey, committed.sequence, committed.reply.batchId, committed.digest)
        if (binding.committed != committed || binding.owner.key != committed.reply.ownerKey || clientKey != committed.clientKey) throw LibrarySyncFailure.InvalidReceipt
        if (collectingOutcome == null && acknowledgement == ack && nextSequence == committed.sequence + 1) return LibraryOutcomeSettlement.Settled
        if (collectingOutcome != expected || acknowledgement != null || waiting != null || nextSequence != committed.sequence || !checkpoint.counts.valid || !checkpoint.counts.fits(binding.expected)) throw LibrarySyncFailure.InvalidReceipt
        val original = when (val origin = expected.origin) {
            is LibraryOutcomeOrigin.Matched -> {
                validateMatchedOutcome(committed)
                val source = frozen ?: throw LibrarySyncFailure.InvalidReceipt
                if (source.batch.intentDigest() != origin.intentDigest) throw LibrarySyncFailure.InvalidReceipt
                source.changes.single()
            }
            LibraryOutcomeOrigin.Historical -> { if (frozen != null) throw LibrarySyncFailure.InvalidReceipt; null }
        }
        val unavailable = when (val status = checkpoint.status) {
            LibraryOutcomeStatus.Collecting, is LibraryOutcomeStatus.Verifying -> return LibraryOutcomeSettlement.Collecting
            is LibraryOutcomeStatus.Unavailable -> {
                if (status.reason == SyncOutcomePageUnavailableReason.PROOF_UNAVAILABLE) return LibraryOutcomeSettlement.ProofUnavailable
                true
            }
            LibraryOutcomeStatus.Complete -> { if (checkpoint.counts != binding.expected) throw LibrarySyncFailure.InvalidReceipt; false }
        }
        val version = observed.versionFor(binding.owner) ?: return LibraryOutcomeSettlement.AwaitingSaved
        if (version < committed.revision.saved) return LibraryOutcomeSettlement.AwaitingSaved
        val restore = original?.operation?.command as? SyncCommand.FolderRestore
        val restored = proof.receipt.outcome as? SyncOutcome.FolderRestoredManifest
        val mapping = if (restore != null && restored != null) "restore:${restore.deletionId}" to restored.folderId else null
        if (mapping != null && folderMappings[mapping.first] != null && folderMappings[mapping.first] != mapping.second) throw LibrarySyncFailure.InvalidReceipt
        val entry = LibraryRecovery.Outcome(binding.authority, checkpoint, original)
        if (original == null || unavailable || binding.expected.superseded > 0 || binding.expected.missing > 0) {
            val existing = recovery.filterIsInstance<LibraryRecovery.Outcome>().filter { LibraryOutcomeBinding(it.authority.owner, it.authority.committed).key == binding.key }
            if (existing.isNotEmpty() && existing != listOf(entry)) throw LibrarySyncFailure.InvalidReceipt
            if (existing.isEmpty()) recovery = recovery + entry
        }
        if (mapping != null) folderMappings = folderMappings + mapping
        recent = recent.filter { it.expiresAt > now }
        if (original?.operation?.command is SyncCommand.FolderDelete) {
            val deadline = original.operation.at + 5_000
            if (deadline > now) recent = recent + LibraryRecentReceipt(proof.receipt, deadline)
        }
        manifestAckLink = if (original != null && !unavailable && binding.expected.superseded == 0L && binding.expected.missing == 0L) binding.authority else null
        frozen = null; collectingOutcome = null
        nextSequence++; acknowledgement = ack
        return LibraryOutcomeSettlement.Settled
    }

    fun retainsOutcome(binding: LibraryOutcomeBinding, now: Double): Boolean {
        val target = binding.request.receiptId
        fun folderReferences(folder: SyncFolderReference): Boolean {
            val local = folder as? SyncFolderReference.Local ?: return false
            if (binding.request.phase == SyncOutcomePageRequestPhase.DELETE) return local.key == "restore:$target"
            val restored = binding.committed.reply.receipts.firstOrNull()?.outcome as? SyncOutcome.FolderRestoredManifest ?: return false
            return folderMappings[local.key] == restored.folderId
        }
        fun references(change: LibraryLocalChange): Boolean {
            if (change.operation.id == target) return true
            return when (val command = change.operation.command) {
                is SyncCommand.FolderRestore -> command.deletionId == target
                is SyncCommand.MembershipPut -> folderReferences(command.folder)
                is SyncCommand.FolderDelete -> folderReferences(command.folder)
                is SyncCommand.BookmarkAdd, is SyncCommand.BookmarkRemove, is SyncCommand.FavoriteAdd, is SyncCommand.FavoriteRemove,
                is SyncCommand.NotePut, is SyncCommand.NoteRemove, is SyncCommand.FolderCreate, is SyncCommand.PositionPut,
                is SyncCommand.LegacyPositionPut, is SyncCommand.FacetRestore -> false
            }
        }
        if (manifestAckLink?.let { LibraryOutcomeBinding(it.owner, it.committed).key } == binding.key) return true
        if (collectingOutcome?.let { runCatching { LibraryOutcomeBinding(binding.owner, it.committed).key }.getOrNull() } == binding.key) return true
        if (waiting?.manifestId == binding.request.manifestId && waiting?.generation == binding.request.generation) return true
        if (recent.any { it.receipt.id == target && it.expiresAt > now }) return true
        if ((pending + frozen?.changes.orEmpty() + confirmed.map { it.change }).any(::references)) return true
        return recovery.any { value -> when (value) {
            is LibraryRecovery.Invalid -> false
            is LibraryRecovery.Server -> references(value.change)
            is LibraryRecovery.Historical -> references(value.change)
            is LibraryRecovery.Rejected -> references(value.change)
            is LibraryRecovery.Outcome -> LibraryOutcomeBinding(value.authority.owner, value.authority.committed).key == binding.key || value.original?.let(::references) == true
        } }
    }
    fun canPruneOutcome(binding: LibraryOutcomeBinding, checkpoint: LibraryOutcomeCheckpoint, observed: LibrarySavedObservation, now: Double): Boolean {
        val retention = checkpoint.retention ?: return false
        val version = observed.versionFor(binding.owner) ?: return false
        if (checkpoint.status != LibraryOutcomeStatus.Complete || checkpoint.counts != binding.expected || binding.expected.superseded != 0L || binding.expected.missing != 0L || !retention.valid(checkpoint.next) || !now.isFinite() || now < retention.acknowledgedAt + LibraryOutcomeRetention.duration || version < binding.committed.revision.saved) return false
        return !retainsOutcome(binding, now)
    }

    private fun checkCursor(cursor: SyncCursor) {
        if (!cursor.closedThrough.isFinite() || cursor.closedThrough < 0 || kotlin.math.floor(cursor.closedThrough) != cursor.closedThrough || cursor.closedThrough >= 9_007_199_254_740_991.0) throw LibrarySyncFailure.InvalidReceipt
        cursor.outstanding?.committedValue?.let {
            if (it.clientKey != clientKey || it.sequence != cursor.closedThrough + 1 || it.reply.batchId.isEmpty() || it.digest.isEmpty()) throw LibrarySyncFailure.InvalidReceipt
            if (it.needsOutcomeCollection) LibraryManifestProof(it)
        }
        cursor.outstanding?.pendingValue?.let {
            if (it.clientKey != clientKey || it.sequence != cursor.closedThrough + 1 || !it.intentDigest.matches(Regex("^[a-f0-9]{64}$")) || listOf(it.batchId, it.digest, it.manifestId, it.generation).any { value -> value.isEmpty() || value.toByteArray(Charsets.UTF_8).size > 128 } || !it.retryAfterMs.isFinite() || it.retryAfterMs < 250 || it.retryAfterMs > 30_000) throw LibrarySyncFailure.InvalidReceipt
        }
    }
    private fun adopt(cursor: SyncCursor) {
        checkCursor(cursor)
        if (collectingOutcome != null) throw LibrarySyncFailure.InvalidReceipt
        val committed = cursor.outstanding?.committedValue
        if (committed != null && committed.needsOutcomeCollection) {
            val observed = waiting; val original = frozen
            val origin: LibraryOutcomeOrigin
            if (observed != null && observed.clientKey == committed.clientKey && observed.sequence == committed.sequence && observed.batchId == committed.reply.batchId &&
                observed.digest == committed.digest && original != null && runCatching { original.batch.intentDigest() }.getOrNull() == observed.intentDigest) {
                validateMatchedOutcome(committed)
                origin = LibraryOutcomeOrigin.Matched(observed.intentDigest)
            } else {
                if (original != null) recovery = recovery + original.changes.map(LibraryRecovery::Historical)
                frozen = null
                origin = LibraryOutcomeOrigin.Historical
            }
            collectingOutcome = LibraryPendingOutcome(committed, origin)
            nextSequence = cursor.closedThrough + 1
            waiting = null; acknowledgement = null; manifestAckLink = null
            return
        }
        val pending = cursor.outstanding?.pendingValue
        val keepOriginal = pending != null && pending.sequence == nextSequence && pending.batchId == frozen?.batch?.id && pending.intentDigest == runCatching { frozen?.batch?.intentDigest() }.getOrNull()
        if (!keepOriginal) {
            frozen?.let { recovery = recovery + it.changes.map(LibraryRecovery::Historical) }
            frozen = null
        }
        nextSequence = cursor.closedThrough + 1
        waiting = pending
        manifestAckLink = null
        acknowledgement = cursor.outstanding?.committedValue?.let { SyncAcknowledgement(clientKey, it.sequence, it.reply.batchId, it.digest) }
    }
    private fun validateMatchedOutcome(committed: SyncCommitted) {
        val proof = LibraryManifestProof(committed)
        val original = frozen ?: throw LibrarySyncFailure.InvalidReceipt
        if (original.batch.id != committed.reply.batchId || original.changes.map { it.operation } != original.batch.operations || original.changes.size != 1) throw LibrarySyncFailure.InvalidReceipt
        val operation = original.batch.operations.single()
        if (operation.id != proof.receipt.id || operation.revision != proof.receipt.revision ||
            !(operation.command is SyncCommand.FolderDelete && proof.receipt.outcome is SyncOutcome.FolderDeletedManifest || operation.command is SyncCommand.FolderRestore && proof.receipt.outcome is SyncOutcome.FolderRestoredManifest)) throw LibrarySyncFailure.InvalidReceipt
    }

    fun settle(exchange: SyncExchange, requested: SyncFrame, owner: LibrarySyncOwner, observed: LibrarySavedObservation, now: Double) {
        observed.versionFor(owner)
        if (requested.clientKey != clientKey || requested.sequence != nextSequence || frozen?.batch != requested.batch || acknowledgement != null || collectingOutcome != null) throw LibrarySyncFailure.InvalidReceipt
        when (exchange) {
            is SyncExchange.Accepted -> {
                val committed = exchange.committed
                if (committed.clientKey != clientKey || committed.sequence != requested.sequence || committed.digest.isEmpty()) throw LibrarySyncFailure.InvalidReceipt
                if (committed.needsOutcomeCollection) {
                    validateMatchedOutcome(committed)
                    val original = frozen ?: throw LibrarySyncFailure.InvalidReceipt
                    collectingOutcome = LibraryPendingOutcome(committed, LibraryOutcomeOrigin.Matched(original.batch.intentDigest()))
                    waiting = null
                    return
                }
                if (committed.reply.receipts.any { it.outcome == SyncOutcome.BatchRequiresSplit }) {
                    val original = frozen ?: throw LibrarySyncFailure.InvalidReceipt
                    val changes = original.changes
                    if (original.batch.id != committed.reply.batchId || changes.map { it.operation } != original.batch.operations || changes.size <= 1 || changes.map { it.operation.id }.toSet().size != changes.size || changes.count { it.operation.command is SyncCommand.FolderDelete || it.operation.command is SyncCommand.FolderRestore } != 1 || committed.reply.receipts.size != changes.size) throw LibrarySyncFailure.InvalidReceipt
                    val receipts = committed.reply.receipts.associateBy { it.id }
                    if (receipts.size != changes.size || changes.any { receipts[it.operation.id]?.revision != it.operation.revision || receipts[it.operation.id]?.outcome != SyncOutcome.BatchRequiresSplit }) throw LibrarySyncFailure.InvalidReceipt
                    pending = changes + pending; frozen = null; nextSequence++; waiting = null
                    acknowledgement = SyncAcknowledgement(clientKey, committed.sequence, committed.reply.batchId, committed.digest)
                    return
                }
                val submitted = frozen?.changes.orEmpty()
                settleReceipts(committed.reply, now)
                for (change in submitted) {
                    val receipt = committed.reply.receipts.first { it.id == change.operation.id }
                    when (receipt.outcome) {
                        SyncOutcome.BatchRequiresSplit, is SyncOutcome.FolderDeletedManifest, is SyncOutcome.FolderRestoredManifest -> throw LibrarySyncFailure.InvalidReceipt
                        SyncOutcome.Preserved, is SyncOutcome.Folder, is SyncOutcome.FolderDeleted, is SyncOutcome.FolderRestored, is SyncOutcome.ResolvedPosition -> {
                            val version = if (change.operation.command.isPositionChange) committed.revision.position else committed.revision.saved
                            confirmed = confirmed + LibraryConfirmedChange(change, receipt.outcome, version)
                        }
                        is SyncOutcome.Superseded, is SyncOutcome.Unresolved -> Unit
                    }
                    val command = change.operation.command
                    val outcome = receipt.outcome
                    if (command is SyncCommand.FolderCreate && outcome is SyncOutcome.Folder) folderMappings = folderMappings + (command.key to outcome.folderId)
                    if (command is SyncCommand.FolderRestore && outcome is SyncOutcome.FolderRestored) folderMappings = folderMappings + ("restore:${command.deletionId}" to outcome.folderId)
                }
                pruneConfirmed(owner, observed)
                acknowledgement = SyncAcknowledgement(clientKey, committed.sequence, committed.reply.batchId, committed.digest)
                waiting = null
            }
            is SyncExchange.Pending -> {
                if (exchange.pending.clientKey != clientKey || exchange.pending.sequence != requested.sequence || exchange.pending.batchId != requested.batch.id) throw LibrarySyncFailure.InvalidReceipt
                if (waiting?.matches(exchange.pending) == false) throw LibrarySyncFailure.InvalidReceipt
                adopt(SyncCursor(requested.sequence - 1, SyncOutstanding.Pending(exchange.pending)))
            }
            is SyncExchange.Reconcile -> {
                if (exchange.clientKey != clientKey || exchange.requestedSequence != requested.sequence || exchange.requestedBatchId != requested.batch.id) throw LibrarySyncFailure.InvalidReceipt
                adopt(exchange.cursor)
            }
        }
    }
    fun settlePending(exchange: SyncExchange, requested: SyncPending, owner: LibrarySyncOwner, observed: LibrarySavedObservation, now: Double) {
        observed.versionFor(owner)
        if (waiting != requested || acknowledgement != null) throw LibrarySyncFailure.InvalidReceipt
        when (exchange) {
            is SyncExchange.Pending -> {
                if (!requested.matches(exchange.pending)) throw LibrarySyncFailure.InvalidReceipt
                adopt(SyncCursor(requested.sequence - 1, SyncOutstanding.Pending(exchange.pending)))
            }
            is SyncExchange.Accepted -> {
                val proof = exchange.committed
                if (proof.clientKey != requested.clientKey || proof.sequence != requested.sequence || proof.reply.batchId != requested.batchId || proof.digest != requested.digest) throw LibrarySyncFailure.InvalidReceipt
                val original = frozen
                if (original != null && original.batch.id == requested.batchId && runCatching { original.batch.intentDigest() }.getOrNull() == requested.intentDigest) settle(exchange, SyncFrame(clientKey, requested.sequence, original.batch), owner, observed, now)
                else adopt(SyncCursor(requested.sequence - 1, SyncOutstanding.Committed(proof)))
            }
            is SyncExchange.Reconcile -> {
                if (exchange.clientKey != requested.clientKey || exchange.requestedSequence != requested.sequence || exchange.requestedBatchId != requested.batchId) throw LibrarySyncFailure.InvalidReceipt
                adopt(exchange.cursor)
            }
        }
    }

    fun pollRequest(): SyncPending? {
        val value = waiting ?: return null
        if (acknowledgement != null || value.sequence != nextSequence) throw LibrarySyncFailure.InvalidReceipt
        checkCursor(SyncCursor(nextSequence - 1, SyncOutstanding.Pending(value)))
        return value
    }
    fun settleRetirement(reply: SyncAckReply, requested: SyncFrame) {
        if (reply.clientKey != clientKey || requested.clientKey != clientKey || requested.sequence != nextSequence || frozen?.batch != requested.batch || acknowledgement != null) throw LibrarySyncFailure.InvalidReceipt
        adopt(reply.cursor)
    }

    fun settleAcknowledgement(reply: SyncAckReply, requested: SyncAcknowledgement) {
        if (acknowledgement != requested || reply.clientKey != clientKey) throw LibrarySyncFailure.InvalidReceipt
        adopt(reply.cursor)
    }

}

sealed class LibrarySyncFailure : Exception() {
    data object StoreUnavailable : LibrarySyncFailure()
    data object OwnerMismatch : LibrarySyncFailure()
    data object InvalidReceipt : LibrarySyncFailure()
    data object OversizedChange : LibrarySyncFailure()
    data object InvalidChange : LibrarySyncFailure()
    data object SessionChanged : LibrarySyncFailure()
    data object AccountDeleting : LibrarySyncFailure()
}

object LibraryExportPolicy { val deniedKeys = setOf("pushTokens", "adminAuditLog", "revenueCatAppUserId", "capability") }
class LibraryPreparedExport internal constructor(val file: java.io.File, internal val artifactID: String, internal val context: LibraryWriteContext, internal val fence: LibraryOutcomeExportFence)
private val portableExportJson = Json { encodeDefaults = true; explicitNulls = false }
private fun LibraryOutcomeExportEntry.exportMetadata(): kotlinx.serialization.json.JsonObject {
    fun counts(value: LibraryOutcomeCounts) = kotlinx.serialization.json.JsonObject(mapOf(
        "deleted" to kotlinx.serialization.json.JsonPrimitive(value.deleted), "restored" to kotlinx.serialization.json.JsonPrimitive(value.restored),
        "superseded" to kotlinx.serialization.json.JsonPrimitive(value.superseded), "missing" to kotlinx.serialization.json.JsonPrimitive(value.missing)))
    val result = mutableMapOf<String, kotlinx.serialization.json.JsonElement>(
        "authority" to portableExportJson.encodeToJsonElement(LibraryOutcomeAuthority.serializer(), binding.authority), "expected" to counts(binding.expected),
        "collected" to counts(checkpoint.counts), "collectedPrefixCount" to kotlinx.serialization.json.JsonPrimitive(checkpoint.next),
        "detailComplete" to kotlinx.serialization.json.JsonPrimitive(checkpoint.status == LibraryOutcomeStatus.Complete))
    val status = when (val value = checkpoint.status) {
        LibraryOutcomeStatus.Collecting -> "collecting"
        LibraryOutcomeStatus.Complete -> "complete"
        is LibraryOutcomeStatus.Verifying -> { result["verified"] = counts(value.counts); "verifying" }
        is LibraryOutcomeStatus.Unavailable -> {
            result["unavailableReason"] = kotlinx.serialization.json.JsonPrimitive(if (value.reason == SyncOutcomePageUnavailableReason.PROOF_UNAVAILABLE) "proof_unavailable" else "detail_unavailable")
            "unavailable"
        }
    }
    result["status"] = kotlinx.serialization.json.JsonPrimitive(status)
    checkpoint.retention?.let { result["retention"] = portableExportJson.encodeToJsonElement(LibraryOutcomeRetention.serializer(), it) }
    return kotlinx.serialization.json.JsonObject(result)
}

data class LibrarySyncSession(val id: String, val subject: String)

class LibraryWriteContext internal constructor(
    internal val session: LibrarySyncSession,
    internal val owner: LibrarySyncOwner,
    internal val generation: String,
)

interface LibrarySyncTransport {
    val namespace: String
    suspend fun open(): SyncBinding
    suspend fun acknowledge(capability: String, acknowledgement: SyncAcknowledgement): SyncAckReply
    suspend fun send(capability: String, frame: SyncFrame): SyncExchange
    suspend fun retireInvalid(capability: String, frame: SyncFrame): SyncAckReply = throw LibrarySyncFailure.InvalidChange
    suspend fun poll(capability: String, pending: SyncPending): SyncExchange = throw LibrarySyncFailure.InvalidChange
    suspend fun outcomePage(capability: String, request: SyncOutcomePageRequest): SyncOutcomePage = throw LibrarySyncFailure.InvalidChange
    fun savedHeads(capability: String): kotlinx.coroutines.flow.Flow<SavedReadHead> = kotlinx.coroutines.flow.flow { throw LibrarySyncFailure.InvalidChange }
    suspend fun savedFacts(capability: String, continuation: String?): SavedFactsReply = throw LibrarySyncFailure.InvalidChange
    suspend fun savedReference(capability: String, hadithID: String): SavedReferenceReply = throw LibrarySyncFailure.InvalidChange
    suspend fun savedText(capability: String, hadithID: String): SavedTextReply = throw LibrarySyncFailure.InvalidChange
}

class LibrarySync(
    private val store: GuestDataStore,
    private val transport: LibrarySyncTransport,
    scope: CoroutineScope,
    private val currentSession: () -> LibrarySyncSession?,
    private val now: () -> Double = { System.currentTimeMillis().toDouble() },
) {
    sealed interface Status {
        data object Idle : Status
        data object Syncing : Status
        data object WaitingForSaved : Status
        data class Ready(val recovered: Int) : Status
        data object Failed : Status
    }
    private val scope = CoroutineScope(scope.coroutineContext + Dispatchers.Main.immediate)
    private val mutableOwner = kotlinx.coroutines.flow.MutableStateFlow<LibrarySyncOwner?>(null)
    val owner = mutableOwner.asStateFlow()
    private val mutableStatus = MutableStateFlow<Status>(Status.Idle)
    val status = mutableStatus.asStateFlow()
    var onOwnerChange: (LibrarySyncOwner?) -> Unit = {}
    var onPartitionChange: (LibrarySyncOwner) -> Unit = {}
    private var session: LibrarySyncSession? = null
    private var binding: SyncBinding? = null
    private var generation = UUID.randomUUID().toString()
    private var worker: Deferred<Unit>? = null
    private var retryTask: Job? = null
    private var retryDelay = 1_000L
    private var requested = false
    init { store.onGuestChanged = { wake() } }

    // Reattach a previously verified local partition for the same restored session.
    // Remote access still requires a fresh SyncBinding from the server.
    suspend fun restoreRecentOwner(cached: LibrarySyncOwner, expected: LibrarySyncSession) {
        if (session != null || mutableOwner.value != null || currentSession() != expected ||
            cached.subject != expected.subject || cached.namespace != transport.namespace
        ) {
            return
        }
        val epoch = generation
        if (store.deletionPhase(expected.subject, cached.namespace) != null ||
            store.syncPartition(cached) == null || currentSession() != expected ||
            generation != epoch || session != null
        ) {
            return
        }
        session = expected
        mutableOwner.value = cached
        onOwnerChange(cached)
    }

    suspend fun activate(next: LibrarySyncSession) = withContext(Dispatchers.Main.immediate) {
        activateOnMain(next)
    }

    private suspend fun activateOnMain(next: LibrarySyncSession) {
        if (currentSession() != next) return
        if (session != next) { deactivate(); session = next }
        worker?.let { requested = true; it.await(); return }
        retryTask?.cancel()
        retryTask = null
        val epoch = generation
        mutableStatus.value = Status.Syncing
        requested = false
        val task = scope.async(start = CoroutineStart.LAZY) { run(next, epoch) }
        worker = task
        task.invokeOnCompletion {
            scope.launch {
                if (generation == epoch && worker === task) { worker = null; if (requested) wake() }
            }
        }
        task.start()
        task.await()
    }
    @androidx.annotation.MainThread
    fun deactivate() {
        generation = UUID.randomUUID().toString()
        worker?.cancel()
        retryTask?.cancel()
        worker = null
        retryTask = null
        session = null
        binding = null
        mutableOwner.value = null
        mutableStatus.value = Status.Idle
        onOwnerChange(null)
    }
    fun wake() {
        scope.launch {
            val current = session ?: return@launch
            if (currentSession() != current) return@launch
            requested = true
            if (worker == null) activateOnMain(current)
        }
    }
    @androidx.annotation.MainThread
    fun captureWriteContext(): LibraryWriteContext {
        val active = session ?: throw LibrarySyncFailure.SessionChanged
        val owner = mutableOwner.value ?: throw LibrarySyncFailure.SessionChanged
        if (currentSession() != active) throw LibrarySyncFailure.SessionChanged
        return LibraryWriteContext(active, owner, generation)
    }

    suspend fun enqueue(change: LibraryLocalChange, context: LibraryWriteContext) = withContext(Dispatchers.Main.immediate) { enqueueOnMain(change, context) }

    private suspend fun enqueueOnMain(change: LibraryLocalChange, context: LibraryWriteContext) {
        if (generation != context.generation || session != context.session || currentSession() != context.session || mutableOwner.value != context.owner) throw LibrarySyncFailure.SessionChanged
        if (!LibrarySyncAdmission.accepts(change.operation.command, change.operation.at) || Json.encodeToString(SyncBatch("admission", listOf(change.operation))).toByteArray(Charsets.UTF_8).size > LibrarySyncLimits.bytes) throw LibrarySyncFailure.InvalidChange
        store.enqueueSyncChange(change, context.owner)
        onPartitionChange(context.owner)
        wake()
    }
    @androidx.annotation.MainThread
    fun capability(context: LibraryWriteContext): String {
        if (generation != context.generation || session != context.session || currentSession() != context.session || mutableOwner.value != context.owner || (binding?.validUntil ?: 0.0) <= now()) throw LibrarySyncFailure.SessionChanged
        return binding?.capability ?: throw LibrarySyncFailure.SessionChanged
    }
    fun captureSavedReadContext(): LibrarySavedReadContext {
        val write = captureWriteContext(); val capability = capability(write)
        val active = binding ?: throw LibrarySyncFailure.SessionChanged
        return LibrarySavedReadContext(write, capability, active.validUntil)
    }
    private fun savedCapability(context: LibrarySavedReadContext): String {
        val current = capability(context.write)
        if (current != context.capability || now() >= context.validUntil) throw LibrarySyncFailure.SessionChanged
        return current
    }
    fun savedInvalidations(context: LibrarySavedReadContext): kotlinx.coroutines.flow.Flow<LibrarySavedInvalidation> = kotlinx.coroutines.flow.flow {
        val capability = savedCapability(context)
        try {
            kotlinx.coroutines.withTimeout(maxOf(1L, (context.validUntil - now()).toLong())) {
                transport.savedHeads(capability).collect { value ->
                    savedCapability(context); emit(LibrarySavedReadPolicy.invalidation(value, context.owner))
                }
                throw LibrarySyncFailure.SessionChanged
            }
        } catch (expired: kotlinx.coroutines.TimeoutCancellationException) {
            kotlinx.coroutines.currentCoroutineContext().ensureActive()
            throw LibrarySyncFailure.SessionChanged
        }
    }
    suspend fun savedFacts(continuation: String?, context: LibrarySavedReadContext): SavedFactsReply {
        val reply = transport.savedFacts(savedCapability(context), continuation)
        kotlinx.coroutines.currentCoroutineContext().ensureActive(); savedCapability(context)
        return reply // Durable collection validates position, source identity and completion.
    }
    suspend fun savedReference(hadithID: String, context: LibrarySavedReadContext): LibrarySavedReferenceState {
        LibrarySavedReadPolicy.target(hadithID)
        val reply = transport.savedReference(savedCapability(context), hadithID)
        kotlinx.coroutines.currentCoroutineContext().ensureActive(); savedCapability(context)
        return LibrarySavedReadPolicy.reference(reply, context.owner, hadithID)
    }
    suspend fun savedText(hadithID: String, context: LibrarySavedReadContext): LibrarySavedTextState {
        LibrarySavedReadPolicy.target(hadithID)
        val reply = transport.savedText(savedCapability(context), hadithID)
        kotlinx.coroutines.currentCoroutineContext().ensureActive(); savedCapability(context)
        return LibrarySavedReadPolicy.text(reply, context.owner, hadithID)
    }

    suspend fun portableState(context: LibraryWriteContext): kotlinx.serialization.json.JsonElement = withContext(Dispatchers.Main.immediate) {
        capability(context)
        val state = store.syncPartition(context.owner) ?: throw LibrarySyncFailure.SessionChanged
        capability(context)
        Json.encodeToJsonElement(LibraryPartitionState.serializer(), state).withoutProviderPassages()
    }

    suspend fun preparePortableExport(server: kotlinx.serialization.json.JsonObject, captured: LibraryWriteContext, fileName: String): LibraryPreparedExport {
        repeat(3) { attempt ->
            try { return preparePortableExportAttempt(server, captured, fileName) }
            catch (failure: LibrarySyncFailure.StoreUnavailable) {
                if (attempt == 2) throw failure
                kotlinx.coroutines.currentCoroutineContext().ensureActive()
                kotlinx.coroutines.yield()
            }
        }
        throw LibrarySyncFailure.StoreUnavailable
    }
    private suspend fun preparePortableExportAttempt(server: kotlinx.serialization.json.JsonObject, captured: LibraryWriteContext, fileName: String): LibraryPreparedExport = withContext(Dispatchers.Main.immediate) {

        capability(captured)
        if (fileName.isEmpty() || fileName == "." || fileName == ".." || java.io.File(fileName).name != fileName) throw LibrarySyncFailure.InvalidChange
        val fence = store.prepareOutcomeExport(captured.owner) { runCatching { capability(captured) }.isSuccess }
        capability(captured)
        val fields = kotlinx.serialization.json.JsonObject(server + ("localLibrary" to portableState(captured)))
        if (fields.containsKey("localOutcomeEvidence") || fields.containsKey("localSavedEvidence") || fields.containsExportKey(LibraryExportPolicy.deniedKeys)) throw LibrarySyncFailure.InvalidReceipt
        val artifact = store.beginOutcomeExportArtifact(fence)
        val partial = java.io.File(artifact.directory, "document.partial")
        var keep = false
        var stream: java.io.FileOutputStream? = null
        var buffer: java.io.BufferedOutputStream? = null
        try {
            val opened = withContext(Dispatchers.IO) { java.io.FileOutputStream(partial) }
            stream = opened
            val output = java.io.BufferedOutputStream(opened); buffer = output
            suspend fun raw(value: String) = withContext(Dispatchers.IO) { output.write(value.toByteArray(Charsets.UTF_8)) }
            suspend fun json(value: kotlinx.serialization.json.JsonElement) = raw(value.toString())
            suspend fun current() { kotlinx.coroutines.currentCoroutineContext().ensureActive(); capability(captured) }
            raw("{")
            var first = true
            for ((key, value) in fields.toSortedMap()) {
                if (!first) raw(","); first = false
                json(kotlinx.serialization.json.JsonPrimitive(key)); raw(":"); json(value)
            }
            if (!first) raw(",")
            raw("\"localOutcomeEvidence\":[")
            var after: String? = null; var firstEntry = true
            while (true) {
                current()
                val entries = store.outcomeExportEntries(fence, after)
                if (entries.isEmpty()) break
                for (entry in entries) {
                    if (entry.checkpoint.retention?.removed != null) throw LibrarySyncFailure.StoreUnavailable
                    if (!firstEntry) raw(","); firstEntry = false
                    raw("{")
                    for ((key, value) in entry.exportMetadata().toSortedMap()) { json(kotlinx.serialization.json.JsonPrimitive(key)); raw(":"); json(value); raw(",") }
                    raw("\"rows\":[")
                    var start = 0L; var firstRow = true
                    while (true) {
                        current()
                        val page = store.outcomeExportPage(fence, entry, start)
                        withContext(Dispatchers.IO) {
                            page.rows.forEachIndexed { index, row ->
                                if (!firstRow || index > 0) output.write(','.code)
                                output.write(Json.encodeToString(row).toByteArray(Charsets.UTF_8))
                            }
                        }
                        if (page.rows.isNotEmpty()) firstRow = false
                        start = page.next
                        if (page.endOfCollectedPrefix) break
                        kotlinx.coroutines.yield()
                    }
                    raw("]}"); after = entry.binding.key
                    kotlinx.coroutines.yield()
                }
            }
            raw("],\"localSavedEvidence\":[")
            var firstSaved = true
            for (section in 0..5) {
                var cursor: String? = null
                while (true) {
                    current()
                    val page = store.savedExportRecords(fence, section, cursor)
                    for (value in page.first) { if (!firstSaved) raw(","); firstSaved = false; json(value) }
                    cursor = page.second
                    if (page.third) break
                    kotlinx.coroutines.yield()
                }
            }
            raw("]}")
            withContext(Dispatchers.IO) { output.flush(); opened.fd.sync(); output.close() }
            buffer = null; stream = null
            current()
            val destination = store.sealOutcomeExport(fence, artifact, fileName)
            current()
            keep = true
            LibraryPreparedExport(destination, artifact.id, captured, fence)
        } finally {
            withContext(kotlinx.coroutines.NonCancellable) {
                withContext(Dispatchers.IO) { runCatching { buffer?.close() }; runCatching { stream?.close() } }
                if (!keep) store.discardOutcomeExportArtifact(artifact.id)
            }
        }
    }
    suspend fun copyPreparedExport(export: LibraryPreparedExport, output: java.io.OutputStream) = withContext(Dispatchers.Main.immediate) {
        suspend fun current() {
            kotlinx.coroutines.currentCoroutineContext().ensureActive()
            capability(export.context)
            store.validateOutcomeExport(export.fence)
            store.validateOutcomeExportArtifact(export.artifactID, export.context.owner)
            capability(export.context)
        }
        current()
        val input = withContext(Dispatchers.IO) { export.file.inputStream() }
        try {
            val bytes = ByteArray(8_192)
            while (true) {
                current()
                val read = withContext(Dispatchers.IO) { input.read(bytes) }
                if (read < 0) break
                current()
                withContext(Dispatchers.IO) { output.write(bytes, 0, read) }
            }
            withContext(Dispatchers.IO) { output.flush() }
            current()
        } finally { withContext(kotlinx.coroutines.NonCancellable + Dispatchers.IO) { input.close() } }
    }
    suspend fun discardPreparedExport(export: LibraryPreparedExport) = withContext(kotlinx.coroutines.NonCancellable) { store.discardOutcomeExportArtifact(export.artifactID) }

    private fun checkSession(session: LibrarySyncSession, epoch: String) {
        if (generation != epoch || currentSession() != session) throw LibrarySyncFailure.SessionChanged
    }
    private suspend fun run(session: LibrarySyncSession, epoch: String) {
        try {
            checkSession(session, epoch)
            val deletion = store.deletionPhase(session.subject, transport.namespace)
            checkSession(session, epoch)
            if (deletion != null) throw LibrarySyncFailure.AccountDeleting
            if (binding == null || (binding?.validUntil ?: 0.0) <= now() + 1_000) {
                val opened = transport.open()
                checkSession(session, epoch)
                if (opened.subject != session.subject || !opened.validUntil.isFinite() || opened.validUntil <= now()) throw LibrarySyncFailure.OwnerMismatch
                binding = opened
                val owner = LibrarySyncOwner(opened.ownerKey, opened.subject, transport.namespace)
                store.claimGuestForSync(owner)
                checkSession(session, epoch)
                mutableOwner.value = owner
                onOwnerChange(owner)
            }
            val binding = binding ?: throw LibrarySyncFailure.OwnerMismatch
            val owner = mutableOwner.value ?: throw LibrarySyncFailure.OwnerMismatch
            repeat(8) {
                checkSession(session, epoch)
                store.claimGuestForSync(owner)
                onPartitionChange(owner)
                checkSession(session, epoch)
                val collection = store.syncPartition(owner)?.collectingOutcome
                checkSession(session, epoch)
                if (collection != null) {
                    val checkpoint = store.collectOutcomeStep(collection.committed, owner, {
                        generation == epoch && currentSession() == session
                    }) { transport.outcomePage(binding.capability, it) }
                    checkSession(session, epoch)
                    when (checkpoint.status) {
                        LibraryOutcomeStatus.Collecting, is LibraryOutcomeStatus.Verifying -> return@repeat
                        LibraryOutcomeStatus.Complete, is LibraryOutcomeStatus.Unavailable -> {
                            when (store.settleCollectedOutcome(collection, owner, now())) {
                                LibraryOutcomeSettlement.Settled -> { onPartitionChange(owner); return@repeat }
                                LibraryOutcomeSettlement.AwaitingSaved -> { mutableStatus.value = Status.WaitingForSaved; return }
                                LibraryOutcomeSettlement.ProofUnavailable -> { mutableStatus.value = Status.Failed; return }
                                LibraryOutcomeSettlement.Collecting -> return@repeat
                            }
                        }
                    }
                }
                val waiting = store.syncPartition(owner)?.pollRequest()
                checkSession(session, epoch)
                if (waiting != null) {
                    val reply = transport.poll(binding.capability, waiting)
                    store.settleSyncPending(reply, waiting, owner, now())
                    onPartitionChange(owner)
                    checkSession(session, epoch)
                    val pending = store.syncPartition(owner)?.pollRequest()
                    checkSession(session, epoch)
                    if (pending != null) { schedule(session, epoch, pending.retryAfterMs.toLong()); return }
                    return@repeat
                }
                val acknowledgement = store.syncPartition(owner)?.acknowledgement
                checkSession(session, epoch)
                if (acknowledgement != null) {
                    val reply = transport.acknowledge(binding.capability, acknowledgement)
                    store.settleSyncAcknowledgement(reply, acknowledgement, owner, now())
                    onPartitionChange(owner)
                    checkSession(session, epoch)
                    return@repeat
                }
                val frame = store.freezeSyncFrame(owner)
                if (frame == null) {
                    val state = store.syncPartition(owner)
                    onPartitionChange(owner)
                    checkSession(session, epoch)
                    if (state?.pending?.isNotEmpty() == true) return@repeat
                    var moreCleanup = false
                    for (step in 0 until 4) {
                        checkSession(session, epoch)
                        moreCleanup = store.pruneOutcomeSuccessStep(owner, now())
                        if (!moreCleanup) break
                        kotlinx.coroutines.yield()
                    }
                    checkSession(session, epoch)
                    mutableStatus.value = Status.Ready(state?.recovery?.size ?: 0)
                    retryDelay = 1_000
                    if (moreCleanup) schedule(session, epoch, 250)
                    return
                }
                val frozen = store.syncPartition(owner)?.frozen ?: throw LibrarySyncFailure.SessionChanged
                checkSession(session, epoch)
                if (!LibrarySyncAdmission.accepts(frozen, now())) {
                    val reply = transport.retireInvalid(binding.capability, frame)
                    store.settleSyncRetirement(reply, frame, owner)
                    onPartitionChange(owner)
                    checkSession(session, epoch)
                    return@repeat
                }
                val reply = transport.send(binding.capability, frame)
                store.settleSyncExchange(reply, frame, owner, now())
                onPartitionChange(owner)
                checkSession(session, epoch)
                val pending = store.syncPartition(owner)?.pollRequest()
                checkSession(session, epoch)
                if (pending != null) { schedule(session, epoch, pending.retryAfterMs.toLong()); return }
            }
            schedule(session, epoch, 250)
        } catch (cancelled: CancellationException) { throw cancelled }
        catch (_: LibrarySyncFailure.SessionChanged) { }
        catch (_: LibrarySyncFailure.AccountDeleting) {
            if (generation == epoch && currentSession() == session) mutableStatus.value = Status.Failed
        }
        catch (_: LibrarySyncFailure.OwnerMismatch) {
            if (generation == epoch) {
                binding = null
                mutableOwner.value = null
                mutableStatus.value = Status.Failed
                onOwnerChange(null)
            }
        } catch (_: Exception) {
            if (generation != epoch || currentSession() != session) return
            mutableStatus.value = Status.Failed
            schedule(session, epoch, retryDelay)
            retryDelay = (retryDelay * 2).coerceAtMost(30_000)
        }
    }
    private fun schedule(session: LibrarySyncSession, epoch: String, after: Long) {
        retryTask?.cancel()
        retryTask = scope.launch {
            delay(after)
            if (generation == epoch && currentSession() == session) { retryTask = null; activateOnMain(session) }
        }
    }
}


@Serializable
enum class LibraryDeletionPhase { SERVER_PENDING, IDENTITY_PENDING }
@Serializable
data class LibraryDeletionIntent(val subject: String, val namespace: String, val phase: LibraryDeletionPhase)

class LibraryAccountDeletion(
    private val store: GuestDataStore,
    private val namespace: String,
    private val currentSession: () -> LibrarySyncSession?,
    private val invalidate: () -> Unit,
    private val prepare: suspend () -> SyncDeletionAuthorization,
    private val erase: suspend (String) -> SyncDeletionResult,
    private val cleanup: (String) -> Unit,
    private val deleteIdentity: suspend (LibrarySyncSession) -> Unit,
) {
    suspend fun run(captured: LibrarySyncSession) = withContext(Dispatchers.Main.immediate) {
        if (currentSession() != captured) throw LibrarySyncFailure.SessionChanged
        invalidate()
        store.beginDeletion(captured.subject, namespace)
        if (store.deletionPhase(captured.subject, namespace) == LibraryDeletionPhase.SERVER_PENDING) {
            if (currentSession() != captured) throw LibrarySyncFailure.SessionChanged
            val grant = prepare()
            if (currentSession() != captured || grant.subject != captured.subject || !grant.validUntil.isFinite() || grant.validUntil <= System.currentTimeMillis()) throw LibrarySyncFailure.OwnerMismatch
            val result = erase(grant.authorization)
            if (result.subject != captured.subject) throw LibrarySyncFailure.OwnerMismatch
            store.markDeletionBackendComplete(captured.subject, namespace)
        }
        cleanup(captured.subject)
        if (currentSession() != captured) throw LibrarySyncFailure.SessionChanged
        deleteIdentity(captured)
        store.clearDeletion(captured.subject, namespace)
    }
}
