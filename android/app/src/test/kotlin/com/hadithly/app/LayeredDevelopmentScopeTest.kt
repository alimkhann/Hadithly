package com.hadithly.app

import com.hadithly.app.core.offline.LayeredContentClient
import org.junit.Assert.assertFalse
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

    private fun permitted(value: String) =
        LayeredContentClient.permitsDevelopmentAccount(value, true, false, true, "pk_test_qa")
}
