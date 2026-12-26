@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package com.hadithly.app.features.settings

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings as SystemSettings
import android.view.HapticFeedbackConstants
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Image
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.ExitToApp
import androidx.compose.material.icons.automirrored.filled.Help
import androidx.compose.material.icons.automirrored.filled.Label
import androidx.compose.material.icons.automirrored.filled.MenuBook
import androidx.compose.material.icons.automirrored.filled.NavigateNext
import androidx.compose.material.icons.automirrored.filled.OpenInNew
import androidx.compose.material.icons.filled.AccessTime
import androidx.compose.material.icons.filled.AccessibilityNew
import androidx.compose.material.icons.filled.BarChart
import androidx.compose.material.icons.filled.BugReport
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.DeleteOutline
import androidx.compose.material.icons.filled.Description
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.ExpandLess
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material.icons.filled.Feedback
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.Language
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.Mail
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material.icons.filled.Palette
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Restore
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.filled.Shield
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.Sync
import androidx.compose.material.icons.filled.TextFields
import androidx.compose.material.icons.filled.Translate
import androidx.compose.material.icons.filled.Vibration
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.SheetValue
import androidx.compose.material3.Slider
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TimePicker
import androidx.compose.material3.rememberModalBottomSheetState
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
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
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
import com.hadithly.app.R
import com.hadithly.app.core.data.Collections
import com.hadithly.app.core.data.LibrarySyncFailure
import com.hadithly.app.core.data.LibrarySyncSession
import com.hadithly.app.core.data.LibraryWriteContext
import com.hadithly.app.core.data.SubscriptionStatusResult
import com.hadithly.app.core.data.SupportedLanguages
import com.hadithly.app.core.data.containsExportKey
import com.hadithly.app.core.offline.LayeredTranslationOption
import com.hadithly.app.core.offline.OfflineCollectionStatus
import com.hadithly.app.core.offline.OfflineEnqueueResult
import com.hadithly.app.core.offline.OfflineModels
import com.hadithly.app.core.offline.OfflineStore
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.preferences.ReadingDirection
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.preferences.runtimeNoticeText
import com.hadithly.app.core.push.DevicePushProfile
import com.hadithly.app.core.push.PushNotificationManager
import com.hadithly.app.core.push.PushRegistrationState
import com.hadithly.app.core.session.currentLibrarySession
import com.hadithly.app.core.settings.GoalReminderPreferences
import com.hadithly.app.core.settings.performAppHapticFeedback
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
import com.hadithly.app.core.theme.dashboardCardTint
import com.hadithly.app.core.theme.insetPanel
import com.hadithly.app.core.theme.paletteSwitchColors
import com.hadithly.app.core.theme.rememberMotionAllowed
import com.hadithly.app.core.theme.rememberReaderSheetSurface
import com.hadithly.app.core.theme.rememberStrongGlassContrast
import com.hadithly.app.core.theme.settingsTopScrollEdge
import com.hadithly.app.core.theme.wadiGlass
import com.hadithly.app.features.activity.LocalGuestReadingActivity
import com.hadithly.app.features.activity.ReadingActivitySheet
import com.hadithly.app.features.activity.ReadingTrendPreview
import com.hadithly.app.features.activity.localReadingTrendPreviewAllowed
import com.hadithly.app.features.activity.rememberReadingTrendPreview
import com.hadithly.app.features.auth.ConnectedAuthProviderMarks
import com.hadithly.app.features.library.CollectionCover
import com.hadithly.app.features.library.LibraryEdition
import com.hadithly.app.features.library.LibraryEditionSource
import com.hadithly.app.features.library.LibraryWorkCard
import com.hadithly.app.features.library.libraryWorkCards
import com.hadithly.app.features.library.readerCatalogRows
import com.hadithly.app.features.main.HomePlusOffer
import com.hadithly.app.features.main.rememberApp
import com.hadithly.app.features.onboarding.PreviewLanguagePolicy
import com.hadithly.app.features.onboarding.PreviewOnboardingCopy
import com.hadithly.app.features.onboarding.SceneryPicker
import com.hadithly.app.features.onboarding.SearchableLanguages
import com.hadithly.app.features.purchases.QuotaPaywallSheet
import com.hadithly.app.feedbackSettingsAccess
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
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
    var offerOwner by remember { mutableStateOf<LibrarySyncSession?>(null) }
    val rootScrollState = rememberScrollState()
    val motion = rememberMotionAllowed()
    val hapticView = LocalView.current
    BackHandler(enabled = route != null || onClose != null) {
        hapticView.performAppHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
        if (route != null) route = null else onClose?.invoke()
    }
    AnimatedContent(targetState = route, transitionSpec = {
        if (!motion) {
            fadeIn(tween(0)) togetherWith fadeOut(tween(0))
        } else {
            val direction = if (targetState == null) -1 else 1
            (
                fadeIn(tween(180)) + slideInHorizontally(tween(250)) {
                    direction * it / 9
                }
                ) togetherWith
                (fadeOut(tween(140)) + slideOutHorizontally(tween(250)) { -direction * it / 12 })
        }
    }, label = "settings navigation") { destination ->
        if (destination == null) {
            SettingsRoot(rootScrollState, { next ->
                if (next == SettingsDestination.SUBSCRIPTION) {
                    val owner = currentLibrarySession()
                    if (owner != null) offerOwner = owner else onShowSignIn()
                } else {
                    route = next
                }
            }, onShowSignIn, onClose)
        } else {
            SettingsDestinationScreen(destination, { route = null }, onShowSignIn)
        }
    }
    offerOwner?.let { owner ->
        HomePlusOffer(owner, onDismiss = { offerOwner = null }, onManage = {
            offerOwner = null
            if (owner == currentLibrarySession()) route = SettingsDestination.SUBSCRIPTION
        })
    }
}

@Composable
internal fun SettingsDestinationScreen(
    destination: SettingsDestination,
    onBack: () -> Unit,
    onShowSignIn: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    var acknowledgements by remember(destination) { mutableStateOf(false) }
    val hapticView = LocalView.current
    val back = {
        hapticView.performAppHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
        if (acknowledgements) acknowledgements = false else onBack()
    }
    BackHandler(enabled = acknowledgements) { back() }
    Column(Modifier.fillMaxSize().background(colors.background)) {
        IconButton(
            onClick = back,
            modifier = Modifier.padding(
                start = 8.dp
            ).size(
                44.dp
            ).wadiGlass(CircleShape, strength = .74f).testTag("settings.destination.back")
        ) {
            Icon(
                Icons.AutoMirrored.Filled.ArrowBack,
                contentDescription = nativeText("Back"),
                tint = colors.textPrimary
            )
        }
        when (destination) {
            SettingsDestination.ACTIVITY -> Unit
            SettingsDestination.APPEARANCE -> AppearanceDestination()
            SettingsDestination.APP_LANGUAGE -> AppLanguageDestination()
            SettingsDestination.HADITH_TRANSLATION -> TranslationLanguageDestination()
            SettingsDestination.READING_AND_TYPE -> ReadingTypeDestination()
            SettingsDestination.ACCESSIBILITY -> AccessibilityDestination()
            SettingsDestination.OFFLINE_STORAGE -> OfflineStorageDestination()
            SettingsDestination.NOTIFICATIONS -> NotificationDestination(onShowSignIn)
            SettingsDestination.SUBSCRIPTION -> SubscriptionDestination(onBack = back)
            SettingsDestination.PRIVACY_AND_DATA -> PrivacyDataDestination(onShowSignIn)
            SettingsDestination.HELP_AND_SUPPORT -> HelpSupportDestination()
            SettingsDestination.ABOUT_AND_LEGAL -> if (acknowledgements) {
                AcknowledgementsDestination()
            } else {
                AboutLegalDestination {
                    acknowledgements =
                        true
                }
            }
        }
    }
}

@Composable
private fun SettingsRoot(
    scrollState: ScrollState,
    onOpen: (SettingsDestination) -> Unit,
    onShowSignIn: () -> Unit,
    onClose: (() -> Unit)? = null
) {
    val app = rememberApp()
    val colors = LocalHadithlyColors.current
    val context = LocalContext.current
    val preferences by app.preferences.preferences.collectAsStateWithLifecycle()
    val activeSession by Clerk.sessionFlow.collectAsStateWithLifecycle()
    val owner = activeSession?.planOwner()?.takeIf { it == currentLibrarySession() }
    val notificationsOn by app.settings.dailyNotificationEnabled.collectAsStateWithLifecycle()
    val notificationTime by app.settings.dailyNotificationTime.collectAsStateWithLifecycle()
    val goalReminder by app.settings.goalReminder.collectAsStateWithLifecycle()
    val showTabLabels by app.settings.showTabLabels.collectAsStateWithLifecycle()
    val hapticsEnabled by app.settings.hapticsEnabled.collectAsStateWithLifecycle()
    val usageSharing by app.analytics.sharingPreference.collectAsStateWithLifecycle()
    var crashConsent by remember {
        mutableStateOf(com.hadithly.app.core.diagnostics.CrashReporting.hasConsent)
    }
    var confirmsSavedRemoval by remember { mutableStateOf(app.savedSafety.confirmsRemoval) }
    val accessIntent = remember { Intent(SystemSettings.ACTION_ACCESSIBILITY_SETTINGS) }
    val canOpenAccess = remember(context) {
        accessIntent.resolveActivity(context.packageManager) !=
            null
    }
    Column(Modifier.fillMaxSize().background(colors.background)) {
        if (onClose != null) {
            val hapticView = LocalView.current
            IconButton(
                onClick = {
                    hapticView.performAppHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
                    onClose()
                },
                modifier = Modifier.padding(start = 8.dp).size(44.dp)
                    .wadiGlass(CircleShape, strength = .74f).testTag("profile.settings.back")
            ) {
                Icon(
                    Icons.AutoMirrored.Filled.ArrowBack,
                    nativeText("Back"),
                    tint = colors.textPrimary
                )
            }
        }
        Column(
            Modifier.weight(1f).fillMaxWidth().settingsTopScrollEdge {
                scrollState.value.toFloat()
            }.verticalScroll(
                scrollState
            ).testTag("settings.pageScroll").padding(horizontal = 20.dp).padding(bottom = 28.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp)
        ) {
            SettingsPageHeading(stringResource(R.string.app_settings))
            SettingsGroup(
                stringResource(R.string.settings_reading),
                listOf(
                    SettingsDestination.APP_LANGUAGE to languageName(preferences.uiLocale),
                    SettingsDestination.HADITH_TRANSLATION to
                        languageName(preferences.translationLocale),
                    SettingsDestination.READING_AND_TYPE to null,
                    SettingsDestination.OFFLINE_STORAGE to null,
                    SettingsDestination.NOTIFICATIONS to when {
                        goalReminder.enabled -> if (goalReminder.smart) {
                            nativeText(
                                "Smart"
                            )
                        } else {
                            goalReminder.time
                        }
                        owner == null -> null
                        notificationsOn -> notificationTime
                        else -> nativeText("Off")
                    }
                ),
                onOpen
            )
            Column(Modifier.fillMaxWidth()) {
                SettingsGroupHeader(stringResource(R.string.settings_ia_app))
                Column(Modifier.fillMaxWidth().profileMenuSurface()) {
                    ProfileNavigationRow(
                        SettingsDestination.APPEARANCE.localizedTitle(),
                        Icons.Filled.Palette,
                        SettingsDestination.APPEARANCE.testTag
                    ) {
                        onOpen(SettingsDestination.APPEARANCE)
                    }
                    ProfileRowDivider()
                    if (canOpenAccess) {
                        ProfileNavigationRow(
                            SettingsDestination.ACCESSIBILITY.localizedTitle(),
                            Icons.Filled.AccessibilityNew,
                            "settings.accessibility"
                        ) { onOpen(SettingsDestination.ACCESSIBILITY) }
                        ProfileRowDivider()
                    }
                    CompactSettingsSwitch(
                        stringResource(R.string.settings_haptics_enabled),
                        Icons.Filled.Vibration,
                        hapticsEnabled,
                        "settings.appearance.haptics",
                        app.settings::setHapticsEnabled
                    )
                    ProfileRowDivider()
                    CompactSettingsSwitch(
                        stringResource(R.string.settings_show_tab_labels),
                        Icons.AutoMirrored.Filled.Label,
                        showTabLabels,
                        "settings.appearance.showTabLabels",
                        app.settings::setShowTabLabels
                    )
                    ProfileRowDivider()
                    CompactSettingsSwitch(
                        stringResource(R.string.saved_confirm_removal),
                        Icons.Filled.DeleteOutline,
                        confirmsSavedRemoval,
                        "settings.confirmSavedRemoval"
                    ) {
                        confirmsSavedRemoval =
                            it
                        app.savedSafety.confirmsRemoval = it
                    }
                }
            }
            Column(Modifier.fillMaxWidth()) {
                SettingsGroupHeader(stringResource(R.string.settings_ia_account_privacy))
                Column(Modifier.fillMaxWidth().profileMenuSurface()) {
                    ProfileNavigationRow(
                        SettingsDestination.SUBSCRIPTION.localizedTitle(),
                        Icons.Filled.Star,
                        SettingsDestination.SUBSCRIPTION.testTag
                    ) {
                        onOpen(SettingsDestination.SUBSCRIPTION)
                    }
                    ProfileRowDivider()
                    ProfileNavigationRow(
                        SettingsDestination.PRIVACY_AND_DATA.localizedTitle(),
                        Icons.Filled.Shield,
                        SettingsDestination.PRIVACY_AND_DATA.testTag
                    ) {
                        onOpen(SettingsDestination.PRIVACY_AND_DATA)
                    }
                    ProfileRowDivider()
                    ProfileNavigationRow(
                        SettingsDestination.ABOUT_AND_LEGAL.localizedTitle(),
                        Icons.Filled.Info,
                        SettingsDestination.ABOUT_AND_LEGAL.testTag
                    ) {
                        onOpen(SettingsDestination.ABOUT_AND_LEGAL)
                    }
                    ProfileRowDivider()
                    ProfileNavigationRow(
                        nativeText("Contact support"),
                        Icons.Filled.Mail,
                        SettingsDestination.HELP_AND_SUPPORT.testTag
                    ) {
                        onOpen(SettingsDestination.HELP_AND_SUPPORT)
                    }
                    ProfileRowDivider()
                    CompactSettingsSwitch(
                        stringResource(R.string.la2_usage),
                        Icons.Filled.BarChart,
                        usageSharing,
                        "settings.usageStatistics",
                        app.analytics::setConsentPreference
                    )
                    ProfileRowDivider()
                    CompactSettingsSwitch(
                        stringResource(R.string.diagnostics_consent),
                        Icons.Filled.BugReport,
                        crashConsent,
                        "settings.crashReports"
                    ) {
                        com.hadithly.app.core.diagnostics.CrashReporting.setConsent(it)
                        crashConsent = com.hadithly.app.core.diagnostics.CrashReporting.hasConsent
                    }
                }
            }
            if (owner != null) {
                key(owner) { SettingsAccountActions(owner) }
            } else {
                TextButton(onClick = onShowSignIn, modifier = Modifier.testTag("settings.signin")) {
                    Text(nativeText("Sign in"))
                }
            }
            if (localReadingTrendPreviewAllowed) {
                val (preview, selectPreview) = rememberReadingTrendPreview()
                Column(Modifier.fillMaxWidth()) {
                    SettingsGroupHeader("Debug")
                    Column(
                        Modifier.fillMaxWidth().profileMenuSurface().padding(16.dp),
                        verticalArrangement = Arrangement.spacedBy(8.dp)
                    ) {
                        Text("Plan preview", style = ChromeType.body, color = colors.textPrimary)
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                            ReadingTrendPreview.entries.forEach { option ->
                                FilterChip(
                                    selected = preview == option,
                                    onClick = {
                                        selectPreview(option)
                                    },
                                    label = {
                                        Text(option.title)
                                    },
                                    modifier = Modifier.testTag("debug.readingPlan.${option.name}")
                                )
                            }
                        }
                        Text(
                            "Local UI only. Billing and quotas stay unchanged.",
                            style = ChromeType.caption,
                            color = colors.textSecondary
                        )
                    }
                }
            }
        }
    }
}

