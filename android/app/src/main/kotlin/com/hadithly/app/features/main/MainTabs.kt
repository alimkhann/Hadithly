package com.hadithly.app.features.main

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.widget.Toast
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.clerk.api.Clerk
import com.hadithly.app.HadithlyApplication
import com.hadithly.app.R
import com.hadithly.app.core.data.latestContinueEntry
import com.hadithly.app.core.session.currentLibrarySession
import com.hadithly.app.core.theme.WadiBackdrop
import com.hadithly.app.features.library.LibraryEdition
import com.hadithly.app.features.library.LibraryLayout
import com.hadithly.app.features.library.LibraryScreen
import com.hadithly.app.features.library.freshCollection
import com.hadithly.app.features.library.libraryWorkIdentity
import com.hadithly.app.features.reader.ReaderEntry
import com.hadithly.app.features.reader.ReaderEntryOrigin
import com.hadithly.app.features.reader.ReaderOpenTarget
import com.hadithly.app.features.reader.matchesReaderDisplay
import com.hadithly.app.features.reader.readerEntryBackdrop
import com.hadithly.app.features.saved.SavedFilter
import com.hadithly.app.features.saved.SavedScreen
import com.hadithly.app.features.saved.SavedUndoBanner
import com.hadithly.app.features.settings.SettingsScreen
import com.hadithly.app.features.today.TodayScreen
import com.hadithly.app.features.widgets.continueWidgetTarget
import com.hadithly.app.features.widgets.guestContinueWidgetTarget
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch

internal fun shouldRequestOnboardingNotifications(pending: Boolean, todayVisible: Boolean, routePending: Boolean): Boolean =
    pending && todayVisible && !routePending

/** Reach the dependency graph without a DI framework. */
@Composable
fun rememberApp(): HadithlyApplication =
    LocalContext.current.applicationContext as HadithlyApplication

internal fun canOpenLibraryTopic(
    tab: Int,
    resumed: Boolean,
    settingsOpen: Boolean,
    signInVisible: Boolean,
    readerOpen: Boolean,
    incomingRoute: Boolean,
    sameTicket: Boolean = true
): Boolean = sameTicket && tab == 1 && resumed && !settingsOpen && !signInVisible && !readerOpen &&
    !incomingRoute

