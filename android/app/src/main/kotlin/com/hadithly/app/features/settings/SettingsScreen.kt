@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package com.hadithly.app.features.settings

import com.hadithly.app.features.auth.ConnectedAuthProviderMarks
import com.hadithly.app.feedbackSettingsAccess
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.animation.core.tween
import androidx.compose.material.icons.filled.AccessibilityNew
import androidx.compose.material.icons.filled.Vibration
import androidx.compose.material.icons.filled.Feedback
import androidx.compose.material.icons.automirrored.filled.ExitToApp
import androidx.compose.material.icons.filled.BarChart
import androidx.compose.material.icons.filled.BugReport
import androidx.compose.material.icons.automirrored.filled.Label
import androidx.compose.material.icons.filled.Shield
import com.hadithly.app.core.theme.rememberMotionAllowed
import android.Manifest
import android.view.HapticFeedbackConstants
import com.hadithly.app.core.settings.performAppHapticFeedback
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings as SystemSettings
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.MenuBook
import androidx.compose.material.icons.automirrored.filled.NavigateNext
import androidx.compose.material.icons.automirrored.filled.OpenInNew
import androidx.compose.material.icons.filled.AccessTime
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material.icons.filled.ExpandLess
import androidx.compose.material.icons.filled.DeleteOutline
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.automirrored.filled.Help
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.Description
import androidx.compose.material.icons.filled.Mail
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.filled.Language
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material.icons.filled.Palette
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Restore
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.Sync
import androidx.compose.material.icons.filled.TextFields
import androidx.compose.material.icons.filled.Translate
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.ModalBottomSheet
import com.hadithly.app.core.theme.rememberReaderSheetSurface
import androidx.compose.material3.SheetValue
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Slider
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TimePicker
import androidx.compose.material3.rememberTimePickerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.core.content.ContextCompat
import androidx.core.graphics.drawable.toBitmap
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleEventObserver
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.clerk.api.Clerk
import com.clerk.api.network.model.error.ClerkErrorResponse
import com.clerk.api.network.serialization.ClerkResult
import com.clerk.api.user.User
import com.hadithly.app.BuildConfig
import com.hadithly.app.features.activity.localReadingTrendPreviewAllowed
import com.hadithly.app.features.activity.ReadingTrendPreview
import com.hadithly.app.features.activity.rememberReadingTrendPreview
import androidx.compose.material3.FilterChip
import com.hadithly.app.R
import com.hadithly.app.features.activity.LocalGuestReadingActivity
import com.hadithly.app.features.activity.ReadingActivitySheet
import com.hadithly.app.core.data.Collections
import com.hadithly.app.core.data.LibrarySyncSession
import com.hadithly.app.core.data.LibraryWriteContext
import com.hadithly.app.core.data.SubscriptionStatusResult
import com.hadithly.app.core.data.SupportedLanguages
import com.hadithly.app.core.data.containsExportKey
import com.hadithly.app.core.offline.OfflineCollectionStatus
import com.hadithly.app.core.offline.OfflineEnqueueResult
import com.hadithly.app.core.offline.OfflineModels
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.preferences.ReadingDirection
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.preferences.runtimeNoticeText
import com.hadithly.app.core.push.DevicePushProfile
import com.hadithly.app.core.push.PushNotificationManager
import com.hadithly.app.core.push.PushRegistrationState
import com.hadithly.app.core.session.currentLibrarySession
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.HadithlyColors
import com.hadithly.app.core.theme.HadithlyWordmark
import com.hadithly.app.core.theme.LocalAppScenery
import com.hadithly.app.core.theme.LocalEditScenery
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.LocalReaderScenery
import com.hadithly.app.core.theme.LocalWadiScene
import com.hadithly.app.core.theme.LocalWadiSelect
import com.hadithly.app.core.theme.SemanticInk
import com.hadithly.app.core.theme.Spacing
import com.hadithly.app.core.theme.insetPanel
import com.hadithly.app.core.theme.paletteSwitchColors
import com.hadithly.app.core.theme.wadiGlass
import com.hadithly.app.features.main.rememberApp
import com.hadithly.app.features.onboarding.SceneryPicker
import com.hadithly.app.features.onboarding.SearchableLanguages
import com.hadithly.app.features.purchases.QuotaPaywallSheet
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.launch
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
/**
 * S1 Settings root. Every row opens a finished destination or performs a
 * real action — no dead placeholders. Reading controls reuse the F2
 * preference contracts; the admin queue no longer ships in the consumer app
 * (E4 owns the secured exception tool). Destinations are internal state
 * (matching the manual tab navigation) with system-back support.
 */
@Composable
fun SettingsScreen(onClose: (() -> Unit)? = null, onShowSignIn: () -> Unit) {
    var route by remember { mutableStateOf<SettingsDestination?>(null) }
    val rootScrollState = rememberScrollState()
    val motion = rememberMotionAllowed()
    BackHandler(enabled = route != null || onClose != null) {
        if (route != null) route = null else onClose?.invoke()
    }
    AnimatedContent(targetState = route, transitionSpec = {
        if (!motion) fadeIn(tween(0)) togetherWith fadeOut(tween(0))
        else {
            val direction = if (targetState == null) -1 else 1
            (fadeIn(tween(180)) + slideInHorizontally(tween(250)) { direction * it / 9 }) togetherWith
                (fadeOut(tween(140)) + slideOutHorizontally(tween(250)) { -direction * it / 12 })
        }
    }, label = "settings navigation") { destination ->
        if (destination == null) SettingsRoot(rootScrollState, { route = it }, onShowSignIn, onClose)
        else SettingsDestinationScreen(destination, { route = null }, onShowSignIn)
    }
}

@Composable
internal fun SettingsDestinationScreen(
    destination: SettingsDestination,
    onBack: () -> Unit,
    onShowSignIn: () -> Unit,
) {
    val colors = LocalHadithlyColors.current
    var acknowledgements by remember(destination) { mutableStateOf(false) }
    val back = { if (acknowledgements) acknowledgements = false else onBack() }
    BackHandler(enabled = acknowledgements) { acknowledgements = false }
    Column(Modifier.fillMaxSize().background(colors.background)) {
        IconButton(onClick = back, modifier = Modifier.padding(start = 8.dp).size(44.dp).wadiGlass(CircleShape, strength = .74f).testTag("settings.destination.back")) {
            Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = nativeText("Back"), tint = colors.textPrimary)
        }
        Text(if (acknowledgements) stringResource(R.string.profile_acknowledgements) else destination.localizedTitle(), style = ChromeType.rootHeading, color = colors.textPrimary,
            modifier = Modifier.padding(horizontal = 20.dp, vertical = 6.dp))
        when (destination) {
            SettingsDestination.ACTIVITY -> Unit
            SettingsDestination.APPEARANCE -> AppearanceDestination()
            SettingsDestination.APP_LANGUAGE -> AppLanguageDestination()
            SettingsDestination.HADITH_TRANSLATION -> TranslationLanguageDestination()
            SettingsDestination.READING_AND_TYPE -> ReadingTypeDestination()
            SettingsDestination.ACCESSIBILITY -> AccessibilityDestination()
            SettingsDestination.OFFLINE_STORAGE -> OfflineStorageDestination()
            SettingsDestination.NOTIFICATIONS -> NotificationDestination(onShowSignIn)
            SettingsDestination.SUBSCRIPTION -> SubscriptionDestination()
            SettingsDestination.PRIVACY_AND_DATA -> PrivacyDataDestination(onShowSignIn)
            SettingsDestination.HELP_AND_SUPPORT -> HelpSupportDestination()
            SettingsDestination.ABOUT_AND_LEGAL -> if (acknowledgements) AcknowledgementsDestination() else AboutLegalDestination { acknowledgements = true }
        }
    }
}

@Composable
private fun SettingsRoot(scrollState: ScrollState, onOpen: (SettingsDestination) -> Unit,
                         onShowSignIn: () -> Unit, onClose: (() -> Unit)? = null) {
    val app = rememberApp()
    val colors = LocalHadithlyColors.current
    val context = LocalContext.current
    val preferences by app.preferences.preferences.collectAsStateWithLifecycle()
    val activeSession by Clerk.sessionFlow.collectAsStateWithLifecycle()
    val owner = activeSession?.planOwner()?.takeIf { it == currentLibrarySession() }
    val notificationsOn by app.settings.dailyNotificationEnabled.collectAsStateWithLifecycle()
    val notificationTime by app.settings.dailyNotificationTime.collectAsStateWithLifecycle()
    val showTabLabels by app.settings.showTabLabels.collectAsStateWithLifecycle()
    val hapticsEnabled by app.settings.hapticsEnabled.collectAsStateWithLifecycle()
    val usageSharing by app.analytics.sharing.collectAsStateWithLifecycle()
    var crashConsent by remember { mutableStateOf(com.hadithly.app.core.diagnostics.CrashReporting.hasConsent) }
    val feedback = feedbackSettingsAccess()
    val accessIntent = remember { Intent(SystemSettings.ACTION_ACCESSIBILITY_SETTINGS) }
    val canOpenAccess = remember(context) { accessIntent.resolveActivity(context.packageManager) != null }
    Column(Modifier.fillMaxSize().background(colors.background)) {
        if (onClose != null) IconButton(onClick = onClose, modifier = Modifier.padding(start = 8.dp).size(44.dp)
            .wadiGlass(CircleShape, strength = .74f).testTag("profile.settings.back")) {
            Icon(Icons.AutoMirrored.Filled.ArrowBack, nativeText("Back"), tint = colors.textPrimary)
        }
        Column(Modifier.fillMaxSize().verticalScroll(scrollState).padding(horizontal = 20.dp).padding(bottom = 28.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)) {
            Text(stringResource(R.string.app_settings), style = ChromeType.rootHeading, color = colors.textPrimary,
                modifier = Modifier.padding(bottom = 2.dp))
            SettingsGroup(stringResource(R.string.profile_general), listOf(
                SettingsDestination.NOTIFICATIONS to if (owner == null) null else if (notificationsOn) notificationTime else nativeText("Off"),
                SettingsDestination.OFFLINE_STORAGE to null,
            ), onOpen)
            SettingsGroup(stringResource(R.string.settings_reading), listOf(
                SettingsDestination.APP_LANGUAGE to languageName(preferences.uiLocale),
                SettingsDestination.HADITH_TRANSLATION to languageName(preferences.translationLocale),
                SettingsDestination.READING_AND_TYPE to null,
            ), onOpen)
            Column(Modifier.fillMaxWidth()) {
                SettingsGroupHeader(stringResource(R.string.profile_personalization))
                Column(Modifier.fillMaxWidth().profileMenuSurface()) {
                    if (canOpenAccess) {
                        ProfileNavigationRow(SettingsDestination.ACCESSIBILITY.localizedTitle(), Icons.Filled.AccessibilityNew,
                            "settings.accessibility") { onOpen(SettingsDestination.ACCESSIBILITY) }
                        ProfileRowDivider()
                    }
                    CompactSettingsSwitch(stringResource(R.string.settings_haptics_enabled), Icons.Filled.Vibration,
                        hapticsEnabled, "settings.appearance.haptics", app.settings::setHapticsEnabled)
                    ProfileRowDivider()
                    CompactSettingsSwitch(stringResource(R.string.settings_show_tab_labels), Icons.AutoMirrored.Filled.Label,
                        showTabLabels, "settings.appearance.showTabLabels", app.settings::setShowTabLabels)
                }
            }
            Column(Modifier.fillMaxWidth()) {
                SettingsGroupHeader(stringResource(R.string.profile_support_legal))
                Column(Modifier.fillMaxWidth().profileMenuSurface()) {
                    if (feedback != null) {
                        ProfileNavigationRow(stringResource(R.string.feedback_manual_title), Icons.Filled.Feedback,
                            "settings.row.feedback", onClick = feedback.feedback)
                        ProfileRowDivider()
                        ProfileNavigationRow(stringResource(R.string.beta_send), Icons.Filled.Feedback, "settings.row.betaFeedback", onClick = feedback.report)
                        ProfileRowDivider()
                        CompactSettingsSwitch(stringResource(R.string.beta_shake), Icons.Filled.Vibration, feedback.enabled, "settings.feedback.shake", feedback.setEnabled)
                        ProfileRowDivider()
                    }
                    ProfileNavigationRow(SettingsDestination.HELP_AND_SUPPORT.localizedTitle(), Icons.AutoMirrored.Filled.Help, SettingsDestination.HELP_AND_SUPPORT.testTag) { onOpen(SettingsDestination.HELP_AND_SUPPORT) }
                    ProfileRowDivider()
                    CompactSettingsSwitch(stringResource(R.string.la2_usage), Icons.Filled.BarChart, usageSharing, "settings.usageStatistics", app.analytics::setSharing)
                    ProfileRowDivider()
                    CompactSettingsSwitch(stringResource(R.string.diagnostics_consent), Icons.Filled.BugReport, crashConsent, "settings.crashReports") {
                        com.hadithly.app.core.diagnostics.CrashReporting.setConsent(it)
                        crashConsent = com.hadithly.app.core.diagnostics.CrashReporting.hasConsent
                    }
                    ProfileRowDivider()
                    ProfileNavigationRow(SettingsDestination.PRIVACY_AND_DATA.localizedTitle(), Icons.Filled.Shield, SettingsDestination.PRIVACY_AND_DATA.testTag) { onOpen(SettingsDestination.PRIVACY_AND_DATA) }
                    ProfileRowDivider()
                    ProfileNavigationRow(SettingsDestination.ABOUT_AND_LEGAL.localizedTitle(), Icons.Filled.Info, SettingsDestination.ABOUT_AND_LEGAL.testTag) { onOpen(SettingsDestination.ABOUT_AND_LEGAL) }
                }
            }
            if (localReadingTrendPreviewAllowed) {
                val (preview, selectPreview) = rememberReadingTrendPreview()
                Column(Modifier.fillMaxWidth()) {
                    SettingsGroupHeader("Debug")
                    Column(Modifier.fillMaxWidth().profileMenuSurface().padding(16.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        Text("Plan preview", style = ChromeType.body, color = colors.textPrimary)
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            ReadingTrendPreview.entries.forEach { option ->
                                FilterChip(selected = preview == option, onClick = { selectPreview(option) },
                                    label = { Text(option.title) }, modifier = Modifier.testTag("debug.readingPlan.${option.name}"))
                            }
                        }
                        Text("Local UI only. Billing and quotas stay unchanged.", style = ChromeType.caption, color = colors.textSecondary)
                    }
                }
            }
            if (owner != null) key(owner) { SettingsAccountActions(owner) }
            else TextButton(onClick = onShowSignIn, modifier = Modifier.testTag("settings.signin")) { Text(nativeText("Sign in")) }
        }
    }
}

