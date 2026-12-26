package com.hadithly.app.features.main

import androidx.activity.compose.BackHandler
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.hadithly.app.core.data.LibrarySyncSession
import com.hadithly.app.core.data.SubscriptionStatusResult
import com.hadithly.app.core.session.currentLibrarySession
import com.hadithly.app.features.purchases.PaywallEntry
import com.hadithly.app.features.purchases.QuotaPaywallSheet
import com.hadithly.app.features.settings.SettingsSubscription
import com.hadithly.app.features.settings.observeSettingsPlan
import kotlinx.coroutines.delay

internal enum class HomePlusRoute { Wait, Offer, Member, Manage, Close }

internal fun homePlusRoute(
    owner: LibrarySyncSession,
    current: LibrarySyncSession?,
    status: SubscriptionStatusResult?,
    entitlement: Boolean,
    failed: Boolean,
    timedOut: Boolean
): HomePlusRoute = when {
    owner != current -> HomePlusRoute.Close
    SettingsSubscription.showsMember(status, current, entitlement) -> HomePlusRoute.Member
    SettingsSubscription.canOpenOffer(status, owner, entitlement) -> HomePlusRoute.Offer
    status != null || entitlement || failed || timedOut -> HomePlusRoute.Manage
    else -> HomePlusRoute.Wait
}

/** Mounted only after a deliberate Home button tap. Same plan gate as Profile, no idle Home requests. */
@Composable
internal fun HomePlusOffer(owner: LibrarySyncSession, onDismiss: () -> Unit, onManage: () -> Unit) {
    val app = rememberApp()
    val plan = observeSettingsPlan(owner)
    val purchaseState by app.purchases.state.collectAsStateWithLifecycle()
    var timedOut by remember(owner) { mutableStateOf(false) }
    var offerShown by remember(owner) { mutableStateOf(false) }
    LaunchedEffect(owner) {
        delay(3000)
        timedOut = true
    }
    val route = if (offerShown &&
        owner == currentLibrarySession()
    ) {
        HomePlusRoute.Offer
    } else {
        homePlusRoute(
            owner,
            currentLibrarySession(),
            plan.status,
            purchaseState.hasProEntitlement && app.purchases.hasVerifiedProFor(owner),
            plan.failed,
            timedOut
        )
    }
    BackHandler(enabled = route == HomePlusRoute.Wait, onBack = onDismiss)
    LaunchedEffect(route) {
        when (route) {
            HomePlusRoute.Close -> onDismiss()
            HomePlusRoute.Manage -> onManage()
            HomePlusRoute.Offer -> offerShown = true
            else -> Unit
        }
    }
    if (route == HomePlusRoute.Offer || route == HomePlusRoute.Member) {
        QuotaPaywallSheet(
            purchases = app.purchases,
            onDismiss = onDismiss,
            onUnlocked = {}, // Purchase success closes once through onDismiss.
            entry = PaywallEntry.General(owner),
            memberManagement = route == HomePlusRoute.Member,
            memberStatus = SettingsSubscription.verifiedMemberStatus(plan.status, owner)
        )
    }
}
