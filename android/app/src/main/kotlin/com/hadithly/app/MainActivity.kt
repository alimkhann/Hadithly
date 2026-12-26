package com.hadithly.app

import android.content.Intent
import android.content.res.Configuration
import android.os.Build
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.annotation.RequiresApi
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.LayoutDirection
import com.hadithly.app.core.data.ReaderTargetSource
import com.hadithly.app.core.links.CanonicalHadithLink
import com.hadithly.app.core.preferences.LocaleFallback
import com.hadithly.app.core.push.notificationHadithTarget
import com.hadithly.app.core.settings.WithAppHapticFeedback
import com.hadithly.app.core.theme.ColdProcessLaunch
import com.hadithly.app.core.theme.HadithlyTheme
import com.hadithly.app.core.theme.WadiEnvironment
import com.hadithly.app.core.theme.WadiLaunch
import com.hadithly.app.core.widgets.ReadingWidgetRequest
import com.hadithly.app.features.activity.GuestReadingActivityScope
import com.hadithly.app.features.activity.LocalGuestReadingHost
import com.hadithly.app.features.activity.makeGuestReadingHost
import com.hadithly.app.features.auth.SignInScreen
import com.hadithly.app.features.main.MainTabs
import com.hadithly.app.features.onboarding.OnboardingFlow
import com.hadithly.app.features.reader.ReaderOpenTarget
import java.util.Locale
import kotlinx.coroutines.launch

/**
 * Top-level routing: onboarding (welcome → language → straight in) or the
 * main tabs. Guest mode is a first-class state — reading works without an
 * account. Sign-in lives in a full-screen dialog; post-sign-in sync happens
 * in SessionManager so every auth method converges on the same path.
 * Canonical https links (F3) route into the reader; malformed or foreign
 * links are ignored and the app opens wherever it normally would.
 */
class MainActivity : ComponentActivity() {
    private companion object {
        val coldEntry = ColdProcessLaunch()
    }
    private val guestReadingHost by lazy(LazyThreadSafetyMode.NONE) {
        makeGuestReadingHost(applicationContext)
    }
    internal var canonicalTarget by mutableStateOf<ReaderOpenTarget?>(null)
        private set
    override fun onStop() {
        (application as HadithlyApplication).analytics.flush()
        super.onStop()
    }
    private var notificationTarget by mutableStateOf<ReaderOpenTarget?>(null)
    private var continueWidgetRequest by mutableStateOf<Long?>(null)
    private var readingWidgetRequest by mutableStateOf<ReadingWidgetRequest?>(null)

    override fun onCreate(savedInstanceState: Bundle?) {
        // The platform starting window is black and contains no launcher-logo animation.
        setTheme(R.style.Theme_Hadithly)
        super.onCreate(savedInstanceState)
        val cold = coldEntry.claim()
        if (BuildConfig.AUTOMATION && intent?.getStringExtra("fixture") == "la1_crash") {
            com.hadithly.app.core.diagnostics.CrashReporting.setConsent(true)
            android.os.Handler(android.os.Looper.getMainLooper()).postDelayed({
                error("LA1SyntheticFailure")
            }, 3000)
        }
        if (BuildConfig.AUTOMATION && intent?.getStringExtra("fixture") == "la1_disable") {
            com.hadithly.app.core.diagnostics.CrashReporting.setConsent(false)
        }
        enableEdgeToEdge()
        canonicalTarget = canonicalTargetFrom(intent)
        notificationTarget = notificationTarget(intent)
        continueWidgetRequest = widgetContinueRequest(intent)
        readingWidgetRequest =
            if (savedInstanceState == null) readingWidgetRequest(intent) else null
        val fixtureExtras = if (BuildConfig.AUTOMATION &&
            intent?.getStringExtra("fixture") == "r4"
        ) {
            intent.extras
        } else {
            null
        }
        setContent {
            WithAppHapticFeedback {
                if (fixtureExtras != null) {
                    HadithlyTheme {
                        com.hadithly.app.features.reader.ReaderTypographicFixture(
                            extras = fixtureExtras
                        )
                    }
                } else {
                    CompositionLocalProvider(LocalGuestReadingHost provides guestReadingHost) {
                        LocalizedRootApp(
                            canonicalTarget = canonicalTarget,
                            notificationTarget = notificationTarget,
                            continueWidgetRequest = continueWidgetRequest,
                            readingWidgetRequest = readingWidgetRequest,
                            cold = cold
                        )
                    }
                }
            }
        }
    }

    override fun onResume() {
        super.onResume()
        guestReadingHost.resumed(true)
    }

    override fun onPause() {
        guestReadingHost.resumed(false)
        super.onPause()
    }

    @RequiresApi(Build.VERSION_CODES.Q)
    override fun onTopResumedActivityChanged(isTopResumedActivity: Boolean) {
        super.onTopResumedActivityChanged(isTopResumedActivity)
        guestReadingHost.topResumed(isTopResumedActivity)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        canonicalTargetFrom(intent)?.let { canonicalTarget = it }
        notificationTarget(intent)?.let { notificationTarget = it }
        widgetContinueRequest(intent)?.let { continueWidgetRequest = it }
        readingWidgetRequest(intent)?.let { readingWidgetRequest = it }
    }

    private fun readingWidgetRequest(
        intent: Intent?
    ): com.hadithly.app.core.widgets.ReadingWidgetRequest? =
        com.hadithly.app.core.widgets.ReadingWidgetRoute.fromAction(intent?.action)?.let {
            com.hadithly.app.core.widgets.ReadingWidgetRequest(
                it,
                android.os.SystemClock.elapsedRealtimeNanos()
            )
        }

