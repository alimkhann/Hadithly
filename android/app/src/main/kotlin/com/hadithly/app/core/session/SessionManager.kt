package com.hadithly.app.core.session

import android.content.Context
import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.content.ContextCompat
import androidx.core.app.NotificationManagerCompat
import com.clerk.api.Clerk
import com.clerk.api.network.serialization.ClerkResult
import com.clerk.api.network.serialization.errorMessage
import com.clerk.api.session.Session
import com.clerk.api.user.delete
import com.hadithly.app.core.data.*
import com.hadithly.app.core.preferences.PreferencesStore
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.preferences.toWireMap
import com.hadithly.app.core.push.PushNotificationManager
import com.hadithly.app.core.push.DevicePushProfile
import com.hadithly.app.core.purchases.PurchaseManager
import dev.convex.android.AuthState
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine

fun currentLibrarySession(): LibrarySyncSession? {
    if (!Clerk.isInitialized.value) return null
    val session = Clerk.session ?: return null
    if (session.status != Session.SessionStatus.ACTIVE) return null
    val subject = session.user?.id ?: return null
    return LibrarySyncSession(session.id, subject)
}

/** Owns activation for the captured active Clerk session. LibrarySync owns data. */
class SessionManager(
    private val context: Context,
    scope: CoroutineScope,
    private val preferences: PreferencesStore,
    private val repository: ConvexRepository,
    private val guestData: GuestDataStore,
    private val library: UserLibraryModel,
    private val sync: LibrarySync,
    private val push: PushNotificationManager,
    private val purchases: PurchaseManager,
    private val onAccountChanged: () -> Unit = {}
) {
    private val scope = CoroutineScope(scope.coroutineContext + Dispatchers.Main.immediate)
    private val _syncSummary = MutableStateFlow<String?>(null)
    val syncSummary: StateFlow<String?> = _syncSummary
    private val _notificationSyncFailed = MutableStateFlow(false)
    val notificationSyncFailed: StateFlow<Boolean> = _notificationSyncFailed
    private val settings get() = (context.applicationContext as com.hadithly.app.HadithlyApplication).settings
    private var observedSession: LibrarySyncSession? = null
    private var initializedSession: LibrarySyncSession? = null
    private var completingSession: LibrarySyncSession? = null
    private var completing: Deferred<Unit>? = null

    fun start() {
        if (com.hadithly.app.BuildConfig.DEBUG && System.getProperty("hadithly.disableAutomaticLibrarySync") == "true") return
        scope.launch {
            combine(Clerk.sessionFlow, Clerk.isInitialized) { _, _ -> currentLibrarySession() }.collect { current ->
                sessionChanged(current)
            }
        }
        scope.launch {
            repository.authState.collect { state ->
                library.refresh()
                if (state is AuthState.Authenticated && currentLibrarySession() != null) scope.launch { completeSignIn() }
            }
        }
    }

    internal fun sessionChanged(current: LibrarySyncSession?) {
        if (current == observedSession) return
        val previous = observedSession
        if (previous != null && current != null && previous.subject != current.subject) {
            val app = context.applicationContext as com.hadithly.app.HadithlyApplication
            app.analytics.clearPending()
        }
        completing?.cancel()
        completing = null
        _notificationSyncFailed.value = false
        sync.deactivate()
        initializedSession = null
        observedSession = current
        library.refresh()
        onAccountChanged()
        if (current != null) scope.launch { completeSignIn() } else handleSignOut()
    }

    suspend fun completeSignIn() = withContext(Dispatchers.Main.immediate) {
        val session = currentLibrarySession() ?: return@withContext
        if (completingSession == session) completing?.let { it.await(); return@withContext }
        completing?.cancel()
        val task = scope.async(start = CoroutineStart.LAZY) { complete(session) }
        completingSession = session; completing = task
        task.start(); task.await()
        if (completing === task) completing = null
    }

    private suspend fun complete(session: LibrarySyncSession) {
        val pendingNotification = settings.claimOnboardingNotificationGrant(session.subject)
        if (!waitForConvexAuthentication(session) || currentLibrarySession() != session) {
            if (pendingNotification && currentLibrarySession() == session) _notificationSyncFailed.value = true
            return
        }
        sync.activate(session)
        if (currentLibrarySession() != session || sync.owner.value?.subject != session.subject) {
            if (pendingNotification && currentLibrarySession() == session) _notificationSyncFailed.value = true
            return
        }
        if (initializedSession == session) { library.refresh(); syncOnboardingNotification(session); return }
        try {
            val captured = sync.captureWriteContext()
            val capability = sync.capability(captured)
            repository.ensureCurrentUser(preferences.preferences.value.translationLocale, preferences.preferences.value.toWireMap(), capability)
            if (currentLibrarySession() != session) return
            repository.getCurrentUserPreferences(capability)?.let { row ->
                val incoming = row.readerPreferences
                if (currentLibrarySession() == session && incoming != null) {
                    val localIsNewer = preferences.preferences.value.updatedAt >= incoming.updatedAt
                    preferences.translationFontSyncSession = if (row.translationFontSupported) session else null
                    preferences.adoptServer(incoming, preserveTranslationFont = !row.translationFontSupported)
                    if (row.translationFontSupported && localIsNewer && currentLibrarySession() == session) {
                        repository.updateReaderPreferences(preferences.preferences.value.toWireMap(includeTranslationFont = true), capability)
                    }
                }
            }
            if (currentLibrarySession() != session) return
            purchases.logIn(session.subject)
            initializedSession = session
            _syncSummary.value = null
            library.refresh()
            push.syncToken()
            syncOnboardingNotification(session)
        } catch (cancelled: CancellationException) { throw cancelled }
        catch (_: Exception) {
            if (currentLibrarySession() == session) {
                _syncSummary.value = context.nativeText("Saved items could not load")
                if (pendingNotification) _notificationSyncFailed.value = true
            }
        }
    }

    fun acceptOnboardingNotificationGrant() {
        settings.recordOnboardingNotificationGrant()
        push.requestAndSaveToken()
        scope.launch { completeSignIn() }
    }

    fun retryOnboardingNotificationGrant() { scope.launch { completeSignIn() } }
    fun cancelOnboardingNotificationGrant() {
        settings.clearOnboardingNotificationGrant()
        _notificationSyncFailed.value = false
    }

    private suspend fun syncOnboardingNotification(session: LibrarySyncSession) {
        if (!settings.claimOnboardingNotificationGrant(session.subject)) return
        if (!NotificationManagerCompat.from(context).areNotificationsEnabled() ||
            (Build.VERSION.SDK_INT >= 33 && ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED)) {
            settings.clearOnboardingNotificationGrant()
            return
        }
        try {
            val write = sync.captureWriteContext()
            val capability = sync.capability(write)
            val current = preferences.preferences.value
            val result = repository.initializeDailyNotification(
                capability,
                DevicePushProfile(
                    PushNotificationManager.timezoneId(),
                    current.uiLocale,
                    current.translationLocale
                )
            )
            if (currentLibrarySession() != session ||
                !settings.claimOnboardingNotificationGrant(session.subject)
            ) {
                return
            }
            settings.setDailyNotificationEnabled(result.enabled)
            settings.setDailyNotificationTime(result.dailyTime)
            settings.clearOnboardingNotificationGrant()
            _notificationSyncFailed.value = false
        } catch (
            cancelled: CancellationException
        ) {
            throw cancelled
        } catch (_: Exception) {
            if (currentLibrarySession() ==
                session
            ) {
                _notificationSyncFailed.value = true
            }
        }
    }

    fun handleSignOut() {
        sync.deactivate()
        (context.applicationContext as com.hadithly.app.HadithlyApplication).analytics.clearPending()
        library.refresh()
        _syncSummary.value = null
        initializedSession = null
        if (currentLibrarySession() == null) purchases.logOut()
    }

    suspend fun deleteAccount(captured: LibrarySyncSession): Result<Unit> =
        withContext(Dispatchers.Main.immediate) {
            try {
                if (currentLibrarySession() != captured) throw LibrarySyncFailure.SessionChanged
                val user = Clerk.session?.user ?: throw LibrarySyncFailure.SessionChanged
                if (user.id != captured.subject) throw LibrarySyncFailure.SessionChanged
                val readingAccountKey = com.hadithly.app.features.activity.accountReadingStorageKey(
                    repository.namespace,
                    Clerk.publishableKey ?: throw LibrarySyncFailure.SessionChanged,
                    captured.subject
                )
                val flow =
                    LibraryAccountDeletion(
                        guestData,
                        repository.namespace,
                        ::currentLibrarySession,
                        invalidate = {
                            (context.applicationContext as com.hadithly.app.HadithlyApplication)
                                .analytics.setSharing(
                                    false
                                )
                            com.hadithly.app.features.activity.blockAccountReadingActivity(
                                readingAccountKey
                            )
                            sync.deactivate()
                            library.refresh()
                        },
                        prepare = repository::prepareAccountDeletion,
                        erase = repository::deleteCurrentUser,
                        cleanup = { subject ->
                            check(
                                com.hadithly.app.features.activity.deleteAccountReadingActivity(
                                    context,
                                    readingAccountKey
                                )
                            ) {
                                "Could not erase local reading activity"
                            }
                            EvidenceLocalDrafts.clearForAccount(context, subject)
                        },
                        deleteIdentity = { expected ->
                            if (currentLibrarySession() !=
                                expected
                            ) {
                                throw LibrarySyncFailure.SessionChanged
                            }
                            when (val result = user.delete()) {
                                is ClerkResult.Success -> Unit
                                is ClerkResult.Failure -> error(result.errorMessage)
                            }
                        }
                    )
                flow.run(captured)
                if (currentLibrarySession() == null) handleSignOut()
                Result.success(Unit)
            } catch (
                cancelled: CancellationException
            ) {
                throw cancelled
            } catch (error: Exception) {
                Result.failure(error)
            }
        }

    private suspend fun waitForConvexAuthentication(
        session: LibrarySyncSession,
        timeoutMs: Long = 15_000
    ): Boolean {
        val deadline = android.os.SystemClock.elapsedRealtime() + timeoutMs
        while (android.os.SystemClock.elapsedRealtime() < deadline &&
            currentLibrarySession() == session
        ) {
            if (repository.isAuthenticated) return true
            repository.convex.loginFromCache()
            delay(250)
        }
        return repository.isAuthenticated && currentLibrarySession() == session
    }
}
