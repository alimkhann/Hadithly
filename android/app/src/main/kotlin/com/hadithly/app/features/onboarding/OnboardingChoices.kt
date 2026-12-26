package com.hadithly.app.features.onboarding

import android.app.ActivityManager
import android.content.res.Resources
import android.view.accessibility.AccessibilityManager
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.interaction.collectIsDraggedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.PageSize
import androidx.compose.foundation.pager.PagerDefaults
import androidx.compose.foundation.pager.PagerSnapDistance
import androidx.compose.foundation.pager.VerticalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.BlurEffect
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.changedToUpIgnoreConsumed
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.hadithly.app.R
import com.hadithly.app.core.data.SupportedLanguages
import com.hadithly.app.core.preferences.ReaderTheme
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.HadithlyWordmark
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.LocalWadiScene
import com.hadithly.app.core.theme.LocalWadiSelect
import com.hadithly.app.core.theme.ScenerySample
import com.hadithly.app.core.theme.WadiScene
import com.hadithly.app.core.theme.rememberMotionAllowed
import com.hadithly.app.core.theme.wadiGlass
import com.hadithly.app.features.library.CollectionCover
import java.text.Collator
import java.time.format.TextStyle
import java.time.temporal.WeekFields
import java.util.Locale
import kotlin.math.abs
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.launch

@Composable
fun WelcomeScreen() {
    val colors = LocalHadithlyColors.current
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val compact = maxHeight < 420.dp || LocalDensity.current.fontScale > 1.6f
        val available = maxHeight
        val wordmarkWidth = minOf(maxWidth * .68f, with(LocalDensity.current) { 137.sp.toDp() })
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).heightIn(min = available),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Spacer(Modifier.height(if (compact) 6.dp else 30.dp))
            HadithlyWordmark(
                color = colors.textPrimary,
                modifier = Modifier.width(wordmarkWidth)
            )
            Spacer(Modifier.weight(1f))
            WelcomeShelf(
                Modifier.fillMaxWidth().height((available * .47f).coerceIn(150.dp, 376.dp))
            )
            Spacer(Modifier.weight(1f))
            Box(Modifier.fillMaxWidth().padding(horizontal = 24.dp)) {
                IntroHeading(
                    stringResource(R.string.la2_welcome),
                    Modifier.widthIn(max = 278.dp),
                    welcome = !compact
                )
            }
            Spacer(Modifier.height(if (compact) 8.dp else 44.dp))
        }
    }
}

