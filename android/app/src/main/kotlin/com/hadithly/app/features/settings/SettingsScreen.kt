@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package com.hadithly.app.features.settings

import android.Manifest
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings as SystemSettings
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.NavigateNext
import androidx.compose.material.icons.automirrored.filled.OpenInNew
import androidx.compose.material.icons.filled.Download
import androidx.compose.material.icons.filled.Help
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.Language
import androidx.compose.material.icons.filled.Lock
import androidx.compose.material.icons.filled.MenuBook
import androidx.compose.material.icons.filled.Notifications
import androidx.compose.material.icons.filled.Palette
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.Star
import androidx.compose.material.icons.filled.TextFields
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TimePicker
import androidx.compose.material3.rememberTimePickerState
import androidx.compose.runtime.Composable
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
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.core.content.ContextCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.clerk.api.Clerk
import com.clerk.api.network.model.error.ClerkErrorResponse
import com.clerk.api.network.serialization.ClerkResult
import com.clerk.api.user.User
import com.clerk.api.user.update
import com.hadithly.app.BuildConfig
import com.hadithly.app.R
import com.hadithly.app.core.data.Collections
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
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.HadithlyColors
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.SemanticInk
import com.hadithly.app.core.theme.Spacing
import com.hadithly.app.core.theme.paletteSwitchColors
import com.hadithly.app.features.main.RootTabHeading
import com.hadithly.app.features.main.mainTabContentPadding
import com.hadithly.app.features.main.rememberApp
import com.hadithly.app.features.purchases.QuotaPaywallSheet
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.flow.filter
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
fun SettingsScreen(onShowSignIn: () -> Unit) {
    var route by remember { mutableStateOf<SettingsDestination?>(null) }
    val rootScrollState = rememberScrollState()
    BackHandler(enabled = route != null) { route = null }
    val destination = route
    if (destination == null) {
        SettingsRoot(
            scrollState = rootScrollState,
            onOpen = { route = it },
            onShowSignIn = onShowSignIn
        )
    } else {
        SettingsDestinationScreen(destination = destination, onBack = { route = null }, onShowSignIn = onShowSignIn)
    }
}

@Composable
private fun SettingsDestinationScreen(
    destination: SettingsDestination,
    onBack: () -> Unit,
    onShowSignIn: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    Column(Modifier.fillMaxSize().background(colors.background)) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            modifier = Modifier.fillMaxWidth().padding(
                horizontal = Spacing.xs,
                vertical = Spacing.xs
            )
        ) {
            IconButton(onClick = onBack) {
                Icon(
                    Icons.AutoMirrored.Filled.ArrowBack,
                    contentDescription = nativeText("Back"),
                    tint = colors.textPrimary
                )
            }
            Text(destination.localizedTitle(), style = ChromeType.title, color = colors.textPrimary)
        }
        when (destination) {
            SettingsDestination.PROFILE -> ProfileDestination()
            SettingsDestination.APPEARANCE -> AppearanceDestination()
            SettingsDestination.APP_LANGUAGE -> AppLanguageDestination()
            SettingsDestination.HADITH_TRANSLATION -> TranslationLanguageDestination()
            SettingsDestination.READING_AND_TYPE -> ReadingTypeDestination()
            SettingsDestination.OFFLINE_STORAGE -> OfflineStorageDestination()
            SettingsDestination.NOTIFICATIONS -> NotificationDestination()
            SettingsDestination.SUBSCRIPTION -> SubscriptionDestination()
            SettingsDestination.PRIVACY_AND_DATA -> PrivacyDataDestination(onShowSignIn)
            SettingsDestination.HELP_AND_SUPPORT -> HelpSupportDestination()
            SettingsDestination.ABOUT_AND_LEGAL -> AboutLegalDestination()
        }
    }
}

