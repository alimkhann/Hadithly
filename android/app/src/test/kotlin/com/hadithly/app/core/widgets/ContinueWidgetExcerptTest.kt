package com.hadithly.app.core.widgets

import com.hadithly.app.core.data.ReadingPosition
import com.hadithly.app.core.data.ReadingPositionAnchor
import com.hadithly.app.core.preferences.ReaderPreferences
import com.hadithly.app.core.preferences.UnifiedReadingProfile
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class ContinueWidgetExcerptTest {
    private val position = ReadingPosition(
        anchor = ReadingPositionAnchor("sunnah_now", "bukhari", "1"),
        contentVersion = "cv1:verified", volumeId = "volume-1", pageKey = "pg1:verified",
        displayPageIndex = 1.0, rawPageOffset = 0.0, normalizedOffset = 0.0,
        layoutSignature = "ls1:verified", updatedAt = 100.0
    )
    private val scope = readingWidgetScopeDigest("subject-a", "session-a")
    private val prefs = ReaderPreferences(translationLocale = "ru")
    private val profile = UnifiedReadingProfile().forReference("bukhari")
    private val key = continueDisplayKey(prefs, profile)
    private val excerpt =
        ContinueWidgetExcerpt(
            scope, position.continueWidgetKey(), "bukhari", "bukhari",
            key,
            "ru",
            "fixture-only",
            "fixture-only translation",
            true,
            "sahih",
            "verified grade fixture",
            "base", null, 2000, 1000
        )
    private val snapshot =
        ContinueWidgetSnapshot(
            "Bukhari 1",
            locale = "en",
            updatedAt = 100,
            scope = scope,
            positionKey = position.continueWidgetKey(),
            collectionSlug = "bukhari"
        )

    @Test fun scopesAnchorEditionAndExpiryMustAllMatch() {
        assertTrue(excerpt.matches(snapshot, scope, key, 1999))
        assertFalse(excerpt.matches(snapshot, scope, key, 2000))
        assertFalse(excerpt.matches(snapshot, "different account", key, 1999))
        assertFalse(excerpt.matches(snapshot.copy(scope = "different account"), scope, key, 1999))
        assertFalse(
            excerpt.matches(
                snapshot.copy(
                    positionKey = position.copy(pageKey = "pg1:other").continueWidgetKey()
                ),
                scope,
                key,
                1999
            )
        )
        assertFalse(excerpt.matches(snapshot.copy(unavailable = true), scope, key, 1999))
        assertFalse(excerpt.matches(snapshot.copy(collectionSlug = "muslim"), scope, key, 1999))
        assertFalse(excerpt.matches(snapshot.copy(positionKey = null), scope, key, 1999))
        assertFalse(excerpt.matches(null, scope, key, 1999))
    }

    @Test fun localeVisibilityAndEditionPreferencesImmediatelyInvalidatePriorText() {
        assertFalse(
            excerpt.matches(
                snapshot,
                scope,
                continueDisplayKey(prefs.copy(translationLocale = "kk"), profile),
                1999
            )
        )
        assertFalse(
            excerpt.matches(
                snapshot,
                scope,
                continueDisplayKey(prefs.copy(arabicVisible = false), profile),
                1999
            )
        )
        assertFalse(
            excerpt.matches(
                snapshot,
                scope,
                continueDisplayKey(prefs, profile.copy(fillsMissing = true)),
                1999
            )
        )
        assertFalse(
            excerpt.matches(
                snapshot,
                scope,
                continueDisplayKey(prefs, profile.forReference("other")),
                1999
            )
        )
    }

    @Test fun resumeIdentityDoesNotChangeForSameHadithOffset() {
        assertEquals(
            position.continueWidgetKey(),
            position.copy(updatedAt = 999.0, rawPageOffset = 10.0).continueWidgetKey()
        )
        assertNotEquals(
            position.continueWidgetKey(),
            position.copy(anchor = position.anchor.copy(providerHadithId = "2")).continueWidgetKey()
        )
        assertNotEquals(
            position.continueWidgetKey(),
            position.copy(contentVersion = "cv1:new").continueWidgetKey()
        )
    }

    @Test fun previewNeverAssemblesTextAndTruncatesAtAUnicodeBoundary() {
        assertNull(boundedWidgetExcerpt("   "))
        assertEquals("exact", boundedWidgetExcerpt(" exact "))
        val text = "abcdefghij 😀 more trailing words"
        val preview = requireNotNull(boundedWidgetExcerpt(text, 13))
        assertTrue(preview.endsWith("…"))
        assertTrue(text.startsWith(preview.dropLast(1)))
        assertFalse(Character.isHighSurrogate(preview[preview.length - 2]))
    }
}
