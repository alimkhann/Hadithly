package com.hadithly.app.features.settings

import android.content.SharedPreferences
import android.content.res.Configuration
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.NavigateNext
import androidx.compose.material.icons.filled.BugReport
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.LayoutDirection
import com.hadithly.app.BuildConfig
import com.hadithly.app.core.preferences.LocaleFallback
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.LocalAppScenery
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.LocalWadiFixtures
import com.hadithly.app.core.theme.LocalWadiScene
import com.hadithly.app.core.theme.LocalWadiSelect
import com.hadithly.app.core.theme.ProvideScenery
import com.hadithly.app.core.theme.Scenery
import com.hadithly.app.core.theme.Spacing
import com.hadithly.app.core.theme.WadiLaunch
import com.hadithly.app.core.theme.wadiGlass
import com.hadithly.app.features.main.rememberApp
import com.hadithly.app.features.onboarding.OnboardingFlow
import com.hadithly.app.features.purchases.PaywallHeading
import com.hadithly.app.features.purchases.PaywallPlanOption
import com.hadithly.app.features.purchases.PaywallRenewalNotice
import java.util.Locale

private enum class PreviewPlan(val limit: Int) {
    Account(0),
    Free(5),
    Trial(100),
    Pro(100);

    val title: String
        get() = if (this ==
            Account
        ) {
            "Account"
        } else {
            SettingsSubscription.displayName(name.lowercase())
        }
}

@Composable
private fun debugStore(): SharedPreferences {
    val app = rememberApp()
    return remember(app) { app.getSharedPreferences("debug.settings", 0) }
}

private fun SharedPreferences.plan(): PreviewPlan {
    val key = getString("plan", null)
    return PreviewPlan.entries.firstOrNull { it.name == key } ?: PreviewPlan.Account
}

@Composable
internal fun debugPlanTitle(): String? {
    val plan = debugStore().plan()
    return if (plan == PreviewPlan.Account) null else "Preview: ${plan.title}"
}

@Composable
internal fun DebugSettingsRow(onOpen: () -> Unit) {
    val colors = LocalHadithlyColors.current
    Row(
        Modifier.fillMaxWidth().wadiGlass().clickable(onClick = onOpen)
            .testTag("settings.row.debug").padding(Spacing.lg),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Spacing.md)
    ) {
        Icon(Icons.Filled.BugReport, null, tint = colors.textPrimary)
        Text("Debug", Modifier.weight(1f), style = ChromeType.section, color = colors.textPrimary)
        Icon(Icons.AutoMirrored.Filled.NavigateNext, null, tint = colors.textSecondary)
    }
}

