package com.hadithly.app

import android.content.Context
import com.clerk.api.Clerk
import com.clerk.api.network.serialization.ClerkResult
import com.hadithly.app.core.data.LibrarySyncSession
import com.hadithly.app.core.preferences.LocaleFallback
import com.hadithly.app.core.session.currentLibrarySession
import java.io.File
import java.io.IOException
import java.net.URI
import java.util.UUID
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonObject
import okhttp3.Call
import okhttp3.Callback
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.MultipartBody
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody
import okhttp3.RequestBody.Companion.asRequestBody
import okhttp3.Response
import okio.Buffer
import okio.BufferedSink
import okio.ForwardingSink
import okio.buffer

internal const val FEEDBACK_TEXT_LIMIT = 2000
internal const val FEEDBACK_IMAGE_LIMIT = 4L * 1024 * 1024
internal const val FEEDBACK_VIDEO_LIMIT = 15L * 1024 * 1024
internal const val FEEDBACK_VIDEO_DURATION_MS = 30_000L

internal enum class FeedbackKind(val wire: String) { Image("image"), Video("video") }
internal data class FeedbackMedia(
    val file: File,
    val kind: FeedbackKind,
    val mimeType: String,
    val byteSize: Long,
    val preview: android.graphics.Bitmap? = null
) {
    fun discard() {
        file.delete()
    }
}

internal data class FeedbackDestination(val origin: URI, val localQaKey: String?) {
    val endpoint: URI get() = origin.resolve("/feedback/v1/report")
    val totalLimit: Long get() = (if (localQaKey != null) 19L else 25L) * 1024 * 1024
}

internal fun feedbackDestination(
    convex: String,
    qaKey: String,
    hosted: String,
    debug: Boolean,
    automation: Boolean,
    beta: Boolean
): FeedbackDestination? {
    if (automation) return null
    if (debug && qaKey.matches(Regex("[0-9a-f]{64}"))) {
        val uri = runCatching { URI(convex) }.getOrNull()
        val host = uri?.host.orEmpty()
        val octets = host.split('.').mapNotNull(String::toIntOrNull)
        val privateHost = host in listOf("127.0.0.1", "localhost") ||
            octets.size == 4 && octets.all { it in 0..255 } && octets.joinToString(".") == host &&
            (
                octets[0] == 10 || octets[0] == 172 && octets[1] in 16..31 ||
                    octets[0] == 192 && octets[1] == 168
                )
        if (uri != null && privateHost && uri.scheme == "http" && uri.port in 1024..65534 &&
            uri.rawPath == "" && uri.rawUserInfo == null && uri.rawQuery == null &&
            uri.rawFragment == null
        ) {
            return FeedbackDestination(URI("http", null, host, uri.port + 1, "", null, null), qaKey)
        }
    }
    if (beta &&
        hosted == "https://feedback.hadithly.app"
    ) {
        return FeedbackDestination(URI(hosted), null)
    }
    return null
}

internal fun configuredFeedbackDestination() = feedbackDestination(
    BuildConfig.CONVEX_URL,
    BuildConfig.LOCAL_QA_KEY,
    BuildConfig.FEEDBACK_ORIGIN,
    BuildConfig.DEBUG,
    BuildConfig.AUTOMATION,
    BuildConfig.BETA_FEEDBACK
)

internal fun feedbackMediaAllowed(attachments: List<FeedbackMedia>, limit: Long): Boolean =
    attachments.count { it.kind == FeedbackKind.Image } <= 3 &&
        attachments.count { it.kind == FeedbackKind.Video } <= 1 &&
        attachments.all { media ->
            media.byteSize > 0 && when (media.kind) {
                FeedbackKind.Image ->
                    media.byteSize <= FEEDBACK_IMAGE_LIMIT &&
                        media.mimeType in listOf("image/jpeg", "image/png")
                FeedbackKind.Video ->
                    media.byteSize <= FEEDBACK_VIDEO_LIMIT &&
                        media.mimeType in listOf("video/mp4", "video/quicktime")
            }
        } && attachments.sumOf(FeedbackMedia::byteSize) <= limit