@Composable
private fun CompactSettingsSwitch(title: String, icon: ImageVector, checked: Boolean, tag: String, onChange: (Boolean) -> Unit) {
    val colors = LocalHadithlyColors.current
    val view = LocalView.current
    Row(Modifier.fillMaxWidth().heightIn(min = 60.dp).toggleable(checked, role = androidx.compose.ui.semantics.Role.Switch,
        onValueChange = { view.performAppHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP); onChange(it) })
        .testTag(tag).padding(horizontal = 16.dp, vertical = 3.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
        Icon(icon, null, tint = colors.textPrimary, modifier = Modifier.size(20.dp))
        Text(title, style = ChromeType.body.copy(fontSize = 16.sp), color = colors.textPrimary, modifier = Modifier.weight(1f))
        Switch(checked = checked, onCheckedChange = null, colors = paletteSwitchColors())
    }
}

@Composable
private fun SettingsAccountActions(owner: LibrarySyncSession) {
    val colors = LocalHadithlyColors.current
    val scope = rememberCoroutineScope()
    val view = LocalView.current
    val user by Clerk.userFlow.collectAsStateWithLifecycle()
    val email = user?.takeIf { it.id == owner.subject && currentLibrarySession() == owner }
        ?.let { account -> account.emailAddresses?.firstOrNull { it.id == account.primaryEmailAddressId }?.emailAddress }
    var confirm by remember(owner) { mutableStateOf(false) }
    var busy by remember(owner) { mutableStateOf(false) }
    var failed by remember(owner) { mutableStateOf(false) }
    var deleting by remember(owner) { mutableStateOf(false) }
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(Modifier.fillMaxWidth().profileMenuSurface().heightIn(min = 60.dp)
            .clickable(enabled = !busy && !deleting, role = androidx.compose.ui.semantics.Role.Button) {
                if (currentLibrarySession() == owner) {
                    view.performAppHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                    confirm = true
                }
            }.testTag("settings.signout").padding(horizontal = 16.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            Icon(Icons.AutoMirrored.Filled.ExitToApp, contentDescription = null, tint = colors.textPrimary, modifier = Modifier.size(21.dp))
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(nativeText("Sign out"), style = ChromeType.body, color = colors.textPrimary)
                email?.let { Text(it, style = ChromeType.caption, color = colors.textSecondary) }
            }
        }
        AccountDeletionSection(owner, busy, deleting, compact = true) { deleting = it }
        if (failed) Text(nativeText("Please try again."), color = colors.textSecondary, style = ChromeType.caption)
    }
    if (confirm) SettingsAccountConfirmSheet(
        title = stringResource(R.string.profile_signout_title),
        icon = Icons.AutoMirrored.Filled.ExitToApp,
        busy = busy,
        onDismiss = { if (!busy) confirm = false },
        message = { Text(stringResource(R.string.profile_signout_message), style = ChromeType.body, color = colors.textSecondary) },
        action = nativeText("Sign out"),
        onConfirm = signout@{
            if (currentLibrarySession() != owner || busy) { confirm = false; return@signout }
            busy = true; failed = false
            scope.launch {
                try { Clerk.auth.signOut(sessionId = owner.id); failed = currentLibrarySession() == owner }
                catch (error: CancellationException) { throw error }
                catch (_: Exception) { if (currentLibrarySession() == owner) failed = true }
                finally { busy = false; confirm = false }
            }
        }
    )
}

private fun languageName(code: String): String? =
    SupportedLanguages.all.firstOrNull { it.first == code }?.second

@Composable
private fun SettingsGroup(header: String, rows: List<Pair<SettingsDestination, String?>>, onOpen: (SettingsDestination) -> Unit) {
    Column(Modifier.fillMaxWidth()) {
        SettingsGroupHeader(header)
        Column(Modifier.fillMaxWidth().profileMenuSurface()) {
            rows.forEachIndexed { index, (destination, detail) ->
                ProfileNavigationRow(destination.localizedTitle(), settingsIcon(destination), destination.testTag, detail) { onOpen(destination) }
                if (index < rows.lastIndex) ProfileRowDivider()
            }
        }
    }
}

private fun settingsIcon(destination: SettingsDestination): ImageVector = when (destination) {
    SettingsDestination.ACTIVITY -> Icons.AutoMirrored.Filled.MenuBook
    SettingsDestination.APPEARANCE -> Icons.Filled.Palette
    SettingsDestination.APP_LANGUAGE -> Icons.Filled.Language
    SettingsDestination.HADITH_TRANSLATION -> Icons.AutoMirrored.Filled.MenuBook
    SettingsDestination.READING_AND_TYPE -> Icons.Filled.TextFields
    SettingsDestination.ACCESSIBILITY -> Icons.Filled.AccessibilityNew
    SettingsDestination.OFFLINE_STORAGE -> Icons.Filled.Download
    SettingsDestination.NOTIFICATIONS -> Icons.Filled.Notifications
    SettingsDestination.SUBSCRIPTION -> Icons.Filled.Star
    SettingsDestination.PRIVACY_AND_DATA -> Icons.Filled.Lock
    SettingsDestination.HELP_AND_SUPPORT -> Icons.AutoMirrored.Filled.Help
    SettingsDestination.ABOUT_AND_LEGAL -> Icons.Filled.Info
}

/** Reports only Android accessibility values we can actually read; all changes stay in system settings. */
@Composable
private fun AccessibilityDestination() {
    val context = LocalContext.current
    val colors = LocalHadithlyColors.current
    val configuration = LocalConfiguration.current
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    var revision by remember { mutableStateOf(0) }
    DisposableEffect(lifecycle) {
        val observer = LifecycleEventObserver { _, event -> if (event == Lifecycle.Event.ON_RESUME) revision++ }
        lifecycle.addObserver(observer)
        onDispose { lifecycle.removeObserver(observer) }
    }
    val scale = configuration.fontScale.takeIf { it.isFinite() && it > 0f }
    val adjustment = if (Build.VERSION.SDK_INT >= 31) configuration.fontWeightAdjustment.takeUnless { it == Int.MAX_VALUE } else null
    val reducedMotion = remember(context, revision) {
        runCatching { SystemSettings.Global.getFloat(context.contentResolver, SystemSettings.Global.ANIMATOR_DURATION_SCALE) == 0f }.getOrNull()
    }
    val highContrast = remember(context, revision) {
        runCatching { SystemSettings.Secure.getInt(context.contentResolver, "high_text_contrast_enabled") != 0 }.getOrNull()
    }
    val on = nativeText("On")
    val off = nativeText("Off")
    val values = listOfNotNull(
        scale?.let { nativeText("Text size") to java.text.NumberFormat.getPercentInstance().format(it.toDouble()) },
        adjustment?.let { nativeText("Bold text") to if (it > 0) on else off },
        reducedMotion?.let { stringResource(R.string.profile_reduce_motion) to if (it) on else off },
        highContrast?.let { stringResource(R.string.profile_increase_contrast) to if (it) on else off },
    )
    val intent = remember { Intent(SystemSettings.ACTION_ACCESSIBILITY_SETTINGS) }
    ScrollColumn {
        Text(stringResource(R.string.profile_system_accessibility), style = ChromeType.body, color = colors.textSecondary)
        if (values.isNotEmpty()) Column(Modifier.fillMaxWidth().insetPanel()) {
            values.forEachIndexed { index, (label, value) ->
                Row(Modifier.fillMaxWidth().heightIn(min = 56.dp).padding(horizontal = 16.dp, vertical = 12.dp),
                    verticalAlignment = Alignment.CenterVertically) {
                    Text(label, style = ChromeType.body, color = colors.textPrimary, modifier = Modifier.weight(1f))
                    Text(value, style = ChromeType.label, color = colors.textSecondary)
                }
                if (index < values.lastIndex) HorizontalDivider(Modifier.padding(start = 16.dp), thickness = .5.dp,
                    color = colors.textPrimary.copy(alpha = .09f))
            }
        }
        com.hadithly.app.core.theme.PrimaryAction(
            stringResource(R.string.profile_open_system_accessibility),
            onClick = { runCatching { context.startActivity(intent) } },
            modifier = Modifier.fillMaxWidth().testTag("settings.accessibility.openSystem"),
            enabled = intent.resolveActivity(context.packageManager) != null,
        )
    }
}

// ── Profile ────────────────────────────────────────────────────────────────

// ── Appearance / languages / reading ───────────────────────────────────────

