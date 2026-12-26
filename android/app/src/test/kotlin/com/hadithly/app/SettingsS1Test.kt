package com.hadithly.app

import com.clerk.api.network.model.error.ClerkErrorResponse
import com.clerk.api.network.model.error.Error
import com.clerk.api.network.serialization.ClerkResult
import com.hadithly.app.core.data.SubscriptionStatusResult
import com.hadithly.app.features.settings.ProfileAvatarStyle
import com.hadithly.app.features.settings.ProfileNotice
import com.hadithly.app.features.settings.SettingsDeletionCopy
import com.hadithly.app.features.settings.SettingsDestination
import com.hadithly.app.features.settings.SettingsExport
import com.hadithly.app.features.settings.SettingsLinks
import com.hadithly.app.features.settings.SettingsSubscription
import com.hadithly.app.features.settings.profileUsernameFailure
import java.util.Calendar
import java.util.TimeZone
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

/**
 * S1 gate: every Settings row resolves to a finished destination, deletion
 * keeps its separate subscription warning, and export filenames stay stable.
 * Mirrors iOS SettingsS1Tests.
 */
class SettingsS1Test {
    @Test fun profileAvatarUrlsRequireClerkOrVerifiedGoogleHost() {
        assertTrue(ProfileAvatarStyle.safeUrl("https://img.clerk.com/a") != null)
        assertNull(ProfileAvatarStyle.safeUrl("https://lh3.googleusercontent.com/a"))
        assertTrue(ProfileAvatarStyle.safeUrl("https://lh3.googleusercontent.com/a", true) != null)
        listOf(
            "http://img.clerk.com/a",
            "https://img.clerk.com.evil.example/a",
            "https://user@img.clerk.com/a"
        ).forEach {
            assertNull(ProfileAvatarStyle.safeUrl(it, true))
        }
        assertEquals(ProfileAvatarStyle.PERSON, ProfileAvatarStyle.current(null))
    }

    @Test fun profileFailuresUseCodesAndBoundUnknownDetails() {
        for (code in listOf(
            "form_username_in_use",
            "form_identifier_exists",
            "unknown_provider_code"
        )) {
            val failure = ClerkResult.Failure(
                error = ClerkErrorResponse(
                    errors = listOf(
                        Error(
                            message = "Synthetic provider diagnostic %@",
                            longMessage = "Private detail",
                            code = code
                        )
                    )
                )
            )
            val expected = if (code ==
                "unknown_provider_code"
            ) {
                ProfileNotice.RETRY
            } else {
                ProfileNotice.UNAVAILABLE
            }
            assertEquals(expected, profileUsernameFailure(failure))
        }
        assertEquals(ProfileNotice.RETRY, profileUsernameFailure(null))
        assertEquals(
            ProfileNotice.RETRY,
            profileUsernameFailure(
                ClerkResult.Failure(
                    error = null,
                    throwable = java.io.IOException("Synthetic private detail")
                )
            )
        )
    }

    @Test
    fun everyDestinationHasTitleSubtitleAndTestTag() {
        SettingsDestination.entries.forEach { destination ->
            assertTrue(destination.id, destination.title.isNotEmpty())
            assertTrue(destination.id, destination.subtitle.isNotEmpty())
            assertEquals("settings.row.${destination.id}", destination.testTag)
        }
    }

    @Test
    fun requiredS1DestinationsExist() {
        val ids = SettingsDestination.entries.map { it.id }.toSet()
        listOf(
            "appearance", "appLanguage", "hadithTranslation",
            "offlineStorage", "notifications", "subscription",
            "privacyAndData", "helpAndSupport", "aboutAndLegal",
            "readingAndType"
        ).forEach { required ->
            assertTrue("missing destination $required", ids.contains(required))
        }
    }

    @Test
    fun deletionKeepsSeparateSubscriptionWarning() {
        assertTrue(SettingsDeletionCopy.SUBSCRIPTION_WARNING.contains("subscription", ignoreCase = true))
        assertTrue(SettingsDeletionCopy.MESSAGE.contains("cannot be undone", ignoreCase = true))
        assertFalse("message must not absorb store warning", SettingsDeletionCopy.MESSAGE.contains("Play Store"))
    }

