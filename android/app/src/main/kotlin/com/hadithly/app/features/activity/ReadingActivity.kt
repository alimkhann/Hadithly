package com.hadithly.app.features.activity

import android.content.Context
import android.os.SystemClock
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import java.io.File
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.security.MessageDigest
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.util.concurrent.Executors
import java.util.concurrent.Future
import kotlinx.serialization.json.Json

internal data class ReadingMoment(val wall: Long, val uptime: Long, val zone: ZoneId) {
    val day: Long get() = Instant.ofEpochMilli(wall).atZone(zone).toLocalDate().toEpochDay()

    fun record(elapsed: Long, clockChanged: Boolean, ledger: ReadingLedger) {
        var start = wall
        while (start < wall + elapsed) {
            val date = Instant.ofEpochMilli(start).atZone(zone).toLocalDate()
            val nextDay = date.plusDays(1).atStartOfDay(zone).toInstant().toEpochMilli()
            val limit = minOf(wall + elapsed, nextDay)
            if (limit <= start) return
            ledger.recordMeasured(ReadingInterval(date.toEpochDay(), start, limit), clockChanged)
            start = limit
        }
    }
}

internal class ReadingActivity(private val root: File, private val now: () -> ReadingMoment) {
    constructor(context: Context) : this(File(context.noBackupFilesDir, "ReadingActivity"), {
        ReadingMoment(
            System.currentTimeMillis(),
            SystemClock.uptimeMillis(),
            ZoneId.systemDefault()
        )
    })

    private var ledger = ReadingLedger()
    private var account: String? = null
    private var file = File(root, "guest")
    private val pendingOptOuts = mutableMapOf<File, ReadingLedger>()
    private var pendingResets by mutableStateOf(emptySet<File>())
    private var visible = false
    private var lastSample: ReadingMoment? = null
    private var idleAt = 0L
    var storageUnavailable by mutableStateOf(false)
        private set
    private var habitCache: Triple<Long, String, Int?>? = null
    var progress by mutableStateOf(snapshot(now()))
        private set
    private var pending: Future<*>? = null

    var isBound by mutableStateOf(false)
        private set
    val optOutPending: Boolean get() = isBound && file in pendingOptOuts
    val resetPending: Boolean get() = isBound && file in pendingResets

    fun unbind(discardUnconfirmedTail: Boolean = false) {
        if (discardUnconfirmedTail) {
            visible = false
            lastSample = null
        } else {
            readerVisible(false)
        }
        account = null
        isBound = false
        ledger = ReadingLedger()
        progress = snapshot(now())
        storageUnavailable = false
        pending = null
    }

    fun bind(account: String?) {
        if (account != null && account.isEmpty()) {
            unbind()
            return
        }
        if (isBound && this.account == account && !storageUnavailable) return
        readerVisible(false)
        isBound = true
        this.account = account
        file = if (account == null) File(root, "guest") else accountFile(account)
        load()
    }

    private fun accountFile(account: String): File {
        val key = MessageDigest.getInstance(
            "SHA-256"
        ).digest(account.toByteArray()).joinToString("") { byte ->
            "%02x".format(byte)
        }
        return File(root, key)
    }

    fun setTracking(enabled: Boolean) {
        if (!isBound || resetPending) return
        val stamp = now()
        pendingOptOuts[file]?.let { pendingOptOut ->
            if (!enabled) {
                ledger = pendingOptOut
                persist(stamp, Change.CONSENT)
            }
            return
        }
        if (enabled == ledger.trackingEnabled || (storageUnavailable && enabled)) return
        sample(stamp)
        ledger.trackingEnabled = enabled
        if (!enabled) ledger.changeGoal(null, stamp.day)
        restart(stamp)
        persist(stamp, Change.CONSENT)
    }

    fun setGoal(goal: ReadingGoal?) {
        if (!isBound || storageUnavailable) return
        val stamp = now()
        sample(stamp)
        val wasTracking = ledger.trackingEnabled
        if (!wasTracking && goal?.isValid != true) return
        ledger.changeGoal(goal, stamp.day)
        if (!wasTracking) restart(stamp)
        persist(stamp, if (wasTracking) Change.GOAL else Change.CONSENT)
    }

    fun readerVisible(isVisible: Boolean) {
        if (!isBound || visible == isVisible) return
        if (!isVisible) checkpoint()
        visible = isVisible
        restart(now())
    }

    fun interact() {
        if (!visible || !ledger.trackingEnabled || storageUnavailable) return
        val stamp = now()
        if (lastSample == null || stamp.uptime >= idleAt) {
            if (sample(stamp)) persist(stamp)
            restart(stamp)
        } else {
            idleAt = stamp.uptime + 90_000
        }
    }

    fun calendarMonth(month: java.time.YearMonth): ReadingCalendarMonth? {
        if (!isBound || storageUnavailable) return null
        return ledger.calendarMonth(month, now().day)
    }

    fun checkpoint() {
        val stamp = now()
        if (sample(stamp)) {
            persist(stamp)
        } else if (progress.today != LocalDate.ofEpochDay(stamp.day).toString()) {
            progress = snapshot(stamp)
        }
    }

