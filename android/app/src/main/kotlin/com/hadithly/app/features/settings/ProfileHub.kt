@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package com.hadithly.app.features.settings

import android.content.Intent
import android.graphics.BitmapFactory
import android.os.Build
import android.view.HapticFeedbackConstants
import android.view.WindowManager
import androidx.activity.compose.BackHandler
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInHorizontally
import androidx.compose.animation.slideOutHorizontally
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.asPaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.PageSize
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.MenuBook
import androidx.compose.material.icons.automirrored.filled.NavigateNext
import androidx.compose.material.icons.filled.Apps
import androidx.compose.material.icons.filled.BarChart
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Edit
import androidx.compose.material.icons.filled.Email
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.Info
import androidx.compose.material.icons.filled.NorthEast
import androidx.compose.material.icons.filled.Palette
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.PhotoLibrary
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Share
import androidx.compose.material.icons.filled.Translate
import androidx.compose.material.icons.filled.Widgets
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextRange
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.TextFieldValue
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.DialogWindowProvider
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.clerk.api.Clerk
import com.clerk.api.network.serialization.ClerkResult
import com.clerk.api.session.Session
import com.clerk.api.user.User
import com.clerk.api.user.setProfileImage
import com.clerk.api.user.update
import com.clerk.api.user.updateMetadata
import com.hadithly.app.BuildConfig
import com.hadithly.app.FeedbackKind
import com.hadithly.app.FeedbackMedia
import com.hadithly.app.R
import com.hadithly.app.core.data.LibrarySyncSession
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.session.currentLibrarySession
import com.hadithly.app.core.settings.performAppHapticFeedback
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.HadithlyWordmark
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.LocalWadiScene
import com.hadithly.app.core.theme.rememberDockBackdrop
import com.hadithly.app.core.theme.rememberMotionAllowed
import com.hadithly.app.core.theme.rootTabScrollEdge
import com.hadithly.app.core.theme.wadiGlass
import com.hadithly.app.features.activity.localReadingTrendPreviewAllowed
import com.hadithly.app.features.activity.rememberReadingTrendPreview
import com.hadithly.app.features.auth.ConnectedAuthProviderMarks
import com.hadithly.app.features.main.rememberApp
import com.hadithly.app.features.today.loadAvatar
import com.hadithly.app.features.widgets.renewWidgetAppearanceGrant
import com.hadithly.app.importFeedbackMedia
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.absoluteValue
import kotlin.math.roundToInt
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

private sealed interface ProfilePage {
    data object Hub : ProfilePage
    data object Settings : ProfilePage
    data object AppIcon : ProfilePage
    data class Detail(val destination: SettingsDestination) : ProfilePage
}

