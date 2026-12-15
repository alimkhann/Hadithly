package com.hadithly.app.core.offline

import java.io.IOException
import kotlinx.coroutines.CoroutineDispatcher
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

/** Only the initialized signed-out application may read, publish, or open this record. */
internal class GuestContinueAccess(
    private val store: GuestLayeredContinueStore,
    private val scope: CoroutineScope,
    private val isConfirmedGuest: () -> Boolean,
    private val io: CoroutineDispatcher = Dispatchers.IO
) {
    data class Entry(val position: GuestLayeredContinue, val epoch: Long)
    data class Capture(val epoch: Long, val order: Long)

    private val state = MutableStateFlow<Entry?>(null)
    val entry = state.asStateFlow()
    private val writes = Mutex()
    private val fence = Any()
    private var guest = false
    private var epoch = 0L
    private var captureOrder = 0L

    fun authChanged() {
        val currentEpoch = synchronized(fence) {
            val confirmed = isConfirmedGuest()
            if (confirmed == guest) return
            guest = confirmed
            epoch++
            state.value = null
            if (!confirmed) return
            epoch
        }
        scope.launch(io) {
            writes.withLock {
                val saved = store.read()
                synchronized(fence) {
                    if (permits(currentEpoch)) state.value = saved?.let { Entry(it, currentEpoch) }
                }
            }
        }
    }

    fun confirmedEpoch(): Long? = synchronized(fence) { epoch.takeIf(::permits) }

    fun targetFor(entry: Entry): GuestLayeredContinue? = synchronized(fence) {
        entry.position.takeIf { permits(entry.epoch) && state.value == entry }
    }

    fun beginCapture(expectedEpoch: Long): Capture? = synchronized(fence) {
        if (!permits(expectedEpoch)) return null
        Capture(epoch, ++captureOrder)
    }

    fun save(capture: Capture, position: GuestLayeredContinue) =
        saveAfterValidation(capture) { position }

    fun saveAfterValidation(capture: Capture, resolve: suspend () -> GuestLayeredContinue?) {
        scope.launch(io) {
            if (!synchronized(fence) {
                    permits(capture.epoch) && capture.order == captureOrder
                }
            ) {
                return@launch
            }
            val position = resolve() ?: return@launch
            writes.withLock {
                val prior = store.read()
                val latest = position.copy(
                    updatedAt = maxOf(
                        position.updatedAt,
                        (prior?.updatedAt ?: 0L) + 1L
                    )
                )
                val written = try {
                    store.record(latest) { move ->
                        synchronized(fence) {
                            if (!permits(capture.epoch) || capture.order != captureOrder) {
                                false
                            } else {
                                move()
                                true
                            }
                        }
                    }
                } catch (_: IOException) {
                    false
                }
                if (written) {
                    synchronized(fence) {
                        if (permits(capture.epoch)) state.value = Entry(latest, capture.epoch)
                    }
                }
            }
        }
    }

    private fun permits(expectedEpoch: Long): Boolean =
        guest && epoch == expectedEpoch && isConfirmedGuest()
}