@Composable
private fun AppearanceDestination() {
    val app = rememberApp()
    val preferences by app.preferences.preferences.collectAsStateWithLifecycle()
    val store = app.preferences
    AppearanceOptions(
        preferences = preferences,
        onAppTheme = store::setTheme,
        onSeparateReaderTheme = store::setSeparateReaderTheme,
        onReaderTheme = store::setReaderTheme,
    )
}

@Composable
internal fun AppearanceOptions(
    preferences: com.hadithly.app.core.preferences.ReaderPreferences,
    onAppTheme: (ReaderTheme) -> Unit,
    onSeparateReaderTheme: (Boolean) -> Unit,
    onReaderTheme: (ReaderTheme) -> Unit,
    showTabLabels: Boolean? = null,
    onShowTabLabels: ((Boolean) -> Unit)? = null,
    hapticsEnabled: Boolean? = null,
    onHapticsEnabled: ((Boolean) -> Unit)? = null,
) {
    val colors = LocalHadithlyColors.current
    ScrollColumn {
        SceneryControls(false, preferences.appTheme, onAppTheme)
        if (showTabLabels != null && onShowTabLabels != null || hapticsEnabled != null && onHapticsEnabled != null) {
            CardColumn {
                if (showTabLabels != null && onShowTabLabels != null) {
                    PreferenceSwitch(
                        stringResource(R.string.settings_show_tab_labels), showTabLabels,
                        "settings.appearance.showTabLabels", onShowTabLabels
                    )
                }
                if (hapticsEnabled != null && onHapticsEnabled != null) {
                    PreferenceSwitch(
                        stringResource(R.string.settings_haptics_enabled), hapticsEnabled,
                        "settings.appearance.haptics", onHapticsEnabled
                    )
                }
            }
        }
        CardColumn {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier.fillMaxWidth().heightIn(min = 56.dp)
                    .toggleable(
                        value = preferences.usesSeparateReaderTheme,
                        role = androidx.compose.ui.semantics.Role.Switch,
                        onValueChange = onSeparateReaderTheme,
                    )
                    .testTag("settings.appearance.separateReader"),
            ) {
                Column(Modifier.weight(1f).padding(end = Spacing.md)) {
                    Text(nativeText("Use a separate reader appearance"), color = colors.textPrimary)

                }
                Switch(
                    checked = preferences.usesSeparateReaderTheme,
                    onCheckedChange = null,
                    colors = paletteSwitchColors(),
                )
            }
        }
        if (preferences.usesSeparateReaderTheme) {
            SceneryControls(true, preferences.readerTheme, onReaderTheme)
        }
    }
}

@Composable
private fun SceneryControls(reader: Boolean, theme: ReaderTheme, onTheme: (ReaderTheme) -> Unit) {
    val colors = LocalHadithlyColors.current
    val scenery = if (reader) LocalReaderScenery.current else LocalAppScenery.current
    val update = LocalEditScenery.current
    val store = rememberApp().preferences
    val latest by androidx.compose.runtime.rememberUpdatedState(scenery)
    val change = remember(reader, update, store) {
        { scene: com.hadithly.app.core.theme.WadiScene ->
            if (scene != latest.scene) {
                update(reader, latest.copy(scene = scene))
                if (reader) {
                    store.setReaderPreset(
                        com.hadithly.app.core.preferences.ReaderPreset.entries[scene.ordinal]
                    )
                }
            }
        }
    }
    if (reader) Text(nativeText("Reader appearance"), style = ChromeType.section, color = colors.textPrimary)
    var adjustment by remember(scenery.dim) { androidx.compose.runtime.mutableFloatStateOf(scenery.dim) }
    AppearanceStudio(reader, theme, scenery.copy(dim = adjustment), change, onTheme)
    CardColumn {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text(stringResource(R.string.profile_background_image), color = colors.textPrimary, modifier = Modifier.weight(1f))
            Switch(scenery.visible, onCheckedChange = {
                update(reader, scenery.copy(visible = it))
            }, modifier = Modifier.testTag(if (reader) "settings.appearance.reader.background" else "settings.appearance.background"),
                colors = paletteSwitchColors())
        }
        if (scenery.visible) {
            Text(stringResource(R.string.profile_dimming), color = colors.textPrimary)
            Slider(
                value = adjustment,
                onValueChange = { adjustment = it },
                onValueChangeFinished = { update(reader, scenery.copy(dim = adjustment)) },
                modifier = Modifier.testTag(if (reader) "settings.appearance.reader.dimming" else "settings.appearance.dimming")
            )
        }
    }
}

private fun themeLabel(theme: ReaderTheme): String = when (theme) {
    ReaderTheme.SYSTEM -> "System"
    ReaderTheme.LIGHT -> "Light"
    ReaderTheme.PAPER -> "Paper"
    ReaderTheme.DARK -> "Dark"
}

@Composable
private fun AppLanguageDestination() {
    val app = rememberApp()
    val preferences by app.preferences.preferences.collectAsStateWithLifecycle()
    LanguageList(
        selection = preferences.uiLocale,
        prefix = "settings.uiLanguage",
        onSelect = app.preferences::setUILocale
    )
}

@Composable
private fun TranslationLanguageDestination() {
    val app = rememberApp()
    val preferences by app.preferences.preferences.collectAsStateWithLifecycle()
    LanguageList(
        selection = preferences.translationLocale,
        prefix = "settings.language",
        onSelect = app.preferences::setTranslationLocale
    )
}

@Composable
private fun LanguageList(selection: String, prefix: String, onSelect: (String) -> Unit) {
    val colors = LocalHadithlyColors.current
    val locale = LocalConfiguration.current.locales[0]
    val view = LocalView.current
    SearchableLanguages(prefix, 20.dp, onSelect) { languages, _, choose ->
        ScrollColumn {
            Column(Modifier.fillMaxWidth().insetPanel()) {
                languages.forEachIndexed { index, (code, name) ->
                    key(code) {
                        val selected = code == selection
                        val localName = remember(code, locale) { java.util.Locale.forLanguageTag(code).getDisplayName(locale) }
                        Row(Modifier.fillMaxWidth().heightIn(min = 60.dp)
                            .selectable(selected = selected, role = androidx.compose.ui.semantics.Role.RadioButton,
                                onClick = { view.performAppHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP); choose(code) })
                            .testTag("$prefix.$code").padding(horizontal = 16.dp, vertical = 10.dp),
                            verticalAlignment = Alignment.CenterVertically) {
                            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                                Text(name, style = ChromeType.body, color = colors.textPrimary)
                                if (!localName.equals(name, ignoreCase = true)) Text(localName, style = ChromeType.caption, color = colors.textSecondary)
                            }
                            if (selected) Icon(Icons.Filled.CheckCircle, null, modifier = Modifier.size(21.dp), tint = colors.interactive)
                        }
                        if (index < languages.lastIndex) HorizontalDivider(Modifier.padding(start = 16.dp), thickness = .5.dp,
                            color = colors.textPrimary.copy(alpha = .06f))
                    }
                }
            }
        }
    }
}

@Composable
internal fun AutomaticTranslationControl(
    choice: Boolean,
    prefix: String,
    onChange: (Boolean) -> Unit,
    compact: Boolean = false,
) {
    PreferenceSection(null) {
        PreferenceSwitch(
            "Automatic translation",
            choice,
            "$prefix.automaticTranslation",
            onChange
        )
        val disclosure = nativeText(
            "Translate missing text automatically, within your allowance. Turn off to translate on request."
        )
        val label = nativeText(
            "AI translations are labeled and may contain errors. Source details appear when available."
        )
        if (compact) {
            var expanded by remember { mutableStateOf(false) }
            Text(label, style = ChromeType.caption, color = LocalHadithlyColors.current.textSecondary,
                modifier = Modifier.padding(horizontal = 16.dp).padding(bottom = 8.dp))
            TextButton(onClick = { expanded = !expanded }, modifier = Modifier.padding(horizontal = 8.dp)) {
                Text(stringResource(R.string.profile_translation_details))
                Icon(if (expanded) Icons.Filled.ExpandLess else Icons.Filled.ExpandMore, null, modifier = Modifier.size(18.dp))
            }
            if (expanded) Text(disclosure, style = ChromeType.caption, color = LocalHadithlyColors.current.textSecondary,
                modifier = Modifier.padding(horizontal = 16.dp).padding(bottom = 12.dp))
        } else Text("$disclosure $label", style = ChromeType.caption, color = LocalHadithlyColors.current.textSecondary,
            modifier = Modifier.padding(horizontal = Spacing.lg).padding(bottom = Spacing.md))
    }
}

@Composable
private fun ReadingTypeDestination() {
    val app = rememberApp()
    val preferences by app.preferences.preferences.collectAsStateWithLifecycle()
    val store = app.preferences
    ReaderPreferenceContent(
        preferences = preferences,
        prefix = "settings",
        onLanguage = store::setTranslationLocale,
        onArabicFontSize = store::setArabicFontSize,
        onTranslationFontSize = store::setTranslationFontSize,
        onTranslationFont = store::setTranslationFont,
        onArabicType = store::setArabicType,
        onTranslationType = store::setTranslationType,
        onTheme = { store.setSeparateReaderTheme(true); store.setReaderTheme(it) },
        onArabicFont = store::setArabicFont,
        onVisibility = { arabic, translation -> store.setVisibility(arabic = arabic, translation = translation) },
    ) {
        AutomaticTranslationControl(
            preferences.automaticTranslationChoice == true,
            "settings",
            store::setAutomaticTranslation,
            compact = true,
        )
        PreferenceSection("Reading direction") {
            ReadingDirection.entries.forEach { direction ->
                SettingsSingleChoiceRow(
                    label = directionLabel(direction),
                    selected = direction == preferences.readingDirection,
                    onClick = { store.setReadingDirection(direction) },
                    modifier = Modifier.padding(
                        horizontal = Spacing.lg
                    ).testTag("settings.readingDirection.${direction.wire}")
                )
            }
        }
        PreferenceSection("Saved") {
            PreferenceSwitch(stringResource(R.string.saved_confirm_removal), app.savedSafety.confirmsRemoval, "settings.confirmSavedRemoval") { app.savedSafety.confirmsRemoval = it }
        }
    }
}

@Composable
private fun directionLabel(direction: ReadingDirection): String = when (direction) {
    ReadingDirection.AUTO -> stringResource(R.string.direction_automatic)
    ReadingDirection.RTL -> stringResource(R.string.direction_right_to_left)
    ReadingDirection.LTR -> stringResource(R.string.direction_left_to_right)
}

// ── Offline storage (O2 download management) ─────────────────────────────────