@Composable
internal fun ProfileScreen(onClose: () -> Unit, onShowSignIn: () -> Unit) {
    val app = rememberApp()
    val session by Clerk.sessionFlow.collectAsStateWithLifecycle()
    val userFlow by Clerk.userFlow.collectAsStateWithLifecycle()
    val ready by Clerk.isInitialized.collectAsStateWithLifecycle()
    val owner = session?.takeIf { it.status == Session.SessionStatus.ACTIVE }?.let { active ->
        active.user?.id?.let { LibrarySyncSession(active.id, it) }
    }?.takeIf { ready && it == currentLibrarySession() }
    val user =
        userFlow?.takeIf { it.id == owner?.subject }
            ?: session?.user?.takeIf { it.id == owner?.subject }
    val confirmedGuest =
        ready && session == null && userFlow == null && currentLibrarySession() == null
    val plan = observeSettingsPlan(owner).status
    val purchaseState by app.purchases.state.collectAsStateWithLifecycle()
    LaunchedEffect(owner, plan, purchaseState.hasProEntitlement) {
        renewWidgetAppearanceGrant(app, plan, owner)
    }
    val (trendPreview, _) = rememberReadingTrendPreview()
    val realPlus =
        owner?.let { purchaseState.hasProEntitlement && app.purchases.hasVerifiedProFor(it) } ==
            true
    val member = SettingsSubscription.showsMember(plan, owner, realPlus)
    var page by remember { mutableStateOf<ProfilePage>(ProfilePage.Hub) }
    val hubScroll = rememberScrollState()
    var showWidgets by remember { mutableStateOf(false) }
    var usageTarget by remember { mutableStateOf<AiUsageTarget?>(null) }
    val usageAuth by app.repository.authState.collectAsStateWithLifecycle()
    var offerOwner by remember { mutableStateOf<LibrarySyncSession?>(null) }
    val motion = rememberMotionAllowed()
    val hapticView = LocalView.current
    val openPlus: () -> Unit = {
        if (owner == null && currentLibrarySession() == null) {
            onShowSignIn()
        } else if (owner != null && owner == currentLibrarySession()) {
            offerOwner = owner
        }
    }
    BackHandler(
        enabled =
        page != ProfilePage.Settings && !showWidgets && usageTarget == null && offerOwner == null
    ) {
        hapticView.performAppHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
        if (page == ProfilePage.Hub) onClose() else page = ProfilePage.Hub
    }
    LaunchedEffect(owner) { if (offerOwner != owner) offerOwner = null }
    LaunchedEffect(owner, confirmedGuest) {
        if (usageTarget?.matches(owner, confirmedGuest) == false) usageTarget = null
    }
    val childBackground by animateColorAsState(
        targetValue = if (page ==
            ProfilePage.Hub
        ) {
            Color.Transparent
        } else {
            LocalHadithlyColors.current.background
        },
        animationSpec = tween(if (motion) 180 else 0),
        label = "profile bars background"
    )
    AnimatedContent(
        targetState = page,
        modifier = Modifier.fillMaxSize().background(childBackground)
            .windowInsetsPadding(
                WindowInsets.safeDrawing.only(
                    WindowInsetsSides.Horizontal + WindowInsetsSides.Bottom
                )
            ),
        transitionSpec = {
            if (!motion) {
                fadeIn(tween(0)) togetherWith fadeOut(tween(0))
            } else {
                val direction = if (targetState == ProfilePage.Hub) -1 else 1
                (
                    fadeIn(tween(180)) + slideInHorizontally(tween(250)) {
                        direction * it / 9
                    }
                    ) togetherWith
                    (
                        fadeOut(tween(140)) + slideOutHorizontally(tween(250)) {
                            -direction * it / 12
                        }
                        )
            }
        },
        label = "profile navigation"
    ) { route ->
        Box(
            Modifier.fillMaxSize().then(
                if (route == ProfilePage.Hub) {
                    Modifier
                } else {
                    Modifier.windowInsetsPadding(
                        WindowInsets.safeDrawing.only(WindowInsetsSides.Top)
                    )
                }
            ),
            propagateMinConstraints = true
        ) {
            when (route) {
                ProfilePage.Hub -> ProfileHub(
                    user = user,
                    verifiedOwner = owner,
                    confirmedGuest = confirmedGuest,
                    scroll = hubScroll,
                    topInset = WindowInsets.safeDrawing.asPaddingValues().calculateTopPadding(),
                    tier = if (member) "pro" else null,
                    showAiUsage = owner != null || confirmedGuest,
                    onClose = onClose, onSignIn = onShowSignIn,
                    onAiUsage = {
                        usageTarget =
                            owner?.takeIf {
                                it == currentLibrarySession()
                            }?.let { AiUsageTarget.Account(it) }
                                ?: AiUsageTarget.Guest.takeIf {
                                    confirmedGuest &&
                                        currentLibrarySession() == null &&
                                        Clerk.session == null
                                }
                    },
                    onOpen = { destination -> page = ProfilePage.Detail(destination) },
                    onSettings = { page = ProfilePage.Settings }, onAppIcon = {
                        page =
                            ProfilePage.AppIcon
                    }, onWidgets = { showWidgets = true },
                    onSubscription = openPlus
                )
                ProfilePage.Settings -> SettingsScreen(onClose = {
                    page = ProfilePage.Hub
                }, onShowSignIn = onShowSignIn)
                ProfilePage.AppIcon -> AppIconPickerScreen(onBack = {
                    page = ProfilePage.Hub
                }, onUpgrade = openPlus, subscriptionStatus = plan)
                is ProfilePage.Detail -> SettingsDestinationScreen(route.destination, {
                    page =
                        ProfilePage.Hub
                }, onShowSignIn)
            }
        }
    }
    if (showWidgets) {
        ProfileWidgetsSheet(onDismiss = {
            showWidgets = false
        }, subscriptionStatus = plan, onUpgrade = {
            showWidgets = false
            openPlus()
        })
    }
    usageTarget?.takeIf { it.matches(owner, confirmedGuest) }?.let { target ->
        key(target) {
            AiUsageSheet(
                target = target,
                authReady = usageAuth is dev.convex.android.AuthState.Authenticated,
                preview = trendPreview, previewAllowed = localReadingTrendPreviewAllowed,
                canUpgrade = SettingsSubscription.canOpenOffer(plan, owner, realPlus),
                fetch = { subject -> app.repository.translationAllowance(subject) },
                onDismiss = { if (usageTarget == target) usageTarget = null },
                onSignIn = {
                    if (usageTarget == target) usageTarget = null
                    if (target == AiUsageTarget.Guest && Clerk.isInitialized.value &&
                        currentLibrarySession() == null &&
                        Clerk.session == null &&
                        Clerk.user == null
                    ) {
                        onShowSignIn()
                    }
                },
                onUpgrade = {
                    if (usageTarget == target) usageTarget = null
                    if (target is AiUsageTarget.Account &&
                        target.session == currentLibrarySession()
                    ) {
                        openPlus()
                    }
                }
            )
        }
    }
    offerOwner?.let { captured ->
        com.hadithly.app.features.main.HomePlusOffer(
            captured,
            onDismiss = { offerOwner = null },
            onManage = {
                offerOwner = null
                if (captured ==
                    currentLibrarySession()
                ) {
                    page = ProfilePage.Detail(SettingsDestination.SUBSCRIPTION)
                }
            }
        )
    }
}

