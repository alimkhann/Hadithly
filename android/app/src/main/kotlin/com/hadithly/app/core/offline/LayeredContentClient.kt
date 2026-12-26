package com.hadithly.app.core.offline

import com.hadithly.app.BuildConfig
import com.hadithly.app.core.data.MeaningSearchReceipt
import java.io.IOException
import java.io.InterruptedIOException
import java.net.SocketException
import java.net.URI
import java.net.UnknownHostException
import java.util.Base64
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resumeWithException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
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

internal fun isLayeredNetworkUnavailable(error: Throwable?): Boolean =
    error is SocketException || error is InterruptedIOException || error is UnknownHostException

internal class LayeredContentClient private constructor(
    private val apiOrigin: URI,
    private val siteOrigin: URI,
    private val account: Account? = null,
    private val admitsPublicReceipts: Boolean = false
) {
    data class Account(
        val subject: String,
        val isCurrent: () -> Boolean,
        val token: suspend () -> String?
    )

    private val supportsTitles = account != null &&
        OfflineModels.appVersionSatisfiesMinimum(BuildConfig.VERSION_NAME, "0.1.1")

    val canRefreshLocalTitleVariant: Boolean
        get() = supportsTitles && apiOrigin.scheme == "http"

    private val transport = OkHttpClient.Builder()
        .followRedirects(false)
        .followSslRedirects(false)
        .callTimeout(6, TimeUnit.SECONDS)
        .build()

    suspend fun catalog(after: String?): LayeredCatalogPage =
        query<LayeredCatalogPage>("listLayeredCatalog", 32 * 1024) {
            if (after != null) put("after", after)
        }.also { page ->
            if (!page.items.all { permitsSubject(it.protectedAccountSubject) }) throw denied()
        }

    suspend fun selection(
        collection: String,
        locale: String?,
        expectedArabicDigest: String? = null
    ): LayeredSelection? = query<LayeredSelection?>("getLayeredManifest", 272 * 1024) {
        put("collectionId", collection)
        if (locale != null) put("locale", locale)
        if (supportsTitles && locale == "en") put("translatedOutlineVersion", 1)
        if (expectedArabicDigest != null) put("expectedArabicContentSHA256", expectedArabicDigest)
    }.also { selection ->
        if (selection != null && (
                !permits(selection.arabic.access) ||
                    selection.translation?.access?.let(::permits) == false
                )
        ) {
            throw denied()
        }
    }

    class DefaultCoverageUnavailable : IOException("Default translation coverage is not supported")

    suspend fun defaultTranslationCoverage(
        candidates: Map<String, String>,
        locale: String
    ): List<LayeredReadingCoverage> {
        require(candidates.size <= 8)
        return query(
            "getLayeredDefaultTranslationCoverage",
            16 * 1024,
            captureFunctionFailure = true
        ) {
            put("locale", locale)
            put(
                "candidates",
                kotlinx.serialization.json.JsonArray(
                    candidates.toSortedMap().map { (collection, digest) ->
                        buildJsonObject {
                            put("collectionId", collection)
                            put("arabicManifestSHA256", digest)
                        }
                    }
                )
            )
            if (supportsTitles && locale == "en") put("translatedOutlineVersion", 1)
        }
    }

    suspend fun readingTranslation(
        base: String,
        locale: String,
        expected: String?
    ): LayeredReadingSelection = query<LayeredReadingSelection>(
        "getLayeredReadingTranslation",
        272 * 1024
    ) {
        put("arabicManifestSHA256", base)
        put("locale", locale)
        if (supportsTitles && locale == "en") put("translatedOutlineVersion", 1)
        if (expected != null) put("expectedTranslationManifestSHA256", expected)
    }.also { response ->
        if (response.translation?.access?.let(::permits) == false) throw denied()
    }

    suspend fun check(arabicDigest: String, translationDigest: String?): LayeredInstalledAccess? {
        val access = try {
            query<LayeredInstalledAccess?>("getLayeredInstalledAccess", 4096) {
                put("arabicManifestSHA256", arabicDigest)
                if (translationDigest != null) put("translationManifestSHA256", translationDigest)
            }
        } catch (_: AccessRejected) {
            requireCurrentAccount()
            return null
        }
        return access?.takeIf { permits(it.arabic) && it.translation?.let(::permits) != false }
    }

    suspend fun localeCoverage(
        arabicDigest: String,
        after: String?,
        includeCoverage: Boolean = false
    ): LayeredLocalePage {
        suspend fun load(withCoverage: Boolean): LayeredLocalePage = query(
            "listLayeredLocales",
            96 * 1024,
            captureFunctionFailure = withCoverage
        ) {
            put("arabicManifestSHA256", arabicDigest)
            put("includeAlternatives", true)
            if (withCoverage) put("includeCoverage", true)
            if (supportsTitles) put("translatedOutlineVersion", 1)
            if (after != null) put("after", after)
        }
        if (!includeCoverage) return load(false)
        return try {
            load(true)
        } catch (_: UnsupportedCoverage) {
            load(false)
        }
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

    // The factories already validate the configured endpoint pair; the server still grants
    // semantic access for this exact account, manifest and locale.
    fun permitsMeaningRequest(
        access: LayeredAccess,
        now: Long = System.currentTimeMillis()
    ): Boolean = permits(access) && access.allowsReading(now) &&
        (apiOrigin.scheme == "http" || (apiOrigin.scheme == "https" && account != null))

    suspend fun meaningLocales(access: LayeredAccess): List<String> {
        if (!permitsMeaningRequest(access)) return emptyList()
        val locales = query<List<String>>("getMeaningLocales", 256) {
            put("arabicManifestSHA256", access.manifestSHA256)
        }
        return locales.takeIf { permitsMeaningRequest(access) }.orEmpty()
    }

    @kotlinx.serialization.Serializable
    data class MeaningHit(
        val manifestSHA256: String,
        val canonicalId: String,
        val number: Int,
        val expiresAt: Double,
        val meaningReceipt: String
    )

    suspend fun meaning(query: String, locale: String, access: LayeredAccess): MeaningHit? {
        if (!permitsMeaningRequest(access)) return null
        val body = buildJsonObject {
            put("query", query)
            put("locale", locale)
            put("manifestSHA256", access.manifestSHA256)
        }
        val builder = Request.Builder().url(siteOrigin.resolve("/content/meaning").toString())
            .post(body.toString().toRequestBody("application/json".toMediaType()))
        localQaKey(apiOrigin)?.let { builder.header("X-Hadithly-Local-QA", it) }
        val bytes = request(builder.build(), 1024)
        if (!permitsMeaningRequest(access)) return null
        return LayeredContent.json.decodeFromString<MeaningHit?>(bytes.decodeToString())
            ?.takeIf { LayeredContent.isDigest(it.meaningReceipt) }
    }

    suspend fun validateMeaningAccess(
        access: LayeredAccess,
        receipt: MeaningSearchReceipt
    ): Boolean {
        if (!permitsMeaningRequest(access) || !receipt.isValid) return false
        val approved = query<Boolean>("validateMeaningAccess", 256) {
            put("arabicManifestSHA256", access.manifestSHA256)
            put("locale", receipt.locale)
            put("meaningReceipt", receipt.value)
        }
        return approved && permitsMeaningRequest(access)
    }

    suspend fun searchIndexes(
        arabic: LayeredAccess,
        translation: String?,
        locale: String
    ): List<LayeredHostedSearch> {
        val rows = query<List<LayeredHostedSearch>>("getLayeredSearchIndexes", 8192) {
            put("arabicManifestSHA256", arabic.manifestSHA256)
            if (translation != null) put("translationManifestSHA256", translation)
            put("locale", locale)
        }
        require(
            rows.size <= 2 && rows.map(LayeredHostedSearch::locale).distinct().size == rows.size
        )
        for (row in rows) {
            row.index.validate()
            val digest = row.access.manifestSHA256
            require(
                permits(row.access) && row.access.allowsReading(System.currentTimeMillis()) &&
                    digest == row.index.manifestSHA256 && when (row.locale) {
                        "ar" -> digest == arabic.manifestSHA256
                        locale -> translation == null || translation == digest
                        else -> false
                    }
            ) { "Hosted search data does not match the selected edition" }
        }
        return rows
    }

    suspend fun artifact(
        receipt: LayeredArtifact,
        arabic: LayeredAccess,
        layer: LayeredAccess
    ): ByteArray {
        if (!permits(arabic) || !permits(layer)) throw denied()
        val parts = listOf(arabic.manifestSHA256, layer.manifestSHA256, receipt.sha256)
        require(parts.all(LayeredContent::isDigest) && receipt.isValid(2 * 1024 * 1024))
        val path = "/content/layered/" + parts.joinToString("/")
        val productionKey = "pk_live_" + Base64.getEncoder().withoutPadding()
            .encodeToString("clerk.hadithly.app$".toByteArray(Charsets.US_ASCII))
        val direct = directArtifactOrigin(
            siteOrigin,
            BuildConfig.LAYERED_EDGE_DEV_SITE,
            BuildConfig.LAYERED_EDGE_PRODUCTION_SITE,
            developmentEnabled = account != null && BuildConfig.DEBUG && !BuildConfig.AUTOMATION &&
                BuildConfig.CLERK_PUBLISHABLE_KEY.startsWith("pk_test_"),
            productionEnabled = account != null && !BuildConfig.DEBUG && !BuildConfig.AUTOMATION &&
                BuildConfig.LAYERED_EDGE_PRODUCTION_ENABLED &&
                BuildConfig.CLERK_PUBLISHABLE_KEY == productionKey
        )
        if (direct != null) {
            val bytes = try {
                request(
                    Request.Builder().url(direct.resolve(path).toString()).build(),
                    receipt.byteSize
                )
            } catch (status: DeliveryStatus) {
                if (!canFallbackFromDirectArtifact(status.code)) throw status
                null
            } catch (error: IOException) {
                if (!isLayeredNetworkUnavailable(error)) throw error
                null
            }
            if (bytes != null) {
                receipt.verify(bytes)
                return bytes
            }
            currentCoroutineContext().ensureActive()
            requireCurrentAccount()
        }
        val url = siteOrigin.resolve(path)
        val artifact = Request.Builder().url(url.toString())
        localQaKey(apiOrigin)?.let { artifact.header("X-Hadithly-Local-QA", it) }
        val bytes = request(artifact.build(), receipt.byteSize)
        receipt.verify(bytes)
        return bytes
    }

    private suspend inline fun <reified Value> query(
        name: String,
        limit: Int,
        captureFunctionFailure: Boolean = false,
        arguments: kotlinx.serialization.json.JsonObjectBuilder.() -> Unit
    ): Value {
        val body = buildJsonObject {
            put("path", "layeredContent:$name")
            put("format", "convex_encoded_json")
            put(
                "args",
                buildJsonObject {
                    put("schemaVersion", 3)
                    localQaKey(apiOrigin)?.let { put("localQaKey", it) }
                    arguments()
                }
            )
        }
        val request = Request.Builder().url(apiOrigin.resolve("/api/query").toString())
            .post(body.toString().toRequestBody("application/json".toMediaType())).build()
        val bytes = try {
            request(request, limit, captureFunctionFailure)
        } catch (error: ConvexFunctionFailure) {
            throw queryFailure(name, error.detail)
        }
        val result: JsonObject = LayeredContent.json
            .parseToJsonElement(bytes.decodeToString(throwOnInvalidSequence = true)).jsonObject
        val value = result["value"]
        if (result["status"]?.jsonPrimitive?.content != "success" || value == null) {
            val message = if (result["status"]?.jsonPrimitive?.content == "error") {
                result["errorMessage"]?.jsonPrimitive?.content.orEmpty()
            } else {
                ""
            }
            throw queryFailure(name, message)
        }
        return LayeredContent.json.decodeFromString<Value>(value.toString())
    }

    fun permits(access: LayeredAccess): Boolean = permitsSubject(access.protectedAccountSubject)

    fun permitsSubject(subject: String?): Boolean =
        subject == account?.subject || (admitsPublicReceipts && subject == null)

    fun requireCurrentAccount() {
        if (account?.isCurrent?.invoke() == false) throw denied()
    }

    private class ConvexFunctionFailure(val detail: String) : IOException("Layered query failed")
    private class UnsupportedCoverage : IOException("Publisher coverage is not supported")

    private fun queryFailure(name: String, message: String): IOException = when {
        name == "getLayeredDefaultTranslationCoverage" && missingDefaultCoverageQuery(message) ->
            DefaultCoverageUnavailable()
        name == "listLayeredLocales" && unsupportedPublisherCoverage(
            message
        ) -> UnsupportedCoverage()
        else -> IOException("Layered query failed")
    }
    private class AccessRejected : IOException("Layered account access was rejected")
    private class DeliveryStatus(val code: Int) :
        IOException("Layered delivery failed (HTTP $code)")

    private fun denied() = IOException("Layered account access is unavailable")

    private suspend fun request(
        request: Request,
        limit: Int,
        captureFunctionFailure: Boolean = false
    ): ByteArray {
        requireCurrentAccount()
        val authorized = if (account == null) {
            request
        } else {
            val token =
                account.token()?.takeIf { it.length <= 8192 && bearer.matches(it) }
                    ?: throw denied()
            requireCurrentAccount()
            request.newBuilder().header("Authorization", "Bearer " + token).build()
        }
        return fetch(authorized, limit, captureFunctionFailure).also { requireCurrentAccount() }
    }

    private suspend fun fetch(
        request: Request,
        limit: Int,
        captureFunctionFailure: Boolean = false
    ): ByteArray = suspendCancellableCoroutine { transfer ->
        val call = transport.newCall(request)
        transfer.invokeOnCancellation { call.cancel() }
        call.enqueue(object : Callback {
            override fun onFailure(call: Call, e: IOException) {
                transfer.resumeWithException(e)
            }

            override fun onResponse(call: Call, response: Response) {
                val result = runCatching {
                    response.use {
                        if (it.code == 403) throw AccessRejected()
                        val captured = captureFunctionFailure && it.code == 560
                        if (!it.isSuccessful && !captured) {
                            throw DeliveryStatus(it.code)
                        }
                        val source = checkNotNull(it.body).source()
                        val responseLimit = if (captured) minOf(limit, 8192) else limit
                        if (source.request(
                                responseLimit.toLong() + 1
                            )
                        ) {
                            throw IOException("Oversized layered response")
                        }
                        val bytes = source.readByteArray()
                        if (captured) {
                            val failure = runCatching {
                                LayeredContent.json.parseToJsonElement(
                                    bytes.decodeToString(throwOnInvalidSequence = true)
                                )
                                    .jsonObject
                            }.getOrNull()
                            if (failure?.get("status")?.jsonPrimitive?.content == "error") {
                                throw ConvexFunctionFailure(
                                    failure["errorMessage"]?.jsonPrimitive?.content.orEmpty()
                                )
                            }
                            throw DeliveryStatus(it.code)
                        }
                        bytes
                    }
                }
                transfer.resumeWith(result)
            }
        })
    }

    companion object {
        internal fun missingDefaultCoverageQuery(message: String): Boolean = message.contains(
            "Could not find public function for 'layeredContent:getLayeredDefaultTranslationCoverage'."
        )

        internal fun unsupportedPublisherCoverage(message: String): Boolean = message.contains(
            "ArgumentValidationError: Object contains extra field `includeCoverage` that is not in the validator."
        )

        private val hostedDomain = Regex("^[a-z0-9-]+(?:\\.[a-z0-9-]+)?\\.convex\\.cloud$")
        private val bearer = Regex("^[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+\\.[A-Za-z0-9_-]+$")

        internal fun directArtifactOrigin(
            site: URI,
            development: String?,
            production: String?,
            developmentEnabled: Boolean,
            productionEnabled: Boolean
        ): URI? {
            val developmentSite = "https://festive-cobra-664.eu-west-1.convex.site"
            val productionSite = "https://giddy-ox-648.eu-west-1.convex.site"
            return when {
                developmentEnabled && development == developmentSite &&
                    site.toString() == developmentSite ->
                    URI("https://content-dev.hadithly.app")
                productionEnabled && production == productionSite &&
                    site.toString() == productionSite ->
                    URI("https://content.hadithly.app")
                else -> null
            }
        }

        internal fun canFallbackFromDirectArtifact(status: Int): Boolean =
            status == 404 || status == 503

        private fun localQaKey(origin: URI): String? = BuildConfig.LOCAL_QA_KEY.takeIf {
            BuildConfig.DEBUG && !BuildConfig.AUTOMATION && origin.scheme == "http" &&
                origin.toString() == BuildConfig.CONVEX_URL && it.matches(Regex("[0-9a-f]{64}"))
        }

        fun local(value: String): LayeredContentClient? {
            val origin = developmentAccountOrigin(value) ?: return null
            val host = origin.host
            if (host !in listOf("127.0.0.1", "localhost") && localQaKey(origin) == null) {
                return null
            }
            return LayeredContentClient(
                origin,
                URI("http", null, host, origin.port + 1, "", null, null)
            )
        }

        internal fun permitsDevelopmentAccount(
            value: String,
            debug: Boolean,
            automation: Boolean,
            enabled: Boolean,
            clerkKey: String
        ): Boolean = debug && !automation && enabled && clerkKey.startsWith("pk_test_") &&
            developmentAccountOrigin(value) != null

        private fun developmentAccountOrigin(value: String): URI? {
            val origin = runCatching { URI(value) }.getOrNull() ?: return null
            if (origin.scheme != "http" || origin.port !in 1024 until 65535 ||
                origin.rawUserInfo != null || origin.rawQuery != null ||
                origin.rawFragment != null ||
                origin.rawPath !in listOf("", "/")
            ) {
                return null
            }
            val host = origin.host ?: return null
            if (host == "127.0.0.1" || host == "localhost") return origin
            val parts = host.split('.').mapNotNull(String::toIntOrNull)
            if (parts.size != 4 || parts.any { it !in 0..255 } ||
                parts.joinToString(".") != host
            ) {
                return null
            }
            val privateAddress = parts[0] == 10 || parts[0] == 172 && parts[1] in 16..31 ||
                parts[0] == 192 && parts[1] == 168
            return origin.takeIf { privateAddress }
        }

        fun developmentAccount(value: String, account: Account): LayeredContentClient? {
            val origin = developmentAccountOrigin(value) ?: return null
            if (account.subject.isEmpty()) return null
            return LayeredContentClient(
                origin,
                URI("http", null, origin.host, origin.port + 1, "", null, null),
                account,
                admitsPublicReceipts = true
            )
        }

        fun hosted(value: String, account: Account): LayeredContentClient? {
            val origin = runCatching { URI(value) }.getOrNull() ?: return null
            val host = origin.host ?: return null
            if (origin.scheme != "https" || !hostedDomain.matches(host) || origin.port != -1 ||
                origin.rawUserInfo != null || origin.rawQuery != null ||
                origin.rawFragment != null || origin.rawPath !in listOf("", "/") ||
                account.subject.isEmpty()
            ) {
                return null
            }
            val site = URI("https", null, host.removeSuffix(".cloud") + ".site", -1, "", null, null)
            return LayeredContentClient(origin, site, account)
        }
    }
}