/** One exact text payload; never silently truncate the message or attach a screenshot. */
internal fun manualFeedbackMessage(subject: String, message: String): String? {
    if (subject.any { it.isISOControl() || it == '\u2028' || it == '\u2029' } ||
        message.any {
            it.code in 0x00..0x08 || it.code in 0x0b..0x0c || it.code in 0x0e..0x1f ||
                it.code == 0x7f
        } ||
        !subject.hasPairedFeedbackSurrogates() ||
        !message.hasPairedFeedbackSurrogates()
    ) {
        return null
    }
    val title = subject.trim()
    val body = message.trim()
    if (title.isBlank() || body.isBlank() ||
        title.codePointCount(0, title.length) > 120
    ) {
        return null
    }
    val combined = "$title\n\n$body"
    return combined.takeIf { it.codePointCount(0, it.length) <= FEEDBACK_TEXT_LIMIT }
}

private fun String.hasPairedFeedbackSurrogates(): Boolean {
    var index = 0
    while (index < length) {
        val char = this[index++]
        if (char.isHighSurrogate()) {
            if (index == length || !this[index++].isLowSurrogate()) return false
        } else if (char.isLowSurrogate()) {
            return false
        }
    }
    return true
}

/** The support report carries the reference, never the rendered religious text. */
internal sealed interface TranslationFeedbackReference {
    val language: String
    data class Manual(
        val collection: String,
        val reference: String,
        override val language: String
    ) : TranslationFeedbackReference
    data class Layered(
        val collectionId: String,
        val canonicalId: String,
        override val language: String,
        val arabicManifestSHA256: String,
        val translationManifestSHA256: String
    ) : TranslationFeedbackReference
    data class Legacy(val translationId: String, override val language: String) :
        TranslationFeedbackReference

    fun wire(): JsonObject? {
        if (LocaleFallback.canonicalizeLocaleTag(language) != language) return null
        fun line(value: String) = value.isNotBlank() && value == value.trim() &&
            value.codePointCount(0, value.length) <= 120 &&
            value.hasPairedFeedbackSurrogates() &&
            value.none { it.isISOControl() || it == '\u2028' || it == '\u2029' }
        val fields = when (this) {
            is Manual -> {
                if (!line(collection) || !line(reference)) return null
                mapOf("kind" to "manual", "collection" to collection, "reference" to reference)
            }
            is Layered -> {
                val id = Regex("[a-z0-9][a-z0-9-]{0,79}")
                val hash = Regex("[a-f0-9]{64}")
                if (!id.matches(collectionId) || !id.matches(canonicalId) ||
                    !hash.matches(arabicManifestSHA256) ||
                    !hash.matches(translationManifestSHA256)
                ) {
                    return null
                }
                mapOf(
                    "kind" to "layered",
                    "collectionId" to collectionId,
                    "canonicalId" to canonicalId,
                    "arabicManifestSHA256" to arabicManifestSHA256,
                    "translationManifestSHA256" to translationManifestSHA256
                )
            }
            is Legacy -> {
                if (!Regex("[A-Za-z0-9]{1,128}").matches(translationId)) return null
                mapOf("kind" to "legacy", "translationId" to translationId)
            }
        }
        return JsonObject((fields + ("language" to language)).mapValues { JsonPrimitive(it.value) })
    }
}

internal data class TranslationFeedbackTarget(
    val reference: TranslationFeedbackReference,
    val display: String,
    val source: String? = null,
    val manualFallback: TranslationFeedbackReference.Manual? = null
)

internal fun translationFeedbackReason(message: String): String? {
    if (message.any {
            it.code in 0x00..0x08 || it.code in 0x0b..0x0c || it.code in 0x0e..0x1f ||
                it.code == 0x7f
        } ||
        !message.hasPairedFeedbackSurrogates()
    ) {
        return null
    }
    return message.trim().takeIf {
        it.isNotBlank() &&
            it.codePointCount(0, it.length) <= FEEDBACK_TEXT_LIMIT
    }
}

internal class FeedbackAttemptIdentity {
    private var last: Pair<String, List<String>>? = null
    private var id = UUID.randomUUID().toString()
    fun requestId(text: String, attachments: List<FeedbackMedia>): String {
        val next = text to attachments.map { it.file.name }
        if (last != next) {
            id = UUID.randomUUID().toString()
            last = next
        }
        return id
    }
}