@Composable
private fun OfflineStorageDestination() {
    val colors = LocalHadithlyColors.current
    val context = LocalContext.current
    val resources = androidx.compose.ui.platform.LocalResources.current
    val app = rememberApp()
    val store = app.offline
    val locale = app.preferences.preferences.collectAsStateWithLifecycle().value.translationLocale
    // Read (not just collect) so every registry/progress change recomposes.
    val revision by store.revision.collectAsStateWithLifecycle()
    val progressMap by store.progress.collectAsStateWithLifecycle()
    var cacheSize by remember { mutableStateOf("…") }
    var notice by remember { mutableStateOf<String?>(null) }
    var actionNotice by remember { mutableStateOf<String?>(null) }
    var showLearnMore by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val scrollState = rememberScrollState()

    fun refreshSize() {
        scope.launch {
            val bytes = runCatching {
                context.cacheDir.walkTopDown().filter { it.isFile }.sumOf { it.length() }
            }.getOrDefault(0L)
            cacheSize = OfflineModels.formatBytes(bytes)
        }
    }
    LaunchedEffect(Unit) {
        refreshSize()
        runCatching { store.refresh(locale) }
    }

    val collections = remember(revision) {
        (Collections.all + store.curatedCollections() + store.retainedLayeredCollections)
            .distinctBy { it.first }
    }
    val cursor = store.layeredCursor
    LaunchedEffect(cursor) {
        if (cursor == null) return@LaunchedEffect
        snapshotFlow {
            scrollState.maxValue != Int.MAX_VALUE && !scrollState.canScrollForward
        }.filter { it }.collect {
            store.loadMoreLayeredCollections(cursor)
        }
    }
    key(revision) {
        ScrollColumn(scrollState) {
            CardColumn {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(Spacing.md)
                ) {
                    androidx.compose.foundation.Image(
                        painter = androidx.compose.ui.res.painterResource(
                            com.hadithly.app.R.drawable.entry_downloads
                        ),
                        contentDescription = null,
                        contentScale = androidx.compose.ui.layout.ContentScale.Crop,
                        modifier = Modifier.size(68.dp)
                    )
                    Column(
                        Modifier.weight(1f),
                        verticalArrangement = Arrangement.spacedBy(Spacing.xs)
                    ) {
                        Text(
                            nativeText("Offline collections"),
                            style = ChromeType.section,
                            color = colors.textPrimary
                        )
                        Text(
                            nativeText(
                                "Downloads: %1\$s · Free: %2\$s",
                                OfflineModels.formatBytes(store.offlineBytes()),
                                OfflineModels.formatBytes(store.freeBytes())
                            ),
                            style = ChromeType.label,
                            color = colors.textSecondary
                        )
                    }
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        nativeText("Wi-Fi only"),
                        style = ChromeType.label,
                        color = colors.textPrimary,
                        modifier = Modifier.weight(1f)
                    )
                    Switch(
                        checked = store.isWifiOnly(),
                        onCheckedChange = {
                            store.setWifiOnly(it)
                            actionNotice = null
                        },
                        modifier = Modifier.testTag("settings.offline.wifiOnly"),
                        colors = paletteSwitchColors()
                    )
                }
            TextButton(
                onClick = { showLearnMore = true },
                modifier = Modifier.testTag("settings.offline.learnMore"),
            ) { Text(nativeText("How offline works"), color = colors.accent) }
                actionNotice?.let {
                    Text(it, style = ChromeType.caption, color = colors.textSecondary)
                }
            store.lastError?.let { OfflineStatusNotice(it) }

        }
        CardColumn {
                Text(
                    nativeText("Collections"),
                    style = ChromeType.label,
                    fontWeight = FontWeight.Medium,
                    color = colors.textSecondary
                )
                collections.forEachIndexed { index, (slug, name) ->
                    OfflineCollectionRow(
                        slug = slug,
                        name = name,
                        locale = locale,
                        progressMap = progressMap,
                        onUpdate = {
                            scope.launch {
                                val result = store.update(slug, locale)
                                if (result is OfflineEnqueueResult.Blocked) {
                                    actionNotice = resources.offlineNoticeText(result.reason)
                                }
                            }
                        },
                        onNotice = { actionNotice = it }
                    )
                    if (index < collections.lastIndex) {
                        HorizontalDivider(color = colors.surfaceElevated, thickness = 0.75.dp)
                    }
                }
        }
        CardColumn {
            Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        nativeText("Temporary cache"),
                        style = ChromeType.label,
                        color = colors.textPrimary,
                        modifier = Modifier.weight(1f)
                    )
                    Text(cacheSize, style = ChromeType.label, color = colors.textSecondary)
                }
            TextButton(
                onClick = {
                    runCatching {
                        context.cacheDir.listFiles()?.forEach { if (it.name != "clerk") it.deleteRecursively() }
                    }
                    notice = "Temporary cache cleared."
                    refreshSize()
                },
                modifier = Modifier.testTag("settings.offline.clearCache"),
            ) { Text(nativeText("Clear temporary cache"), color = colors.accent) }
            notice?.let { OfflineStatusNotice(it) }
                Text(
                    nativeText(
                        "Clearing never deletes bookmarks, favorites, notes, reading progress, or downloaded collections."
                    ),
                    style = ChromeType.caption,
                    color = colors.textSecondary
                )
            }
        CardColumn {
            TextButton(
                onClick = {
                    runCatching {
                        val intent = Intent(SystemSettings.ACTION_INTERNAL_STORAGE_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        context.startActivity(intent)
                    }.onFailure {
                        runCatching {
                            context.startActivity(Intent(SystemSettings.ACTION_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                        }
                    }
                },
                modifier = Modifier.testTag("settings.offline.systemSettings"),
            ) { Text(nativeText("Open device storage"), color = colors.textPrimary) }
                Text(
                    nativeText(
                        "See Hadithly's total device storage from the system settings page."
                    ),
                    style = ChromeType.caption,
                    color = colors.textSecondary
                )
            }
        }
    }

    if (showLearnMore) {
        AlertDialog(
            onDismissRequest = { showLearnMore = false },
            title = { Text(nativeText("How offline works")) },
            text = {
                Text(nativeText("Hadithly ships versioned offline collections: a base Arabic dump plus translation packs, each checksummed and licensed. Downloads validate before activating and keep your Saved items and reading positions intact. Deleting a download removes files only — your bookmarks, notes, and positions stay."))
            },
            confirmButton = { TextButton(onClick = { showLearnMore = false }) { Text(nativeText("Done")) } },
            containerColor = colors.surface,
        )
    }
}

