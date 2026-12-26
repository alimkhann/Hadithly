@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package com.hadithly.app.features.settings

import android.app.KeyguardManager
import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.res.Configuration
import android.view.HapticFeedbackConstants
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.clerk.api.Clerk
import com.hadithly.app.R
import com.hadithly.app.core.data.SubscriptionStatusResult
import com.hadithly.app.core.preferences.LocaleFallback
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.session.currentLibrarySession
import com.hadithly.app.core.settings.performAppHapticFeedback
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.FloatingSheet
import com.hadithly.app.core.theme.LocalAppScenery
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.Scenery
import com.hadithly.app.core.theme.floatingSheetScrollEdge
import com.hadithly.app.core.theme.sheetCloseGlass
import com.hadithly.app.core.widgets.ContinueWidgetExcerpt
import com.hadithly.app.core.widgets.DailyWidgetSnapshot
import com.hadithly.app.core.widgets.ReadingWidgetSnapshot
import com.hadithly.app.core.widgets.WidgetCopy
import com.hadithly.app.core.widgets.WidgetSnapshotStore
import com.hadithly.app.core.widgets.continueWidgetKey
import com.hadithly.app.core.widgets.showsAITranslation
import com.hadithly.app.features.library.collectionDisplayReference
import com.hadithly.app.features.library.collectionDisplayTitle
import com.hadithly.app.features.main.rememberApp
import com.hadithly.app.features.widgets.ContinueReadingWidgetReceiver
import com.hadithly.app.features.widgets.DailyHadithWidgetReceiver
import com.hadithly.app.features.widgets.ReadingConsistencyWidgetReceiver
import com.hadithly.app.features.widgets.ReadingGoalWidgetReceiver
import com.hadithly.app.features.widgets.ReadingWidgetPalette
import com.hadithly.app.features.widgets.WeeklyGoalWidgetReceiver
import com.hadithly.app.features.widgets.guestContinueWidgetTarget
import com.hadithly.app.features.widgets.hasVerifiedWidgetAccess
import com.hadithly.app.features.widgets.hydrateInstalledContinueExcerpt
import com.hadithly.app.features.widgets.readingWidgetDays
import com.hadithly.app.features.widgets.readingWidgetHeatmap
import com.hadithly.app.features.widgets.readingWidgetLabel
import com.hadithly.app.features.widgets.readingWidgetMonth
import com.hadithly.app.features.widgets.readingWidgetRing
import com.hadithly.app.features.widgets.readingWidgetValue
import com.hadithly.app.features.widgets.readingWidgetWeeklyBars
import com.hadithly.app.features.widgets.readingWidgetWeeklyCount
import com.hadithly.app.features.widgets.renewWidgetAppearanceGrant
import com.hadithly.app.features.widgets.sceneryWidgetArtwork
import com.hadithly.app.features.widgets.sceneryWidgetPalette
import com.hadithly.app.features.widgets.verifiedCosmeticExpiry
import com.hadithly.app.features.widgets.visibleContinueExcerpt
import com.hadithly.app.features.widgets.visibleReadingWidgetSnapshot
import com.hadithly.app.features.widgets.widgetAuthenticityDot
import java.util.Locale

