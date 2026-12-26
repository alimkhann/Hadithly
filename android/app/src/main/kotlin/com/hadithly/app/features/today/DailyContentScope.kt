package com.hadithly.app.features.today

import com.hadithly.app.core.data.DailyHadith
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive

internal data class DailyContentScope(
    val locale: String,
    val date: LocalDate,
    val zone: ZoneId
) {
    val cacheKey: String
        get() = "today.daily-hadith.cache.v2:$date:${zone.id}:$locale"
}

internal data class DailyClock(val instant: Instant, val zone: ZoneId) {
    fun scope(locale: String) = DailyContentScope(locale, instant.atZone(zone).toLocalDate(), zone)

    fun millisUntilNextMinute(): Long = 60_000L - Math.floorMod(instant.toEpochMilli(), 60_000L)

    companion object {
        fun now() = DailyClock(Instant.now(), ZoneId.systemDefault())
    }
}

internal sealed interface DailyPresentation {
    data class Ready(val hadith: DailyHadith, val offline: Boolean = false) : DailyPresentation
    data object Loading : DailyPresentation
    data object Failed : DailyPresentation
    data object Empty : DailyPresentation
}

internal suspend fun loadDailyContent(
    scope: DailyContentScope,
    currentScope: () -> DailyContentScope?,
    fetch: suspend (DailyContentScope) -> DailyHadith?,
    readCache: suspend (DailyContentScope) -> DailyHadith?,
    writeCache: suspend (DailyContentScope, DailyHadith) -> Unit
): DailyPresentation? {
    if (currentScope() != scope) return null
    val fetched = try {
        Result.success(fetch(scope))
    } catch (error: Exception) {
        if (error is CancellationException && error !is TimeoutCancellationException) throw error
        Result.failure(error)
    }
    currentCoroutineContext().ensureActive()
    if (currentScope() != scope) return null
    val presentation = if (fetched.isSuccess) {
        val hadith = fetched.getOrNull()
        if (hadith == null) {
            DailyPresentation.Empty
        } else {
            writeCache(scope, hadith)
            DailyPresentation.Ready(hadith)
        }
    } else {
        val cached = readCache(scope)
        if (cached == null) DailyPresentation.Failed else DailyPresentation.Ready(cached, offline = true)
    }
    currentCoroutineContext().ensureActive()
    return presentation.takeIf { currentScope() == scope }
}
