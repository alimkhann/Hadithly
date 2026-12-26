package com.hadithly.app.features.onboarding

import android.content.res.Resources
import android.view.accessibility.AccessibilityManager
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.FastOutLinearInEasing
import androidx.compose.animation.core.LinearOutSlowInEasing
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.background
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
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.wrapContentSize
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.pager.PageSize
import androidx.compose.foundation.pager.VerticalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.KeyboardArrowLeft
import androidx.compose.material.icons.filled.Cancel
import androidx.compose.material.icons.filled.Check
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.BlurEffect
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.PathFillType
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.PathParser
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.LocalOnboardingGlassBackdrop
import com.hadithly.app.core.theme.OnboardingGlassLayer
import com.hadithly.app.core.theme.onboardingGlass
import com.hadithly.app.core.theme.rememberMotionAllowed
import com.hadithly.app.core.theme.wadiGlass
import java.util.Locale
import kotlin.math.abs
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.launch

@Composable
private fun previewLocale(localeTag: String?): Locale = localeTag?.let(Locale::forLanguageTag)
    ?: LocalConfiguration.current.locales[0] ?: Locale.ENGLISH

@Composable
private fun PreviewHeading(text: String, modifier: Modifier = Modifier) {
    Text(
        text,
        modifier.semantics { heading() },
        style = ChromeType.rootHeading,
        color = LocalHadithlyColors.current.textPrimary
    )
}

@Composable
internal fun PreviewOnboardingLanguageScreen(
    selection: String,
    onSelect: (String) -> Unit,
    onboardingRequestId: String,
    suggestions: List<String>? = null,
    localeTag: String? = selection
) {
    val locale = previewLocale(localeTag)
    val preferred = remember {
        val locales = Resources.getSystem().configuration.locales
        (0 until locales.size()).map { locales[it].toLanguageTag() }
    }
    val region = remember { Resources.getSystem().configuration.locales[0]?.country }
    val context = LocalContext.current
    var resolved by remember {
        mutableStateOf(PreviewLanguagePolicy.cachedSuggestions(context, preferred, region))
    }
    LaunchedEffect(suggestions) {
        if (suggestions == null) resolved = PreviewLanguagePolicy.lookup(preferred, region, context)
    }
    val ordered =
        remember(resolved, suggestions) { PreviewLanguagePolicy.ordered(suggestions ?: resolved) }
    val motion = rememberMotionAllowed()
    val exploration =
        context.getSystemService(AccessibilityManager::class.java)?.isTouchExplorationEnabled ==
            true
    val useDial = motion && !exploration && LocalDensity.current.fontScale < 1.3f
    var query by rememberSaveable { mutableStateOf("") }
    var lingered by remember { mutableStateOf(false) }
    var showingRequest by rememberSaveable { mutableStateOf(false) }
    var requestCompleted by remember(onboardingRequestId) {
        mutableStateOf(PreviewLanguageRequests.completed(context, onboardingRequestId))
    }
    val filtered =
        remember(query, ordered, locale) { PreviewLanguagePolicy.matching(query, ordered, locale) }
    val filtering = query.isNotBlank()
    val requestAvailable =
        PreviewLanguageRequests.available && !requestCompleted && onboardingRequestId.isNotBlank()
    val revealRequest = requestAvailable && (lingered || filtering && filtered.isEmpty())
    var textVisible by remember { mutableStateOf(false) }
    LaunchedEffect(revealRequest) {
        textVisible = false
        if (revealRequest) {
            if (motion) delay(110)
            textVisible = true
        }
    }
    LaunchedEffect(requestAvailable) {
        if (requestAvailable) {
            delay(12_000)
            lingered = true
        }
    }
    val dim by animateFloatAsState(
        if (revealRequest) 1f else 0f,
        if (motion) tween(220) else snap(),
        label = "request dim"
    )
    val prompt by animateFloatAsState(
        if (textVisible) 1f else 0f,
        if (motion) tween(180) else snap(),
        label = "request prompt"
    )
    val colors = LocalHadithlyColors.current
    val focus = LocalFocusManager.current
    val haptics = LocalHapticFeedback.current
    fun choose(code: String) {
        if (selection != code) haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
        onSelect(code)
    }
    Column(Modifier.fillMaxSize().imePadding().padding(top = 12.dp)) {
        PreviewHeading(
            PreviewOnboardingCopy.get("la2.language", locale.toLanguageTag()),
            Modifier.padding(horizontal = 24.dp).padding(bottom = 16.dp).previewRouteBeat(0, 3)
        )
        Box(Modifier.weight(1f).fillMaxWidth()) {
            // The search field floats above the full dial viewport, just as on iOS.
            // Keeping the dial's center independent of search height also prevents a jump when clear appears.
            if (!filtering && useDial) {
                key(ordered.map { it.code }) {
                    PreviewLanguageDial(
                        ordered,
                        selection,
                        ::choose,
                        Modifier.offset(y = (-6).dp).previewRouteBeat(2, 3)
                    )
                }
            } else {
                Box(Modifier.fillMaxSize().padding(top = 54.dp).previewRouteBeat(2, 3)) {
                    if (filtered.isEmpty()) {
                        Text(
                            PreviewOnboardingCopy.get("No results", locale.toLanguageTag()),
                            Modifier.align(Alignment.Center),
                            style = ChromeType.body,
                            color = colors.textSecondary
                        )
                    } else {
                        PreviewLanguageList(
                            filtered,
                            selection,
                            locale,
                            "onboarding.language"
                        ) { code ->
                            focus.clearFocus()
                            query = ""
                            choose(code)
                        }
                    }
                }
            }
            if (dim > 0f) {
                // Keep the dim beneath the floating search field continuous with
                // the dial/list instead of starting at a hard 48dp boundary.
                val featherEnd = with(LocalDensity.current) { 96.dp.toPx() }
                Box(
                    Modifier.matchParentSize().background(
                        Brush.verticalGradient(
                            0f to colors.background.copy(alpha = 0f),
                            .35f to colors.background.copy(alpha = 0f),
                            1f to colors.background.copy(alpha = .16f * dim),
                            startY = 0f,
                            endY = featherEnd
                        )
                    )
                )
            }
            if (revealRequest || prompt > 0f) {
                Box(
                    Modifier.align(Alignment.BottomCenter).fillMaxWidth().graphicsLayer {
                        alpha =
                            prompt
                    }
                        .background(
                            Brush.verticalGradient(
                                listOf(
                                    Color.Transparent,
                                    colors.background.copy(alpha = .85f),
                                    colors.background
                                )
                            )
                        )
                        .padding(top = 20.dp)
                ) {
                    Text(
                        PreviewOnboardingCopy.get("Request a language", locale.toLanguageTag()),
                        modifier = Modifier.fillMaxWidth().heightIn(
                            min = 48.dp
                        ).testTag("onboarding.language.request")
                            .clickable(enabled = revealRequest && textVisible) {
                                focus.clearFocus()
                                showingRequest = true
                            }.wrapContentSize(),
                        style = ChromeType.label,
                        color = colors.textPrimary
                    )
                }
            }
            PreviewSearchField(
                query,
                { query = it },
                locale,
                query.length >= 2 || filtering && filtered.isEmpty(),
                "onboarding.language",
                Modifier.align(Alignment.TopCenter).previewRouteBeat(1, 3)
            )
        }
    }
    if (showingRequest &&
        PreviewLanguageRequests.available
    ) {
        PreviewLanguageRequestDialog(
            query,
            locale,
            onboardingRequestId,
            onClose = { showingRequest = false },
            onComplete = { requestCompleted = true }
        )
    }
}

