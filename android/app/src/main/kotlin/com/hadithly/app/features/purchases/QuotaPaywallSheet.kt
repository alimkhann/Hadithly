@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package com.hadithly.app.features.purchases

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import android.os.PowerManager
import android.view.HapticFeedbackConstants
import android.view.accessibility.AccessibilityManager
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material.icons.outlined.Apps
import androidx.compose.material.icons.outlined.Devices
import androidx.compose.material.icons.outlined.FavoriteBorder
import androidx.compose.material.icons.outlined.Translate
import androidx.compose.material.icons.outlined.Widgets
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInParent
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.DialogWindowProvider
import androidx.compose.ui.zIndex
import androidx.core.view.WindowCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.clerk.api.Clerk
import com.hadithly.app.BuildConfig
import com.hadithly.app.HadithlyApplication
import com.hadithly.app.R
import com.hadithly.app.core.analytics.AnalyticsMetric
import com.hadithly.app.core.data.LibrarySyncSession
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.preferences.runtimeNoticeText
import com.hadithly.app.core.purchases.PurchaseManager
import com.hadithly.app.core.session.currentLibrarySession
import com.hadithly.app.core.settings.performAppHapticFeedback
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.LocalWadiScene
import com.hadithly.app.core.theme.PaywallMaterialColors
import com.hadithly.app.core.theme.Spacing
import com.hadithly.app.core.theme.WadiScene
import com.hadithly.app.core.theme.dockGlass
import com.hadithly.app.core.theme.rememberDockBackdrop
import com.hadithly.app.core.theme.rememberMotionAllowed
import com.hadithly.app.core.theme.rootTabScrollEdge
import com.hadithly.app.features.activity.localReadingTrendPreviewAllowed
import com.revenuecat.purchases.PackageType
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

private val PaywallGround = Color.Black
private val PaywallPanel = PaywallMaterialColors.panel
private val PaywallMuted = PaywallMaterialColors.mutedInk
internal fun paywallAccent(scene: WadiScene): Color = PaywallMaterialColors.accent(scene)
internal val LocalPaywallAccent = staticCompositionLocalOf { paywallAccent(WadiScene.WADI_RUM) }
private val LocalPlanGeometry = compositionLocalOf<((String, Rect?) -> Unit)?> { null }
private val PlanShape = RoundedCornerShape(22.dp)

// Same timing as the SwiftUI opening. All offsets are drawn, not measured.
internal object PaywallOpeningMotion {
    const val DURATION = 1.42f
    fun phase(elapsed: Float, from: Float, to: Float): Float {
        val t = ((elapsed - from) / (to - from)).coerceIn(0f, 1f)
        return t * t * (3f - 2f * t)
    }
    fun dock(elapsed: Float) = phase(elapsed, .30f, .84f)
    fun plans(elapsed: Float) = phase(elapsed, .62f, 1.06f)
    fun features(elapsed: Float) = phase(elapsed, .77f, 1.18f)
    fun footer(elapsed: Float) = phase(elapsed, .68f, 1.10f)
    fun ribbon(elapsed: Float) = phase(elapsed, 1f, DURATION)
}

internal enum class CheckoutStage {
    Plans,
    ContactingStore,
    Confirming,
    Welcome,
    PreviewStore,
    PreviewWelcome;

    val centered get() = this != Plans
    val preview get() = this == PreviewStore || this == PreviewWelcome
    val successful get() = this == Welcome || this == PreviewWelcome
}

internal fun checkoutStage(
    preview: CheckoutStage,
    verifiedWelcome: Boolean,
    purchasing: Boolean,
    restoring: Boolean,
    syncing: Boolean
): CheckoutStage = when {
    preview.preview -> preview
    verifiedWelcome -> CheckoutStage.Welcome
    purchasing &&
        !restoring -> if (syncing) CheckoutStage.Confirming else CheckoutStage.ContactingStore
    else -> CheckoutStage.Plans
}

internal enum class CheckoutCompletion { None, ClosePreview, UnlockAndClose }

internal fun checkoutCompletion(
    stage: CheckoutStage,
    verified: Boolean,
    dismissed: Boolean
): CheckoutCompletion = when {
    dismissed -> CheckoutCompletion.None
    stage == CheckoutStage.PreviewWelcome -> CheckoutCompletion.ClosePreview
    stage == CheckoutStage.Welcome && verified -> CheckoutCompletion.UnlockAndClose
    else -> CheckoutCompletion.None
}

sealed interface PaywallEntry {
    data object Quota : PaywallEntry
    data class General(val owner: LibrarySyncSession) : PaywallEntry

    fun permits(current: LibrarySyncSession?): Boolean = when (this) {
        // Reader scopes its quota flow and the purchase manager verifies identity.
        Quota -> true
        is General -> current == owner
    }
}

