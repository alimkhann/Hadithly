package com.hadithly.app.features.settings

import android.app.ActivityManager
import android.os.Build
import androidx.activity.compose.BackHandler
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.PageSize
import androidx.compose.foundation.pager.PagerState
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.BlurEffect
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.drawscope.drawIntoCanvas
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.res.imageResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.core.graphics.drawable.toBitmap
import com.hadithly.app.R
import com.clerk.api.Clerk
import com.hadithly.app.features.main.rememberApp
import com.hadithly.app.core.session.currentLibrarySession
import com.hadithly.app.core.data.SubscriptionStatusResult
import com.hadithly.app.features.widgets.verifiedCosmeticExpiry
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.Spacing
import com.hadithly.app.core.theme.rememberMotionAllowed
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlin.math.abs
import kotlin.math.roundToInt

@Composable
fun currentAppIconName(): String {
    val context = LocalContext.current
    return stringResource(LauncherIconController(context).current()?.labelResource ?: R.string.app_icon_unknown)
}

/** Preview paging is local. Only the explicit action calls the verified launcher controller. */
@Composable
fun AppIconPickerScreen(onBack: () -> Unit, modifier: Modifier = Modifier, onUpgrade: (() -> Unit)? = null,
    subscriptionStatus: SubscriptionStatusResult? = null
) {
    val app = rememberApp()
    val activeSession by Clerk.sessionFlow.collectAsStateWithLifecycle()
    val purchase by app.purchases.state.collectAsStateWithLifecycle()
    val owner = currentLibrarySession()?.takeIf { it.id == activeSession?.id }
    val verifiedPlus = purchase.hasProEntitlement && verifiedCosmeticExpiry(app, subscriptionStatus, owner) != null
    val context = LocalContext.current
    val controller = remember(context) { LauncherIconController(context) }
    val colors = LocalHadithlyColors.current
    val haptics = LocalHapticFeedback.current
    val scope = rememberCoroutineScope()
    val motion = rememberMotionAllowed()
    var current by remember { mutableStateOf(controller.current()) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf(false) }
    val pager = rememberPagerState(initialPage = current?.ordinal ?: 0) { LauncherIcon.entries.size }
    val choice = LauncherIcon.entries[pager.currentPage]
    val stageArrival = remember { Animatable(if (motion) 0f else 1f) }

    LaunchedEffect(motion) {
        if (motion && stageArrival.value < 1f) {
            stageArrival.animateTo(1f, tween(520, delayMillis = 220, easing = CubicBezierEasing(.20f, .76f, .24f, 1f)))
        } else stageArrival.snapTo(1f)
    }
    LaunchedEffect(pager) {
        var previous = pager.settledPage
        snapshotFlow { pager.settledPage }.collect { page ->
            if (page != previous) {
                previous = page
                error = false
                haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
            }
        }
    }
    fun select(page: Int) {
        if (busy || page == pager.currentPage) return
        scope.launch {
            if (motion) pager.animateScrollToPage(page) else pager.scrollToPage(page)
        }
    }
    BackHandler(enabled = busy) {}
    BoxWithConstraints(modifier.fillMaxSize().background(colors.background)) {
        val stageWidth = minOf(maxWidth, 480.dp)
        val stageHeight = minOf(stageWidth * 1.38f, maxHeight * .69f).coerceAtLeast(210.dp)
        val safe = WindowInsets.safeDrawing.asPaddingValues()
        val topInset = safe.calculateTopPadding()
        val fullHeight = maxHeight + topInset + safe.calculateBottomPadding()
        val iconCenterY = fullHeight * .3425f - topInset
        Column(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally) {
            Column(
                Modifier.weight(1f).fillMaxWidth().verticalScroll(rememberScrollState()),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(Spacing.lg),
            ) {
                IconPhoneStage(
                    pager = pager, width = stageWidth, height = stageHeight, iconCenterY = iconCenterY,
                    motion = motion, busy = busy, onSelect = ::select,
                    modifier = Modifier.graphicsLayer {
                        alpha = stageArrival.value
                        val remaining = 1f - stageArrival.value
                        translationX = remaining * stageWidth.toPx() * .17f
                        translationY = remaining * stageHeight.toPx() * .38f
                        scaleX = 1f - remaining * .13f
                        scaleY = scaleX
                    },
                )
                IconPageIndicator(pager)
                Text(
                    stringResource(choice.labelResource), style = ChromeType.rootHeading,
                    color = colors.textPrimary, textAlign = TextAlign.Center,
                    modifier = Modifier.padding(horizontal = Spacing.lg),
                )
                Box(Modifier.heightIn(min = 32.dp), contentAlignment = Alignment.Center) {
                    if (current == choice) Text(
                        stringResource(R.string.app_icon_current), style = ChromeType.caption,
                        color = colors.textPrimary,
                        modifier = Modifier.background(colors.surface, CircleShape)
                            .padding(horizontal = Spacing.md, vertical = Spacing.xs),
                    ) else if (choice != LauncherIcon.Default && !verifiedPlus) Text(
                        stringResource(R.string.widget_premium_preview), style = ChromeType.caption,
                        color = colors.textSecondary
                    )
                }
                Spacer(Modifier.height(Spacing.lg))
            }
            Column(
                Modifier.widthIn(max = 480.dp).fillMaxWidth().background(colors.background).padding(Spacing.lg),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(Spacing.sm),
            ) {
                if (error) Text(stringResource(R.string.app_icon_failed), color = colors.destructive, style = ChromeType.label)
                Box(Modifier.height(52.dp).fillMaxWidth()) {
                    if (choice != current || busy) Button(
                        onClick = {
                            if (busy || pager.isScrollInProgress) return@Button
                            val target = LauncherIcon.entries[pager.settledPage]
                            val captured = owner
                            if (target != LauncherIcon.Default && (captured == null ||
                                captured != currentLibrarySession() || verifiedCosmeticExpiry(app, subscriptionStatus, captured) == null)) {
                                onUpgrade?.invoke()
                                return@Button
                            }
                            haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            busy = true
                            error = false
                            scope.launch {
                                val outcome = withContext(Dispatchers.IO) {
                                    val allowed = target == LauncherIcon.Default ||
                                        verifiedCosmeticExpiry(app, subscriptionStatus, captured) != null
                                    (allowed && controller.select(target)) to controller.current()
                                }
                                current = outcome.second
                                busy = false
                                if (outcome.first && current == target) onBack() else error = true
                            }
                        },
                        enabled = !busy && !pager.isScrollInProgress && choice != current,
                        modifier = Modifier.fillMaxSize().testTag(
                            if (choice != LauncherIcon.Default && !verifiedPlus) "appIcon.upgrade" else "appIcon.apply"),
                        colors = ButtonDefaults.buttonColors(
                            containerColor = colors.interactive, contentColor = colors.onInteractive,
                        ),
                    ) {
                        if (busy) CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
                        else Text(stringResource(if (choice != LauncherIcon.Default && !verifiedPlus) R.string.widget_see_plus else R.string.app_icon_apply))
                    }
                }
            }
        }
        IconButton(
            onClick = { haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove); onBack() },
            enabled = !busy,
            modifier = Modifier.align(Alignment.TopStart).padding(horizontal = Spacing.lg, vertical = Spacing.xs),
        ) {
            Box(Modifier.size(44.dp).background(colors.surface, CircleShape), contentAlignment = Alignment.Center) {
                Icon(Icons.AutoMirrored.Filled.ArrowBack, nativeText("Back"), tint = colors.textPrimary)
            }
        }
    }
}

