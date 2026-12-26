package com.hadithly.app.features.today

import com.hadithly.app.core.data.AuthenticityClaim
import com.hadithly.app.core.data.DailyHadith
import com.hadithly.app.core.data.DailyTranslation
import java.io.IOException
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.test.runTest
import kotlinx.coroutines.withTimeout
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class DailyContentScopeTest {
    private val beforeMidnight = DailyClock(
        Instant.parse("2026-12-26T18:59:45.000Z"),
        ZoneId.of("Asia/Almaty")
    )
    private val afterMidnight = beforeMidnight.copy(instant = Instant.parse("2026-12-26T19:00:00Z"))
    private val oldScope = beforeMidnight.scope("en")
    private val newScope = afterMidnight.scope("en")

    @Test fun localDayAndCacheKeyUseOneCapturedZoneAndInstant() {
        assertEquals(LocalDate.parse("2026-12-26"), oldScope.date)
        assertEquals(LocalDate.parse("2026-12-27"), newScope.date)
        assertEquals(15_000L, beforeMidnight.millisUntilNextMinute())
        assertEquals(60_000L, afterMidnight.millisUntilNextMinute())
        assertEquals("today.daily-hadith.cache.v2:2026-12-26:Asia/Almaty:en", oldScope.cacheKey)
        assertNotEquals(oldScope.cacheKey, newScope.cacheKey)
        assertNotEquals(oldScope.cacheKey, oldScope.copy(zone = ZoneId.of("UTC")).cacheKey)
        assertNotEquals(oldScope.cacheKey, oldScope.copy(locale = "ru").cacheKey)
    }

    @Test fun delayedResultAcrossMidnightDoesNotWriteOrDisplayOldContent() =
        assertDelayedResponseDiscarded(newScope)

    @Test fun delayedResultAcrossTimezoneChangeOnSameDayDoesNotWriteOrDisplayOldContent() =
        assertDelayedResponseDiscarded(beforeMidnight.copy(zone = ZoneId.of("UTC")).scope("en"))

    @Test fun delayedResultAcrossLocaleChangeDoesNotWriteOrDisplayOldContent() =
        assertDelayedResponseDiscarded(oldScope.copy(locale = "ru"))

    @Test fun hiddenHomeDoesNotAcceptAnInFlightResponse() = assertDelayedResponseDiscarded(null)

    @Test fun sameScopeOfflineFallbackAndRetryUseTheExactCachedPassage() = runTest {
        val cache = mutableMapOf<String, DailyHadith>()
        val first = hadith("57")
        val replacement = hadith("58")
        suspend fun load(fetch: suspend (DailyContentScope) -> DailyHadith?) = loadDailyContent(
            oldScope,
            currentScope = { oldScope },
            fetch = fetch,
            readCache = { cache[it.cacheKey] },
            writeCache = { scope, value -> cache[scope.cacheKey] = value }
        )

        assertEquals(DailyPresentation.Ready(first), load { requested ->
            assertEquals(oldScope, requested)
            first
        })
        assertEquals(mapOf(oldScope.cacheKey to first), cache)
        assertEquals(DailyPresentation.Ready(first, offline = true), load { throw IOException("offline") })
        assertEquals(DailyPresentation.Ready(replacement), load { replacement })
        assertEquals(mapOf(oldScope.cacheKey to replacement), cache)
    }

    @Test fun timeoutUsesOnlyTheCurrentScopeCache() = runTest {
        val cached = hadith("57")
        val result = loadDailyContent(
            oldScope,
            currentScope = { oldScope },
            fetch = { withTimeout(10) { awaitCancellation() } },
            readCache = { requested ->
                assertEquals(oldScope.cacheKey, requested.cacheKey)
                cached
            },
            writeCache = { _, _ -> error("timed-out request must not write") }
        )
        assertEquals(DailyPresentation.Ready(cached, offline = true), result)
    }

    @Test fun differentDayOfflineFailureDoesNotUseOldOrUnverifiedLegacyCache() = runTest {
        val cache = mutableMapOf(
            oldScope.cacheKey to hadith("57"),
            "today.daily-hadith.cache.v1:2026-12-27:Asia/Almaty:en" to hadith("99")
        )
        val reads = mutableListOf<String>()
        val result = loadDailyContent(
            newScope,
            currentScope = { newScope },
            fetch = { throw IOException("offline") },
            readCache = { requested ->
                reads += requested.cacheKey
                cache[requested.cacheKey]
            },
            writeCache = { requested, value -> cache[requested.cacheKey] = value }
        )
        assertEquals(DailyPresentation.Failed, result)
        assertEquals(listOf(newScope.cacheKey), reads)
        assertEquals(setOf(oldScope.cacheKey, "today.daily-hadith.cache.v1:2026-12-27:Asia/Almaty:en"), cache.keys)
    }

    @Test fun delayedOfflineCacheReadIsDiscardedAfterScopeChanges() = runTest {
        var current = oldScope
        val readStarted = CompletableDeferred<Unit>()
        val releaseRead = CompletableDeferred<Unit>()
        val result = async {
            loadDailyContent(
                oldScope,
                currentScope = { current },
                fetch = { throw IOException("offline") },
                readCache = {
                    readStarted.complete(Unit)
                    releaseRead.await()
                    hadith("57")
                },
                writeCache = { _, _ -> error("offline request must not write") }
            )
        }
        withTimeout(1_000) { readStarted.await() }
        current = newScope
        releaseRead.complete(Unit)
        assertNull(withTimeout(1_000) { result.await() })
    }

    @Test fun successfulEmptyResponseDoesNotSubstituteCachedContent() = runTest {
        val result = loadDailyContent(
            oldScope,
            currentScope = { oldScope },
            fetch = { null },
            readCache = { error("successful empty response must not use the cache") },
            writeCache = { _, _ -> error("empty response must not write") }
        )
        assertEquals(DailyPresentation.Empty, result)
    }

    private fun assertDelayedResponseDiscarded(changedScope: DailyContentScope?) = runTest {
        var current: DailyContentScope? = oldScope
        val requestStarted = CompletableDeferred<Unit>()
        val response = CompletableDeferred<DailyHadith>()
        val writes = mutableListOf<Pair<DailyContentScope, DailyHadith>>()
        val result = async {
            loadDailyContent(
                oldScope,
                currentScope = { current },
                fetch = { requested ->
                    assertEquals(oldScope, requested)
                    requestStarted.complete(Unit)
                    response.await()
                },
                readCache = { error("old success must not read the cache") },
                writeCache = { requested, value -> writes += requested to value }
            )
        }
        withTimeout(1_000) { requestStarted.await() }
        current = changedScope
        response.complete(hadith("57"))
        assertNull(withTimeout(1_000) { result.await() })
        assertTrue(writes.isEmpty())
    }

    private fun hadith(number: String) = DailyHadith(
        _id = "fixture-$number",
        provider = "sunnah_now",
        canonicalId = "sunnah_now:bukhari:$number",
        providerHadithId = number,
        collectionSlug = "bukhari",
        collectionName = "Sahih al-Bukhari",
        arabicText = "Prepared Arabic $number",
        translation = DailyTranslation("Prepared English $number", "en", "official", "Fixture", false),
        referenceDisplay = "Bukhari $number",
        authenticity = AuthenticityClaim("unverified", claimScope = "none", sourceLabel = "Fixture",
            sourceName = "Fixture", sourceUrl = "", verificationMethod = "unavailable")
    )
}