@Composable
private fun SettingsRoot(
    scrollState: ScrollState,
    onOpen: (SettingsDestination) -> Unit,
    onShowSignIn: () -> Unit
) {
    val app = rememberApp()
    val colors = LocalHadithlyColors.current
    val preferences by app.preferences.preferences.collectAsStateWithLifecycle()
    val syncSummary by app.session.syncSummary.collectAsStateWithLifecycle()
    val activeSession by Clerk.sessionFlow.collectAsStateWithLifecycle()
    val signedIn = activeSession?.status == com.clerk.api.session.Session.SessionStatus.ACTIVE
    val scope = rememberCoroutineScope()
    var subscriptionTier by remember(signedIn) { mutableStateOf<String?>(null) }
    val notificationsOn by app.settings.dailyNotificationEnabled.collectAsStateWithLifecycle()
    val notificationTime by app.settings.dailyNotificationTime.collectAsStateWithLifecycle()
    val notificationsStatus = if (!signedIn) {
        null
    } else if (notificationsOn) {
        notificationTime
    } else {
        nativeText("Off")
    }
    LaunchedEffect(signedIn) {
        subscriptionTier = if (signedIn) {
            runCatching { app.repository.getSubscriptionStatus()?.subscriptionTier }.getOrNull()
        } else {
            null
        }
    }

    Column(
        verticalArrangement = Arrangement.spacedBy(Spacing.md),
        modifier = Modifier
            .fillMaxSize()
            .background(colors.background)
            .verticalScroll(scrollState)
            .padding(mainTabContentPadding(PaddingValues(Spacing.lg)))
    ) {
        RootTabHeading(stringResource(R.string.app_settings), Modifier.padding(bottom = Spacing.xs))
        if (signedIn) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier
                    .fillMaxWidth()
                    .background(colors.surface, ChromeShapes.panel)
                    .clickable { onOpen(SettingsDestination.PROFILE) }
                    .testTag(SettingsDestination.PROFILE.testTag)
                    .padding(Spacing.lg)
            ) {
                ProfileBadge(Modifier.size(44.dp))
                Spacer(Modifier.size(12.dp))
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(accountName(), style = ChromeType.section, color = colors.textPrimary)
                    val email = Clerk.user?.emailAddresses?.firstOrNull {
                        it.id ==
                            Clerk.user?.primaryEmailAddressId
                    }?.emailAddress
                    Text(
                        email ?: nativeText("View profile, picture, and name"),
                        style = ChromeType.caption,
                        color = colors.textSecondary
                    )
                }
                Icon(Icons.AutoMirrored.Filled.NavigateNext, null, tint = colors.textSecondary)
            }
            syncSummary?.let { SettingsSyncNotice() }
        } else {
            CardColumn {
                Row(
                    Modifier.fillMaxWidth().clickable(
                        onClick = onShowSignIn
                    ).padding(vertical = Spacing.sm).testTag("settings.signin"),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(Spacing.md)
                ) {
                    Icon(
                        Icons.Filled.Person,
                        null,
                        tint = colors.textSecondary,
                        modifier = Modifier.size(32.dp)
                    )
                    Column(
                        Modifier.weight(1f),
                        verticalArrangement = Arrangement.spacedBy(Spacing.xs)
                    ) {
                        Text(
                            nativeText("Sign in"),
                            style = ChromeType.section,
                            color = colors.textPrimary
                        )
                        Text(
                            nativeText("Sync bookmarks and notes across devices."),
                            style = ChromeType.label,
                            color = colors.textSecondary
                        )
                    }
                    Icon(Icons.AutoMirrored.Filled.NavigateNext, null, tint = colors.textSecondary)
                }
            }
        }

        SettingsGroup(
            header = "Reading",
            rows = listOf(
                SettingsDestination.APPEARANCE to null,
                SettingsDestination.APP_LANGUAGE to languageName(preferences.uiLocale),
                SettingsDestination.HADITH_TRANSLATION to
                    languageName(preferences.translationLocale),
                SettingsDestination.READING_AND_TYPE to null
            ),
            onOpen
        )
        SettingsGroup(
            header = "Library",
            rows = listOf(
                SettingsDestination.OFFLINE_STORAGE to null,
                SettingsDestination.NOTIFICATIONS to notificationsStatus,
                SettingsDestination.SUBSCRIPTION to
                    nativeText(SettingsSubscription.displayName(subscriptionTier))
            ),
            onOpen
        )
        SettingsGroup(
            header = "Support",
            rows = listOf(
                SettingsDestination.PRIVACY_AND_DATA to null,
                SettingsDestination.HELP_AND_SUPPORT to null,
                SettingsDestination.ABOUT_AND_LEGAL to null
            ),
            onOpen
        )

        if (signedIn) {
            TextButton(
                onClick = { scope.launch { Clerk.auth.signOut() } },
                modifier = Modifier.testTag("settings.signout")
            ) { Text(nativeText("Sign out"), color = colors.textPrimary) }
        }
        Spacer(Modifier.size(16.dp))
    }
}

@Composable
private fun accountName(): String {
    val user = Clerk.user
    val full = listOfNotNull(user?.firstName?.trim(), user?.lastName?.trim())
        .filter { it.isNotEmpty() }.joinToString(" ")
    return settingsAccountLabel(full.ifEmpty { user?.username })
}

private fun languageName(code: String): String? =
    SupportedLanguages.all.firstOrNull { it.first == code }?.second

@Composable
private fun SettingsGroup(
    header: String,
    rows: List<Pair<SettingsDestination, String?>>,
    onOpen: (SettingsDestination) -> Unit
) {
    val colors = LocalHadithlyColors.current
    Column(modifier = Modifier.fillMaxWidth()) {
        SettingsGroupHeader(header)
        Column(modifier = Modifier.fillMaxWidth().background(colors.surface, ChromeShapes.panel)) {
            rows.forEachIndexed { index, (destination, detail) ->
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier
                        .fillMaxWidth()
                        .clickable { onOpen(destination) }
                        .testTag(destination.testTag)
                        .heightIn(min = 52.dp)
                        .padding(horizontal = Spacing.lg, vertical = Spacing.md)
                ) {
                    SettingsIcon(destination)
                    Spacer(Modifier.size(14.dp))
                    Text(
                        destination.localizedTitle(),
                        style = ChromeType.body,
                        color = colors.textPrimary,
                        modifier = Modifier.weight(1f)
                    )
                    detail?.let { Text(it, style = ChromeType.label, color = colors.textSecondary) }
                    Icon(
                        Icons.AutoMirrored.Filled.NavigateNext,
                        null,
                        tint = colors.textSecondary,
                        modifier = Modifier.size(18.dp)
                    )
                }
                if (index < rows.lastIndex) {
                    HorizontalDivider(
                        color = colors.surfaceElevated,
                        thickness = 0.75.dp,
                        modifier = Modifier.padding(start = 52.dp)
                    )
                }
            }
        }
    }
}

@Composable
private fun SettingsIcon(destination: SettingsDestination) {
    val colors = LocalHadithlyColors.current
    val icon: ImageVector = when (destination) {
        SettingsDestination.PROFILE -> Icons.Filled.Person
        SettingsDestination.APPEARANCE -> Icons.Filled.Palette
        SettingsDestination.APP_LANGUAGE -> Icons.Filled.Language
        SettingsDestination.HADITH_TRANSLATION -> Icons.Filled.MenuBook
        SettingsDestination.READING_AND_TYPE -> Icons.Filled.TextFields
        SettingsDestination.OFFLINE_STORAGE -> Icons.Filled.Download
        SettingsDestination.NOTIFICATIONS -> Icons.Filled.Notifications
        SettingsDestination.SUBSCRIPTION -> Icons.Filled.Star
        SettingsDestination.PRIVACY_AND_DATA -> Icons.Filled.Lock
        SettingsDestination.HELP_AND_SUPPORT -> Icons.Filled.Help
        SettingsDestination.ABOUT_AND_LEGAL -> Icons.Filled.Info
    }
    Icon(icon, null, tint = colors.textPrimary, modifier = Modifier.size(22.dp))
}