@Composable
private fun IconPageIndicator(pager: PagerState) {
    val colors = LocalHadithlyColors.current
    Row(Modifier.height(28.dp), verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        LauncherIcon.entries.forEachIndexed { index, _ ->
            val chosen = pager.currentPage == index
            Box(Modifier.size(width = if (chosen) 15.dp else 6.dp, height = 6.dp)
                .background(colors.textPrimary.copy(alpha = if (chosen) 1f else .28f), CircleShape))
        }
    }
}

@Composable
private fun IconPhoneStage(
    pager: PagerState, width: Dp, height: Dp, iconCenterY: Dp, motion: Boolean, busy: Boolean,
    onSelect: (Int) -> Unit, modifier: Modifier = Modifier,
) {
    val context = LocalContext.current
    val colors = LocalHadithlyColors.current
    val density = LocalDensity.current.density
    val lowRam = remember(context) { context.getSystemService(ActivityManager::class.java)?.isLowRamDevice == true }
    val blur = remember(motion, density, lowRam) {
        if (motion && !lowRam && Build.VERSION.SDK_INT >= 31) {
            listOf(1f, 1.8f, 2.5f).map { BlurEffect(it * density, it * density, TileMode.Decal) }
        } else emptyList()
    }
    val iconWidth = minOf(104.dp, width * .235f)
    val carouselHeight = iconWidth + 48.dp
    val carouselCenterY = (iconCenterY + 12.dp).coerceIn(carouselHeight / 2, height - carouselHeight / 2)
    val displayMask = ImageBitmap.imageResource(R.drawable.icon_studio_display_mask)
    Box(modifier.size(width, height).clipToBounds()) {
        Image(
            painter = painterResource(R.drawable.icon_studio_phone), contentDescription = null,
            contentScale = ContentScale.Crop, alignment = Alignment.TopCenter, modifier = Modifier.fillMaxSize().offset(x = width * .035f, y = -height * .04f),
        )
        // Mask the complete carousel using the actual projected screen mesh,
        // with the same crop and offset as the phone render.
        Box(Modifier.fillMaxSize()
            .graphicsLayer { compositingStrategy = CompositingStrategy.Offscreen }
            .drawWithContent {
                val factor = maxOf(size.width / displayMask.width, size.height / displayMask.height)
                val dw = (displayMask.width * factor).roundToInt().coerceAtLeast(1)
                val dh = (displayMask.height * factor).roundToInt().coerceAtLeast(1)
                val dx = ((size.width - dw) / 2 + size.width * .035f).roundToInt()
                val dy = (-size.height * .04f).roundToInt()
                clipRect(left = maxOf(0f, dx.toFloat()), top = maxOf(0f, dy.toFloat()),
                    right = minOf(size.width, (dx + dw).toFloat()), bottom = minOf(size.height, (dy + dh).toFloat())) {
                    this@drawWithContent.drawContent()
                }
                drawImage(displayMask, dstOffset = IntOffset(dx, dy), dstSize = IntSize(dw, dh),
                    blendMode = BlendMode.DstIn)
            }) {
        HorizontalPager(
            state = pager,
            modifier = Modifier.fillMaxWidth().height(carouselHeight)
                .offset(y = carouselCenterY - carouselHeight / 2)
                .drawWithContent {
                    // Measured screen-plane Jacobian at the center of the row:
                    // slope ~7.7 degrees, near-vertical side, compressed height.
                    val cx = size.width / 2
                    val cy = size.height / 2
                    val a = 1f; val b = .135f; val c = .025f; val d = .927f
                    val transform = android.graphics.Matrix().apply {
                        setValues(floatArrayOf(a, c, cx - a * cx - c * cy,
                            b, d, cy - b * cx - d * cy, 0f, 0f, 1f))
                    }
                    drawIntoCanvas { canvas ->
                        val native = canvas.nativeCanvas
                        val saved = native.save()
                        native.concat(transform)
                        this@drawWithContent.drawContent()
                        native.restoreToCount(saved)
                    }
                }.testTag("appIcon.carousel"),
            pageSize = PageSize.Fixed(iconWidth),
            contentPadding = PaddingValues(horizontal = (width - iconWidth) / 2),
            pageSpacing = width * .10f,
            userScrollEnabled = !busy,
        ) { page ->
            val icon = LauncherIcon.entries[page]
            val bitmap = remember(context, icon) {
                context.getDrawable(icon.iconResource)?.toBitmap(256, 256)?.asImageBitmap()
            }
            val label = stringResource(icon.labelResource)
            Column(
                Modifier.fillMaxWidth().graphicsLayer {
                    val offset = page - pager.currentPage - pager.currentPageOffsetFraction
                    val distance = abs(offset).coerceAtMost(1f)
                    if (motion) {
                        scaleX = 1f - distance * .12f
                        scaleY = scaleX
                        alpha = 1f - distance * .24f
                        renderEffect = if (distance > .12f && blur.isNotEmpty()) {
                            blur[(distance * blur.size).toInt().coerceIn(0, blur.lastIndex)]
                        } else null
                    }
                }.selectable(
                    selected = page == pager.currentPage, enabled = !busy, role = Role.RadioButton,
                    onClick = { onSelect(page) },
                ).semantics { contentDescription = label }.testTag("appIcon.choice.${icon.name}"),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(Spacing.sm),
            ) {
                if (bitmap != null) Image(bitmap, null, Modifier.size(iconWidth))
                Text("Hadithly", style = ChromeType.caption, color = Color.White, textAlign = TextAlign.Center)
            }
        }
        }
        Box(
            Modifier.align(Alignment.BottomCenter).fillMaxWidth().height(height * .29f)
                .background(Brush.verticalGradient(listOf(Color.Transparent, colors.background)))
        )
    }
}
