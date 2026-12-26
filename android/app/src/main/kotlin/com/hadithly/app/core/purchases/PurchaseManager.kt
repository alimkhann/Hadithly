package com.hadithly.app.core.purchases

import android.app.Activity
import android.content.Context
import com.clerk.api.Clerk
import com.hadithly.app.core.analytics.AnalyticsMetric
import com.hadithly.app.core.data.LibrarySyncSession
import com.hadithly.app.core.session.currentLibrarySession
import com.revenuecat.purchases.LogLevel
import com.revenuecat.purchases.Package
import com.revenuecat.purchases.PackageType
import com.revenuecat.purchases.PurchaseParams
import com.revenuecat.purchases.Purchases
import com.revenuecat.purchases.PurchasesConfiguration
import com.revenuecat.purchases.getOfferingsWith
import com.revenuecat.purchases.logInWith
import com.revenuecat.purchases.logOutWith
import com.revenuecat.purchases.purchaseWith
import com.revenuecat.purchases.restorePurchasesWith
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.launch
import kotlin.coroutines.resume
import kotlin.coroutines.suspendCoroutine

class PurchaseManager(context: Context, apiKey: String, private val scope: CoroutineScope) {
    enum class Outcome { IDLE, CANCELLED, PENDING, FAILED, SYNCING, CONFIRMED, RESTORE_EMPTY }
    var analytics: com.hadithly.app.core.analytics.UsageStatistics? = null
    data class State(
        val packages: List<Package> = emptyList(), val configured: Boolean = false,
        val loading: Boolean = false, val purchasing: Boolean = false,
        val hasProEntitlement: Boolean = false, val errorMessage: String? = null,
        val outcome: Outcome = Outcome.IDLE,
    )
    private val _state = MutableStateFlow(State())
    val state: StateFlow<State> = _state
    var verifyBackendAccess: (suspend (String) -> Boolean)? = null
    private var verificationRevision = 0
    private val gate = PurchaseAccountGate()
    val operationRevision: Int get() = gate.revision

    /** Premium local UI never inherits a previous account's transient state. */
    internal fun hasVerifiedProFor(session: LibrarySyncSession): Boolean =
        session == currentLibrarySession() && gate.accountId == session.subject &&
            accepts(gate.revision) && _state.value.hasProEntitlement

    private val operations = PurchaseOperationQueue()
    private val pendingStore = PendingPurchaseStore(context.getSharedPreferences("purchaseIntent", Context.MODE_PRIVATE))

    init {
        val trimmed = apiKey.trim()
        if (!pendingStore.unreadable && trimmed.isNotEmpty() && !trimmed.contains("placeholder", true) && !trimmed.contains("your_", true) && !trimmed.startsWith("test_", true)) {
            Purchases.logLevel = LogLevel.WARN
            val configuration = PurchasesConfiguration.Builder(context, trimmed)
            pendingStore.pending?.ownerId?.let { configuration.appUserID(it) }
            Purchases.configure(configuration.build())
            _state.update { it.copy(configured = true) }
        }
        scope.launch {
            Clerk.userFlow.collect { user ->
                if (gate.accountId != user?.id) {
                    if (user == null) clearAccount() else logIn(user.id)
                }
            }
        }
    }

    fun clearAccount() {
        gate.bind(null)
        _state.update { State(configured = it.configured) }
    }

    fun logIn(appUserId: String) {
        val revision = gate.bind(appUserId)
        _state.update { State(configured = it.configured) }
        if (!_state.value.configured) {
            gate.identified(revision)
            if (verifyBackendAccess != null) scope.launch { confirmBackend(revision) }
            return
        }
        if (pendingStore.blocks(appUserId)) {
            _state.update { it.copy(errorMessage = "A store operation is pending for another Hadithly account. Sign in to the account that started it, then restore.") }
            return
        }
        scope.launch {
            if (identify(revision) && !_state.value.purchasing) confirmBackend(revision)
        }
    }

    private suspend fun identify(revision: Int): Boolean {
        if (accepts(revision)) return true
        val owner = gate.accountId ?: return false
        if (owner != Clerk.user?.id || !_state.value.configured || pendingStore.blocks(owner)) {
            return false
        }
        return operations.run {
            if (gate.revision != revision || owner != Clerk.user?.id) return@run false
            if (gate.ready) return@run true
            val success = suspendCoroutine<Boolean> { continuation ->
                Purchases.sharedInstance.logInWith(
                    owner,
                    onError = { continuation.resume(false) },
                    onSuccess = { _, _ -> continuation.resume(true) }
                )
            }
            if (gate.revision != revision || owner != Clerk.user?.id) return@run false
            if (success) {
                gate.identified(revision)
            } else {
                _state.update {
                    it.copy(
                        errorMessage =
                        "Sign in to your original Hadithly account to use this purchase."
                    )
                }
            }
            success
        }
    }