@Composable
private fun OfflineActionLabel(icon: ImageVector, label: String, destructive: Boolean = false) {
    val colors = LocalHadithlyColors.current
    val tint = if (destructive) colors.destructive else colors.accent
    Row(
        horizontalArrangement = Arrangement.spacedBy(6.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Icon(icon, contentDescription = null, tint = tint, modifier = Modifier.size(18.dp))
        Text(label, color = tint)
    }
}

@Composable
private fun OfflineCollectionRow(
    slug: String,
    name: String,
    locale: String,
    progressMap: Map<String, Double>,
    onUpdate: () -> Unit,
    onNotice: (String?) -> Unit
) {
    val colors = LocalHadithlyColors.current
    val app = rememberApp()
    val store = app.offline
    val resources = androidx.compose.ui.platform.LocalResources.current
    val scope = rememberCoroutineScope()
    val layered = store.isLayeredCollection(slug)
    val status = if (layered) store.layeredStatus(slug) else store.status(slug, locale)
    LaunchedEffect(slug, locale, layered) {
        if (layered) store.updateLayeredInstallStatus(slug)
    }
    fun report(result: OfflineEnqueueResult) {
        val blocked = result as? OfflineEnqueueResult.Blocked
        onNotice(blocked?.let { resources.offlineNoticeText(it.reason) })
    }
    var syncingTranslation by remember(slug, locale) { mutableStateOf(false) }
    Column(modifier = Modifier.testTag("settings.offline.$slug.row")) {
        Text(
            name,
            style = ChromeType.body,
            fontWeight = FontWeight.SemiBold,
            color = colors.textPrimary
        )
        Text(
            offlineStatusLine(status, store, slug, locale),
            style = ChromeType.label,
            color = colors.textSecondary,
        )
        val fraction = when (status) {
            is OfflineCollectionStatus.Downloading -> status.progress
            is OfflineCollectionStatus.Queued -> status.progress.takeIf { it > 0 }
            else -> null
        }
        if (layered && status is OfflineCollectionStatus.Verifying) {
            LinearProgressIndicator(
                modifier = Modifier.fillMaxWidth().testTag("settings.offline.$slug.progress")
            )
        } else if (fraction != null) {
            LinearProgressIndicator(
                progress = { fraction.toFloat() },
                modifier = Modifier.fillMaxWidth().testTag("settings.offline.$slug.progress"),
            )
        }
        if (layered && status is OfflineCollectionStatus.Active) {
            for (translation in store.managedLayeredTranslations(slug)) {
                val edition = translation.layer.manifest.edition
                FlowRow(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(Spacing.xs)
                ) {
                    Text(
                        "${edition.publisher} · ${translation.layer.manifest.locale} · ${edition.revision}",
                        modifier = Modifier.fillMaxWidth().padding(top = Spacing.sm),
                        color = colors.textSecondary,
                        style = ChromeType.label
                    )
                    if (translation.canRollback) {
                        TextButton(onClick = {
                            scope.launch { store.rollbackLayered(slug, translation) }
                        }) { OfflineActionLabel(Icons.Filled.Restore, nativeText("Roll back")) }
                    }
                    TextButton(onClick = {
                        scope.launch { store.removeLayered(slug, translation) }
                    }) {
                        OfflineActionLabel(
                            Icons.Filled.DeleteOutline,
                            nativeText("Remove"),
                            destructive = true
                        )
                    }
                }
            }
        }
        FlowRow(
            modifier = Modifier.fillMaxWidth(),
            horizontalArrangement = Arrangement.spacedBy(Spacing.xs)
        ) {
            if (layered) {
                when (status) {
                    is OfflineCollectionStatus.Downloading,
                    OfflineCollectionStatus.Verifying -> TextButton(
                        onClick = { store.pauseLayered(slug) },
                        modifier = Modifier.testTag("settings.offline.$slug.pause")
                    ) { OfflineActionLabel(Icons.Filled.Pause, nativeText("Pause")) }
                    else -> {
                        if (status !is OfflineCollectionStatus.Active || status.updateAvailable) {
                            TextButton(
                                onClick = { report(store.downloadLayered(slug, null)) },
                                modifier = Modifier.testTag("settings.offline.$slug.download")
                            ) {
                                val label = if (status is OfflineCollectionStatus.Active) {
                                    nativeText("Update")
                                } else {
                                    nativeText("Download Arabic")
                                }
                                OfflineActionLabel(
                                    if (status is OfflineCollectionStatus.Active) {
                                        Icons.Filled.Sync
                                    } else {
                                        Icons.Filled.Download
                                    },
                                    label
                                )
                            }
                        }
                        if (locale != "ar" &&
                            (status !is OfflineCollectionStatus.Active || !status.updateAvailable)
                        ) {
                            TextButton(
                                onClick = { report(store.downloadLayered(slug, locale)) },
                                modifier = Modifier.testTag("settings.offline.$slug.translation")
                            ) {
                                val label = if (store.hasLayeredTranslation(slug, locale)) {
                                    nativeText("Update translation")
                                } else {
                                    nativeText("Download translation")
                                }
                                OfflineActionLabel(Icons.Filled.Translate, label)
                            }
                        }
                        if (store.canRollbackLayered(slug)) {
                            TextButton(
                                onClick = { scope.launch { store.rollbackLayered(slug) } }
                            ) { OfflineActionLabel(Icons.Filled.Restore, nativeText("Roll back")) }
                        }
                        if (status is OfflineCollectionStatus.Active) {
                            TextButton(onClick = {
                                scope.launch { store.removeLayered(slug) }
                            }) {
                                OfflineActionLabel(
                                    Icons.Filled.DeleteOutline,
                                    nativeText("Remove"),
                                    destructive = true
                                )
                            }
                        }
                    }
                }
                return@FlowRow
            }
            when (status) {
                is OfflineCollectionStatus.NotInstalled -> {
                    TextButton(
                        onClick = {
                            scope.launch {
                                if (store.isPublishedCollection(
                                        slug
                                    )
                                ) {
                                    store.refreshPublishedManifest(slug)
                                }
                                when (val result = store.enqueue(slug, "base", locale)) {
                                    is OfflineEnqueueResult.Blocked -> onNotice(
                                        resources.offlineNoticeText(result.reason)
                                    )
                                    else -> Unit
                                }
                            }
                        },
                        modifier = Modifier.testTag("settings.offline.$slug.download"),
                    ) { OfflineActionLabel(Icons.Filled.Download, nativeText("Download")) }
                }
                is OfflineCollectionStatus.Queued, is OfflineCollectionStatus.Downloading -> {
                    TextButton(
                        onClick = { store.pause(slug) },
                        modifier = Modifier.testTag("settings.offline.$slug.pause"),
                    ) { OfflineActionLabel(Icons.Filled.Pause, nativeText("Pause")) }
                    TextButton(
                        onClick = { store.cancel(slug) },
                        modifier = Modifier.testTag("settings.offline.$slug.cancel"),
                    ) { OfflineActionLabel(Icons.Filled.Close, nativeText("Cancel")) }
                }
                is OfflineCollectionStatus.Paused -> {
                    TextButton(
                        onClick = { store.retry(slug) },
                        modifier = Modifier.testTag("settings.offline.$slug.resume"),
                    ) { OfflineActionLabel(Icons.Filled.PlayArrow, nativeText("Resume")) }
                    TextButton(
                        onClick = { store.cancel(slug) },
                        modifier = Modifier.testTag("settings.offline.$slug.cancel"),
                    ) { OfflineActionLabel(Icons.Filled.Close, nativeText("Cancel")) }
                }
                is OfflineCollectionStatus.Verifying -> {
                    Text(
                        nativeText("Checking…"),
                        style = ChromeType.label,
                        color = colors.textSecondary
                    )
                }
                is OfflineCollectionStatus.Failed -> {
                    TextButton(
                        onClick = { store.retry(slug) },
                        modifier = Modifier.testTag("settings.offline.$slug.retry")
                    ) { OfflineActionLabel(Icons.Filled.Refresh, nativeText("Retry")) }
                    TextButton(
                        onClick = { store.cancel(slug) },
                        modifier = Modifier.testTag("settings.offline.$slug.cancel")
                    ) { OfflineActionLabel(Icons.Filled.Close, nativeText("Cancel")) }
                }
                is OfflineCollectionStatus.Active -> {
                    if (status.updateAvailable) {
                        TextButton(
                            onClick = onUpdate,
                            modifier = Modifier.testTag("settings.offline.$slug.update")
                        ) { OfflineActionLabel(Icons.Filled.Sync, nativeText("Update")) }
                    } else if (store.canSyncTranslationOverlay(slug, locale)) {
                        val downloaded = resources.nativeText("Downloaded")
                        val noTranslation = resources.nativeText(
                            "No offline file is published for this collection yet."
                        )
                        val unreachable = resources.nativeText(
                            "Could not reach the server. Try again when you are online."
                        )
                        TextButton(
                            onClick = {
                                syncingTranslation = true
                                scope.launch {
                                    try {
                                        val state = store.syncTranslationOverlay(slug, locale)
                                        val notice = when (state) {
                                            "ready", "unchanged" -> downloaded
                                            "absent" -> noTranslation
                                            else -> unreachable
                                        }
                                        onNotice(notice)
                                    } catch (cancelled: kotlinx.coroutines.CancellationException) {
                                        if (cancelled !is TimeoutCancellationException) {
                                            throw cancelled
                                        }
                                        onNotice(unreachable)
                                    } catch (_: Exception) {
                                        onNotice(
                                            resources.nativeText(
                                                "This file failed validation. Your installed copy still works."
                                            )
                                        )
                                    } finally {
                                        syncingTranslation = false
                                    }
                                }
                            },
                            enabled = !syncingTranslation,
                            modifier = Modifier.testTag("settings.offline.$slug.downloadOverlay")
                        ) {
                            OfflineActionLabel(
                                if (syncingTranslation) {
                                    Icons.Filled.Sync
                                } else {
                                    Icons.Filled.Translate
                                },
                                nativeText(
                                    if (syncingTranslation) "Checking…" else "Download translation"
                                )
                            )
                        }
                    } else if (store.packManifest(slug, locale) != null &&
                        store.recordFor(slug).activePacks[locale] == null
                    ) {
                        TextButton(
                            onClick = {
                                when (val result = store.enqueue(slug, "pack", locale)) {
                                    is OfflineEnqueueResult.Blocked -> onNotice(resources.offlineNoticeText(result.reason))
                                    else -> Unit
                                }
                            },
                            modifier = Modifier.testTag("settings.offline.$slug.downloadPack"),
                        ) {
                            OfflineActionLabel(
                                Icons.Filled.Translate,
                                nativeText("Download translation")
                            )
                        }
                    }
                    TextButton(
                        onClick = {
                            store.delete(slug)
                            onNotice(resources.nativeText("Deleted the %@ files. Your saved items and positions stay.", name))
                        },
                        modifier = Modifier.testTag("settings.offline.$slug.delete"),
                    ) {
                        OfflineActionLabel(
                            Icons.Filled.DeleteOutline,
                            nativeText(if (status.updateAvailable) "Delete" else "Delete download"),
                            destructive = true
                        )
                    }
                }
                is OfflineCollectionStatus.AppUpdateRequired -> Unit
            }
        }
    }
}

@Composable
private fun offlineStatusLine(
    status: OfflineCollectionStatus,
    store: com.hadithly.app.core.offline.OfflineStore,
    slug: String,
    locale: String,
): String = when (status) {
    is OfflineCollectionStatus.NotInstalled -> {
        val manifest = store.baseManifest(slug)
        if (manifest != null) nativeText("Not downloaded") + " · " + OfflineModels.formatBytes(manifest.byteSize.toLong())
        else nativeText("Not downloaded")
    }
    is OfflineCollectionStatus.Queued -> nativeText("Waiting to download…")
    is OfflineCollectionStatus.Downloading -> nativeText("Downloading… %lld%%", (status.progress * 100).toInt())
    is OfflineCollectionStatus.Paused -> nativeText("Paused — resumes where it stopped.")
    is OfflineCollectionStatus.Verifying -> nativeText("Checking the file…")
    is OfflineCollectionStatus.Failed -> androidx.compose.ui.platform.LocalResources.current.offlineNoticeText(status.reason)
    is OfflineCollectionStatus.Active -> {
        val parts = mutableListOf(nativeText("Downloaded"))
        if (status.updateAvailable) parts.add(nativeText("update available"))
        if (status.stalePack) parts.add(nativeText("translation outdated"))
        val pack = store.packManifest(slug, locale)
        if (pack != null && store.recordFor(slug).activePacks[locale] == null) {
            parts.add(nativeText("%@ translation available", OfflineModels.formatBytes(pack.byteSize.toLong())))
        }
        parts.joinToString(" · ")
    }
    is OfflineCollectionStatus.AppUpdateRequired -> nativeText("Needs Hadithly %@ or newer.", status.minVersion)
}

// ── Notifications (ported from the pre-S1 card) ────────────────────────────

@Composable
private fun NotificationDestination(onShowSignIn: () -> Unit) {
    val app = rememberApp()
    val colors = LocalHadithlyColors.current
    val context = LocalContext.current
    val view = LocalView.current
    val scope = rememberCoroutineScope()
    val session by Clerk.sessionFlow.collectAsStateWithLifecycle()
    val owner = session?.planOwner()?.takeIf { it == currentLibrarySession() }
    val enabled by app.settings.dailyNotificationEnabled.collectAsStateWithLifecycle()
    val time by app.settings.dailyNotificationTime.collectAsStateWithLifecycle()
    val pushState by app.push.state.collectAsStateWithLifecycle()
    val notificationSyncFailed by app.session.notificationSyncFailed.collectAsStateWithLifecycle()
    var draftEnabled by remember(owner, enabled) { mutableStateOf(enabled) }
    var draftTime by remember(owner, time) { mutableStateOf(time) }
    var showTimePicker by remember(owner) { mutableStateOf(false) }
    var status by remember(owner) { mutableStateOf<String?>(null) }
    var saving by remember(owner) { mutableStateOf(false) }
    var permissionOwner by remember { mutableStateOf<LibrarySyncSession?>(null) }
    val dirty = draftEnabled != enabled || draftTime != time

    fun persist(captured: LibrarySyncSession, nextEnabled: Boolean, nextTime: String) {
        if (saving || captured != currentLibrarySession()) return
        saving = true; status = null
        app.session.cancelOnboardingNotificationGrant()
        scope.launch {
            try {
                if (captured != currentLibrarySession()) return@launch
                if (nextEnabled) app.push.requestAndSaveToken()
                val current = app.preferences.preferences.value
                app.repository.setDailyNotification(nextEnabled, nextTime, DevicePushProfile(
                    timezoneId = PushNotificationManager.timezoneId(),
                    uiLocale = current.uiLocale, translationLocale = current.translationLocale
                ))
                if (captured != currentLibrarySession()) return@launch
                app.settings.setDailyNotificationEnabled(nextEnabled)
                app.settings.setDailyNotificationTime(nextTime)
            } catch (error: CancellationException) { throw error }
            catch (_: Exception) { if (captured == currentLibrarySession()) status = "Could not save notification settings." }
            finally { if (captured == currentLibrarySession()) saving = false }
        }
    }
    val permissionLauncher = rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
        val captured = permissionOwner
        permissionOwner = null
        if (captured == null || captured != currentLibrarySession()) return@rememberLauncherForActivityResult
        if (granted) persist(captured, true, draftTime)
        else {
            draftEnabled = false
            status = "Notifications are not allowed in system settings."
        }
    }

    Column(Modifier.fillMaxSize().padding(horizontal = 20.dp).padding(bottom = 20.dp)) {
        Column(Modifier.weight(1f).verticalScroll(rememberScrollState()).padding(top = 8.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)) {
            if (owner == null) {
                Text(nativeText("Sign in to receive the daily hadith on this device."), style = ChromeType.body, color = colors.textSecondary)
                com.hadithly.app.core.theme.PrimaryAction(nativeText("Sign in"), onClick = onShowSignIn, modifier = Modifier.fillMaxWidth())
            } else {
                Column(Modifier.fillMaxWidth().insetPanel()) {
                    Row(Modifier.fillMaxWidth().heightIn(min = 56.dp)
                        .toggleable(draftEnabled, enabled = app.push.isConfigured && !saving, role = androidx.compose.ui.semantics.Role.Switch,
                            onValueChange = { next ->
                                view.performAppHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                                draftEnabled = next; status = null
                            }).testTag("settings.notificationsToggle").padding(horizontal = 16.dp, vertical = 6.dp),
                        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                        Icon(Icons.Filled.Notifications, null, tint = colors.textPrimary, modifier = Modifier.size(21.dp))
                        Text(stringResource(R.string.app_daily_hadith), style = ChromeType.body, color = colors.textPrimary, modifier = Modifier.weight(1f))
                        Switch(checked = draftEnabled, enabled = app.push.isConfigured && !saving,
                            onCheckedChange = null, colors = paletteSwitchColors())
                    }
                    if (draftEnabled && app.push.isConfigured) {
                        ProfileRowDivider()
                        ProfileNavigationRow(nativeText("Time"), Icons.Filled.AccessTime, "settings.notificationsTime",
                            draftTime) { if (!saving) showTimePicker = true }
                    }
                }
                if (!app.push.isConfigured) Text(stringResource(R.string.profile_notifications_unavailable), style = ChromeType.caption, color = colors.textSecondary)
                if (notificationSyncFailed) {
                    Text(nativeText("Could not save notification settings. Please try again."), style = ChromeType.caption, color = colors.textSecondary)
                    TextButton(onClick = { if (owner == currentLibrarySession()) app.session.retryOnboardingNotificationGrant() }) { Text(nativeText("Retry")) }
                }
                val stateLine = status ?: (pushState as? PushRegistrationState.Failed)?.message
                stateLine?.let { Text(runtimeNoticeText(it, "Could not register this device. Check your connection and try again."),
                    style = ChromeType.caption, color = colors.textSecondary) }
            }
        }
        if (owner != null) com.hadithly.app.core.theme.PrimaryAction(
            nativeText("Save"), modifier = Modifier.fillMaxWidth().testTag("settings.notificationsSave"),
            enabled = dirty && (!draftEnabled || app.push.isConfigured) && !saving && permissionOwner == null,
            busy = saving,
            onClick = {
                if (owner != currentLibrarySession()) return@PrimaryAction
                view.performAppHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                if (draftEnabled && Build.VERSION.SDK_INT >= 33 &&
                    ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                    permissionOwner = owner
                    permissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
                } else persist(owner, draftEnabled, draftTime)
            }
        )
    }

    if (showTimePicker) {
        val parts = draftTime.split(":").mapNotNull(String::toIntOrNull)
        val picker = rememberTimePickerState(initialHour = parts.getOrElse(0) { 8 }, initialMinute = parts.getOrElse(1) { 0 }, is24Hour = true)
        AlertDialog(
            onDismissRequest = { showTimePicker = false },
            confirmButton = { TextButton(onClick = {
                draftTime = String.format(java.util.Locale.ROOT, "%02d:%02d", picker.hour, picker.minute)
                showTimePicker = false
            }) { Text(nativeText("Done"), color = colors.accent) } },
            dismissButton = { TextButton(onClick = { showTimePicker = false }) { Text(nativeText("Cancel"), color = colors.textSecondary) } },
            text = { TimePicker(state = picker) }, containerColor = colors.surface,
        )
    }
}