@Composable
private fun ProfileBadge(modifier: Modifier = Modifier) {
    val colors = LocalHadithlyColors.current
    Box(modifier.background(colors.surfaceElevated, CircleShape), contentAlignment = Alignment.Center) {
        val initial = accountName().trim().firstOrNull()?.uppercase() ?: "H"
        Text(initial.toString(), style = ChromeType.section, color = colors.textSecondary)
    }
}

// ── Profile ────────────────────────────────────────────────────────────────

@Composable
private fun ProfileDestination() {
    val colors = LocalHadithlyColors.current
    val scope = rememberCoroutineScope()
    var firstName by remember { mutableStateOf(Clerk.user?.firstName.orEmpty()) }
    var lastName by remember { mutableStateOf(Clerk.user?.lastName.orEmpty()) }
    var username by remember { mutableStateOf(Clerk.user?.username.orEmpty()) }
    var notice by remember { mutableStateOf<String?>(null) }
    var saving by remember { mutableStateOf(false) }

    ScrollColumn {
        CardColumn {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(Spacing.md)
            ) {
                ProfileBadge(Modifier.size(56.dp))
                Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    Text(accountName(), style = ChromeType.section, color = colors.textPrimary)
                    val email = Clerk.user?.emailAddresses?.firstOrNull {
                        it.id ==
                            Clerk.user?.primaryEmailAddressId
                    }?.emailAddress
                    email?.let {
                        Text(it, style = ChromeType.caption, color = colors.textSecondary)
                    }
                    if (Clerk.user?.hasImage != true) {
                        Text(
                            nativeText("Avatar is set by your sign-in method."),
                            style = ChromeType.caption,
                            color = colors.textSecondary
                        )
                    }
                }
            }
        }
        CardColumn {
            Text(nativeText("Name"), style = ChromeType.section, color = colors.textPrimary)
            OutlinedTextField(value = firstName, onValueChange = {
                firstName = it
            }, label = { Text(nativeText("First name")) }, singleLine = true, enabled = !saving)
            OutlinedTextField(value = lastName, onValueChange = {
                lastName = it
            }, label = { Text(nativeText("Last name")) }, singleLine = true, enabled = !saving)
            Button(
                enabled = !saving,
                onClick = {
                    saving = true
                    scope.launch {
                        val result = Clerk.user?.update(
                            User.UpdateParams(
                                firstName = firstName.trim(),
                                lastName = lastName.trim()
                            )
                        )
                        saving = false
                        notice =
                            if (result is ClerkResult.Success<*>) ProfileNotice.NAME_SAVED.source else ProfileNotice.NAME_FAILED.source
                    }
                },
                modifier = Modifier.fillMaxWidth().testTag("settings.profile.saveName")
            ) { Text(nativeText("Save name")) }
        }
        CardColumn {
            Text(nativeText("Username"), style = ChromeType.section, color = colors.textPrimary)
            Text(
                nativeText(
                    "Usernames start with a letter and use letters, numbers, and underscores."
                ),
                style = ChromeType.label,
                color = colors.textSecondary
            )
            OutlinedTextField(value = username, onValueChange = {
                username = it
            }, label = { Text(nativeText("Username")) }, singleLine = true, enabled = !saving)
            Button(
                enabled = !saving && username.trim().length >= 3,
                onClick = {
                    saving = true
                    scope.launch {
                        val result = Clerk.user?.update(
                            User.UpdateParams(username = username.trim())
                        )
                        saving = false
                        notice =
                            if (result is ClerkResult.Success<*>) {
                                ProfileNotice.USERNAME_SAVED.source
                            } else {
                                profileUsernameFailure(
                                    result as? ClerkResult.Failure<ClerkErrorResponse>
                                ).source
                            }
                    }
                },
                modifier = Modifier.fillMaxWidth().testTag("settings.profile.saveUsername")
            ) { Text(nativeText("Save username")) }
        }
        notice?.let { ProfileStatusNotice(it) }
    }
}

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
    onReaderTheme: (ReaderTheme) -> Unit
) {
    val colors = LocalHadithlyColors.current
    ScrollColumn {
        CardColumn {
            Text(
                nativeText("App appearance"),
                style = ChromeType.section,
                color = colors.textPrimary
            )
            Text(
                nativeText("Applies across the app. The reader previews each theme live."),
                style = ChromeType.caption,
                color = colors.textSecondary
            )
            ReaderTheme.entries.forEach { theme ->
                SettingsSingleChoiceRow(
                    label = nativeText(themeLabel(theme)),
                    selected = theme == preferences.appTheme,
                    onClick = { onAppTheme(theme) },
                    modifier = Modifier.testTag("settings.appearance.${theme.wire}")
                )
            }
        }
        CardColumn {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier.fillMaxWidth().heightIn(min = 56.dp)
                    .toggleable(
                        value = preferences.usesSeparateReaderTheme,
                        role = androidx.compose.ui.semantics.Role.Switch,
                        onValueChange = onSeparateReaderTheme
                    )
                    .testTag("settings.appearance.separateReader")
            ) {
                Column(Modifier.weight(1f).padding(end = Spacing.md)) {
                    Text(nativeText("Use a separate reader appearance"), color = colors.textPrimary)
                    Text(
                        nativeText("When off, the reader follows app appearance."),
                        style = ChromeType.caption,
                        color = colors.textSecondary
                    )
                }
                Switch(
                    checked = preferences.usesSeparateReaderTheme,
                    onCheckedChange = null,
                    colors = paletteSwitchColors()
                )
            }
        }
        if (preferences.usesSeparateReaderTheme) {
            CardColumn {
                Text(
                    nativeText("Reader appearance"),
                    style = ChromeType.section,
                    color = colors.textPrimary
                )
                ReaderTheme.entries.forEach { theme ->
                    SettingsSingleChoiceRow(
                        label = nativeText(themeLabel(theme)),
                        selected = theme == preferences.readerTheme,
                        onClick = { onReaderTheme(theme) },
                        modifier = Modifier.testTag("settings.appearance.reader.${theme.wire}")
                    )
                }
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
    LanguageList(title = stringResource(R.string.settings_app_language), selection = preferences.uiLocale, prefix = "settings.uiLanguage", onSelect = app.preferences::setUILocale)
}

@Composable
private fun TranslationLanguageDestination() {
    val app = rememberApp()
    val preferences by app.preferences.preferences.collectAsStateWithLifecycle()
    LanguageList(title = stringResource(R.string.settings_hadith_translation), selection = preferences.translationLocale, prefix = "settings.language", onSelect = app.preferences::setTranslationLocale)
}

@Composable
private fun LanguageList(title: String, selection: String, prefix: String, onSelect: (String) -> Unit) {
    val colors = LocalHadithlyColors.current
    ScrollColumn {
        CardColumn {
            Text(title, style = ChromeType.section, color = colors.textPrimary)
            SupportedLanguages.all.forEach { (code, name) ->
                SettingsSingleChoiceRow(
                    label = name,
                    flag = SupportedLanguages.flag(code),
                    selected = code == selection,
                    onClick = { onSelect(code) },
                    modifier = Modifier.testTag("$prefix.$code"),
                )
            }
            Text(
                pluralStringResource(R.plurals.settings_languages_available, SupportedLanguages.all.size, SupportedLanguages.all.size),
                style = ChromeType.caption,
                color = colors.textSecondary,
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
            PreferenceSwitch(
                stringResource(R.string.saved_confirm_removal),
                app.savedSafety.confirmsRemoval,
                "settings.confirmSavedRemoval"
            ) {
                app.savedSafety.confirmsRemoval =
                    it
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
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        nativeText("Wi-Fi only"),
                        style = ChromeType.label,
                        color = colors.textPrimary,
                        modifier = Modifier.weight(1f)
                    )
                    Switch(
                        checked = store.isWifiOnly(),
                        onCheckedChange = { store.setWifiOnly(it) },
                        modifier = Modifier.testTag("settings.offline.wifiOnly"),
                        colors = paletteSwitchColors()
                    )
                }
                TextButton(
                    onClick = { showLearnMore = true },
                    modifier = Modifier.testTag("settings.offline.learnMore")
                ) { Text(nativeText("How offline works"), color = colors.accent) }
                actionNotice?.let {
                    Text(it, style = ChromeType.caption, color = colors.textSecondary)
                }
                store.lastError?.let { OfflineStatusNotice(it) }
                Text(
                    nativeText(
                        "Base Arabic files plus a translation pack for your language. Every file is checksummed and licensed before it activates. The previous copy stays readable until the replacement and your saved positions check out."
                    ),
                    style = ChromeType.caption,
                    color = colors.textSecondary
                )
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
                            context.cacheDir.listFiles()?.forEach {
                                if (it.name !=
                                    "clerk"
                                ) {
                                    it.deleteRecursively()
                                }
                            }
                        }
                        notice = "Temporary cache cleared."
                        refreshSize()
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
private fun OfflineCollectionRow(
    slug: String,
    name: String,
    locale: String,
    progressMap: Map<String, Double>,
    onUpdate: () -> Unit,
    onNotice: (String) -> Unit
) {
    val colors = LocalHadithlyColors.current
    val app = rememberApp()
    val store = app.offline
    val resources = androidx.compose.ui.platform.LocalResources.current
    val scope = rememberCoroutineScope()
    val layered = store.isLayeredCollection(slug)
    val status = if (layered) store.layeredStatus(slug) else store.status(slug, locale)
    LaunchedEffect(slug, locale, layered) {
        if (layered) store.updateLayeredInstallStatus(slug, locale)
    }
    fun report(result: OfflineEnqueueResult) {
        if (result is OfflineEnqueueResult.Blocked) {
            onNotice(
                resources.offlineNoticeText(result.reason)
            )
        }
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
            color = colors.textSecondary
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
                modifier = Modifier.fillMaxWidth().testTag("settings.offline.$slug.progress")
            )
        }
        if (layered && status is OfflineCollectionStatus.Active) {
            for (translation in store.managedLayeredTranslations(slug)) {
                val edition = translation.layer.manifest.edition
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        "${edition.publisher} · ${translation.layer.manifest.locale} · ${edition.revision}",
                        modifier = Modifier.weight(1f),
                        color = colors.textSecondary,
                        style = ChromeType.label
                    )
                    if (translation.canRollback) {
                        TextButton(onClick = {
                            scope.launch { store.rollbackLayered(slug, locale, translation) }
                        }) { Text(nativeText("Roll back"), color = colors.accent) }
                    }
                    TextButton(onClick = {
                        scope.launch { store.removeLayered(slug, locale, translation) }
                    }) { Text(nativeText("Remove"), color = colors.destructive) }
                }
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(Spacing.xs)) {
            if (layered) {
                when (status) {
                    is OfflineCollectionStatus.Downloading,
                    OfflineCollectionStatus.Verifying -> TextButton(
                        onClick = { store.pauseLayered(slug) },
                        modifier = Modifier.testTag("settings.offline.$slug.pause")
                    ) { Text(nativeText("Pause"), color = colors.accent) }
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
                                Text(label, color = colors.accent)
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
                                Text(label, color = colors.accent)
                            }
                        }
                        if (store.canRollbackLayered(slug)) {
                            TextButton(
                                onClick = { scope.launch { store.rollbackLayered(slug, locale) } }
                            ) { Text(nativeText("Roll back"), color = colors.accent) }
                        }
                        if (status is OfflineCollectionStatus.Active) {
                            TextButton(onClick = {
                                scope.launch { store.removeLayered(slug, locale) }
                            }) {
                                Text(nativeText("Remove"), color = colors.destructive)
                            }
                        }
                    }
                }
                return@Row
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
                        modifier = Modifier.testTag("settings.offline.$slug.download")
                    ) { Text(nativeText("Download"), color = colors.accent) }
                }
                is OfflineCollectionStatus.Queued, is OfflineCollectionStatus.Downloading -> {
                    TextButton(
                        onClick = { store.pause(slug) },
                        modifier = Modifier.testTag("settings.offline.$slug.pause")
                    ) { Text(nativeText("Pause"), color = colors.accent) }
                    TextButton(
                        onClick = { store.cancel(slug) },
                        modifier = Modifier.testTag("settings.offline.$slug.cancel")
                    ) { Text(nativeText("Cancel"), color = colors.accent) }
                }
                is OfflineCollectionStatus.Paused -> {
                    TextButton(
                        onClick = { store.retry(slug) },
                        modifier = Modifier.testTag("settings.offline.$slug.resume")
                    ) { Text(nativeText("Resume"), color = colors.accent) }
                    TextButton(
                        onClick = { store.cancel(slug) },
                        modifier = Modifier.testTag("settings.offline.$slug.cancel")
                    ) { Text(nativeText("Cancel"), color = colors.accent) }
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
                    ) { Text(nativeText("Retry"), color = colors.accent) }
                    TextButton(
                        onClick = { store.cancel(slug) },
                        modifier = Modifier.testTag("settings.offline.$slug.cancel")
                    ) { Text(nativeText("Cancel"), color = colors.accent) }
                }
                is OfflineCollectionStatus.Active -> {
                    if (status.updateAvailable) {
                        TextButton(
                            onClick = onUpdate,
                            modifier = Modifier.testTag("settings.offline.$slug.update")
                        ) { Text(nativeText("Update"), color = colors.accent) }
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
                            Text(
                                nativeText(
                                    if (syncingTranslation) "Checking…" else "Download translation"
                                ),
                                color = colors.accent
                            )
                        }
                    } else if (store.packManifest(slug, locale) != null &&
                        store.recordFor(slug).activePacks[locale] == null
                    ) {
                        TextButton(
                            onClick = {
                                when (val result = store.enqueue(slug, "pack", locale)) {
                                    is OfflineEnqueueResult.Blocked -> onNotice(
                                        resources.offlineNoticeText(result.reason)
                                    )
                                    else -> Unit
                                }
                            },
                            modifier = Modifier.testTag("settings.offline.$slug.downloadPack")
                        ) { Text(nativeText("Download translation"), color = colors.accent) }
                    }
                    TextButton(
                        onClick = {
                            store.delete(slug)
                            onNotice(
                                resources.nativeText(
                                    "Deleted the %@ files. Your saved items and positions stay.",
                                    name
                                )
                            )
                        },
                        modifier = Modifier.testTag("settings.offline.$slug.delete")
                    ) {
                        Text(
                            nativeText(if (status.updateAvailable) "Delete" else "Delete download"),
                            color = colors.accent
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
private fun NotificationDestination() {
    val app = rememberApp()
    val colors = LocalHadithlyColors.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val signedIn = (
        Clerk.sessionFlow.collectAsStateWithLifecycle().value?.status ==
            com.clerk.api.session.Session.SessionStatus.ACTIVE
        )
    val enabled by app.settings.dailyNotificationEnabled.collectAsStateWithLifecycle()
    val time by app.settings.dailyNotificationTime.collectAsStateWithLifecycle()
    val pushState by app.push.state.collectAsStateWithLifecycle()
    val notificationSyncFailed by app.session.notificationSyncFailed.collectAsStateWithLifecycle()
    var showTimePicker by remember { mutableStateOf(false) }
    var status by remember { mutableStateOf<String?>(null) }

    fun persist(nextEnabled: Boolean, nextTime: String = time) {
        app.session.cancelOnboardingNotificationGrant()
        scope.launch {
            runCatching {
                val current = app.preferences.preferences.value
                app.repository.setDailyNotification(
                    nextEnabled,
                    nextTime,
                    DevicePushProfile(
                        timezoneId = PushNotificationManager.timezoneId(),
                        uiLocale = current.uiLocale,
                        translationLocale = current.translationLocale
                    )
                )
            }.onSuccess {
                app.settings.setDailyNotificationEnabled(nextEnabled)
                app.settings.setDailyNotificationTime(nextTime)
            }.onFailure { status = it.message ?: "Could not save notification settings." }
        }
    }

    fun enableNotifications() {
        app.push.requestAndSaveToken()
        persist(true)
        status = "Registering this device…"
    }

    val permissionLauncher =
        rememberLauncherForActivityResult(ActivityResultContracts.RequestPermission()) { granted ->
            if (granted) {
                enableNotifications()
            } else {
                app.settings.setDailyNotificationEnabled(false)
                status = "Notifications are not allowed in system settings."
            }
        }

    ScrollColumn {
        CardColumn {
            Row(
                horizontalArrangement = Arrangement.spacedBy(Spacing.md),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Icon(Icons.Filled.Notifications, null, tint = colors.textSecondary)
                Text(
                    stringResource(R.string.app_daily_hadith),
                    style = ChromeType.section,
                    color = colors.textPrimary
                )
            }
            if (!signedIn) {
                Text(
                    nativeText("Sign in to receive the daily hadith on this device."),
                    style = ChromeType.label,
                    color = colors.textSecondary
                )
            } else {
                if (notificationSyncFailed) {
                    Text(
                        nativeText("Could not save notification settings. Please try again."),
                        color = colors.textSecondary
                    )
                    TextButton(onClick = {
                        app.session.retryOnboardingNotificationGrant()
                    }) { Text(nativeText("Retry")) }
                }
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                        Text(
                            nativeText("Send me a hadith every day"),
                            style = ChromeType.label,
                            color = colors.textPrimary
                        )
                        val stateLine = status ?: when (val currentPushState = pushState) {
                            PushRegistrationState.NotConfigured -> "Add Firebase configuration to enable FCM in this build."
                            PushRegistrationState.Registered -> "This device is registered."
                            is PushRegistrationState.Failed -> currentPushState.message
                            else -> null
                        }
                        stateLine?.let {
                            Text(
                                runtimeNoticeText(
                                    it,
                                    "Could not register this device. Check your connection and try again."
                                ),
                                style = ChromeType.caption,
                                color = colors.textSecondary
                            )
                        }
                    }
                    Switch(
                        checked = enabled,
                        enabled = app.push.isConfigured,
                        onCheckedChange = { checked ->
                            if (!checked) {
                                status = null
                                persist(false)
                            } else if (Build.VERSION.SDK_INT >= 33 &&
                                ContextCompat.checkSelfPermission(
                                    context,
                                    Manifest.permission.POST_NOTIFICATIONS
                                ) !=
                                PackageManager.PERMISSION_GRANTED
                            ) {
                                permissionLauncher.launch(Manifest.permission.POST_NOTIFICATIONS)
                            } else {
                                enableNotifications()
                            }
                        },
                        colors = paletteSwitchColors(),
                        modifier = Modifier.testTag("settings.notificationsToggle")
                    )
                }
                if (enabled) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        modifier = Modifier.fillMaxWidth().background(
                            colors.surfaceElevated,
                            ChromeShapes.control
                        ).clickable {
                            showTimePicker =
                                true
                        }.testTag("settings.notificationsTime").padding(Spacing.lg)
                    ) {
                        Text(
                            nativeText("Time"),
                            style = ChromeType.label,
                            color = colors.textPrimary,
                            modifier = Modifier.weight(1f)
                        )
                        Text(time, style = ChromeType.tabular, color = colors.accent)
                    }
                }
            }
        }
    }

    if (showTimePicker) {
        val parts = time.split(":").mapNotNull(String::toIntOrNull)
        val picker =
            rememberTimePickerState(
                initialHour = parts.getOrElse(0) {
                    8
                },
                initialMinute = parts.getOrElse(1) { 0 },
                is24Hour = true
            )
        AlertDialog(
            onDismissRequest = { showTimePicker = false },
            confirmButton = {
                TextButton(onClick = {
                    val next = "%02d:%02d".format(picker.hour, picker.minute)
                    persist(enabled, next)
                    showTimePicker = false
                }) { Text(nativeText("Done"), color = colors.accent) }
            },
            dismissButton = {
                TextButton(onClick = {
                    showTimePicker = false
                }) { Text(nativeText("Cancel"), color = colors.textSecondary) }
            },
            text = { TimePicker(state = picker) },
            containerColor = colors.surface
        )
    }
}