/** Launcher widgets only; Android does not promise universal lock-screen widgets. */
@Composable
internal fun ProfileWidgetsSheet(
    onDismiss: () -> Unit,
    onUpgrade: () -> Unit,
    subscriptionStatus: SubscriptionStatusResult? = null
) {
    val context = LocalContext.current
    val colors = LocalHadithlyColors.current
    val app = rememberApp()
    val prefs by app.preferences.preferences.collectAsStateWithLifecycle()
    val variants = remember {
        (0..4).flatMap { kind ->
            listOf(WidgetVariant(kind, false), WidgetVariant(kind, true)) +
                if (kind == 1) listOf(WidgetVariant(kind, true, large = true)) else emptyList()
        }
    }
    val pager = rememberPagerState(pageCount = { variants.size })
    val store = remember(context) { WidgetSnapshotStore(context) }
    val readingRaw by remember(store) { store.observeReadingActivity() }
        .collectAsStateWithLifecycle(initialValue = store.readingActivity())
    val reading = visibleReadingWidgetSnapshot(context, readingRaw)
    val dailyRaw by remember(store) { store.observeDaily() }
        .collectAsStateWithLifecycle(initialValue = store.daily())
    val locked = context.getSystemService(KeyguardManager::class.java)?.isDeviceLocked != false
    // Daily endpoint is explicitly a public W1 payload (no account fields). Continue is derived
    // from the active scoped ledger rather than a cache that could belong to an earlier session.
    val daily = dailyRaw?.takeIf {
        !locked && it.locale == prefs.translationLocale &&
            runCatching {
                it.localDate ==
                    java.time.LocalDate.now(java.time.ZoneId.of(it.timezone)).toString()
            }.getOrDefault(false)
    }
    val progress by app.library.progress.collectAsStateWithLifecycle()
    val guestEntry by app.guestContinue.entry.collectAsStateWithLifecycle()
    val session by Clerk.sessionFlow.collectAsStateWithLifecycle()
    val initialized by Clerk.isInitialized.collectAsStateWithLifecycle()
    val actionScope = app.library.actionScope
    val activeContinue = if (locked || !initialized ||
        !app.library.isActionCurrent(actionScope)
    ) {
        null
    } else {
        val guest = app.guestContinueWidgetTarget(guestEntry)
        val confirmed =
            (session == null && Clerk.user == null) ||
                (currentLibrarySession() != null && session?.user != null)
        val account = app.library.continueReading.takeIf { confirmed && it in progress }
        val guestPosition = guest?.guestPosition
        if (guestPosition != null &&
            guestPosition.updatedAt.toDouble() > (account?.updatedAt ?: 0.0)
        ) {
            collectionDisplayTitle(guest.slug, guest.name) to guestPosition.continueWidgetKey()
        } else {
            account?.hadith?.let {
                collectionDisplayReference(
                    it.collectionSlug,
                    it.collectionName,
                    it.referenceDisplay
                ) to
                    account.position?.continueWidgetKey()
            }
        }
    }
    val reference = activeContinue?.first
    val continueRaw by remember(store) {
        store.observeContinue()
    }.collectAsStateWithLifecycle(initialValue = store.continueReading())
    val excerptRaw by remember(store) {
        store.observeContinueExcerpt()
    }.collectAsStateWithLifecycle(initialValue = store.continueExcerpt())
    val profileRevision by app.preferences.readingProfileRevision.collectAsStateWithLifecycle()
    val excerpt = if (!locked && reference != null &&
        activeContinue?.second == continueRaw?.positionKey
    ) {
        visibleContinueExcerpt(app, continueRaw, excerptRaw)
    } else {
        null
    }
    LaunchedEffect(
        continueRaw?.positionKey,
        continueRaw?.scope,
        prefs.translationLocale,
        profileRevision,
        locked
    ) {
        if (!locked) app.hydrateInstalledContinueExcerpt()
    }
    val scenery = LocalAppScenery.current
    val palette = sceneryWidgetPalette(scenery)
    val verifiedExpiry = verifiedCosmeticExpiry(app, subscriptionStatus, currentLibrarySession())
    val selectedVariant = variants[pager.settledPage]
    val mayApply = selectedVariant.kind == 0 || verifiedExpiry != null
    val manager = remember(context) { AppWidgetManager.getInstance(context) }
    val canPin = manager.isRequestPinAppWidgetSupported
    val view = LocalView.current
    var pinFailed by remember { mutableStateOf(false) }
    fun tap() {
        view.performAppHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
    }

    fun pin(variant: WidgetVariant) {
        val receiver = when (variant.kind) {
            0 -> DailyHadithWidgetReceiver::class.java
            1 -> ContinueReadingWidgetReceiver::class.java
            2 -> ReadingGoalWidgetReceiver::class.java
            3 -> ReadingConsistencyWidgetReceiver::class.java
            else -> WeeklyGoalWidgetReceiver::class.java
        }
        // Android's launcher chooses the actual starting bounds. Every preview is a
        // real supported widget layout; resize after pinning, never pretend to pin a size.
        pinFailed =
            !runCatching {
                manager.requestPinAppWidget(ComponentName(context, receiver), null, null)
            }.getOrDefault(false)
    }
    LaunchedEffect(pager) {
        var previous = pager.settledPage
        snapshotFlow { pager.settledPage }.collect { page ->
            if (page != previous) {
                previous = page
                tap()
                pinFailed = false
            }
        }
    }

    FloatingSheet(fraction = .86f, onDismiss = onDismiss, fitContent = true) { close, closeThen ->
        BoxWithConstraints(Modifier.fillMaxWidth()) {
            val scale = LocalDensity.current.fontScale
            val stageHeight = variants.maxOf { variant ->
                widgetGalleryStage(
                    maxWidth.value - 40f,
                    variant.kind,
                    variant.wide,
                    variant.large,
                    scale,
                    verifiedExpiry == null && variant.kind != 0
                ).stageHeight
            }.dp
            Column(
                Modifier.fillMaxWidth().padding(top = 14.dp, bottom = 12.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp)
            ) {
                Row(
                    Modifier.fillMaxWidth().padding(horizontal = 20.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Text(
                        stringResource(R.string.profile_widgets),
                        style = ChromeType.title,
                        color = colors.textPrimary,
                        modifier = Modifier.weight(1f).semantics {
                            heading()
                        }
                    )
                    IconButton(
                        onClick = {
                            close()
                        },
                        modifier = Modifier.size(
                            44.dp
                        ).sheetCloseGlass().testTag("profile.widgets.close")
                    ) {
                        Icon(Icons.Filled.Close, nativeText("Close"), tint = colors.textPrimary)
                    }
                }
                val bodyScroll = rememberScrollState()
                Column(
                    Modifier.fillMaxWidth().weight(1f, fill = false)
                        .floatingSheetScrollEdge(bodyScroll).verticalScroll(bodyScroll),
                    verticalArrangement = Arrangement.spacedBy(10.dp)
                ) {
                    Text(
                        stringResource(R.string.widget_launcher_home),
                        style = ChromeType.caption,
                        color = colors.textSecondary,
                        modifier = Modifier.padding(horizontal = 20.dp)
                    )
                    HorizontalPager(
                        state = pager,
                        modifier = Modifier.fillMaxWidth().height(stageHeight)
                            .testTag("profile.widgets.carousel"),
                        pageSpacing = 8.dp
                    ) { page ->
                        val variant = variants[page]
                        val index = variant.kind
                        val title = when (index) {
                            0 -> WidgetCopy.text(WidgetCopy.Key.dailyTitle, prefs.uiLocale)
                            1 -> WidgetCopy.text(WidgetCopy.Key.continueTitle, prefs.uiLocale)
                            2 -> stringResource(R.string.activity_goal)
                            3 -> stringResource(R.string.widget_reading_consistency)
                            else -> stringResource(R.string.widget_weekly_goal)
                        }
                        val description = when (index) {
                            0 -> WidgetCopy.text(
                                WidgetCopy.Key.dailyGalleryDescription,
                                prefs.uiLocale
                            )
                            1 -> WidgetCopy.text(
                                WidgetCopy.Key.continueGalleryDescription,
                                prefs.uiLocale
                            )
                            2 -> stringResource(R.string.widget_reading_goal_description)
                            3 -> stringResource(R.string.widget_reading_consistency_description)
                            else -> stringResource(R.string.widget_weekly_description)
                        }
                        Column(
                            Modifier.fillMaxSize().padding(horizontal = 20.dp),
                            verticalArrangement = Arrangement.spacedBy(4.dp)
                        ) {
                            Row(
                                Modifier.fillMaxWidth(),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(8.dp)
                            ) {
                                Text(
                                    title,
                                    style = ChromeType.rootHeading.copy(
                                        fontSize = 28.sp,
                                        lineHeight = 33.sp
                                    ),
                                    color = colors.textPrimary,
                                    modifier = Modifier.weight(1f)
                                )
                                Text(
                                    stringResource(
                                        if (variant.large) {
                                            R.string.profile_widget_large
                                        } else if (variant.wide) {
                                            R.string.profile_widget_medium
                                        } else {
                                            R.string.profile_widget_small
                                        }
                                    ),
                                    style = ChromeType.caption,
                                    color = colors.textSecondary
                                )
                            }
                            Text(
                                description,
                                style = ChromeType.caption,
                                color = colors.textSecondary
                            )
                            if (index != 0 && verifiedExpiry == null) {
                                Text(
                                    stringResource(R.string.widget_requires_plus),
                                    style = ChromeType.caption,
                                    color = palette.accent
                                )
                            }
                            BoxWithConstraints(
                                Modifier.fillMaxWidth().weight(1f),
                                contentAlignment = Alignment.Center
                            ) {
                                // Daily/Continue providers have a real 180×110dp minimum;
                                // Goal/Consistency support square 2×2. Wide previews show
                                // a resizable layout, not a fake iOS widget family.
                                val card =
                                    widgetGalleryStage(
                                        maxWidth.value,
                                        index,
                                        variant.wide,
                                        variant.large,
                                        scale,
                                        false
                                    )
                                val aspect = card.cardWidth / card.cardHeight
                                val height = minOf(maxHeight, card.cardHeight.dp)
                                val width = minOf(maxWidth, height * aspect)
                                WidgetGalleryPreview(
                                    index,
                                    title,
                                    daily,
                                    reference,
                                    excerpt,
                                    reading,
                                    palette,
                                    scenery,
                                    prefs.uiLocale,
                                    variant.wide,
                                    variant.large,
                                    modifier = Modifier.size(
                                        width,
                                        height
                                    ).testTag("profile.widget.preview.$page")
                                )
                            }
                        }
                    }
                    Row(
                        Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.Center,
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        repeat(variants.size) { index ->
                            Box(
                                Modifier.padding(horizontal = 3.dp).width(
                                    if (pager.currentPage ==
                                        index
                                    ) {
                                        16.dp
                                    } else {
                                        5.dp
                                    }
                                ).height(5.dp)
                                    .background(
                                        if (pager.currentPage ==
                                            index
                                        ) {
                                            colors.textPrimary
                                        } else {
                                            colors.textSecondary.copy(alpha = .35f)
                                        },
                                        CircleShape
                                    )
                            )
                        }
                    }
                    Column(
                        Modifier.fillMaxWidth().padding(horizontal = 20.dp),
                        horizontalAlignment = Alignment.CenterHorizontally
                    ) {
                        if (!mayApply) {
                            Button(
                                onClick = {
                                    closeThen(onUpgrade)
                                },
                                modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp)
                                    .testTag("profile.widget.upgrade"),
                                shape = CircleShape,
                                colors = ButtonDefaults.buttonColors(
                                    containerColor = colors.interactive,
                                    contentColor = colors.onInteractive
                                )
                            ) {
                                Text(stringResource(R.string.widget_see_plus))
                            }
                        } else if (canPin) {
                            Button(
                                onClick = {
                                    if (pager.isScrollInProgress) return@Button
                                    if (selectedVariant.kind != 0) {
                                        if (verifiedCosmeticExpiry(
                                                app,
                                                subscriptionStatus,
                                                currentLibrarySession()
                                            ) ==
                                            null
                                        ) {
                                            closeThen(onUpgrade)
                                            return@Button
                                        }
                                        renewWidgetAppearanceGrant(
                                            app,
                                            subscriptionStatus,
                                            currentLibrarySession()
                                        )
                                        if (!hasVerifiedWidgetAccess(app, store)) {
                                            pinFailed = true
                                            return@Button
                                        }
                                    }
                                    tap()
                                    pin(selectedVariant)
                                },
                                modifier = Modifier.fillMaxWidth().heightIn(
                                    min = 48.dp
                                ).testTag("profile.widget.pin"),
                                shape = CircleShape,
                                enabled = !pager.isScrollInProgress,
                                colors = ButtonDefaults.buttonColors(
                                    containerColor = colors.interactive,
                                    contentColor = colors.onInteractive
                                )
                            ) {
                                Text(stringResource(R.string.profile_add_widget))
                            }
                        }
                        if (mayApply) {
                            Text(
                                stringResource(
                                    if (!canPin ||
                                        pinFailed
                                    ) {
                                        R.string.profile_widget_instruction
                                    } else {
                                        R.string.widget_resize_launcher
                                    }
                                ),
                                style = ChromeType.caption,
                                color = colors.textSecondary,
                                textAlign = TextAlign.Center,
                                modifier = Modifier.fillMaxWidth().padding(top = 4.dp)
                            )
                        }
                    }
                }
            }
        }
    }
}

