package com.hadithly.app.core.data

import android.content.Context
import kotlinx.serialization.Serializable
import kotlinx.serialization.decodeFromString
import kotlinx.serialization.json.Json
import java.io.File
import java.io.IOException
import java.net.URI
import java.nio.file.Files
import java.nio.file.InvalidPathException

@Serializable
data class EvidenceDraftView(
    val submissionId: String,
    val status: String,
    val proposedContent: String,
    val expiresAt: Double? = null,
    val items: List<EvidenceItemView>,
    val citations: List<EvidenceCitation> = emptyList(),
    val appeal: EvidenceAppealState? = null,
)

@Serializable
data class EvidenceAppealState(val available: Boolean, val deadline: Double? = null, val status: String) {
    fun canRequest(now: Long = System.currentTimeMillis()): Boolean = available && status == "not_requested" && (deadline ?: 0.0) > now
}

@Serializable
data class PublicationAvailability(val translationId: String, val available: Boolean, val validUntil: Double? = null)

@Serializable
data class EvidenceCitation(val url: String, val title: String, val location: String)

@Serializable
data class EvidenceItemView(
    val itemId: String,
    val clientItemKey: String,
    val kind: String,
    val state: String,
    val retryable: Boolean = false,
    val url: String? = null,
    val displayName: String? = null,
    val declaredMime: String? = null,
    val declaredSize: Double? = null,
    val size: Double? = null,
)

@Serializable
data class EvidenceSubmitResult(val status: String)

@Serializable
data class LegacyEvidenceProposal(val submissionId: String, val proposedContent: String)

internal data class EvidencePickerScope(
    val sessionId: String?,
    val subject: String?,
    val draft: String,
    val draftKey: String,
    val generation: String
)

internal class EvidencePicker {
    data class Request(val scope: EvidencePickerScope, val replacement: String?)

    private var pending: Request? = null

    fun begin(scope: EvidencePickerScope, replacement: String?): Boolean {
        if (pending != null) return false
        pending = Request(scope, replacement)
        return true
    }

    fun finish(current: EvidencePickerScope?, hasSelection: Boolean): Request? {
        val request = pending
        pending = null
        return request?.takeIf { hasSelection && it.scope == current }
    }
}

object EvidenceClientPolicy {
    const val MAX_FILE_BYTES = 10_000_000L

    fun acceptsFileSize(size: Long): Boolean = size in 1..MAX_FILE_BYTES

    fun httpsURL(raw: String): URI? {
        val uri = runCatching { URI(raw.trim()) }.getOrNull() ?: return null
        if (uri.scheme != "https" || uri.host.isNullOrBlank() || uri.userInfo != null) return null
        return uri
    }
}

@Serializable
data class LocalEvidenceChoice(
    val id: String,
    val kind: String,
    val label: String,
    val url: String? = null,
    val filePath: String? = null,
    val mime: String? = null,
    val size: Long? = null,
    val sha256: String? = null,
)

@Serializable
data class LocalEvidenceDraft(
    val submissionId: String? = null,
    val draftKey: String,
    val proposedContent: String,
    val urlInput: String,
    val choices: List<LocalEvidenceChoice>,
    val legacySubmissionId: String? = null,
    val createdAt: Long,
)

object EvidenceLocalDrafts {
    const val PREFERENCES_NAME = "hadithly.evidence.drafts"

    fun clearForAccount(context: Context, accountId: String) {
        val prefs = context.getSharedPreferences(PREFERENCES_NAME, Context.MODE_PRIVATE)
        val prefix = "evidence.draft.$accountId."
        val ownedDrafts = prefs.all.filterKeys { it.startsWith(prefix) }
        if (ownedDrafts.isEmpty()) return
        try {
            val filesRoot = context.filesDir.canonicalFile
            val directory = File(filesRoot, "evidenceDrafts")
            if (directory.canonicalFile != directory) throw IOException()
            for (value in ownedDrafts.values) {
                val draft = (value as? String)?.let {
                    runCatching { Json.decodeFromString<LocalEvidenceDraft>(it) }.getOrNull()
                }
                draft?.choices?.forEach { choice ->
                    choice.filePath?.let { path ->
                        val file = File(path)
                        if (file.parentFile?.canonicalFile == directory) {
                            Files.deleteIfExists(file.toPath())
                        }
                    }
                }
            }
        } catch (_: IOException) {
            throw cleanupFailure()
        } catch (_: SecurityException) {
            throw cleanupFailure()
        } catch (_: InvalidPathException) {
            throw cleanupFailure()
        }
        val editor = prefs.edit()
        ownedDrafts.keys.forEach { editor.remove(it) }
        editor.apply()
    }

    private fun cleanupFailure() = IOException("Couldn't remove evidence attachments. Try again.")
}
