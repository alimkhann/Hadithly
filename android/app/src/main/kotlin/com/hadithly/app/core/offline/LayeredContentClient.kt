package com.hadithly.app.core.offline

import java.io.IOException
import java.net.URI
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import okhttp3.Call
import okhttp3.Callback
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response

/** The first native rollout uses public grants from the isolated local control plane. */
internal class LayeredContentClient private constructor(
    private val apiOrigin: URI,
    private val siteOrigin: URI
) {
    private val transport = OkHttpClient.Builder()
        .followRedirects(false)
        .followSslRedirects(false)
        .callTimeout(6, TimeUnit.SECONDS)
        .build()

    suspend fun catalog(after: String?): LayeredCatalogPage =
        query("listLayeredCatalog", 32 * 1024) {
            if (after != null) put("after", after)
        }

    suspend fun selection(
        collection: String,
        locale: String?,
        expectedArabicDigest: String? = null
    ): LayeredSelection? = query("getLayeredManifest", 272 * 1024) {
        put("collectionId", collection)
        if (locale != null) put("locale", locale)
        if (expectedArabicDigest != null) put("expectedArabicContentSHA256", expectedArabicDigest)
    }

    suspend fun check(arabicDigest: String, translationDigest: String?): LayeredInstalledAccess? =
        query("getLayeredInstalledAccess", 4096) {
            put("arabicManifestSHA256", arabicDigest)
            if (translationDigest != null) put("translationManifestSHA256", translationDigest)
        }

    suspend fun localeCoverage(arabicDigest: String, after: String?): LayeredLocalePage =
        query("listLayeredLocales", 32 * 1024) {
            put("arabicManifestSHA256", arabicDigest)
            if (after != null) put("after", after)
        }

    suspend fun locate(arabicDigest: String, target: Map<String, String>): LayeredPassageLocation? =
        query("locateLayeredPassage", 4096) {
            put("arabicManifestSHA256", arabicDigest)
            put("target", buildJsonObject { target.forEach { (key, value) -> put(key, value) } })
        }

    suspend fun legacyAnchors(
        arabicDigest: String,
        ids: List<String>
    ): List<LayeredPassageLocation> = query("getLayeredLegacyAnchors", 32 * 1024) {
        put("arabicManifestSHA256", arabicDigest)
        put(
            "canonicalIds",
            kotlinx.serialization.json.JsonArray(
                ids.map {
                    kotlinx.serialization.json.JsonPrimitive(it)
                }
            )
        )
    }

    suspend fun reviewedAliases(arabicDigest: String, after: String?): LayeredReviewPage? =
        query("listLayeredReviewedAliases", 64 * 1024) {
            put("arabicManifestSHA256", arabicDigest)
            if (after != null) put("after", after)
        }

    suspend fun contents(arabicDigest: String, outlineShard: Int): List<LayeredHeadingSummary>? =
        query("getLayeredContents", 128 * 1024) {
            put("arabicManifestSHA256", arabicDigest)
            put("outlineShard", outlineShard)
        }

    suspend fun artifact(
        receipt: LayeredArtifact,
        arabic: LayeredAccess,
        layer: LayeredAccess
    ): ByteArray {
        val parts = listOf(arabic.manifestSHA256, layer.manifestSHA256, receipt.sha256)
        require(parts.all(LayeredContent::isDigest) && receipt.isValid(2 * 1024 * 1024))
        val url = siteOrigin.resolve("/content/layered/" + parts.joinToString("/"))
        val bytes = fetch(Request.Builder().url(url.toString()).build(), receipt.byteSize)
        receipt.verify(bytes)
        return bytes
    }

    private suspend inline fun <reified Value> query(
        name: String,
        limit: Int,
        arguments: kotlinx.serialization.json.JsonObjectBuilder.() -> Unit
    ): Value {
        val body = buildJsonObject {
            put("path", "layeredContent:$name")
            put("format", "convex_encoded_json")
            put(
                "args",
                buildJsonObject {
                    put("schemaVersion", 3)
                    arguments()
                }
            )
        }
        val request = Request.Builder().url(apiOrigin.resolve("/api/query").toString())
            .post(body.toString().toRequestBody("application/json".toMediaType())).build()
        val bytes = fetch(request, limit)
        val result: JsonObject = LayeredContent.json
            .parseToJsonElement(bytes.decodeToString(throwOnInvalidSequence = true)).jsonObject
        val value = result["value"]
        if (result["status"]?.jsonPrimitive?.content != "success" || value == null) {
            throw IOException("Layered query failed")
        }
        return LayeredContent.json.decodeFromString<Value>(value.toString())
    }

    private suspend fun fetch(request: Request, limit: Int): ByteArray =
        suspendCancellableCoroutine { transfer ->
            val call = transport.newCall(request)
            transfer.invokeOnCancellation { call.cancel() }
            call.enqueue(object : Callback {
                override fun onFailure(call: Call, exception: IOException) {
                    transfer.resumeWithException(exception)
                }

                override fun onResponse(call: Call, response: Response) {
                    val result = runCatching {
                        response.use {
                            if (!it.isSuccessful) {
                                throw IOException(
                                    "Layered delivery failed (HTTP ${it.code})"
                                )
                            }
                            val source = checkNotNull(it.body).source()
                            if (source.request(
                                    limit.toLong() + 1
                                )
                            ) {
                                throw IOException("Oversized layered response")
                            }
                            source.readByteArray()
                        }
                    }
                    transfer.resumeWith(result)
                }
            })
        }

    companion object {
        fun local(value: String): LayeredContentClient? {
            val origin = runCatching { URI(value) }.getOrNull() ?: return null
            val host = origin.host
            if (origin.scheme != "http" || host !in listOf("127.0.0.1", "localhost") ||
                origin.port !in 1024 until 65535 || origin.rawUserInfo != null ||
                origin.rawQuery != null || origin.rawFragment != null ||
                origin.rawPath !in listOf("", "/")
            ) {
                return null
            }
            return LayeredContentClient(
                origin,
                URI("http", null, host, origin.port + 1, "", null, null)
            )
        }
    }
}
