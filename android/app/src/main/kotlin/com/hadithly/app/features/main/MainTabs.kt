package com.hadithly.app.features.main

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import android.view.accessibility.AccessibilityManager
import android.widget.Toast
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import com.clerk.api.Clerk
import com.hadithly.app.BuildConfig
import com.hadithly.app.HadithlyApplication
import com.hadithly.app.LocalFeedbackInProgress
import com.hadithly.app.R
import com.hadithly.app.core.data.LibrarySyncSession
import com.hadithly.app.core.data.latestContinueEntry
import com.hadithly.app.core.diagnostics.CrashReporting
import com.hadithly.app.core.session.currentLibrarySession
import com.hadithly.app.core.theme.LocalWadiFixtures
import com.hadithly.app.core.theme.WadiBackdrop
import com.hadithly.app.core.theme.WadiBackdropProfile
import com.hadithly.app.core.theme.rememberMotionAllowed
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
import com.hadithly.app.features.settings.ProfileScreen
import com.hadithly.app.features.settings.SettingsDestination
import com.hadithly.app.features.settings.SettingsDestinationScreen
import com.hadithly.app.features.today.TodayScreen
import com.hadithly.app.features.widgets.continueWidgetTarget
import com.hadithly.app.features.widgets.guestContinueWidgetTarget
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private class ProfileAnchorCache {
    var origin: ReaderEntryOrigin? = null
}