@Composable
internal fun WelcomeShelf(
    modifier: Modifier,
    clearEdges: Boolean = false,
    sideReveal: () -> Float = { 1f }
) {
    val books =
        remember(clearEdges) {
            if (clearEdges) listOf(6, 5, 2, 1, 3, 4, 7) else listOf(1, 3, 4, 5, 6, 7, 2)
        }
    val initialPage = books.size * 500 + (if (clearEdges) 3 else 0)
    val pager = rememberPagerState(initialPage = initialPage) { books.size * 1001 }
    val touch = LocalContext.current.getSystemService(AccessibilityManager::class.java)
    val moving = rememberMotionAllowed() && touch?.isTouchExplorationEnabled != true
    val dragged by pager.interactionSource.collectIsDraggedAsState()
    LaunchedEffect(moving, dragged) {
        if (!moving || dragged) return@LaunchedEffect
        var first = true
        while (true) {
            delay(if (clearEdges) (if (first) 2800L else 3200L) else 3500L)
            if (pager.isScrollInProgress) continue
            if (pager.currentPage < books.size ||
                pager.currentPage >= pager.pageCount - books.size
            ) {
                pager.scrollToPage(books.size * 500 + pager.currentPage % books.size)
            }
            pager.animateScrollToPage(
                pager.currentPage + 1,
                animationSpec = if (clearEdges) {
                    tween(
                        1000,
                        easing = CubicBezierEasing(.42f, 0f, .58f, 1f)
                    )
                } else {
                    tween(740)
                }
            )
            first = false
        }
    }
    BoxWithConstraints(
        modifier.clearAndSetSemantics {}.drawWithCache {
            val height = size.height * 1.58f
            val top = (size.height - height) * .5f
            val shade = Brush.verticalGradient(
                colors = listOf(
                    Color.Transparent,
                    Color.Black.copy(alpha = .37f),
                    Color.Black.copy(alpha = .42f),
                    Color.Transparent
                ),
                startY = top,
                endY = top + height
            )
            onDrawBehind {
                drawRect(shade, topLeft = Offset(0f, top), size = Size(size.width, height))
            }
        }
    ) {
        val width = if (clearEdges) {
            minOf(maxWidth * .43f, maxHeight * .65f)
        } else {
            minOf(maxWidth * .424f, maxHeight * .55f)
        }
        val fade = remember {
            Brush.horizontalGradient(
                0f to Color.Black.copy(alpha = .16f),
                .185f to Color.Black,
                .815f to Color.Black,
                1f to Color.Black.copy(alpha = .16f)
            )
        }
        HorizontalPager(
            pager,
            contentPadding = PaddingValues(horizontal = (maxWidth - width) / 2),
            pageSpacing = if (clearEdges) 12.dp else 18.dp,
            flingBehavior = PagerDefaults.flingBehavior(
                state = pager,
                pagerSnapDistance = PagerSnapDistance.atMost(if (clearEdges) 7 else 1)
            ),
            modifier = if (clearEdges) {
                Modifier.fillMaxSize()
            } else {
                Modifier.fillMaxSize().graphicsLayer {
                    compositingStrategy = CompositingStrategy.Offscreen
                }.drawWithContent {
                    drawContent()
                    drawRect(fade, blendMode = BlendMode.DstIn)
                }
            }
        ) { page ->
            CollectionCover(
                books[page % books.size],
                Modifier.width(width).aspectRatio(.666f).graphicsLayer {
                    val delta = abs(
                        page - pager.currentPage - pager.currentPageOffsetFraction
                    ).coerceAtMost(1f)
                    val sideVisibility = if (clearEdges &&
                        delta > .1f
                    ) {
                        sideReveal().coerceIn(0f, 1f)
                    } else {
                        1f
                    }
                    alpha = if (clearEdges) sideVisibility else 1f - .27f * delta
                    if (clearEdges) {
                        translationY = (1f - sideVisibility) * 12.dp.toPx()
                        if (android.os.Build.VERSION.SDK_INT >= 31 && sideVisibility < .95f) {
                            val blur = (1f - sideVisibility) * 5.dp.toPx()
                            renderEffect = BlurEffect(blur, blur, TileMode.Decal)
                        } else {
                            renderEffect = null
                        }
                        val coverScale = 1.075f * (1f - .12f * delta * delta * (3f - 2f * delta))
                        scaleX = coverScale
                        scaleY = coverScale
                    }
                }
            )
        }
    }
}

@Composable
internal fun AccountBooks(modifier: Modifier = Modifier) {
    BoxWithConstraints(
        modifier.fillMaxWidth().heightIn(max = 265.dp),
        contentAlignment = Alignment.Center
    ) {
        val width = minOf(maxWidth * .29f, maxHeight * .51f)
        listOf(2 to -1, 3 to 1, 1 to 0).forEach { (index, offset) ->
            CollectionCover(
                index,
                Modifier.offset(
                    x = width * .72f * offset,
                    y = if (offset ==
                        0
                    ) {
                        (-12).dp
                    } else {
                        0.dp
                    }
                )
                    .width(if (offset == 0) width else width * .87f).aspectRatio(.666f)
            )
        }
    }
}

internal fun orderedLanguages(): List<Pair<String, String>> {
    val system = Resources.getSystem().configuration.locales
    val locale = system[0] ?: Locale.ENGLISH
    val supported = SupportedLanguages.all
    val offered = buildList {
        add(locale.language)
        val region = locale.country
        if (region.isNotEmpty()) {
            if (region == "KZ") addAll(listOf("kk", "ru", "en"))
            val regional = android.icu.util.ULocale.getAvailableLocales().asSequence()
                .filter { it.country == region }.map { it.language }.toSet()
            addAll(regional.sorted())
        }
        for (index in 1 until system.size()) add(system[index].language)
        add("en")
    }.distinct()
    val collator = Collator.getInstance(locale)
    return supported.sortedWith(
        compareBy<Pair<String, String>> {
            offered.indexOf(it.first.substringBefore('-')).let { rank ->
                if (rank <
                    0
                ) {
                    Int.MAX_VALUE
                } else {
                    rank
                }
            }
        }.thenComparator { l, r -> collator.compare(l.second, r.second) }
    )
}