@Serializable
private data class FeedbackMediaWire(val kind: String, val mimeType: String, val byteSize: Long)

@Serializable
private data class FeedbackMetadata(
    val version: Int = 1,
    val requestId: String,
    val installId: String,
    val platform: String = "android",
    val appVersion: String,
    val text: String,
    val consent: Boolean = true,
    val attachments: List<FeedbackMediaWire>
)

@Serializable
private data class FeedbackReceipt(val status: String, val reportId: String)

private val feedbackJson = Json {
    encodeDefaults = true
    ignoreUnknownKeys = true
}

internal fun feedbackMultipartBody(
    requestId: String,
    installId: String,
    appVersion: String,
    text: String,
    attachments: List<FeedbackMedia>,
    subject: String? = null,
    translation: TranslationFeedbackReference? = null
): MultipartBody {
    val metadata =
        FeedbackMetadata(
            requestId = requestId,
            installId = installId,
            appVersion = appVersion,
            text = text,
            attachments = attachments.map {
                FeedbackMediaWire(it.kind.wire, it.mimeType, it.byteSize)
            }
        )
    val encoded = feedbackJson.encodeToJsonElement(
        FeedbackMetadata.serializer(),
        metadata
    ).jsonObject
    require(subject == null || translation == null)
    val wire = when {
        translation != null -> {
            require(attachments.isEmpty())
            JsonObject(
                encoded + mapOf(
                    "kind" to JsonPrimitive("translation"),
                    "translation" to requireNotNull(translation.wire()),
                    "text" to JsonPrimitive(requireNotNull(translationFeedbackReason(text)))
                )
            )
        }
        subject != null -> {
            require(attachments.isEmpty() && manualFeedbackMessage(subject, text) != null)
            JsonObject(
                encoded +
                    mapOf(
                        "kind" to JsonPrimitive("general"),
                        "subject" to JsonPrimitive(subject.trim()),
                        "text" to JsonPrimitive(text.trim())
                    )
            )
        }
        else -> encoded
    }
    val body = MultipartBody.Builder().setType(MultipartBody.FORM)
        .addFormDataPart("metadata", feedbackJson.encodeToString(JsonObject.serializer(), wire))
    attachments.forEachIndexed { index, attachment ->
        body.addFormDataPart(
            "attachment$index",
            "attachment$index",
            attachment.file.asRequestBody(attachment.mimeType.toMediaType())
        )
    }
    return body.build()
}

/** Only an explicit, definitive rejection allows the caller to change reference and request id. */
internal class FeedbackReferenceUnavailable : IOException("Feedback reference unavailable")

internal fun isFeedbackReferenceUnavailable(status: Int, body: String): Boolean {
    if (status != 422 || body.toByteArray().size > 2048) return false
    val json =
        runCatching { feedbackJson.parseToJsonElement(body) as? JsonObject }.getOrNull()
            ?: return false
    return json ==
        JsonObject(
            mapOf(
                "status" to JsonPrimitive("rejected"),
                "code" to JsonPrimitive("reference_unavailable")
            )
        )
}

internal fun acceptedFeedbackReceipt(status: Int, body: String): String {
    if (status !in listOf(200, 201) ||
        body.toByteArray().size > 2048
    ) {
        throw IOException("Invalid feedback receipt")
    }
    val value = feedbackJson.decodeFromString(FeedbackReceipt.serializer(), body)
    if (value.status != "accepted" ||
        !validUuid(value.reportId)
    ) {
        throw IOException("Invalid feedback receipt")
    }
    return value.reportId
}

private class FeedbackProgressBody(
    private val body: RequestBody,
    private val onProgress: (Float) -> Unit
) : RequestBody() {
    override fun contentType() = body.contentType()
    override fun contentLength() = body.contentLength()
    override fun writeTo(sink: BufferedSink) {
        val total = contentLength()
        var sent = 0L
        var last = 0f
        val counted = object : ForwardingSink(sink) {
            override fun write(source: Buffer, byteCount: Long) {
                super.write(source, byteCount)
                sent += byteCount
                if (total <= 0) return
                val value = (sent.toDouble() / total).toFloat().coerceIn(0f, 1f)
                if (value - last >= .02f || value == 1f) {
                    last = value
                    onProgress(value)
                }
            }
        }.buffer()
        body.writeTo(counted)
        counted.flush()
    }
}