@Composable
fun QuotaPaywallSheet(
    purchases: PurchaseManager,
    onDismiss: () -> Unit,
    onUnlocked: () -> Unit,
    entry: PaywallEntry = PaywallEntry.Quota,
    memberManagement: Boolean = false,
    memberStatus: com.hadithly.app.core.data.SubscriptionStatusResult? = null
) {
    val activeSession by Clerk.sessionFlow.collectAsStateWithLifecycle()
    if (entry is PaywallEntry.General) {
        // Recompose on Clerk account/session changes, and check synchronously again
        // at each store operation to prevent a stale account's screen making a purchase.
        val validOwner =
            activeSession?.id == entry.owner.id && entry.permits(currentLibrarySession())
        if (!validOwner) {
            LaunchedEffect(entry) { onDismiss() }
            return
        }
    }
    fun permitsOperation() = entry.permits(currentLibrarySession())
    val state by purchases.state.collectAsStateWithLifecycle()
    if (memberManagement) {
        val owner = (entry as? PaywallEntry.General)?.owner
        val confirmed = owner != null && owner == currentLibrarySession() &&
            com.hadithly.app.features.settings.SettingsSubscription.showsMember(
                memberStatus,
                owner,
                purchases.hasVerifiedProFor(owner)
            )
        if (!confirmed) {
            LaunchedEffect(entry) { onDismiss() }
            return
        }
    }
    val context = LocalContext.current
    val appLocale = LocalConfiguration.current.locales[0]
    val app = context.applicationContext as HadithlyApplication
    val analytics = app.analytics
    val view = LocalView.current
    val scope = rememberCoroutineScope()
    val motionAllowed = rememberMotionAllowed()
    val animateCheckout = motionAllowed &&
        context.getSystemService(PowerManager::class.java)?.isPowerSaveMode != true &&
        context.getSystemService(AccessibilityManager::class.java)?.isTouchExplorationEnabled !=
        true
    // Preview is clearly separate and only available to the actual debug local app,
    // never on a configured store or a release/automation purchase manager.
    val localStorePreview =
        !memberManagement && localReadingTrendPreviewAllowed && !state.configured &&
            !state.hasProEntitlement &&
            purchases === app.purchases
    val activity = context.findActivity()
    val uri = LocalUriHandler.current
    var selected by remember(entry) { mutableStateOf<String?>(null) }
    var reportedAvailability by remember(entry) { mutableStateOf<Set<Boolean>>(emptySet()) }
    var attemptedRevision by remember(entry) { mutableStateOf<Int?>(null) }
    var attemptedUnlock by remember(entry) { mutableStateOf(false) }
    var didUnlock by remember(entry) { mutableStateOf(false) }
    var restoring by remember(entry) { mutableStateOf(false) }
    var attemptOwner by remember(entry) { mutableStateOf<LibrarySyncSession?>(null) }
    var performingOperation by remember(entry) { mutableStateOf(false) }
    var dispatched by remember(entry) { mutableStateOf(false) }
    var welcome by remember(entry) { mutableStateOf(false) }
    var previewStage by remember(entry) { mutableStateOf(CheckoutStage.Plans) }
    var didDismiss by remember(entry) { mutableStateOf(false) }

    fun matchingOwner(): Boolean {
        val owner = attemptOwner ?: return false
        return permitsOperation() && owner == currentLibrarySession() &&
            attemptedRevision == purchases.operationRevision
    }
    fun verifiedOwner(): Boolean =
        matchingOwner() && attemptOwner?.let(purchases::hasVerifiedProFor) == true
    val busy = performingOperation || state.purchasing
    val stage = checkoutStage(
        if (localStorePreview) previewStage else CheckoutStage.Plans,
        welcome && state.hasProEntitlement && verifiedOwner(),
        busy,
        restoring,
        state.outcome == PurchaseManager.Outcome.SYNCING
    )

    val displayPackages = state.packages.filter { option ->
        option.packageType in setOf(PackageType.ANNUAL, PackageType.MONTHLY) &&
            option.product.price.formatted.isNotBlank()
    }
    val monthlyPackage = displayPackages.firstOrNull { it.packageType == PackageType.MONTHLY }
    val annualPackage = displayPackages.firstOrNull { it.packageType == PackageType.ANNUAL }
    val annualSavings = if (monthlyPackage != null && annualPackage != null) {
        PaywallPricing.annualSavingsPercent(
            monthlyAmountMicros = monthlyPackage.product.price.amountMicros,
            monthlyCurrencyCode = monthlyPackage.product.price.currencyCode,
            annualAmountMicros = annualPackage.product.price.amountMicros,
            annualCurrencyCode = annualPackage.product.price.currencyCode
        )
    } else {
        null
    }
    LaunchedEffect(entry) {
        if (!permitsOperation() || memberManagement) return@LaunchedEffect
        analytics.record(AnalyticsMetric.paywallResultShown)
        if (localStorePreview) {
            selected = "local-preview-annual"
        } else {
            purchases.loadOffering()
        }
    }
    LaunchedEffect(state.packages, displayPackages, state.loading, state.errorMessage) {
        if (!memberManagement && !localStorePreview && !state.loading) {
            if (displayPackages.isNotEmpty() &&
                displayPackages.none { it.identifier == selected }
            ) {
                selected =
                    displayPackages.firstOrNull { it.packageType == PackageType.ANNUAL }?.identifier
                        ?: displayPackages.firstOrNull {
                            it.packageType == PackageType.MONTHLY
                        }?.identifier
            }
            if (displayPackages.isNotEmpty() && true !in reportedAvailability) {
                reportedAvailability = reportedAvailability + true
                analytics.record(AnalyticsMetric.paywallResultAvailable)
                analytics.flush()
            } else if (displayPackages.isEmpty() && state.errorMessage != null &&
                false !in reportedAvailability
            ) {
                reportedAvailability = reportedAvailability + false
                analytics.record(AnalyticsMetric.paywallResultUnavailable)
                analytics.flush()
            }
        }
    }
    fun completeUnlock() {
        if (memberManagement || !attemptedUnlock || didUnlock || !verifiedOwner()) return
        didUnlock = true
        if (purchases.state.value.outcome != PurchaseManager.Outcome.CONFIRMED) {
            analytics.record(
                if (restoring) {
                    AnalyticsMetric.purchaseResultRestoreConfirmed
                } else {
                    AnalyticsMetric.purchaseResultConfirmed
                }
            )
        }
        analytics.record(AnalyticsMetric.paywallResultConfirmed)
        welcome = true
        performingOperation = false
        dispatched = false
        view.performAppHapticFeedback(HapticFeedbackConstants.CONFIRM)
    }

    fun abandonAttempt() {
        attemptedUnlock = false
        attemptOwner = null
        attemptedRevision = null
        dispatched = false
        performingOperation = false
        restoring = false
    }

    // PurchaseManager owns the store and releases purchasing on cancellation,
    // failure, pending or backend completion. Never infer entitlement from a timer.
    LaunchedEffect(
        state.purchasing,
        state.hasProEntitlement,
        dispatched,
        welcome,
        activeSession?.id,
        purchases.operationRevision
    ) {
        // A different session (including the same account after reauthentication)
        // cannot inherit the pending presentation; the manager still owns its store receipt.
        if (attemptOwner != null && !matchingOwner()) {
            abandonAttempt()
            onDismiss()
        } else if (welcome && !verifiedOwner()) {
            welcome = false
            didUnlock = false
            abandonAttempt()
        } else if (dispatched && !purchases.state.value.purchasing && !restoring) {
            if (verifiedOwner()) completeUnlock() else abandonAttempt()
        }
    }

    fun finishWelcome() {
        when (checkoutCompletion(stage, welcome && verifiedOwner(), didDismiss)) {
            CheckoutCompletion.None -> Unit
            CheckoutCompletion.ClosePreview -> {
                didDismiss = true
                onDismiss() // Never unlocks or retries a translation.
            }
            CheckoutCompletion.UnlockAndClose -> {
                didDismiss = true
                onUnlocked()
                onDismiss()
            }
        }
    }
    fun dismissMeasured() {
        if (!didDismiss && !didUnlock) {
            didDismiss = true
            if (!memberManagement) analytics.record(AnalyticsMetric.paywallResultDismissed)
        }
        onDismiss()
    }

    fun restorePurchases() {
        if (!permitsOperation() || busy || localStorePreview) return
        attemptedRevision = purchases.operationRevision
        attemptOwner = currentLibrarySession()
        attemptedUnlock = true
        restoring = true
        performingOperation = true
        purchases.restore {
            if (it && verifiedOwner() && !memberManagement) {
                completeUnlock()
            } else {
                abandonAttempt()
            }
        }
    }

    val packageToBuy = displayPackages.firstOrNull { it.identifier == selected }
    val mayPurchase =
        !memberManagement && packageToBuy != null && activity != null && !state.loading &&
            !busy && !state.hasProEntitlement
    fun buySelected() {
        val purchase = packageToBuy ?: return
        val host = activity ?: return
        val owner = currentLibrarySession() ?: return
        if (!mayPurchase || !permitsOperation()) return
        attemptedRevision = purchases.operationRevision
        attemptOwner = owner
        attemptedUnlock = true
        restoring = false
        performingOperation = true
        analytics.record(AnalyticsMetric.paywallResultPurchaseStarted)
        view.performAppHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
        scope.launch {
            // Let the plate reach the middle before the real store activity appears.
            if (animateCheckout) delay(420)
            if (!matchingOwner()) {
                abandonAttempt()
                return@launch
            }
            purchases.purchase(host, purchase, ::completeUnlock)
            if (purchases.state.value.purchasing) {
                dispatched = true
            } else if (!welcome) {
                abandonAttempt()
            }
        }
    }

    val accent = paywallAccent(LocalWadiScene.current)
    Dialog(
        onDismissRequest = {
            when {
                stage.successful -> finishWelcome()
                stage == CheckoutStage.PreviewStore -> previewStage = CheckoutStage.Plans
                !busy -> dismissMeasured()
            }
        },
        properties = DialogProperties(
            usePlatformDefaultWidth = false,
            decorFitsSystemWindows = false,
            dismissOnClickOutside = false,
            dismissOnBackPress = !busy || stage.preview || stage == CheckoutStage.Welcome
        )
    ) {
        val window = (LocalView.current.parent as? DialogWindowProvider)?.window
        SideEffect {
            window?.let {
                WindowCompat.getInsetsController(it, it.decorView).apply {
                    isAppearanceLightStatusBars = false
                    isAppearanceLightNavigationBars = false
                }
            }
        }
        val context = LocalContext.current
        val motionAllowed = rememberMotionAllowed()
        val animateOpening = motionAllowed &&
            context.getSystemService(PowerManager::class.java)?.isPowerSaveMode != true &&
            context.getSystemService(AccessibilityManager::class.java)?.isTouchExplorationEnabled !=
            true
        val opening =
            remember { Animatable(if (animateOpening) 0f else PaywallOpeningMotion.DURATION) }
        LaunchedEffect(animateOpening) {
            if (animateOpening && opening.value < PaywallOpeningMotion.DURATION) {
                opening.animateTo(
                    PaywallOpeningMotion.DURATION,
                    tween(
                        durationMillis =
                        ((PaywallOpeningMotion.DURATION - opening.value) * 1000).toInt(),
                        easing = LinearEasing
                    )
                )
            } else {
                opening.snapTo(PaywallOpeningMotion.DURATION)
            }
        }
        CompositionLocalProvider(LocalPaywallAccent provides accent) {
            BoxWithConstraints(Modifier.fillMaxSize().background(PaywallGround)) {
                val closeBackdrop = rememberDockBackdrop()
                val topInset = WindowInsets.safeDrawing.asPaddingValues().calculateTopPadding()
                val dividerWidth = maxWidth
                val density = LocalDensity.current
                val heroTravel =
                    with(density) { (maxHeight / 2 - topInset - 159.dp).coerceAtLeast(0.dp).toPx() }
                val scroll = rememberScrollState()
                val centered by animateFloatAsState(
                    if (stage.centered) 1f else 0f,
                    animationSpec = if (animateCheckout) {
                        spring(
                            dampingRatio = .88f,
                            stiffness = 210f
                        )
                    } else {
                        snap()
                    },
                    label = "checkout plate"
                )
                val fade by animateFloatAsState(
                    if (stage.centered) 0f else 1f,
                    animationSpec = if (animateCheckout) tween(260) else snap(),
                    label = "checkout controls"
                )
                Column(
                    Modifier.align(Alignment.Center).widthIn(max = 540.dp).fillMaxSize()
                        .then(if (stage.centered) Modifier.clearAndSetSemantics {} else Modifier)
                ) {
                    Column(
                        Modifier.weight(
                            1f
                        ).fillMaxWidth().rootTabScrollEdge(
                            closeBackdrop,
                            topInset
                        ).verticalScroll(scroll, enabled = !stage.centered)
                            .testTag("paywall.quota"),
                        horizontalAlignment = Alignment.CenterHorizontally
                    ) {
                        Spacer(Modifier.height(topInset + 48.dp))
                        HadithlyPlusPlateHero(
                            Modifier.fillMaxWidth().height(222.dp).zIndex(1f).graphicsLayer {
                                translationY =
                                    heroTravel * (1f - PaywallOpeningMotion.dock(opening.value)) *
                                    (1f - centered) +
                                    (heroTravel + scroll.value) * centered
                            },
                            ribbonColor = LocalPaywallAccent.current,
                            ribbonReveal = { PaywallOpeningMotion.ribbon(opening.value) * fade },
                            animateAmbient = animateOpening
                        )
                        Column(
                            Modifier.fillMaxWidth().padding(horizontal = 20.dp),
                            verticalArrangement = Arrangement.spacedBy(14.dp)
                        ) {
                            Column(
                                Modifier.fillMaxWidth().graphicsLayer {
                                    val phase = PaywallOpeningMotion.plans(opening.value)
                                    alpha = phase * fade
                                    translationY = (1f - phase) * 10.dp.toPx()
                                },
                                verticalArrangement = Arrangement.spacedBy(14.dp)
                            ) {
                                if (memberManagement) {
                                    Text(
                                        stringResource(R.string.subscription_member_active),
                                        color = Color.White,
                                        style = MaterialTheme.typography.titleLarge,
                                        fontWeight = FontWeight.SemiBold,
                                        modifier = Modifier.testTag(
                                            "settings.subscription.active"
                                        ).semantics {
                                            heading()
                                        }
                                    )
                                    val expiry = memberStatus?.entitlementExpiresAt
                                    if (expiry != null && expiry.isFinite() &&
                                        expiry > System.currentTimeMillis()
                                    ) {
                                        val date = java.text.DateFormat.getDateInstance(
                                            java.text.DateFormat.MEDIUM,
                                            appLocale
                                        )
                                            .format(java.util.Date(expiry.toLong()))
                                        Text(
                                            stringResource(
                                                if (memberStatus?.phase ==
                                                    "grace"
                                                ) {
                                                    R.string.subscription_grace_ends
                                                } else {
                                                    R.string.subscription_access_until
                                                }
                                            ) + ": " + date,
                                            color = PaywallMuted,
                                            style = MaterialTheme.typography.bodyMedium
                                        )
                                    }
                                } else if (entry == PaywallEntry.Quota) {
                                    Text(
                                        stringResource(R.string.q1_quota_exhausted),
                                        color = PaywallMuted,
                                        style = MaterialTheme.typography.bodyMedium,
                                        modifier = Modifier.testTag("paywall.quotaReason")
                                    )
                                } else {
                                    Text(
                                        stringResource(R.string.la2_more_translations),
                                        color = Color.White,
                                        style = MaterialTheme.typography.titleLarge,
                                        fontWeight = FontWeight.SemiBold,
                                        modifier = Modifier.testTag(
                                            "paywall.generalReason"
                                        ).semantics {
                                            heading()
                                        }
                                    )
                                }
                                when {
                                    memberManagement -> Unit
                                    state.hasProEntitlement -> Text(
                                        stringResource(R.string.subscription_member_active),
                                        color = Color.White
                                    )
                                    localStorePreview -> PaywallPlanSelectionGroup(selected) {
                                        listOf(true, false).forEach { annual ->
                                            val id = if (annual) {
                                                "local-preview-annual"
                                            } else {
                                                "local-preview-monthly"
                                            }
                                            PaywallPlanOption(
                                                annual,
                                                selected == id,
                                                null,
                                                null,
                                                enabled = !stage.centered,
                                                planID = id,
                                                previewSelectable = true
                                            ) {
                                                selected =
                                                    id
                                            }
                                        }
                                        Text(
                                            stringResource(R.string.paywall_local_preview),
                                            style = MaterialTheme.typography.bodySmall,
                                            color = PaywallMuted,
                                            textAlign = TextAlign.Center
                                        )
                                    }
                                    state.loading -> Box(
                                        Modifier.fillMaxWidth().height(120.dp),
                                        contentAlignment = Alignment.Center
                                    ) {
                                        CircularProgressIndicator(color = Color.White)
                                    }
                                    else -> PaywallPlanSelectionGroup(selected) {
                                        displayPackages.sortedByDescending {
                                            it.packageType ==
                                                PackageType.ANNUAL
                                        }.forEach { option ->
                                            val isAnnual = option.packageType == PackageType.ANNUAL
                                            val charge = option.product.price.formatted
                                            PaywallPlanOption(
                                                annual = isAnnual,
                                                isSelected = selected == option.identifier,
                                                price = if (isAnnual) {
                                                    PaywallPricing.localizedAnnualMonthlyEquivalent(
                                                        option.product,
                                                        appLocale
                                                    )
                                                } else {
                                                    charge
                                                },
                                                savingsPercent = annualSavings,
                                                enabled =
                                                !busy && !stage.centered &&
                                                    PaywallOpeningMotion.plans(opening.value) > .5f,
                                                annualTotal = if (isAnnual) charge else null,
                                                planID = option.identifier
                                            ) {
                                                selected = option.identifier
                                                analytics.record(
                                                    if (isAnnual) {
                                                        AnalyticsMetric.paywallResultSelectedAnnual
                                                    } else {
                                                        AnalyticsMetric.paywallResultSelectedMonthly
                                                    }
                                                )
                                            }
                                        }
                                    }
                                }
                                if (!memberManagement && !localStorePreview && !state.loading &&
                                    displayPackages.isEmpty() &&
                                    !state.hasProEntitlement
                                ) {
                                    PaywallSecondaryButton(
                                        stringResource(R.string.la2_retry),
                                        Modifier.testTag("paywall.retryPlans"),
                                        !state.purchasing
                                    ) {
                                        if (permitsOperation()) purchases.loadOffering()
                                    }
                                }
                            }
                            Column(
                                Modifier.fillMaxWidth().graphicsLayer {
                                    val phase = PaywallOpeningMotion.features(opening.value)
                                    alpha = phase * fade
                                    translationY = (1f - phase) * 8.dp.toPx()
                                },
                                verticalArrangement = Arrangement.spacedBy(14.dp)
                            ) {
                                Spacer(Modifier.height(8.dp))
                                PaywallHeading(showQuotaReason = false, dividerWidth = dividerWidth)
                                Spacer(Modifier.height(4.dp))
                                Canvas(
                                    Modifier.requiredWidth(
                                        dividerWidth
                                    ).height(24.dp).align(Alignment.CenterHorizontally)
                                ) {
                                    val spacing = 5.dp.toPx()
                                    val stroke = 2.dp.toPx()
                                    for (index in 0..(size.width / spacing).toInt()) {
                                        drawRect(
                                            Color.White.copy(alpha = .10f),
                                            topLeft = Offset(index * spacing, 2.dp.toPx()),
                                            size = Size(
                                                stroke,
                                                (size.height - 4.dp.toPx()).coerceAtLeast(0f)
                                            )
                                        )
                                    }
                                }
                                if (!memberManagement) PaywallRenewalNotice()
                                if (!memberManagement) {
                                    Text(
                                        stringResource(R.string.paywall_billing_detail),
                                        color = PaywallMuted,
                                        style = MaterialTheme.typography.bodySmall
                                    )
                                }
                                FlowRow(
                                    Modifier.fillMaxWidth(),
                                    horizontalArrangement = Arrangement.Center,
                                    verticalArrangement = Arrangement.spacedBy(0.dp)
                                ) {
                                    TextButton(onClick = {
                                        uri.openUri(BuildConfig.TERMS_OF_USE_URL)
                                    }) {
                                        Text(
                                            stringResource(R.string.la2_terms),
                                            color = PaywallMuted,
                                            style = MaterialTheme.typography.bodySmall
                                        )
                                    }
                                    TextButton(onClick = {
                                        uri.openUri(BuildConfig.PRIVACY_POLICY_URL)
                                    }) {
                                        Text(
                                            stringResource(R.string.la2_privacy),
                                            color = PaywallMuted,
                                            style = MaterialTheme.typography.bodySmall
                                        )
                                    }
                                }
                                if (!memberManagement && !state.hasProEntitlement) {
                                    Text(
                                        stringResource(R.string.paywall_redeem_help),
                                        color = PaywallMuted,
                                        style = MaterialTheme.typography.bodySmall
                                    )
                                    // Google Play owns the code field, including custom subscription codes.
                                    // The selected real plan opens the regular payment-method picker; never accept a code ourselves.
                                    PaywallSecondaryButton(
                                        stringResource(R.string.paywall_redeem_code),
                                        Modifier.testTag("paywall.redeem"),
                                        mayPurchase && !localStorePreview && !stage.centered,
                                        ::buySelected
                                    )
                                }
                                PaywallSecondaryButton(
                                    stringResource(R.string.la2_restore),
                                    Modifier.testTag("paywall.restore"),
                                    !busy && !localStorePreview,
                                    ::restorePurchases
                                )
                                Spacer(Modifier.height(16.dp))
                            }
                        }
                    }
                    // This action remains anchored while the feature and terms list scrolls.
                    Column(
                        Modifier.fillMaxWidth().background(
                            PaywallGround
                        ).navigationBarsPadding().padding(horizontal = 20.dp, vertical = 8.dp)
                            .graphicsLayer {
                                val phase = PaywallOpeningMotion.footer(opening.value)
                                alpha = phase * fade
                                translationY = (1f - phase) * 10.dp.toPx()
                            },
                        horizontalAlignment = Alignment.CenterHorizontally
                    ) {
                        if (!localStorePreview) PaywallStatus(state)
                        if (memberManagement) {
                            CheckoutAction(
                                stringResource(R.string.subscription_manage),
                                "settings.subscription.manage"
                            ) {
                                if (permitsOperation()) {
                                    uri.openUri(
                                        if (memberStatus?.store ==
                                            "app_store"
                                        ) {
                                            "https://apps.apple.com/account/subscriptions"
                                        } else {
                                            "https://play.google.com/store/account/subscriptions"
                                        }
                                    )
                                }
                            }
                        } else if (localStorePreview) {
                            CheckoutAction(
                                stringResource(R.string.paywall_preview_purchase),
                                "paywall.previewPurchase"
                            ) {
                                previewStage = CheckoutStage.PreviewStore
                            }
                        } else if (packageToBuy != null && !state.hasProEntitlement) {
                            Button(
                                onClick = ::buySelected,
                                enabled =
                                mayPurchase && PaywallOpeningMotion.footer(opening.value) > .5f,
                                modifier = Modifier.fillMaxWidth().heightIn(
                                    min = 56.dp
                                ).testTag("paywall.subscribe"),
                                colors = ButtonDefaults.buttonColors(
                                    containerColor = Color.White,
                                    contentColor = Color.Black,
                                    disabledContainerColor = PaywallPanel,
                                    disabledContentColor = PaywallMuted
                                ),
                                shape = ChromeShapes.pill
                            ) {
                                Column(horizontalAlignment = Alignment.CenterHorizontally) {
                                    Text(
                                        stringResource(
                                            if (packageToBuy.packageType ==
                                                PackageType.ANNUAL
                                            ) {
                                                R.string.la2_subscribe_annual
                                            } else {
                                                R.string.la2_subscribe_monthly
                                            }
                                        ),
                                        style = MaterialTheme.typography.titleMedium,
                                        fontWeight = FontWeight.SemiBold,
                                        textAlign = TextAlign.Center
                                    )
                                    FlowRow(horizontalArrangement = Arrangement.Center) {
                                        Text(
                                            packageToBuy.product.price.formatted,
                                            style = MaterialTheme.typography.labelMedium
                                        )
                                        Text(
                                            stringResource(
                                                if (packageToBuy.packageType ==
                                                    PackageType.ANNUAL
                                                ) {
                                                    R.string.q2_billed_yearly
                                                } else {
                                                    R.string.q2_per_month
                                                }
                                            ),
                                            modifier = Modifier.padding(horizontal = 4.dp),
                                            style = MaterialTheme.typography.labelMedium
                                        )
                                    }
                                }
                            }
                            Text(
                                "Google Play",
                                color = PaywallMuted,
                                style = MaterialTheme.typography.labelSmall,
                                modifier = Modifier.padding(top = 6.dp)
                            )
                        }
                    }
                }
                // Close remains anchored in the safe area, with the scrolling content
                // extending behind its live glass sample instead of a reserved header row.
                IconButton(
                    onClick = ::dismissMeasured,
                    enabled = !busy && !stage.centered && PaywallOpeningMotion.dock(
                        opening.value
                    ) > .5f,
                    modifier = Modifier.align(
                        Alignment.TopEnd
                    ).statusBarsPadding().padding(top = 2.dp, end = 12.dp)
                        .size(48.dp).graphicsLayer {
                            alpha =
                                PaywallOpeningMotion.dock(opening.value) * fade
                        }
                        .testTag("paywall.close")
                ) {
                    // The offer is a black surface even in the app's light theme.
                    // Its control must sample and tint that surface, not the surrounding theme.
                    val closeColors = LocalHadithlyColors.current.copy(
                        background = PaywallGround,
                        surface = PaywallPanel,
                        surfaceElevated = PaywallPanel,
                        textPrimary = Color.White
                    )
                    CompositionLocalProvider(LocalHadithlyColors provides closeColors) {
                        Box(
                            Modifier.size(38.dp).dockGlass(ChromeShapes.pill, closeBackdrop),
                            contentAlignment = Alignment.Center
                        ) {
                            Icon(
                                Icons.Filled.Close,
                                stringResource(R.string.la2_close),
                                tint = Color.White
                            )
                        }
                    }
                }
                if (stage.centered) {
                    // Do not draw another plate: the original remains alive and animates
                    // to the center, retaining its relief/light and any prior scroll position.
                    CheckoutStatusLayer(
                        stage = stage,
                        modifier = Modifier.fillMaxSize(),
                        reveal = { ((centered - .55f) / .45f).coerceIn(0f, 1f) },
                        onContinue = ::finishWelcome,
                        onPreviewSuccess = {
                            if (localStorePreview) {
                                previewStage = CheckoutStage.PreviewWelcome
                                view.performAppHapticFeedback(HapticFeedbackConstants.CONFIRM)
                            }
                        },
                        onPreviewCancel = { previewStage = CheckoutStage.Plans }
                    )
                }
            }
        }
    }
}

