package com.hadithly.app.features.settings

import android.text.format.DateFormat
import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.animate
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.ScrollScope
import androidx.compose.foundation.gestures.TargetedFlingBehavior
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.absoluteOffset
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.wrapContentHeight
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.PageSize
import androidx.compose.foundation.pager.PagerState
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.BatteryFull
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.SignalCellular4Bar
import androidx.compose.material.icons.filled.Wifi
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.AbsoluteAlignment
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.clerk.api.Clerk
import com.hadithly.app.R
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.session.currentLibrarySession
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.HadithlyColors
import com.hadithly.app.core.theme.HadithlyWordmark
import com.hadithly.app.core.theme.HandsetPreviewColors
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.ReaderPalettes
import com.hadithly.app.core.theme.Scenery
import com.hadithly.app.core.theme.ScenerySample
import com.hadithly.app.core.theme.WadiBackdropProfile
import com.hadithly.app.core.theme.WadiScene
import com.hadithly.app.core.theme.rememberMotionAllowed
import com.hadithly.app.core.theme.wadiGlass
import com.hadithly.app.core.widgets.WidgetSnapshotStore
import com.hadithly.app.features.library.CollectionCover
import com.hadithly.app.features.library.collectionDisplayTitle
import com.hadithly.app.features.library.readerCatalogRows
import com.hadithly.app.features.main.rememberApp
import com.hadithly.app.features.today.HomeReadingCard
import com.hadithly.app.features.today.availableHomeStartCollections
import com.hadithly.app.features.today.recentHomeReadingCards
import com.hadithly.app.features.today.validHomeReadingEntries
import com.hadithly.app.features.widgets.visibleReadingWidgetSnapshot
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.abs
import kotlinx.coroutines.launch

/** The preview is an inert view of the current local Home shelf, not a second Home screen.
 * No daily query, reader prefetch, progress write, or invented reading position. */