internal class FeedbackTransport(
    private val destination: FeedbackDestination,
    private val context: Context
) {
    private val transport = OkHttpClient.Builder().followRedirects(false).followSslRedirects(false)
        .retryOnConnectionFailure(false).callTimeout(90, TimeUnit.SECONDS).build()

    suspend fun submit(
        requestId: String,
        text: String,
        attachments: List<FeedbackMedia>,
        consent: Boolean,
        session: LibrarySyncSession?,
        subject: String? = null,
        translation: TranslationFeedbackReference? = null,
        onProgress: (Float) -> Unit = {}
    ): String {
        require(
            consent && text.isNotBlank() &&
                text.codePointCount(0, text.length) <= FEEDBACK_TEXT_LIMIT
        )
        require(
            subject == null ||
                translation == null && attachments.isEmpty() &&
                manualFeedbackMessage(subject, text) != null
        )
        require(
            translation == null ||
                attachments.isEmpty() && translation.wire() != null &&
                translationFeedbackReason(text) != null
        )
        require(feedbackMediaAllowed(attachments, destination.totalLimit))
        require(attachments.all { it.file.isFile && it.file.length() == it.byteSize })
        check(Clerk.isInitialized.value && currentLibrarySession() == session) {
            "Feedback account changed"
        }
        if (session == null &&
            Clerk.session?.status == com.clerk.api.session.Session.SessionStatus.ACTIVE
        ) {
            throw IOException("Feedback authentication unavailable")
        }
        val token = if (session != null) {
            when (val result = Clerk.auth.getToken()) {
                is ClerkResult.Success -> result.value
                is ClerkResult.Failure -> throw IOException("Feedback authentication unavailable")
            }.takeIf {
                it.length <= 8192 &&
                    it.matches(Regex("[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+"))
            }
                ?: throw IOException("Feedback authentication unavailable")
        } else {
            null
        }
        check(currentLibrarySession() == session) { "Feedback account changed" }
        val prefs = context.getSharedPreferences("feedback", Context.MODE_PRIVATE)
        val installId =
            prefs.getString("installId", null)?.takeIf { validUuid(it) }
                ?: UUID.randomUUID().toString().also {
                    prefs.edit().putString("installId", it).apply()
                }
        val body =
            FeedbackProgressBody(
                feedbackMultipartBody(
                    requestId,
                    installId,
                    BuildConfig.VERSION_NAME,
                    text,
                    attachments,
                    subject,
                    translation
                ),
                onProgress
            )
        val request = Request.Builder().url(destination.endpoint.toString()).post(body).apply {
            token?.let { header("Authorization", "Bearer $it") }
            destination.localQaKey?.let { header("X-Hadithly-Local-QA", it) }
        }.build()
        val receipt = suspendCancellableCoroutine<String> { continuation ->
            val call = transport.newCall(request)
            continuation.invokeOnCancellation { call.cancel() }
            call.enqueue(object : Callback {
                override fun onFailure(call: Call, e: IOException) {
                    continuation.resumeWith(Result.failure(e))
                }
                override fun onResponse(call: Call, response: Response) {
                    continuation.resumeWith(
                        runCatching {
                            response.use {
                                val exactReference =
                                    translation != null &&
                                        translation !is TranslationFeedbackReference.Manual
                                if (it.code !in listOf(200, 201) &&
                                    !(it.code == 422 && exactReference)
                                ) {
                                    throw IOException("Feedback request rejected (${it.code})")
                                }
                                val source = requireNotNull(it.body).source()
                                if (source.request(
                                        2049
                                    )
                                ) {
                                    throw IOException("Feedback receipt exceeded limit")
                                }
                                val receiptBody = source.readUtf8()
                                if (exactReference &&
                                    isFeedbackReferenceUnavailable(it.code, receiptBody)
                                ) {
                                    throw FeedbackReferenceUnavailable()
                                }
                                acceptedFeedbackReceipt(it.code, receiptBody)
                            }
                        }
                    )
                }
            })
        }
        check(currentLibrarySession() == session) { "Feedback account changed" }
        return receipt
    }
}

private fun validUuid(value: String): Boolean =
    value.matches(Regex("[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}"))