/** A transparent overlay prevents hidden controls from receiving gestures while
 * the store owns the operation. It does not itself perform any store operations. */
@Composable
internal fun CheckoutStatusLayer(
    stage: CheckoutStage,
    modifier: Modifier = Modifier,
    reveal: () -> Float = { 1f },
    onContinue: () -> Unit,
    onPreviewSuccess: () -> Unit,
    onPreviewCancel: () -> Unit
) {
    BoxWithConstraints(
        modifier.pointerInput(stage) {
            awaitPointerEventScope {
                while (true) {
                    val event = awaitPointerEvent(PointerEventPass.Final)
                    event.changes.forEach { if (!it.isConsumed) it.consume() }
                }
            }
        }
    ) {
        Column(
            Modifier.fillMaxWidth().offset(y = maxHeight / 2 + minOf(104.dp, maxHeight * .20f))
                .graphicsLayer { alpha = reveal() }.padding(horizontal = 24.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            if (stage.successful) {
                Text(
                    stringResource(R.string.paywall_welcome),
                    color = Color.White,
                    style = MaterialTheme.typography.headlineSmall,
                    fontWeight = FontWeight.SemiBold,
                    modifier = Modifier.testTag("paywall.checkoutStatus")
                )
                Text(
                    stringResource(R.string.paywall_thanks),
                    color = PaywallMuted,
                    textAlign = TextAlign.Center
                )
                if (stage.preview) {
                    Text(
                        stringResource(R.string.paywall_preview_no_change),
                        color = PaywallMuted,
                        style = MaterialTheme.typography.bodySmall,
                        textAlign = TextAlign.Center
                    )
                }
            } else {
                if (!stage.preview) {
                    CircularProgressIndicator(
                        Modifier.size(22.dp),
                        color = Color.White,
                        strokeWidth = 2.dp
                    )
                }
                Text(
                    stringResource(
                        when (stage) {
                            CheckoutStage.PreviewStore -> R.string.paywall_preview_no_payment
                            CheckoutStage.Confirming -> R.string.paywall_confirming
                            else -> R.string.paywall_connecting_play
                        }
                    ),
                    color = PaywallMuted,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.testTag("paywall.checkoutStatus")
                )
            }
        }
        if (stage.successful || stage.preview) {
            Column(
                Modifier.align(Alignment.BottomCenter).navigationBarsPadding().graphicsLayer {
                    alpha =
                        reveal()
                }
                    .padding(horizontal = 20.dp, vertical = 12.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp),
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                if (stage.successful) {
                    CheckoutAction(
                        stringResource(R.string.paywall_continue),
                        "paywall.welcomeContinue",
                        onContinue
                    )
                } else {
                    CheckoutAction(
                        stringResource(R.string.paywall_preview_success),
                        "paywall.previewSuccess",
                        onPreviewSuccess
                    )
                    TextButton(
                        onClick = onPreviewCancel,
                        modifier = Modifier.testTag("paywall.previewCancel")
                    ) {
                        Text(stringResource(R.string.paywall_back_to_plans), color = PaywallMuted)
                    }
                }
            }
        }
    }
}

@Composable
private fun CheckoutAction(title: String, tag: String, onClick: () -> Unit) {
    Button(
        onClick = onClick,
        modifier = Modifier.fillMaxWidth().heightIn(min = 56.dp).testTag(tag),
        shape = ChromeShapes.pill,
        colors = ButtonDefaults.buttonColors(
            containerColor = Color.White,
            contentColor = Color.Black
        )
    ) {
        Text(title, fontWeight = FontWeight.SemiBold, style = MaterialTheme.typography.titleMedium)
    }
}

@Composable
private fun PaywallStatus(state: PurchaseManager.State) {
    if (state.purchasing) {
        Row(
            Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.Center,
            verticalAlignment = Alignment.CenterVertically
        ) {
            CircularProgressIndicator(Modifier.size(18.dp), color = Color.White, strokeWidth = 2.dp)
            Text(
                stringResource(R.string.la2_checking),
                Modifier.padding(start = 8.dp),
                color = Color.White
            )
        }
    }
    val message = when (state.outcome) {
        PurchaseManager.Outcome.CANCELLED -> stringResource(R.string.la2_cancelled)
        PurchaseManager.Outcome.PENDING -> stringResource(R.string.la2_pending)
        PurchaseManager.Outcome.SYNCING -> stringResource(R.string.q2_wait)
        else -> state.errorMessage?.let { runtimeNoticeText(it) }
    }
    message?.let { Text(it, color = PaywallMuted, style = MaterialTheme.typography.bodyMedium) }
}

@Composable
private fun PaywallSecondaryButton(
    text: String,
    modifier: Modifier = Modifier,
    enabled: Boolean,
    onClick: () -> Unit
) {
    Button(
        onClick = onClick,
        enabled = enabled,
        modifier = modifier.fillMaxWidth().heightIn(min = 52.dp),
        colors = ButtonDefaults.buttonColors(
            containerColor = PaywallPanel,
            contentColor = Color.White
        ),
        shape = ChromeShapes.pill
    ) { Text(text, textAlign = TextAlign.Center) }
}

private tailrec fun Context.findActivity(): Activity? = when (this) {
    is Activity -> this
    is ContextWrapper -> baseContext.findActivity()
    else -> null
}

@Composable
internal fun PaywallHeading(showQuotaReason: Boolean = true, dividerWidth: Dp = Dp.Unspecified) {
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(Spacing.md)) {
        val stripe: @Composable RowScope.() -> Unit = {
            Canvas(Modifier.weight(1f).height(24.dp)) {
                val spacing = 5.dp.toPx()
                val stroke = 2.dp.toPx()
                val top = 2.dp.toPx()
                if (spacing > 0) {
                    for (index in 0..(size.width / spacing).toInt()) {
                        val x = index * spacing
                        drawRect(
                            Color.White.copy(alpha = 0.10f),
                            topLeft = androidx.compose.ui.geometry.Offset(x, top),
                            size = androidx.compose.ui.geometry.Size(
                                stroke,
                                (size.height - top * 2).coerceAtLeast(0f)
                            )
                        )
                    }
                }
            }
        }
        Row(
            modifier = if (dividerWidth !=
                Dp.Unspecified
            ) {
                Modifier.requiredWidth(dividerWidth).align(Alignment.CenterHorizontally)
            } else {
                Modifier.fillMaxWidth()
            },
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            stripe()
            Text(
                stringResource(R.string.paywall_features),
                style = MaterialTheme.typography.titleMedium,
                fontWeight = FontWeight.Bold,
                textAlign = TextAlign.Center,
                color = Color.White,
                modifier = Modifier.widthIn(
                    max = if (dividerWidth !=
                        Dp.Unspecified
                    ) {
                        minOf(dividerWidth * 0.46f, 240.dp)
                    } else {
                        180.dp
                    }
                ).semantics { heading() }
            )
            stripe()
        }
        if (showQuotaReason) {
            Text(
                stringResource(R.string.q1_quota_exhausted),
                style = MaterialTheme.typography.bodyMedium,
                color = PaywallMuted,
                modifier = Modifier.testTag("paywall.quotaReason")
            )
        }
        Column(
            Modifier.fillMaxWidth().clip(PlanShape).background(PaywallPanel).padding(18.dp),
            verticalArrangement = Arrangement.spacedBy(18.dp)
        ) {
            TranslationBenefit()
            PaywallFeature(
                Icons.Outlined.Apps,
                stringResource(R.string.paywall_app_icons),
                stringResource(R.string.paywall_app_icons_detail)
            )
            PaywallFeature(
                Icons.Outlined.Widgets,
                stringResource(R.string.paywall_widget_colors),
                stringResource(R.string.paywall_widget_colors_detail)
            )
            PaywallFeature(
                Icons.Outlined.Devices,
                stringResource(R.string.paywall_own_devices),
                stringResource(R.string.q2_devices)
            )
            PaywallFeature(
                Icons.Outlined.FavoriteBorder,
                stringResource(R.string.paywall_support_development),
                stringResource(R.string.paywall_reading_free)
            )
        }
    }
}