@Composable
internal fun AppearanceStudio(
    reader: Boolean,
    theme: ReaderTheme,
    scenery: Scenery,
    onScene: (WadiScene) -> Unit,
    onTheme: (ReaderTheme) -> Unit,
    modifier: Modifier = Modifier
) {
    val colors = LocalHadithlyColors.current
    val scope = rememberCoroutineScope()
    val motion = rememberMotionAllowed()
    val haptics = LocalHapticFeedback.current
    val prefix = "settings.appearance." + if (reader) "reader." else ""
    val pager = rememberPagerState(initialPage = scenery.scene.ordinal) { WadiScene.entries.size }
    val density = LocalDensity.current.density
    val settle = remember(pager, motion, density) { AppearanceSceneFling(pager, motion, density) }
    val currentScene by rememberUpdatedState(scenery.scene)
    val choose by rememberUpdatedState(onScene)
    // Persist only a settled scene, not individual scroll animation frames.
    LaunchedEffect(pager) {
        var previous = pager.settledPage
        snapshotFlow { pager.settledPage }.collect { page ->
            if (previous != page) {
                previous = page
                // External scene synchronization is not a user selection.
                if (WadiScene.entries[page] != currentScene) {
                    haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                }
            }
            if (WadiScene.entries[page] != currentScene) choose(WadiScene.entries[page])
        }
    }
    LaunchedEffect(currentScene) {
        if (!pager.isScrollInProgress &&
            pager.settledPage != currentScene.ordinal
        ) {
            pager.scrollToPage(currentScene.ordinal)
        }
    }
    fun swipeScene(step: Int) {
        val target = (pager.settledPage + step).coerceIn(0, pager.pageCount - 1)
        if (pager.isScrollInProgress || target == pager.settledPage) return
        scope.launch {
            if (motion) pager.animateScrollToPage(target) else pager.scrollToPage(target)
        }
    }
    val selected = WadiScene.entries[pager.currentPage]
    val preview = scenery.copy(scene = selected)
    Column(
        modifier.fillMaxWidth(),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        // The miniature phone is visual documentation at a fixed device scale;
        // real controls outside it follow the user's text size.
        val previewDensity = LocalDensity.current
        Box(
            Modifier.fillMaxWidth().previewPageSwipe(
                onStep = ::swipeScene
            ).testTag(prefix + "previewSwipe"),
            contentAlignment = Alignment.Center
        ) {
            CompositionLocalProvider(LocalDensity provides Density(previewDensity.density, 1f)) {
                if (reader) {
                    AppearanceReaderHandset(theme, preview)
                } else {
                    AppearanceHomeHandset(theme, preview)
                }
            }
        }
        BoxWithConstraints(Modifier.fillMaxWidth()) {
            val sampleWidth = minOf(84.dp, maxWidth * .27f)
            HorizontalPager(
                pager,
                pageSize = PageSize.Fixed(sampleWidth),
                contentPadding = PaddingValues(horizontal = (maxWidth - sampleWidth) / 2),
                pageSpacing = 12.dp,
                flingBehavior = settle,
                modifier = Modifier.fillMaxWidth().testTag(prefix + "scenes")
            ) { index ->
                val item = WadiScene.entries[index]
                val active = index == pager.currentPage
                Box(
                    Modifier.height(78.dp).width(sampleWidth)
                        .graphicsLayer {
                            val d = abs(
                                index - pager.currentPage - pager.currentPageOffsetFraction
                            ).coerceIn(0f, 1f)
                            scaleX = 1f - d * .10f
                            scaleY = scaleX
                            alpha = 1f - d * .18f
                        }
                        .border(
                            2.dp,
                            if (active) colors.textPrimary else Color.Transparent,
                            RoundedCornerShape(17.dp)
                        )
                        .padding(4.dp)
                        .clip(RoundedCornerShape(13.dp))
                        .selectable(active, role = Role.RadioButton, onClick = {
                            scope.launch {
                                if (motion) {
                                    pager.animateScrollToPage(
                                        index
                                    )
                                } else {
                                    pager.scrollToPage(index)
                                }
                            }
                        })
                        .testTag(prefix + "scene." + item.name).semantics {
                            contentDescription =
                                item.title
                        }
                ) { ScenerySample(item, Modifier.fillMaxSize()) }
            }
        }
        Column(
            Modifier.fillMaxWidth().previewPageSwipe(onStep = ::swipeScene),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Row(
                horizontalArrangement = Arrangement.spacedBy(5.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                WadiScene.entries.forEachIndexed { index, _ ->
                    Box(
                        Modifier.size(
                            width = if (pager.currentPage ==
                                index
                            ) {
                                14.dp
                            } else {
                                5.dp
                            },
                            height = 5.dp
                        )
                            .background(
                                colors.textPrimary.copy(
                                    alpha = if (pager.currentPage ==
                                        index
                                    ) {
                                        1f
                                    } else {
                                        .25f
                                    }
                                ),
                                CircleShape
                            )
                    )
                }
            }
            Text(
                selected.title,
                style = ChromeType.section,
                color = colors.textPrimary,
                textAlign = TextAlign.Center,
                modifier = Modifier.testTag(prefix + "selectedScene")
            )
        }
        Row(
            Modifier.fillMaxWidth().wadiGlass(CircleShape, strength = .65f).padding(3.dp),
            horizontalArrangement = Arrangement.spacedBy(2.dp)
        ) {
            listOf(
                ReaderTheme.SYSTEM to "System",
                ReaderTheme.LIGHT to "Light",
                ReaderTheme.DARK to "Dark",
                ReaderTheme.PAPER to "Paper"
            ).forEach { (mode, label) ->
                val active = mode == theme
                val alpha by animateFloatAsState(
                    if (active) .20f else 0f,
                    tween(if (motion) 160 else 0),
                    label = "appearance selection"
                )
                Box(
                    Modifier.weight(1f).heightIn(min = 48.dp).clip(CircleShape)
                        .background(
                            colors.textPrimary.copy(alpha = alpha)
                        ).selectable(active, role = Role.RadioButton, onClick = {
                            if (mode !=
                                theme
                            ) {
                                haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                onTheme(mode)
                            }
                        })
                        .testTag(prefix + mode.wire),
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        nativeText(label),
                        style = ChromeType.caption,
                        textAlign = TextAlign.Center,
                        color = colors.textPrimary,
                        modifier = Modifier.padding(horizontal = 3.dp),
                        maxLines = 2
                    )
                }
            }
        }
    }
}