@Composable
private fun ProfileHub(
    user: User?,
    verifiedOwner: LibrarySyncSession?,
    confirmedGuest: Boolean,
    scroll: androidx.compose.foundation.ScrollState,
    topInset: Dp,
    tier: String?,
    showAiUsage: Boolean,
    onClose: () -> Unit,
    onSignIn: () -> Unit,
    onAiUsage: () -> Unit,
    onOpen: (SettingsDestination) -> Unit,
    onSettings: () -> Unit,
    onAppIcon: () -> Unit,
    onWidgets: () -> Unit,
    onSubscription: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    val context = LocalContext.current
    val view = LocalView.current
    val tap = { view.performAppHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP) }
    val blur = rememberDockBackdrop()
    Box(Modifier.fillMaxSize()) {
        Column(
            Modifier.fillMaxSize().rootTabScrollEdge(blur, topInset).verticalScroll(scroll)
                .padding(horizontal = 20.dp).padding(top = topInset + 40.dp, bottom = 28.dp)
                .testTag("profile.hubScroll"),
            verticalArrangement = Arrangement.spacedBy(20.dp)
        ) {
            key(verifiedOwner) {
                ProfileIdentityHeader(user, verifiedOwner, confirmedGuest, onSignIn)
            }
            Column(Modifier.fillMaxWidth().profileMenuSurface()) {
                if (showAiUsage) {
                    ProfileNavigationRow(
                        stringResource(R.string.ai_usage_title),
                        Icons.Filled.Translate,
                        tag = "profile.aiUsage",
                        onClick = onAiUsage
                    )
                    ProfileRowDivider()
                }
                ProfileNavigationRow(
                    SettingsDestination.APPEARANCE.localizedTitle(),
                    Icons.Filled.Palette,
                    tag = SettingsDestination.APPEARANCE.testTag,
                    detail = LocalWadiScene.current.title,
                    onClick = {
                        onOpen(SettingsDestination.APPEARANCE)
                    }
                )
                ProfileRowDivider()
                ProfileNavigationRow(
                    stringResource(R.string.settings_app_icon),
                    Icons.Filled.Apps,
                    tag = "profile.appIcon",
                    detail = currentAppIconName(),
                    onClick = onAppIcon
                )
                ProfileRowDivider()
                ProfileNavigationRow(
                    stringResource(R.string.profile_widgets),
                    Icons.Filled.Widgets,
                    tag = "profile.widgets",
                    onClick = onWidgets
                )
                ProfileRowDivider()
                ProfileNavigationRow(
                    stringResource(R.string.app_settings),
                    Icons.Filled.Settings,
                    tag = "profile.settings",
                    onClick = onSettings
                )
            }
            // A single real upgrade/manage destination: no fake prices or offer for an unknown account.
            ProfilePlusBanner(tier = tier) {
                tap()
                onSubscription()
            }
            Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                SettingsGroupHeader("Support")
                Column(Modifier.fillMaxWidth().profileMenuSurface()) {
                    ProfileNavigationRow(
                        nativeText("Contact support"),
                        Icons.Filled.Email,
                        tag = "settings.help.contact",
                        onClick = {
                            onOpen(SettingsDestination.HELP_AND_SUPPORT)
                        }
                    )
                }
            }
            Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                Text(
                    stringResource(R.string.profile_love_app),
                    style = ChromeType.caption,
                    fontWeight = FontWeight.Medium,
                    color = colors.textSecondary,
                    modifier = Modifier.padding(start = 4.dp, top = 4.dp, bottom = 4.dp)
                )
                Column(Modifier.fillMaxWidth().profileMenuSurface()) {
                    ProfileNavigationRow(
                        stringResource(R.string.profile_share_friends),
                        Icons.Filled.Share,
                        tag = "settings.help.share",
                        external = true,
                        onClick = {
                            val send = Intent(Intent.ACTION_SEND).apply {
                                type = "text/plain"
                                putExtra(Intent.EXTRA_TEXT, SettingsLinks.shareMessage(context))
                            }
                            runCatching {
                                context.startActivity(
                                    Intent.createChooser(
                                        send,
                                        null
                                    ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                )
                            }
                        }
                    )
                }
            }
            Row(
                Modifier.fillMaxWidth().padding(horizontal = 2.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                HadithlyWordmark(color = colors.textPrimary, modifier = Modifier.width(102.dp))
                Spacer(Modifier.weight(1f))
                Text(
                    "${BuildConfig.VERSION_NAME} (${BuildConfig.VERSION_CODE})",
                    style = ChromeType.caption,
                    color = colors.textSecondary
                )
            }
            Row(
                Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.Center,
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    stringResource(R.string.profile_made_in_kazakhstan),
                    style = ChromeType.caption,
                    color = colors.textSecondary
                )
                Spacer(Modifier.width(5.dp))
                Text("🇰🇿", style = ChromeType.caption)
            }
        }
        IconButton(
            onClick = {
                tap()
                onClose()
            },
            modifier = Modifier.align(Alignment.TopEnd).padding(top = topInset + 8.dp, end = 8.dp)
                .size(44.dp).wadiGlass(CircleShape, strength = .74f).testTag("settings.root.back")
        ) {
            Icon(
                Icons.Filled.Close,
                nativeText("Close"),
                tint = colors.textPrimary,
                modifier = Modifier.size(22.dp)
            )
        }
    }
}

internal fun profileDisplayName(user: User): String =
    listOfNotNull(user.firstName?.trim(), user.lastName?.trim())
        .filter(String::isNotEmpty).joinToString(" ").ifBlank {
            user.username.orEmpty()
        }.ifBlank { "Hadithly" }

internal fun verifiedMemberMonth(
    createdAt: Long?,
    locale: Locale,
    now: Long = System.currentTimeMillis()
): String? = createdAt?.takeIf {
    it in 1_262_304_000_000L..now
}?.let { SimpleDateFormat("LLLL yyyy", locale).format(Date(it)) }

internal enum class ProfileAvatarStyle(val key: String, val title: String) {
    INITIALS("initials", "Initials"),
    PERSON("person", "Default icon"),
    PHOTO("photo", "Choose photo"),
    GOOGLE("google", "Google photo");

    companion object {
        const val METADATA = "hadithlyAvatarStyle"
        fun current(user: User?): ProfileAvatarStyle {
            if (user == null) return PERSON
            val raw = (user.unsafeMetadata?.get(METADATA) as? JsonPrimitive)?.contentOrNull
            val selected =
                entries.firstOrNull { it.key == raw } ?: if (user.hasImage) PHOTO else INITIALS
            return if (selected == GOOGLE && googleUrl(user) == null) INITIALS else selected
        }
        fun googleUrl(user: User?): String? = user?.verifiedExternalAccounts.orEmpty()
            .filter { it.provider == "google" || it.provider == "oauth_google" }.sortedBy { it.id }
            .firstNotNullOfOrNull { safeUrl(it.imageUrl, true) }
        fun safeUrl(raw: String?, google: Boolean = false): String? =
            raw?.toHttpUrlOrNull()?.takeIf {
                it.isHttps && it.username.isEmpty() && it.password.isEmpty() &&
                    (
                        it.host in setOf("img.clerk.com", "images.clerk.dev") ||
                            google && it.host == "lh3.googleusercontent.com"
                        )
            }?.toString()
    }
}