@Composable
private fun PaywallFeature(icon: ImageVector, title: String, detail: String) {
    Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.Top) {
        Icon(icon, contentDescription = null, tint = Color.White, modifier = Modifier.size(22.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            Text(title, color = Color.White, style = MaterialTheme.typography.titleSmall)
            Text(detail, color = PaywallMuted, style = MaterialTheme.typography.bodySmall)
        }
    }
}

@Composable
private fun TranslationBenefit() {
    var expanded by remember { mutableStateOf(false) }
    val motion = rememberMotionAllowed()
    val duration = if (motion) 180 else 0
    val detailState =
        stringResource(
            if (expanded) R.string.paywall_details_expanded else R.string.paywall_details_collapsed
        )
    Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.Top) {
        Icon(
            Icons.Outlined.Translate,
            contentDescription = null,
            tint = Color.White,
            modifier = Modifier.size(22.dp)
        )
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Row(
                Modifier.fillMaxWidth().heightIn(min = 36.dp).testTag("paywall.translationDetails")
                    .clickable(role = Role.Button) { expanded = !expanded }
                    .semantics { stateDescription = detailState },
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    stringResource(R.string.la2_more_translations),
                    color = Color.White,
                    style = MaterialTheme.typography.titleSmall,
                    modifier = Modifier.weight(1f)
                )
                Icon(
                    Icons.Filled.ExpandMore,
                    contentDescription = null,
                    tint = PaywallMuted,
                    modifier = Modifier.size(20.dp).rotate(if (expanded) 180f else 0f)
                )
            }
            TranslationAllowances()
            Text(
                stringResource(R.string.la2_allowance),
                color = PaywallMuted,
                style = MaterialTheme.typography.bodySmall
            )
            AnimatedVisibility(
                expanded,
                enter =
                expandVertically(tween(duration)) + fadeIn(tween(duration)),
                exit = shrinkVertically(tween(duration)) + fadeOut(tween(duration))
            ) {
                Text(
                    stringResource(R.string.paywall_translation_scope),
                    color = PaywallMuted,
                    style = MaterialTheme.typography.bodySmall
                )
            }
        }
    }
}

