package com.hadithly.app.features.activity

import android.content.Context
import android.os.Build
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.clerk.api.Clerk
import com.clerk.api.auth.AuthEvent
import com.clerk.api.session.Session
import com.hadithly.app.HadithlyApplication
import com.hadithly.app.core.data.LibrarySyncSession
import com.hadithly.app.core.session.currentLibrarySession
import com.hadithly.app.core.theme.LocalWadiFixtures
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.launch

internal val LocalGuestReadingActivity =
    compositionLocalOf<GuestReadingCoordinator.Access?> { null }
internal val LocalGuestReadingHost = compositionLocalOf<GuestReadingHost?> { null }

private var processGuestReading: GuestReadingCoordinator? = null

/**
 * A completed preview can carry an explicitly chosen goal into the same confirmed guest
 * session. Keep the handoff in memory and one-shot: it may not follow another identity,
 * survive sign-in, or be replayed later as an implicit tracking opt-in.
 */
internal class PreviewGuestGoalHandoff {
    private data class Pending(val scope: GuestAuthScope, val goal: ReadingGoal)
    private var pending: Pending? = null

    fun submit(scope: GuestAuthScope?, guest: Boolean, explicit: Boolean, goal: ReadingGoal) {
        pending =
            if (guest && explicit && scope != null && goal.isValid) Pending(scope, goal) else null
    }

    fun clear() {
        pending = null
    }

    fun discardUnless(scope: GuestAuthScope?) {
        if (pending?.scope != scope) clear()
    }

    fun consume(scope: GuestAuthScope?, apply: (ReadingGoal) -> Boolean): Boolean {
        val proposal = pending ?: return false
        clear()
        return scope == proposal.scope && apply(proposal.goal)
    }
}

private val previewGoalHandoff = PreviewGuestGoalHandoff()

internal data class AccountReadingAuthScope(
    val issuer: String,
    val namespace: String,
    val client: String,
    val session: LibrarySyncSession
) {
    val storageKey: String get() = accountReadingStorageKey(namespace, issuer, session.subject)
    fun widgetScopeDigest() = com.hadithly.app.core.widgets.readingWidgetScopeDigest(
        "account",
        namespace,
        issuer,
        client,
        session.id,
        session.subject
    )
}

internal fun accountReadingStorageKey(namespace: String, issuer: String, subject: String): String =
    listOf(namespace, issuer, subject).joinToString("") { "${it.length}:$it" }

internal class PreviewAccountGoalHandoff {
    private var pending: Pair<AccountReadingAuthScope, ReadingGoal>? = null

    fun submit(scope: AccountReadingAuthScope?, explicit: Boolean, goal: ReadingGoal) {
        pending = if (scope != null && explicit && goal.isValid) scope to goal else null
    }

    fun discardUnless(scope: AccountReadingAuthScope?) {
        if (pending?.first != scope) pending = null
    }

    fun consume(scope: AccountReadingAuthScope?, apply: (ReadingGoal) -> Boolean): Boolean {
        val proposal = pending ?: return false
        pending = null
        return proposal.first == scope && apply(proposal.second)
    }
}

private val previewAccountGoalHandoff = PreviewAccountGoalHandoff()

internal fun blockAccountReadingActivity(key: String) {
    processGuestReading?.blockAccount(key)
}

internal fun deleteAccountReadingActivity(context: Context, key: String): Boolean =
    processGuestReading?.deleteAccount(key)
        ?: ReadingActivity(context.applicationContext).delete(key)

/** Continue on the weekly screen is the actual consent to track the displayed goal.
 * A zero-day schedule is an explicit skip, not a default opt-in. */
internal fun confirmedPreviewReadingGoal(minutes: Int, days: Int): ReadingGoal? =
    ReadingGoal(minutes, days).takeIf { it.isValid }

internal fun confirmPreviewReadingGoal(context: Context) {
    val prefs = context.applicationContext.getSharedPreferences("reading.goal", 0)
    val chosen = confirmedPreviewReadingGoal(prefs.getInt("minutes", 5), prefs.getInt("days", 127))
    prefs.edit().putBoolean("preview.explicitGoal", chosen != null).apply()
}