@Composable
internal fun ProfileAvatarContent(
    user: User?,
    style: ProfileAvatarStyle,
    size: androidx.compose.ui.unit.Dp,
    modifier: Modifier = Modifier,
    preview: ImageBitmap? = null
) {
    val colors = LocalHadithlyColors.current
    val url = when (style) {
        ProfileAvatarStyle.GOOGLE -> ProfileAvatarStyle.googleUrl(user)
        ProfileAvatarStyle.PHOTO -> ProfileAvatarStyle.safeUrl(user?.imageUrl)
        else -> null
    }
    key(user?.id, url) {
        val photo by produceState<ImageBitmap?>(null, url) {
            value =
                url?.let {
                    withContext(Dispatchers.IO) {
                        loadAvatar(
                            it,
                            allowGoogle =
                            style == ProfileAvatarStyle.GOOGLE
                        )
                    }
                }
        }
        Box(modifier.size(size).clip(CircleShape), contentAlignment = Alignment.Center) {
            val image = if (style == ProfileAvatarStyle.PHOTO) preview ?: photo else photo
            if (image !=
                null
            ) {
                Image(image, null, Modifier.fillMaxSize(), contentScale = ContentScale.Crop)
            } else {
                val name = listOfNotNull(user?.firstName, user?.lastName).joinToString(" ")
                val initials = name.trim().split(Regex("\\s+")).take(2).mapNotNull {
                    it.firstOrNull()?.uppercase()
                }.joinToString("")
                if (style != ProfileAvatarStyle.PERSON && initials.isNotBlank()) {
                    Text(
                        initials,
                        fontSize = (size.value * .36f).sp,
                        fontWeight = FontWeight.SemiBold,
                        color = colors.textPrimary
                    )
                } else {
                    Icon(
                        Icons.Filled.Person,
                        null,
                        tint = colors.textPrimary,
                        modifier = Modifier.size(size * .39f)
                    )
                }
            }
        }
    }
}