@Composable
internal fun SettingsPageHeading(title: String, modifier: Modifier = Modifier) {
    Box(
        modifier.fillMaxWidth().heightIn(min = 52.dp).semantics {
            heading()
        }.testTag("settings.pageHeading"),
        contentAlignment = Alignment.TopStart
    ) {
        Text(
            title,
            style = ChromeType.rootHeading.copy(fontSize = 42.sp, lineHeight = 50.sp),
            color = LocalHadithlyColors.current.textPrimary
        )
    }
}

@Composable
private fun CompactSettingsSwitch(
    title: String,
    icon: ImageVector,
    checked: Boolean,
    tag: String,
    onChange: (Boolean) -> Unit
) {
    val colors = LocalHadithlyColors.current
    val view = LocalView.current
    Row(
        Modifier.fillMaxWidth().heightIn(min = 60.dp).toggleable(
            checked,
            role = androidx.compose.ui.semantics.Role.Switch,
            onValueChange = {
                view.performAppHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                onChange(it)
            }
        )
            .testTag(tag).padding(horizontal = 16.dp, vertical = 3.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp)
    ) {
        Icon(icon, null, tint = colors.textPrimary, modifier = Modifier.size(20.dp))
        Text(
            title,
            style = ChromeType.body.copy(fontSize = 16.sp),
            color = colors.textPrimary,
            modifier = Modifier.weight(1f)
        )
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
        ?.let { account ->
            account.emailAddresses?.firstOrNull {
                it.id ==
                    account.primaryEmailAddressId
            }?.emailAddress
        }
    var confirm by remember(owner) { mutableStateOf(false) }
    var busy by remember(owner) { mutableStateOf(false) }
    var failed by remember(owner) { mutableStateOf(false) }
    var deleting by remember(owner) { mutableStateOf(false) }
    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Row(
            Modifier.fillMaxWidth().profileMenuSurface().heightIn(min = 60.dp)
                .clickable(
                    enabled = !busy && !deleting,
                    role = androidx.compose.ui.semantics.Role.Button
                ) {
                    if (currentLibrarySession() == owner) {
                        view.performAppHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                        confirm = true
                    }
                }.testTag("settings.signout").padding(horizontal = 16.dp, vertical = 12.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            Icon(
                Icons.AutoMirrored.Filled.ExitToApp,
                contentDescription = null,
                tint = colors.textPrimary,
                modifier = Modifier.size(21.dp)
            )
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                Text(nativeText("Sign out"), style = ChromeType.body, color = colors.textPrimary)
                email?.let { Text(it, style = ChromeType.caption, color = colors.textSecondary) }
            }
        }
        AccountDeletionSection(owner, busy, deleting, compact = true) { deleting = it }
        if (failed) {
            Text(
                nativeText("Please try again."),
                color = colors.textSecondary,
                style = ChromeType.caption
            )
        }
    }
    if (confirm) {
        SettingsAccountConfirmSheet(
            title = stringResource(R.string.profile_signout_title),
            icon = Icons.AutoMirrored.Filled.ExitToApp,
            busy = busy,
            onDismiss = { if (!busy) confirm = false },
            message = {
                Text(
                    stringResource(R.string.profile_signout_message),
                    style = ChromeType.body,
                    color = colors.textSecondary
                )
            },
            action = nativeText("Sign out"),
            onConfirm = signout@{
                if (currentLibrarySession() != owner || busy) {
                    confirm = false
                    return@signout
                }
                busy = true
                failed = false
                scope.launch {
                    try {
                        Clerk.auth.signOut(sessionId = owner.id)
                        failed =
                            currentLibrarySession() == owner
                    } catch (
                        error: CancellationException
                    ) {
                        throw error
                    } catch (
                        _: Exception
                    ) {
                        if (currentLibrarySession() == owner) failed = true
                    } finally {
                        busy = false
                        confirm = false
                    }
                }
            }
        )
    }
}

private fun languageName(code: String): String? =
    SupportedLanguages.all.firstOrNull { it.first == code }?.second
        ?: PreviewLanguagePolicy.languages.firstOrNull { it.code == code }?.name