internal fun finishPreviewReadingGoal(context: Context, guest: Boolean, account: Boolean = false) {
    val app = context.applicationContext as HadithlyApplication
    val prefs = app.getSharedPreferences("reading.goal", 0)
    val explicit = prefs.getBoolean("preview.explicitGoal", false)
    val goal = ReadingGoal(prefs.getInt("minutes", 5), prefs.getInt("days", 127))
    // Do not leave consent behind to apply after a later sign-in or onboarding replay.
    prefs.edit().remove("preview.explicitGoal").apply()
    val scope = if (guest) {
        publishedGuestAuthScope(app)?.takeIf {
            it == publishedGuestAuthScope(app)
        }
    } else {
        null
    }
    previewGoalHandoff.submit(scope, guest, explicit, goal)
    val accountScope = if (account) {
        accountReadingScope(app)?.takeIf {
            it ==
                accountReadingScope(app)
        }
    } else {
        null
    }
    previewAccountGoalHandoff.submit(accountScope, explicit, goal)
}

private fun publishedGuestAuthScope(app: HadithlyApplication): GuestAuthScope? {
    val issuerKey = Clerk.publishableKey ?: return null
    val client = Clerk.clientFlow.value ?: return null
    val clientId = client.id ?: return null
    val selected = client.sessions.firstOrNull { it.id == client.lastActiveSessionId }
    return GuestAuthScope.confirmed(
        issuerKey = issuerKey,
        clientId = clientId,
        libraryScope = app.library.actionScope,
        guest = isConfirmedReadingGuest(),
        selectedSessionBlocksGuest = selected?.status == Session.SessionStatus.ACTIVE ||
            selected?.status == Session.SessionStatus.PENDING
    )
}

private fun accountReadingScope(app: HadithlyApplication): AccountReadingAuthScope? {
    val issuer = Clerk.publishableKey ?: return null
    val client = Clerk.clientFlow.value ?: return null
    val clientId = client.id ?: return null
    val session = currentLibrarySession() ?: return null
    val selected =
        client.sessions.firstOrNull { it.id == client.lastActiveSessionId } ?: return null
    if (selected.id != session.id || selected.status != Session.SessionStatus.ACTIVE ||
        selected.user?.id != session.subject || Clerk.user?.id != session.subject
    ) {
        return null
    }
    return AccountReadingAuthScope(issuer, app.repository.namespace, clientId, session)
}

private fun publishedReadingAuth(app: HadithlyApplication): Any? {
    val guest = publishedGuestAuthScope(app)
    if (guest != null) return guest
    val account = accountReadingScope(app) ?: return null
    // The existing library authority withholds the owner when deletion or account switching is pending.
    return account.takeIf {
        app.librarySync.owner.value?.let { owner ->
            owner.subject == account.session.subject && owner.namespace == account.namespace
        } == true && app.library.isActionCurrent(app.library.actionScope)
    }
}

private fun widgetScopeDigest(auth: Any?): String? = when (auth) {
    is GuestAuthScope -> auth.widgetScopeDigest()
    is AccountReadingAuthScope -> auth.widgetScopeDigest()
    else -> null
}

internal fun currentReadingWidgetScope(app: HadithlyApplication): String? =
    runCatching { widgetScopeDigest(publishedReadingAuth(app)) }.getOrNull()