// ── Subscription ───────────────────────────────────────────────────────────

@Composable
private fun SubscriptionDestination() {
    val app = rememberApp()
    val colors = LocalHadithlyColors.current
    val uriHandler = LocalUriHandler.current
    val scope = rememberCoroutineScope()
    val accountId = Clerk.userFlow.collectAsStateWithLifecycle().value?.id
    val signedIn = accountId != null
    val purchaseState by app.purchases.state.collectAsStateWithLifecycle()
    var loading by remember(accountId) { mutableStateOf(true) }
    var loadFailed by remember(accountId) { mutableStateOf(false) }
    var status by remember(accountId) { mutableStateOf<SubscriptionStatusResult?>(null) }
    var restoring by remember { mutableStateOf(false) }
    LaunchedEffect(accountId) {
        status = null
        loading = true
        loadFailed = false
        if (signedIn) {
            try {
                app.repository.observeSubscriptionStatus().collect { value ->
                    if (Clerk.user?.id ==
                        accountId
                    ) {
                        status = value
                        loading = false
                        loadFailed = false
                    }
                }
            } catch (
                error: kotlinx.coroutines.CancellationException
            ) {
                throw error
            } catch (_: Exception) {
                loading = false
                loadFailed = true
            }
        }
    }

    ScrollColumn {
        CardColumn {
            if (!signedIn) {
                Text(
                    nativeText(
                        "Sign in to see your subscription. Purchases stay attached to your Hadithly account across devices."
                    ),
                    style = ChromeType.label,
                    color = colors.textSecondary
                )
            } else {
                if (loading && status == null) {
                    com.hadithly.app.core.theme.ContentSkeleton(
                        com.hadithly.app.core.theme.SkeletonKind.Compact,
                        label = "Loading subscription"
                    )
                } else if (loadFailed && status == null) {
                    Text(
                        nativeText("Subscription details could not load"),
                        color = colors.textSecondary
                    )
                    TextButton(onClick = {
                        scope.launch {
                            loading = true
                            status =
                                runCatching { app.repository.getSubscriptionStatus() }.getOrNull()
                            loading =
                                false
                            loadFailed = status == null
                        }
                    }) { Text(nativeText("Try again"), color = colors.interactive) }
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
                        restoring = true
                        app.purchases.restore { _ ->
                            restoring = false
                            scope.launch {
                                runCatching { app.repository.getSubscriptionStatus() }.onSuccess {
                                    status =
                                        it
                                    loadFailed = false
                                }.onFailure { loadFailed = true }
                            }
                        }
                        // restore() early-returns when unconfigured; never strand the spinner.
                        if (!purchaseState.configured) restoring = false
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
                    Text(nativeText("Manage subscription"), color = colors.textSecondary)
                }
                Text(
                    androidx.compose.ui.res.stringResource(com.hadithly.app.R.string.q2_manage),
                    style = ChromeType.caption,
                    color = colors.textSecondary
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
    var showExportConfirm by remember { mutableStateOf(false) }
    var exportScope by remember { mutableStateOf<LibraryWriteContext?>(null) }
    var exporting by remember { mutableStateOf(false) }
    var exportNotice by remember { mutableStateOf<String?>(null) }
    var showDeleteConfirmation by remember { mutableStateOf(false) }
    var deletionSession by remember {
        mutableStateOf<com.hadithly.app.core.data.LibrarySyncSession?>(null)
    }
    var deletingAccount by remember { mutableStateOf(false) }
    var deletionError by remember { mutableStateOf<String?>(null) }
    var crashConsent by remember {
        mutableStateOf(com.hadithly.app.core.diagnostics.CrashReporting.hasConsent)
    }
    val usageSharing by app.analytics.sharing.collectAsStateWithLifecycle()

    LaunchedEffect(activeSession?.id, activeSession?.user?.id) {
        exportScope = null
        exportNotice = null
        showExportConfirm = false
        deletionSession = null
        showDeleteConfirmation = false
        deletionError = null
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

    ScrollColumn {
        CardColumn {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)
                    .toggleable(
                        value = usageSharing,
                        role = androidx.compose.ui.semantics.Role.Switch,
                        onValueChange = {
                            app.analytics.setSharing(it)
                        }
                    ).testTag("settings.usageStatistics")
            ) {
                Text(
                    stringResource(R.string.la2_usage),
                    modifier = Modifier.weight(1f),
                    color = colors.textPrimary
                )
                Switch(
                    checked = usageSharing,
                    onCheckedChange = null,
                    colors = paletteSwitchColors()
                )
            }
            Text(
                nativeText(
                    "Share basic app statistics to help improve Hadithly. Your reading text, notes and account details are never included. Turning this off clears pending statistics."
                ),
                color = colors.textSecondary
            )
        }
        CardColumn {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)
                    .toggleable(
                        value = crashConsent,
                        role = androidx.compose.ui.semantics.Role.Switch,
                        onValueChange = { enabled ->
                            com.hadithly.app.core.diagnostics.CrashReporting.setConsent(enabled)
                            crashConsent =
                                com.hadithly.app.core.diagnostics.CrashReporting.hasConsent
                        }
                    ).testTag("settings.crashReports")
            ) {
                Text(
                    stringResource(R.string.diagnostics_consent),
                    modifier = Modifier.weight(1f),
                    color = colors.textPrimary
                )
                Switch(
                    checked = crashConsent,
                    onCheckedChange = null,
                    colors = paletteSwitchColors()
                )
            }
            Text(
                nativeText(
                    "Crash reports help us fix problems. They never include your reading text, notes or account details. Turning this off clears pending reports on this device."
                ),
                style = ChromeType.label,
                color = colors.textSecondary
            )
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
                    enabled = !exporting,
                    onClick = {
                        try {
                            exportScope = app.librarySync.captureWriteContext()
                            showExportConfirm = true
                        } catch (_: Exception) {
                            exportNotice = "Export failed. Please try again."
                        }
                    },
                    shape = ChromeShapes.control,
                    colors = ButtonDefaults.buttonColors(
                        containerColor = colors.surfaceElevated,
                        contentColor = colors.textPrimary
                    ),
                    modifier = Modifier.fillMaxWidth().testTag("settings.export")
                ) {
                    Text(
                        nativeText(if (exporting) "Preparing…" else "Export my data"),
                        fontWeight = FontWeight.SemiBold
                    )
                }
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
        CardColumn {
            PolicyRow(title = "Privacy Policy", onClick = {
                uriHandler.openUri(SettingsLinks.PRIVACY)
            })
            PolicyRow(title = "Terms of Use", onClick = { uriHandler.openUri(SettingsLinks.TERMS) })
            PolicyRow(
                title = "How deletion works",
                onClick = { uriHandler.openUri(SettingsLinks.DELETE_ACCOUNT_INFO) },
                modifier = Modifier.testTag("settings.deletionInfo")
            )
        }
        if (signedIn) {
            CardColumn {
                AccountDeletionWarning(style = ChromeType.caption, color = colors.textSecondary)
                TextButton(
                    enabled = !deletingAccount,
                    onClick = {
                        deletionSession = com.hadithly.app.core.session.currentLibrarySession()
                        showDeleteConfirmation = deletionSession != null
                    },
                    modifier = Modifier.testTag("settings.deleteAccount")
                ) {
                    Text(
                        nativeText(if (deletingAccount) "Deleting…" else "Delete account"),
                        color = SemanticInk.error.on(colors.surface)
                    )
                }
            }
        }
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
                            val captured =
                                exportScope
                                    ?: throw com.hadithly.app.core.data.LibrarySyncFailure.SessionChanged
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
    if (showDeleteConfirmation) {
        AccountDeletionConfirmation(
            deleting = deletingAccount,
            onDismiss = { showDeleteConfirmation = false },
            onDelete = confirmDeletion@{
                val captured = deletionSession ?: return@confirmDeletion
                deletionSession = null
                deletingAccount = true
                scope.launch {
                    app.session.deleteAccount(captured)
                        .onSuccess { showDeleteConfirmation = false }
                        .onFailure {
                            showDeleteConfirmation = false
                            deletionError = it.message ?: "Please try again."
                        }
                    deletingAccount = false
                }
            }
        )
    }
    deletionError?.let { message ->
        AlertDialog(
            onDismissRequest = { deletionError = null },
            title = { Text(nativeText("Account deletion failed")) },
            text = { Text(runtimeNoticeText(message)) },
            confirmButton = {
                TextButton(onClick = { deletionError = null }) { Text(nativeText("OK")) }
            },
            containerColor = colors.surface
        )
    }
}

@Composable
internal fun AccountDeletionWarning(
    style: androidx.compose.ui.text.TextStyle = androidx.compose.material3.LocalTextStyle.current,
    color: Color = Color.Unspecified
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
    AlertDialog(
        onDismissRequest = { if (!deleting) onDismiss() },
        title = {
            Text(
                nativeText(SettingsDeletionCopy.TITLE),
                modifier = Modifier.testTag("settings.deletionTitle")
            )
        },
        text = {
            Column(
                Modifier.testTag(
                    "settings.deletionDialogText"
                ).verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(Spacing.md)
            ) {
                Text(
                    nativeText(SettingsDeletionCopy.MESSAGE),
                    modifier = Modifier.testTag("settings.deletionMessage")
                )
                AccountDeletionWarning()
            }
        },
        confirmButton = {
            TextButton(
                enabled = !deleting,
                onClick = onDelete,
                modifier = Modifier.testTag("settings.confirmDeletion")
            ) {
                Text(
                    nativeText("Delete account and data"),
                    color = SemanticInk.error.on(colors.surface)
                )
            }
        },
        dismissButton = {
            TextButton(
                enabled = !deleting,
                onClick = onDismiss,
                modifier = Modifier.testTag("settings.cancelDeletion")
            ) {
                Text(nativeText("Cancel"), color = colors.textSecondary)
            }
        },
        containerColor = colors.surface
    )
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
        Icon(
            Icons.AutoMirrored.Filled.OpenInNew,
            null,
            tint = colors.textSecondary,
            modifier = Modifier.size(16.dp)
        )
    }
}

// ── Help & support / About ─────────────────────────────────────────────────

@Composable
internal fun HelpSupportDestination() {
    val colors = LocalHadithlyColors.current
    val uriHandler = LocalUriHandler.current
    val context = LocalContext.current
    ScrollColumn {
        CardColumn {
            PolicyRow(title = "FAQ & guides", onClick = {
                uriHandler.openUri(SettingsLinks.SUPPORT)
            })
            PolicyRow(
                title = "Contact support",
                onClick = {
                    runCatching {
                        context.startActivity(
                            Intent(
                                Intent.ACTION_SENDTO,
                                android.net.Uri.parse(
                                    "mailto:${SettingsLinks.SUPPORT_EMAIL}?subject=Hadithly%20support"
                                )
                            )
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        )
                    }
                },
                modifier = Modifier.testTag("settings.help.contact")
            )
            Text(
                SettingsLinks.SUPPORT_EMAIL,
                style = ChromeType.caption,
                color = colors.textSecondary
            )
            PolicyRow(
                title = "Report a translation issue",
                onClick = {
                    runCatching {
                        context.startActivity(
                            Intent(
                                Intent.ACTION_SENDTO,
                                android.net.Uri.parse(
                                    "mailto:${SettingsLinks.SUPPORT_EMAIL}?subject=Translation%20issue"
                                )
                            )
                                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        )
                    }
                }
            )
            Text(
                nativeText("Include the collection and hadith number."),
                style = ChromeType.caption,
                color = colors.textSecondary
            )
            PolicyRow(
                title = "Share Hadithly",
                onClick = {
                    val send = Intent(Intent.ACTION_SEND).apply {
                        type = "text/plain"
                        putExtra(Intent.EXTRA_TEXT, SettingsLinks.SHARE_URL)
                    }
                    runCatching {
                        context.startActivity(
                            Intent.createChooser(
                                send,
                                "Share Hadithly"
                            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        )
                    }
                },
                modifier = Modifier.testTag("settings.help.share")
            )
        }
    }
}

@Composable
private fun AboutLegalDestination() {
    val colors = LocalHadithlyColors.current
    val uriHandler = LocalUriHandler.current
    ScrollColumn {
        CardColumn {
            Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    "Hadithly",
                    style = ChromeType.section,
                    color = colors.textPrimary,
                    modifier = Modifier.weight(1f)
                )
                Text(
                    "${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})",
                    style = ChromeType.caption,
                    color = colors.textSecondary
                )
            }
            Text(
                nativeText(
                    "A quiet reader for the seven major hadith collections. Arabic text is licensed from its sources; AI translations are always labeled."
                ),
                style = ChromeType.label,
                color = colors.textSecondary
            )
        }
        CardColumn {
            PolicyRow(title = "Privacy Policy", onClick = {
                uriHandler.openUri(SettingsLinks.PRIVACY)
            })
            PolicyRow(title = "Terms of Use", onClick = { uriHandler.openUri(SettingsLinks.TERMS) })
        }
    }
}