    fun logOut() {
        clearAccount()
        val revision = gate.revision
        if (!_state.value.configured || pendingStore.pending != null || pendingStore.unreadable) return
        scope.launch {
            operations.run {
                if (revision == gate.revision &&
                    !Purchases.sharedInstance.isAnonymous
                ) {
                    suspendCoroutine<Unit> { continuation ->
                        Purchases.sharedInstance.logOutWith(onError = {
                            continuation.resume(Unit)
                        }, onSuccess = { continuation.resume(Unit) })
                    }
                }
            }
        }
    }

    private fun accepts(revision: Int) = gate.accepts(revision, Clerk.user?.id)

    // Do not trust a published Boolean from a previous account while Clerk is switching.
    internal fun hasVerifiedProEntitlement(subject: String): Boolean =
        currentLibrarySession()?.takeIf { it.subject == subject }?.let(::hasVerifiedProFor) == true

    fun loadOffering() {
        val revision = gate.revision
        scope.launch {
            if (_state.value.purchasing) return@launch
            if (_state.value.configured && identify(revision) && _state.value.hasProEntitlement) {
                confirmBackend(revision)
            }
            if (gate.revision == revision) requestOffering(revision)
        }
    }

    private fun requestOffering(revision: Int) {
        if (!_state.value.configured || !accepts(revision)) {
            _state.update { it.copy(errorMessage = "Sign in to your Hadithly account before purchasing or restoring.") }
            return
        }
        _state.update { it.copy(loading = true, errorMessage = null) }
        Purchases.sharedInstance.getOfferingsWith(
            onError = { if (accepts(revision)) _state.update { it.copy(loading = false, errorMessage = "Plans could not be loaded. Try again.") } },
            onSuccess = { offerings ->
                if (accepts(revision)) {
                    val packages = offerings.current?.availablePackages.orEmpty()
                        .filter { allowedProduct(it.product.id, it.packageType) }
                        .sortedBy { if (it.packageType == PackageType.ANNUAL) 0 else 1 }
                    _state.update { it.copy(packages = packages, loading = false,
                        errorMessage = if (packages.isEmpty()) "No subscription plans are available right now." else null) }
                }
            })
    }

    fun purchase(activity: Activity, packageToPurchase: Package, onUnlocked: () -> Unit) {
        val revision = gate.revision
        if (!_state.value.configured || _state.value.purchasing || !accepts(revision) || !_state.value.packages.contains(packageToPurchase)) return
        val ownerId = gate.accountId ?: return
        val hadPendingOperation = pendingStore.pending != null
        if (!pendingStore.begin(ownerId, packageToPurchase.product.id, true)) {
            _state.update { it.copy(errorMessage = "Finish or restore the pending purchase with your original Hadithly account first.") }; return
        }
        verificationRevision += 1
        _state.update { it.copy(purchasing = true, errorMessage = null, outcome = Outcome.IDLE) }
        analytics?.record(if (packageToPurchase.packageType == PackageType.ANNUAL) com.hadithly.app.core.analytics.AnalyticsMetric.purchaseResultAnnualStarted else com.hadithly.app.core.analytics.AnalyticsMetric.purchaseResultMonthlyStarted)
        scope.launch {
            val purchased = operations.run {
                if (!accepts(revision)) { if (!hadPendingOperation) pendingStore.clear(ownerId); return@run false }
                suspendCoroutine<Boolean> { continuation ->
                    Purchases.sharedInstance.purchaseWith(PurchaseParams.Builder(activity, packageToPurchase).build(),
                        onError = { error, userCancelled ->
                            if (userCancelled && !hadPendingOperation) pendingStore.clear(ownerId)
                            if (accepts(revision)) {
                                val outcome = if (userCancelled) Outcome.CANCELLED else if (error.code == com.revenuecat.purchases.PurchasesErrorCode.PaymentPendingError) Outcome.PENDING else Outcome.FAILED
                                _state.update { it.copy(purchasing = false, outcome = outcome, errorMessage = if (userCancelled) null else "Purchase could not be completed. Try again.") }
                                analytics?.record(when (outcome) {
                                    Outcome.CANCELLED -> com.hadithly.app.core.analytics.AnalyticsMetric.purchaseResultCancelled
                                    Outcome.PENDING -> com.hadithly.app.core.analytics.AnalyticsMetric.purchaseResultPending
                                    else -> com.hadithly.app.core.analytics.AnalyticsMetric.purchaseResultFailed
                                })
                            }
                            continuation.resume(false)
                        }, onSuccess = { _, _ -> pendingStore.clear(ownerId); continuation.resume(true) })
                }
            }
            if (purchased && accepts(revision)) {
                _state.update { it.copy(outcome = Outcome.SYNCING) }
                val active = confirmBackend(revision) == true
                if (accepts(revision)) {
                    _state.update { it.copy(outcome = if (active) Outcome.CONFIRMED else Outcome.SYNCING) }
                    analytics?.record(if (active) com.hadithly.app.core.analytics.AnalyticsMetric.purchaseResultConfirmed else com.hadithly.app.core.analytics.AnalyticsMetric.purchaseResultSyncing)
                    analytics?.flush(); if (active) onUnlocked()
                }
            }
            else if (!accepts(revision) && pendingStore.pending == null) Clerk.user?.id?.let(::logIn)
        }
    }

