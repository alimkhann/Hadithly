package com.hadithly.app.features.onboarding

import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.rememberMotionAllowed
import com.hadithly.app.features.auth.LegalLine
import com.hadithly.app.features.library.CollectionCover

@Composable
internal fun PreviewAccountPage(locale: String) {
    val colors = LocalHadithlyColors.current
    // Top-anchored reading shelf: changing the bottom auth actions cannot move
    // the books, heading or body. Scroll instead of clipping at accessibility sizes.
    Column(
        Modifier.fillMaxSize().verticalScroll(rememberScrollState())
            .padding(horizontal = 24.dp, vertical = 16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Text(
            PreviewOnboardingCopy.get("la2.account_title", locale),
            modifier = Modifier.fillMaxWidth().previewRouteBeat(0, 3).semantics { heading() },
            style = ChromeType.rootHeading,
            color = colors.textPrimary
        )
        Text(
            PreviewOnboardingCopy.get("la2.account_body", locale),
            modifier = Modifier.fillMaxWidth().previewRouteBeat(1, 3),
            style = ChromeType.body.copy(fontSize = 17.sp, lineHeight = 22.sp),
            color = colors.textPrimary
        )
        Spacer(Modifier.height(40.dp))
        BoxWithConstraints(
            Modifier.fillMaxWidth().height(196.dp)
                .previewRouteBeat(2, 3).clearAndSetSemantics {},
            contentAlignment = Alignment.Center
        ) {
            val width = minOf(114.dp, maxWidth * .38f)
            // Exact native shelf proportions and layering; constrain narrow screens.
            listOf(2 to -1, 3 to 1, 1 to 0).forEach { (book, side) ->
                CollectionCover(
                    book,
                    Modifier.offset(
                        x = width * (82f / 114f) * side,
                        y = if (side == 0) (-4).dp else 8.dp
                    )
                        .width(if (side == 0) width else width * .87f).aspectRatio(.666f)
                )
            }
        }
        Spacer(Modifier.height(16.dp))
    }
}

@Composable
internal fun PreviewAccountSecondary(
    providers: Boolean,
    locale: String,
    enabled: Boolean,
    onGuest: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    val motion = rememberMotionAllowed()
    Box(
        Modifier.fillMaxWidth().padding(top = 8.dp).heightIn(min = 44.dp),
        contentAlignment = Alignment.Center
    ) {
        AnimatedContent(targetState = providers, transitionSpec = {
            (
                (
                    fadeIn(tween(if (motion) 220 else 0, delayMillis = if (motion) 100 else 0)) +
                        slideInVertically(tween(if (motion) 250 else 0)) {
                            if (motion) it / 4 else 0
                        }
                    ) togetherWith
                    (
                        fadeOut(tween(if (motion) 160 else 0)) +
                            slideOutVertically(tween(if (motion) 160 else 0)) {
                                if (motion) it / 6 else 0
                            }
                        )
                )
                .using(SizeTransform(clip = false))
        }, label = "account secondary") { showProviders ->
            if (showProviders) {
                val legal = PreviewOnboardingCopy.get(
                    "By continuing, you agree to our %1\$@ and %2\$@.",
                    locale
                )
                    .replace("%1\$@", "\uE000").replace("%2\$@", "\uE001")
                LegalLine(
                    Modifier.fillMaxWidth().padding(vertical = 4.dp),
                    templateOverride = legal,
                    termsOverride = PreviewOnboardingCopy.get("Terms of Use", locale),
                    privacyOverride = PreviewOnboardingCopy.get("Privacy Policy", locale)
                )
            } else {
                Box(
                    Modifier.fillMaxWidth().heightIn(min = 44.dp)
                        .clickable(
                            enabled = enabled && !providers,
                            role = Role.Button,
                            onClick = onGuest
                        )
                        .testTag("onboarding.guest"),
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        PreviewOnboardingCopy.get("la2.guest", locale),
                        color = colors.textPrimary,
                        style = ChromeType.body.copy(
                            fontSize = 17.sp,
                            fontWeight = FontWeight.Medium
                        )
                    )
                }
            }
        }
    }
}