    private fun canonicalTargetFrom(intent: Intent?): ReaderOpenTarget? {
        val uri = intent?.data ?: return null
        val link = CanonicalHadithLink.parse(
            uri.scheme,
            uri.host,
            uri.path,
            uri.encodedPath,
            uri.encodedQuery
        )
        return link?.let { ReaderOpenTarget.link(it) }
    }

    private fun notificationTarget(intent: android.content.Intent?): ReaderOpenTarget? {
        if (intent == null) return null
        val target = notificationHadithTarget(
            mapOf(
                "collectionSlug" to intent.getStringExtra("collectionSlug"),
                "providerHadithId" to intent.getStringExtra("providerHadithId"),
                "volumeId" to intent.getStringExtra("volumeId"),
                "provider" to intent.getStringExtra("provider"),
                "canonicalId" to intent.getStringExtra("canonicalId")
            ),
        ) ?: return null
        return ReaderOpenTarget.daily(
            target.passage,
            target.collectionName,
            target.volumeId,
            if (intent.getBooleanExtra("widgetDaily", false)) {
                ReaderTargetSource.WIDGET
            } else {
                ReaderTargetSource.NOTIFICATION
            }
        )
    }

    private fun widgetContinueRequest(intent: android.content.Intent?): Long? =
        if (intent?.getBooleanExtra("widgetContinue", false) == true) System.nanoTime() else null
}

/** Applies the synced UI locale to resources and directional Compose layout. */
@Composable
private fun LocalizedRootApp(
    canonicalTarget: ReaderOpenTarget?,
    notificationTarget: ReaderOpenTarget?,
    continueWidgetRequest: Long?,
    readingWidgetRequest: com.hadithly.app.core.widgets.ReadingWidgetRequest?,
    cold: Boolean
) {
    val baseContext = LocalContext.current
    val app = baseContext.applicationContext as HadithlyApplication
    val preferences by app.preferences.preferences.collectAsState()
    val modernOnboardingLaunch = remember {
        !BuildConfig.AUTOMATION && !app.settings.onboardingCompleted.value
    }
    val baseConfiguration = LocalConfiguration.current
    val localizedConfiguration = remember(baseConfiguration, preferences.uiLocale) {
        Configuration(baseConfiguration).apply {
            setLocale(Locale.forLanguageTag(preferences.uiLocale))
        }
    }
    val localizedResources = remember(baseContext, localizedConfiguration) {
        baseContext.createConfigurationContext(localizedConfiguration).resources
    }
    val layoutDirection = if (LocaleFallback.isRTL(preferences.uiLocale)) {
        LayoutDirection.Rtl
    } else {
        LayoutDirection.Ltr
    }

    CompositionLocalProvider(
        com.hadithly.app.core.theme.LocalWadiFixtures provides (
            BuildConfig.AUTOMATION &&
                (baseContext as? MainActivity)?.intent?.getBooleanExtra("wadiFixtures", false) ==
                true
            ),
        LocalConfiguration provides localizedConfiguration,
        LocalResources provides localizedResources,
        androidx.compose.ui.platform.LocalLayoutDirection provides layoutDirection
    ) {
        HadithlyTheme(theme = preferences.appTheme) {
            WadiEnvironment {
                WadiLaunch(
                    cold = cold,
                    skip =
                    modernOnboardingLaunch || canonicalTarget != null ||
                        notificationTarget != null ||
                        continueWidgetRequest != null || readingWidgetRequest != null ||
                        BuildConfig.AUTOMATION
                ) {
                    RootApp(
                        canonicalTarget = canonicalTarget,
                        notificationTarget = notificationTarget,
                        continueWidgetRequest = continueWidgetRequest,
                        readingWidgetRequest = readingWidgetRequest
                    )
                }
            }
        }
    }
}

@Composable
fun RootApp(
    canonicalTarget: ReaderOpenTarget? = null,
    notificationTarget: ReaderOpenTarget? = null,
    continueWidgetRequest: Long? = null,
    readingWidgetRequest: com.hadithly.app.core.widgets.ReadingWidgetRequest? = null
) {
    val app = LocalContext.current.applicationContext as HadithlyApplication
    val onboardingCompleted by app.settings.onboardingCompleted.collectAsState()
    val actualOnboarding =
        !BuildConfig.AUTOMATION && !com.hadithly.app.core.theme.LocalWadiFixtures.current
    val preferences by app.preferences.preferences.collectAsState()

    var showSignIn by remember { mutableStateOf(false) }

    if (onboardingCompleted) {
        GuestReadingActivityScope(allowed = !showSignIn) {
            val overlaySemantics = if (showSignIn) Modifier.clearAndSetSemantics {} else Modifier
            Box(Modifier.fillMaxSize().then(overlaySemantics)) {
                BetaFeedbackHost(active = !showSignIn) {
                    MainTabs(
                        onShowSignIn = { showSignIn = true },
                        signInVisible = showSignIn,
                        canonicalTarget = canonicalTarget,
                        notificationTarget = notificationTarget,
                        continueWidgetRequest = continueWidgetRequest,
                        readingWidgetRequest = readingWidgetRequest
                    )
                }
            }
        }
    } else {
        OnboardingFlow(
            selectedLanguage = preferences.uiLocale,
            onSelectLanguage = app.preferences::setUILocale,
            onComplete = {
                app.settings.finishOnboarding(
                    promptPending = false,
                    telemetryPending = actualOnboarding
                )
            }
        )
    }

    if (showSignIn) {
        SignInScreen(
            onAuthenticated = {
                app.appScope.launch { app.session.completeSignIn() }
                showSignIn = false
            },
            onDismiss = { showSignIn = false },
        )
    }
}
