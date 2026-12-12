package com.hadithly.app.features.main

import android.Manifest
import android.content.pm.PackageManager
import android.os.Build
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.withFrameNanos
import com.hadithly.app.core.session.currentLibrarySession
import androidx.compose.ui.unit.dp
import com.hadithly.app.features.saved.SavedUndoBanner
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.EnterTransition
import androidx.compose.animation.ExitTransition
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.LayoutDirection
import com.hadithly.app.core.theme.InterfaceMotion
import com.hadithly.app.core.theme.rememberMotionAllowed
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.LocalReaderGlass
import com.hadithly.app.HadithlyApplication
import com.hadithly.app.features.library.LibraryScreen
import com.hadithly.app.features.reader.ReaderEntry
import com.hadithly.app.features.reader.ReaderOpenTarget
import com.hadithly.app.features.reader.readerEntryBackdrop
import com.hadithly.app.features.settings.SettingsScreen
import com.hadithly.app.features.saved.SavedFilter
import com.hadithly.app.features.saved.SavedScreen
import com.hadithly.app.features.today.TodayScreen
import com.hadithly.app.features.widgets.continueWidgetTarget

internal fun shouldRequestOnboardingNotifications(pending: Boolean, todayVisible: Boolean, routePending: Boolean): Boolean =
    pending && todayVisible && !routePending

/** Reach the dependency graph without a DI framework. */
@Composable
fun rememberApp(): HadithlyApplication =
    LocalContext.current.applicationContext as HadithlyApplication