@Composable
internal fun MainTabs(
    onShowSignIn: () -> Unit,
    signInVisible: Boolean = false,
    canonicalTarget: ReaderOpenTarget? = null,
    notificationTarget: ReaderOpenTarget? = null,
    continueWidgetRequest: Long? = null,
    resolveFresh: suspend HadithlyApplication.(String, String) -> LibraryEdition? = { slug, name ->
        freshCollection(slug, name)
    }
) {
    val app = rememberApp()
    val progress by app.library.progress.collectAsState()
    val widgetGuest by app.guestContinue.entry.collectAsState()
    val authReady by Clerk.isInitialized.collectAsState()
    val widgetSession by Clerk.sessionFlow.collectAsState()
    val promptPending by app.settings.onboardingNotificationPromptPending.collectAsState()
    var tab by rememberSaveable { mutableIntStateOf(0) }
    var settingsOpen by rememberSaveable { mutableStateOf(false) }
    val rootState = rememberSaveableStateHolder()
    val visibleTab = tab.takeIf { it in 0..2 } ?: 0
    var libraryLayout by rememberSaveable { mutableStateOf(LibraryLayout.GRID) }
    var savedFilter by rememberSaveable { mutableStateOf(SavedFilter.All) }
    var readerTarget by remember { mutableStateOf<ReaderOpenTarget?>(null) }
    var topicRouteEpoch by remember { mutableStateOf(0L) }
    fun openReader(target: ReaderOpenTarget) {
        topicRouteEpoch++
        readerTarget = target
    }
    fun selectTab(next: Int) {
        if (tab != next) topicRouteEpoch++
        tab = next
    }
    var consumedCanonicalTarget by remember { mutableStateOf<Long?>(null) }
    var consumedContinueRequest by remember { mutableStateOf<Long?>(null) }
    var continueOwner by remember(continueWidgetRequest) { mutableStateOf<String?>(null) }
    var consumedNotificationTarget by remember { mutableStateOf<Long?>(null) }
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    var resumed by remember(lifecycle) { mutableStateOf(lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)) }
    DisposableEffect(lifecycle) {
        val observer = LifecycleEventObserver { _, _ ->
            val active = lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)
            if (resumed && !active) topicRouteEpoch++
            resumed = active
        }
        lifecycle.addObserver(observer)
        onDispose { lifecycle.removeObserver(observer) }
    }
    val permissionLauncher = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (granted) app.session.acceptOnboardingNotificationGrant() else app.settings.clearOnboardingPromptOwner()
    }

    LaunchedEffect(signInVisible) {
        if (signInVisible) topicRouteEpoch++
    }

    LaunchedEffect(canonicalTarget?.instanceKey) {
        if (canonicalTarget != null) {
            consumedCanonicalTarget = canonicalTarget.instanceKey
            openReader(canonicalTarget)
        }
    }

    LaunchedEffect(notificationTarget?.instanceKey) {
        if (notificationTarget != null) {
            consumedNotificationTarget = notificationTarget.instanceKey
            openReader(notificationTarget)
        }
    }

    LaunchedEffect(continueWidgetRequest, progress, widgetGuest, authReady, widgetSession) {
        if (continueWidgetRequest == null || continueWidgetRequest == consumedContinueRequest ||
            !authReady
        ) {
            return@LaunchedEffect
        }
        val identity = widgetSession?.id ?: "guest"
        if (continueOwner == null) {
            continueOwner = identity
            app.library.refresh()
        }
        if (continueOwner != identity) {
            topicRouteEpoch++
            consumedContinueRequest = continueWidgetRequest
            return@LaunchedEffect
        }
        val scope = app.library.actionScope
        if (!app.library.isActionCurrent(scope) ||
            widgetSession != null && currentLibrarySession() == null
        ) {
            return@LaunchedEffect
        }
        val entries = app.library.progress.value
        val guestTarget = app.guestContinueWidgetTarget(widgetGuest)
        val target = continueWidgetTarget(entries, guestTarget)
        if (target != null) {
            openReader(target)
            consumedContinueRequest = continueWidgetRequest
        } else if (latestContinueEntry(entries)?.isUnavailable == true) {
            topicRouteEpoch++
            consumedContinueRequest = continueWidgetRequest
            Toast.makeText(app, R.string.continue_passage_unavailable, Toast.LENGTH_LONG).show()
        }
    }

    fun hasPendingReaderRoute(): Boolean {
        val linkKey = canonicalTarget?.instanceKey
        val notificationKey = notificationTarget?.instanceKey
        return (linkKey != null && linkKey != consumedCanonicalTarget) ||
            (notificationKey != null && notificationKey != consumedNotificationTarget) ||
            (continueWidgetRequest != null && continueWidgetRequest != consumedContinueRequest)
    }

    val todayVisible =
        resumed && visibleTab == 0 && !settingsOpen && readerTarget == null && !signInVisible
    val promptReady = shouldRequestOnboardingNotifications(
        promptPending,
        todayVisible,
        hasPendingReaderRoute()
    )
    LaunchedEffect(promptReady) {
        if (!promptReady) return@LaunchedEffect
        withFrameNanos { }
        val stillVisible =
            resumed && visibleTab == 0 && !settingsOpen && readerTarget == null && !signInVisible
        if (!shouldRequestOnboardingNotifications(
                app.settings.onboardingNotificationPromptPending.value,
                stillVisible,
                hasPendingReaderRoute()
            )
        ) {
            return@LaunchedEffect
        }
        app.settings.consumeOnboardingNotificationPrompt(currentLibrarySession()?.subject)
        if (Build.VERSION.SDK_INT >= 33 && ContextCompat.checkSelfPermission(app, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
            permissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
        } else app.session.acceptOnboardingNotificationGrant()
    }

    val scope = rememberCoroutineScope()
    var opening by remember { mutableStateOf<Job?>(null) }
    DisposableEffect(tab, settingsOpen, readerTarget?.instanceKey, signInVisible, resumed) {
        onDispose { opening?.cancel() }
    }

    fun openCollection(
        slug: String,
        name: String,
        origin: ReaderEntryOrigin?,
        explicitEdition: Boolean = false
    ) {
        opening?.cancel()
        val sourceTab = tab
        opening = scope.launch {
            val opensWith = app.library.actionScope
            val edition = if (explicitEdition) {
                LibraryEdition(slug, name)
            } else {
                app.resolveFresh(slug, name) ?: return@launch
            }
            if (tab != sourceTab || settingsOpen || !resumed || readerTarget != null ||
                signInVisible ||
                !app.library.isActionCurrent(opensWith)
            ) {
                return@launch
            }
            val settings = app.preferences.preferences.value
            val work = libraryWorkIdentity(edition.slug)
            val profile = app.preferences.readingProfile(work, currentLibrarySession()?.subject)
                .forReference(edition.slug)
            val guest = app.guestContinueWidgetTarget(app.guestContinue.entry.value)?.takeIf {
                it.slug == edition.slug && it.guestPosition?.matchesReaderDisplay(
                    settings.translationLocale,
                    profile,
                    settings
                ) == true
            }
            openReader(
                ReaderOpenTarget.collection(
                    edition.slug,
                    edition.name,
                    app.library.progress.value,
                    origin,
                    guest
                )
            )
        }
    }

    if (settingsOpen) {
        Box(Modifier.fillMaxSize().readerEntryBackdrop(readerTarget != null)) {
            WadiBackdrop()
            Box(Modifier.fillMaxSize().safeDrawingPadding()) {
                SettingsScreen(onClose = { settingsOpen = false }, onShowSignIn = onShowSignIn)
            }
        }
    } else {
        rootState.SaveableStateProvider("root-tabs") {
            Box(Modifier.fillMaxSize()) {
                RootTabScaffold(
                    selected = visibleTab,
                    onSelect = ::selectTab,
                    modifier = Modifier.readerEntryBackdrop(readerTarget != null),
                    aboveDock = {
                        SavedUndoBanner(Modifier.padding(horizontal = 16.dp, vertical = 8.dp))
                    }
                ) {
                    when (visibleTab) {
                        0 -> TodayScreen(
                            onOpenTarget = ::openReader,
                            onOpenShelf = { openCollection(it.slug, it.name, it.entryOrigin) },
                            onOpenSettings = {
                                opening?.cancel()
                                topicRouteEpoch++
                                settingsOpen = true
                            }
                        )
                        1 -> LibraryScreen(
                            layout = libraryLayout,
                            onLayoutChange = { libraryLayout = it },
                            onChoosingEdition = { opening?.cancel() },
                            onOpenCollection = { slug, name, origin ->
                                openCollection(slug, name, origin)
                            },
                            onOpenEdition = { slug, name, origin ->
                                openCollection(slug, name, origin, explicitEdition = true)
                            },
                            topicRouteEpoch = topicRouteEpoch,
                            onOpenTopic = { target, issued ->
                                if (target.reviewedTopic != null && canOpenLibraryTopic(
                                        tab,
                                        resumed,
                                        settingsOpen,
                                        signInVisible,
                                        readerTarget != null,
                                        hasPendingReaderRoute(),
                                        sameTicket =
                                        issued == topicRouteEpoch
                                    )
                                ) {
                                    opening?.cancel()
                                    openReader(target)
                                }
                            }
                        )
                        2 -> SavedScreen(
                            filter = savedFilter,
                            onFilterSelect = { savedFilter = it },
                            filterBelowHeading = false,
                            onOpenTarget = ::openReader,
                            onOpenLibrary = { selectTab(1) }
                        )
                        else -> Unit
                    }
                }
            }
        }
    }

    readerTarget?.let { target ->
        ReaderEntry(target, onClose = { readerTarget = null }, onOpenSaved = {
            readerTarget = null
            selectTab(2)
            settingsOpen = false
        }, onOpenReferenceEdition = { slug, name ->
            openReader(ReaderOpenTarget(slug, name))
        })
    }
}
