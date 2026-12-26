package com.hadithly.app.features.auth

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class AuthProviderIdentityTest {
    @Test fun onlyClerkOAuthStrategyShowsLastUsed() {
        assertEquals(AuthProviderIdentity.GOOGLE, AuthProviderIdentity.lastUsed("oauth_google"))
        assertEquals(AuthProviderIdentity.APPLE, AuthProviderIdentity.lastUsed("oauth_apple"))
        for (unknown in listOf(
            null,
            "",
            "google",
            "password",
            "email_code",
            "oauth_github",
            "guest"
        )) {
            assertNull(AuthProviderIdentity.lastUsed(unknown))
        }
    }

    @Test fun connectedOnlyMapsActualKnownVerifiedProvidersWithoutDuplicates() {
        assertEquals(
            listOf(AuthProviderIdentity.GOOGLE, AuthProviderIdentity.APPLE),
            AuthProviderIdentity.connected(
                listOf("oauth_apple", "google", "oauth_google", "github")
            )
        )
        assertEquals(emptyList<AuthProviderIdentity>(), AuthProviderIdentity.connected(emptyList()))
        assertEquals(
            emptyList<AuthProviderIdentity>(),
            AuthProviderIdentity.connected(listOf("test@gmail.com", "appleid@example.com"))
        )
    }
}
