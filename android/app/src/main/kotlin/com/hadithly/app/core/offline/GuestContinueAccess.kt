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

internal class GuestContinueAccess(
    private val store: GuestLayeredContinueStore,
    private val scope: CoroutineScope,
    private val isConfirmedGuest: () -> Boolean,
    private val io: CoroutineDispatcher = Dispatchers.IO
) {
    data class Entry(val position: GuestLayeredContinue, val epoch: Long)
    data class Capture(val epoch: Long, val order: Long, val measuredAt: Long)

    private val state = MutableStateFlow<Entry?>(null)
    val entry = state.asStateFlow()
    private val recentState = MutableStateFlow<List<Entry>>(emptyList())
    val recentEntries = recentState.asStateFlow()
    private val recentReadyState = MutableStateFlow(false)
    val recentReady = recentReadyState.asStateFlow()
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
            recentState.value = emptyList()
            recentReadyState.value = false
            if (!confirmed) return
            epoch
        }
        scope.launch(io) {
            writes.withLock {
                val saved = store.readRecent()
                synchronized(fence) {
                    if (permits(currentEpoch)) publish(saved, currentEpoch)
                }
            }
        }
    }

    fun confirmedEpoch(): Long? = synchronized(fence) { epoch.takeIf(::permits) }

    fun targetFor(entry: Entry): GuestLayeredContinue? = synchronized(fence) {
        entry.position.takeIf { permits(entry.epoch) && entry in recentState.value }
    }

    fun beginCapture(expectedEpoch: Long): Capture? = synchronized(fence) {
        if (!permits(expectedEpoch)) return null
        Capture(epoch, ++captureOrder, System.currentTimeMillis())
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
                    val saved = store.readRecent()
                    synchronized(fence) {
                        if (permits(capture.epoch)) publish(saved, capture.epoch)
                    }
                }
            }
        }
    }

    private fun publish(positions: List<GuestLayeredContinue>, epoch: Long) {
        val entries = positions.map { Entry(it, epoch) }
        recentState.value = entries
        state.value = entries.firstOrNull()
        recentReadyState.value = true
    }

    private fun permits(expectedEpoch: Long): Boolean =
        guest && epoch == expectedEpoch && isConfirmedGuest()
}