internal fun makeGuestReadingHost(context: Context): GuestReadingHost {
    val app = context.applicationContext as HadithlyApplication
    val coordinator = processGuestReading ?: GuestReadingCoordinator(
        activity = ReadingActivity(app),
        authScope = {
            publishedReadingAuth(app)?.takeIf { it == publishedReadingAuth(app) }
        },
        accountKey = { (it as? AccountReadingAuthScope)?.storageKey },
        isGuest = { true },
        onGoalReminder = { authority, progress, force ->
            val scope = widgetScopeDigest(authority)
            val verified = progress.takeIf {
                scope != null &&
                    scope == currentReadingWidgetScope(app)
            }
            val settings = app.settings.goalReminder.value
            GoalReminderScheduler.reconcile(
                app,
                settings,
                verified,
                app.preferences.preferences.value.uiLocale,
                force
            )
        },
        onReadingWidget = { authority, progress, month, previousMonth ->
            val scope = widgetScopeDigest(authority)
            val snapshot = scope?.takeIf { it == currentReadingWidgetScope(app) }?.let {
                com.hadithly.app.core.widgets.readingWidgetSnapshot(
                    it,
                    progress,
                    month,
                    java.time.ZoneId.systemDefault(),
                    previousMonth
                )
            }
            if (com.hadithly.app.core.widgets.WidgetSnapshotStore(
                    app
                ).saveReadingActivity(snapshot)
            ) {
                app.appScope.launch { com.hadithly.app.features.widgets.refreshReadingWidgets(app) }
            }
        }
    ).also { writer ->
        processGuestReading = writer
        app.appScope.launch(start = CoroutineStart.UNDISPATCHED) {
            Clerk.auth.events.collect { event ->
                if (event is AuthEvent.SessionChanged) {
                    previewGoalHandoff.clear()
                    previewAccountGoalHandoff.discardUnless(accountReadingScope(app))
                    writer.authBoundaryChanged()
                }
            }
        }
        app.appScope.launch(start = CoroutineStart.UNDISPATCHED) {
            Clerk.clientFlow.collect {
                previewGoalHandoff.discardUnless(publishedGuestAuthScope(app))
                previewAccountGoalHandoff.discardUnless(accountReadingScope(app))
                writer.authPublicationChanged()
            }
        }
        app.appScope.launch(start = CoroutineStart.UNDISPATCHED) {
            app.librarySync.owner.collect { writer.authPublicationChanged() }
        }
        app.appScope.launch {
            kotlinx.coroutines.flow.combine(
                app.settings.goalReminder,
                app.preferences.preferences
            ) {
                    reminder,
                    prefs
                ->
                reminder to prefs.uiLocale
            }.distinctUntilChanged().collect { writer.refreshGoalReminder() }
        }
    }
    return GuestReadingHost(
        coordinator,
        requiresTopResume =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q
    )
}

private fun isConfirmedReadingGuest(): Boolean =
    Clerk.isInitialized.value && Clerk.session == null && Clerk.user == null

@Composable
internal fun GuestReadingActivityScope(allowed: Boolean, content: @Composable () -> Unit) {
    val host = LocalGuestReadingHost.current
    val owner = remember(host) { Any() }
    val ready by Clerk.isInitialized.collectAsStateWithLifecycle()
    val session by Clerk.sessionFlow.collectAsStateWithLifecycle()
    val application = LocalContext.current.applicationContext as HadithlyApplication
    val ownerAuthority by application.librarySync.owner.collectAsStateWithLifecycle()
    val authorized = allowed && !LocalWadiFixtures.current && ready &&
        (
            (session == null && isConfirmedReadingGuest()) ||
                (session != null && ownerAuthority != null)
            )
    DisposableEffect(host, owner, authorized) {
        if (authorized) host?.attach(owner)
        onDispose { if (authorized) host?.detach(owner) }
    }
    val access = if (authorized) host?.access else null
    val context = androidx.compose.ui.platform.LocalContext.current
    LaunchedEffect(access) {
        if (access != null) {
            val app = context.applicationContext as HadithlyApplication
            val scope = publishedGuestAuthScope(app)
            // The access itself revalidates the guest authority before writing.
            if (access.matchesAuth(scope)) previewGoalHandoff.consume(scope, access::setGoal)
            val accountScope = accountReadingScope(app)
            if (access.matchesAuth(
                    accountScope
                )
            ) {
                previewAccountGoalHandoff.consume(accountScope, access::setGoal)
            }
        }
    }
    CompositionLocalProvider(LocalGuestReadingActivity provides access) {
        content()
    }
}