@Composable
private fun TranslationAllowances() {
    val entries = listOf(nativeText("Free") to 5, "Hadithly+" to 100)
    val density = LocalDensity.current
    val formatter = java.text.NumberFormat.getIntegerInstance(LocalConfiguration.current.locales[0])
    val labelStyle = MaterialTheme.typography.labelLarge
    val countStyle = MaterialTheme.typography.titleMedium
    val measure = rememberTextMeasurer()
    val labelWidth =
        with(density) {
            entries.maxOf { measure.measure(it.first, style = labelStyle).size.width }.toDp()
        }
    val numberWidth =
        with(density) {
            entries.maxOf {
                measure.measure(formatter.format(it.second), style = countStyle).size.width
            }.toDp()
        }
    val rtl =
        androidx.compose.ui.platform.LocalLayoutDirection.current ==
            androidx.compose.ui.unit.LayoutDirection.Rtl
    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
        entries.forEach { (title, count) ->
            Row(
                Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(10.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                if (density.fontScale > 1.3f) {
                    Text(
                        title,
                        color = Color.White,
                        style = labelStyle,
                        modifier = Modifier.weight(1f)
                    )
                } else {
                    Text(
                        title,
                        color = Color.White,
                        style = labelStyle,
                        modifier = Modifier.width(labelWidth)
                    )
                    Canvas(Modifier.weight(1f).height(16.dp)) {
                        val step = size.width / 50
                        repeat(50) { index ->
                            val fraction = ((count - index * 2) / 2f).coerceIn(0f, 1f)
                            val x = ((if (rtl) 49 - index else index) + .5f) * step
                            drawLine(
                                androidx.compose.ui.graphics.lerp(
                                    PaywallMaterialColors.allowanceEmpty,
                                    PaywallMaterialColors.allowanceFilled,
                                    fraction
                                ),
                                androidx.compose.ui.geometry.Offset(x, 0f),
                                androidx.compose.ui.geometry.Offset(x, size.height),
                                strokeWidth = step * .58f,
                                cap = androidx.compose.ui.graphics.StrokeCap.Round
                            )
                        }
                    }
                }
                Text(
                    formatter.format(count),
                    style = countStyle,
                    color = Color.White,
                    modifier = Modifier.width(numberWidth),
                    textAlign = TextAlign.Start
                )
            }
        }
    }
}

