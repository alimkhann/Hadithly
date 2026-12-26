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
    internal fun widgetScopeDigest(): String =
        com.hadithly.app.core.widgets.readingWidgetScopeDigest(
            "guest",
            issuerKey,
            clientId,
            libraryScope
        )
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
    private val accountKey: (Any) -> String? = { null },
    private val onReadingWidget: (
        Any?,
        ReadingProgress?,
        ReadingCalendarMonth?,
        ReadingCalendarMonth?
    ) -> Unit = { _, _, _, _ -> },
    private val onGoalReminder: (Any?, ReadingProgress?, Boolean) -> Unit = { _, _, _ -> },
    private val isGuest: () -> Boolean
) {
    private val emptyProgress = activity.progress
    private var owner by mutableStateOf<Access?>(null)
    private var reader: Any? = null
    private var hostCandidate: GuestReadingHost? = null
    private var scopeCandidate: Any? = null
    private val blockedAccounts = mutableSetOf<String>()
    private var boundKey: String? = null
    private var widgetAuth: Any? = null
    private var widgetProgress: ReadingProgress? = null
    private data class ReminderState(
        val auth: Any?,
        val goal: ReadingGoal?,
        val day: String?,
        val completed: Boolean,
        val smartMinute: Int?,
        val tracking: Boolean
    )
    private var lastReminder: ReminderState? = null

    private fun notifyReminder(auth: Any?, progress: ReadingProgress?, force: Boolean) {
        val state = ReminderState(
            auth,
            progress?.goal,
            progress?.today,
            progress?.completedToday == true,
            progress?.smartReminderMinute,
            progress?.trackingEnabled == true
        )
        if (!force && lastReminder == state) return
        lastReminder = state
        onGoalReminder(auth, progress, force)
    }

    inner class Access internal constructor(
        internal val host: GuestReadingHost,
        private val scope: Any,
        private val auth: Any
    ) {
        private val current get() = owner === this && matchesAuth(currentGuestAuth())
        internal fun matchesAuth(currentAuth: Any?) = auth == currentAuth
        internal fun matchesScope(currentScope: Any?) = scope === currentScope
        val isAccount get() = accountKey(auth) != null
        internal fun ownsVerifiedSession(
            session: com.hadithly.app.core.data.LibrarySyncSession
        ): Boolean = current && (auth as? AccountReadingAuthScope)?.session == session
        internal fun ownsVerifiedGuest(): Boolean = current && !isAccount
        internal fun ownsAccount(key: String) = accountKey(auth) == key
        val progress get() = if (current) activity.progress else emptyProgress
        val storageUnavailable get() = current && activity.storageUnavailable
        val optOutPending get() = current && activity.optOutPending
        val resetPending get() = current && activity.resetPending

        fun calendarMonth(month: java.time.YearMonth): ReadingCalendarMonth? =
            if (current) activity.calendarMonth(month) else null

        fun refresh() {
            if (authorize()) {
                activity.checkpoint()
                publishWidget()
            }
        }

        fun refreshGoalReminderPermission() {
            if (authorize()) refreshGoalReminder()
        }

        fun setGoal(goal: ReadingGoal?): Boolean {
            if (!authorize()) return false
            activity.setGoal(goal)
            publishWidget()
            return !activity.storageUnavailable && activity.progress.goal == goal
        }

        fun setTracking(enabled: Boolean) {
            if (authorize()) {
                activity.setTracking(enabled)
                publishWidget()
            }
        }

        fun reset() {
            if (authorize()) {
                activity.reset()
                publishWidget()
            }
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
            if (authorize() && reader === ticket) {
                activity.interact()
                publishWidget()
            }
        }

        fun checkpoint(ticket: Any) {
            if (authorize() && reader === ticket) {
                activity.checkpoint()
                publishWidget()
            }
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
            publishWidget()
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
        if (hostCandidate != null) {
            reconcileAuthority()
        } else if (widgetAuth != currentGuestAuth() || currentGuestAuth() == null) {
            clearWidget()
        }
    }

    private fun currentGuestAuth(): Any? = if (isGuest()) {
        authScope()?.takeUnless { accountKey(it)?.let(blockedAccounts::contains) == true }
    } else {
        null
    }

    fun blockAccount(key: String) {
        blockedAccounts += key
        if (owner?.ownsAccount(key) == true) {
            revokeUnknownGuest()
        } else if (widgetAuth?.let(accountKey) == key) {
            clearWidget()
        }
    }

    fun deleteAccount(key: String): Boolean {
        blockAccount(key)
        return activity.delete(key)
    }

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
        val key = accountKey(auth)
        if (!activity.isBound || boundKey != key) {
            activity.bind(key)
            boundKey = key
        }
        owner = Access(host, scope, auth)
        publishWidget()
    }

    private fun stopReader() {
        if (reader == null) return
        reader = null
        activity.readerVisible(false)
        publishWidget()
    }

    private fun publishWidget() {
        val auth = currentGuestAuth()
        if (auth == null || owner?.matchesAuth(auth) != true || !activity.isBound ||
            activity.storageUnavailable
        ) {
            clearWidget()
            return
        }
        val progress = activity.progress
        notifyReminder(
            auth,
            progress.takeUnless {
                activity.resetPending || activity.optOutPending
            },
            false
        )
        if (widgetAuth == auth && widgetProgress == progress) return
        val month = runCatching {
            java.time.YearMonth.from(java.time.LocalDate.parse(progress.today))
        }.getOrNull()
        widgetAuth = auth
        widgetProgress = progress
        onReadingWidget(
            auth,
            progress,
            month?.let(activity::calendarMonth),
            month?.minusMonths(1)?.let(activity::calendarMonth)
        )
    }

    fun refreshGoalReminder() {
        val auth = currentGuestAuth()
        val progress = widgetProgress.takeIf {
            auth != null && widgetAuth == auth &&
                !activity.storageUnavailable &&
                !activity.resetPending && !activity.optOutPending
        }
        notifyReminder(auth, progress, true)
    }

    private fun clearWidget() {
        notifyReminder(null, null, false)
        widgetAuth = null
        widgetProgress = null
        onReadingWidget(null, null, null, null)
    }

    private fun revokeUnknownGuest() {
        clearWidget()
        owner = null
        reader = null
        if (activity.isBound) activity.unbind(discardUnconfirmedTail = true)
        boundKey = null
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
        if (resumed) coordinator.refreshGoalReminder()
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