@Composable
private fun SettingsGroup(
    header: String,
    rows: List<Pair<SettingsDestination, String?>>,
    onOpen: (SettingsDestination) -> Unit
) {
    Column(Modifier.fillMaxWidth()) {
        SettingsGroupHeader(header)
        Column(Modifier.fillMaxWidth().profileMenuSurface()) {
            rows.forEachIndexed { index, (destination, detail) ->
                ProfileNavigationRow(
                    destination.localizedTitle(),
                    settingsIcon(destination),
                    destination.testTag,
                    detail
                ) {
                    onOpen(destination)
                }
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
        val observer = LifecycleEventObserver { _, event ->
            if (event ==
                Lifecycle.Event.ON_RESUME
            ) {
                revision++
            }
        }
        lifecycle.addObserver(observer)
        onDispose { lifecycle.removeObserver(observer) }
    }
    val scale = configuration.fontScale.takeIf { it.isFinite() && it > 0f }
    val adjustment = if (Build.VERSION.SDK_INT >=
        31
    ) {
        configuration.fontWeightAdjustment.takeUnless { it == Int.MAX_VALUE }
    } else {
        null
    }
    val reducedMotion = remember(context, revision) {
        runCatching {
            SystemSettings.Global.getFloat(
                context.contentResolver,
                SystemSettings.Global.ANIMATOR_DURATION_SCALE
            ) ==
                0f
        }.getOrNull()
    }
    val highContrast = remember(context, revision) {
        runCatching {
            SystemSettings.Secure.getInt(context.contentResolver, "high_text_contrast_enabled") !=
                0
        }.getOrNull()
    }
    val on = nativeText("On")
    val off = nativeText("Off")
    val values = listOfNotNull(
        scale?.let {
            nativeText("Text size") to
                java.text.NumberFormat.getPercentInstance().format(it.toDouble())
        },
        adjustment?.let { nativeText("Bold text") to if (it > 0) on else off },
        reducedMotion?.let {
            stringResource(R.string.profile_reduce_motion) to if (it) on else off
        },
        highContrast?.let {
            stringResource(R.string.profile_increase_contrast) to
                if (it) on else off
        }
    )
    val intent = remember { Intent(SystemSettings.ACTION_ACCESSIBILITY_SETTINGS) }
    ScrollColumn(title = SettingsDestination.ACCESSIBILITY.localizedTitle()) {
        Text(
            stringResource(R.string.profile_system_accessibility),
            style = ChromeType.body,
            color = colors.textSecondary
        )
        if (values.isNotEmpty()) {
            Column(Modifier.fillMaxWidth().insetPanel()) {
                values.forEachIndexed { index, (label, value) ->
                    Row(
                        Modifier.fillMaxWidth().heightIn(
                            min = 56.dp
                        ).padding(horizontal = 16.dp, vertical = 12.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            label,
                            style = ChromeType.body,
                            color = colors.textPrimary,
                            modifier = Modifier.weight(1f)
                        )
                        Text(value, style = ChromeType.label, color = colors.textSecondary)
                    }
                    if (index <
                        values.lastIndex
                    ) {
                        HorizontalDivider(
                            Modifier.padding(start = 16.dp),
                            thickness = .5.dp,
                            color = colors.textPrimary.copy(alpha = .09f)
                        )
                    }
                }
            }
        }
        com.hadithly.app.core.theme.PrimaryAction(
            stringResource(R.string.profile_open_system_accessibility),
            onClick = { runCatching { context.startActivity(intent) } },
            modifier = Modifier.fillMaxWidth().testTag("settings.accessibility.openSystem"),
            enabled = intent.resolveActivity(context.packageManager) != null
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
        pageTitle = SettingsDestination.APPEARANCE.localizedTitle()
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
    pageTitle: String? = null
) {
    val colors = LocalHadithlyColors.current
    val hapticView = LocalView.current
    ScrollColumn(title = pageTitle) {
        SceneryControls(false, preferences.appTheme, onAppTheme)
        if (showTabLabels != null && onShowTabLabels != null ||
            hapticsEnabled != null && onHapticsEnabled != null
        ) {
            CardColumn {
                if (showTabLabels != null && onShowTabLabels != null) {
                    PreferenceSwitch(
                        stringResource(R.string.settings_show_tab_labels),
                        showTabLabels,
                        "settings.appearance.showTabLabels",
                        onShowTabLabels
                    )
                }
                if (hapticsEnabled != null && onHapticsEnabled != null) {
                    PreferenceSwitch(
                        stringResource(R.string.settings_haptics_enabled),
                        hapticsEnabled,
                        "settings.appearance.haptics",
                        onHapticsEnabled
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
                        onValueChange = { value ->
                            if (value != preferences.usesSeparateReaderTheme) {
                                hapticView.performAppHapticFeedback(
                                    HapticFeedbackConstants.CLOCK_TICK
                                )
                            }
                            onSeparateReaderTheme(value)
                        }
                    )
                    .testTag("settings.appearance.separateReader")
            ) {
                Column(Modifier.weight(1f).padding(end = Spacing.md)) {
                    Text(nativeText("Use a separate reader appearance"), color = colors.textPrimary)
                }
                Switch(
                    checked = preferences.usesSeparateReaderTheme,
                    onCheckedChange = null,
                    colors = paletteSwitchColors()
                )
            }
        }
        SceneryControls(
            true,
            if (preferences.usesSeparateReaderTheme) {
                preferences.readerTheme
            } else {
                preferences.appTheme
            },
            onReaderTheme,
            separateReader = preferences.usesSeparateReaderTheme,
            readerPreset = preferences.readerStyle?.preset?.let {
                com.hadithly.app.core.theme.WadiScene.entries[it.ordinal]
            }
        )
    }
}

@Composable
private fun SceneryControls(
    reader: Boolean,
    theme: ReaderTheme,
    onTheme: (ReaderTheme) -> Unit,
    separateReader: Boolean = true,
    readerPreset: com.hadithly.app.core.theme.WadiScene? = null
) {
    val colors = LocalHadithlyColors.current
    val appScenery = LocalAppScenery.current
    val readerSettings = LocalReaderScenery.current
    val scenery = if (reader) {
        com.hadithly.app.core.theme.readerScenery(
            appScenery,
            readerSettings,
            separateReader,
            readerPreset
        )
    } else {
        appScenery
    }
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
    if (reader) {
        Text(
            nativeText("Reader appearance"),
            style = ChromeType.section,
            color = colors.textPrimary
        )
    }
    var adjustment by remember(scenery.dim) {
        androidx.compose.runtime.mutableFloatStateOf(scenery.dim)
    }
    if (reader && !separateReader) {
        // Follow the main scene and image exactly; do not offer a second scene
        // picker or write a separate-reader selection when adjusting dimming.
        val density = LocalDensity.current
        CompositionLocalProvider(
            LocalDensity provides androidx.compose.ui.unit.Density(density.density, 1f)
        ) {
            AppearanceReaderHandset(theme, scenery.copy(dim = adjustment))
        }
    } else {
        AppearanceStudio(reader, theme, scenery.copy(dim = adjustment), change, onTheme)
    }
    if (!reader || separateReader || scenery.visible) {
        CardColumn {
            if (!reader ||
                separateReader
            ) {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        stringResource(R.string.profile_background_image),
                        color = colors.textPrimary,
                        modifier = Modifier.weight(1f)
                    )
                    Switch(
                        scenery.visible,
                        onCheckedChange = {
                            update(reader, scenery.copy(visible = it))
                        },
                        modifier = Modifier.testTag(
                            if (reader) {
                                "settings.appearance.reader.background"
                            } else {
                                "settings.appearance.background"
                            }
                        ),
                        colors = paletteSwitchColors()
                    )
                }
            }
            if (scenery.visible) {
                Text(stringResource(R.string.profile_dimming), color = colors.textPrimary)
                Slider(
                    value = adjustment,
                    onValueChange = { adjustment = it },
                    onValueChangeFinished = {
                        val stored = if (reader) readerSettings else appScenery
                        update(reader, stored.copy(dim = adjustment))
                    },
                    modifier = Modifier.testTag(
                        if (reader) {
                            "settings.appearance.reader.dimming"
                        } else {
                            "settings.appearance.dimming"
                        }
                    )
                )
            }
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
        pageTitle = SettingsDestination.APP_LANGUAGE.localizedTitle(),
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
        pageTitle = SettingsDestination.HADITH_TRANSLATION.localizedTitle(),
        onSelect = app.preferences::setTranslationLocale
    )
}

@Composable
internal fun LanguageList(
    selection: String,
    prefix: String,
    pageTitle: String,
    onSelect: (String) -> Unit
) {
    val colors = LocalHadithlyColors.current
    val initialSelection = remember { selection }
    var initialPresented by remember { mutableStateOf(false) }
    val selectedRow = remember { BringIntoViewRequester() }
    val currentOnly = if (SupportedLanguages.all.none { it.first == selection }) {
        languageName(selection)?.let { selection to it }
    } else {
        null
    }
    SearchableLanguages(
        prefix,
        Spacing.lg,
        { code ->
            if (code != selection && SupportedLanguages.all.any { it.first == code }) onSelect(code)
        },
        scrollingHeader = {
            SettingsPageHeading(
                pageTitle,
                Modifier.padding(horizontal = 20.dp).padding(bottom = 6.dp)
            )
        },
        currentOnly = currentOnly
    ) { languages, searching, choose ->
        Column(
            Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(Spacing.md)
        ) {
            CardColumn {
                Column(
                    Modifier.fillMaxWidth().selectableGroup(),
                    verticalArrangement = Arrangement.spacedBy(Spacing.md)
                ) {
                    languages.forEach { (code, name) ->
                        key(code) {
                            val initial =
                                !searching && !initialPresented && code == initialSelection
                            if (initial) {
                                LaunchedEffect(code) {
                                    androidx.compose.runtime.withFrameNanos { }
                                    selectedRow.bringIntoView()
                                    initialPresented = true
                                }
                            }
                            SettingsSingleChoiceRow(
                                label = name,
                                flag =
                                PreviewLanguagePolicy.languages.firstOrNull {
                                    it.code == code
                                }?.flag
                                    ?: SupportedLanguages.flag(code),
                                selected = code == selection,
                                onClick = { choose(code) },
                                transientPress = true,
                                modifier = Modifier.testTag("$prefix.$code").then(
                                    if (initial) {
                                        Modifier.bringIntoViewRequester(
                                            selectedRow
                                        )
                                    } else {
                                        Modifier
                                    }
                                )
                            )
                        }
                    }
                }
                Text(
                    pluralStringResource(
                        R.plurals.settings_languages_available,
                        languages.size,
                        languages.size
                    ),
                    style = ChromeType.caption,
                    color = colors.textSecondary
                )
            }
        }
    }
}

@Composable
internal fun AutomaticTranslationControl(
    choice: Boolean?,
    prefix: String,
    onChange: (Boolean) -> Unit,
    compact: Boolean = false
) {
    PreferenceSection(null) {
        PreferenceSwitch(
            "Automatic translation",
            choice == true,
            "$prefix.automaticTranslation",
            enabled = choice != null,
            onChange = onChange
        )
        val disclosure = nativeText(
            "Translate missing text automatically, within your allowance. Turn off to translate on request."
        )
        val label = nativeText(
            "AI translations are labeled and may contain errors. Source details appear when available."
        )
        if (compact) {
            var expanded by remember { mutableStateOf(false) }
            Text(
                label,
                style = ChromeType.caption,
                color = LocalHadithlyColors.current.textSecondary,
                modifier = Modifier.padding(horizontal = 16.dp).padding(bottom = 8.dp)
            )
            TextButton(onClick = {
                expanded = !expanded
            }, modifier = Modifier.padding(horizontal = 8.dp)) {
                Text(stringResource(R.string.profile_translation_details))
                Icon(
                    if (expanded) Icons.Filled.ExpandLess else Icons.Filled.ExpandMore,
                    null,
                    modifier = Modifier.size(18.dp)
                )
            }
            if (expanded) {
                Text(
                    disclosure,
                    style = ChromeType.caption,
                    color = LocalHadithlyColors.current.textSecondary,
                    modifier = Modifier.padding(horizontal = 16.dp).padding(bottom = 12.dp)
                )
            }
        } else {
            Text(
                "$disclosure $label",
                style = ChromeType.caption,
                color = LocalHadithlyColors.current.textSecondary,
                modifier = Modifier.padding(horizontal = Spacing.lg).padding(bottom = Spacing.md)
            )
        }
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
        settingsTitle = SettingsDestination.READING_AND_TYPE.localizedTitle(),
        onLanguage = store::setTranslationLocale,
        onArabicFontSize = store::setArabicFontSize,
        onTranslationFontSize = store::setTranslationFontSize,
        onTranslationFont = store::setTranslationFont,
        onArabicType = store::setArabicType,
        onTranslationType = store::setTranslationType,
        onTheme = {
            store.setSeparateReaderTheme(true)
            store.setReaderTheme(it)
        },
        onArabicFont = store::setArabicFont,
        onVisibility = { arabic, translation ->
            store.setVisibility(arabic = arabic, translation = translation)
        }
    ) {
        AutomaticTranslationControl(
            preferences.automaticTranslationChoice,
            "settings",
            store::setAutomaticTranslation,
            compact = true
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
    val app = rememberApp()
    val store = app.offline
    val locale = app.preferences.preferences.collectAsStateWithLifecycle().value.translationLocale
    // Read (not just collect) so every registry/progress change recomposes.
    val revision by store.revision.collectAsStateWithLifecycle()
    val progressMap by store.progress.collectAsStateWithLifecycle()
    var cacheSize by remember { mutableStateOf("…") }
    var notice by remember { mutableStateOf<String?>(null) }
    var showLearnMore by remember { mutableStateOf(false) }
    val owner = currentLibrarySession()
    val scope = key(owner, locale) { rememberCoroutineScope() }
    val scrollState = rememberLazyListState()
    val rowStates = remember(owner, locale) { mutableMapOf<String, OfflineRowState>() }
    var usage by remember { mutableStateOf<Pair<Long, Long>?>(null) }
    val opaquePanel = rememberStrongGlassContrast()
    val panelTint = dashboardCardTint(colors, opaquePanel)
    val panelEdge = colors.textPrimary.copy(alpha = .09f)
    LaunchedEffect(store) {
        while (isActive) {
            usage = withContext(Dispatchers.IO) { store.offlineBytes() to store.freeBytes() }
            delay(4_000)
        }
    }
    var sourceRequest by remember(owner) { mutableStateOf(0) }
    var loadingSources by remember(owner) { mutableStateOf(false) }

    fun refreshSize() {
        scope.launch {
            val bytes = withContext(Dispatchers.IO) {
                runCatching {
                    context.cacheDir.walkTopDown().filter { it.isFile }.sumOf { it.length() }
                }.getOrDefault(0L)
            }
            cacheSize = OfflineModels.formatBytes(bytes)
        }
    }
    LaunchedEffect(owner, sourceRequest) {
        loadingSources = true
        try {
            if (sourceRequest == 0) {
                refreshSize()
                try {
                    store.refresh(locale)
                } catch (
                    cancelled: CancellationException
                ) {
                    throw cancelled
                } catch (_: Exception) { }
            }
            store.discoverSettingsSources()
        } finally {
            loadingSources = false
        }
    }

    val collections = remember(revision) {
        libraryWorkCards(
            readerCatalogRows(
                store.curatedCollections() + store.retainedLayeredCollections,
                store.usesAuthoritativeReaderCatalog
            )
        )
    }
    val sourcesIncomplete = store.layeredCatalogIncomplete
    LazyColumn(
        state = scrollState,
        modifier = Modifier.fillMaxSize().settingsTopScrollEdge {
            if (scrollState.firstVisibleItemIndex >
                0
            ) {
                Float.MAX_VALUE
            } else {
                scrollState.firstVisibleItemScrollOffset.toFloat()
            }
        }.testTag("settings.pageScroll"),
        contentPadding = PaddingValues(start = 20.dp, end = 20.dp, bottom = 28.dp)
    ) {
        item(key = "title", contentType = "heading") {
            SettingsPageHeading(SettingsDestination.OFFLINE_STORAGE.localizedTitle())
            Spacer(Modifier.height(Spacing.md))
        }
        item(key = "usage", contentType = "panel") {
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
                                usage?.first?.let(OfflineModels::formatBytes) ?: "…",
                                usage?.second?.let(OfflineModels::formatBytes) ?: "…"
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
                        },
                        modifier = Modifier.testTag("settings.offline.wifiOnly"),
                        colors = paletteSwitchColors()
                    )
                }
                TextButton(
                    onClick = { showLearnMore = true },
                    modifier = Modifier.testTag("settings.offline.learnMore")
                ) { Text(nativeText("How offline works"), color = colors.accent) }
                store.lastError?.let { OfflineStatusNotice(it) }
            }
            Spacer(Modifier.height(Spacing.md))
        }
        item(key = "collections-heading", contentType = "collections-heading") {
            Column(
                Modifier.fillMaxWidth().offlinePanelSegment(
                    panelTint,
                    panelEdge,
                    first = true,
                    last = collections.isEmpty()
                ).padding(start = 16.dp, end = 16.dp, top = 14.dp, bottom = Spacing.md),
                verticalArrangement = Arrangement.spacedBy(Spacing.md)
            ) {
                Text(
                    nativeText("Collections"),
                    style = ChromeType.label,
                    fontWeight = FontWeight.Medium,
                    color = colors.textSecondary
                )
                if (loadingSources) {
                    Text(
                        nativeText("Loading…"),
                        style = ChromeType.caption,
                        color = colors.textSecondary,
                        modifier = Modifier.testTag("settings.offline.sources.loading")
                    )
                } else if (sourcesIncomplete) {
                    TextButton(onClick = {
                        sourceRequest++
                    }, modifier = Modifier.testTag("settings.offline.sources.more")) {
                        Text(nativeText("Load more sources"), color = colors.accent)
                    }
                }
            }
        }
        itemsIndexed(collections, key = { _, work ->
            "collection/${work.key}"
        }, contentType = { _, _ -> "collection" }) { index, work ->
            val row =
                remember(owner, locale, work.key) {
                    rowStates.getOrPut(work.key) { OfflineRowState() }
                }
            val last = index == collections.lastIndex
            Column(
                Modifier.fillMaxWidth().offlinePanelSegment(
                    panelTint,
                    panelEdge,
                    first = false,
                    last = last
                )
                    .padding(horizontal = 16.dp)
            ) {
                OfflineCollectionRow(
                    work,
                    locale,
                    revision,
                    progressMap,
                    sourcesIncomplete,
                    row,
                    scope
                ) {
                    sourceRequest++
                }
                if (last) {
                    Spacer(Modifier.height(14.dp))
                } else {
                    Spacer(Modifier.height(Spacing.md))
                    HorizontalDivider(color = colors.surfaceElevated, thickness = 0.75.dp)
                    Spacer(Modifier.height(Spacing.md))
                }
            }
        }
        item(key = "cache", contentType = "panel") {
            Spacer(Modifier.height(Spacing.md))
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
                        scope.launch {
                            withContext(Dispatchers.IO) {
                                runCatching {
                                    context.cacheDir.listFiles()?.forEach {
                                        if (it.name !=
                                            "clerk"
                                        ) {
                                            it.deleteRecursively()
                                        }
                                    }
                                }
                            }
                            notice = "Temporary cache cleared."
                            refreshSize()
                        }
                    },
                    modifier = Modifier.testTag("settings.offline.clearCache")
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
        }
        item(key = "system-settings", contentType = "panel") {
            Spacer(Modifier.height(Spacing.md))
            CardColumn {
                TextButton(
                    onClick = {
                        runCatching {
                            val intent = Intent(
                                SystemSettings.ACTION_INTERNAL_STORAGE_SETTINGS
                            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            context.startActivity(intent)
                        }.onFailure {
                            runCatching {
                                context.startActivity(
                                    Intent(
                                        SystemSettings.ACTION_SETTINGS
                                    ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                )
                            }
                        }
                    },
                    modifier = Modifier.testTag("settings.offline.systemSettings")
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
                Text(
                    nativeText(
                        "Hadithly ships versioned offline collections: a base Arabic dump plus translation packs, each checksummed and licensed. Downloads validate before activating and keep your Saved items and reading positions intact. Deleting a download removes files only — your bookmarks, notes, and positions stay."
                    )
                )
            },
            confirmButton = {
                TextButton(onClick = { showLearnMore = false }) { Text(nativeText("Done")) }
            },
            containerColor = colors.surface
        )
    }
}

@Composable
private fun OfflineActionIcon(
    icon: ImageVector,
    label: String,
    tag: String,
    enabled: Boolean = true,
    destructive: Boolean = false,
    action: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    IconButton(onClick = action, enabled = enabled, modifier = Modifier.size(48.dp).testTag(tag)) {
        Icon(
            icon,
            contentDescription = label,
            tint = if (!enabled) {
                colors.textSecondary
            } else if (destructive) {
                colors.destructive
            } else {
                colors.interactive
            },
            modifier = Modifier.size(23.dp)
        )
    }
}

@Composable
private fun offlineEditionName(edition: LibraryEdition): String = when (edition.source) {
    LibraryEditionSource.STANDARD -> "Sunnah.now"
    LibraryEditionSource.SUNNAH_COM -> "Sunnah.com"
    LibraryEditionSource.SAMT -> "Samt"
    LibraryEditionSource.MHASHIM -> "mhashim6"
    LibraryEditionSource.FAWAZ -> stringResource(R.string.library_fawaz_arabic_edition, 1)
    LibraryEditionSource.FAWAZ_ALTERNATE -> stringResource(R.string.library_fawaz_arabic_edition, 2)
    null -> edition.name
}

internal fun preferredOfflineTranslation(
    choices: List<LayeredTranslationOption>,
    locale: String
): LayeredTranslationOption? = choices.filter { it.locale == locale && (it.passageCount ?: 0) > 0 }
    .sortedWith(
        compareByDescending<LayeredTranslationOption> {
            it.isDefault == true
        }.thenByDescending {
            it.passageCount
                ?: 0
        }
    ).firstOrNull()

private class OfflineRowState {
    val hydratedSlugs = mutableSetOf<String>()
    var explicitSlug by mutableStateOf<String?>(null)
    var notice by mutableStateOf<String?>(null)
    var checking by mutableStateOf(false)
}

private fun Modifier.offlinePanelSegment(
    tint: Color,
    edge: Color,
    first: Boolean,
    last: Boolean
): Modifier = drawWithCache {
    val radius = ChromeShapes.panelRadius.toPx()
    val above = if (first) 0f else radius
    val below = if (last) 0f else radius
    val origin = Offset(0f, -above)
    val panel = Size(size.width, size.height + above + below)
    onDrawBehind {
        clipRect {
            drawRoundRect(tint, origin, panel, CornerRadius(radius))
            drawRoundRect(edge, origin, panel, CornerRadius(radius), style = Stroke(.65.dp.toPx()))
        }
    }
}

@Composable
internal fun LegacyLibraryDownloadRow(slug: String, name: String) {
    val app = rememberApp()
    val preference by app.preferences.preferences.collectAsStateWithLifecycle()
    val revision by app.offline.revision.collectAsStateWithLifecycle()
    val progress by app.offline.progress.collectAsStateWithLifecycle()
    val scope = rememberCoroutineScope()
    val row = remember(slug) { OfflineRowState().apply { explicitSlug = slug } }
    val work = LibraryWorkCard(slug, slug, name, listOf(LibraryEdition(slug, name)))
    OfflineCollectionRow(
        work,
        preference.translationLocale,
        revision,
        progress,
        false,
        row,
        scope,
        clarifyWholeDownloadRemoval = true
    ) {}
}

@Composable
private fun OfflineCollectionRow(
    work: LibraryWorkCard,
    locale: String,
    revision: Long,
    progressMap: Map<String, Double>,
    sourcesIncomplete: Boolean,
    row: OfflineRowState,
    scope: CoroutineScope,
    clarifyWholeDownloadRemoval: Boolean = false,
    onLoadSources: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    val app = rememberApp()
    val store = app.offline
    val resources = androidx.compose.ui.platform.LocalResources.current
    val owner = currentLibrarySession()
    val statuses =
        remember(work, locale, revision, progressMap) {
            work.editions.associate { edition ->
                edition.slug to
                    if (store.isLayeredCollection(
                            edition.slug
                        )
                    ) {
                        store.layeredStatus(edition.slug)
                    } else {
                        store.status(edition.slug, locale)
                    }
            }
        }

    val active = work.editions.firstOrNull {
        statuses[it.slug] is OfflineCollectionStatus.Downloading ||
            statuses[it.slug] is OfflineCollectionStatus.Queued ||
            statuses[it.slug] == OfflineCollectionStatus.Verifying
    }
    val stopped = work.editions.firstOrNull {
        statuses[it.slug] is OfflineCollectionStatus.Failed ||
            statuses[it.slug] is OfflineCollectionStatus.Paused
    }
    val edition =
        active ?: work.editions.firstOrNull { it.slug == row.explicitSlug } ?: stopped
            ?: work.readingEdition(
                locale,
                null,
                null,
                offlineBase = work.editions.firstOrNull {
                    statuses[it.slug] is OfflineCollectionStatus.Active
                }?.slug,
                downloaded = { store.hasLayeredTranslation(it, locale) }
            )
    val slug = edition.slug
    val layered = store.isLayeredCollection(slug)
    val status = statuses.getValue(slug)
    val tag = "settings.offline.$slug"
    val installed = if (layered) {
        store.layeredLibraryAvailability(slug, "ar")?.availableOffline ==
            true
    } else {
        status is OfflineCollectionStatus.Active
    }

    var menu by remember { mutableStateOf(false) }
    var choices by remember(owner, work.key, slug) {
        mutableStateOf<OfflineStore.LayeredDownloadChoices?>(null)
    }
    var chooseTranslation by remember(owner, work.key) { mutableStateOf(false) }
    var confirmDelete by remember(owner, work.key) { mutableStateOf(false) }
    LaunchedEffect(work.editions, owner) {
        work.editions.forEach { edition ->
            if (edition.slug !in row.hydratedSlugs && store.isLayeredCollection(edition.slug)) {
                store.updateLayeredInstallStatus(edition.slug)
                row.hydratedSlugs.add(edition.slug)
            }
        }
    }
    fun report(result: OfflineEnqueueResult) {
        row.notice =
            (result as? OfflineEnqueueResult.Blocked)?.let {
                resources.offlineNoticeText(it.reason)
            }
    }
    fun startLayered() {
        if (row.checking) return
        row.checking = true
        row.notice = null
        scope.launch {
            try {
                if (owner != currentLibrarySession()) return@launch
                val candidates = if (row.explicitSlug != null ||
                    installed
                ) {
                    listOf(edition)
                } else {
                    listOf(edition) +
                        work.editions.filterNot { it == edition }
                }
                if (locale != "ar") {
                    for (candidate in candidates.take(5)) {
                        if (!store.isLayeredCollection(candidate.slug)) continue
                        val available = try {
                            store.layeredDownloadChoices(candidate.slug)
                        } catch (
                            cancelled: CancellationException
                        ) {
                            throw cancelled
                        } catch (_: Exception) {
                            null
                        }
                        if (owner != currentLibrarySession()) return@launch
                        if (available == null) continue
                        val option =
                            preferredOfflineTranslation(available.translations, locale) ?: continue
                        row.explicitSlug = candidate.slug
                        report(
                            store.downloadLayered(
                                candidate.slug,
                                option.locale,
                                available.arabicDigest,
                                option.manifestDigest
                            )
                        )
                        return@launch
                    }
                }
                // No translation could be verified. Base Arabic is a separate real download; don't pass an unavailable locale.
                row.explicitSlug = slug
                report(store.downloadLayered(slug, null))
                if (row.notice == null &&
                    locale != "ar"
                ) {
                    row.notice =
                        resources.getString(R.string.offline_arabic_download_notice)
                }
            } finally {
                row.checking = false
            }
        }
    }
    fun loadChoices() {
        if (row.checking) return
        row.checking = true
        row.notice = null
        scope.launch {
            try {
                val result = store.layeredDownloadChoices(slug)
                if (owner != currentLibrarySession()) return@launch
                if (result != null) {
                    choices = result
                    chooseTranslation = true
                } else {
                    row.notice =
                        resources.nativeText(
                            "Could not reach the server. Try again when you are online."
                        )
                }
            } catch (
                cancelled: CancellationException
            ) {
                throw cancelled
            } catch (_: Exception) {
                row.notice =
                    resources.nativeText(
                        "Could not reach the server. Try again when you are online."
                    )
            } finally {
                row.checking = false
            }
        }
    }
    val activeDownload =
        status is OfflineCollectionStatus.Downloading || status is OfflineCollectionStatus.Queued ||
            status == OfflineCollectionStatus.Verifying
    val hasUnloadedSources = work.mayHaveUnloadedEditions(sourcesIncomplete)
    val hasMenu =
        hasUnloadedSources || work.editions.size > 1 || layered && !activeDownload || installed ||
            status is OfflineCollectionStatus.Paused ||
            status is OfflineCollectionStatus.Failed ||
            !layered && activeDownload
    val statusLabel = offlineStatusLine(status, store, slug, locale)
    val available = if (layered &&
        installed
    ) {
        store.layeredLibraryAvailability(slug, locale)
    } else {
        null
    }
    val localeName = java.util.Locale.forLanguageTag(
        locale
    ).getDisplayName(java.util.Locale.forLanguageTag(locale))
    val languageStatus = if (!layered || !installed ||
        locale == "ar"
    ) {
        null
    } else if (available?.hasVerifiedTranslation == true) {
        stringResource(
            R.string.offline_translation_coverage,
            localeName,
            available.translatedCount ?: 0,
            available.arabicCount ?: 0
        )
    } else {
        stringResource(R.string.offline_arabic_only)
    }
    Column(
        Modifier.fillMaxWidth().testTag("$tag.row"),
        verticalArrangement = Arrangement.spacedBy(4.dp)
    ) {
        Row(
            Modifier.fillMaxWidth().heightIn(min = 64.dp),
            horizontalArrangement = Arrangement.spacedBy(10.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            CollectionCover(slug, Modifier.size(width = 38.dp, height = 56.dp), thumbnail = true)
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                Text(
                    work.title,
                    style = ChromeType.body,
                    fontWeight = FontWeight.SemiBold,
                    color = colors.textPrimary
                )
                val source = offlineEditionName(edition).takeUnless {
                    work.editions.size == 1 &&
                        edition.source == null
                }
                Text(
                    listOfNotNull(source, statusLabel, languageStatus).joinToString(" · "),
                    style = ChromeType.caption,
                    color = if (status is OfflineCollectionStatus.Failed) {
                        colors.destructive
                    } else {
                        colors.textSecondary
                    }
                )
            }
            Row(
                horizontalArrangement = Arrangement.End,
                verticalAlignment = Alignment.CenterVertically
            ) {
                when {
                    row.checking -> Box(Modifier.size(48.dp), contentAlignment = Alignment.Center) {
                        CircularProgressIndicator(Modifier.size(22.dp), strokeWidth = 2.dp)
                    }
                    status is OfflineCollectionStatus.Downloading ||
                        status is OfflineCollectionStatus.Queued ||
                        layered && status == OfflineCollectionStatus.Verifying ->
                        OfflineActionIcon(Icons.Filled.Pause, nativeText("Pause"), "$tag.pause") {
                            if (layered) store.pauseLayered(slug) else store.pause(slug)
                        }
                    status is OfflineCollectionStatus.Paused -> OfflineActionIcon(
                        Icons.Filled.PlayArrow,
                        nativeText("Resume"),
                        "$tag.resume"
                    ) {
                        if (layered) report(store.retryLayered(slug)) else store.retry(slug)
                    }
                    status is OfflineCollectionStatus.Failed -> OfflineActionIcon(
                        Icons.Filled.Refresh,
                        nativeText("Retry"),
                        "$tag.retry"
                    ) {
                        if (layered) report(store.retryLayered(slug)) else store.retry(slug)
                    }
                    status is OfflineCollectionStatus.NotInstalled -> OfflineActionIcon(
                        Icons.Filled.Download,
                        nativeText("Download"),
                        "$tag.download"
                    ) {
                        if (layered) {
                            startLayered()
                        } else {
                            scope.launch {
                                if (store.isPublishedCollection(
                                        slug
                                    )
                                ) {
                                    store.refreshPublishedManifest(slug)
                                }
                                if (owner ==
                                    currentLibrarySession()
                                ) {
                                    report(store.enqueue(slug, "base", locale))
                                }
                            }
                        }
                    }
                    status is OfflineCollectionStatus.Active &&
                        status.updateAvailable -> OfflineActionIcon(
                        Icons.Filled.Sync,
                        nativeText("Update"),
                        "$tag.update"
                    ) {
                        if (layered) {
                            report(store.downloadLayered(slug, null))
                        } else {
                            scope.launch {
                                report(store.update(slug, locale))
                            }
                        }
                    }
                    status is OfflineCollectionStatus.Active -> Icon(
                        Icons.Filled.CheckCircle,
                        nativeText("Downloaded"),
                        tint = colors.interactive,
                        modifier = Modifier.padding(12.dp).size(24.dp)
                    )
                    status is OfflineCollectionStatus.Verifying -> Box(
                        Modifier.size(48.dp),
                        contentAlignment = Alignment.Center
                    ) {
                        CircularProgressIndicator(Modifier.size(22.dp), strokeWidth = 2.dp)
                    }
                }
                if (hasMenu) {
                    Box {
                        OfflineActionIcon(
                            Icons.Filled.MoreHoriz,
                            stringResource(R.string.offline_collection_actions),
                            "$tag.more",
                            !row.checking
                        ) {
                            menu =
                                true
                        }
                        DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                            if (work.editions.size > 1) {
                                work.editions.forEach { other ->
                                    val otherStatus =
                                        offlineStatusLine(
                                            statuses.getValue(other.slug),
                                            store,
                                            other.slug,
                                            locale
                                        )
                                    DropdownMenuItem(
                                        text = {
                                            Text("${offlineEditionName(other)} · $otherStatus")
                                        },
                                        enabled = !activeDownload,
                                        onClick = {
                                            row.explicitSlug = other.slug
                                            row.notice = null
                                            menu =
                                                false
                                        },
                                        modifier = Modifier.testTag(
                                            "settings.offline.edition.${other.slug}"
                                        )
                                    )
                                }
                            }
                            if (hasUnloadedSources) {
                                DropdownMenuItem(
                                    text = { Text(nativeText("Load more sources")) },
                                    onClick = {
                                        menu = false
                                        onLoadSources()
                                    },
                                    modifier = Modifier.testTag("settings.offline.editions.more")
                                )
                            }
                            if (!activeDownload && layered) {
                                if (!installed) {
                                    DropdownMenuItem(text = {
                                        Text(stringResource(R.string.offline_download_arabic))
                                    }, onClick = {
                                        menu =
                                            false
                                        report(store.downloadLayered(slug, null))
                                    })
                                }
                                DropdownMenuItem(
                                    text = {
                                        Text(
                                            nativeText(
                                                if (store.hasLayeredTranslation(
                                                        slug,
                                                        locale
                                                    )
                                                ) {
                                                    "Update translation"
                                                } else {
                                                    "Download translation"
                                                }
                                            )
                                        )
                                    },
                                    onClick = {
                                        menu = false
                                        loadChoices()
                                    },
                                    modifier = Modifier.testTag("$tag.translation")
                                )
                                if (store.canRollbackLayered(slug)) {
                                    DropdownMenuItem(text = {
                                        Text(nativeText("Roll back"))
                                    }, onClick = {
                                        menu =
                                            false
                                        scope.launch { store.rollbackLayered(slug) }
                                    })
                                }
                                for (translation in store.managedLayeredTranslations(slug)) {
                                    val layer = translation.layer.manifest
                                    val label = "${layer.edition.publisher} · ${layer.locale} · " +
                                        "${layer.edition.revision}"
                                    if (translation.canRollback) {
                                        DropdownMenuItem(text = {
                                            Text("${nativeText("Roll back")} · $label")
                                        }, onClick = {
                                            menu =
                                                false
                                            scope.launch {
                                                store.rollbackLayered(slug, translation)
                                            }
                                        })
                                    }
                                    DropdownMenuItem(text = {
                                        Text("${nativeText("Remove")} · $label")
                                    }, onClick = {
                                        menu =
                                            false
                                        scope.launch { store.removeLayered(slug, translation) }
                                    })
                                }
                            }
                            if (status is OfflineCollectionStatus.Paused ||
                                status is OfflineCollectionStatus.Failed ||
                                (!layered && activeDownload)
                            ) {
                                DropdownMenuItem(text = { Text(nativeText("Cancel")) }, onClick = {
                                    menu =
                                        false
                                    if (layered) {
                                        store.discardLayeredAttempt(
                                            slug
                                        )
                                    } else {
                                        store.cancel(slug)
                                    }
                                }, modifier = Modifier.testTag("$tag.cancel"))
                            }
                            if (!layered && status is OfflineCollectionStatus.Active &&
                                store.canSyncTranslationOverlay(slug, locale)
                            ) {
                                DropdownMenuItem(
                                    text = {
                                        Text(nativeText("Download translation"))
                                    },
                                    modifier = Modifier.testTag("$tag.downloadOverlay"),
                                    onClick = {
                                        menu = false
                                        row.checking = true
                                        scope.launch {
                                            try {
                                                val result = store.syncTranslationOverlay(
                                                    slug,
                                                    locale
                                                )
                                                row.notice = resources.nativeText(
                                                    when (result) {
                                                        "ready", "unchanged" -> "Downloaded"
                                                        "absent" ->
                                                            "No offline file is published " +
                                                                "for this collection yet."
                                                        else ->
                                                            "Could not reach the server. " +
                                                                "Try again when you are online."
                                                    }
                                                )
                                            } catch (
                                                cancelled: CancellationException
                                            ) {
                                                if (cancelled !is TimeoutCancellationException) {
                                                    throw cancelled
                                                }
                                                row.notice =
                                                    resources.nativeText(
                                                        "Could not reach the server. Try again when you are online."
                                                    )
                                            } catch (
                                                _: Exception
                                            ) {
                                                row.notice =
                                                    resources.nativeText(
                                                        "This file failed validation. Your installed copy still works."
                                                    )
                                            } finally {
                                                row.checking = false
                                            }
                                        }
                                    }
                                )
                            } else if (!layered && status is OfflineCollectionStatus.Active &&
                                store.packManifest(slug, locale) != null &&
                                store.recordFor(slug).activePacks[locale] == null
                            ) {
                                DropdownMenuItem(text = {
                                    Text(nativeText("Download translation"))
                                }, modifier = Modifier.testTag("$tag.downloadPack"), onClick = {
                                    menu =
                                        false
                                    report(store.enqueue(slug, "pack", locale))
                                })
                            }
                            if (installed &&
                                !activeDownload
                            ) {
                                DropdownMenuItem(
                                    text = {
                                        Text(
                                            nativeText("Delete download"),
                                            color = colors.destructive
                                        )
                                    },
                                    onClick = {
                                        menu = false
                                        confirmDelete = true
                                    },
                                    modifier = Modifier.testTag("$tag.delete")
                                )
                            }
                        }
                    }
                }
            }
        }
        val fraction = when (status) {
            is OfflineCollectionStatus.Downloading -> status.progress
            is OfflineCollectionStatus.Queued -> status.progress
            else -> null
        }
        if (status == OfflineCollectionStatus.Verifying ||
            row.checking
        ) {
            LinearProgressIndicator(Modifier.fillMaxWidth().testTag("$tag.progress"))
        } else if (fraction !=
            null
        ) {
            LinearProgressIndicator(progress = {
                fraction.toFloat().coerceIn(0f, 1f)
            }, modifier = Modifier.fillMaxWidth().testTag("$tag.progress"))
        }
        row.notice?.let { Text(it, style = ChromeType.caption, color = colors.textSecondary) }
    }
    if (chooseTranslation) {
        choices?.let { availableChoices ->
            AlertDialog(
                onDismissRequest = {
                    chooseTranslation = false
                },
                title = { Text(nativeText("Download translation")) },
                text = {
                    Column(Modifier.verticalScroll(rememberScrollState())) {
                        val choicesList = availableChoices.translations.sortedWith(
                            compareByDescending<LayeredTranslationOption> {
                                it.locale ==
                                    locale
                            }.thenBy { it.locale }
                        )
                        if (choicesList.isEmpty()) {
                            Text(
                                stringResource(R.string.offline_arabic_only)
                            )
                        }
                        choicesList.forEach { option ->
                            val language = java.util.Locale.forLanguageTag(
                                option.locale
                            ).getDisplayName(java.util.Locale.forLanguageTag(option.locale))
                            val label = stringResource(
                                R.string.offline_translation_coverage,
                                language,
                                option.passageCount ?: 0,
                                availableChoices.arabicCount
                            )
                            Column(
                                Modifier.fillMaxWidth().clickable {
                                    chooseTranslation = false
                                    if (owner ==
                                        currentLibrarySession()
                                    ) {
                                        report(
                                            store.downloadLayered(
                                                slug,
                                                option.locale,
                                                availableChoices.arabicDigest,
                                                option.manifestDigest
                                            )
                                        )
                                    }
                                }.padding(vertical = 12.dp)
                            ) {
                                Text(label, style = ChromeType.body)
                                Text(
                                    option.publisher,
                                    style = ChromeType.caption,
                                    color = colors.textSecondary
                                )
                            }
                        }
                    }
                },
                confirmButton = {
                    TextButton(onClick = {
                        chooseTranslation = false
                    }) { Text(nativeText("Cancel")) }
                }
            )
        }
    }
    if (confirmDelete) {
        AlertDialog(
            onDismissRequest = {
                confirmDelete = false
            },
            title = { Text(nativeText("Delete download")) },
            text = {
                Text(
                    if (clarifyWholeDownloadRemoval) {
                        nativeText(
                            "Removing Arabic also removes all downloaded translations for this edition."
                        )
                    } else {
                        stringResource(R.string.offline_remove_download_hint)
                    }
                )
            },
            confirmButton = {
                TextButton(onClick = {
                    confirmDelete = false
                    if (owner == currentLibrarySession()) {
                        if (layered) {
                            scope.launch {
                                store.removeLayered(slug)
                            }
                        } else {
                            store.delete(slug)
                        }
                    }
                }) { Text(nativeText("Delete"), color = colors.destructive) }
            },
            dismissButton = {
                TextButton(onClick = {
                    confirmDelete =
                        false
                }) { Text(nativeText("Cancel")) }
            }
        )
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

private data class DailyNotificationDraft(val enabled: Boolean = false, val time: String = "08:00")
private data class NotificationSaveRequest(
    val owner: LibrarySyncSession?,
    val guest: Boolean,
    val goal: GoalReminderPreferences,
    val daily: DailyNotificationDraft,
    val updateGoal: Boolean,
    val updateDaily: Boolean
) {
    val requiresPermission: Boolean get() = updateGoal && goal.enabled ||
        updateDaily && daily.enabled
}

@Composable
private fun NotificationToggleRow(
    title: String,
    icon: ImageVector,
    value: Boolean,
    enabled: Boolean,
    tag: String,
    onChange: (Boolean) -> Unit
) {
    val colors = LocalHadithlyColors.current
    val view = LocalView.current
    Row(
        Modifier.fillMaxWidth().heightIn(min = 56.dp)
            .toggleable(
                value,
                enabled = enabled,
                role = androidx.compose.ui.semantics.Role.Switch,
                onValueChange = { next ->
                    view.performAppHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                    onChange(next)
                }
            ).testTag(tag).padding(horizontal = 16.dp, vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp)
    ) {
        Icon(icon, null, tint = colors.textPrimary, modifier = Modifier.size(21.dp))
        Text(
            title,
            style = ChromeType.body,
            color = colors.textPrimary,
            modifier = Modifier.weight(1f)
        )
        Switch(
            checked = value,
            enabled = enabled,
            onCheckedChange = null,
            colors = paletteSwitchColors()
        )
    }
}

@Composable
private fun NotificationDestination(onShowSignIn: () -> Unit) {
    val app = rememberApp()
    val colors = LocalHadithlyColors.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val session by Clerk.sessionFlow.collectAsStateWithLifecycle()
    val ready by Clerk.isInitialized.collectAsStateWithLifecycle()
    val owner = session?.planOwner()?.takeIf { it == currentLibrarySession() }
    val guest = ready && session == null && Clerk.user == null && currentLibrarySession() == null
    val scopeReady = owner != null || guest
    val activity = LocalGuestReadingActivity.current
    val readingScopeValid = if (owner != null) {
        activity?.ownsVerifiedSession(owner) == true
    } else {
        guest && activity?.ownsVerifiedGuest() == true
    }
    val goalReady = readingScopeValid && activity != null && !activity.storageUnavailable &&
        activity.progress.trackingEnabled && activity.progress.goal?.isValid == true
    val selectedReadingDays = activity?.progress?.goal?.let { goal ->
        val names = java.text.DateFormatSymbols.getInstance(
            LocalConfiguration.current.locales[0]
        ).shortWeekdays
        (0..6).filter { goal.weekdays and (1 shl it) != 0 }
            .joinToString(", ") { names[(it + 1) % 7 + 1] }
    }.orEmpty()
    val savedGoal by app.settings.goalReminder.collectAsStateWithLifecycle()
    var draftGoal by remember(owner, guest, savedGoal) { mutableStateOf(savedGoal) }
    var savedDaily by remember(owner) { mutableStateOf<DailyNotificationDraft?>(null) }
    var draftDaily by remember(owner) { mutableStateOf(DailyNotificationDraft()) }
    var dailyLoadFailed by remember(owner) { mutableStateOf(false) }
    var reloadDaily by remember(owner) { mutableStateOf(0) }
    val pushState by app.push.state.collectAsStateWithLifecycle()
    val notificationSyncFailed by app.session.notificationSyncFailed.collectAsStateWithLifecycle()
    var timePicker by remember(owner, guest) { mutableStateOf<String?>(null) }
    var status by remember(owner, guest) { mutableStateOf<String?>(null) }
    var saving by remember(owner, guest) { mutableStateOf(false) }
    var pendingPermission by remember { mutableStateOf<NotificationSaveRequest?>(null) }
    var requestingGoalPermission by rememberSaveable { mutableStateOf(false) }
    var triedGoalPermission by rememberSaveable { mutableStateOf(false) }
    val goalDirty = draftGoal != savedGoal
    val dailyDirty = savedDaily?.let { draftDaily != it } == true
    val dirty = goalDirty || dailyDirty
    val scroll = rememberScrollState()
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    fun permissionEnabled() =
        androidx.core.app.NotificationManagerCompat.from(context).areNotificationsEnabled()
    var permissionAllowed by remember { mutableStateOf(permissionEnabled()) }
    DisposableEffect(lifecycle, activity) {
        val observer = LifecycleEventObserver { _, event ->
            if (event == Lifecycle.Event.ON_RESUME) {
                val allowed = permissionEnabled()
                if (allowed != permissionAllowed) activity?.refreshGoalReminderPermission()
                permissionAllowed = allowed
            }
        }
        lifecycle.addObserver(observer)
        onDispose { lifecycle.removeObserver(observer) }
    }
    fun remainsCurrent(request: NotificationSaveRequest): Boolean {
        if (currentLibrarySession() != request.owner) return false
        return request.owner != null || request.guest && Clerk.session == null && Clerk.user == null
    }
    LaunchedEffect(owner, reloadDaily) {
        savedDaily = null
        dailyLoadFailed = false
        val captured = owner ?: return@LaunchedEffect
        try {
            val row = app.repository.currentDailyNotificationUser()
            if (captured != currentLibrarySession()) return@LaunchedEffect
            if (row == null || row.clerkId != captured.subject) {
                dailyLoadFailed = true
                return@LaunchedEffect
            }
            val time =
                row.dailyNotificationTime?.takeIf {
                    Regex("^(?:[01][0-9]|2[0-3]):[0-5][0-9]$").matches(it)
                }
                    ?: "08:00"
            val result = DailyNotificationDraft(row.dailyNotificationEnabled ?: false, time)
            savedDaily = result
            draftDaily = result
            app.settings.setDailyNotificationEnabled(result.enabled)
            app.settings.setDailyNotificationTime(result.time)
        } catch (
            cancelled: CancellationException
        ) {
            throw cancelled
        } catch (
            _: Exception
        ) {
            if (captured == currentLibrarySession()) dailyLoadFailed = true
        }
    }

    fun persist(request: NotificationSaveRequest) {
        if (saving || !remainsCurrent(request)) return
        if (request.requiresPermission && !permissionEnabled()) {
            permissionAllowed = false
            status = "Notifications are not allowed in system settings."
            return
        }
        saving = true
        status = null
        scope.launch {
            try {
                if (!remainsCurrent(request)) return@launch
                if (request.updateDaily) {
                    val captured = request.owner ?: return@launch
                    val binding = app.librarySync.captureWriteContext()
                    val capability = app.librarySync.capability(binding)
                    if (request.daily.enabled) app.push.requestAndSaveToken()
                    if (!remainsCurrent(request)) return@launch
                    val current = app.preferences.preferences.value
                    app.repository.setDailyNotification(
                        request.daily.enabled,
                        request.daily.time,
                        DevicePushProfile(
                            timezoneId = PushNotificationManager.timezoneId(),
                            uiLocale = current.uiLocale,
                            translationLocale = current.translationLocale
                        ),
                        capability
                    )
                    if (!remainsCurrent(request) ||
                        captured != currentLibrarySession()
                    ) {
                        return@launch
                    }
                    app.librarySync.capability(binding)
                    app.session.cancelOnboardingNotificationGrant()
                    app.settings.setDailyNotificationEnabled(request.daily.enabled)
                    app.settings.setDailyNotificationTime(request.daily.time)
                    savedDaily = request.daily
                }
                if (request.updateGoal && remainsCurrent(request)) {
                    val latestScope = if (request.owner !=
                        null
                    ) {
                        activity?.ownsVerifiedSession(request.owner) == true
                    } else {
                        request.guest && activity?.ownsVerifiedGuest() == true
                    }
                    if (request.goal.enabled &&
                        (
                            !latestScope || activity == null || activity.storageUnavailable ||
                                !activity.progress.trackingEnabled ||
                                activity.progress.goal?.isValid != true
                            )
                    ) {
                        status = "Set a reading goal on Home to use reminders."
                        return@launch
                    }
                    app.settings.setGoalReminder(request.goal)
                }
            } catch (
                error: CancellationException
            ) {
                throw error
            } catch (_: Exception) {
                if (remainsCurrent(request)) {
                    status =
                        "Could not save notification settings. Please try again."
                }
            } finally {
                if (remainsCurrent(request)) saving = false
            }
        }
    }
    val goalPermissionLauncher =
        rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) {
            requestingGoalPermission = false
            permissionAllowed = permissionEnabled()
            activity?.refreshGoalReminderPermission()
        }
    val permissionLauncher =
        rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
            val request = pendingPermission
            pendingPermission = null
            permissionAllowed = permissionEnabled()
            if (request == null ||
                !remainsCurrent(request)
            ) {
                return@rememberLauncherForActivityResult
            }
            if (granted && permissionAllowed) {
                persist(request)
            } else {
                status = "Notifications are not allowed in system settings."
            }
        }

    Column(Modifier.fillMaxSize().padding(horizontal = 20.dp).padding(bottom = 20.dp)) {
        Column(
            Modifier.weight(1f).settingsTopScrollEdge { scroll.value.toFloat() }
                .verticalScroll(scroll).testTag("settings.pageScroll"),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            SettingsPageHeading(SettingsDestination.NOTIFICATIONS.localizedTitle())
            if (scopeReady) {
                Column(Modifier.fillMaxWidth().insetPanel()) {
                    NotificationToggleRow(
                        nativeText("Goal reminders"),
                        Icons.Filled.Notifications,
                        draftGoal.enabled,
                        !saving && (goalReady || draftGoal.enabled),
                        "settings.notifications.goal"
                    ) {
                        draftGoal = draftGoal.copy(enabled = it)
                        status = null
                    }
                    if (draftGoal.enabled) {
                        ProfileRowDivider()
                        NotificationToggleRow(
                            nativeText("Smart timing"),
                            Icons.Filled.Sync,
                            draftGoal.smart,
                            !saving,
                            "settings.notifications.smart"
                        ) {
                            draftGoal =
                                draftGoal.copy(smart = it)
                        }
                        ProfileRowDivider()
                        ProfileNavigationRow(
                            nativeText("Time"),
                            Icons.Filled.AccessTime,
                            "settings.notifications.goalTime",
                            draftGoal.time
                        ) { if (!saving) timePicker = "goal" }
                    }
                }
                if (!goalReady) {
                    Text(
                        nativeText("Set a reading goal on Home to use reminders."),
                        style = ChromeType.caption,
                        color = colors.textSecondary,
                        modifier = Modifier.padding(horizontal = 4.dp)
                    )
                } else if (draftGoal.enabled) {
                    if (selectedReadingDays.isNotEmpty()) {
                        Text(
                            selectedReadingDays,
                            style = ChromeType.caption,
                            color = colors.textSecondary,
                            modifier = Modifier.padding(horizontal = 4.dp)
                        )
                    }
                    Text(
                        stringResource(R.string.notification_smart_explanation),
                        style = ChromeType.caption,
                        color = colors.textSecondary,
                        modifier = Modifier.padding(horizontal = 4.dp)
                    )
                }
            }
            if (owner != null) {
                if (savedDaily != null) {
                    Column(Modifier.fillMaxWidth().insetPanel()) {
                        NotificationToggleRow(
                            stringResource(R.string.app_daily_hadith),
                            Icons.AutoMirrored.Filled.MenuBook,
                            draftDaily.enabled,
                            !saving && (app.push.isConfigured || draftDaily.enabled),
                            "settings.notificationsToggle"
                        ) {
                            draftDaily = draftDaily.copy(enabled = it)
                            status = null
                        }
                        if (draftDaily.enabled) {
                            ProfileRowDivider()
                            ProfileNavigationRow(
                                nativeText("Time"),
                                Icons.Filled.AccessTime,
                                "settings.notificationsTime",
                                draftDaily.time
                            ) { if (!saving) timePicker = "daily" }
                        }
                    }
                    if (!app.push.isConfigured) {
                        Text(
                            stringResource(R.string.profile_notifications_unavailable),
                            style = ChromeType.caption,
                            color = colors.textSecondary
                        )
                    }
                } else if (dailyLoadFailed) {
                    Text(
                        nativeText("Could not load notification settings."),
                        style = ChromeType.caption,
                        color = colors.textSecondary
                    )
                    TextButton(onClick = { reloadDaily++ }) { Text(nativeText("Retry")) }
                } else {
                    CircularProgressIndicator(Modifier.size(22.dp), strokeWidth = 2.dp)
                }
                if (notificationSyncFailed) {
                    Text(
                        nativeText("Could not save notification settings. Please try again."),
                        style = ChromeType.caption,
                        color = colors.textSecondary
                    )
                    TextButton(onClick = {
                        if (owner ==
                            currentLibrarySession()
                        ) {
                            scope.launch {
                                app.session.completeSignIn()
                                reloadDaily++
                            }
                        }
                    }) { Text(nativeText("Retry")) }
                }
            } else if (session == null) {
                Text(
                    nativeText("Sign in to receive the daily hadith on this device."),
                    style = ChromeType.caption,
                    color = colors.textSecondary,
                    modifier = Modifier.testTag("settings.notifications.signedOut")
                )
                TextButton(onClick = onShowSignIn) {
                    Text(nativeText("Sign in"), color = colors.accent)
                }
            }
            val canRequestGoalPermission =
                scopeReady && goalReady && savedGoal.enabled && draftGoal.enabled &&
                    !permissionAllowed && !triedGoalPermission && Build.VERSION.SDK_INT >= 33 &&
                    ContextCompat.checkSelfPermission(
                        context,
                        Manifest.permission.POST_NOTIFICATIONS
                    ) != PackageManager.PERMISSION_GRANTED
            if (canRequestGoalPermission) {
                val language = LocalConfiguration.current.locales[0].toLanguageTag()
                TextButton(
                    onClick = {
                        requestingGoalPermission = true
                        triedGoalPermission = true
                        goalPermissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
                    },
                    enabled = !saving && pendingPermission == null && !requestingGoalPermission,
                    modifier = Modifier.testTag("settings.notifications.allow")
                ) {
                    Text(
                        PreviewOnboardingCopy.get("Allow notifications", language),
                        color = colors.accent
                    )
                }
            } else if (!permissionAllowed && scopeReady &&
                (
                    draftGoal.enabled || draftDaily.enabled ||
                        status == "Notifications are not allowed in system settings."
                    )
            ) {
                Text(
                    nativeText("Notifications are not allowed in system settings."),
                    style = ChromeType.caption,
                    color = colors.textSecondary
                )
                TextButton(onClick = {
                    context.startActivity(
                        Intent(SystemSettings.ACTION_APP_NOTIFICATION_SETTINGS)
                            .putExtra(
                                SystemSettings.EXTRA_APP_PACKAGE,
                                context.packageName
                            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    )
                }) { Text(nativeText("Open Settings"), color = colors.accent) }
            }
            val stateLine = status ?: (pushState as? PushRegistrationState.Failed)?.message
            stateLine?.let {
                Text(
                    runtimeNoticeText(
                        it,
                        "Could not save notification settings. Please try again."
                    ),
                    style = ChromeType.caption,
                    color = colors.textSecondary
                )
            }
        }
        if (scopeReady) {
            com.hadithly.app.features.onboarding.PreviewPrimaryAction(
                text = nativeText("Save"),
                tag = "settings.notificationsSave",
                enabled = saving || dirty && (!goalDirty || !draftGoal.enabled || goalReady) &&
                    (!dailyDirty || !draftDaily.enabled || app.push.isConfigured),
                interactive = !saving && pendingPermission == null && !requestingGoalPermission,
                busy = saving,
                onClick = {
                    val request =
                        NotificationSaveRequest(
                            owner,
                            guest,
                            draftGoal,
                            draftDaily,
                            goalDirty,
                            dailyDirty
                        )
                    if (!remainsCurrent(request) || requestingGoalPermission) {
                        return@PreviewPrimaryAction
                    }
                    if (request.requiresPermission && Build.VERSION.SDK_INT >= 33 &&
                        ContextCompat.checkSelfPermission(
                            context,
                            Manifest.permission.POST_NOTIFICATIONS
                        ) !=
                        PackageManager.PERMISSION_GRANTED
                    ) {
                        pendingPermission = request
                        permissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
                    } else {
                        persist(request)
                    }
                }
            )
        }
    }

    timePicker?.let { target ->
        val time = if (target == "goal") draftGoal.time else draftDaily.time
        val parts = time.split(":").mapNotNull(String::toIntOrNull)
        key(target) {
            val picker =
                rememberTimePickerState(
                    initialHour = parts.getOrElse(0) {
                        8
                    },
                    initialMinute = parts.getOrElse(1) { 0 },
                    is24Hour = true
                )
            AlertDialog(
                onDismissRequest = { timePicker = null },
                confirmButton = {
                    TextButton(onClick = {
                        val selected = String.format(
                            java.util.Locale.ROOT,
                            "%02d:%02d",
                            picker.hour,
                            picker.minute
                        )
                        if (target == "goal") {
                            draftGoal = draftGoal.copy(time = selected)
                        } else {
                            draftDaily = draftDaily.copy(time = selected)
                        }
                        timePicker = null
                    }) { Text(nativeText("Done"), color = colors.accent) }
                },
                dismissButton = {
                    TextButton(onClick = {
                        timePicker = null
                    }) { Text(nativeText("Cancel"), color = colors.textSecondary) }
                },
                text = { TimePicker(state = picker) },
                containerColor = colors.surface
            )
        }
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
private fun SubscriptionDestination(onBack: () -> Unit) {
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
    val verifiedSession = session?.takeIf { it == currentLibrarySession() }
    val member = SettingsSubscription.showsMember(
        status,
        verifiedSession,
        verifiedSession?.let(app.purchases::hasVerifiedProFor) == true
    )
    if (member && verifiedSession != null) {
        com.hadithly.app.features.purchases.QuotaPaywallSheet(
            purchases = app.purchases,
            onDismiss = onBack,
            onUnlocked = {},
            entry = com.hadithly.app.features.purchases.PaywallEntry.General(verifiedSession),
            memberManagement = true,
            memberStatus = SettingsSubscription.verifiedMemberStatus(status, verifiedSession)
        )
        return
    }

    ScrollColumn(title = SettingsDestination.SUBSCRIPTION.localizedTitle()) {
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
                } else if (SettingsSubscription.canOpenOffer(
                        status,
                        verifiedSession,
                        verifiedSession?.let(app.purchases::hasVerifiedProFor) == true
                    )
                ) {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            nativeText(SettingsSubscription.displayName(status?.subscriptionTier)),
                            style = ChromeType.section,
                            color = colors.textPrimary,
                            modifier = Modifier.weight(1f)
                        )
                    }
                } else {
                    Text(
                        nativeText("Subscription details could not load"),
                        color = colors.textSecondary
                    )
                    TextButton(onClick = {
                        retry += 1
                    }) { Text(nativeText("Try again"), color = colors.interactive) }
                }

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
                    modifier = Modifier.testTag("settings.subscription.restore")
                ) {
                    Text(
                        nativeText(if (restoring) "Restoring…" else "la2.restore"),
                        color = colors.textPrimary
                    )
                }
                TextButton(onClick = {
                    uriHandler.openUri(
                        if (status?.store ==
                            "app_store"
                        ) {
                            "https://apps.apple.com/account/subscriptions"
                        } else {
                            SettingsLinks.PLAY_SUBSCRIPTIONS
                        }
                    )
                }) {
                    Text(stringResource(R.string.subscription_manage), color = colors.textSecondary)
                }
                SettingsDisclosure(
                    stringResource(R.string.profile_details),
                    stringResource(R.string.q2_manage),
                    inset = false
                )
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
    val guest =
        clerkReady && activeSession == null && Clerk.user == null && currentLibrarySession() == null
    val readingScopeValid = if (owner != null) {
        activity?.ownsVerifiedSession(owner) == true
    } else {
        guest && activity?.ownsVerifiedGuest() == true
    }
    var showReadingPrivacy by remember(owner, guest, readingScopeValid) { mutableStateOf(false) }
    val usagePreference by app.analytics.sharingPreference.collectAsStateWithLifecycle()
    var crashPreference by remember {
        mutableStateOf(com.hadithly.app.core.diagnostics.CrashReporting.hasConsent)
    }

    LaunchedEffect(activeSession?.id, activeSession?.user?.id) {
        exportScope = null
        exportNotice = null
        showExportConfirm = false
    }

    val saveDocument =
        rememberLauncherForActivityResult(
            ActivityResultContracts.CreateDocument("application/json")
        ) { uri ->
            val captured = exportScope
            exportScope = null
            if (uri == null || captured == null) {
                if (uri !=
                    null
                ) {
                    app.appScope.launch {
                        SettingsExport.removeFailedDocument(context.contentResolver, uri)
                    }
                }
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
                    val prepared = app.librarySync.preparePortableExport(
                        payload,
                        captured,
                        SettingsExport.fileName()
                    )
                    try {
                        val output =
                            context.contentResolver.openOutputStream(uri)
                                ?: error("Export is unavailable right now.")
                        output.use { app.librarySync.copyPreparedExport(prepared, it) }
                    } finally {
                        app.librarySync.discardPreparedExport(prepared)
                    }
                    val savedCount =
                        (payload["savedItems"] as? kotlinx.serialization.json.JsonArray)?.size ?: 0
                    val progressCount =
                        (payload["readingProgress"] as? kotlinx.serialization.json.JsonArray)?.size
                            ?: 0
                    completed = true
                    exportNotice =
                        "Export saved: $savedCount saved items, $progressCount reading positions."
                } catch (
                    cancelled: kotlinx.coroutines.CancellationException
                ) {
                    throw cancelled
                } catch (_: Exception) {
                    exportNotice = "Export failed. Please try again."
                } finally {
                    if (!completed) {
                        SettingsExport.removeFailedDocument(
                            context.contentResolver,
                            uri
                        )
                    }
                    exporting = false
                }
            }
        }

    ScrollColumn(title = SettingsDestination.PRIVACY_AND_DATA.localizedTitle()) {
        SettingsDisclosure(
            stringResource(R.string.la2_usage),
            nativeText(
                "Share basic app statistics to help improve Hadithly. Your reading text, notes and account details are never included. Turning this off clears pending statistics."
            ),
            tag = "settings.privacy.analytics",
            trailing = {
                Switch(
                    usagePreference,
                    onCheckedChange = app.analytics::setConsentPreference,
                    modifier = Modifier.testTag("settings.privacy.analytics.switch"),
                    colors = paletteSwitchColors()
                )
            }
        )
        SettingsDisclosure(
            stringResource(R.string.diagnostics_consent),
            nativeText(
                "Crash reports help us fix problems. They never include your reading text, notes or account details. Turning this off clears pending reports on this device."
            ),
            tag = "settings.privacy.crash",
            trailing = {
                Switch(
                    crashPreference,
                    onCheckedChange = {
                        com.hadithly.app.core.diagnostics.CrashReporting.setConsent(it)
                        crashPreference =
                            com.hadithly.app.core.diagnostics.CrashReporting.hasConsent
                    },
                    modifier = Modifier.testTag(
                        "settings.privacy.crash.switch"
                    ),
                    colors = paletteSwitchColors()
                )
            }
        )
        if (readingScopeValid && activity != null) {
            CardColumn {
                TextButton(
                    onClick = {
                        activity.refresh()
                        showReadingPrivacy = true
                    },
                    modifier = Modifier.fillMaxWidth().testTag("settings.privacy.reading")
                ) {
                    Text(stringResource(R.string.activity_track), color = colors.textPrimary)
                }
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
                    colors = ButtonDefaults.buttonColors(
                        containerColor = colors.interactive,
                        contentColor = colors.onInteractive
                    ),
                    modifier = Modifier.fillMaxWidth().testTag("settings.signin")
                ) { Text(nativeText("Sign in"), fontWeight = FontWeight.SemiBold) }
            }
        }
        owner?.let { account ->
            AccountDeletionSection(account, exporting || showExportConfirm, deletingAccount) {
                deletingAccount =
                    it
            }
        }
        CardColumn {
            PolicyRow(title = "Privacy Policy", onClick = {
                uriHandler.openUri(SettingsLinks.PRIVACY)
            })
            PolicyRow(title = "Terms of Use", onClick = { uriHandler.openUri(SettingsLinks.TERMS) })
        }
    }

    if (showReadingPrivacy && activity != null && readingScopeValid) {
        ReadingActivitySheet(
            progress = activity.progress, storageUnavailable = activity.storageUnavailable,
            optOutPending = activity.optOutPending, resetPending = activity.resetPending,
            onTracking = activity::setTracking, onReset = activity::reset, onDismiss = {
                showReadingPrivacy =
                    false
            },
            account = activity.isAccount, privacyOnly = true
        )
    }

    if (showExportConfirm) {
        AlertDialog(
            onDismissRequest = { if (!exporting) showExportConfirm = false },
            title = { Text(nativeText("Export your data?")) },
            text = {
                Text(
                    nativeText(
                        "The file contains only your portable data. You must be signed in; an expired session signs you in again first."
                    )
                )
            },
            confirmButton = {
                TextButton(
                    onClick = {
                        showExportConfirm = false
                        try {
                            val captured = exportScope ?: throw LibrarySyncFailure.SessionChanged
                            app.librarySync.capability(captured)
                            exporting = true
                            saveDocument.launch(SettingsExport.fileName())
                        } catch (_: Exception) {
                            exportNotice = "Export failed. Please try again."
                        }
                    }
                ) { Text(nativeText("Choose location")) }
            },
            dismissButton = {
                TextButton(onClick = {
                    showExportConfirm = false
                }) { Text(nativeText("Cancel"), color = colors.textSecondary) }
            },
            containerColor = colors.surface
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
        TextButton(
            enabled = !busy && !deleting,
            onClick = { pending = currentLibrarySession()?.takeIf { it == owner } },
            modifier = Modifier.fillMaxWidth().testTag("settings.deleteAccount")
        ) {
            Text(
                nativeText(if (deleting) "Deleting…" else "Delete account"),
                color = SemanticInk.error.on(colors.surface)
            )
        }
    }
    if (compact) {
        deleteControl()
    } else {
        CardColumn {
            deleteControl()
        }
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
internal fun AccountDeletionConfirmation(
    deleting: Boolean,
    onDismiss: () -> Unit,
    onDelete: () -> Unit
) {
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
            Column(
                Modifier.testTag("settings.deletionDialogText"),
                verticalArrangement = Arrangement.spacedBy(Spacing.md)
            ) {
                Text(
                    nativeText(SettingsDeletionCopy.MESSAGE),
                    modifier = Modifier.testTag("settings.deletionMessage"),
                    style = ChromeType.body,
                    color = colors.textSecondary
                )
                AccountDeletionWarning(style = ChromeType.body, color = colors.textSecondary)
            }
        }
    )
}

@Composable
private fun SettingsAccountConfirmSheet(
    title: String,
    icon: ImageVector,
    busy: Boolean,
    action: String,
    onDismiss: () -> Unit,
    onConfirm: () -> Unit,
    message: @Composable () -> Unit,
    destructive: Boolean = false,
    titleTag: String = "settings.signoutTitle",
    confirmTag: String = "settings.confirmSignout",
    cancelTag: String = "settings.cancelSignout"
) {
    val colors = LocalHadithlyColors.current
    val view = LocalView.current
    val maxMessageHeight = (LocalConfiguration.current.screenHeightDp * .40f).dp
    ModalBottomSheet(
        onDismissRequest = { if (!busy) onDismiss() },
        dragHandle = null,
        containerColor = rememberReaderSheetSurface(),
        sheetState = rememberModalBottomSheetState(
            skipPartiallyExpanded = true,
            confirmValueChange = { !busy || it != SheetValue.Hidden }
        )
    ) {
        BackHandler(enabled = busy) {}
        Column(
            Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 16.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Box(
                    Modifier.size(42.dp).wadiGlass(CircleShape, strength = .74f),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        icon,
                        null,
                        tint = if (destructive) colors.destructive else colors.textPrimary,
                        modifier = Modifier.size(22.dp)
                    )
                }
                Spacer(Modifier.weight(1f))
                IconButton(onClick = onDismiss, enabled = !busy, modifier = Modifier.size(44.dp)) {
                    Icon(Icons.Filled.Close, nativeText("Close"), tint = colors.textPrimary)
                }
            }
            Text(
                title,
                style = ChromeType.title.copy(fontWeight = FontWeight.Bold),
                color = colors.textPrimary,
                modifier = Modifier.testTag(titleTag)
            )
            Column(
                Modifier.fillMaxWidth().heightIn(
                    max = maxMessageHeight
                ).verticalScroll(rememberScrollState())
            ) {
                message()
            }
            Button(
                onClick = {
                    view.performAppHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                    onConfirm()
                },
                enabled = !busy,
                shape = CircleShape,
                modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp).testTag(confirmTag),
                colors = ButtonDefaults.buttonColors(
                    containerColor = if (destructive) {
                        SemanticInk.destructiveActionFill
                    } else {
                        colors.interactive
                    },
                    contentColor = if (destructive) {
                        MaterialTheme.colorScheme.onError
                    } else {
                        colors.onInteractive
                    }
                )
            ) {
                Text(action, fontWeight = FontWeight.SemiBold)
            }
            Button(
                onClick = onDismiss,
                enabled = !busy,
                shape = CircleShape,
                colors = ButtonDefaults.buttonColors(
                    containerColor = colors.surfaceElevated,
                    contentColor = colors.textPrimary
                ),
                modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp).testTag(cancelTag)
            ) {
                Text(nativeText("Cancel"))
            }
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
    val context = LocalContext.current
    val feedback = feedbackSettingsAccess()
    var emailUnavailable by remember { mutableStateOf(false) }
    ScrollColumn(title = SettingsDestination.HELP_AND_SUPPORT.localizedTitle()) {
        Column(Modifier.fillMaxWidth().insetPanel()) {
            if (feedback != null) {
                ProfileNavigationRow(
                    stringResource(R.string.feedback_manual_title),
                    Icons.Filled.Feedback,
                    "settings.row.feedback",
                    onClick = feedback.feedback
                )
                ProfileRowDivider()
                ProfileNavigationRow(
                    nativeText("Report a translation issue"),
                    Icons.Filled.Translate,
                    "settings.help.translation"
                ) {
                    feedback.translation(null)
                }
                ProfileRowDivider()
                ProfileNavigationRow(
                    stringResource(R.string.beta_send),
                    Icons.Filled.BugReport,
                    "settings.row.betaFeedback",
                    onClick = feedback.report
                )
                ProfileRowDivider()
            }
            ProfileNavigationRow(
                stringResource(R.string.support_email_us),
                Icons.Filled.Mail,
                "settings.help.email",
                external = true
            ) {
                emailUnavailable = runCatching {
                    context.startActivity(
                        Intent(
                            Intent.ACTION_SENDTO,
                            android.net.Uri.parse("mailto:${SettingsLinks.SUPPORT_EMAIL}")
                        )
                    )
                }.isFailure
            }
        }
        if (emailUnavailable) {
            Text(
                stringResource(R.string.support_email_unavailable),
                color = LocalHadithlyColors.current.textSecondary,
                style = ChromeType.caption
            )
            SelectionContainer {
                Text(
                    SettingsLinks.SUPPORT_EMAIL,
                    style = ChromeType.body,
                    color = LocalHadithlyColors.current.textPrimary
                )
            }
        }
        if (feedback ==
            null
        ) {
            Text(
                stringResource(R.string.feedback_unavailable),
                color = LocalHadithlyColors.current.textSecondary,
                style = ChromeType.caption,
                modifier = Modifier.padding(Spacing.lg)
            )
        }
    }
}