@Composable
internal fun PaywallRenewalNotice() {
    Text(
        stringResource(R.string.la2_renewal),
        style = MaterialTheme.typography.bodySmall,
        color = PaywallMuted,
        modifier = Modifier.fillMaxWidth().padding(top = 8.dp)
    )
}

/** One moving selection plate with real measured row bounds; the text never moves. */
@Composable
internal fun PaywallPlanSelectionGroup(
    selectedID: String?,
    content: @Composable ColumnScope.() -> Unit
) {
    val bounds = remember { mutableStateMapOf<String, Rect>() }
    val report: (String, Rect?) -> Unit = remember {
        { id, rect ->
            if (rect ==
                null
            ) {
                bounds.remove(id)
            } else if (bounds[id] != rect) {
                bounds[id] = rect
            }
        }
    }
    val accent = LocalPaywallAccent.current
    val motion = rememberMotionAllowed()
    val target = selectedID?.let { bounds[it] }
    Box(Modifier.fillMaxWidth()) {
        Canvas(Modifier.matchParentSize()) {
            val radius = CornerRadius(22.dp.toPx())
            bounds.values.forEach { rect ->
                val location = Offset(rect.left, rect.top)
                val size = Size(rect.width, rect.height)
                drawRoundRect(
                    Brush.verticalGradient(
                        PaywallMaterialColors.unselectedPlanGradient,
                        startY = rect.top,
                        endY = rect.bottom
                    ),
                    location,
                    size,
                    radius
                )
                drawRoundRect(
                    PaywallMaterialColors.unselectedPlanBorder,
                    location,
                    size,
                    radius,
                    style = Stroke(1.dp.toPx())
                )
            }
        }
        if (target != null) {
            val spec = if (motion) {
                tween<Float>(
                    270,
                    easing = FastOutSlowInEasing
                )
            } else {
                snap<Float>()
            }
            val x by animateFloatAsState(target.left, spec, label = "plan.x")
            val y by animateFloatAsState(target.top, spec, label = "plan.y")
            val width by animateFloatAsState(target.width, spec, label = "plan.width")
            val height by animateFloatAsState(target.height, spec, label = "plan.height")
            Canvas(Modifier.matchParentSize()) {
                val radius = CornerRadius(22.dp.toPx())
                val origin = Offset(x, y)
                val size = Size(width.coerceAtLeast(0f), height.coerceAtLeast(0f))
                drawRoundRect(
                    Brush.verticalGradient(
                        listOf(
                            lerp(accent, Color.White, .10f),
                            accent,
                            lerp(accent, Color.Black, .50f)
                        ),
                        startY = y,
                        endY = y + height.coerceAtLeast(1f)
                    ),
                    origin,
                    size,
                    radius
                )
                drawRoundRect(
                    Brush.radialGradient(
                        listOf(
                            lerp(accent, Color.White, .25f).copy(alpha = .35f),
                            Color.Transparent
                        ),
                        center = Offset(x + width * .58f, y - height * .12f),
                        radius = width.coerceAtLeast(1f) * .63f
                    ),
                    origin,
                    size,
                    radius
                )
                drawRoundRect(
                    Color.White.copy(alpha = .32f),
                    origin,
                    size,
                    radius,
                    style = Stroke(1.dp.toPx())
                )
            }
        }
        CompositionLocalProvider(LocalPlanGeometry provides report) {
            Column(
                Modifier.fillMaxWidth(),
                verticalArrangement = Arrangement.spacedBy(8.dp),
                content = content
            )
        }
    }
}

