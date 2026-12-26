package com.hadithly.app.features.settings

import com.hadithly.app.core.data.LibrarySyncSession
import com.hadithly.app.core.data.TranslationAllowance
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AiUsageSheetTest {
    @Test fun oldBackendDoesNotFabricateUsageOrDate() {
        val value = AiUsageSnapshot.from(TranslationAllowance(limit = 5.0, remaining = 2.0))!!
        assertEquals(2, value.remaining)
        assertNull(value.used)
        assertNull(value.reserved)
        assertNull(value.windowMs)
        assertNull(value.displayDate(100))
        assertNull(value.refreshAt(100))
    }

    @Test fun decodesActualAndOlderBackendAllowanceContracts() {
        val actual = Json.decodeFromString<TranslationAllowance>(
            """{"limit":100,"remaining":97,"used":2,"reserved":1,"retryAt":null,"windowMs":604800000,"nextCreditAt":1000}"""
        )
        val snapshot = AiUsageSnapshot.from(actual)!!
        assertEquals(97, snapshot.remaining)
        assertEquals(2, snapshot.used)
        assertEquals(1, snapshot.reserved)
        assertEquals(604800000L, snapshot.windowMs)
        assertEquals(1000L, snapshot.displayDate(1))
        val old = Json.decodeFromString<TranslationAllowance>(
            """{"limit":5,"remaining":2,"retryAt":null}"""
        )
        assertNull(old.used)
        assertNull(old.nextCreditAt)
    }

    @Test fun exhaustedDatePrefersActualRetryAndRefreshesAtEarliestKnownCredit() {
        val value = AiUsageSnapshot.from(
            TranslationAllowance(
                limit = 5.0,
                remaining = 0.0,
                retryAt = 300.0,
                used = 5.0,
                reserved = 1.0,
                windowMs = 604800000.0,
                nextCreditAt = 200.0
            )
        )!!
        assertEquals(5, value.used)
        assertEquals(1, value.reserved)
        assertEquals(300L, value.displayDate(100))
        assertTrue(value.isAvailabilityDate(300L))
        val partial = value.copy(retryAt = null)
        assertEquals(200L, partial.displayDate(100))
        assertFalse(partial.isAvailabilityDate(200L))
        assertEquals(200L, value.refreshAt(100))
        assertNull(value.refreshAt(300))
        assertNull(AiUsageSnapshot.from(TranslationAllowance(5.0, 6.0)))
        assertNull(AiUsageSnapshot.from(TranslationAllowance(Double.NaN, 0.0)))
    }

    @Test fun responseCannotCrossAccountOrSameSubjectSessionChange() = runBlocking {
        val owner = LibrarySyncSession("session-a", "subject-a")
        var active: LibrarySyncSession? = owner
        val returned = TranslationAllowance(5.0, 3.0, used = 1.0, reserved = 1.0)
        val ok = readScopedAiUsage(owner, { active }) { subject ->
            assertEquals(owner.subject, subject)
            returned
        }
        assertEquals(3, (ok as AiUsageLoad.Loaded).snapshot.remaining)
        val changed = readScopedAiUsage(owner, { active }) {
            active = LibrarySyncSession("session-b", "subject-a")
            returned
        }
        assertEquals(AiUsageLoad.AccountChanged, changed)
        var fetched = false
        val rejected = readScopedAiUsage(owner, { active }) {
            fetched = true
            returned
        }
        assertEquals(AiUsageLoad.AccountChanged, rejected)
        assertFalse(fetched)
        active = null
        assertEquals(
            AiUsageLoad.AccountChanged,
            readScopedAiUsage(owner, {
                active
            }) { error("must not read") }
        )
    }
}