@Composable
private fun AboutLegalDestination(onAcknowledgements: () -> Unit) {
    val colors = LocalHadithlyColors.current
    val uriHandler = LocalUriHandler.current
    val context = LocalContext.current
    val resources = LocalResources.current
    val configuration = LocalConfiguration.current
    val icon = remember(context, resources, configuration) {
        runCatching {
            resources.getDrawable(
                LauncherIconController(context).current()?.iconResource ?: R.mipmap.ic_launcher,
                context.theme
            )?.toBitmap(256, 256)?.asImageBitmap()
        }.getOrNull()
    }
    ScrollColumn(title = SettingsDestination.ABOUT_AND_LEGAL.localizedTitle()) {
        Column(
            Modifier.fillMaxWidth().padding(vertical = 30.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            if (icon !=
                null
            ) {
                Image(icon, null, Modifier.size(108.dp).clip(RoundedCornerShape(25.dp)))
            }
            HadithlyWordmark(color = colors.textPrimary, modifier = Modifier.width(128.dp))
            Text(
                "${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})",
                style = ChromeType.caption,
                color = colors.textSecondary
            )
        }
        Column(Modifier.fillMaxWidth().insetPanel()) {
            ProfileNavigationRow(
                nativeText("Terms of Use"),
                Icons.Filled.Description,
                "settings.about.terms"
            ) {
                uriHandler.openUri(SettingsLinks.TERMS)
            }
            ProfileRowDivider()
            ProfileNavigationRow(
                nativeText("Privacy Policy"),
                Icons.Filled.Lock,
                "settings.about.privacy"
            ) {
                uriHandler.openUri(SettingsLinks.PRIVACY)
            }
            ProfileRowDivider()
            ProfileNavigationRow(
                stringResource(R.string.profile_acknowledgements),
                Icons.Filled.Info,
                "settings.about.acknowledgements",
                onClick = onAcknowledgements
            )
        }
    }
}

@Composable
private fun AcknowledgementsDestination() {
    val colors = LocalHadithlyColors.current
    val uriHandler = LocalUriHandler.current
    ScrollColumn(title = stringResource(R.string.profile_acknowledgements)) {
        CardColumn {
            Text("Ambiment", style = ChromeType.section, color = colors.textPrimary)
            Text("Kevin MacLeod", style = ChromeType.label, color = colors.textSecondary)
            PolicyRow("CC BY 4.0", {
                uriHandler.openUri("https://creativecommons.org/licenses/by/4.0/")
            })
        }
        CardColumn {
            Text(
                "Samsung S26 Ultra – Sagar Modi (@modis1761)",
                style = ChromeType.section,
                color = colors.textPrimary
            )
            Text(
                stringResource(R.string.profile_model_modified),
                style = ChromeType.label,
                color = colors.textSecondary
            )
            PolicyRow("CC BY 4.0", {
                uriHandler.openUri("https://creativecommons.org/licenses/by/4.0/")
            })
        }
        CardColumn {
            Text(
                "Sora, Literata, Noto Sans, Noto Naskh Arabic, Amiri, Scheherazade New",
                style = ChromeType.label,
                color = colors.textPrimary
            )
            PolicyRow("SIL OFL 1.1", { uriHandler.openUri("https://openfontlicense.org/") })
        }
        CardColumn {
            Text(
                "MaterialGlass – Rikin Marfatia",
                style = ChromeType.label,
                color = colors.textPrimary
            )
            PolicyRow("MIT", { uriHandler.openUri("https://opensource.org/license/mit") })
        }
        CardColumn {
            PolicyRow(stringResource(R.string.profile_acknowledgements), {
                uriHandler.openUri("https://hadithly.app/credits/")
            })
        }
    }
}

// ── Shared layout ──────────────────────────────────────────────────────────

@Composable
private fun SettingsDisclosure(
    title: String,
    detail: String,
    inset: Boolean = true,
    tag: String = "settings.disclosure",
    trailing: (@Composable () -> Unit)? = null
) {
    val colors = LocalHadithlyColors.current
    var expanded by remember { mutableStateOf(false) }
    Column(
        Modifier.fillMaxWidth().then(
            if (inset) Modifier.insetPanel().padding(horizontal = 16.dp) else Modifier
        )
    ) {
        Row(
            Modifier.fillMaxWidth().heightIn(min = 48.dp).clickable {
                expanded = !expanded
            }.testTag(tag),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Text(
                title,
                style = ChromeType.label,
                color = colors.textPrimary,
                modifier = Modifier.weight(1f)
            )
            Icon(
                if (expanded) Icons.Filled.ExpandLess else Icons.Filled.ExpandMore,
                null,
                tint = colors.textSecondary
            )
            trailing?.invoke()
        }
        if (expanded) {
            Text(
                detail,
                style = ChromeType.label,
                color = colors.textSecondary,
                modifier = Modifier.padding(bottom = 14.dp)
            )
        }
    }
}

@Composable
private fun ScrollColumn(
    scrollState: ScrollState = rememberScrollState(),
    title: String? = null,
    content: @Composable androidx.compose.foundation.layout.ColumnScope.() -> Unit
) {
    Column(
        verticalArrangement = Arrangement.spacedBy(Spacing.md),
        modifier = Modifier.fillMaxSize()
            .settingsTopScrollEdge { scrollState.value.toFloat() }
            .verticalScroll(scrollState).testTag("settings.pageScroll")
            .padding(horizontal = 20.dp).padding(bottom = 28.dp)
    ) {
        if (title != null) SettingsPageHeading(title)
        content()
    }
}

@Composable
private fun CardColumn(
    content: @Composable androidx.compose.foundation.layout.ColumnScope.() -> Unit
) {
    val colors = LocalHadithlyColors.current
    Column(
        verticalArrangement = Arrangement.spacedBy(Spacing.md),
        modifier = Modifier.fillMaxWidth().insetPanel().padding(
            horizontal = 16.dp,
            vertical = 14.dp
        ),
        content = content
    )
}

@Composable
internal fun SettingsSingleChoiceRow(
    label: String,
    selected: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    flag: String? = null,
    transientPress: Boolean = false
) {
    val colors = LocalHadithlyColors.current
    val hapticView = LocalView.current
    val choose = {
        if (!selected) hapticView.performAppHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
        onClick()
    }
    val choiceModifier = if (transientPress) {
        val interactions = remember { MutableInteractionSource() }
        val pressed by interactions.collectIsPressedAsState()
        val motion = rememberMotionAllowed()
        val alpha by animateFloatAsState(
            if (pressed) .095f else 0f,
            tween(if (motion) if (pressed) 75 else 120 else 0),
            label = "language press"
        )
        Modifier.clip(RoundedCornerShape(14.dp)).background(colors.textPrimary.copy(alpha = alpha))
            .selectable(
                selected = selected,
                interactionSource = interactions,
                indication = null,
                role = androidx.compose.ui.semantics.Role.RadioButton,
                onClick = choose
            )
    } else {
        Modifier.selectable(
            selected = selected,
            onClick = choose,
            role = androidx.compose.ui.semantics.Role.RadioButton
        )
    }
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = modifier
            .fillMaxWidth()
            .heightIn(min = 48.dp)
            .then(choiceModifier)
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
internal fun SettingsDestination.localizedTitle(): String = stringResource(
    when (this) {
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
        SettingsDestination.HELP_AND_SUPPORT -> R.string.beta_support
        SettingsDestination.ABOUT_AND_LEGAL -> R.string.settings_about_legal
    }
)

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
        modifier = Modifier.padding(
            start = 4.dp,
            top = 4.dp,
            bottom = 7.dp
        ).testTag("settings.group.header")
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
