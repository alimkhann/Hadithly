package com.hadithly.app.features.activity

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

@ConsistentCopyVisibility
internal data class GuestAuthScope private constructor(
    private val issuerKey: String,
    private val clientId: String,
    private val libraryScope: String
) {
    companion object {
        fun confirmed(
            issuerKey: String,
            clientId: String,
            libraryScope: String,
            guest: Boolean,
            selectedSessionBlocksGuest: Boolean
        ): GuestAuthScope? = if (
            guest && !selectedSessionBlocksGuest && issuerKey.isNotBlank() && clientId.isNotBlank()
        ) {
            GuestAuthScope(issuerKey, clientId, libraryScope)
        } else {
            null
        }
    }
}

internal class GuestReadingCoordinator(
    private val activity: ReadingActivity,
    private val authScope: () -> Any? = { Unit },
    private val isGuest: () -> Boolean
) {
    private val emptyProgress = activity.progress
    private var owner by mutableStateOf<Access?>(null)
    private var reader: Any? = null
    private var hostCandidate: GuestReadingHost? = null
    private var scopeCandidate: Any? = null

    inner class Access internal constructor(
        internal val host: GuestReadingHost,
        private val scope: Any,
        private val auth: Any
    ) {
        private val current get() = owner === this && matchesAuth(currentGuestAuth())
        internal fun matchesAuth(currentAuth: Any?) = auth == currentAuth
        internal fun matchesScope(currentScope: Any?) = scope === currentScope
        val progress get() = if (current) activity.progress else emptyProgress
        val storageUnavailable get() = current && activity.storageUnavailable
        val optOutPending get() = current && activity.optOutPending
        val resetPending get() = current && activity.resetPending

        fun refresh() {
            if (authorize()) activity.checkpoint()
        }

        fun setGoal(goal: ReadingGoal?): Boolean {
            if (!authorize()) return false
            activity.setGoal(goal)
            return !activity.storageUnavailable && activity.progress.goal == goal
        }

        fun setTracking(enabled: Boolean) {
            if (authorize()) activity.setTracking(enabled)
        }

        fun reset() {
            if (authorize()) activity.reset()
        }

        fun readerVisible(ticket: Any, visible: Boolean) {
            if (!authorize()) return
            if (visible && reader !== ticket) {
                stopReader()
                reader = ticket
                activity.readerVisible(true)
            } else if (!visible && reader === ticket) {
                stopReader()
            }
        }

        fun interact(ticket: Any) {
            if (authorize() && reader === ticket) activity.interact()
        }

        fun checkpoint(ticket: Any) {
            if (authorize() && reader === ticket) activity.checkpoint()
        }

        private fun authorize(): Boolean {
            if (owner !== this) return false
            if (current) return true
            reconcileAuthority()
            return false
        }
    }

    fun access(host: GuestReadingHost, scope: Any?): Access? = owner?.takeIf {
        it.host === host && it.matchesScope(scope) && it.matchesAuth(currentGuestAuth())
    }

    fun claim(host: GuestReadingHost, scope: Any) {
        hostCandidate = host
        scopeCandidate = scope
        reconcileAuthority()
    }

    fun release(host: GuestReadingHost) {
        if (hostCandidate !== host) return
        hostCandidate = null
        scopeCandidate = null
        if (owner?.matchesAuth(currentGuestAuth()) == true) {
            stopReader()
            owner = null
        } else {
            revokeUnknownGuest()
        }
    }

    fun authBoundaryChanged() {
        revokeUnknownGuest()
        reconcileAuthority()
    }

    fun authPublicationChanged() {
        if (hostCandidate != null) reconcileAuthority()
    }

    private fun currentGuestAuth(): Any? = if (isGuest()) authScope() else null

    private fun reconcileAuthority() {
        val auth = currentGuestAuth()
        val host = hostCandidate
        val scope = scopeCandidate
        if (auth == null || host == null || scope == null) {
            revokeUnknownGuest()
            return
        }
        val previous = owner
        if (previous != null) {
            if (previous.matchesAuth(auth)) {
                if (previous.host === host && previous.matchesScope(scope)) return
                stopReader()
            } else {
                revokeUnknownGuest()
            }
        }
        if (!activity.isBound) activity.bind(null)
        owner = Access(host, scope, auth)
    }

    private fun stopReader() {
        if (reader == null) return
        reader = null
        activity.readerVisible(false)
    }

    private fun revokeUnknownGuest() {
        owner = null
        reader = null
        if (activity.isBound) activity.unbind(discardUnconfirmedTail = true)
    }
}

internal class GuestReadingHost(
    private val coordinator: GuestReadingCoordinator,
    private val requiresTopResume: Boolean
) {
    private var resumed = false
    private var topResumed = false
    private var scope: Any? = null
    val access get() = coordinator.access(this, scope)

    fun resumed(resumed: Boolean) {
        this.resumed = resumed
        if (!resumed) topResumed = false
        update()
    }

    fun topResumed(topResumed: Boolean) {
        this.topResumed = topResumed
        update()
    }

    fun attach(scope: Any) {
        this.scope = scope
        update()
    }

    fun detach(scope: Any) {
        if (this.scope !== scope) return
        this.scope = null
        update()
    }

    private fun update() {
        val scope = scope
        if (resumed && (!requiresTopResume || topResumed) && scope != null) {
            coordinator.claim(this, scope)
        } else {
            coordinator.release(this)
        }
    }
}