internal fun shouldRequestOnboardingNotifications(
    pending: Boolean,
    todayVisible: Boolean,
    routePending: Boolean
): Boolean = pending && todayVisible && !routePending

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
    readingWidgetRequest: com.hadithly.app.core.widgets.ReadingWidgetRequest? = null,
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
    val telemetryPending by app.settings.telemetryPromptPending.collectAsState()
    var telemetryVisible by remember { mutableStateOf(false) }
    val actualUserSurface = !BuildConfig.AUTOMATION && !LocalWadiFixtures.current
    val feedbackInProgress = LocalFeedbackInProgress.current
    val windowFocused = LocalWindowInfo.current.isWindowFocused
    val keyboardOpen = WindowInsets.ime.getBottom(LocalDensity.current) > 0
    val showTabLabels by app.settings.showTabLabels.collectAsState()
    var tab by rememberSaveable { mutableIntStateOf(0) }
    var settingsOpen by rememberSaveable { mutableStateOf(false) }
    var profileOrigin by remember { mutableStateOf<ReaderEntryOrigin?>(null) }
    val latestProfileAnchor = remember { ProfileAnchorCache() }
    val accessibility = remember(app) { app.getSystemService(AccessibilityManager::class.java) }
    var touchExploration by remember(accessibility) {
        mutableStateOf(accessibility?.isTouchExplorationEnabled == true)
    }
    DisposableEffect(accessibility) {
        val listener = AccessibilityManager.TouchExplorationStateChangeListener {
            touchExploration =
                it
        }
        accessibility?.addTouchExplorationStateChangeListener(listener)
        onDispose { accessibility?.removeTouchExplorationStateChangeListener(listener) }
    }
    val profileMotion = rememberMotionAllowed() && !touchExploration
    val profileProgress = remember { Animatable(if (settingsOpen) 1f else 0f) }
    val profileTransitionVisible by remember { derivedStateOf { profileProgress.value > 0f } }
    val profileNotSettled by remember { derivedStateOf { profileProgress.value < 1f } }
    val profileCovered = settingsOpen || profileTransitionVisible
    LaunchedEffect(settingsOpen, profileMotion) {
        val target = if (settingsOpen) 1f else 0f
        if (!profileMotion) {
            profileProgress.snapTo(target)
        } else if (profileProgress.value != target) {
            if (!settingsOpen) {
                // The Home stays alive while covered, so its data and latest
                // avatar geometry (even after a locale or rotation change) are ready.
                profileOrigin = latestProfileAnchor.origin ?: profileOrigin
                withFrameNanos { }
            }
            profileProgress.animateTo(
                target,
                tween(
                    if (settingsOpen) 320 else 280,
                    easing = if (settingsOpen) {
                        CubicBezierEasing(.19f, .78f, .25f, 1f)
                    } else {
                        CubicBezierEasing(.35f, 0f, .25f, 1f)
                    }
                )
            )
        }
    }
    var homePlusOffer by remember { mutableStateOf<LibrarySyncSession?>(null) }
    var homePlusManagement by remember { mutableStateOf<LibrarySyncSession?>(null) }
    val rootState = rememberSaveableStateHolder()
    val visibleTab = tab.takeIf { it in 0..2 } ?: 0
    var libraryLayout by rememberSaveable { mutableStateOf(LibraryLayout.GRID) }
    var libraryShelfSelection by rememberSaveable { mutableStateOf<String?>(null) }
    var savedFilter by rememberSaveable { mutableStateOf(SavedFilter.All) }
    var readerTarget by remember { mutableStateOf<ReaderOpenTarget?>(null) }
    var topicRouteEpoch by remember { mutableStateOf(0L) }
    var pendingReadingWidget by remember {
        mutableStateOf<com.hadithly.app.core.widgets.ReadingWidgetRequest?>(null)
    }
    fun openReader(target: ReaderOpenTarget) {
        topicRouteEpoch++
        pendingReadingWidget = null
        homePlusOffer = null
        homePlusManagement = null
        readerTarget = target
    }
    fun selectTab(next: Int) {
        if (next !=
            0
        ) {
            pendingReadingWidget = null
            homePlusOffer = null
            homePlusManagement = null
        }
        if (tab != next) topicRouteEpoch++
        tab = next
    }
    var consumedCanonicalTarget by remember { mutableStateOf<Long?>(null) }
    var consumedContinueRequest by remember { mutableStateOf<Long?>(null) }
    var continueOwner by remember(continueWidgetRequest) { mutableStateOf<String?>(null) }
    var consumedNotificationTarget by remember { mutableStateOf<Long?>(null) }
    var consumedReadingWidget by remember { mutableStateOf<Long?>(null) }
    LaunchedEffect(readingWidgetRequest?.nonce, signInVisible) {
        val request = readingWidgetRequest ?: return@LaunchedEffect
        if (signInVisible || request.nonce == consumedReadingWidget) return@LaunchedEffect
        consumedReadingWidget = request.nonce
        topicRouteEpoch++
        readerTarget = null
        settingsOpen = false
        homePlusOffer = null
        homePlusManagement = null
        selectTab(0)
        pendingReadingWidget = request
    }

    val lifecycle = LocalLifecycleOwner.current.lifecycle
    var resumed by remember(lifecycle) {
        mutableStateOf(lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED))
    }
    DisposableEffect(lifecycle) {
        val observer = LifecycleEventObserver { _, _ ->
            val active = lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)
            if (resumed && !active) topicRouteEpoch++
            resumed = active
        }
        lifecycle.addObserver(observer)
        onDispose { lifecycle.removeObserver(observer) }
    }
    val permissionLauncher =
        rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
            if (granted) {
                app.session.acceptOnboardingNotificationGrant()
            } else {
                app.settings.clearOnboardingPromptOwner()
            }
        }

    LaunchedEffect(signInVisible) {
        if (signInVisible) {
            topicRouteEpoch++
            pendingReadingWidget = null
            homePlusOffer = null
            homePlusManagement =
                null
        }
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
            (continueWidgetRequest != null && continueWidgetRequest != consumedContinueRequest) ||
            (readingWidgetRequest != null && readingWidgetRequest.nonce != consumedReadingWidget) ||
            pendingReadingWidget != null
    }

    val todayVisible =
        resumed && visibleTab == 0 && !profileCovered && readerTarget == null && !signInVisible &&
            homePlusOffer == null &&
            homePlusManagement == null
    val promptReady = shouldRequestOnboardingNotifications(
        promptPending,
        todayVisible,
        hasPendingReaderRoute()
    )
    LaunchedEffect(promptReady) {
        if (!promptReady) return@LaunchedEffect
        withFrameNanos { }
        val stillVisible =
            resumed && visibleTab == 0 && !profileCovered && readerTarget == null &&
                !signInVisible &&
                homePlusOffer == null &&
                homePlusManagement == null
        if (!shouldRequestOnboardingNotifications(
                app.settings.onboardingNotificationPromptPending.value,
                stillVisible,
                hasPendingReaderRoute()
            )
        ) {
            return@LaunchedEffect
        }
        app.settings.consumeOnboardingNotificationPrompt(currentLibrarySession()?.subject)
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(app, Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            permissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
        } else {
            app.session.acceptOnboardingNotificationGrant()
        }
    }

    val usageExplicit = app.analytics.hasExplicitPreference
    val crashExplicit = CrashReporting.hasExplicitPreference
    val routePending = hasPendingReaderRoute()
    val telemetryReady = shouldOfferTelemetryConsent(
        telemetryPending,
        actualUserSurface && authReady && todayVisible,
        promptPending || routePending || feedbackInProgress || keyboardOpen || !windowFocused,
        usageExplicit,
        crashExplicit
    )
    LaunchedEffect(telemetryPending, usageExplicit, crashExplicit, actualUserSurface) {
        if (telemetryPending && actualUserSurface &&
            (usageExplicit || crashExplicit)
        ) {
            app.settings.consumeTelemetryPrompt()
        }
    }
    LaunchedEffect(telemetryReady) {
        if (!telemetryReady) return@LaunchedEffect
        delay(3_000)
        if (app.analytics.hasExplicitPreference || CrashReporting.hasExplicitPreference) {
            app.settings.consumeTelemetryPrompt()
        } else if (app.settings.consumeTelemetryPrompt()) {
            telemetryVisible = true
        }
    }
    // External routes and shake feedback outrank this optional dialog. Its own window
    // focus loss must not dismiss it, and dismissing never enables telemetry.
    LaunchedEffect(
        visibleTab,
        profileCovered,
        readerTarget,
        signInVisible,
        homePlusOffer,
        homePlusManagement,
        routePending,
        feedbackInProgress
    ) {
        if (telemetryVisible &&
            (
                visibleTab != 0 || profileCovered || readerTarget != null || signInVisible ||
                    homePlusOffer != null || homePlusManagement != null || routePending ||
                    feedbackInProgress
                )
        ) {
            telemetryVisible = false
        }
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
            val guest = app.guestContinue.recentEntries.value.firstNotNullOfOrNull { entry ->
                app.guestContinueWidgetTarget(entry)?.takeIf {
                    it.slug == edition.slug && it.guestPosition?.matchesReaderDisplay(
                        settings.translationLocale,
                        profile,
                        settings
                    ) == true
                }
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

    val actualOwner = currentLibrarySession()
    LaunchedEffect(widgetSession, authReady) {
        if (homePlusOffer != actualOwner) homePlusOffer = null
        if (homePlusManagement != actualOwner) homePlusManagement = null
    }
    if (homePlusManagement != null && homePlusManagement == actualOwner) {
        BackHandler { homePlusManagement = null }
        Box(Modifier.fillMaxSize().safeDrawingPadding()) {
            SettingsDestinationScreen(SettingsDestination.SUBSCRIPTION, {
                homePlusManagement = null
            }, onShowSignIn)
        }
    } else {
        Box(Modifier.fillMaxSize()) {
            rootState.SaveableStateProvider("root-tabs") {
                key(widgetSession?.id, authReady) {
                    ProfileCoveredHomeLifecycle(visible = !profileCovered) {
                        Box(
                            Modifier.fillMaxSize().graphicsLayer {
                                // Keep Home's scroll and loaded content while Profile is opaque;
                                // do not redraw the covered root, or re-fetch it on the way back.
                                alpha = if (settingsOpen && !profileNotSettled) 0f else 1f
                            }.then(
                                if (profileCovered) {
                                    Modifier.pointerInput(Unit) {
                                        awaitPointerEventScope {
                                            while (true) {
                                                awaitPointerEvent(
                                                    PointerEventPass.Initial
                                                ).changes.forEach {
                                                    it.consume()
                                                }
                                            }
                                        }
                                    }
                                } else {
                                    Modifier
                                }
                            )
                        ) {
                            RootTabScaffold(
                                selected = visibleTab,
                                onSelect = ::selectTab,
                                showLabels = showTabLabels,
                                modifier = Modifier.readerEntryBackdrop(
                                    readerTarget != null || profileCovered
                                ),
                                aboveDock = {
                                    SavedUndoBanner(
                                        Modifier.padding(horizontal = 16.dp, vertical = 8.dp)
                                    )
                                }
                            ) {
                                when (visibleTab) {
                                    0 -> TodayScreen(
                                        onOpenTarget = ::openReader,
                                        onOpenShelf = {
                                            openCollection(it.slug, it.name, it.entryOrigin)
                                        },
                                        readingWidgetRequest = pendingReadingWidget,
                                        onReadingWidgetConsumed = { pendingReadingWidget = null },
                                        plusLaunchPending = homePlusOffer != null,
                                        plusVisible =
                                        resumed && readerTarget == null && !signInVisible &&
                                            !profileCovered,
                                        foregroundVisible = !profileCovered,
                                        onOpenPlus = { owner ->
                                            if (homePlusOffer == null &&
                                                homePlusManagement == null &&
                                                !signInVisible &&
                                                !settingsOpen &&
                                                readerTarget == null && visibleTab == 0 &&
                                                resumed &&
                                                owner == currentLibrarySession()
                                            ) {
                                                if (owner == null && Clerk.isInitialized.value &&
                                                    Clerk.session == null &&
                                                    Clerk.user == null
                                                ) {
                                                    onShowSignIn()
                                                } else if (owner != null &&
                                                    !app.purchases.hasVerifiedProFor(owner)
                                                ) {
                                                    opening?.cancel()
                                                    pendingReadingWidget = null
                                                    topicRouteEpoch++
                                                    homePlusOffer = owner
                                                }
                                            }
                                        },
                                        onProfileOrigin = {
                                            if (!profileCovered) profileOrigin = it
                                        },
                                        onProfileReturnOrigin = { origin ->
                                            latestProfileAnchor.origin =
                                                origin
                                        },
                                        onOpenSettings = {
                                            pendingReadingWidget = null
                                            homePlusOffer = null
                                            opening?.cancel()
                                            topicRouteEpoch++
                                            settingsOpen = true
                                        }
                                    )
                                    1 -> LibraryScreen(
                                        layout = libraryLayout,
                                        onLayoutChange = { libraryLayout = it },
                                        shelfSelection = libraryShelfSelection,
                                        onShelfSelection = { libraryShelfSelection = it },
                                        onChoosingEdition = { opening?.cancel() },
                                        onOpenCollection = { slug, name, origin ->
                                            openCollection(slug, name, origin)
                                        },
                                        onOpenEdition = { slug, name, origin ->
                                            openCollection(
                                                slug,
                                                name,
                                                origin,
                                                explicitEdition = true
                                            )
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
            }
            if (profileCovered) {
                ProfileZoomLayer(
                    origin = profileOrigin,
                    progress = {
                        if (profileMotion) {
                            profileProgress.value
                        } else if (settingsOpen) {
                            1f
                        } else {
                            0f
                        }
                    },
                    motion = profileMotion,
                    acceptingInput = settingsOpen && !profileNotSettled,
                    coveredByReader = readerTarget != null
                ) {
                    WadiBackdrop(profile = WadiBackdropProfile.Library)
                    ProfileScreen(onClose = { settingsOpen = false }, onShowSignIn = onShowSignIn)
                }
            }
        }
    }

    homePlusOffer?.takeIf {
        it == currentLibrarySession() && !settingsOpen && !signInVisible &&
            visibleTab == 0 &&
            readerTarget == null
    }?.let { owner ->
        HomePlusOffer(owner, onDismiss = { homePlusOffer = null }, onManage = {
            if (owner == currentLibrarySession()) homePlusManagement = owner
            homePlusOffer = null
        })
    }

    if (telemetryVisible) {
        TelemetryConsentPrompt(
            onShare = { usage, crashes ->
                // An independently saved explicit setting always wins over this new-user prompt.
                if (!app.analytics.hasExplicitPreference && !CrashReporting.hasExplicitPreference) {
                    app.analytics.setConsentPreference(usage)
                    CrashReporting.setConsent(crashes)
                }
                telemetryVisible = false
            },
            onDontShare = {
                if (!app.analytics.hasExplicitPreference && !CrashReporting.hasExplicitPreference) {
                    app.analytics.setConsentPreference(false)
                    CrashReporting.setConsent(false)
                }
                telemetryVisible = false
            },
            onDismiss = { telemetryVisible = false }
        )
    }

    readerTarget?.let { target ->
        ReaderEntry(target, onClose = { readerTarget = null }, onOpenSaved = {
            readerTarget = null
            selectTab(2)
            settingsOpen = false
        }, onOpenReferenceEdition = { slug, name ->
            openReader(ReaderOpenTarget(slug, name))
        }, onOpenSavedReference = { ref ->
            openReader(ReaderOpenTarget.saved(ref, null))
        })
    }
}