@Composable
private fun ProfileIdentityHeader(
    user: User?,
    owner: LibrarySyncSession?,
    confirmedGuest: Boolean,
    onSignIn: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    val context = LocalContext.current
    val view = LocalView.current
    val scope = rememberCoroutineScope()
    val keyboard = LocalSoftwareKeyboardController.current
    val focus = remember { FocusRequester() }
    val motion = rememberMotionAllowed()
    val syncNotice by rememberApp().session.syncSummary.collectAsStateWithLifecycle()
    var updatedUser by remember(user) { mutableStateOf<User?>(null) }
    val profile = updatedUser ?: user
    val verified = owner != null && profile?.id == owner.subject && currentLibrarySession() == owner
    val name = if (verified &&
        profile != null
    ) {
        profileDisplayName(profile)
    } else if (confirmedGuest) {
        stringResource(R.string.profile_guest)
    } else {
        nativeText("Account")
    }
    var editing by remember { mutableStateOf(false) }
    var nameDraft by remember { mutableStateOf(TextFieldValue("")) }
    var busy by remember { mutableStateOf(false) }
    var notice by remember { mutableStateOf<String?>(null) }
    var showAvatar by remember { mutableStateOf(false) }
    var avatarCenter by remember { mutableStateOf(Offset.Zero) }
    val interaction = remember { MutableInteractionSource() }
    val pressed by interaction.collectIsPressedAsState()
    val scale by animateFloatAsState(
        if (pressed &&
            motion
        ) {
            1.045f
        } else {
            1f
        },
        tween(if (motion) 140 else 0),
        label = "avatar glass press"
    )
    val avatarDescription = if (verified) nativeText("Edit profile") else nativeText("Sign in")
    Column(
        Modifier.fillMaxWidth().padding(bottom = 8.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Box(
            Modifier.size(112.dp).onGloballyPositioned {
                avatarCenter = it.boundsInWindow().center
            }.graphicsLayer {
                scaleX =
                    scale
                scaleY = scale
                alpha = if (showAvatar) 0f else 1f
            }
                .clickable(
                    enabled = (verified || confirmedGuest) && !busy && !showAvatar,
                    interactionSource = interaction,
                    indication = null
                ) {
                    view.performAppHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                    if (verified) {
                        showAvatar = true
                    } else if (confirmedGuest) {
                        onSignIn()
                    }
                }.semantics {
                    contentDescription = avatarDescription
                }.testTag(if (verified) "settings.profile.changePhoto" else "profile.guest.avatar")
        ) {
            Box(
                Modifier.fillMaxSize().wadiGlass(CircleShape, strength = .74f),
                contentAlignment = Alignment.Center
            ) {
                ProfileAvatarContent(
                    profile?.takeIf {
                        verified
                    },
                    ProfileAvatarStyle.current(profile?.takeIf { verified }),
                    96.dp
                )
            }
            if (verified) {
                Box(
                    Modifier.align(
                        Alignment.BottomEnd
                    ).size(32.dp).wadiGlass(CircleShape, strength = .74f),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        Icons.Filled.Edit,
                        null,
                        tint = colors.textPrimary,
                        modifier = Modifier.size(16.dp)
                    )
                }
            }
        }
        val nameType = ChromeType.rootHeading.copy(
            fontSize = 40.sp,
            lineHeight = 46.sp,
            textAlign = TextAlign.Center,
            color = colors.textPrimary
        )
        if (editing && verified && profile != null) {
            BasicTextField(
                value = nameDraft, onValueChange = {
                    nameDraft = it
                }, singleLine = true, enabled = !busy,
                textStyle = nameType,
                cursorBrush = SolidColor(
                    colors.textPrimary
                ),
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done),
                keyboardActions = KeyboardActions(onDone = {
                    val captured = owner ?: return@KeyboardActions
                    if (currentLibrarySession() != captured || busy) return@KeyboardActions
                    val normalized = nameDraft.text.trim().split(Regex("\\s+")).joinToString(" ")
                    if (normalized.isEmpty() ||
                        normalized == name.trim().split(Regex("\\s+")).joinToString(" ")
                    ) {
                        editing = false
                        keyboard?.hide()
                        return@KeyboardActions
                    }
                    val parts = normalized.split(" ", limit = 2)
                    busy = true
                    notice = null
                    scope.launch {
                        try {
                            val result = profile.update(
                                User.UpdateParams(
                                    firstName = parts[0],
                                    lastName = parts.getOrElse(1) {
                                        ""
                                    }
                                )
                            )
                            if (currentLibrarySession() != captured) return@launch
                            if (result is ClerkResult.Success) {
                                updatedUser = result.value
                                editing =
                                    false
                                keyboard?.hide()
                            } else {
                                notice = ProfileNotice.NAME_FAILED.source
                            }
                        } catch (
                            error: CancellationException
                        ) {
                            throw error
                        } catch (_: Exception) {
                            if (currentLibrarySession() ==
                                captured
                            ) {
                                notice = ProfileNotice.NAME_FAILED.source
                            }
                        } finally {
                            busy = false
                        }
                    }
                }),
                modifier = Modifier.fillMaxWidth().heightIn(
                    min = 44.dp
                ).focusRequester(focus).testTag("settings.profile.nameField")
            )
            LaunchedEffect(Unit) {
                focus.requestFocus()
                keyboard?.show()
            }
        } else {
            Text(
                name,
                style = nameType,
                textAlign = TextAlign.Center,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
                modifier = if (verified) {
                    Modifier.fillMaxWidth().heightIn(min = 44.dp).clickable {
                        nameDraft =
                            TextFieldValue(name, TextRange(name.length))
                        editing = true
                        notice = null
                    }.testTag("settings.row.profile")
                } else {
                    Modifier
                }
            )
        }
        if (verified && profile != null) {
            verifiedMemberMonth(
                profile.createdAt,
                LocalConfiguration.current.locales[0]
            )?.let {
                Text(
                    stringResource(R.string.profile_member_since, it),
                    style = ChromeType.caption,
                    color = colors.textSecondary
                )
            }
            ConnectedAuthProviderMarks(profile)
            if (syncNotice != null) SettingsSyncNotice()
        } else if (confirmedGuest) {
            Button(
                onClick = onSignIn,
                modifier = Modifier.testTag("settings.signin").heightIn(min = 44.dp),
                colors = ButtonDefaults.buttonColors(
                    containerColor = colors.interactive,
                    contentColor = colors.onInteractive
                )
            ) {
                Text(
                    nativeText("Sign in"),
                    style = ChromeType.label.copy(fontWeight = FontWeight.SemiBold)
                )
            }
        }
        notice?.let { ProfileStatusNotice(it) }
    }
    if (showAvatar && verified && profile != null && owner != null) {
        ProfileAvatarSheet(profile, owner, avatarCenter, { showAvatar = false }) { updated ->
            if (currentLibrarySession() == owner) updatedUser = updated
        }
    }
}

