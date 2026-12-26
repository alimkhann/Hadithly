package com.hadithly.app

import com.hadithly.app.core.offline.LayeredAccess
import com.hadithly.app.core.offline.LayeredArtifact
import com.hadithly.app.core.offline.LayeredContentClient
import java.io.IOException
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class LayeredDevelopmentScopeTest {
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
    fun edgeRequiresThePinnedDeploymentAndTwoProtectedReceipts() {
        val account = LayeredContentClient.Account("reader", { true }) { null }
        val arabic = LayeredAccess("a".repeat(64), 1.0, "reader")
        val layer = arabic.copy(manifestSHA256 = "b".repeat(64))
        val receipt = LayeredArtifact("c".repeat(64), 123)
        val path = "/content/layered/${arabic.manifestSHA256}/" +
            "${layer.manifestSHA256}/${receipt.sha256}"
        val local = "http://127.0.0.1:3210"
        val edge = "$local|${arabic.manifestSHA256}"
        val client = requireNotNull(LayeredContentClient.developmentAccount(local, account))
        val request = client.artifactRequest(receipt, arabic, layer, edge)
        assertEquals("http://127.0.0.1:3212$path", request.url.toString())
        assertNull(request.header("X-Hadithly-Local-QA"))
        val localhost = "http://localhost:3210"
        val localhostClient = requireNotNull(LayeredContentClient.developmentAccount(localhost, account))
        val localhostPin = "$localhost|${arabic.manifestSHA256}"
        assertEquals(request.url, localhostClient.artifactRequest(receipt, arabic, layer, localhostPin).url)
        val guest = requireNotNull(LayeredContentClient.local(local))
        val public = arabic.copy(protectedAccountSubject = null)
        assertEquals(3211, guest.artifactRequest(receipt, public, public, edge).url.port)
        assertEquals(3211, client.artifactRequest(receipt, public, layer, edge).url.port)
        assertEquals(3211, client.artifactRequest(receipt, arabic, public, edge).url.port)
        assertThrows(IOException::class.java) {
            client.artifactRequest(receipt, arabic, layer.copy(protectedAccountSubject = "x"), edge)
        }
        for (other in listOf("", "$local|${layer.manifestSHA256}", "$edge/", edge.uppercase())) {
            assertEquals(3211, client.artifactRequest(receipt, arabic, layer, other).url.port)
        }
        for (other in listOf("http://localhost:65534", "http://192.168.0.1:3210")) {
            val lan = requireNotNull(LayeredContentClient.developmentAccount(other, account))
            val pin = "$other|${arabic.manifestSHA256}"
            val site = if (other.endsWith(":65534")) 65535 else 3211
            assertEquals(site, lan.artifactRequest(receipt, arabic, layer, pin).url.port)
        }
        val dev = "https://festive-cobra-664.eu-west-1.convex.cloud"
        val hosted = requireNotNull(LayeredContentClient.hosted(dev, account))
        val pin = "$dev|${arabic.manifestSHA256}"
        val hostedRequest = hosted.artifactRequest(receipt, arabic, layer, pin)
        assertEquals("https://content-dev.hadithly.app$path", hostedRequest.url.toString())
        val prod = "https://giddy-ox-648.eu-west-1.convex.cloud"
        val release = requireNotNull(LayeredContentClient.hosted(prod, account))
        for (other in listOf(pin, "$prod|${arabic.manifestSHA256}")) {
            val url = release.artifactRequest(receipt, arabic, layer, other).url
            assertEquals("giddy-ox-648.eu-west-1.convex.site", url.host)
        }
    }

    private fun permitted(value: String) =
        LayeredContentClient.permitsDevelopmentAccount(value, true, false, true, "pk_test_qa")
}
