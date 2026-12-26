package com.hadithly.app.features.auth

import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.semantics.testTag
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.clerk.api.Clerk
import com.clerk.api.user.User
import com.hadithly.app.R
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.onboardingGlass
import com.hadithly.app.core.theme.wadiGlass
import com.hadithly.app.features.onboarding.PreviewOnboardingCopy

internal enum class AuthProviderIdentity(val strategy: String, val brand: String) {
    GOOGLE("oauth_google", "Google"),
    APPLE("oauth_apple", "Apple");

    companion object {
        fun lastUsed(strategy: String?) = entries.firstOrNull { it.strategy == strategy }

        fun connected(verifiedProviders: Iterable<String>): List<AuthProviderIdentity> =
            entries.filter { candidate ->
                verifiedProviders.any {
                    it == candidate.strategy ||
                        it == candidate.strategy.removePrefix("oauth_")
                }
            }
    }
}

/** Clerk's client is installation-scoped. Its strategy reflects successful authentication,
 * not the provider button tapped or an account's linked providers. */
@Composable
internal fun rememberLastUsedAuthProvider(): AuthProviderIdentity? {
    val ready by Clerk.isInitialized.collectAsStateWithLifecycle()
    val client by Clerk.clientFlow.collectAsStateWithLifecycle()
    return if (ready) AuthProviderIdentity.lastUsed(client?.lastAuthenticationStrategy) else null
}

internal fun Modifier.lastUsedProviderSemantics(label: String?): Modifier =
    if (label == null) this else semantics { stateDescription = label }

/** Overlay has no hit target; the underlying button owns both the action and spoken state. */
@Composable
internal fun LastUsedAuthBadge(locale: String, onboarding: Boolean, modifier: Modifier = Modifier) {
    val colors = LocalHadithlyColors.current
    val overlap = if (LocalDensity.current.fontScale > 1.3f) .77f else .55f
    Text(
        text = PreviewOnboardingCopy.get("Last used", locale),
        modifier = modifier
            .padding(end = 12.dp)
            .graphicsLayer { translationY = -size.height * overlap }
            .widthIn(max = 180.dp)
            .then(
                if (onboarding) {
                    Modifier.onboardingGlass(
                        ChromeShapes.pill
                    )
                } else {
                    Modifier.wadiGlass(ChromeShapes.pill)
                }
            )
            .padding(horizontal = 10.dp, vertical = 4.dp)
            .clearAndSetSemantics { testTag = "auth.lastUsed" },
        style = ChromeType.caption,
        fontWeight = FontWeight.Medium,
        color = colors.textPrimary
    )
}

@Composable
internal fun ConnectedAuthProviderMarks(user: User, modifier: Modifier = Modifier) {
    ConnectedAuthProviderMarks(
        AuthProviderIdentity.connected(
            user.verifiedExternalAccounts.orEmpty().map {
                it.provider
            }
        ),
        modifier
    )
}

@Composable
internal fun ConnectedAuthProviderMarks(
    providers: List<AuthProviderIdentity>,
    modifier: Modifier = Modifier
) {
    if (providers.isEmpty()) return
    Row(
        modifier,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        providers.forEach { provider ->
            val mark = Modifier.size(17.dp).testTag("account.provider.${provider.name.lowercase()}")
            when (provider) {
                AuthProviderIdentity.GOOGLE -> Image(
                    painterResource(R.drawable.google_g),
                    contentDescription = provider.brand,
                    modifier = mark
                )
                AuthProviderIdentity.APPLE -> Icon(
                    painterResource(R.drawable.apple_mark),
                    contentDescription = provider.brand,
                    modifier = mark,
                    tint = LocalHadithlyColors.current.textPrimary
                )
            }
        }
    }
}