/** Pager's default slow-release target can snap back even with a different fixed-size
 * thumbnail visibly centered. Settle the measured nearest page instead of an old
 * page/index inferred from the overall (much wider) padded viewport. */
private class AppearanceSceneFling(
    private val pager: PagerState,
    private val motion: Boolean,
    private val density: Float
) : TargetedFlingBehavior {
    override suspend fun ScrollScope.performFling(
        initialVelocity: Float,
        onRemainingDistanceUpdated: (Float) -> Unit
    ): Float {
        val stride = pager.layoutInfo.pageSize + pager.layoutInfo.pageSpacing
        if (stride <= 0 || pager.pageCount == 0) return initialVelocity
        val nearest = pager.currentPage
        val fraction = pager.currentPageOffsetFraction
        // A purposeful flick which stops short of the halfway point can still
        // advance one adjacent scene. A nearly-centered scene never jumps again.
        val advance = when {
            initialVelocity > 700f * density && fraction > .18f -> 1
            initialVelocity < -700f * density && fraction < -.18f -> -1
            else -> 0
        }
        val target = (nearest + advance).coerceIn(0, pager.pageCount - 1)
        val distance = (target - nearest - fraction) * stride
        var applied = 0f
        if (abs(distance) > .5f) {
            if (motion) {
                animate(
                    0f,
                    distance,
                    animationSpec = tween(
                        190,
                        easing = CubicBezierEasing(.20f, .76f, .24f, 1f)
                    )
                ) { value, _ ->
                    applied += scrollBy(value - applied)
                    onRemainingDistanceUpdated(distance - applied)
                }
            } else {
                applied += scrollBy(distance)
            }
        }
        onRemainingDistanceUpdated(0f)
        return if (abs(distance - applied) > 1f) initialVelocity else 0f
    }
}

