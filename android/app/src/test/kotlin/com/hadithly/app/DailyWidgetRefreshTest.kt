package com.hadithly.app

import com.hadithly.app.core.widgets.DailyWidgetPayload
import com.hadithly.app.core.widgets.DailyWidgetRefresh
import com.hadithly.app.core.widgets.DailyWidgetSnapshot
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class DailyWidgetRefreshTest {
    private val both = DailyWidgetRefresh.Key("en", true, true, "Asia/Almaty")
    private val arabic = both.copy(translationVisible = false)

    @Test
    fun `same locale visibility change rejects obsolete snapshot writers`() {
        var current = both
        val owner = DailyWidgetRefresh { current }
        val oldSuccess = requireNotNull(owner.begin(both))
        val oldNull = requireNotNull(owner.begin(both))
        val oldFailure = requireNotNull(owner.begin(both))
        current = arabic
        val new = requireNotNull(owner.begin(arabic))
        var snapshot: String? = null
        assertTrue(owner.complete(new) { snapshot = "Arabic" })
        assertFalse(owner.complete(oldSuccess) { snapshot = "Both" })
        assertFalse(owner.complete(oldNull) { snapshot = null })
        assertFalse(owner.complete(oldFailure) { snapshot = "Offline" })
        assertEquals("Arabic", snapshot)
        assertNull(owner.begin(both))
    }

    @Test
    fun `identical key after another request does not revive original ownership`() {
        var current = both
        val owner = DailyWidgetRefresh { current }
        val first = requireNotNull(owner.begin(both))
        current = arabic
        val middle = requireNotNull(owner.begin(arabic))
        current = both
        val last = requireNotNull(owner.begin(both))
        assertFalse(owner.complete(first) { error("Stale first request") })
        assertFalse(owner.complete(middle) { error("Stale middle request") })
        assertTrue(owner.complete(last) {})
        assertFalse(owner.complete(last) { error("Already completed") })
    }

    @Test
    fun `cached Today failure does not displace active Settings refresh`() {
        val owner = DailyWidgetRefresh { arabic }
        val settings = requireNotNull(owner.begin(arabic))
        assertNull(owner.begin(arabic, offline = true))
        assertTrue(owner.isCurrent(settings))
        assertTrue(owner.complete(settings) {})
        assertTrue(owner.begin(arabic, offline = true) != null)
    }

    @Test
    fun `older Today cannot downgrade a completed Settings refresh of the same key`() {
        val owner = DailyWidgetRefresh { arabic }
        val settings = requireNotNull(owner.begin(arabic))
        val today = owner.observe(arabic)
        assertTrue(owner.complete(settings) {})
        assertNull(owner.begin(arabic, offline = true, observation = today))
        assertNull(owner.begin(arabic, observation = today))
        val freshToday = owner.observe(arabic)
        assertTrue(owner.begin(arabic, offline = true, observation = freshToday) != null)
    }

    @Test
    fun `returned payload cannot bypass latest request visibility`() {
        val payload = DailyWidgetPayload(
            collectionSlug = "bukhari",
            providerHadithId = "1",
            reference = "Bukhari · 1",
            text = "",
            locale = "en",
            arabicVisible = true,
            translationVisible = false,
            isAI = false,
            sourceScope = "Sahih collection scope",
            localDate = "2026-12-18",
            timezone = "Asia/Almaty",
            updatedAt = 1_000.0
        )
        assertTrue(arabic.matches(payload))
        assertFalse(both.matches(payload))
        assertFalse(arabic.matches(payload.copy(timezone = "UTC")))
    }

    @Test
    fun `offline cache must match language visibility and timezone`() {
        val snapshot = DailyWidgetSnapshot(
            collectionSlug = "bukhari",
            providerHadithId = "1",
            reference = "Bukhari · 1",
            text = "",
            locale = "en",
            arabicVisible = true,
            translationVisible = false,
            isAI = false,
            sourceScope = "Sahih collection scope",
            localDate = "2026-12-18",
            timezone = "Asia/Almaty",
            isOffline = false,
            updatedAt = 1_000L
        )
        assertTrue(arabic.matches(snapshot))
        assertFalse(both.matches(snapshot))
        assertFalse(arabic.copy(arabicVisible = false).matches(snapshot))
        assertFalse(arabic.copy(locale = "ar").matches(snapshot))
        assertFalse(arabic.copy(timezone = "UTC").matches(snapshot))
    }
}