@Composable
private fun ProfileAvatarSheet(
    user: User,
    owner: LibrarySyncSession,
    sourceCenter: Offset,
    onDismiss: () -> Unit,
    onSaved: (User) -> Unit
) {
    val colors = LocalHadithlyColors.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val options =
        remember(user) {
            listOf(
                ProfileAvatarStyle.INITIALS,
                ProfileAvatarStyle.PERSON,
                ProfileAvatarStyle.PHOTO
            ) +
                if (ProfileAvatarStyle.googleUrl(user) !=
                    null
                ) {
                    listOf(ProfileAvatarStyle.GOOGLE)
                } else {
                    emptyList()
                }
        }
    val pager =
        rememberPagerState(
            initialPage = options.indexOf(
                ProfileAvatarStyle.current(user)
            ).coerceAtLeast(0),
            pageCount = {
                options.size
            }
        )
    val selection = options[pager.settledPage.coerceIn(options.indices)]
    val motion = rememberMotionAllowed()
    var media by remember { mutableStateOf<FeedbackMedia?>(null) }
    var preview by remember { mutableStateOf<ImageBitmap?>(null) }
    var busy by remember { mutableStateOf(false) }
    var loading by remember { mutableStateOf(false) }
    var notice by remember { mutableStateOf<String?>(null) }
    DisposableEffect(media) {
        val captured = media
        onDispose { captured?.discard() }
    }
    val picker =
        rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
            if (uri == null ||
                currentLibrarySession() != owner
            ) {
                return@rememberLauncherForActivityResult
            }
            loading = true
            scope.launch {
                val prepared = java.util.concurrent.atomic.AtomicReference<FeedbackMedia?>()
                try {
                    val result =
                        withContext(Dispatchers.IO) {
                            importFeedbackMedia(
                                context,
                                uri,
                                FeedbackKind.Image
                            ).also(prepared::set)
                        }
                    if (result == null ||
                        currentLibrarySession() != owner
                    ) {
                        notice = "Could not read that photo."
                        return@launch
                    }
                    preview =
                        withContext(Dispatchers.IO) {
                            BitmapFactory.decodeFile(result.file.absolutePath)?.asImageBitmap()
                        }
                    if (currentLibrarySession() != owner) return@launch
                    media = prepared.getAndSet(null)
                    pager.scrollToPage(options.indexOf(ProfileAvatarStyle.PHOTO))
                    notice =
                        null
                } catch (
                    error: CancellationException
                ) {
                    throw error
                } catch (_: Exception) {
                    if (currentLibrarySession() ==
                        owner
                    ) {
                        notice = "Could not read that photo."
                    }
                } finally {
                    prepared.getAndSet(null)?.discard()
                    loading = false
                }
            }
        }
    val ready =
        !busy && !loading && currentLibrarySession() == owner &&
            (selection != ProfileAvatarStyle.PHOTO || media != null || user.hasImage)
    var opened by remember { mutableStateOf(false) }
    var closing by remember { mutableStateOf(false) }
    var flightUser by remember { mutableStateOf(user) }
    var flightStyle by remember { mutableStateOf(ProfileAvatarStyle.current(user)) }
    var flightPreview by remember { mutableStateOf<ImageBitmap?>(null) }
    val close: () -> Unit = {
        if (!closing) {
            flightUser = user
            flightStyle =
                ProfileAvatarStyle.current(user)
            flightPreview = null
            closing = true
            opened = false
        }
    }
    val finish: (User) -> Unit = { updated ->
        if (!closing) {
            flightUser = updated
            flightStyle = selection
            flightPreview =
                if (selection ==
                    ProfileAvatarStyle.PHOTO
                ) {
                    preview
                } else {
                    null
                }
            onSaved(updated)
            closing = true
            opened =
                false
        }
    }
    val progress by animateFloatAsState(
        if (opened) 1f else 0f,
        animationSpec = if (!motion) {
            tween(110)
        } else if (opened) {
            tween(
                370,
                easing = androidx.compose.animation.core.CubicBezierEasing(.20f, .75f, .20f, 1f)
            )
        } else {
            tween(
                320,
                easing = androidx.compose.animation.core.CubicBezierEasing(.35f, 0f, .70f, 1f)
            )
        },
        label = "avatar picker morph",
        finishedListener = { if (closing && it == 0f) onDismiss() }
    )
    Dialog(
        onDismissRequest = {
            if (!busy) close()
        },
        properties = DialogProperties(
            usePlatformDefaultWidth = false,
            dismissOnBackPress = !busy,
            dismissOnClickOutside = false,
            decorFitsSystemWindows = false
        )
    ) {
        val window = (LocalView.current.parent as? DialogWindowProvider)?.window
        SideEffect {
            window?.setWindowAnimations(0)
            window?.setDimAmount(0f)
            if (Build.VERSION.SDK_INT >= 31 && window != null) {
                val manager = context.getSystemService(WindowManager::class.java)
                if (manager?.isCrossWindowBlurEnabled == true) {
                    window.addFlags(WindowManager.LayoutParams.FLAG_BLUR_BEHIND)
                    val attributes = window.attributes
                    attributes.blurBehindRadius =
                        (26 * context.resources.displayMetrics.density * progress)
                            .toInt().coerceAtLeast(
                                0
                            )
                    window.attributes = attributes
                }
            }
        }
        LaunchedEffect(Unit) { opened = true }
        BoxWithConstraints(
            Modifier.fillMaxSize().background(
                Color.Black.copy(
                    alpha =
                    .56f * progress.coerceIn(0f, 1f)
                )
            )
        ) {
            val width = (maxWidth - 16.dp).coerceAtMost(520.dp)
            val height = (maxHeight * .62f).coerceAtMost(580.dp)
            val ratio = (height.value / 540f).coerceAtMost(1f)
            val diameter = 142.dp * ratio
            val density = LocalDensity.current
            val p = progress.coerceIn(0f, 1f)
            fun mix(a: Float, b: Float, t: Float) = a + (b - a) * t
            fun ramp(lo: Float, hi: Float): Float {
                val x = ((p - lo) / (hi - lo)).coerceIn(0f, 1f)
                return x *
                    x *
                    (3f - 2f * x)
            }
            val travel = if (motion) p else 1f
            val reveal = if (motion) ramp(.08f, 1f) else 1f
            val handoff = if (motion) ramp(.85f, 1f) else 1f
            val end = with(density) {
                Offset(
                    maxWidth.toPx() / 2f,
                    maxHeight.toPx() - 10.dp.toPx() - height.toPx() / 2f
                )
            }
            val targetAvatar = with(density) {
                Offset(
                    end.x,
                    maxHeight.toPx() - 10.dp.toPx() - height.toPx() +
                        (40.dp + 143.dp * ratio).toPx()
                )
            }
            val start = if (sourceCenter ==
                Offset.Zero
            ) {
                with(density) { Offset(maxWidth.toPx() / 2f, maxHeight.toPx() * .19f) }
            } else {
                sourceCenter
            }
            val coverCenter = Offset(mix(start.x, end.x, travel), mix(start.y, end.y, travel))
            val heroCenter =
                Offset(mix(start.x, targetAvatar.x, travel), mix(start.y, targetAvatar.y, travel))
            val revealWidth = 112.dp + (width - 112.dp) * reveal
            val revealHeight = 112.dp + (height - 112.dp) * reveal
            val radius = 56.dp + (36.dp - 56.dp) * reveal
            val shape = RoundedCornerShape(radius)
            Box(
                Modifier.fillMaxWidth().height(
                    (maxHeight - height - 10.dp).coerceAtLeast(0.dp)
                ).align(Alignment.TopCenter)
                    .clickable(
                        enabled = !busy,
                        indication = null,
                        interactionSource = remember {
                            MutableInteractionSource()
                        }
                    ) { close() }
            )
            Box(
                Modifier.offset {
                    with(density) {
                        IntOffset(
                            (coverCenter.x - revealWidth.toPx() / 2).roundToInt(),
                            (
                                coverCenter.y -
                                    revealHeight.toPx() / 2
                                ).roundToInt()
                        )
                    }
                }
                    .size(revealWidth, revealHeight).graphicsLayer {
                        alpha =
                            if (motion) ramp(.12f, .72f) else p
                    }
                    .clip(
                        shape
                    ).background(
                        colors.surface
                    ).border(1.dp, colors.textPrimary.copy(alpha = .10f), shape)
            )
            Column(
                Modifier.align(
                    Alignment.BottomCenter
                ).padding(bottom = 10.dp).width(width).height(height)
                    .graphicsLayer {
                        alpha = if (motion) ramp(.22f, .86f) else p
                        if (motion) {
                            scaleX = mix(.80f, 1f, reveal)
                            scaleY = scaleX
                            translationX =
                                coverCenter.x - end.x
                            translationY = coverCenter.y - end.y
                        }
                    }.drawWithContent {
                        val contentScale = if (motion) mix(.80f, 1f, reveal) else 1f
                        val rw = (revealWidth.toPx() / contentScale).coerceAtMost(size.width)
                        val rh = (revealHeight.toPx() / contentScale).coerceAtMost(size.height)
                        val topLeft = Offset((size.width - rw) / 2, (size.height - rh) / 2)
                        val path = androidx.compose.ui.graphics.Path().apply {
                            addRoundRect(
                                androidx.compose.ui.geometry.RoundRect(
                                    rect = androidx.compose.ui.geometry.Rect(
                                        topLeft,
                                        androidx.compose.ui.geometry.Size(rw, rh)
                                    ),
                                    cornerRadius = androidx.compose.ui.geometry.CornerRadius(
                                        radius.toPx() / contentScale
                                    )
                                )
                            )
                        }
                        clipPath(path) { this@drawWithContent.drawContent() }
                    },
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                Row(
                    Modifier.fillMaxWidth().padding(
                        horizontal = 22.dp
                    ).padding(top = 18.dp * ratio),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        nativeText("Profile photo"),
                        style = ChromeType.title.copy(fontWeight = FontWeight.Bold),
                        color = colors.textPrimary,
                        modifier = Modifier.weight(1f)
                    )
                    IconButton(
                        onClick = close,
                        enabled = !busy,
                        modifier = Modifier.size(40.dp).wadiGlass(CircleShape, strength = .74f)
                    ) {
                        Icon(Icons.Filled.Close, nativeText("Close"), tint = colors.textPrimary)
                    }
                }
                Column(
                    Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()),
                    horizontalAlignment = Alignment.CenterHorizontally
                ) {
                    Spacer(Modifier.height(45.dp * ratio))
                    BoxWithConstraints(
                        Modifier.fillMaxWidth().height(160.dp * ratio).graphicsLayer {
                            alpha =
                                handoff
                        },
                        contentAlignment = Alignment.Center
                    ) {
                        val page = (maxWidth * .40f).coerceAtMost(diameter)
                        Box(
                            Modifier.size(
                                diameter
                            ).clip(
                                CircleShape
                            ).background(
                                colors.surfaceElevated
                            ).border(1.dp, colors.textPrimary.copy(alpha = .10f), CircleShape)
                        )
                        HorizontalPager(
                            state = pager,
                            pageSize = PageSize.Fixed(page),
                            contentPadding = PaddingValues(
                                horizontal =
                                (maxWidth - page) / 2
                            ),
                            pageSpacing = 0.dp,
                            userScrollEnabled = !busy && !loading,
                            modifier = Modifier.fillMaxSize()
                        ) { index ->
                            val item = options[index]
                            val offset = (
                                pager.currentPage - index +
                                    pager.currentPageOffsetFraction
                                ).absoluteValue.coerceIn(0f, 1f)
                            Box(
                                Modifier.fillMaxSize().clickable(
                                    enabled = !busy && !loading,
                                    role = Role.Button
                                ) {
                                    scope.launch {
                                        if (motion) {
                                            pager.animateScrollToPage(
                                                index
                                            )
                                        } else {
                                            pager.scrollToPage(index)
                                        }
                                    }
                                }.testTag("profile.avatar." + item.key).semantics {
                                    selected =
                                        selection == item
                                },
                                contentAlignment = Alignment.Center
                            ) {
                                Box(
                                    Modifier.graphicsLayer {
                                        val scale = if (motion) 1f - .48f * offset else 1f
                                        scaleX = scale
                                        scaleY = scale
                                        alpha = 1f - .46f * offset
                                    },
                                    contentAlignment = Alignment.Center
                                ) {
                                    if (item == ProfileAvatarStyle.PHOTO && preview == null &&
                                        !user.hasImage
                                    ) {
                                        Icon(
                                            Icons.Filled.PhotoLibrary,
                                            null,
                                            tint = colors.textPrimary,
                                            modifier = Modifier.size(diameter * .34f)
                                        )
                                    } else {
                                        ProfileAvatarContent(
                                            user,
                                            item,
                                            diameter * .79f,
                                            preview = preview
                                        )
                                    }
                                }
                            }
                        }
                    }
                    Spacer(Modifier.height(28.dp * ratio))
                    Text(
                        nativeText(selection.title),
                        style = ChromeType.title.copy(fontWeight = FontWeight.Bold),
                        textAlign = TextAlign.Center,
                        color = colors.textPrimary,
                        modifier = Modifier.heightIn(
                            min = 48.dp * ratio
                        ).padding(horizontal = 16.dp)
                    )
                    if (selection == ProfileAvatarStyle.PHOTO && (media != null || user.hasImage)) {
                        OutlinedButton(enabled = !busy && !loading, onClick = {
                            picker.launch(
                                PickVisualMediaRequest(
                                    ActivityResultContracts.PickVisualMedia.ImageOnly
                                )
                            )
                        }) {
                            Icon(Icons.Filled.PhotoLibrary, null, modifier = Modifier.size(18.dp))
                            Spacer(Modifier.width(8.dp))
                            Text(nativeText("Choose photo"), color = colors.textPrimary)
                        }
                    } else {
                        Spacer(Modifier.height(44.dp * ratio))
                    }
                    notice?.let { ProfileStatusNotice(it) }
                }
                val needsPhoto =
                    selection == ProfileAvatarStyle.PHOTO && media == null && !user.hasImage
                Button(
                    enabled = if (needsPhoto) !busy && !loading else ready,
                    modifier = Modifier.fillMaxWidth().padding(horizontal = 19.dp)
                        .padding(
                            top = 18.dp * ratio,
                            bottom = 62.dp * ratio
                        ).heightIn(
                            min = 52.dp
                        ).testTag(
                            if (needsPhoto) "profile.avatar.choose" else "profile.avatar.save"
                        ),
                    colors = ButtonDefaults.buttonColors(
                        containerColor = colors.interactive,
                        contentColor = colors.onInteractive
                    ),
                    onClick = {
                        if (currentLibrarySession() != owner) return@Button
                        if (needsPhoto) {
                            picker.launch(
                                PickVisualMediaRequest(
                                    ActivityResultContracts.PickVisualMedia.ImageOnly
                                )
                            )
                            return@Button
                        }
                        busy = true
                        notice = null
                        scope.launch {
                            try {
                                val photo = media
                                if (selection == ProfileAvatarStyle.PHOTO && photo != null &&
                                    user.setProfileImage(photo.file) !is ClerkResult.Success
                                ) {
                                    notice = "Could not update your photo. Please try again."
                                    return@launch
                                }
                                if (currentLibrarySession() != owner) return@launch
                                val result = user.updateMetadata(
                                    JsonObject(
                                        mapOf(
                                            ProfileAvatarStyle.METADATA to
                                                JsonPrimitive(selection.key)
                                        )
                                    )
                                )
                                if (currentLibrarySession() != owner) return@launch
                                if (result is ClerkResult.Success) {
                                    finish(result.value)
                                } else {
                                    notice =
                                        "Could not update your photo. Please try again."
                                }
                            } catch (
                                error: CancellationException
                            ) {
                                throw error
                            } catch (_: Exception) {
                                if (currentLibrarySession() ==
                                    owner
                                ) {
                                    notice = "Could not update your photo. Please try again."
                                }
                            } finally {
                                busy = false
                            }
                        }
                    }
                ) {
                    if (busy || loading) {
                        CircularProgressIndicator(Modifier.size(22.dp))
                    } else {
                        if (needsPhoto) {
                            Icon(Icons.Filled.PhotoLibrary, null, modifier = Modifier.size(18.dp))
                            Spacer(Modifier.width(8.dp))
                        }
                        Text(nativeText(if (needsPhoto) "Choose photo" else "Save"))
                    }
                }
            }
            if (motion) {
                val flightDiameter = 112.dp + (diameter - 112.dp) * p
                Box(
                    Modifier.offset {
                        with(density) {
                            IntOffset(
                                (
                                    heroCenter.x -
                                        flightDiameter.toPx() / 2
                                    ).roundToInt(),
                                (
                                    heroCenter.y -
                                        flightDiameter.toPx() / 2
                                    ).roundToInt()
                            )
                        }
                    }
                        .size(flightDiameter).graphicsLayer {
                            alpha = 1f - handoff
                        }.wadiGlass(CircleShape, strength = .74f),
                    contentAlignment = Alignment.Center
                ) {
                    Box(
                        Modifier.fillMaxSize().clip(
                            CircleShape
                        ).background(colors.surfaceElevated.copy(alpha = p))
                    )
                    ProfileAvatarContent(
                        flightUser,
                        flightStyle,
                        flightDiameter * mix(.857f, .79f, p),
                        preview = flightPreview
                    )
                }
            }
        }
    }
}