/** The full store charge is primary; an annual monthly equivalent is always subordinate. */
@Composable
internal fun PaywallPlanOption(
    annual: Boolean,
    isSelected: Boolean,
    price: String?,
    savingsPercent: Int?,
    enabled: Boolean = true,
    annualTotal: String? = null,
    planID: String = if (annual) "annual" else "monthly",
    previewSelectable: Boolean = false,
    onSelect: () -> Unit
) {
    val large = LocalDensity.current.fontScale > 1.3f
    val accent = LocalPaywallAccent.current
    val report = LocalPlanGeometry.current
    DisposableEffect(planID, report) {
        onDispose { report?.invoke(planID, null) }
    }
    val charge = if (annual) annualTotal else price
    val rate: @Composable () -> Unit = {
        if (charge != null) {
            Column(horizontalAlignment = if (large) Alignment.Start else Alignment.End) {
                Text(
                    charge,
                    style = MaterialTheme.typography.titleMedium,
                    fontWeight = FontWeight.SemiBold,
                    color = Color.White
                )
                Text(
                    stringResource(
                        if (annual) R.string.q2_billed_yearly else R.string.q2_per_month
                    ),
                    style = MaterialTheme.typography.bodySmall,
                    color = Color.White.copy(alpha = .97f)
                )
            }
        }
    }
    Row(
        modifier = Modifier.fillMaxWidth().clip(PlanShape)
            .then(
                if (report != null) {
                    Modifier.onGloballyPositioned { coordinates ->
                        report(
                            planID,
                            Rect(
                                coordinates.positionInParent(),
                                Size(
                                    coordinates.size.width.toFloat(),
                                    coordinates.size.height.toFloat()
                                )
                            )
                        )
                    }
                } else {
                    Modifier.background(
                        Brush.verticalGradient(
                            if (isSelected) {
                                listOf(
                                    lerp(accent, Color.White, .10f),
                                    accent,
                                    lerp(accent, Color.Black, .50f)
                                )
                            } else {
                                PaywallMaterialColors.unselectedPlanGradient
                            }
                        )
                    )
                        .border(
                            1.dp,
                            if (isSelected) {
                                Color.White.copy(
                                    alpha = .32f
                                )
                            } else {
                                PaywallMaterialColors.unselectedPlanBorder
                            },
                            PlanShape
                        )
                }
            )
            .selectable(
                selected = isSelected,
                role = Role.RadioButton,
                enabled =
                enabled && (charge != null || previewSelectable),
                onClick = onSelect
            )
            .heightIn(min = 96.dp).padding(16.dp)
            .testTag(if (annual) "paywall.annual" else "paywall.monthly"),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
            FlowRow(
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalArrangement = Arrangement.spacedBy(4.dp)
            ) {
                Text(
                    stringResource(if (annual) R.string.la2_annual else R.string.la2_monthly),
                    style = MaterialTheme.typography.titleMedium,
                    color = Color.White,
                    fontWeight = FontWeight.SemiBold
                )
                if (annual && savingsPercent != null && annualTotal != null) {
                    Text(
                        stringResource(R.string.q2_savings_percent, savingsPercent),
                        style = MaterialTheme.typography.labelSmall,
                        color = Color.White,
                        modifier = Modifier.background(
                            Color.Black.copy(alpha = .16f),
                            ChromeShapes.pill
                        )
                            .padding(horizontal = 8.dp, vertical = 4.dp)
                    )
                }
            }
            if (annual && price != null && annualTotal != null) {
                FlowRow(horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    Text(
                        price,
                        style = MaterialTheme.typography.bodySmall,
                        color = Color.White.copy(alpha = .97f)
                    )
                    Text(
                        stringResource(R.string.q2_per_month),
                        style = MaterialTheme.typography.bodySmall,
                        color = Color.White.copy(alpha = .97f)
                    )
                }
            }
            if (large) rate()
        }
        if (!large) rate()
        Box(
            Modifier.size(22.dp).clip(ChromeShapes.pill)
                .background(if (isSelected) Color.White else Color.Transparent)
                .border(
                    1.dp,
                    if (isSelected) Color.White else PaywallMaterialColors.unselectedRadioBorder,
                    ChromeShapes.pill
                ),
            contentAlignment = Alignment.Center
        ) {
            if (isSelected) {
                Icon(
                    Icons.Filled.Check,
                    contentDescription = null,
                    tint = accent,
                    modifier = Modifier.size(15.dp)
                )
            }
        }
    }
}