// ── Subscription ───────────────────────────────────────────────────────────

private fun com.clerk.api.session.Session.planOwner(): LibrarySyncSession? {
    if (status != com.clerk.api.session.Session.SessionStatus.ACTIVE) return null
    return LibrarySyncSession(id, user?.id ?: return null)
}

internal data class SettingsPlan(
    val status: SubscriptionStatusResult? = null,
    val failed: Boolean = false
)

@Composable
internal fun observeSettingsPlan(session: LibrarySyncSession?, retry: Int = 0): SettingsPlan {
    val app = rememberApp()
    val auth by app.repository.authState.collectAsStateWithLifecycle()
    var plan by remember(session, retry) { mutableStateOf(SettingsPlan()) }
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    DisposableEffect(lifecycle, session, retry) {
        val observer = LifecycleEventObserver { _, event ->
            if (session == null || session != currentLibrarySession()) return@LifecycleEventObserver
            if (event == Lifecycle.Event.ON_RESUME) {
                val now = System.currentTimeMillis()
                plan = plan.copy(status = plan.status?.visibleTo(session.subject, now))
            }
        }
        lifecycle.addObserver(observer)
        onDispose { lifecycle.removeObserver(observer) }
    }
    LaunchedEffect(session, auth, retry) {
        if (session == null) return@LaunchedEffect
        try {
            val updates = app.repository.observeSubscriptionStatus().flowOn(Dispatchers.IO)
            updates.collectLatest { value ->
                if (session != currentLibrarySession()) return@collectLatest
                val status = value.visibleTo(session.subject, System.currentTimeMillis())
                plan = SettingsPlan(status, failed = status == null)
                val expiry = status?.entitlementExpiresAt?.toLong() ?: return@collectLatest
                delay((expiry - System.currentTimeMillis()).coerceAtLeast(0))
                if (session == currentLibrarySession()) {
                    plan = SettingsPlan(status.visibleTo(session.subject, expiry))
                }
            }
        } catch (error: CancellationException) {
            throw error
        } catch (_: Exception) {
            if (session == currentLibrarySession()) plan = SettingsPlan(failed = true)
        }
    }
    return plan
}

@Composable
private fun SubscriptionDestination() {
    val app = rememberApp()
    val colors = LocalHadithlyColors.current
    val uriHandler = LocalUriHandler.current
    val activeSession by Clerk.sessionFlow.collectAsStateWithLifecycle()
    val session = activeSession?.planOwner()
    val purchaseState by app.purchases.state.collectAsStateWithLifecycle()
    var retry by remember(session) { mutableStateOf(0) }
    var restoring by remember(session) { mutableStateOf(false) }
    val plan = observeSettingsPlan(session, retry)
    val status = plan.status

    ScrollColumn {
        CardColumn {
            if (session == null) {
                Text(
                    nativeText(
                        "Sign in to see your subscription. Purchases stay attached to your Hadithly account across devices."
                    ),
                    style = ChromeType.label,
                    color = colors.textSecondary
                )
            } else {
                if (!plan.failed && status == null) {
                    com.hadithly.app.core.theme.ContentSkeleton(com.hadithly.app.core.theme.SkeletonKind.Compact, label = "Loading subscription")
                } else if (plan.failed && status == null) {
                    Text(nativeText("Subscription details could not load"), color = colors.textSecondary)
                    TextButton(onClick = { retry += 1 }) {
                        Text(nativeText("Try again"), color = colors.interactive)
                    }
                } else {
                Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            nativeText(SettingsSubscription.displayName(status?.subscriptionTier)),
                            style = ChromeType.section,
                            color = colors.textPrimary,
                            modifier = Modifier.weight(1f)
                        )
                    if (status?.subscriptionTier == "pro") {
                            Text(
                                nativeText("Active"),
                                style = ChromeType.caption,
                                fontWeight = FontWeight.SemiBold,
                                color = colors.accent
                            )
                        }
                    }
                }
                Text(
                    androidx.compose.ui.res.stringResource(com.hadithly.app.R.string.q2_quota),
                    style = ChromeType.caption,
                    color = colors.textSecondary
                )
                TextButton(
                    enabled = !restoring,
                    onClick = {
                        if (session == currentLibrarySession()) {
                            restoring = true
                            app.purchases.restore {
                                if (session == currentLibrarySession()) {
                                    restoring = false
                                    retry += 1
                                }
                            }
                        }
                    },
                    modifier = Modifier.testTag("settings.subscription.restore"),
                ) { Text(nativeText(if (restoring) "Restoring…" else "la2.restore"), color = colors.textPrimary) }
                TextButton(onClick = { uriHandler.openUri(if (status?.store == "app_store") "https://apps.apple.com/account/subscriptions" else SettingsLinks.PLAY_SUBSCRIPTIONS) }) {
                    Text(nativeText("Manage subscription"), color = colors.textSecondary)
                }
                SettingsDisclosure(stringResource(R.string.profile_details), stringResource(R.string.q2_manage), inset = false)
                purchaseState.errorMessage?.let {
                    Text(
                        runtimeNoticeText(it),
                        style = ChromeType.caption,
                        color = colors.textSecondary
                    )
                }
            }
        }
    }
}

// ── Privacy & data (export + deletion) ─────────────────────────────────────

@Composable
internal fun PrivacyDataDestination(onShowSignIn: () -> Unit) {
    val app = rememberApp()
    val colors = LocalHadithlyColors.current
    val uriHandler = LocalUriHandler.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val activeSession = Clerk.sessionFlow.collectAsStateWithLifecycle().value
    val signedIn = activeSession?.status == com.clerk.api.session.Session.SessionStatus.ACTIVE
    val owner = activeSession?.planOwner()?.takeIf { it == currentLibrarySession() }
    var deletingAccount by remember(owner) { mutableStateOf(false) }
    var showExportConfirm by remember { mutableStateOf(false) }
    var exportScope by remember { mutableStateOf<LibraryWriteContext?>(null) }
    var exporting by remember { mutableStateOf(false) }
    var exportNotice by remember { mutableStateOf<String?>(null) }

    val activity = LocalGuestReadingActivity.current
    val clerkReady by Clerk.isInitialized.collectAsStateWithLifecycle()
    val guest = clerkReady && activeSession == null && Clerk.user == null && currentLibrarySession() == null
    val readingScopeValid = if (owner != null) activity?.ownsVerifiedSession(owner) == true
        else guest && activity?.ownsVerifiedGuest() == true
    var showReadingPrivacy by remember(owner, guest, readingScopeValid) { mutableStateOf(false) }

    LaunchedEffect(activeSession?.id, activeSession?.user?.id) {
        exportScope = null; exportNotice = null; showExportConfirm = false
    }

    val saveDocument =
        rememberLauncherForActivityResult(
            ActivityResultContracts.CreateDocument("application/json")
        ) { uri ->
        val captured = exportScope
        exportScope = null
        if (uri == null || captured == null) {
            if (uri != null) app.appScope.launch { SettingsExport.removeFailedDocument(context.contentResolver, uri) }
            exporting = false
            return@rememberLauncherForActivityResult
        }
        scope.launch {
            var completed = false
            try {
                val capability = app.librarySync.capability(captured)
                val payload = app.repository.exportUserData(capability)
                if (payload == null) {
                    exportNotice = "Export is unavailable right now."
                    return@launch
                }
                app.librarySync.capability(captured)
                val prepared = app.librarySync.preparePortableExport(payload, captured, SettingsExport.fileName())
                try {
                    val output = context.contentResolver.openOutputStream(uri) ?: error("Export is unavailable right now.")
                    output.use { app.librarySync.copyPreparedExport(prepared, it) }
                } finally { app.librarySync.discardPreparedExport(prepared) }
                val savedCount = (payload["savedItems"] as? kotlinx.serialization.json.JsonArray)?.size ?: 0
                val progressCount = (payload["readingProgress"] as? kotlinx.serialization.json.JsonArray)?.size ?: 0
                completed = true
                exportNotice = "Export saved: $savedCount saved items, $progressCount reading positions."
            } catch (cancelled: kotlinx.coroutines.CancellationException) { throw cancelled }
            catch (_: Exception) {
                exportNotice = "Export failed. Please try again."
            } finally {
                if (!completed) SettingsExport.removeFailedDocument(context.contentResolver, uri)
                exporting = false
            }
        }
    }

    ScrollColumn {
        SettingsDisclosure(stringResource(R.string.la2_usage), nativeText(
            "Share basic app statistics to help improve Hadithly. Your reading text, notes and account details are never included. Turning this off clears pending statistics."), tag = "settings.privacy.analytics")
        SettingsDisclosure(stringResource(R.string.diagnostics_consent), nativeText(
            "Crash reports help us fix problems. They never include your reading text, notes or account details. Turning this off clears pending reports on this device."), tag = "settings.privacy.crash")
        if (readingScopeValid && activity != null) CardColumn {
            TextButton(onClick = { activity.refresh(); showReadingPrivacy = true },
                modifier = Modifier.fillMaxWidth().testTag("settings.privacy.reading")) {
                Text(stringResource(R.string.activity_track), color = colors.textPrimary)
            }
        }
        CardColumn {
            Text(nativeText("Your data"), style = ChromeType.section, color = colors.textPrimary)
            if (signedIn) {
                Text(
                    nativeText(
                        "Download your profile, settings, saved items, folders, reading progress and contributions. Guest data stays on this device."
                    ),
                    style = ChromeType.label,
                    color = colors.textSecondary
                )
                Button(
                    enabled = !exporting && !deletingAccount,
                    onClick = {
                        try {
                            exportScope = app.librarySync.captureWriteContext()
                            showExportConfirm = true
                        } catch (_: Exception) { exportNotice = "Export failed. Please try again." }
                    },
                    shape = ChromeShapes.control,
                    colors = ButtonDefaults.buttonColors(containerColor = colors.surfaceElevated, contentColor = colors.textPrimary),
                    modifier = Modifier.fillMaxWidth().testTag("settings.export"),
                ) { Text(nativeText(if (exporting) "Preparing…" else "Export my data"), fontWeight = FontWeight.SemiBold) }
                exportNotice?.let {
                    Text(
                        runtimeNoticeText(it),
                        style = ChromeType.caption,
                        color = colors.textSecondary
                    )
                }
            } else {
                Text(
                    nativeText(
                        "Sign in to export your synced data. Guest data never leaves this device."
                    ),
                    style = ChromeType.label,
                    color = colors.textSecondary
                )
                Button(
                    onClick = onShowSignIn,
                    shape = ChromeShapes.control,
                    colors = ButtonDefaults.buttonColors(containerColor = colors.interactive, contentColor = colors.onInteractive),
                    modifier = Modifier.fillMaxWidth().testTag("settings.signin"),
                ) { Text(nativeText("Sign in"), fontWeight = FontWeight.SemiBold) }
            }
        }
        owner?.let { account ->
            AccountDeletionSection(account, exporting || showExportConfirm, deletingAccount) { deletingAccount = it }
        }
        CardColumn {
            PolicyRow(title = "Privacy Policy", onClick = { uriHandler.openUri(SettingsLinks.PRIVACY) })
            PolicyRow(title = "Terms of Use", onClick = { uriHandler.openUri(SettingsLinks.TERMS) })
            PolicyRow(
                title = "How deletion works",
                onClick = { uriHandler.openUri(SettingsLinks.DELETE_ACCOUNT_INFO) },
                modifier = Modifier.testTag("settings.deletionInfo"),
            )
        }
    }

    if (showReadingPrivacy && activity != null && readingScopeValid) ReadingActivitySheet(
        progress = activity.progress, storageUnavailable = activity.storageUnavailable,
        optOutPending = activity.optOutPending, resetPending = activity.resetPending,
        onTracking = activity::setTracking, onReset = activity::reset, onDismiss = { showReadingPrivacy = false },
        account = activity.isAccount, privacyOnly = true,
    )

    if (showExportConfirm) {
        AlertDialog(
            onDismissRequest = { if (!exporting) showExportConfirm = false },
            title = { Text(nativeText("Export your data?")) },
            text = { Text(nativeText("The file contains only your portable data. You must be signed in; an expired session signs you in again first.")) },
            confirmButton = {
                TextButton(
                    onClick = {
                        showExportConfirm = false
                        try {
                            val captured = exportScope ?: throw com.hadithly.app.core.data.LibrarySyncFailure.SessionChanged
                            app.librarySync.capability(captured)
                            exporting = true
                            saveDocument.launch(SettingsExport.fileName())
                        } catch (_: Exception) {
                            exportNotice = "Export failed. Please try again."
                        }
                    },
                ) { Text(nativeText("Choose location")) }
            },
            dismissButton = {
                TextButton(onClick = { showExportConfirm = false }) { Text(nativeText("Cancel"), color = colors.textSecondary) }
            },
            containerColor = colors.surface,
        )
    }
}