    fun restore(onComplete: (Boolean) -> Unit) {
        analytics?.record(com.hadithly.app.core.analytics.AnalyticsMetric.purchaseResultRestoreStarted)
        val revision = gate.revision
        scope.launch {
            if (!_state.value.configured && accepts(revision) && verifyBackendAccess != null) {
                onComplete(confirmBackend(revision, restoring = true) == true)
                return@launch
            }
            if (!_state.value.purchasing) identify(revision)
            if (gate.revision != revision) {
                onComplete(false)
            } else {
                restoreIdentified(revision, onComplete)
            }
        }
    }

    private fun restoreIdentified(revision: Int, onComplete: (Boolean) -> Unit) {
        if (!_state.value.configured || _state.value.purchasing || !accepts(revision)) {
            _state.update { it.copy(errorMessage = "Sign in to your original Hadithly account before restoring.") }
            onComplete(false)
            return
        }
        val ownerId = gate.accountId ?: run { onComplete(false); return }
        val hadPendingOperation = pendingStore.pending != null
        if (!pendingStore.begin(ownerId, null, false)) { onComplete(false); return }
        verificationRevision += 1
        _state.update { it.copy(purchasing = true, errorMessage = null) }
        scope.launch {
            val restored = operations.run {
                if (!accepts(revision)) { if (!hadPendingOperation) pendingStore.clear(ownerId); return@run false }
                suspendCoroutine<Boolean> { continuation ->
                    Purchases.sharedInstance.restorePurchasesWith(
                        onError = {
                            if (accepts(revision)) {
                                analytics?.record(com.hadithly.app.core.analytics.AnalyticsMetric.purchaseResultRestoreFailed)
                                _state.update { it.copy(purchasing = false, outcome = Outcome.FAILED,
                                    errorMessage = "Restore failed. Use the original Hadithly account and store account, then try again.") }
                            }
                            continuation.resume(false)
                        }, onSuccess = { info ->
                            val pending = pendingStore.pending
                            if (pending != null && (!pending.purchase || info.activeSubscriptions.contains(pending.productId) ||
                                info.entitlements["pro"]?.let { ent -> ent.isActive && (ent.productIdentifier + (ent.productPlanIdentifier?.let { ":$it" } ?: "")) == pending.productId } == true)) pendingStore.clear(ownerId)
                            continuation.resume(true) })
                }
            }
            if (restored && accepts(revision)) {
                val active = confirmBackend(revision, restoring = true)
                if (active == null || !accepts(revision)) {
                    if (accepts(revision)) {
                        _state.update { it.copy(outcome = Outcome.FAILED) }
                        analytics?.record(
                            AnalyticsMetric.purchaseResultRestoreFailed
                        )
                    }
                    onComplete(false)
                    return@launch
                }
                _state.update { it.copy(outcome = if (active) Outcome.CONFIRMED else Outcome.RESTORE_EMPTY) }
                analytics?.record(if (active) com.hadithly.app.core.analytics.AnalyticsMetric.purchaseResultRestoreConfirmed else com.hadithly.app.core.analytics.AnalyticsMetric.purchaseResultRestoreEmpty)
                analytics?.flush(); onComplete(active)
            } else {
                onComplete(false)
                if (!accepts(revision) && pendingStore.pending == null) Clerk.user?.id?.let(::logIn)
            }
        }
    }

    private suspend fun confirmBackend(revision: Int, restoring: Boolean = false): Boolean? {
        val owner = gate.accountId ?: return null
        if (!accepts(revision)) return null
        val check = ++verificationRevision
        val active = runCatching { verifyBackendAccess?.invoke(owner) ?: false }
        if (verificationRevision != check || !accepts(revision)) return null
        _state.update {
            it.copy(
                purchasing = false,
                hasProEntitlement = active.getOrDefault(false),
                errorMessage =
                if (active.isFailure) {
                    "Your subscription could not be checked. Try Restore purchases again shortly."
                } else if (restoring &&
                    !active.getOrDefault(false)
                ) {
                    "No active Hadithly+ purchase was found for this Hadithly account. Use the account that purchased Hadithly+."
                } else {
                    null
                }
            )
        }
        return active.getOrNull()
    }

    companion object {
        fun allowedProduct(id: String, type: PackageType): Boolean = when (type) {
            PackageType.MONTHLY -> id == "hadithly_pro_monthly:monthly"
            PackageType.ANNUAL -> id == "hadithly_pro_annual:annual"
            else -> false
        }
    }
}