@Composable
fun LanguagePickerScreen(selection: String, onSelect: (String) -> Unit) {
    val useDial = rememberMotionAllowed() && !rememberTouchExploration() &&
        LocalDensity.current.fontScale < 1.3f
    SearchableLanguages("onboarding.language", 24.dp, onSelect) { options, searching, choose ->
        if (!searching && useDial && options.isNotEmpty()) {
            LanguageDial(options, selection, choose)
        } else {
            val colors = LocalHadithlyColors.current
            LazyColumn(
                modifier = Modifier.fillMaxSize().selectableGroup().testTag(
                    "onboarding.language.list"
                ),
                contentPadding = PaddingValues(horizontal = 24.dp, vertical = 12.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp)
            ) {
                items(options, key = { it.first }) { (code, name) ->
                    val current = code == selection
                    Row(
                        Modifier.fillMaxWidth().heightIn(min = 58.dp).wadiGlass(ChromeShapes.pill)
                            .background(if (current) colors.interactive else Color.Transparent)
                            .selectable(current, role = Role.RadioButton, onClick = {
                                choose(code)
                            })
                            .testTag(
                                "onboarding.language.$code"
                            ).padding(horizontal = 18.dp, vertical = 8.dp),
                        horizontalArrangement = Arrangement.spacedBy(18.dp),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Text(
                            SupportedLanguages.flag(code),
                            fontSize = 20.sp,
                            modifier = Modifier.clearAndSetSemantics {
                            }
                        )
                        Text(
                            name,
                            style = ChromeType.body,
                            color = if (current) colors.onInteractive else colors.textPrimary
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun rememberTouchExploration(): Boolean {
    val context = LocalContext.current
    val manager = remember(context) { context.getSystemService(AccessibilityManager::class.java) }
    var enabled by remember(manager) { mutableStateOf(manager?.isTouchExplorationEnabled == true) }
    DisposableEffect(manager) {
        val listener = AccessibilityManager.TouchExplorationStateChangeListener { enabled = it }
        manager?.addTouchExplorationStateChangeListener(listener)
        onDispose { manager?.removeTouchExplorationStateChangeListener(listener) }
    }
    return enabled
}

@Composable
internal fun LanguageDial(
    options: List<Pair<String, String>>,
    selection: String,
    onSelect: (String) -> Unit
) {
    val colors = LocalHadithlyColors.current
    val scope = rememberCoroutineScope()
    val initial = remember { options.indexOfFirst { it.first == selection }.coerceAtLeast(0) }
    val pager = rememberPagerState(initialPage = options.size + initial) { options.size * 3 }
    val select by rememberUpdatedState(onSelect)
    val current by rememberUpdatedState(selection)
    var pointerReleased by remember(pager) { mutableStateOf(true) }
    val view = LocalView.current
    val lowRam = remember(view) {
        view.context.getSystemService(ActivityManager::class.java)?.isLowRamDevice == true
    }
    val density = LocalDensity.current.density
    val blurLevels = remember(density, view, lowRam) {
        if (android.os.Build.VERSION.SDK_INT >= 31 && !lowRam && view.isHardwareAccelerated) {
            listOf(1f, 2.5f, 4f).map { radius ->
                BlurEffect(radius * density, radius * density, TileMode.Decal)
            }
        } else {
            emptyList()
        }
    }
    LaunchedEffect(selection) {
        val index = options.indexOfFirst { it.first == selection }
        if (index >= 0 && !pager.isScrollInProgress && pager.currentPage % options.size != index) {
            pager.scrollToPage(options.size + index)
        }
    }
    LaunchedEffect(pager) {
        snapshotFlow {
            pager.isScrollInProgress to pager.settledPage
        }.drop(1).collect { (scrolling, page) ->
            if (scrolling) return@collect
            val position = page % options.size
            if (!pointerReleased) {
                pointerReleased = true
                val selectedIndex = options.indexOfFirst { it.first == current }
                if (selectedIndex >= 0 &&
                    selectedIndex != position
                ) {
                    pager.scrollToPage(options.size + selectedIndex)
                }
                return@collect
            }
            if (current != options[position].first) select(options[position].first)
            if (page < options.size ||
                page >= options.size * 2
            ) {
                pager.scrollToPage(options.size + position)
            }
        }
    }
    val fade = remember {
        Brush.verticalGradient(
            0f to Color.Transparent,
            .18f to Color.Black,
            .82f to Color.Black,
            1f to Color.Transparent
        )
    }
    BoxWithConstraints(Modifier.fillMaxSize().padding(horizontal = 24.dp)) {
        val pitch = 64.dp * LocalDensity.current.fontScale.coerceIn(1f, 1.7f)
        VerticalPager(
            pager,
            pageSize = PageSize.Fixed(pitch),
            contentPadding = PaddingValues(
                vertical = (
                    (
                        maxHeight -
                            pitch
                        ) /
                        2
                    ).coerceAtLeast(0.dp)
            ),
            modifier = Modifier.fillMaxSize().pointerInput(pager) {
                awaitEachGesture {
                    val down =
                        awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
                    pointerReleased = false
                    while (true) {
                        val event = awaitPointerEvent(PointerEventPass.Initial)
                        val change = event.changes.firstOrNull { it.id == down.id } ?: break
                        if (change.changedToUpIgnoreConsumed()) {
                            pointerReleased = !change.isConsumed
                            break
                        }
                    }
                }
            }.graphicsLayer {
                compositingStrategy =
                    CompositingStrategy.Offscreen
            }
                .drawWithContent {
                    drawContent()
                    drawRect(fade, blendMode = BlendMode.DstIn)
                }.testTag("onboarding.dial")
        ) { page ->
            val (code, name) = options[page % options.size]
            val active = page == pager.currentPage
            val fill = if (active) colors.interactive.copy(alpha = .96f) else Color.Transparent
            Row(
                Modifier.fillMaxWidth().height(pitch - 6.dp).graphicsLayer {
                    val delta = abs(page - pager.currentPage - pager.currentPageOffsetFraction)
                    scaleX = (1f - .081f * delta).coerceAtLeast(.62f)
                    scaleY = scaleX
                    alpha = (1f - .145f * delta).coerceAtLeast(.08f)
                    val blurIndex = when {
                        delta < 2.6f -> -1
                        delta < 3.3f -> 0
                        delta < 4.2f -> 1
                        else -> 2
                    }
                    renderEffect = blurLevels.getOrNull(blurIndex)
                }.wadiGlass(CircleShape, .79f).background(fill)
                    .selectable(active, role = Role.RadioButton, onClick = {
                        pointerReleased = true
                        scope.launch { pager.animateScrollToPage(page) }
                    }).testTag("onboarding.language.$code").padding(horizontal = 18.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(18.dp)
            ) {
                Text(
                    SupportedLanguages.flag(code),
                    fontSize = 20.sp,
                    modifier = Modifier.clearAndSetSemantics {
                    }
                )
                Text(
                    name,
                    color = if (active) colors.onInteractive else colors.textPrimary,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                    fontSize = 17.sp,
                    lineHeight = 20.sp,
                    fontWeight = if (active) FontWeight.SemiBold else FontWeight.Medium
                )
            }
        }
    }
}

@Composable
internal fun SceneryPicker(theme: ReaderTheme? = null, setTheme: ((ReaderTheme) -> Unit)? = null) {
    val scene = LocalWadiScene.current
    val select = LocalWadiSelect.current
    val scope = rememberCoroutineScope()
    val colors = LocalHadithlyColors.current
    val motion = rememberMotionAllowed()
    val pager = rememberPagerState(initialPage = scene.ordinal) { WadiScene.entries.size }
    LaunchedEffect(pager) {
        snapshotFlow { pager.settledPage }.collect { select(WadiScene.entries[it]) }
    }
    BoxWithConstraints(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
        val frame = minOf(maxWidth * .414f, (maxHeight * .50f).coerceIn(92.dp, 212.dp))
        val shelfInset = (maxWidth - frame) / 2
        Column(
            Modifier.verticalScroll(rememberScrollState()),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            HorizontalPager(
                pager,
                contentPadding = PaddingValues(horizontal = shelfInset),
                pageSpacing = 14.dp,
                modifier = Modifier.fillMaxWidth().testTag("onboarding.scenery")
            ) { page ->
                val item = WadiScene.entries[page]
                val active = page == pager.currentPage
                Column(
                    Modifier.graphicsLayer {
                        val delta = abs(
                            page - pager.currentPage - pager.currentPageOffsetFraction
                        ).coerceAtMost(1f)
                        scaleX = 1f - delta * .16f
                        scaleY = scaleX
                        alpha = 1f - delta * .19f
                    }.selectable(active, role = Role.RadioButton, onClick = {
                        scope.launch {
                            if (motion) {
                                pager.animateScrollToPage(
                                    page
                                )
                            } else {
                                pager.scrollToPage(page)
                            }
                        }
                    }).testTag("onboarding.theme.${item.name}"),
                    horizontalAlignment = Alignment.CenterHorizontally
                ) {
                    ScenerySample(
                        item,
                        Modifier.width(frame).aspectRatio(.81f)
                            .border(
                                2.dp,
                                if (active) colors.textPrimary else Color.Transparent,
                                RoundedCornerShape(24.dp)
                            )
                            .padding(5.dp).clip(RoundedCornerShape(19.dp))
                    )
                    Spacer(Modifier.height(14.dp))
                    Text(item.title, color = colors.textPrimary, style = ChromeType.section)
                }
            }
            if (theme != null && setTheme != null) {
                Spacer(Modifier.height(18.dp))
                Row(
                    Modifier.fillMaxWidth().padding(
                        horizontal = 24.dp
                    ).wadiGlass(CircleShape).padding(2.dp)
                ) {
                    for ((mode, name) in listOf(
                        ReaderTheme.LIGHT to "Light",
                        ReaderTheme.DARK to "Dark"
                    )) {
                        val active = theme == mode
                        Box(
                            Modifier.weight(
                                1f
                            ).heightIn(
                                min = 38.dp
                            ).clip(
                                CircleShape
                            ).background(
                                if (active) {
                                    colors.textPrimary.copy(
                                        alpha = .25f
                                    )
                                } else {
                                    Color.Transparent
                                }
                            )
                                .selectable(active, role = Role.RadioButton, onClick = {
                                    setTheme(mode)
                                }),
                            contentAlignment = Alignment.Center
                        ) {
                            Text(
                                nativeText(name),
                                color = colors.textPrimary,
                                style = ChromeType.label
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
internal fun ReadingGoal() {
    val context = LocalContext.current
    val colors = LocalHadithlyColors.current
    val prefs = remember { context.getSharedPreferences("reading.goal", 0) }
    var days by remember { mutableIntStateOf(prefs.getInt("days", 127).coerceIn(0, 127)) }
    var minutes by remember { mutableIntStateOf(prefs.getInt("minutes", 5).coerceIn(1, 60)) }
    val locale = LocalConfiguration.current.locales[0] ?: Locale.ENGLISH
    val first = WeekFields.of(locale).firstDayOfWeek
    Column(
        Modifier.fillMaxWidth().padding(
            horizontal = 24.dp
        ).verticalScroll(rememberScrollState()).wadiGlass().padding(12.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Column(Modifier.weight(1f)) {
                Text(
                    nativeText("Minutes per day"),
                    color = colors.textPrimary,
                    style = ChromeType.section
                )
                Text(
                    minutes.toString(),
                    color = colors.textPrimary,
                    style = ChromeType.rootHeading,
                    modifier = Modifier.testTag("onboarding.minutes")
                )
            }
            Row(Modifier.wadiGlass(CircleShape, .55f)) {
                for (amount in listOf(-1, 1)) {
                    IconButton(
                        {
                            minutes = (minutes + amount).coerceIn(1, 60)
                            prefs.edit().putInt("minutes", minutes).apply()
                        },
                        enabled = minutes + amount in 1..60,
                        modifier = Modifier.size(
                            46.dp
                        ).testTag("onboarding.minutes.$amount")
                    ) {
                        Icon(
                            if (amount < 0) Icons.Filled.Remove else Icons.Filled.Add,
                            nativeText(
                                if (amount <
                                    0
                                ) {
                                    "Decrease minutes"
                                } else {
                                    "Increase minutes"
                                }
                            ),
                            tint = colors.textPrimary
                        )
                    }
                }
            }
        }
        HorizontalDivider(color = colors.textPrimary.copy(alpha = .1f))
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            Text(
                nativeText("Reading days"),
                color = colors.textPrimary,
                style = ChromeType.section,
                modifier = Modifier.weight(1f)
            )
            Text(
                "${Integer.bitCount(days)} / 7",
                color = colors.textPrimary,
                style = ChromeType.section
            )
        }
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            repeat(7) { index ->
                val day = first.plus(index.toLong())
                val bit = 1 shl (day.value - 1)
                val selected = days and bit != 0
                val fullName = day.getDisplayName(TextStyle.FULL, locale)
                Box(
                    Modifier.weight(1f).aspectRatio(1f).clip(CircleShape)
                        .background(
                            if (selected) {
                                colors.interactive
                            } else {
                                colors.textPrimary.copy(
                                    alpha = .13f
                                )
                            }
                        )
                        .selectable(selected, role = Role.Checkbox, onClick = {
                            days = days xor bit
                            prefs.edit().putInt("days", days).apply()
                        }).semantics {
                            contentDescription = fullName
                        }.testTag("onboarding.day.${day.name}"),
                    contentAlignment = Alignment.Center
                ) {
                    Text(
                        day.getDisplayName(TextStyle.NARROW, locale),
                        color = if (selected) colors.onInteractive else colors.textPrimary,
                        fontWeight = FontWeight.SemiBold,
                        maxLines = 1
                    )
                }
            }
        }
    }
}
