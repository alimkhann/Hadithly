package com.hadithly.app.features.reader

import com.hadithly.app.core.data.LibrarySyncSession

internal class LayeredReaderAccountBinding(initial: LibrarySyncSession?) {
    data class Snapshot(val session: LibrarySyncSession?, val generation: Long)

    var current = Snapshot(initial, 0)
        private set

    fun observe(session: LibrarySyncSession?): Boolean {
        if (session == current.session) return false
        current = Snapshot(session, current.generation + 1)
        return true
    }

    fun isCurrent(snapshot: Snapshot, session: LibrarySyncSession?): Boolean =
        snapshot == current && snapshot.session == session
}