@Composable
private fun AccountDeletionSection(
    owner: LibrarySyncSession,
    busy: Boolean,
    deleting: Boolean,
    compact: Boolean = false,
    onDeletingChange: (Boolean) -> Unit
) {
    val app = rememberApp()
    val colors = LocalHadithlyColors.current
    val scope = rememberCoroutineScope()
    var pending by remember(owner) { mutableStateOf<LibrarySyncSession?>(null) }
    var error by remember(owner) { mutableStateOf<String?>(null) }
    val deleteControl: @Composable () -> Unit = {
        TextButton(enabled = !busy && !deleting,
            onClick = { pending = currentLibrarySession()?.takeIf { it == owner } },
            modifier = Modifier.fillMaxWidth().testTag("settings.deleteAccount")) {
            Text(nativeText(if (deleting) "Deleting…" else "Delete account"), color = SemanticInk.error.on(colors.surface))
        }
    }
    if (compact) deleteControl() else CardColumn {
        deleteControl()
        AccountDeletionWarning(style = ChromeType.caption, color = colors.textSecondary)
    }
    if (pending != null || deleting) {
        AccountDeletionConfirmation(
            deleting = deleting,
            onDismiss = { pending = null },
            onDelete = confirmDeletion@{
                val captured = pending ?: return@confirmDeletion
                pending = null
                if (busy || deleting || currentLibrarySession() != captured) return@confirmDeletion
                onDeletingChange(true)
                scope.launch {
                    try {
                        app.session.deleteAccount(captured).onFailure {
                            if (currentLibrarySession() ==
                                captured
                            ) {
                                error = it.message ?: "Please try again."
                            }
                        }
                    } finally {
                        onDeletingChange(false)
                    }
                }
            },
        )
    }
    error?.let { message ->
        AlertDialog(
            onDismissRequest = { error = null },
            title = { Text(nativeText("Account deletion failed")) },
            text = { Text(runtimeNoticeText(message)) },
            confirmButton = { TextButton(onClick = { error = null }) { Text(nativeText("OK")) } },
            containerColor = colors.surface
        )
    }
}

@Composable
internal fun AccountDeletionWarning(
    style: androidx.compose.ui.text.TextStyle = androidx.compose.material3.LocalTextStyle.current,
    color: Color = Color.Unspecified,
) {
    Text(
        nativeText(SettingsDeletionCopy.SUBSCRIPTION_WARNING),
        style = style,
        color = color,
        modifier = Modifier.testTag("settings.deletionSubscriptionWarning")
    )
}

@Composable
internal fun AccountDeletionConfirmation(deleting: Boolean, onDismiss: () -> Unit, onDelete: () -> Unit) {
    val colors = LocalHadithlyColors.current
    SettingsAccountConfirmSheet(
        title = nativeText(SettingsDeletionCopy.TITLE),
        titleTag = "settings.deletionTitle",
        icon = Icons.Filled.DeleteOutline,
        busy = deleting,
        destructive = true,
        action = nativeText("Delete account and data"),
        confirmTag = "settings.confirmDeletion",
        cancelTag = "settings.cancelDeletion",
        onDismiss = onDismiss,
        onConfirm = onDelete,
        message = {
            Column(Modifier.testTag("settings.deletionDialogText"), verticalArrangement = Arrangement.spacedBy(Spacing.md)) {
                Text(nativeText(SettingsDeletionCopy.MESSAGE), modifier = Modifier.testTag("settings.deletionMessage"),
                    style = ChromeType.body, color = colors.textSecondary)
                AccountDeletionWarning(style = ChromeType.body, color = colors.textSecondary)
            }
        }
    )
}

@Composable
private fun SettingsAccountConfirmSheet(
    title: String, icon: ImageVector, busy: Boolean, action: String,
    onDismiss: () -> Unit, onConfirm: () -> Unit,
    message: @Composable () -> Unit,
    destructive: Boolean = false,
    titleTag: String = "settings.signoutTitle",
    confirmTag: String = "settings.confirmSignout",
    cancelTag: String = "settings.cancelSignout",
) {
    val colors = LocalHadithlyColors.current
    val view = LocalView.current
    val maxMessageHeight = (LocalConfiguration.current.screenHeightDp * .40f).dp
    ModalBottomSheet(onDismissRequest = { if (!busy) onDismiss() }, dragHandle = null,
        containerColor = rememberReaderSheetSurface(),
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true,
            confirmValueChange = { !busy || it != SheetValue.Hidden })) {
        BackHandler(enabled = busy) {}
        Column(Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Box(Modifier.size(42.dp).wadiGlass(CircleShape, strength = .74f), contentAlignment = Alignment.Center) {
                    Icon(icon, null, tint = if (destructive) colors.destructive else colors.textPrimary, modifier = Modifier.size(22.dp))
                }
                Spacer(Modifier.weight(1f))
                IconButton(onClick = onDismiss, enabled = !busy, modifier = Modifier.size(44.dp)) {
                    Icon(Icons.Filled.Close, nativeText("Close"), tint = colors.textPrimary)
                }
            }
            Text(title, style = ChromeType.title.copy(fontWeight = FontWeight.Bold), color = colors.textPrimary,
                modifier = Modifier.testTag(titleTag))
            Column(Modifier.fillMaxWidth().heightIn(max = maxMessageHeight).verticalScroll(rememberScrollState())) {
                message()
            }
            Button(onClick = {
                view.performAppHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                onConfirm()
            }, enabled = !busy, shape = CircleShape,
                modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp).testTag(confirmTag),
                colors = ButtonDefaults.buttonColors(containerColor = if (destructive) Color(0xFFB91C1C) else colors.interactive,
                    contentColor = if (destructive) Color.White else colors.onInteractive)) { Text(action, fontWeight = FontWeight.SemiBold) }
            Button(onClick = onDismiss, enabled = !busy, shape = CircleShape,
                colors = ButtonDefaults.buttonColors(containerColor = colors.surfaceElevated, contentColor = colors.textPrimary),
                modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp).testTag(cancelTag)) { Text(nativeText("Cancel")) }
        }
    }
}

@Composable
private fun PolicyRow(title: String, onClick: () -> Unit, modifier: Modifier = Modifier) {
    val colors = LocalHadithlyColors.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = modifier.fillMaxWidth().heightIn(
            min = 48.dp
        ).clickable(onClick = onClick).padding(vertical = Spacing.sm)
    ) {
        Text(
            nativeText(title),
            style = ChromeType.label,
            color = colors.textPrimary,
            modifier = Modifier.weight(1f)
        )
        Icon(Icons.AutoMirrored.Filled.OpenInNew, null, tint = colors.textSecondary, modifier = Modifier.size(16.dp))
    }
}

// ── Help & support / About ─────────────────────────────────────────────────