@Composable
internal fun PreviewReadingLanguagePicker(
    selection: String,
    localeTag: String,
    modifier: Modifier = Modifier,
    onSelect: (String) -> Unit
) {
    val locale = previewLocale(localeTag)
    val context = LocalContext.current
    val preferred = remember {
        val locales = Resources.getSystem().configuration.locales
        (0 until locales.size()).map { locales[it].toLanguageTag() }
    }
    val region = remember { Resources.getSystem().configuration.locales[0]?.country }
    val ordered = remember(context, preferred, region) {
        PreviewLanguagePolicy.ordered(
            PreviewLanguagePolicy.cachedSuggestions(context, preferred, region)
        )
    }
    val colors = LocalHadithlyColors.current
    val focus = LocalFocusManager.current
    val haptics = LocalHapticFeedback.current
    val motion = rememberMotionAllowed()
    val exploration =
        context.getSystemService(AccessibilityManager::class.java)?.isTouchExplorationEnabled ==
            true
    val useDial = motion && !exploration && LocalDensity.current.fontScale < 1.3f
    var query by remember { mutableStateOf("") }
    val filtered =
        remember(query, ordered, locale) { PreviewLanguagePolicy.matching(query, ordered, locale) }
    val filtering = query.isNotBlank()
    val prefix = "onboarding.readingLanguage"
    fun choose(code: String) {
        if (selection == code) return
        haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
        onSelect(code)
    }

    Box(modifier.fillMaxWidth()) {
        if (!filtering && useDial) {
            PreviewLanguageDial(
                ordered,
                selection,
                ::choose,
                Modifier.offset(y = (-6).dp),
                prefix = prefix,
                embedded = true
            )
        } else {
            Box(Modifier.fillMaxSize().padding(top = 54.dp)) {
                if (filtered.isEmpty()) {
                    Text(
                        PreviewOnboardingCopy.get("No results", localeTag),
                        Modifier.align(Alignment.Center),
                        style = ChromeType.body,
                        color = colors.textSecondary
                    )
                } else {
                    PreviewLanguageList(
                        filtered,
                        selection,
                        locale,
                        prefix,
                        showSelectedInitially = !filtering,
                        embedded = true
                    ) { code ->
                        focus.clearFocus()
                        query = ""
                        choose(code)
                    }
                }
            }
        }
        PreviewSearchField(
            query,
            { query = it },
            locale,
            query.length >= 2 || filtering && filtered.isEmpty(),
            prefix,
            Modifier.align(Alignment.TopCenter),
            embedded = true
        )
    }
}

