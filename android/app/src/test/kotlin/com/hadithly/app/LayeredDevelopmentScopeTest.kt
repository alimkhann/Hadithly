package com.hadithly.app

import com.hadithly.app.core.data.EnglishSearchResult
import com.hadithly.app.core.data.MeaningSearchReceipt
import com.hadithly.app.core.offline.LayeredAccess
import com.hadithly.app.core.offline.LayeredContentClient
import com.sun.net.httpserver.HttpServer
import java.io.IOException
import java.net.InetSocketAddress
import java.util.concurrent.atomic.AtomicInteger
import java.util.concurrent.atomic.AtomicReference
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class LayeredDevelopmentScopeTest {
    @Test
    fun defaultCoverageFallbackOnlyForExplicitMissingFunction() {
        assertTrue(
            LayeredContentClient.missingDefaultCoverageQuery(
                "Could not find public function for 'layeredContent:getLayeredDefaultTranslationCoverage'."
            )
        )
        assertFalse(LayeredContentClient.missingDefaultCoverageQuery("Authorization denied."))
        assertFalse(
            LayeredContentClient.missingDefaultCoverageQuery(
                "Could not find public function for 'layeredContent:getLayeredManifest'."
            )
        )
    }

    @Test
    fun olderPublisherCoverageFallbackRequiresAnExactValidatorError() {
        assertTrue(
            LayeredContentClient.unsupportedPublisherCoverage(
                "ArgumentValidationError: Object contains extra field `includeCoverage` that is not in the validator."
            )
        )
        assertFalse(LayeredContentClient.unsupportedPublisherCoverage("Authorization denied."))
        assertFalse(
            LayeredContentClient.unsupportedPublisherCoverage(
                "ArgumentValidationError: Object contains extra field `locale` that is not in the validator."
            )
        )
    }

    @Test
    fun directArtifactOriginRequiresExactEnvironmentAndExplicitOptIn() {
        val dev = "https://festive-cobra-664.eu-west-1.convex.site"
        val prod = "https://giddy-ox-648.eu-west-1.convex.site"
        val devSite = java.net.URI(dev)
        val prodSite = java.net.URI(prod)
        fun resolve(
            site: java.net.URI,
            development: String?,
            production: String?,
            devOn: Boolean,
            prodOn: Boolean
        ) = LayeredContentClient.directArtifactOrigin(site, development, production, devOn, prodOn)
        assertEquals(
            "https://content-dev.hadithly.app",
            resolve(devSite, dev, null, true, false)?.toString()
        )
        assertEquals(
            "https://content.hadithly.app",
            resolve(prodSite, null, prod, false, true)?.toString()
        )
        assertNull(resolve(devSite, dev, null, false, false))
        assertNull(resolve(prodSite, null, prod, false, false))
        assertNull(resolve(devSite, null, prod, false, true))
        assertNull(resolve(prodSite, dev, null, true, false))
        assertNull(resolve(devSite, prod, dev, true, true))
        assertNull(resolve(prodSite, prod, dev, true, true))
        for (config in listOf(null, "", prod + ".evil.invalid", "$prod/", "$prod:443")) {
            assertNull(resolve(prodSite, null, config, false, true))
        }
        assertNull(resolve(java.net.URI("http://127.0.0.1:3211"), dev, prod, true, true))
    }

    @Test
    fun directArtifactFallbackRejectsRedirectsAndOtherFailures() {
        for (status in listOf(
            404,
            503
        )) {
            assertTrue(LayeredContentClient.canFallbackFromDirectArtifact(status))
        }
        for (status in listOf(301, 307, 401, 403, 416, 429, 500)) {
            assertFalse(LayeredContentClient.canFallbackFromDirectArtifact(status))
        }
    }

    @Test
    fun guestLanRequiresTheExactQaBuildEndpoint() {
        val origin = BuildConfig.CONVEX_URL
        if (BuildConfig.LOCAL_QA_KEY.isNotEmpty()) {
            assertTrue(LayeredContentClient.local(origin) != null)
            assertTrue(LayeredContentClient.local("$origin/") == null)
        }
        for (other in listOf("http://10.0.2.2:3298", "http://192.168.1.5:3298")) {
            if (other != origin) assertTrue(LayeredContentClient.local(other) == null)
        }
    }

    @Test
    fun signedHttpRequiresExplicitNonAutomationDebugWithTestClerk() {
        val value = "http://127.0.0.1:3210"
        assertTrue(
            LayeredContentClient.permitsDevelopmentAccount(value, true, false, true, "pk_test_qa")
        )
        assertFalse(
            LayeredContentClient.permitsDevelopmentAccount(value, false, false, true, "pk_test_qa")
        )
        assertFalse(
            LayeredContentClient.permitsDevelopmentAccount(value, true, true, true, "pk_test_qa")
        )
        assertFalse(
            LayeredContentClient.permitsDevelopmentAccount(value, true, false, false, "pk_test_qa")
        )
        assertFalse(
            LayeredContentClient.permitsDevelopmentAccount(
                value,
                true,
                false,
                true,
                "pk_live_release"
            )
        )
    }

    @Test
    fun signedHttpRejectsNonLocalAndAmbiguousOrigins() {
        for (value in listOf(
            "http://10.0.2.2:3210",
            "http://172.31.1.1:3298",
            "http://192.168.0.42:3298"
        )) {
            assertTrue(value, permitted(value))
        }
        for (value in listOf(
            "https://10.0.2.2:3210",
            "http://8.8.8.8:3210",
            "http://172.32.1.1:3210",
            "http://10.000.2.2:3210",
            "http://10.0.2.2:65535",
            "http://10.0.2.2:3210/not-root",
            "http://10.0.2.2:3210?redirect=example.com",
            "http://127.0.0.1@public.example:3210"
        )) {
            assertFalse(value, permitted(value))
        }
    }

    @Test
    fun localSignedReceiptAllowsPublicWithoutWideningHostedOrGuestScope() {
        val account = LayeredContentClient.Account("subject-a", { true }) { null }
        val debug = requireNotNull(
            LayeredContentClient.developmentAccount("http://127.0.0.1:3210", account)
        )
        val hosted = requireNotNull(
            LayeredContentClient.hosted("https://example.convex.cloud", account)
        )
        val guest = requireNotNull(LayeredContentClient.local("http://127.0.0.1:3210"))

        assertTrue(debug.permitsSubject(null))
        assertTrue(debug.permitsSubject("subject-a"))
        assertFalse(debug.permitsSubject("subject-b"))
        assertFalse(hosted.permitsSubject(null))
        assertTrue(hosted.permitsSubject("subject-a"))
        assertFalse(hosted.permitsSubject("subject-b"))
        assertTrue(guest.permitsSubject(null))
        assertFalse(guest.permitsSubject("subject-a"))
    }

    @Test
    fun meaningTransportAcceptsValidatedOriginsOnlyWithExactLiveReceipt() = runBlocking {
        val now = System.currentTimeMillis()
        val digest = "a".repeat(64)
        val expires = now + 60_000.0
        val own = LayeredAccess(digest, expires, "one")
        val foreign = LayeredAccess(digest, expires, "two")
        val publicReceipt = LayeredAccess(digest, expires)
        val expired = LayeredAccess(digest, now.toDouble(), "one")
        val malformed = LayeredAccess("invalid", expires, "one")
        val account = LayeredContentClient.Account("one", { true }) {
            error("Policy checks must not request tokens")
        }
        val hosted =
            requireNotNull(LayeredContentClient.hosted("https://example.convex.cloud", account))
        assertTrue(hosted.permitsMeaningRequest(own, now))
        for (denied in listOf(foreign, publicReceipt, expired, malformed)) {
            assertFalse(hosted.permitsMeaningRequest(denied, now))
        }
        val guest = requireNotNull(LayeredContentClient.local("http://127.0.0.1:18754"))
        assertTrue(guest.permitsMeaningRequest(publicReceipt, now))
        assertFalse(guest.permitsMeaningRequest(own, now))
        val localAccount =
            requireNotNull(
                LayeredContentClient.developmentAccount("http://192.168.1.4:3298", account)
            )
        assertTrue(localAccount.permitsMeaningRequest(own, now))
        assertTrue(localAccount.permitsMeaningRequest(publicReceipt, now))
        assertFalse(localAccount.permitsMeaningRequest(foreign, now))
        assertNull(LayeredContentClient.hosted("https://example.convex.cloud.invalid", account))
        assertNull(LayeredContentClient.local("https://example.convex.cloud"))

        assertTrue(hosted.meaningLocales(foreign).isEmpty())
        assertNull(guest.meaning("synthetic query", "en", own))
        val staleAccount = LayeredContentClient.Account("one", { false }) {
            error("A stale session must not acquire a token")
        }
        val stale =
            requireNotNull(
                LayeredContentClient.hosted("https://example.convex.cloud", staleAccount)
            )
        assertTrue(runCatching { stale.meaningLocales(own) }.exceptionOrNull() is IOException)
    }

    @Test
    fun meaningReceiptValidationUsesOnlyExactReadOnlyCapabilityAndRejectsRevisionChange() =
        runBlocking {
            val digest = "a".repeat(64)
            val receiptValue = "b".repeat(64)
            val approval = AtomicReference<String?>(receiptValue)
            val requests = AtomicInteger(0)
            val server = HttpServer.create(InetSocketAddress("127.0.0.1", 0), 0)
            server.createContext("/api/query") { exchange ->
                try {
                    val input = Json.parseToJsonElement(
                        exchange.requestBody.bufferedReader().use {
                            it.readText()
                        }
                    ).jsonObject
                    val args = input.getValue("args").jsonObject
                    assertEquals("POST", exchange.requestMethod)
                    assertEquals(
                        "layeredContent:validateMeaningAccess",
                        input.getValue("path").jsonPrimitive.content
                    )
                    assertEquals("3", args.getValue("schemaVersion").jsonPrimitive.content)
                    assertEquals(
                        digest,
                        args.getValue("arabicManifestSHA256").jsonPrimitive.content
                    )
                    assertEquals("en", args.getValue("locale").jsonPrimitive.content)
                    assertEquals(
                        receiptValue,
                        args.getValue("meaningReceipt").jsonPrimitive.content
                    )
                    requests.incrementAndGet()
                    val valid =
                        args.getValue("meaningReceipt").jsonPrimitive.content == approval.get()
                    val response = """{"status":"success","value":$valid}""".toByteArray()
                    exchange.sendResponseHeaders(200, response.size.toLong())
                    exchange.responseBody.use { it.write(response) }
                } finally {
                    exchange.close()
                }
            }
            server.start()
            try {
                val client =
                    requireNotNull(
                        LayeredContentClient.local("http://127.0.0.1:${server.address.port}")
                    )
                val access = LayeredAccess(digest, System.currentTimeMillis() + 60_000.0)
                val receipt = MeaningSearchReceipt("en", receiptValue)
                // The fixture exposes no Worker, search or quota route: final quota results need only this read.
                assertTrue(client.validateMeaningAccess(access, receipt))
                approval.set("c".repeat(64))
                assertFalse(client.validateMeaningAccess(access, receipt))
                approval.set(null)
                assertFalse(client.validateMeaningAccess(access, receipt))
                assertFalse(
                    client.validateMeaningAccess(access, MeaningSearchReceipt("en", "invalid"))
                )
                assertFalse(
                    client.validateMeaningAccess(
                        access.copy(protectedAccountSubject = "foreign"),
                        receipt
                    )
                )
                assertEquals(3, requests.get())
            } finally {
                server.stop(0)
            }
        }

    @Test
    fun meaningReceiptCannotBeDecodedAsOrdinaryLexicalSearchMetadata() {
        val receipt = "b".repeat(64)
        val json = Json { ignoreUnknownKeys = true }
        val raw = """{"manifestSHA256":"${"a".repeat(
            64
        )}","canonicalId":"synthetic-passage","number":1,"expiresAt":1000}"""
        assertTrue(
            runCatching {
                json.decodeFromString<LayeredContentClient.MeaningHit>(raw)
            }.isFailure
        )
        val hit = json.decodeFromString<LayeredContentClient.MeaningHit>(
            raw.dropLast(1) + ""","meaningReceipt":"$receipt"}"""
        )
        assertTrue(MeaningSearchReceipt("en", hit.meaningReceipt).isValid)
        val lexical = json.decodeFromString<EnglishSearchResult>(
            """{"canonicalId":"synthetic-passage","meaningReceipt":{"locale":"en","value":"$receipt"}}"""
        )
        assertNull(lexical.meaningReceipt)
    }

    private fun permitted(value: String) =
        LayeredContentClient.permitsDevelopmentAccount(value, true, false, true, "pk_test_qa")
}