internal data class WidgetGalleryStage(
    val cardWidth: Float,
    val cardHeight: Float,
    val stageHeight: Float
)

/** Preserve the launcher's real size ratios without stretching a small card's
 * surrounding stage to the entire screen. Extra copy gets space; body scrolls. */
internal fun widgetGalleryStage(
    availableWidth: Float,
    kind: Int,
    wide: Boolean,
    large: Boolean,
    fontScale: Float,
    locked: Boolean
): WidgetGalleryStage {
    val ratio = when {
        large -> 1.15f
        wide -> 1.88f
        kind < 2 -> 1.64f
        else -> 1f
    }
    val idealHeight = when {
        large -> 250f
        wide -> 164f
        kind < 2 -> 112f
        else -> 146f
    }
    val height = minOf(idealHeight, availableWidth.coerceAtLeast(1f) / ratio)
    val scale = fontScale.coerceAtLeast(1f)
    val heading = (if (scale >= 1.3f) 124f else 74f) * scale + if (locked) 22f * scale else 0f
    return WidgetGalleryStage(height * ratio, height, height + heading)
}

private data class WidgetVariant(val kind: Int, val wide: Boolean, val large: Boolean = false)

@Composable
internal fun WidgetGalleryPreview(
    index: Int,
    title: String,
    daily: DailyWidgetSnapshot?,
    reference: String?,
    excerpt: ContinueWidgetExcerpt?,
    reading: ReadingWidgetSnapshot?,
    palette: ReadingWidgetPalette,
    scenery: Scenery,
    uiLocale: String,
    wide: Boolean,
    large: Boolean,
    modifier: Modifier
) {
    val context = LocalContext.current
    val ink = palette
    val shape = RoundedCornerShape(24.dp)
    val artwork =
        remember(scenery, wide) { sceneryWidgetArtwork(context, scenery, wide).asImageBitmap() }
    // Gallery-only example: the existing public Daily payload, never a synthetic
    // resume or a write to the launcher's account-scoped Continue cache.
    val example = daily?.takeIf { index == 1 && excerpt == null && it.isContinueGalleryExample() }
    val fallbackReference = reference.takeIf { example == null }
    Box(
        modifier.clip(shape).border(
            .7.dp,
            Brush.verticalGradient(
                listOf(
                    Color.White.copy(alpha = .28f),
                    ink.secondary.copy(alpha = .07f),
                    Color.White.copy(alpha = .17f)
                )
            ),
            shape
        )
    ) {
        Image(artwork, null, Modifier.matchParentSize(), contentScale = ContentScale.FillBounds)
        Column(
            Modifier.fillMaxSize().padding(12.dp),
            verticalArrangement = Arrangement.spacedBy(4.dp)
        ) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text(
                    title,
                    fontSize = 12.sp,
                    fontWeight = FontWeight.Medium,
                    color = ink.secondary,
                    modifier = Modifier.weight(1f),
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                if (index == 4 && reading != null) {
                    Text(
                        readingWidgetWeeklyCount(reading, Locale.forLanguageTag(uiLocale)),
                        fontSize = 11.sp,
                        color = ink.secondary
                    )
                }
                if (example != null) {
                    Text(
                        stringResource(R.string.widget_example),
                        fontSize = 11.sp,
                        color = ink.secondary
                    )
                }
                if (index == 0 && daily?.showsAITranslation == true ||
                    index == 1 &&
                    (excerpt?.translatedByAI == true || example?.showsAITranslation == true)
                ) {
                    Text("AI", fontSize = 11.sp, color = ink.secondary)
                }
            }
            if (index == 0 && daily != null) {
                Row(
                    Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    daily.authenticityMark?.let(::widgetAuthenticityDot)?.let {
                        Image(it.asImageBitmap(), daily.sourceScope, Modifier.size(7.dp))
                    }
                    Text(
                        daily.reference,
                        fontSize = if (wide) 16.sp else 13.sp,
                        color = ink.foreground,
                        fontWeight = FontWeight.Bold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
                val body = if (daily.translationVisible) daily.text else daily.arabicText
                Text(
                    body,
                    fontSize = if (wide) 15.sp else 12.sp,
                    lineHeight = if (wide) 19.sp else 15.sp,
                    color = ink.foreground,
                    modifier = Modifier.weight(1f),
                    textAlign = if (LocaleFallback.isRTL(daily.locale) ||
                        !daily.translationVisible
                    ) {
                        TextAlign.End
                    } else {
                        TextAlign.Start
                    },
                    maxLines = if (wide) 5 else 3,
                    overflow = TextOverflow.Ellipsis
                )
            } else if (index == 1 && (excerpt != null || example != null)) {
                Row(
                    Modifier.fillMaxWidth(),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(4.dp)
                ) {
                    (excerpt?.authenticityMark ?: example?.authenticityMark)?.let(
                        ::widgetAuthenticityDot
                    )?.let {
                        Image(
                            it.asImageBitmap(),
                            excerpt?.sourceScope ?: example?.sourceScope,
                            Modifier.size(7.dp)
                        )
                    }
                    Text(
                        example?.reference ?: reference.orEmpty(),
                        fontSize = if (wide) 16.sp else 13.sp,
                        color = ink.foreground,
                        fontWeight = FontWeight.Bold,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis
                    )
                }
                run {
                    val ar =
                        excerpt?.arabic
                            ?: example?.arabicText?.takeIf {
                                example.arabicVisible &&
                                    it.isNotBlank()
                            }
                    val tr =
                        excerpt?.translation
                            ?: example?.text?.takeIf {
                                example.translationVisible && it.isNotBlank()
                            }
                    val both = large && ar != null && tr != null
                    if (ar != null &&
                        (tr == null || both)
                    ) {
                        Text(
                            ar,
                            fontSize = if (wide) 15.sp else 12.sp,
                            lineHeight = if (wide) 19.sp else 15.sp,
                            color = ink.foreground,
                            modifier = Modifier.weight(1f).fillMaxWidth(),
                            textAlign = TextAlign.End,
                            maxLines = if (large &&
                                !both
                            ) {
                                9
                            } else if (wide) {
                                4
                            } else {
                                2
                            },
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                    if (tr !=
                        null
                    ) {
                        Text(
                            tr,
                            fontSize = if (wide) 15.sp else 12.sp,
                            lineHeight = if (wide) 19.sp else 15.sp,
                            color = ink.foreground,
                            modifier = Modifier.weight(1f).fillMaxWidth(),
                            textAlign = if (LocaleFallback.isRTL(
                                    excerpt?.locale ?: example?.locale ?: uiLocale
                                )
                            ) {
                                TextAlign.End
                            } else {
                                TextAlign.Start
                            },
                            maxLines = if (large) if (both) 5 else 10 else if (wide) {
                                4
                            } else {
                                2
                            },
                            overflow = TextOverflow.Ellipsis
                        )
                    }
                }
            } else if (index == 1 && fallbackReference != null) {
                // When there is no verified text, make the reference-only state
                // intentional without inventing reading content or progress.
                if (large) Spacer(Modifier.weight(1f))
                Text(
                    fallbackReference,
                    fontSize = if (large) {
                        22.sp
                    } else if (wide) {
                        16.sp
                    } else {
                        13.sp
                    },
                    color = ink.foreground,
                    fontWeight = FontWeight.Bold,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis
                )
                if (!wide && !large) {
                    Text(
                        WidgetCopy.text(WidgetCopy.Key.continueResume, uiLocale),
                        fontSize = 13.sp,
                        color = ink.secondary
                    )
                }
                if (large) Spacer(Modifier.weight(1f))
            } else if (index == 4 && reading != null) {
                BoxWithConstraints(Modifier.fillMaxWidth().weight(1f)) {
                    val bars = remember(reading, uiLocale, palette, maxWidth, maxHeight) {
                        readingWidgetWeeklyBars(
                            reading,
                            Locale.forLanguageTag(uiLocale),
                            LocaleFallback.isRTL(uiLocale),
                            palette,
                            (maxWidth.value * 2).toInt(),
                            (maxHeight.value * 2).toInt()
                        ).asImageBitmap()
                    }
                    Image(
                        bars,
                        null,
                        Modifier.fillMaxSize(),
                        contentScale = ContentScale.FillBounds
                    )
                }
            } else if (index >= 2 && reading != null) {
                val locale = Locale.forLanguageTag(uiLocale)
                val rtl = LocaleFallback.isRTL(uiLocale)
                val bitmap = remember(index, reading, uiLocale, palette) {
                    if (index == 2) {
                        readingWidgetRing(reading.fraction, palette).asImageBitmap()
                    } else {
                        readingWidgetHeatmap(reading, locale, rtl, palette).asImageBitmap()
                    }
                }
                val value = if (index == 2) {
                    readingWidgetValue(context, uiLocale, reading)
                } else {
                    readingWidgetDays(context, uiLocale, reading)
                }
                if (wide) {
                    Row(
                        Modifier.weight(1f).fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(10.dp)
                    ) {
                        Image(
                            bitmap,
                            null,
                            Modifier.size(
                                if (index !=
                                    3
                                ) {
                                    64.dp
                                } else {
                                    105.dp
                                }
                            ),
                            contentScale = ContentScale.Fit
                        )
                        Column(Modifier.weight(1f)) {
                            if (index ==
                                3
                            ) {
                                Text(
                                    readingWidgetMonth(reading, uiLocale),
                                    fontSize = 12.sp,
                                    color = ink.secondary
                                )
                            }
                            Text(
                                value,
                                fontSize = 19.sp,
                                color = ink.foreground,
                                fontWeight = FontWeight.Bold,
                                maxLines = 2
                            )
                        }
                    }
                } else {
                    Column(
                        Modifier.weight(1f).fillMaxWidth(),
                        verticalArrangement = Arrangement.spacedBy(4.dp),
                        horizontalAlignment = Alignment.Start
                    ) {
                        Image(
                            bitmap,
                            null,
                            Modifier.size(
                                if (index !=
                                    3
                                ) {
                                    48.dp
                                } else {
                                    90.dp
                                }
                            ),
                            contentScale = ContentScale.Fit
                        )
                        Text(
                            value,
                            fontSize = 14.sp,
                            color = ink.foreground,
                            fontWeight = FontWeight.Bold,
                            maxLines = 2,
                            textAlign = TextAlign.Start
                        )
                    }
                }
            } else {
                if (index == 1 && large) Spacer(Modifier.weight(1f))
                Text(
                    when (index) {
                        0 -> WidgetCopy.text(WidgetCopy.Key.dailyEmpty, uiLocale)
                        1 -> WidgetCopy.text(WidgetCopy.Key.continueEmpty, uiLocale)
                        else -> stringResource(R.string.widget_reading_open)
                    },
                    fontSize = 13.sp,
                    color = ink.foreground,
                    maxLines = 4,
                    overflow = TextOverflow.Ellipsis
                )
                if (index == 1 && large) Spacer(Modifier.weight(1f))
            }
        }
    }
}

internal fun DailyWidgetSnapshot.isContinueGalleryExample(): Boolean {
    val target = readerTarget ?: return false
    return target.isValid() && target.reference.collectionSlug == collectionSlug &&
        target.reference.providerHadithId == providerHadithId && reference.isNotBlank() &&
        sourceScope.isNotBlank() && (
            (arabicVisible && arabicText.isNotBlank()) ||
                (translationVisible && text.isNotBlank())
            )
}