@Composable
private fun PreviewSearchField(
    query: String,
    onChange: (String) -> Unit,
    locale: Locale,
    showClear: Boolean,
    prefix: String,
    modifier: Modifier = Modifier,
    embedded: Boolean = false
) {
    val colors = LocalHadithlyColors.current
    val focus = LocalFocusManager.current
    val motion = rememberMotionAllowed()
    val opacity by animateFloatAsState(
        if (showClear) 1f else 0f,
        if (motion) tween(170) else snap(),
        label = "search clear"
    )
    val glass = if (embedded) {
        Modifier.onboardingGlass(ChromeShapes.pill, layer = OnboardingGlassLayer.Embedded)
    } else {
        Modifier.onboardingGlass(ChromeShapes.pill)
    }
    Row(
        modifier.fillMaxWidth().padding(horizontal = 24.dp).heightIn(min = 48.dp).then(glass)
            .padding(start = 16.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        BasicTextField(
            value = query, onValueChange = onChange,
            modifier = Modifier.weight(1f).testTag("$prefix.search"), singleLine = true,
            textStyle = ChromeType.body.copy(color = colors.textPrimary),
            cursorBrush = SolidColor(
                colors.textPrimary
            ),
            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
            keyboardActions = KeyboardActions(onSearch = { focus.clearFocus() }),
            decorationBox = { inner ->
                Box(Modifier.fillMaxWidth()) {
                    if (query.isEmpty()) {
                        Text(
                            PreviewOnboardingCopy.get("Search", locale.toLanguageTag()),
                            style = ChromeType.body,
                            color = colors.textSecondary
                        )
                    }
                    inner()
                }
            }
        )
        IconButton(
            onClick = { onChange("") },
            enabled = showClear,
            modifier = Modifier.size(48.dp).testTag("$prefix.search.clear").graphicsLayer {
                alpha = opacity
                scaleX = .75f + .25f * opacity
                scaleY = scaleX
            }
        ) {
            Icon(
                Icons.Filled.Cancel,
                PreviewOnboardingCopy.get("Clear search", locale.toLanguageTag()),
                tint = colors.textPrimary
            )
        }
    }
}

@Composable
private fun PreviewLanguageDial(
    options: List<PreviewLanguage>,
    selection: String,
    onSelect: (String) -> Unit,
    modifier: Modifier = Modifier,
    prefix: String = "onboarding.language",
    embedded: Boolean = false
) {
    if (options.isEmpty()) return
    val scope = rememberCoroutineScope()
    val middle = options.size * 50
    val initial = options.indexOfFirst { it.code == selection }.coerceAtLeast(0)
    val pager = rememberPagerState(initialPage = middle + initial) { options.size * 101 }
    val select by rememberUpdatedState(onSelect)
    val current by rememberUpdatedState(selection)
    var tapTarget by remember { mutableStateOf<String?>(null) }
    val density = LocalDensity.current.density
    val allowBlur =
        LocalOnboardingGlassBackdrop.current != null && android.os.Build.VERSION.SDK_INT >= 31
    val blurs = remember(density, allowBlur) {
        if (allowBlur) {
            listOf(1f, 2f, 3.2f).map { BlurEffect(it * density, it * density, TileMode.Decal) }
        } else {
            emptyList()
        }
    }
    LaunchedEffect(options, selection) {
        val idx = options.indexOfFirst { it.code == selection }
        if (idx >= 0 && tapTarget != selection && !pager.isScrollInProgress &&
            options[pager.currentPage % options.size].code != selection
        ) {
            pager.scrollToPage(middle + idx)
        }
    }
    LaunchedEffect(pager, options) {
        // The initial emission is layout, not a user's selection; a delayed
        // recommendation may re-create the dial without changing the chosen language.
        snapshotFlow {
            pager.isScrollInProgress to pager.settledPage
        }.drop(1).collect { (scrolling, page) ->
            if (!scrolling) {
                val index = page % options.size
                if (options[index].code != current) select(options[index].code)
                if (page < options.size * 2 || page >= pager.pageCount - options.size * 2) {
                    pager.scrollToPage(middle + index)
                }
            }
        }
    }
    BoxWithConstraints(modifier.fillMaxSize()) {
        val height = 58.dp
        val pitch = height + 4.dp
        val topClear = (48.dp / maxHeight.coerceAtLeast(1.dp)).coerceAtMost(.32f)
        val topSolid = ((48.dp + height) / maxHeight.coerceAtLeast(1.dp)).coerceIn(.21f, .48f)
        val fade = Brush.verticalGradient(
            0f to Color.Transparent,
            topClear to Color.Transparent,
            topSolid to Color.Black,
            .79f to Color.Black,
            1f to Color.Transparent
        )
        VerticalPager(
            pager,
            contentPadding = PaddingValues(
                horizontal = 24.dp,
                vertical = ((maxHeight - height) / 2).coerceAtLeast(0.dp)
            ),
            pageSize = PageSize.Fixed(height),
            pageSpacing = 4.dp,
            modifier = Modifier.fillMaxSize().graphicsLayer {
                compositingStrategy = CompositingStrategy.Offscreen
            }.drawWithContent {
                drawContent()
                drawRect(fade, blendMode = BlendMode.DstIn)
            }.testTag(
                if (prefix ==
                    "onboarding.language"
                ) {
                    "onboarding.dial"
                } else {
                    "$prefix.dial"
                }
            )
        ) { page ->
            val item = options[page % options.size]
            val active = page == pager.currentPage
            PreviewLanguageRow(
                item,
                active,
                prefix,
                Modifier.graphicsLayer {
                    val distance =
                        abs(page - pager.currentPage - pager.currentPageOffsetFraction) *
                            (pitch / height)
                    val horizon = (distance / 4.5f).coerceIn(0f, 1f)
                    scaleX = (1f - distance * .075f).coerceAtLeast(.69f)
                    scaleY = scaleX
                    alpha = 1f - .43f * horizon
                    transformOrigin = TransformOrigin(0f, .5f)
                    renderEffect = when {
                        distance > 4f -> blurs.getOrNull(2)
                        distance > 3.3f -> blurs.getOrNull(1)
                        distance > 2.65f -> blurs.getOrNull(0)
                        else -> null
                    }
                },
                embedded = embedded
            ) {
                tapTarget = item.code
                if (item.code != current) select(item.code)
                scope.launch {
                    try {
                        pager.animateScrollToPage(page)
                    } finally {
                        tapTarget = null
                    }
                }
            }
        }
    }
}

private fun Modifier.previewListFade(edge: Float = .08f): Modifier = graphicsLayer {
    compositingStrategy = CompositingStrategy.Offscreen
}.drawWithContent {
    drawContent()
    drawRect(
        Brush.verticalGradient(
            0f to Color.Transparent,
            edge to Color.Black,
            1f - edge to Color.Black,
            1f to Color.Transparent
        ),
        blendMode = BlendMode.DstIn
    )
}

@Composable
private fun PreviewLanguageList(
    options: List<PreviewLanguage>,
    selection: String?,
    locale: Locale,
    prefix: String,
    showSelectedInitially: Boolean = false,
    embedded: Boolean = false,
    onSelect: (String) -> Unit
) {
    val initial = if (showSelectedInitially) {
        options.indexOfFirst {
            it.code == selection
        }.coerceAtLeast(0)
    } else {
        0
    }
    val state = androidx.compose.foundation.lazy.rememberLazyListState(
        initialFirstVisibleItemIndex = initial
    )
    LazyColumn(
        Modifier.fillMaxSize().previewListFade().testTag("$prefix.list"),
        state = state,
        contentPadding = PaddingValues(horizontal = 24.dp, vertical = 14.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        items(options, key = { it.code }) { item ->
            PreviewLanguageRow(
                item,
                item.code == selection,
                prefix,
                secondary = if (prefix ==
                    "languageRequest"
                ) {
                    Locale.forLanguageTag(item.code).getDisplayLanguage(locale)
                        .takeUnless { it.equals(item.name, true) }
                } else {
                    null
                },
                embedded = embedded
            ) { onSelect(item.code) }
        }
    }
}

@Composable
private fun PreviewLanguageRow(
    item: PreviewLanguage,
    selected: Boolean,
    prefix: String,
    modifier: Modifier = Modifier,
    secondary: String? = null,
    embedded: Boolean = false,
    action: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    val events = remember { MutableInteractionSource() }
    val pressing by events.collectIsPressedAsState()
    val motion = rememberMotionAllowed()
    val glass = LocalOnboardingGlassBackdrop.current != null
    val size by animateFloatAsState(
        if (pressing && motion &&
            glass
        ) {
            1.035f
        } else {
            1f
        },
        tween(125),
        label = "row touch"
    )
    val request = prefix == "languageRequest"
    val whiteSelected = selected && !request
    val material = when {
        request -> Modifier.onboardingGlass(
            ChromeShapes.pill,
            selected = selected,
            pressed = pressing
        )
        selected -> Modifier.clip(
            ChromeShapes.pill
        ).background(colors.interactive.copy(alpha = .96f))
        embedded -> Modifier.onboardingGlass(
            ChromeShapes.pill,
            pressed = pressing,
            layer = OnboardingGlassLayer.Embedded
        )
        glass -> Modifier.wadiGlass(ChromeShapes.pill, strength = .67f, translucentFallback = true)
            .drawWithContent {
                if (pressing) drawRect(colors.textPrimary.copy(alpha = .075f))
                drawContent()
            }
        else -> Modifier.onboardingGlass(ChromeShapes.pill, source = null, pressed = pressing)
    }
    Row(
        modifier.fillMaxWidth().heightIn(min = 58.dp).graphicsLayer {
            scaleX = size
            scaleY = size
        }
            .then(material)
            .selectable(
                selected,
                interactionSource = events,
                indication = null,
                role = Role.RadioButton,
                onClick = action
            )
            .testTag("$prefix.${item.code}").padding(horizontal = 16.dp, vertical = 7.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.CenterVertically
    ) {
        Text(item.flag, modifier = Modifier.width(32.dp), fontSize = 22.sp)
        Column(Modifier.weight(1f)) {
            Text(
                item.name,
                color = if (whiteSelected) colors.onInteractive else colors.textPrimary,
                style = ChromeType.section.copy(fontSize = 17.sp),
                fontWeight = FontWeight.SemiBold
            )
            secondary?.let {
                Text(
                    it,
                    style = ChromeType.label,
                    color = if (whiteSelected) colors.onInteractive else colors.textSecondary
                )
            }
        }
        if (request &&
            selected
        ) {
            Icon(Icons.Filled.Check, null, Modifier.size(18.dp), tint = colors.textPrimary)
        }
    }
}

@Composable
private fun PreviewLanguageRequestDialog(
    initialQuery: String,
    locale: Locale,
    session: String,
    onClose: () -> Unit,
    onComplete: () -> Unit
) {
    val context = LocalContext.current
    val colors = LocalHadithlyColors.current
    val scope = rememberCoroutineScope()
    val focus = LocalFocusManager.current
    val haptics = LocalHapticFeedback.current
    var query by rememberSaveable { mutableStateOf(initialQuery) }
    var selected by rememberSaveable { mutableStateOf<String?>(null) }
    var result by remember { mutableStateOf<PreviewLanguageRequestResult?>(null) }
    var sending by remember { mutableStateOf(false) }
    val options = remember(query, locale) { PreviewLanguagePolicy.requestOptions(query, locale) }
    val completed = result?.complete == true
    Dialog(
        onDismissRequest = { if (!sending) onClose() },
        properties = DialogProperties(
            dismissOnBackPress = !sending,
            dismissOnClickOutside = false,
            usePlatformDefaultWidth = false
        )
    ) {
        CompositionLocalProvider(LocalOnboardingGlassBackdrop provides null) {
            Column(
                Modifier.fillMaxSize().background(
                    colors.background
                ).imePadding().padding(vertical = 16.dp)
            ) {
                Row(
                    Modifier.fillMaxWidth().padding(horizontal = 24.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    IconButton(
                        onClick = {
                            haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            onClose()
                        },
                        enabled = !sending,
                        modifier = Modifier.size(44.dp).onboardingGlass(ChromeShapes.pill)
                    ) {
                        Icon(
                            Icons.AutoMirrored.Filled.KeyboardArrowLeft,
                            PreviewOnboardingCopy.get("Back", locale.toLanguageTag()),
                            tint = colors.textPrimary
                        )
                    }
                    Text(
                        PreviewOnboardingCopy.get("Request a language", locale.toLanguageTag()),
                        Modifier.weight(1f).wrapContentSize(),
                        style = ChromeType.section,
                        color = colors.textPrimary
                    )
                    Spacer(Modifier.width(44.dp))
                }
                Spacer(Modifier.height(14.dp))
                PreviewSearchField(query, {
                    query = it
                }, locale, query.isNotEmpty(), "languageRequest")
                Spacer(Modifier.height(8.dp))
                Box(Modifier.weight(1f).fillMaxWidth()) {
                    if (options.isEmpty()) {
                        Text(
                            PreviewOnboardingCopy.get("No results", locale.toLanguageTag()),
                            Modifier.align(Alignment.Center),
                            style = ChromeType.body,
                            color = colors.textSecondary
                        )
                    } else {
                        PreviewLanguageList(options, selected, locale, "languageRequest") {
                            if (!sending && !completed) {
                                if (selected !=
                                    it
                                ) {
                                    haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                                }
                                selected = it
                                result = null
                                focus.clearFocus()
                            }
                        }
                    }
                }
                result?.let {
                    Text(
                        PreviewOnboardingCopy.get(it.copy, locale.toLanguageTag()),
                        Modifier.fillMaxWidth().padding(
                            12.dp
                        ).wrapContentSize().testTag("languageRequest.result"),
                        color = colors.textSecondary,
                        style = ChromeType.label
                    )
                }
                val enabled = !sending && (completed || selected != null)
                Box(
                    Modifier.fillMaxWidth().padding(horizontal = 24.dp).heightIn(min = 52.dp)
                        .onboardingGlass(ChromeShapes.pill).clickable(enabled = enabled) {
                            if (completed) {
                                onClose()
                            } else {
                                selected?.let { code ->
                                    sending = true
                                    result = null
                                    focus.clearFocus()
                                    scope.launch {
                                        result =
                                            PreviewLanguageRequests.send(context, code, session)
                                        sending = false
                                        if (result?.complete == true) onComplete()
                                    }
                                }
                            }
                        }.testTag("languageRequest.send"),
                    contentAlignment = Alignment.Center
                ) {
                    if (sending) {
                        CircularProgressIndicator(
                            Modifier.size(22.dp),
                            color = colors.textPrimary,
                            strokeWidth = 2.dp
                        )
                    } else {
                        Text(
                            PreviewOnboardingCopy.get(
                                if (completed) "Close" else "Send request",
                                locale.toLanguageTag()
                            ),
                            color = colors.textPrimary.copy(alpha = if (enabled) 1f else .5f),
                            style = ChromeType.section
                        )
                    }
                }
            }
        }
    }
}

private data class PreviewChoice(
    val id: String,
    val title: String,
    val icon: ImageVector,
    val brand: Boolean = false
)

// Purpose-built line artwork for the four intent options. The paths are simple
// geometric illustrations (not platform icon exports); all share the same stroke.
private fun previewIntentArt(name: String, outline: String, detail: String? = null): ImageVector {
    val builder = ImageVector.Builder(name, 24.dp, 24.dp, 24f, 24f)
        .addPath(
            PathParser().parsePathString(outline).toNodes(),
            stroke = SolidColor(Color.Black),
            strokeLineWidth = 1.8f,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round
        )
    if (detail !=
        null
    ) {
        builder.addPath(
            PathParser().parsePathString(detail).toNodes(),
            fill = SolidColor(Color.Black)
        )
    }
    return builder.build()
}

private val previewIntentChoices by lazy {
    listOf(
        PreviewChoice(
            "habit",
            "Read every day",
            previewIntentArt(
                "Reading calendar",
                "M3 6 Q3 4.5 4.5 4.5 H21 Q22 4.5 22 6 V21 Q22 22 21 22 H4.5 Q3 22 3 20.5 Z M3 9 H22 M7 2.5 V5 M18 2.5 V5",
                "M6.4 11.1 h1.7 v1.7 h-1.7 Z M10.3 11.1 h1.7 v1.7 h-1.7 Z M14.2 11.1 h1.7 v1.7 h-1.7 Z M18.1 11.1 h1.7 v1.7 h-1.7 Z M6.4 14.5 h1.7 v1.7 h-1.7 Z M10.3 14.5 h1.7 v1.7 h-1.7 Z M14.2 14.5 h1.7 v1.7 h-1.7 Z M18.1 14.5 h1.7 v1.7 h-1.7 Z M6.4 17.9 h1.7 v1.7 h-1.7 Z M10.3 17.9 h1.7 v1.7 h-1.7 Z M14.2 17.9 h1.7 v1.7 h-1.7 Z"
            )
        ),
        PreviewChoice(
            "understanding",
            "Learn the Sunnah",
            previewIntentArt(
                "Pages",
                "M5 4 Q5 2.5 6.7 2.2 L18.5 1 Q20 1 20 2.7 V19.5 Q20 21.2 18.3 21.5 L7 23 Q5 23 5 21.2 Z M22.2 3 V20.4 Q22.2 22 20.8 22.4 M8 7 Q13 6.8 17 5.5 M8 11 Q13 10.8 17 9.5 M8 15 Q13 14.8 17 13.5 M8 18.5 L12 18"
            )
        ),
        PreviewChoice(
            "collections",
            "Study a collection",
            previewIntentArt(
                "Vertical books",
                "M3 3 Q3 2 4.2 2 H7 Q8 2 8 3 V21 Q8 22 7 22 H4.2 Q3 22 3 21 Z M8.5 7 H14.5 V22 H8.5 Z M10.3 9.5 H12.7 M10.3 19.5 H12.7 M15 2 H19.2 V22 H15 Z M20.5 3.5 L22.4 3.1 L25.2 21.4 L22.6 22 Z"
            )
        ),
        PreviewChoice(
            "search",
            "Find a specific hadith",
            previewIntentArt(
                "Magnifying glass",
                "M19.2 10.4 A8.7 8.7 0 1 1 1.8 10.4 A8.7 8.7 0 1 1 19.2 10.4 M16.8 16.8 L24 24"
            )
        )
    )
}
private fun previewSocialProfileArt(): ImageVector =
    ImageVector.Builder("Stacked profiles", 24.dp, 24.dp, 24f, 24f)
        // Two offset cards; the rear panel remains a sliver and the front panel uses
        // true negative space for the two heads/shoulders, not an exposed icon grid.
        .addPath(
            PathParser().parsePathString(
                "M5.5 1.5 H20.5 Q23 1.5 23 3.7 H5.5 Q3.8 3.7 3.8 2.6 Q3.8 1.5 5.5 1.5 Z " +
                    "M4.7 5.3 H21.8 Q24 5.3 24 7.5 V21.8 Q24 24 21.8 24 H4.7 Q2.5 24 2.5 " +
                    "21.8 V7.5 Q2.5 5.3 4.7 5.3 Z " +
                    "M10.7 12.4 A2.5 2.5 0 1 1 5.7 12.4 A2.5 2.5 0 1 1 10.7 12.4 Z " +
                    "M20.2 12.1 A2.8 2.8 0 1 1 14.6 12.1 A2.8 2.8 0 1 1 20.2 12.1 Z " +
                    "M4.9 22.7 C4.9 18.6 6.1 16.7 8.5 16.7 C11 16.7 12.2 18.6 12.2 22.7 Z " +
                    "M13.2 22.7 C13.2 18.4 14.8 16.5 17.5 16.5 C20.2 16.5 22 18.4 22 22.7 Z"
            ).toNodes(),
            pathFillType = PathFillType.EvenOdd,
            fill = SolidColor(Color.Black)
        ).build()

private fun previewThinkingProfileArt(): ImageVector {
    val builder = ImageVector.Builder("Thinking profile", 24.dp, 24.dp, 24f, 24f)
    fun outline(path: String, width: Float) {
        builder.addPath(
            PathParser().parsePathString(path).toNodes(),
            stroke = SolidColor(Color.Black),
            strokeLineWidth = width,
            strokeLineCap = StrokeCap.Round,
            strokeLineJoin = StrokeJoin.Round
        )
    }
    outline(
        "M8.5 23 V20.2 H5.6 Q4.4 20.2 4.4 19 V16.7 L2.1 16 Q.8 15.5 1.6 14.1 " +
            "L4.4 9.8 Q5.1 4.7 9.2 2.4 Q13.5 .5 17.7 2.7 Q22.2 4.6 22.2 10.5 " +
            "Q22.2 15.5 18.3 18.2 V23",
        1.65f
    )
    outline(
        "M10.1 6.4 C8.3 5.7 8 8.2 9.2 9.2 C8.3 11.2 10.6 12.8 12.5 11.5 " +
            "C13.8 13 15.7 12.6 16.6 11.5 C18.5 12.6 20.8 10.9 19.4 9.1 " +
            "C20 7.3 18.5 5.4 16.8 5.8 C15.7 3.6 13.8 4.1 12.9 5.3 C11.9 4.6 10.5 5.1 10.1 6.4 Z " +
            "M12.9 5.3 C11.8 6.8 12.3 7.9 13.7 8.5 M16.8 5.8 C15.1 6.8 15.2 8.4 16.6 9.1 " +
            "M12.5 11.5 C12.4 10.3 13.3 9.7 14.3 9.8",
        1.25f
    )
    return builder.build()
}

private val referrals by lazy {
    listOf(
        PreviewChoice(
            "store",
            "App Store",
            previewBrand(
                "Google Play",
                "M3.2 2.3 Q2 2.7 2 4 V20 Q2 21.3 3.2 21.7 L13.1 12 Z M4.6 1.5 L17.9 9.3 L14 11.2 Z M14 12.8 L17.9 14.7 L4.6 22.5 Z M19 9.9 L22 11.5 Q23 12 22 12.5 L19 14.1 L16.8 12 Z"
            ),
            true
        ),
        PreviewChoice("social", "Social media", previewSocialProfileArt()),
        PreviewChoice(
            "search",
            "Web search",
            previewIntentArt(
                "Globe",
                "M12 1 A11 11 0 1 1 12 23 A11 11 0 1 1 12 1 M1 12 H23 M2.6 6.3 Q12 9 21.4 6.3 M2.6 17.7 Q12 15 21.4 17.7 M12 1 V23 M12 1 C5 4 5 20 12 23 M12 1 C19 4 19 20 12 23"
            )
        ),
        PreviewChoice("ai", "AI recommendation", previewThinkingProfileArt()),
        PreviewChoice(
            "recommendation",
            "Friends",
            previewBrand(
                "Two people",
                "M9.6 8.2 A3.4 3.4 0 1 1 2.8 8.2 A3.4 3.4 0 1 1 9.6 8.2 " +
                    "M20.1 7 A4.1 4.1 0 1 1 11.9 7 A4.1 4.1 0 1 1 20.1 7 " +
                    "M.5 22 C.5 17.2 2.7 14.3 6.2 14.3 C8.5 14.3 10.3 15.4 11.2 17.3 C9.7 " +
                    "18.7 8.9 20.2 8.6 22 Z " +
                    "M10 22 C10 16.5 12.5 13.2 16.2 13.2 C20.6 13.2 23.3 16.5 24 22 Z"
            )
        ),
        PreviewChoice(
            "other",
            "Other",
            previewBrand(
                "More",
                "M6.4 12 A2.4 2.4 0 1 1 1.6 12 A2.4 2.4 0 1 1 6.4 12 M14.4 12 A2.4 2.4 0 1 1 9.6 12 A2.4 2.4 0 1 1 14.4 12 M22.4 12 A2.4 2.4 0 1 1 17.6 12 A2.4 2.4 0 1 1 22.4 12"
            )
        )
    )
}

@Composable
internal fun PreviewOnboardingIntentPage(
    selection: Set<String>,
    localeTag: String? = null,
    onSelect: (Set<String>) -> Unit
) {
    val locale = previewLocale(localeTag)
    val wideText = LocalDensity.current.fontScale > 1.45f
    Column(
        Modifier.fillMaxSize().verticalScroll(
            rememberScrollState()
        ).padding(horizontal = 24.dp, vertical = 16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        PreviewHeading(
            PreviewOnboardingCopy.get("How do you want to use Hadithly?", locale.toLanguageTag()),
            Modifier.previewRouteBeat(0, 3)
        )
        val rows = previewIntentChoices.chunked(if (wideText) 1 else 2)
        rows.forEachIndexed { index, group ->
            Row(
                Modifier.fillMaxWidth().previewRouteBeat(
                    if (index <
                        (rows.size + 1) / 2
                    ) {
                        1
                    } else {
                        2
                    },
                    3
                ),
                horizontalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                group.forEach { item ->
                    PreviewIntentTile(
                        item,
                        item.id in selection,
                        square = !wideText,
                        locale,
                        Modifier.weight(1f)
                    ) {
                        onSelect(
                            if (item.id in
                                selection
                            ) {
                                selection - item.id
                            } else {
                                selection + item.id
                            }
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun PreviewIntentTile(
    item: PreviewChoice,
    selected: Boolean,
    square: Boolean,
    locale: Locale,
    modifier: Modifier,
    action: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    val events = remember { MutableInteractionSource() }
    val pressed by events.collectIsPressedAsState()
    val haptics = LocalHapticFeedback.current
    val motion = rememberMotionAllowed()
    val richGlass = LocalOnboardingGlassBackdrop.current != null
    val scale by animateFloatAsState(
        if (!pressed || !motion) {
            1f
        } else if (richGlass) {
            1.035f
        } else {
            .975f
        },
        if (motion) tween(130) else snap(),
        label = "intent press"
    )
    val engraving by animateFloatAsState(
        if (selected) .46f else .19f,
        if (motion) tween(240) else snap(),
        label = "intent engraving"
    )
    Box(
        modifier.then(if (square) Modifier.aspectRatio(1f) else Modifier.heightIn(min = 64.dp))
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
            }
            // Rich glass keeps its single natural rim; the brightened engraving is
            // the selection signal. The opaque fallback retains the helper's contrast rim.
            .onboardingGlass(
                ChromeShapes.panel,
                selected = selected && !richGlass,
                pressed = pressed
            )
            .selectable(
                selected,
                interactionSource = events,
                indication = null,
                role = Role.Checkbox,
                onClick = {
                    haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                    action()
                }
            ).testTag("onboarding.intent.${item.id}")
    ) {
        // Art is anchored to the card, never to the label padding. Its deliberate
        // top/right crop is the same composition for all four cards.
        val compactArt = item.id == "habit" || item.id == "collections"
        val opticalX = if (compactArt) 6.dp else 14.dp
        val opticalY = if (compactArt) (-12).dp else (-16).dp
        Icon(
            item.icon,
            contentDescription = null,
            modifier = Modifier.align(if (square) Alignment.TopEnd else Alignment.CenterEnd)
                .size(if (square) 114.dp else 76.dp)
                .offset(x = if (square) opticalX else 13.dp, y = if (square) opticalY else 0.dp),
            tint = colors.textPrimary.copy(alpha = engraving)
        )
        Box(
            Modifier.align(if (square) Alignment.BottomStart else Alignment.CenterStart)
                .fillMaxWidth().padding(16.dp)
        ) {
            Text(
                PreviewOnboardingCopy.get(item.title, locale.toLanguageTag()),
                modifier = if (square) Modifier.fillMaxWidth(.94f) else Modifier.fillMaxWidth(),
                color = colors.textPrimary,
                style = ChromeType.section.copy(
                    fontSize = 17.sp,
                    lineHeight = 22.sp,
                    fontWeight = if (square) FontWeight.SemiBold else FontWeight.Medium
                )
            )
        }
    }
}

@Composable
internal fun PreviewOnboardingReferralPage(
    selection: String?,
    social: String?,
    localeTag: String? = null,
    onSelect: (String?, String?) -> Unit
) {
    val locale = previewLocale(localeTag)
    val motion = rememberMotionAllowed()
    val colors = LocalHadithlyColors.current
    val haptics = LocalHapticFeedback.current
    val scope = rememberCoroutineScope()
    val scroll = rememberScrollState()
    var displayedSocial by remember { mutableStateOf(selection == "social") }
    var reservedSocialSpace by remember { mutableStateOf(displayedSocial) }
    var backVisible by remember { mutableStateOf(displayedSocial) }
    var contentsVisible by remember { mutableStateOf(true) }
    var switching by remember { mutableStateOf(false) }
    val titleSpacing by animateDpAsState(
        if (displayedSocial) 24.dp else 36.dp,
        if (motion) tween(240) else snap(),
        label = "source title spacing"
    )
    val reserveHeight by animateDpAsState(
        if (reservedSocialSpace) 56.dp else 0.dp,
        if (motion) tween(250) else snap(),
        label = "social back slot"
    )
    val contentsProgress by animateFloatAsState(
        if (contentsVisible) 1f else 0f,
        if (motion) {
            tween(
                if (contentsVisible) 240 else 170,
                easing = if (contentsVisible) LinearOutSlowInEasing else FastOutLinearInEasing
            )
        } else {
            snap()
        },
        label = "referral content"
    )
    val backProgress by animateFloatAsState(
        if (backVisible) 1f else 0f,
        if (motion) {
            tween(
                if (backVisible) 220 else 160,
                easing = LinearOutSlowInEasing
            )
        } else {
            snap()
        },
        label = "social back reveal"
    )

    fun showSocial(show: Boolean) {
        if (switching || displayedSocial == show) return
        haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
        onSelect(if (show) "social" else null, null)
        if (!motion) {
            displayedSocial = show
            reservedSocialSpace = show
            backVisible = show
            return
        }
        switching = true
        scope.launch {
            try {
                // Reserve the extra row and shift the same glass card shells before
                // changing their contents. The outer route/wordmark/CTA never remount.
                if (show) {
                    reservedSocialSpace = true
                    delay(230)
                } else {
                    backVisible = false
                    delay(135)
                }
                contentsVisible = false
                delay(170)
                displayedSocial = show
                if (!show) reservedSocialSpace = false
                contentsVisible = true
                delay(190)
                if (show) backVisible = true
            } finally {
                switching = false
            }
        }
    }

    val fading = scroll.canScrollBackward || scroll.canScrollForward
    val feather = if (fading) {
        Modifier.graphicsLayer {
            compositingStrategy =
                CompositingStrategy.Offscreen
        }
            .drawWithContent {
                drawContent()
                drawRect(
                    Brush.verticalGradient(
                        0f to if (scroll.canScrollBackward) Color.Transparent else Color.Black,
                        .065f to Color.Black,
                        .925f to Color.Black,
                        1f to if (scroll.canScrollForward) Color.Transparent else Color.Black
                    ),
                    blendMode = BlendMode.DstIn
                )
            }
    } else {
        Modifier
    }

    Column(
        Modifier.fillMaxSize().then(feather).verticalScroll(scroll)
            .padding(horizontal = 24.dp, vertical = 16.dp)
    ) {
        Box(
            Modifier.fillMaxWidth().animateContentSize(if (motion) tween(240) else snap())
                .previewRouteBeat(0, 3)
        ) {
            PreviewHeading(
                PreviewOnboardingCopy.get(
                    if (displayedSocial) {
                        "Which social media?"
                    } else {
                        "Where did you discover Hadithly?"
                    },
                    locale.toLanguageTag()
                ),
                Modifier.referralReveal(contentsProgress)
                    .testTag("onboarding.source.title")
            )
        }
        Spacer(Modifier.height(titleSpacing))
        Box(Modifier.fillMaxWidth().height(reserveHeight).previewRouteBeat(1, 3)) {
            if (reserveHeight > 0.dp) {
                val interaction = remember { MutableInteractionSource() }
                val pressed by interaction.collectIsPressedAsState()
                Row(
                    Modifier.align(Alignment.TopStart).heightIn(min = 44.dp)
                        .referralReveal(backProgress)
                        .onboardingGlass(ChromeShapes.pill, pressed = pressed)
                        .clickable(
                            enabled = backVisible && !switching,
                            interactionSource = interaction,
                            indication = null
                        ) { showSocial(false) }
                        .testTag("onboarding.social.back").padding(horizontal = 12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp)
                ) {
                    Icon(
                        Icons.AutoMirrored.Filled.KeyboardArrowLeft,
                        null,
                        Modifier.size(19.dp),
                        tint = colors.textPrimary
                    )
                    Text(
                        PreviewOnboardingCopy.get("Social media", locale.toLanguageTag()),
                        color = colors.textPrimary,
                        style = ChromeType.label.copy(
                            fontSize = 15.sp,
                            fontWeight = FontWeight.Medium
                        )
                    )
                }
            }
        }
        // Reuse all six positions. Only their contents change; the seventh shell
        // expands/collapses independently, just like the native SwiftUI sequence.
        for (index in 0 until referrals.size) {
            if (index != 0) Spacer(Modifier.height(12.dp))
            val item = if (displayedSocial) previewSocialChoices[index] else referrals[index]
            PreviewReferralRow(
                item,
                if (displayedSocial) {
                    social == item.id
                } else {
                    selection ==
                        item.id
                },
                locale,
                contentsProgress,
                !switching,
                Modifier.fillMaxWidth().previewRouteBeat(
                    if (index <
                        3
                    ) {
                        1
                    } else {
                        2
                    },
                    3
                ),
                if (displayedSocial) "onboarding.social" else "onboarding.source"
            ) {
                if (displayedSocial) {
                    onSelect("social", item.id)
                } else if (item.id == "social") {
                    showSocial(true)
                } else {
                    onSelect(item.id, null)
                }
            }
        }
        AnimatedVisibility(
            reservedSocialSpace,
            enter = expandVertically(animationSpec = if (motion) tween(250) else snap()),
            exit = shrinkVertically(animationSpec = if (motion) tween(250) else snap())
        ) {
            val item = if (displayedSocial) previewSocialChoices.last() else null
            PreviewReferralRow(
                item,
                item != null && social == item.id,
                locale,
                contentsProgress,
                !switching,
                Modifier.fillMaxWidth().padding(top = 12.dp).previewRouteBeat(2, 3),
                "onboarding.social"
            ) {
                if (item != null) onSelect("social", item.id)
            }
        }
    }
}

@Composable
private fun Modifier.referralReveal(progress: Float): Modifier {
    val motion = rememberMotionAllowed()
    val density = LocalDensity.current.density
    val blurAllowed =
        motion && LocalOnboardingGlassBackdrop.current != null &&
            android.os.Build.VERSION.SDK_INT >= 31
    val blurs = remember(blurAllowed, density) {
        if (blurAllowed) {
            listOf(1.5f, 3f, 5f).map { BlurEffect(it * density, it * density, TileMode.Decal) }
        } else {
            emptyList()
        }
    }
    return graphicsLayer {
        alpha = progress
        translationY = if (motion) (1f - progress) * 12.dp.toPx() else 0f
        renderEffect = when {
            progress < .28f -> blurs.getOrNull(2)
            progress < .6f -> blurs.getOrNull(1)
            progress < .88f -> blurs.getOrNull(0)
            else -> null
        }
    }
}

@Composable
private fun PreviewReferralRow(
    item: PreviewChoice?,
    selected: Boolean,
    locale: Locale,
    progress: Float,
    enabled: Boolean,
    modifier: Modifier,
    prefix: String,
    action: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    val events = remember { MutableInteractionSource() }
    val pressed by events.collectIsPressedAsState()
    val motion = rememberMotionAllowed()
    val haptics = LocalHapticFeedback.current
    val richGlass = LocalOnboardingGlassBackdrop.current != null
    val scale by animateFloatAsState(
        if (!pressed ||
            !motion
        ) {
            1f
        } else if (richGlass) {
            1.035f
        } else {
            .975f
        },
        if (motion) tween(130) else snap(),
        label = "referral press"
    )
    val engraving by animateFloatAsState(
        if (selected) .46f else .19f,
        if (motion) tween(240) else snap(),
        label = "referral engraving"
    )
    val interactive = if (item != null) {
        Modifier.selectable(
            selected,
            enabled = enabled,
            interactionSource = events,
            indication = null,
            role = Role.RadioButton,
            onClick = {
                // Opening/closing the drill-down has its own tactile cue.
                if (!(prefix == "onboarding.source" && item.id == "social")) {
                    haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                }
                action()
            }
        ).testTag("$prefix.${item.id}")
    } else {
        Modifier
    }
    Box(
        modifier.heightIn(min = 64.dp).graphicsLayer {
            scaleX = scale
            scaleY = scale
        }
            .onboardingGlass(
                ChromeShapes.panel,
                selected = selected && !richGlass,
                pressed = pressed
            )
            .then(interactive)
    ) {
        if (item != null) {
            // The art must not participate in layout: it intentionally extends
            // beyond the 64dp panel just as the iOS engraving does.
            Box(Modifier.matchParentSize()) {
                val artworkSize = if (item.id == "store" || !item.brand) 76.dp else 58.dp
                val opticalOffset = if (item.id == "store") 10.dp else 13.dp
                Icon(
                    item.icon,
                    contentDescription = null,
                    Modifier.align(Alignment.CenterEnd)
                        .requiredSize(artworkSize).offset(x = opticalOffset),
                    tint = colors.textPrimary.copy(alpha = engraving * progress)
                )
            }
            Box(
                Modifier.fillMaxWidth().heightIn(
                    min = 64.dp
                ).padding(horizontal = 16.dp, vertical = 12.dp),
                contentAlignment = Alignment.CenterStart
            ) {
                Text(
                    if (item.id ==
                        "store"
                    ) {
                        "Google Play"
                    } else {
                        PreviewOnboardingCopy.get(item.title, locale.toLanguageTag())
                    },
                    modifier = Modifier.referralReveal(progress),
                    color = colors.textPrimary,
                    style = ChromeType.section.copy(
                        fontSize = 17.sp,
                        lineHeight = 22.sp,
                        fontWeight = FontWeight.Medium
                    )
                )
            }
        } else {
            Spacer(Modifier.fillMaxWidth().height(64.dp))
        }
    }
}

private fun previewBrand(name: String, path: String): ImageVector = ImageVector.Builder(
    name,
    24.dp,
    24.dp,
    24f,
    24f
).addPath(PathParser().parsePathString(path).toNodes(), fill = SolidColor(Color.Black)).build()

private val previewSocialChoices by lazy {
    listOf(
        PreviewChoice(
            "tiktok",
            "TikTok",
            previewBrand(
                "TikTok",
                "M12.525.02c1.31-.02 2.61-.01 3.91-.02.08 1.53.63 3.09 1.75 4.17 1.12 1.11 2.7 1.62 4.24 1.79v4.03c-1.44-.05-2.89-.35-4.2-.97-.57-.26-1.1-.59-1.62-.93-.01 2.92.01 5.84-.02 8.75-.08 1.4-.54 2.79-1.35 3.94-1.31 1.92-3.58 3.17-5.91 3.21-1.43.08-2.86-.31-4.08-1.03-2.02-1.19-3.44-3.37-3.65-5.71-.02-.5-.03-1-.01-1.49.18-1.9 1.12-3.72 2.58-4.96 1.66-1.44 3.98-2.13 6.15-1.72.02 1.48-.04 2.96-.04 4.44-.99-.32-2.15-.23-3.02.37-.63.41-1.11 1.04-1.36 1.75-.21.51-.15 1.07-.14 1.61.24 1.64 1.82 3.02 3.5 2.87 1.12-.01 2.19-.66 2.77-1.61.19-.33.4-.67.41-1.06.1-1.79.06-3.57.07-5.36.01-4.03-.01-8.05.02-12.07z"
            ),
            true
        ),
        PreviewChoice(
            "instagram",
            "Instagram",
            previewBrand(
                "Instagram",
                "M7.0301.084c-1.2768.0602-2.1487.264-2.911.5634-.7888.3075-1.4575.72-2.1228 1.3877-.6652.6677-1.075 1.3368-1.3802 2.127-.2954.7638-.4956 1.6365-.552 2.914-.0564 1.2775-.0689 1.6882-.0626 4.947.0062 3.2586.0206 3.6671.0825 4.9473.061 1.2765.264 2.1482.5635 2.9107.308.7889.72 1.4573 1.388 2.1228.6679.6655 1.3365 1.0743 2.1285 1.38.7632.295 1.6361.4961 2.9134.552 1.2773.056 1.6884.069 4.9462.0627 3.2578-.0062 3.668-.0207 4.9478-.0814 1.28-.0607 2.147-.2652 2.9098-.5633.7889-.3086 1.4578-.72 2.1228-1.3881.665-.6682 1.0745-1.3378 1.3795-2.1284.2957-.7632.4966-1.636.552-2.9124.056-1.2809.0692-1.6898.063-4.948-.0063-3.2583-.021-3.6668-.0817-4.9465-.0607-1.2797-.264-2.1487-.5633-2.9117-.3084-.7889-.72-1.4568-1.3876-2.1228C21.2982 1.33 20.628.9208 19.8378.6165 19.074.321 18.2017.1197 16.9244.0645 15.6471.0093 15.236-.005 11.977.0014 8.718.0076 8.31.0215 7.0301.0839m.1402 21.6932c-1.17-.0509-1.8053-.2453-2.2287-.408-.5606-.216-.96-.4771-1.3819-.895-.422-.4178-.6811-.8186-.9-1.378-.1644-.4234-.3624-1.058-.4171-2.228-.0595-1.2645-.072-1.6442-.079-4.848-.007-3.2037.0053-3.583.0607-4.848.05-1.169.2456-1.805.408-2.2282.216-.5613.4762-.96.895-1.3816.4188-.4217.8184-.6814 1.3783-.9003.423-.1651 1.0575-.3614 2.227-.4171 1.2655-.06 1.6447-.072 4.848-.079 3.2033-.007 3.5835.005 4.8495.0608 1.169.0508 1.8053.2445 2.228.408.5608.216.96.4754 1.3816.895.4217.4194.6816.8176.9005 1.3787.1653.4217.3617 1.056.4169 2.2263.0602 1.2655.0739 1.645.0796 4.848.0058 3.203-.0055 3.5834-.061 4.848-.051 1.17-.245 1.8055-.408 2.2294-.216.5604-.4763.96-.8954 1.3814-.419.4215-.8181.6811-1.3783.9-.4224.1649-1.0577.3617-2.2262.4174-1.2656.0595-1.6448.072-4.8493.079-3.2045.007-3.5825-.006-4.848-.0608M16.953 5.5864A1.44 1.44 0 1 0 18.39 4.144a1.44 1.44 0 0 0-1.437 1.4424M5.8385 12.012c.0067 3.4032 2.7706 6.1557 6.173 6.1493 3.4026-.0065 6.157-2.7701 6.1506-6.1733-.0065-3.4032-2.771-6.1565-6.174-6.1498-3.403.0067-6.156 2.771-6.1496 6.1738M8 12.0077a4 4 0 1 1 4.008 3.9921A3.9996 3.9996 0 0 1 8 12.0077"
            ),
            true
        ),
        PreviewChoice(
            "x",
            "X",
            previewBrand(
                "X",
                "M14.234 10.162 22.977 0h-2.072l-7.591 8.824L7.251 0H.258l9.168 13.343L.258 24H2.33l8.016-9.318L16.749 24h6.993zm-2.837 3.299-.929-1.329L3.076 1.56h3.182l5.965 8.532.929 1.329 7.754 11.09h-3.182z"
            ),
            true
        ),
        PreviewChoice(
            "threads",
            "Threads",
            previewBrand(
                "Threads",
                "M18.263 11.097c-.03-3.486-1.92-5.586-5.111-5.586-2.13 0-3.922.963-4.863 2.499l2.062 1.438c.535-.843 1.272-1.543 2.628-1.543 1.528 0 2.318.85 2.544 2.431a15 15 0 0 0-2.236-.173c-4.125 0-6.068 1.867-6.068 4.336s1.943 3.99 4.804 3.99c3.139 0 5.013-2.115 5.781-4.735.798.361 1.348 1.204 1.348 2.47 0 3.387-3.907 5.232-7.22 5.232-4.885 0-8.077-3.207-8.077-8.424 0-6.392 4.223-10.487 9.9-10.487 3.808 0 5.69 1.671 6.97 3.914l2.108-1.475C21.44 2.078 18.331 0 13.663 0 6.227 0 1.168 5.277 1.168 12.934c0 7 4.953 11.066 10.856 11.066 4.878 0 9.809-2.846 9.809-7.716 0-2.545-1.46-4.231-3.569-5.187m-6.33 4.855c-1.077 0-2.026-.512-2.026-1.453 0-1.483 1.822-1.934 3.606-1.934.678 0 1.34.045 1.927.173-.422 1.927-1.671 3.215-3.508 3.214Z"
            ),
            true
        ),
        PreviewChoice(
            "youtube",
            "YouTube",
            previewBrand(
                "YouTube",
                "M23.498 6.186a3.016 3.016 0 0 0-2.122-2.136C19.505 3.545 12 3.545 12 3.545s-7.505 0-9.377.505A3.017 3.017 0 0 0 .502 6.186C0 8.07 0 12 0 12s0 3.93.502 5.814a3.016 3.016 0 0 0 2.122 2.136c1.871.505 9.376.505 9.376.505s7.505 0 9.377-.505a3.015 3.015 0 0 0 2.122-2.136C24 15.93 24 12 24 12s0-3.93-.502-5.814zM9.545 15.568V8.432L15.818 12l-6.273 3.568z"
            ),
            true
        ),
        PreviewChoice(
            "facebook",
            "Facebook",
            previewBrand(
                "Facebook",
                "M9.101 23.691v-7.98H6.627v-3.667h2.474v-1.58c0-4.085 1.848-5.978 5.858-5.978.401 0 .955.042 1.468.103a8.68 8.68 0 0 1 1.141.195v3.325a8.623 8.623 0 0 0-.653-.036 26.805 26.805 0 0 0-.733-.009c-.707 0-1.259.096-1.675.309a1.686 1.686 0 0 0-.679.622c-.258.42-.374.995-.374 1.752v1.297h3.919l-.386 2.103-.287 1.564h-3.246v8.245C19.396 23.238 24 18.179 24 12.044c0-6.627-5.373-12-12-12s-12 5.373-12 12c0 5.628 3.874 10.35 9.101 11.647Z"
            ),
            true
        ),
        referrals.last()
    )
}