    fun reset(): Boolean {
        if (!isBound) return false
        lastSample = null
        val erased = erase(file)
        pendingOptOuts.remove(file)
        pendingResets = if (erased) pendingResets - file else pendingResets + file
        storageUnavailable = !erased
        ledger = ReadingLedger()
        progress = snapshot(now())
        pending = null
        return !storageUnavailable
    }

    fun delete(account: String): Boolean {
        if (account.isEmpty()) return false
        if (isBound && this.account == account) {
            return reset()
        }
        val destination = accountFile(account)
        if (!erase(destination)) return false
        pendingOptOuts.remove(destination)
        pendingResets = pendingResets - destination
        return true
    }

    private fun marker(destination: File) = File(destination.path + ".committed")

    private fun invalidate(destination: File) {
        val token = marker(destination)
        if (!token.delete() && token.exists()) token.writeBytes(byteArrayOf())
    }

    private fun erase(destination: File): Boolean = runCatching {
        storage.submit {
            invalidate(destination)
            Files.deleteIfExists(File(destination.path + ".pending").toPath())
            Files.deleteIfExists(destination.toPath())
        }.get()
    }.isSuccess

    private fun snapshot(stamp: ReadingMoment): ReadingProgress {
        val next = ledger.progress(stamp.day)
        if (!next.trackingEnabled || next.goal?.isValid != true) {
            habitCache = null
            return next
        }
        val cached = habitCache
        val minute = if (cached != null && cached.first == stamp.day &&
            cached.second == stamp.zone.id
        ) {
            cached.third
        } else {
            ledger.habitualReminderMinute(stamp.day, stamp.zone).also {
                habitCache =
                    Triple(stamp.day, stamp.zone.id, it)
            }
        }
        return next.copy(smartReminderMinute = minute)
    }

    private fun restart(stamp: ReadingMoment) {
        lastSample = stamp.takeIf { visible && ledger.trackingEnabled && !storageUnavailable }
        idleAt = stamp.uptime + 90_000
    }

    private fun sample(stamp: ReadingMoment): Boolean {
        val previous = lastSample ?: return false
        val elapsed = minOf(idleAt, stamp.uptime) - previous.uptime
        val expected = previous.wall + (stamp.uptime - previous.uptime)
        val clockChanged = kotlin.math.abs(stamp.wall - expected) >= 1000
        if (elapsed > 0) previous.record(elapsed, clockChanged, ledger)
        val anchor = if (clockChanged) stamp.wall else expected
        lastSample = if (stamp.uptime >= idleAt || elapsed < 0) null else stamp.copy(wall = anchor)
        return elapsed > 0
    }

    private fun load() {
        habitCache = null
        val source = file
        if (resetPending || optOutPending) {
            pending = null
            ledger = ReadingLedger()
            storageUnavailable = true
            progress = snapshot(now())
            return
        }
        val result = runCatching {
            storage.submit<ReadingLedger> {
                if (source.exists()) {
                    check(marker(source).readBytes().contentEquals(byteArrayOf(1)))
                    Json.decodeFromString<ReadingLedger>(
                        source.readText()
                    )
                } else {
                    ReadingLedger()
                }
            }.get()
        }
        pending = null
        ledger = result.getOrDefault(ReadingLedger())
        storageUnavailable = result.isFailure
        progress = snapshot(now())
    }

    private enum class Change { CHECKPOINT, GOAL, CONSENT }

    private fun persist(stamp: ReadingMoment, change: Change = Change.CHECKPOINT) {
        val previous = pending
        if (previous != null && previous.isDone && runCatching { previous.get() }.isFailure) {
            storageUnavailable = true
            lastSample = null
        }
        val destination = file
        val revoking = change == Change.CONSENT && !ledger.trackingEnabled
        val bytes = Json.encodeToString(ledger).toByteArray()
        val write = storage.submit {
            Files.createDirectories(root.toPath())
            if (revoking) invalidate(destination)
            val path = destination.toPath()
            val temp = path.resolveSibling(path.fileName.toString() + ".pending")
            try {
                Files.write(temp, bytes)
                Files.move(
                    temp,
                    path,
                    StandardCopyOption.ATOMIC_MOVE,
                    StandardCopyOption.REPLACE_EXISTING
                )
                if (change == Change.CONSENT) marker(destination).writeBytes(byteArrayOf(1))
            } finally {
                Files.deleteIfExists(temp)
            }
        }
        if (change != Change.CHECKPOINT) {
            storageUnavailable = runCatching { write.get() }.isFailure
            if (revoking) {
                if (storageUnavailable) {
                    pendingOptOuts[destination] = ledger
                } else {
                    pendingOptOuts.remove(
                        destination
                    )
                }
            }
            if (storageUnavailable) {
                lastSample = null
                if (change == Change.GOAL) {
                    load()
                } else {
                    ledger = ReadingLedger()
                }
                storageUnavailable = true
            }
            pending = null
        } else {
            pending = write
        }
        progress = snapshot(stamp)
    }

    private companion object {
        val storage = Executors.newSingleThreadExecutor()
    }
}
