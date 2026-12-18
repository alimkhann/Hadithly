package com.hadithly.app.features.activity

import android.content.Context
import android.os.Build
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.clerk.api.Clerk
import com.clerk.api.auth.AuthEvent
import com.clerk.api.session.Session
import com.hadithly.app.HadithlyApplication
import com.hadithly.app.core.theme.LocalWadiFixtures
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.launch

internal val LocalGuestReadingActivity =
    compositionLocalOf<GuestReadingCoordinator.Access?> { null }
internal val LocalGuestReadingHost = compositionLocalOf<GuestReadingHost?> { null }

private var processGuestReading: GuestReadingCoordinator? = null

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

internal fun makeGuestReadingHost(context: Context): GuestReadingHost {
    val app = context.applicationContext as HadithlyApplication
    val coordinator = processGuestReading ?: GuestReadingCoordinator(
        activity = ReadingActivity(app),
        authScope = {
            publishedGuestAuthScope(app)?.takeIf { it == publishedGuestAuthScope(app) }
        },
        isGuest = ::isConfirmedReadingGuest
    ).also { writer ->
        processGuestReading = writer
        app.appScope.launch(start = CoroutineStart.UNDISPATCHED) {
            Clerk.auth.events.collect { event ->
                if (event is AuthEvent.SessionChanged) writer.authBoundaryChanged()
            }
        }
        app.appScope.launch(start = CoroutineStart.UNDISPATCHED) {
            Clerk.clientFlow.collect { writer.authPublicationChanged() }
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
    val guest =
        allowed && !LocalWadiFixtures.current && ready && session == null &&
            isConfirmedReadingGuest()
    DisposableEffect(host, owner, guest) {
        if (guest) host?.attach(owner)
        onDispose { if (guest) host?.detach(owner) }
    }
    CompositionLocalProvider(LocalGuestReadingActivity provides if (guest) host?.access else null) {
        content()
    }
}