@Composable
private fun AppearanceHomeHandset(theme: ReaderTheme, scenery: Scenery) {
    val app = rememberApp()
    val context = LocalContext.current
    val preferences by app.preferences.preferences.collectAsStateWithLifecycle()
    val progress by app.library.progress.collectAsStateWithLifecycle()
    val guest by app.guestContinue.recentEntries.collectAsStateWithLifecycle()
    val ready by Clerk.isInitialized.collectAsStateWithLifecycle()
    val session by Clerk.sessionFlow.collectAsStateWithLifecycle()
    val revision by app.offline.revision.collectAsStateWithLifecycle()
    val actor = app.library.actionScope
    val signedIn = ready && currentLibrarySession() != null
    val confirmedGuest = ready && session == null && Clerk.user == null
    val scoped = (signedIn || confirmedGuest) && app.library.isActionCurrent(actor)
    val catalog =
        remember(revision) {
            readerCatalogRows(
                app.offline.curatedCollections(),
                app.offline.usesAuthoritativeReaderCatalog
            )
        }
    val known = catalog.toMap()
    val accountCards = if (scoped &&
        signedIn
    ) {
        validHomeReadingEntries(progress).mapNotNull { entry ->
            if (entry.isUnavailable ||
                (app.offline.usesAuthoritativeReaderCatalog && entry.collectionSlug !in known)
            ) {
                return@mapNotNull null
            }
            val hadith = entry.hadith ?: return@mapNotNull null
            HomeReadingCard(entry.collectionSlug, hadith.collectionName, "", entry.updatedAt)
        }
    } else {
        emptyList()
    }
    val guestCards = if (scoped && confirmedGuest) {
        guest.mapNotNull { item ->
            val exact = app.guestContinue.targetFor(item) ?: return@mapNotNull null
            val name = known[exact.collectionId] ?: return@mapNotNull null
            HomeReadingCard(exact.collectionId, name, "", exact.updatedAt.toDouble())
        }
    } else {
        emptyList()
    }
    val recents = recentHomeReadingCards(accountCards + guestCards)
    val cards = recents.ifEmpty {
        availableHomeStartCollections(catalog).map { (_, slug, name) ->
            HomeReadingCard(slug, name, "")
        }
    }
    val store = remember(context) { WidgetSnapshotStore(context) }
    val readingRaw by remember(store) { store.observeReadingActivity() }
        .collectAsStateWithLifecycle(initialValue = store.readingActivity())
    val reading = visibleReadingWidgetSnapshot(context, readingRaw)
    val locale = Locale.forLanguageTag(preferences.uiLocale)
    val date =
        remember(locale) {
            SimpleDateFormat(
                DateFormat.getBestDateTimePattern(locale, "EEEEMMMMd"),
                locale
            ).format(Date())
        }
    val palette = ReaderPalettes.resolved(theme, isSystemInDarkTheme())
    val label = if (recents.isNotEmpty()) {
        nativeText(
            "Continue reading"
        )
    } else {
        stringResource(R.string.home_start_reading)
    }
    val description = listOfNotNull(
        scenery.scene.title,
        label,
        cards.firstOrNull()?.collectionName
    ).joinToString(", ")
    CroppedAppearanceHandset(
        "settings.appearance.phonePreview",
        palette,
        scenery,
        WadiBackdropProfile.Home,
        description
    ) {
            width,
            scale
        ->
        Column(
            Modifier.fillMaxWidth().padding(top = 32.dp * scale),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(8.dp * scale)
        ) {
            Row(
                Modifier.fillMaxWidth().padding(horizontal = 11.dp * scale),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(5.dp * scale)
            ) {
                Box(Modifier.weight(1f)) {
                    HadithlyWordmark(palette.textPrimary, Modifier.width(91.dp * scale))
                }
                if (reading != null && reading.target > 0) {
                    Box(
                        Modifier.size(
                            27.dp * scale
                        ).background(palette.textPrimary.copy(alpha = .08f), CircleShape)
                            .border(1.dp, palette.textPrimary.copy(alpha = .26f), CircleShape),
                        contentAlignment = Alignment.Center
                    ) {
                        Canvas(Modifier.matchParentSize()) {
                            val stroke = 1.8.dp.toPx()
                            val inset = stroke / 2
                            val bounds = Size(size.width - stroke, size.height - stroke)
                            drawArc(
                                palette.textPrimary.copy(alpha = .20f),
                                -90f,
                                360f,
                                false,
                                Offset(inset, inset),
                                bounds,
                                style = Stroke(stroke)
                            )
                            drawArc(
                                palette.textPrimary,
                                -90f,
                                reading.fraction * 360f,
                                false,
                                Offset(inset, inset),
                                bounds,
                                style = Stroke(stroke)
                            )
                        }
                        Column(horizontalAlignment = Alignment.CenterHorizontally) {
                            Text(
                                reading.minutes.toString(),
                                fontSize = (8f * scale).sp,
                                lineHeight = (
                                    9f *
                                        scale
                                    ).sp,
                                color = palette.textPrimary,
                                fontWeight = FontWeight.Medium
                            )
                            Text(
                                reading.target.toString(),
                                fontSize = (6f * scale).sp,
                                lineHeight = (
                                    7f *
                                        scale
                                    ).sp,
                                color = palette.textPrimary.copy(alpha = .65f)
                            )
                        }
                    }
                }
                Box(
                    Modifier.size(
                        27.dp * scale
                    ).background(palette.textPrimary.copy(alpha = .08f), CircleShape)
                        .border(.5.dp, palette.textPrimary.copy(alpha = .20f), CircleShape),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        Icons.Filled.Person,
                        null,
                        tint = palette.textPrimary,
                        modifier = Modifier.size(13.dp * scale)
                    )
                }
            }
            Text(
                date,
                color = palette.textPrimary.copy(alpha = .88f),
                fontSize = (9f * scale).sp,
                lineHeight = (
                    11f *
                        scale
                    ).sp,
                modifier = Modifier.fillMaxWidth().padding(horizontal = 11.dp * scale),
                maxLines = 1
            )
            Spacer(Modifier.height(9.dp * scale))
            if (cards.isNotEmpty()) {
                Text(
                    label,
                    color = palette.textPrimary,
                    fontSize = (10f * scale).sp,
                    lineHeight = (
                        13f *
                            scale
                        ).sp,
                    fontWeight = FontWeight.Medium,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
                val bookWidth = width * .53f
                Box(
                    Modifier.fillMaxWidth().height(bookWidth / .68f).clipToBounds(),
                    contentAlignment = Alignment.Center
                ) {
                    if (cards.size > 1) {
                        val peers = if (cards.size ==
                            2
                        ) {
                            listOf(cards[1])
                        } else {
                            listOf(cards.last(), cards[1])
                        }
                        peers.forEachIndexed { index, peer ->
                            CollectionCover(
                                peer.slug,
                                Modifier.offset(
                                    x =
                                    (bookWidth + 8.dp * scale) * if (index == 0) -1f else 1f
                                )
                                    .width(
                                        bookWidth * .86f
                                    ).height(bookWidth / .68f * .86f).graphicsLayer {
                                        alpha =
                                            .76f
                                    }
                            )
                        }
                    }
                    CollectionCover(
                        cards.first().slug,
                        Modifier.width(bookWidth).height(bookWidth / .68f)
                    )
                }
                Text(
                    collectionDisplayTitle(cards.first().slug, cards.first().collectionName),
                    color = palette.textPrimary,
                    fontSize = (10f * scale).sp,
                    lineHeight = (13f * scale).sp,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis
                )
            } else {
                Text(
                    nativeText("No collections available"),
                    color = palette.textSecondary,
                    fontSize = (10f * scale).sp,
                    lineHeight = (13f * scale).sp,
                    modifier = Modifier.padding(12.dp * scale),
                    textAlign = TextAlign.Center
                )
            }
        }
    }
}