    @Test
    fun exportFileNameIsStableAndDated() {
        val calendar = Calendar.getInstance(TimeZone.getTimeZone("UTC")).apply {
            set(2026, Calendar.SEPTEMBER, 17, 0, 0, 0)
            set(Calendar.MILLISECOND, 0)
        }
        assertEquals("hadithly-export-2026-09-17.json", SettingsExport.fileName(calendar.time))
    }

    @Test
    fun exportForbiddenFragmentsCoverDeviceAndForeignData() {
        assertTrue(SettingsExport.forbiddenFragments.contains("pushTokens"))
        assertTrue(SettingsExport.forbiddenFragments.contains("adminAuditLog"))
    }

    @Test
    fun externalLinksStayOnHadithlyApp() {
        listOf(
            SettingsLinks.PRIVACY,
            SettingsLinks.TERMS,
            SettingsLinks.SUPPORT,
            SettingsLinks.DELETE_ACCOUNT_INFO,
        ).forEach { url ->
            assertTrue(url, url.startsWith("https://hadithly.app"))
        }
    }

    @Test
    fun subscriptionPlanIsBoundToTheAccountAndFiniteDeadline() {
        val paid = SubscriptionStatusResult(
            accountId = "owner",
            subscriptionTier = "pro",
            entitlementExpiresAt = 1000.0,
            phase = "grace",
            store = "app_store"
        )
        assertEquals("pro", paid.visibleTo("owner", 999)?.subscriptionTier)
        assertEquals("grace", paid.visibleTo("owner", 999)?.phase)
        assertEquals("free", paid.visibleTo("owner", 1000)?.subscriptionTier)
        assertNull(paid.visibleTo("owner", 1000)?.store)
        assertNull(paid.visibleTo("other", 999))
        val indefinite = paid.copy(entitlementExpiresAt = null)
        assertEquals("free", indefinite.visibleTo("owner", 999)?.subscriptionTier)
        val legacy = paid.copy(accountId = null)
        assertEquals("pro", legacy.visibleTo("owner", 999)?.subscriptionTier)
        assertEquals("free", legacy.visibleTo("owner", 1000)?.subscriptionTier)
    }

    @Test
    fun onlyVerifiedFreeAccountsOpenTheGeneralOffer() {
        val owner = com.hadithly.app.core.data.LibrarySyncSession("session-a", "account-a")
        val anotherSession = owner.copy(id = "session-b")
        val otherAccount = owner.copy(subject = "account-b")
        val free = com.hadithly.app.core.data.SubscriptionStatusResult(
            subscriptionTier = "free",
            phase = "free",
            accountId = owner.subject
        )
        assertTrue(SettingsSubscription.canOpenOffer(free, owner, false))
        assertFalse(
            SettingsSubscription.canOpenOffer(free.copy(phase = "account_conflict"), owner, false)
        )
        assertFalse(
            SettingsSubscription.canOpenOffer(
                free.copy(accountId = otherAccount.subject),
                owner,
                false
            )
        )
        assertFalse(SettingsSubscription.canOpenOffer(free, null, false))
        assertFalse(SettingsSubscription.canOpenOffer(null, owner, false))
        assertFalse(
            SettingsSubscription.canOpenOffer(free.copy(subscriptionTier = "pro"), owner, false)
        )
        assertFalse(
            SettingsSubscription.canOpenOffer(free.copy(subscriptionTier = "trial"), owner, false)
        )
        assertFalse(SettingsSubscription.canOpenOffer(free, owner, true))
        val general = com.hadithly.app.features.purchases.PaywallEntry.General(owner)
        assertTrue(general.permits(owner))
        assertFalse(general.permits(null))
        assertFalse(general.permits(anotherSession))
        assertFalse(general.permits(otherAccount))
        assertTrue(com.hadithly.app.features.purchases.PaywallEntry.Quota.permits(null))
    }

    @Test
    fun subscriptionDisplayNames() {
        assertEquals("Hadithly+", SettingsSubscription.displayName("pro"))
        assertEquals("Hadithly+ trial", SettingsSubscription.displayName("trial"))
        assertEquals("Free", SettingsSubscription.displayName("free"))
        assertEquals("Free", SettingsSubscription.displayName(null))
    }


}