// ── Shared layout ──────────────────────────────────────────────────────────

@Composable
private fun ScrollColumn(
    scrollState: ScrollState = rememberScrollState(),
    content: @Composable androidx.compose.foundation.layout.ColumnScope.() -> Unit
) {
    val colors = LocalHadithlyColors.current
    Column(
        verticalArrangement = Arrangement.spacedBy(Spacing.md),
        modifier = Modifier.fillMaxSize()
            .background(colors.background)
            .verticalScroll(scrollState)
            .padding(mainTabContentPadding(PaddingValues(Spacing.lg))),
        content = content,
    )
}

@Composable
private fun CardColumn(
    content: @Composable androidx.compose.foundation.layout.ColumnScope.() -> Unit
) {
    val colors = LocalHadithlyColors.current
    Column(
        verticalArrangement = Arrangement.spacedBy(Spacing.md),
        modifier = Modifier.fillMaxWidth().background(
            colors.surface,
            ChromeShapes.panel
        ).padding(Spacing.lg),
        content = content
    )
}

@Composable
internal fun SettingsSingleChoiceRow(
    label: String,
    selected: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    flag: String? = null
) {
    val colors = LocalHadithlyColors.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = modifier
            .fillMaxWidth()
            .heightIn(min = 48.dp)
            .selectable(
                selected = selected,
                onClick = onClick,
                role = androidx.compose.ui.semantics.Role.RadioButton
            )
            .padding(horizontal = Spacing.xs)
    ) {
        androidx.compose.material3.RadioButton(
            selected = selected,
            onClick = null,
            colors = androidx.compose.material3.RadioButtonDefaults.colors(
                selectedColor = colors.interactive,
                unselectedColor = colors.textSecondary
            )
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
private fun SettingsDestination.localizedTitle(): String = stringResource(when (this) {
    SettingsDestination.PROFILE -> R.string.settings_profile
    SettingsDestination.APPEARANCE -> R.string.settings_appearance
    SettingsDestination.APP_LANGUAGE -> R.string.settings_app_language
    SettingsDestination.HADITH_TRANSLATION -> R.string.settings_hadith_translation
    SettingsDestination.READING_AND_TYPE -> R.string.settings_reading_type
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
        modifier = Modifier.testTag("settings.profile.notice")
    )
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
    "Download failed."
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
        modifier = Modifier.testTag("settings.offline.notice")
    )
}

@Composable
internal fun settingsAccountLabel(name: String?): String = name ?: nativeText("Account")

@Composable
internal fun SettingsGroupHeader(source: String) {
    Text(
        nativeText(source),
        style = ChromeType.label,
        fontWeight = FontWeight.Medium,
        color = LocalHadithlyColors.current.textSecondary,
        modifier = Modifier.padding(
            horizontal = Spacing.lg,
            vertical = Spacing.sm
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