@Composable
internal fun CroppedAppearanceHandset(
    tag: String,
    palette: HadithlyColors,
    scenery: Scenery,
    backdrop: WadiBackdropProfile,
    description: String,
    content: @Composable BoxScope.(Dp, Float) -> Unit
) {
    val context = LocalContext.current
    val time =
        remember {
            SimpleDateFormat(
                if (DateFormat.is24HourFormat(context)) "HH:mm" else "h:mm",
                Locale.getDefault()
            ).format(Date())
        }
    val motion = rememberMotionAllowed()
    BoxWithConstraints(
        Modifier.fillMaxWidth().testTag(tag),
        contentAlignment = Alignment.TopCenter
    ) {
        // Same Galaxy proportions, metal rails and punch-hole as the onboarding
        // lock-screen mock. Both appearance previews share the same body and crop.
        val width = minOf(maxWidth * .80f, 280.dp)
        val visibleHeight = width * 1.48f
        val scale = width / 250.dp
        val fullHeight = width / (78.1f / 163.6f)
        val shape = RoundedCornerShape(23.dp * scale)
        val screenShape = RoundedCornerShape(16.dp * scale)
        Box(
            Modifier.width(width).height(visibleHeight).clipToBounds().clearAndSetSemantics {
                contentDescription =
                    description
            }
        ) {
            Box(
                Modifier.align(AbsoluteAlignment.TopRight).absoluteOffset(
                    x = 1.dp * scale,
                    y =
                    fullHeight * .19f
                )
                    .size(
                        2.8.dp * scale,
                        fullHeight * .12f
                    ).background(HandsetPreviewColors.sideButton, RoundedCornerShape(2.dp * scale))
            )
            Box(
                Modifier.align(AbsoluteAlignment.TopRight).absoluteOffset(
                    x = 1.dp * scale,
                    y =
                    fullHeight * .37f
                )
                    .size(
                        2.8.dp * scale,
                        fullHeight * .08f
                    ).background(HandsetPreviewColors.sideButton, RoundedCornerShape(2.dp * scale))
            )
            Box(
                Modifier.fillMaxWidth().align(
                    Alignment.TopCenter
                ).wrapContentHeight(Alignment.Top, unbounded = true).height(fullHeight)
                    .shadow(5.dp * scale, shape).clip(shape)
                    .background(
                        Brush.linearGradient(
                            HandsetPreviewColors.frameGradient
                        )
                    )
                    .border(.8.dp, Color.White.copy(alpha = .30f), shape)
                    .padding(
                        3.5.dp * scale
                    ).clip(RoundedCornerShape(19.dp * scale)).background(Color.Black)
                    .padding(4.5.dp * scale).clip(screenShape).background(palette.background)
            ) {
                if (scenery.visible) {
                    val height = fullHeight * backdrop.heightFraction
                    Box(Modifier.fillMaxWidth().height(height)) {
                        Crossfade(
                            scenery.scene,
                            animationSpec = tween(if (motion) 180 else 0),
                            label = "appearance backdrop"
                        ) { scene ->
                            ScenerySample(scene, Modifier.fillMaxSize())
                        }
                        Box(
                            Modifier.fillMaxSize().background(
                                Brush.verticalGradient(
                                    *backdrop.stops.map { (at, opacity) ->
                                        at to
                                            palette.background.copy(
                                                alpha =
                                                1f - opacity * (1f - scenery.dim)
                                            )
                                    }.toTypedArray()
                                )
                            )
                        )
                    }
                }
                Box(
                    Modifier.align(
                        Alignment.TopCenter
                    ).padding(top = 7.dp * scale).size(8.dp * scale)
                        .background(Color.Black, CircleShape)
                )
                Row(
                    Modifier.fillMaxWidth().padding(
                        horizontal = 10.dp * scale,
                        vertical =
                        7.dp * scale
                    ),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    Text(
                        time,
                        fontSize = (9f * scale).sp,
                        lineHeight = (11f * scale).sp,
                        fontWeight = FontWeight.SemiBold,
                        color = palette.textPrimary
                    )
                    Row(horizontalArrangement = Arrangement.spacedBy(2.dp * scale)) {
                        listOf(
                            Icons.Filled.SignalCellular4Bar,
                            Icons.Filled.Wifi,
                            Icons.Filled.BatteryFull
                        ).forEach {
                            Icon(
                                it,
                                null,
                                tint = palette.textPrimary,
                                modifier = Modifier.size(9.dp * scale)
                            )
                        }
                    }
                }
                content(width, scale)
            }
            // Soften the editorial cut rather than inventing a bottom dock.
            Box(Modifier.align(Alignment.BottomCenter).previewEditorialFade(26.dp))
        }
    }
}

/** Fade the cropped mock's editorial edge into the actual themed surface. */
@Composable
internal fun Modifier.previewEditorialFade(height: Dp): Modifier {
    val paper = LocalHadithlyColors.current.background
    return fillMaxWidth().height(height).background(
        Brush.verticalGradient(
            0f to Color.Transparent,
            .28f to paper.copy(alpha = .12f),
            .55f to paper.copy(alpha = .50f),
            .86f to paper,
            1f to paper
        )
    )
}