@Composable
internal fun DebugSettingsScreen(onClose: () -> Unit) {
    val store = debugStore()
    val preferences by rememberApp().preferences.preferences.collectAsState()
    val colors = LocalHadithlyColors.current
    var plan by remember { mutableStateOf(store.plan()) }
    var used by remember { mutableIntStateOf(store.getInt("used", 0)) }
    var replay by rememberSaveable { mutableStateOf(false) }
    var paywall by rememberSaveable { mutableStateOf(false) }
    var choosing by remember { mutableStateOf(false) }
    val remaining = (plan.limit - used).coerceAtLeast(0)
    fun setUsage(count: Int) {
        used = count.coerceIn(0, plan.limit)
        store.edit().putInt("used", used).apply()
    }
    fun back() {
        when {
            replay -> replay = false
            paywall -> paywall = false
            else -> onClose()
        }
    }
    BackHandler(onBack = ::back)
    if (replay) {
        IntroReplay { replay = false }
        return
    }
    Column(Modifier.fillMaxSize().padding(horizontal = Spacing.lg)) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = ::back) {
                Icon(Icons.AutoMirrored.Filled.ArrowBack, "Back", tint = colors.textPrimary)
            }
            Text(
                if (paywall) "Sample prices" else "Debug",
                style = ChromeType.title,
                color = colors.textPrimary
            )
        }
        Column(
            Modifier.fillMaxSize().verticalScroll(
                rememberScrollState()
            ).padding(vertical = Spacing.md),
            verticalArrangement = Arrangement.spacedBy(Spacing.lg)
        ) preview@{
            if (paywall) {
                var annual by rememberSaveable { mutableStateOf(true) }
                PaywallHeading()
                PaywallPlanOption(true, annual, "$2.08", 30, annualTotal = "$24.99") {
                    annual = true
                }
                PaywallPlanOption(false, !annual, "$2.99", null) { annual = false }
                PaywallRenewalNotice()
                return@preview
            }
            Column(
                Modifier.fillMaxWidth().wadiGlass().padding(Spacing.lg),
                verticalArrangement = Arrangement.spacedBy(Spacing.sm)
            ) {
                Text("Subscription preview", style = ChromeType.section, color = colors.textPrimary)
                Box {
                    TextButton({ choosing = true }, Modifier.testTag("debug.plan")) {
                        Text("Plan: ${plan.title}", color = colors.textPrimary)
                    }
                    DropdownMenu(expanded = choosing, onDismissRequest = { choosing = false }) {
                        PreviewPlan.entries.forEach { item ->
                            DropdownMenuItem(text = { Text(item.title) }, onClick = {
                                plan = item
                                store.edit().putString("plan", item.name).apply()
                                choosing = false
                            })
                        }
                    }
                }
                if (plan != PreviewPlan.Account) {
                    Text(
                        "Translations left: $remaining / ${plan.limit}",
                        Modifier.testTag("debug.remaining"),
                        color = colors.textPrimary
                    )
                    LinearProgressIndicator(
                        progress = { 1f - remaining.toFloat() / plan.limit },
                        modifier = Modifier.fillMaxWidth(),
                        color = colors.interactive
                    )
                    TextButton({
                        setUsage(used + 1)
                    }, enabled = remaining > 0) { Text("Use one translation") }
                    TextButton({
                        setUsage(plan.limit)
                    }, enabled = remaining > 0) { Text("Reach limit") }
                    if (remaining == 0) {
                        Text(
                            "Existing translations are still available.",
                            color = colors.textSecondary
                        )
                        if (plan == PreviewPlan.Free) {
                            TextButton({ paywall = true }, Modifier.testTag("debug.paywall")) {
                                Text("Preview paywall")
                            }
                        }
                    }
                    TextButton(
                        { setUsage(0) },
                        Modifier.testTag("debug.resetUsage"),
                        enabled = used > 0
                    ) {
                        Text("Reset usage")
                    }
                }
                Text(
                    "Free → Reach limit previews the paywall. No changes to billing or usage.",
                    color = colors.textSecondary,
                    style = ChromeType.caption
                )
            }
            Column(Modifier.fillMaxWidth().wadiGlass().padding(Spacing.lg)) {
                TextButton({
                    replay = true
                }, Modifier.testTag("debug.replay")) { Text("Replay onboarding") }
                Text(
                    "No changes, sign-in or notification requests. Sample text is in Arabic and English.",
                    color = colors.textSecondary,
                    style = ChromeType.caption
                )
            }
            Text(
                "Version ${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})\n" +
                    "App language: ${preferences.uiLocale}\nTranslation: ${preferences.translationLocale}",
                color = colors.textSecondary,
                style = ChromeType.caption
            )
        }
    }
}

@Composable
private fun IntroReplay(onClose: () -> Unit) {
    val context = LocalContext.current
    val base = LocalConfiguration.current
    var language by rememberSaveable { mutableStateOf("en") }
    val initial = LocalWadiScene.current
    var scene by rememberSaveable { mutableStateOf(initial) }
    val current = Scenery(scene)
    val config = remember(base, language) {
        Configuration(base).apply { setLocale(Locale.forLanguageTag(language)) }
    }
    val resources =
        remember(context, config) { context.createConfigurationContext(config).resources }
    val direction = if (LocaleFallback.isRTL(language)) LayoutDirection.Rtl else LayoutDirection.Ltr
    CompositionLocalProvider(
        LocalWadiFixtures provides true,
        LocalWadiScene provides scene,
        LocalWadiSelect provides { scene = it },
        LocalAppScenery provides current,
        LocalConfiguration provides config,
        LocalResources provides resources,
        LocalLayoutDirection provides direction
    ) {
        ProvideScenery(current) {
            Box(Modifier.fillMaxSize()) {
                OnboardingFlow(language, { language = it }, onClose, replay = true)
                IconButton(
                    onClose,
                    Modifier.align(Alignment.TopCenter).testTag("debug.closePreview")
                ) {
                    Icon(
                        Icons.Filled.Close,
                        "Close preview",
                        tint = LocalHadithlyColors.current.textPrimary
                    )
                }
                WadiLaunch(skip = false)
            }
        }
    }
}