@Composable
internal fun HelpSupportDestination() {
    val uriHandler = LocalUriHandler.current
    val context = LocalContext.current
    fun contact(subject: String, body: String? = null) {
        val uri = android.net.Uri.parse("mailto:${SettingsLinks.SUPPORT_EMAIL}").buildUpon()
            .appendQueryParameter("subject", subject).apply { body?.let { appendQueryParameter("body", it) } }.build()
        runCatching { context.startActivity(Intent(Intent.ACTION_SENDTO, uri).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
    }
    val translationHint = nativeText("Include the collection and hadith number.")
    ScrollColumn {
        Column(Modifier.fillMaxWidth().insetPanel()) {
            ProfileNavigationRow(nativeText("FAQ & guides"), Icons.AutoMirrored.Filled.Help, "settings.help.faq") { uriHandler.openUri(SettingsLinks.SUPPORT) }
            ProfileRowDivider()
            ProfileNavigationRow(nativeText("Contact support"), Icons.Filled.Mail, "settings.help.contact") { contact("Hadithly support") }
            ProfileRowDivider()
            ProfileNavigationRow(nativeText("Report a translation issue"), Icons.Filled.Translate, "settings.help.translation") { contact("Translation issue", translationHint) }
            ProfileRowDivider()
            ProfileNavigationRow(stringResource(R.string.profile_share_friends), Icons.Filled.Share, "settings.help.share", external = true) {
                val send = Intent(Intent.ACTION_SEND).apply {
                    type = "text/plain"
                    putExtra(Intent.EXTRA_TEXT, SettingsLinks.shareMessage(context))
                }
                runCatching { context.startActivity(Intent.createChooser(send, null).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)) }
            }
        }
    }
}

@Composable
private fun AboutLegalDestination(onAcknowledgements: () -> Unit) {
    val colors = LocalHadithlyColors.current
    val uriHandler = LocalUriHandler.current
    val context = LocalContext.current
    val icon = remember(context) {
        runCatching { context.getDrawable(LauncherIconController(context).current()?.iconResource ?: R.mipmap.ic_launcher)
            ?.toBitmap(256, 256)?.asImageBitmap() }.getOrNull()
    }
    ScrollColumn {
        Column(Modifier.fillMaxWidth().padding(vertical = 30.dp), horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(12.dp)) {
            if (icon != null) Image(icon, null, Modifier.size(108.dp).clip(RoundedCornerShape(25.dp)))
            HadithlyWordmark(color = colors.textPrimary, modifier = Modifier.width(128.dp))
            Text("${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})", style = ChromeType.caption, color = colors.textSecondary)
        }
        Column(Modifier.fillMaxWidth().insetPanel()) {
            ProfileNavigationRow(nativeText("Terms of Use"), Icons.Filled.Description, "settings.about.terms") { uriHandler.openUri(SettingsLinks.TERMS) }
            ProfileRowDivider()
            ProfileNavigationRow(nativeText("Privacy Policy"), Icons.Filled.Lock, "settings.about.privacy") { uriHandler.openUri(SettingsLinks.PRIVACY) }
            ProfileRowDivider()
            ProfileNavigationRow(stringResource(R.string.profile_acknowledgements), Icons.Filled.Info, "settings.about.acknowledgements", onClick = onAcknowledgements)
        }
    }
}

@Composable
private fun AcknowledgementsDestination() {
    val colors = LocalHadithlyColors.current
    val uriHandler = LocalUriHandler.current
    ScrollColumn {
        CardColumn {
            Text("Ambiment", style = ChromeType.section, color = colors.textPrimary)
            Text("Kevin MacLeod", style = ChromeType.label, color = colors.textSecondary)
            PolicyRow("CC BY 4.0", { uriHandler.openUri("https://creativecommons.org/licenses/by/4.0/") })
        }
        CardColumn {
            Text("Samsung S26 Ultra – Sagar Modi (@modis1761)", style = ChromeType.section, color = colors.textPrimary)
            Text(stringResource(R.string.profile_model_modified), style = ChromeType.label, color = colors.textSecondary)
            PolicyRow("CC BY 4.0", { uriHandler.openUri("https://creativecommons.org/licenses/by/4.0/") })
        }
        CardColumn {
            Text("Sora, Literata, Noto Sans, Noto Naskh Arabic, Amiri, Scheherazade New", style = ChromeType.label, color = colors.textPrimary)
            PolicyRow("SIL OFL 1.1", { uriHandler.openUri("https://openfontlicense.org/") })
        }
        CardColumn {
            Text("MaterialGlass – Rikin Marfatia", style = ChromeType.label, color = colors.textPrimary)
            PolicyRow("MIT", { uriHandler.openUri("https://opensource.org/license/mit") })
        }
        CardColumn {
            PolicyRow(stringResource(R.string.profile_acknowledgements), { uriHandler.openUri("https://hadithly.app/credits/") })
        }
    }
}

// ── Shared layout ──────────────────────────────────────────────────────────

@Composable
private fun SettingsDisclosure(title: String, detail: String, inset: Boolean = true, tag: String = "settings.disclosure") {
    val colors = LocalHadithlyColors.current
    var expanded by remember { mutableStateOf(false) }
    Column(Modifier.fillMaxWidth().then(if (inset) Modifier.insetPanel().padding(horizontal = 16.dp) else Modifier)) {
        Row(Modifier.fillMaxWidth().heightIn(min = 48.dp).clickable { expanded = !expanded }.testTag(tag),
            verticalAlignment = Alignment.CenterVertically) {
            Text(title, style = ChromeType.label, color = colors.textPrimary, modifier = Modifier.weight(1f))
            Icon(if (expanded) Icons.Filled.ExpandLess else Icons.Filled.ExpandMore, null, tint = colors.textSecondary)
        }
        if (expanded) Text(detail, style = ChromeType.label, color = colors.textSecondary,
            modifier = Modifier.padding(bottom = 14.dp))
    }
}

@Composable
private fun ScrollColumn(
    scrollState: ScrollState = rememberScrollState(),
    content: @Composable androidx.compose.foundation.layout.ColumnScope.() -> Unit
) {
    val colors = LocalHadithlyColors.current
    Column(
        verticalArrangement = Arrangement.spacedBy(Spacing.md),
        modifier = Modifier.fillMaxSize()
            .verticalScroll(scrollState)
            .padding(horizontal = 20.dp).padding(top = 6.dp, bottom = 28.dp),
        content = content,
    )
}

@Composable
private fun CardColumn(content: @Composable androidx.compose.foundation.layout.ColumnScope.() -> Unit) {
    val colors = LocalHadithlyColors.current
    Column(
        verticalArrangement = Arrangement.spacedBy(Spacing.md),
        modifier = Modifier.fillMaxWidth().insetPanel().padding(horizontal = 16.dp, vertical = 14.dp),
        content = content,
    )
}

@Composable
internal fun SettingsSingleChoiceRow(
    label: String,
    selected: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    flag: String? = null,
) {
    val colors = LocalHadithlyColors.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = modifier
            .fillMaxWidth()
            .heightIn(min = 48.dp)
            .selectable(selected = selected, onClick = onClick, role = androidx.compose.ui.semantics.Role.RadioButton)
            .padding(horizontal = Spacing.xs)
    ) {
        androidx.compose.material3.RadioButton(
            selected = selected,
            onClick = null,
            colors = androidx.compose.material3.RadioButtonDefaults.colors(
                selectedColor = colors.interactive,
                unselectedColor = colors.textSecondary,
            ),
        )
        if (flag != null) {
            Text(
                flag,
                style = androidx.compose.material3.MaterialTheme.typography.headlineSmall,
                modifier = Modifier.padding(start = Spacing.sm).clearAndSetSemantics {
                }
            )
        }
        Text(
            label,
            style = ChromeType.label,
            color = colors.textPrimary,
            modifier = Modifier.weight(1f).padding(start = Spacing.sm)
        )
    }
}

@Composable
internal fun SettingsDestination.localizedTitle(): String = stringResource(when (this) {
    SettingsDestination.ACTIVITY -> R.string.activity_activity
    SettingsDestination.APPEARANCE -> R.string.settings_appearance
    SettingsDestination.APP_LANGUAGE -> R.string.settings_app_language
    SettingsDestination.HADITH_TRANSLATION -> R.string.settings_hadith_translation
    SettingsDestination.READING_AND_TYPE -> R.string.settings_reading_type
    SettingsDestination.ACCESSIBILITY -> R.string.profile_accessibility
    SettingsDestination.OFFLINE_STORAGE -> R.string.settings_offline_storage
    SettingsDestination.NOTIFICATIONS -> R.string.settings_notifications
    SettingsDestination.SUBSCRIPTION -> R.string.settings_subscription
    SettingsDestination.PRIVACY_AND_DATA -> R.string.settings_privacy_data
    SettingsDestination.HELP_AND_SUPPORT -> R.string.settings_help_support
    SettingsDestination.ABOUT_AND_LEGAL -> R.string.settings_about_legal
})

@Composable
internal fun ProfileStatusNotice(source: String) {
    Text(
        nativeText(source),
        style = ChromeType.caption,
        color = LocalHadithlyColors.current.textSecondary,
        modifier = Modifier.testTag("settings.profile.notice"))
}

internal enum class ProfileNotice(val source: String) {
    NAME_SAVED("Name saved."),
    NAME_FAILED("Could not save your name. Please try again."),
    TOO_SHORT("Usernames need at least 3 characters."),
    USERNAME_SAVED("Username saved."),
    UNAVAILABLE("That username is not available."),
    RETRY("This action could not be completed. Please try again.");
}

internal fun profileUsernameFailure(failure: ClerkResult.Failure<ClerkErrorResponse>?): ProfileNotice =
    when (failure?.error?.errors?.firstOrNull()?.code) {
        "form_username_in_use", "form_identifier_exists" -> ProfileNotice.UNAVAILABLE
        else -> ProfileNotice.RETRY
    }

internal val offlineCopyKeys = listOf(
    "Temporary cache cleared.",
    "Deleted the %@ files. Your saved items and positions stay.",
    "Not downloaded",
    "Waiting to download…",
    "Downloading… %lld%%",
    "Paused — resumes where it stopped.",
    "Checking the file…",
    "Downloaded",
    "update available",
    "translation outdated",
    "%@ translation available",
    "Needs Hadithly %@ or newer.",
    "You're offline. Showing your downloaded content.",
    "Could not check for updates. Your downloads keep working offline.",
    "Pick a translation language first.",
    "No offline file is published for this collection yet.",
    "Update Hadithly to download this collection.",
    "The server offers an older file than your installed copy. Your copy stays active.",
    "Not enough storage: need %@, %@ free.",
    "You're offline. Reconnect and retry — your installed copy still works.",
    "Could not reach the server. Try again when you are online.",
    "The download link is invalid. Try again.",
    "The download was interrupted. Your installed copy still works.",
    "The new file is missing %lld of your saved hadiths. Your copy stays active.",
    "The file failed its checksum. Your installed copy still works.",
    "This file needs a newer Hadithly. Update the app and try again.",
    "This translation does not match the installed Arabic file.",
    "This file's license could not be verified.",
    "This file failed validation. Your installed copy still works.",
    "Download failed.",
    "Wi-Fi only"
)

internal fun android.content.res.Resources.offlineNoticeText(source: String): String {
    if (source in offlineCopyKeys && "%@" !in source && "%lld" !in source) return nativeText(source)
    if (source.startsWith("Could not check for updates (") && source.endsWith("). Your downloads keep working offline.")) return nativeText("Could not check for updates. Your downloads keep working offline.")
    Regex("""^Not enough storage: need ([0-9.]+ [A-Z]+), ([0-9.]+ [A-Z]+) free\.$""").matchEntire(source)?.let {
        return nativeText("Not enough storage: need %@, %@ free.", it.groupValues[1], it.groupValues[2])
    }
    Regex("""^The new file is missing ([0-9]+) of your saved hadiths\. Your copy stays active\.$""").matchEntire(source)?.groupValues?.get(1)?.toLongOrNull()?.let {
        return nativeText("The new file is missing %lld of your saved hadiths. Your copy stays active.", it)
    }
    return nativeText("Download failed.")
}

@Composable
internal fun OfflineStatusNotice(source: String) {
    Text(
        androidx.compose.ui.platform.LocalResources.current.offlineNoticeText(source),
        style = ChromeType.caption,
        color = LocalHadithlyColors.current.textSecondary,
        modifier = Modifier.testTag("settings.offline.notice"))
}

@Composable
internal fun settingsAccountLabel(name: String?): String = name ?: nativeText("Account")

@Composable
internal fun SettingsGroupHeader(source: String) {
    Text(
        nativeText(source),
        style = ChromeType.caption,
        fontWeight = FontWeight.Medium,
        color = LocalHadithlyColors.current.textSecondary,
        modifier = Modifier.padding(start = 4.dp, top = 4.dp, bottom = 7.dp).testTag("settings.group.header")
    )
}

@Composable
internal fun SettingsSyncNotice() {
    Text(
        nativeText("Saved items could not load"),
        style = ChromeType.caption,
        color = LocalHadithlyColors.current.textSecondary,
        modifier = Modifier.testTag("settings.sync.notice")
    )
}