@Composable
internal fun ProfileNavigationRow(
    title: String,
    icon: ImageVector,
    tag: String,
    detail: String? = null,
    external: Boolean = false,
    onClick: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    val view = LocalView.current
    Row(
        Modifier.fillMaxWidth().heightIn(min = 60.dp).clickable(role = Role.Button) {
            view.performAppHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
            onClick()
        }.testTag(tag).padding(horizontal = 16.dp, vertical = 11.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp)
    ) {
        Icon(icon, null, tint = colors.textPrimary, modifier = Modifier.size(21.dp))
        Text(
            title,
            style = ChromeType.body.copy(fontSize = 16.sp),
            color = colors.textPrimary,
            modifier = Modifier.weight(1f),
            maxLines = 2,
            overflow = TextOverflow.Ellipsis
        )
        detail?.let {
            Text(
                it,
                color = colors.textSecondary,
                style = ChromeType.caption,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.widthIn(max = 116.dp)
            )
        }
        Icon(
            if (external) Icons.Filled.NorthEast else Icons.AutoMirrored.Filled.NavigateNext,
            null,
            tint = colors.textSecondary,
            modifier = Modifier.size(17.dp)
        )
    }
}

@Composable
internal fun Modifier.profileMenuSurface(): Modifier =
    clip(ChromeShapes.panel).background(LocalHadithlyColors.current.surface)

@Composable
internal fun ProfileRowDivider() {
    HorizontalDivider(
        Modifier.padding(start = 51.dp),
        thickness = .5.dp,
        color = LocalHadithlyColors.current.textPrimary.copy(alpha = .055f)
    )
}