@Composable
fun MainTabs(
    onShowSignIn: () -> Unit,
    signInVisible: Boolean = false,
    canonicalTarget: ReaderOpenTarget? = null,
    notificationTarget: ReaderOpenTarget? = null,
    continueWidgetRequest: Long? = null,
) {
    val app = rememberApp()
    val progress by app.library.progress.collectAsState()
    val promptPending by app.settings.onboardingNotificationPromptPending.collectAsState()
    var tab by rememberSaveable { mutableIntStateOf(0) }
    var settingsOpen by rememberSaveable { mutableStateOf(false) }
    var libraryShowsGrid by rememberSaveable { mutableStateOf(true) }
    var savedFilter by rememberSaveable { mutableStateOf(SavedFilter.All) }
    var readerTarget by remember { mutableStateOf<ReaderOpenTarget?>(null) }
    var consumedCanonicalTarget by remember { mutableStateOf<Long?>(null) }
    var consumedContinueRequest by remember { mutableStateOf<Long?>(null) }
    var consumedNotificationTarget by remember { mutableStateOf<Long?>(null) }
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    var resumed by remember(lifecycle) { mutableStateOf(lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED)) }
    DisposableEffect(lifecycle) {
        val observer = LifecycleEventObserver { _, _ -> resumed = lifecycle.currentState.isAtLeast(Lifecycle.State.RESUMED) }
        lifecycle.addObserver(observer)
        onDispose { lifecycle.removeObserver(observer) }
    }
    val permissionLauncher = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        if (granted) app.session.acceptOnboardingNotificationGrant() else app.settings.clearOnboardingPromptOwner()
    }

    LaunchedEffect(canonicalTarget?.instanceKey) {
        if (canonicalTarget != null) {
            consumedCanonicalTarget = canonicalTarget.instanceKey
            readerTarget = canonicalTarget
        }
    }

    LaunchedEffect(notificationTarget?.instanceKey) {
        if (notificationTarget != null) {
            consumedNotificationTarget = notificationTarget.instanceKey
            readerTarget = notificationTarget
        }
    }

    LaunchedEffect(continueWidgetRequest) {
        if (continueWidgetRequest != null && continueWidgetRequest != consumedContinueRequest) {
            app.library.refresh()
        }
    }

    LaunchedEffect(continueWidgetRequest, progress) {
        if (continueWidgetRequest != null && continueWidgetRequest != consumedContinueRequest) {
            continueWidgetTarget(progress)?.let {
                readerTarget = it
                consumedContinueRequest = continueWidgetRequest
            }
        }
    }

    fun hasPendingReaderRoute(): Boolean {
        val linkKey = canonicalTarget?.instanceKey
        val notificationKey = notificationTarget?.instanceKey
        return (linkKey != null && linkKey != consumedCanonicalTarget) ||
            (notificationKey != null && notificationKey != consumedNotificationTarget) ||
            (continueWidgetRequest != null && continueWidgetRequest != consumedContinueRequest)
    }

    fun todayIsVisible() =
        resumed && tab == 0 && !settingsOpen && readerTarget == null && !signInVisible
    val promptReady = shouldRequestOnboardingNotifications(
        promptPending,
        todayIsVisible(),
        hasPendingReaderRoute()
    )
    LaunchedEffect(promptReady) {
        if (!promptReady) return@LaunchedEffect
        withFrameNanos { }
        if (!shouldRequestOnboardingNotifications(
                app.settings.onboardingNotificationPromptPending.value,
                todayIsVisible(),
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

    Box(Modifier.fillMaxSize()) {
        RootTabScaffold(
            selected = tab.takeIf { it in 0..2 } ?: 0,
            onSelect = { tab = it },
            modifier = Modifier.readerEntryBackdrop(readerTarget != null || settingsOpen),
            headerVisible = readerTarget == null && !settingsOpen && !signInVisible && resumed,
            aboveDock = {
                SavedUndoBanner(Modifier.padding(horizontal = 16.dp, vertical = 8.dp))
            }
        ) {
            when (tab) {
                1 -> LibraryScreen(
                    showsGrid = libraryShowsGrid,
                    onShowsGridChange = { libraryShowsGrid = it }
                ) { slug, name, origin ->
                    readerTarget = ReaderOpenTarget.collection(
                        slug,
                        name,
                        app.library.progress.value,
                        origin
                    )
                }
                2 -> SavedScreen(
                    filter = savedFilter,
                    onFilterSelect = { savedFilter = it },
                    filterBelowHeading = false,
                    onOpenTarget = { readerTarget = it }
                )
                else -> TodayScreen(
                    onOpenTarget = { readerTarget = it },
                    onOpenSettings = { settingsOpen = true }
                )
            }
        }
        val forward = if (LocalLayoutDirection.current == LayoutDirection.Rtl) -1 else 1
        val animate = rememberMotionAllowed()
        AnimatedVisibility(
            visible = settingsOpen,
            enter = if (animate) {
                fadeIn(tween(InterfaceMotion.QUICK)) +
                    slideInHorizontally(tween(InterfaceMotion.STEP)) { forward * it / 8 }
            } else {
                EnterTransition.None
            },
            exit = if (animate) {
                fadeOut(tween(InterfaceMotion.QUICK)) +
                    slideOutHorizontally(tween(InterfaceMotion.QUICK)) { forward * it / 8 }
            } else {
                ExitTransition.None
            }
        ) {
            CompositionLocalProvider(LocalReaderGlass provides true) {
                Surface(
                    modifier = Modifier.fillMaxSize().readerEntryBackdrop(readerTarget != null),
                    color = LocalHadithlyColors.current.background
                ) {
                    Box(Modifier.fillMaxSize().safeDrawingPadding().imePadding()) {
                        SettingsScreen(
                            onShowSignIn = onShowSignIn,
                            onClose = { settingsOpen = false }
                        )
                    }
                }
            }
        }
    }

    readerTarget?.let { target ->
        ReaderEntry(target, onClose = { readerTarget = null }, onOpenSaved = {
            readerTarget = null
            settingsOpen = false
            tab = 2
        }, onOpenReferenceEdition = { slug, name ->
            readerTarget = ReaderOpenTarget(slug, name)
        })
    }
}
