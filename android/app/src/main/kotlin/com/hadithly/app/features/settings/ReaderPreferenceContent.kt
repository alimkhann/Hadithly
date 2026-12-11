package com.hadithly.app.features.settings

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.NavigateNext
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.BlurOn
import androidx.compose.material.icons.filled.Brightness6
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.DarkMode
import androidx.compose.material.icons.filled.ExpandLess
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material.icons.filled.MenuBook
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material.icons.filled.RestartAlt
import androidx.compose.material.icons.filled.SettingsBrightness
import androidx.compose.material.icons.filled.Tune
import androidx.compose.material.icons.filled.ViewCarousel
import androidx.compose.material.icons.filled.WbSunny
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.hadithly.app.core.data.SupportedLanguages
import com.hadithly.app.core.preferences.*
import com.hadithly.app.core.theme.ArabicTypefaces
import com.hadithly.app.core.theme.AttachReaderBrightnessToDialog
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.LocalReaderBrightness
import com.hadithly.app.core.theme.LocalReaderSurroundings
import com.hadithly.app.core.theme.ReaderPalettes
import com.hadithly.app.core.theme.Spacing
import com.hadithly.app.core.theme.TranslationTypefaces
import com.hadithly.app.core.theme.paletteSwitchColors

@Composable
internal fun ReaderPreferenceContent(
    preferences: ReaderPreferences,
    prefix: String,
    onLanguage: (String) -> Unit,
    onArabicFontSize: (Float) -> Unit,
    onTranslationFontSize: (Float) -> Unit,
    onTheme: (ReaderTheme) -> Unit,
    onArabicFont: (ArabicFont) -> Unit,
    onVisibility: (Boolean?, Boolean?) -> Unit,
    onDismiss: (() -> Unit)? = null,
    modifier: Modifier = Modifier,
    onTranslationFont: (TranslationFont) -> Unit = {},
    onStepVisibleTextSize: (Boolean) -> Unit = {},
    onReaderPreset: (ReaderPreset) -> Unit = { onTheme(it.legacyTheme) },
    onReaderAppearance: (ReaderAppearance) -> Unit = {},
    onArabicType: (
        ArabicFont,
        Float,
        Boolean,
        Int,
        Int,
        Boolean,
        Int
    ) -> Unit = { font, size, _, _, _, _, _ ->
        onArabicFont(font)
        onArabicFontSize(size)
    },
    onTranslationType: (
        TranslationFont,
        Float,
        Boolean,
        Int,
        Int,
        Int,
        Int,
        Boolean
    ) -> Unit = { font, size, _, _, _, _, _, _ ->
        onTranslationFont(font)
        onTranslationFontSize(size)
    },
    publishedLocales: List<String>? = null,
    layeredTextSettings: LayeredTextSettings? = null,
    extraContent: @Composable () -> Unit = {}
) {
    val colors = LocalHadithlyColors.current
    val experience = com.hadithly.app.HadithlyApplication.instance().readerExperience
    val pageTransition by experience.pageTransition.collectAsState()
    var panel by remember { mutableStateOf<String?>(null) }
    var pageTurnMenuOpen by remember { mutableStateOf(false) }
    var appearanceMenuOpen by remember { mutableStateOf(false) }
    var showSizeFeedback by remember { mutableStateOf(false) }
    var sizeFeedbackRevision by remember { mutableIntStateOf(0) }
    LaunchedEffect(sizeFeedbackRevision) {
        if (sizeFeedbackRevision > 0) {
            kotlinx.coroutines.delay(2_000)
            showSizeFeedback = false
        }
    }
    val brightness = LocalReaderBrightness.current
    if (prefix == "reader") AttachReaderBrightnessToDialog(brightness)
    var draft by remember { mutableStateOf<ReaderPreferences?>(null) }
    val customizing = draft != null
    var fontsExpanded by remember(panel, customizing) { mutableStateOf(false) }
    var languagesExpanded by remember(panel) { mutableStateOf(false) }
    fun back() {
        if (customizing) draft = null else panel = null
    }
    fun applyDraft() {
        val edited = draft ?: return
        if (panel == "Arabic type") {
            if (edited.arabicFont != preferences.arabicFont ||
                edited.arabicFontSize != preferences.arabicFontSize ||
                edited.typography.arabicBold != preferences.typography.arabicBold ||
                edited.typography.arabicSpacing != preferences.typography.arabicSpacing ||
                edited.typography.arabicMargin != preferences.typography.arabicMargin ||
                edited.typography.arabicJustified != preferences.typography.arabicJustified ||
                edited.typography.arabicWordSpacing != preferences.typography.arabicWordSpacing
            ) {
                onArabicType(
                    edited.arabicFont,
                    edited.arabicFontSize,
                    edited.typography.arabicBold,
                    edited.typography.arabicSpacing,
                    edited.typography.arabicMargin,
                    edited.typography.arabicJustified,
                    edited.typography.arabicWordSpacing
                )
            }
        } else {
            if (edited.translationFont != preferences.translationFont ||
                edited.translationFontSize != preferences.translationFontSize ||
                edited.typography.translationBold != preferences.typography.translationBold ||
                edited.typography.translationSpacing !=
                preferences.typography.translationSpacing ||
                edited.typography.translationMargin != preferences.typography.translationMargin ||
                edited.typography.translationTracking != preferences.typography.translationTracking ||
                edited.typography.translationWordSpacing !=
                preferences.typography.translationWordSpacing ||
                edited.typography.translationJustified !=
                preferences.typography.translationJustified
            ) {
                onTranslationType(
                    edited.translationFont,
                    edited.translationFontSize,
                    edited.typography.translationBold,
                    edited.typography.translationSpacing,
                    edited.typography.translationMargin,
                    edited.typography.translationTracking,
                    edited.typography.translationWordSpacing,
                    edited.typography.translationJustified
                )
            }
        }
        draft = null
    }
    BackHandler(enabled = panel != null) { back() }
    val scrollState = key(panel, customizing) { rememberScrollState() }
    val pinsPreview = prefix == "reader" && panel in listOf("Arabic type", "Translation") &&
        androidx.compose.ui.platform.LocalDensity.current.fontScale < 1.3f &&
        androidx.compose.ui.platform.LocalConfiguration.current.screenHeightDp >= 480 &&
        (panel != "Arabic type" || (draft ?: preferences).arabicFontSize <= 34f)
    Column(modifier.testTag("$prefix.settings.sheet").fillMaxWidth()) {
        if (onDismiss != null || panel != null) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier.fillMaxWidth().padding(horizontal = Spacing.xl)
            ) {
                if (prefix == "reader" && panel == null && onDismiss != null) {
                    IconButton(
                        onClick = onDismiss,
                        modifier = Modifier.testTag("$prefix.settings.close")
                    ) {
                        Icon(
                            Icons.Filled.Close,
                            contentDescription = nativeText("Done"),
                            tint = colors.textPrimary
                        )
                    }
                }
                if (customizing) {
                    TextButton(onClick = {
                        back()
                    }, modifier = Modifier.testTag("$prefix.customize.cancel")) {
                        Text(nativeText("Cancel"), color = colors.textPrimary)
                    }
                } else if (panel != null) {
                    IconButton(onClick = {
                        back()
                    }, modifier = Modifier.testTag("$prefix.settings.back")) {
                        Icon(
                            Icons.AutoMirrored.Filled.ArrowBack,
                            contentDescription = nativeText("Back"),
                            tint = colors.textPrimary
                        )
                    }
                }
                Text(
                    nativeText(if (customizing) "Customize" else panel ?: "Settings"),
                    style = MaterialTheme.typography.titleLarge,
                    color = colors.textPrimary,
                    modifier = Modifier.weight(1f).testTag("$prefix.settings.title")
                )
                if (customizing) {
                    TextButton(onClick = {
                        applyDraft()
                    }, modifier = Modifier.testTag("$prefix.customize.done")) {
                        Text(nativeText("Done"), color = colors.interactive)
                    }
                } else if (onDismiss != null && (prefix != "reader" || panel != null)) {
                    TextButton(
                        onClick = onDismiss,
                        modifier = Modifier.testTag("$prefix.settings.close")
                    ) {
                        Text(nativeText("Done"), color = colors.textPrimary)
                    }
                }
            }
        }
        if (pinsPreview) {
            ReaderTypePreviewArea(panel, draft ?: preferences, prefix, pinned = true)
        }
        Column(
            Modifier.weight(
                1f,
                fill = false
            ).verticalScroll(
                scrollState
            ).padding(horizontal = Spacing.xl).padding(bottom = Spacing.xl)
        ) {
            when {
                customizing -> {
                    val edited = checkNotNull(draft)
                    if (!pinsPreview) ReaderTypePreviewArea(panel, edited, prefix, pinned = false)
                    PreferenceSection("Text") {
                        if (panel == "Arabic type") {
                            PreferenceSize(
                                edited.arabicFontSize,
                                edited.arabicFontSize > ReaderPreferences.MIN_ARABIC_FONT_SIZE,
                                edited.arabicFontSize < ReaderPreferences.MAX_ARABIC_FONT_SIZE,
                                "$prefix.customize.arabicSize",
                                {
                                    draft =
                                        edited.copy(
                                            arabicFontSize = ArabicTypeSize.stepDown(
                                                edited.arabicFontSize
                                            )
                                        )
                                },
                                {
                                    draft =
                                        edited.copy(
                                            arabicFontSize = ArabicTypeSize.stepUp(
                                                edited.arabicFontSize
                                            )
                                        )
                                }
                            )
                        } else {
                            PreferenceSize(
                                edited.translationFontSize,
                                edited.translationFontSize > 14f,
                                edited.translationFontSize < 22f,
                                "$prefix.customize.translationSize",
                                {
                                    draft =
                                        edited.copy(
                                            translationFontSize =
                                            edited.translationFontSize - 2f
                                        )
                                },
                                {
                                    draft =
                                        edited.copy(
                                            translationFontSize =
                                            edited.translationFontSize + 2f
                                        )
                                }
                            )
                        }
                        val arabic = panel == "Arabic type"
                        val selectedFont = if (arabic) {
                            readerFontLabel(
                                edited.arabicFont
                            )
                        } else {
                            edited.translationFont.displayName
                        }
                        val fontState = nativeText(if (fontsExpanded) "Expanded" else "Collapsed")
                        Surface(
                            onClick = { fontsExpanded = !fontsExpanded },
                            color = colors.surface,
                            modifier = Modifier.testTag("$prefix.customize.fonts").semantics {
                                stateDescription = fontState
                            }
                        ) {
                            ListItem(
                                headlineContent = {
                                    Text(nativeText("Font"), color = colors.textPrimary)
                                },
                                trailingContent = {
                                    Row(verticalAlignment = Alignment.CenterVertically) {
                                        Text(nativeText(selectedFont), color = colors.textSecondary)
                                        Icon(
                                            if (fontsExpanded) Icons.Filled.ExpandLess else Icons.Filled.ExpandMore,
                                            null,
                                            tint = colors.textSecondary
                                        )
                                    }
                                },
                                colors = ListItemDefaults.colors(containerColor = colors.surface)
                            )
                        }
                        if (fontsExpanded) {
                            if (arabic) {
                                ArabicFont.entries.forEach { font ->
                                    PreferenceChoice(
                                        readerFontLabel(font),
                                        edited.arabicFont == font,
                                        "$prefix.customize.font.${font.wire}",
                                        fontFamily = ArabicTypefaces.forFont(font),
                                        sample = "الحديث"
                                    ) { draft = edited.copy(arabicFont = font) }
                                }
                            } else {
                                TranslationFont.entries.forEach { font ->
                                    PreferenceChoice(
                                        font.displayName,
                                        edited.translationFont == font,
                                        "$prefix.customize.translationFont.${font.wire}",
                                        fontFamily = TranslationTypefaces.forFont(font),
                                        sample = "Aa"
                                    ) { draft = edited.copy(translationFont = font) }
                                }
                            }
                        }
                    }
                    val arabic = panel == "Arabic type"
                    val spacing = if (arabic) edited.typography.arabicSpacing else edited.typography.translationSpacing
                    PreferenceSection("Accessibility & layout") {
                        if (!arabic) {
                            PreferenceSwitch(
                                "Bold text",
                                edited.typography.translationBold,
                                "$prefix.customize.bold"
                            ) { enabled ->
                                draft =
                                    edited.copy(
                                        typography = edited.typography.copy(
                                            translationBold = enabled
                                        )
                                    )
                            }
                            PreferenceCharacterSpacing(
                                edited.typography.translationTracking,
                                "$prefix.customize.tracking"
                            ) { value ->
                                draft =
                                    edited.copy(
                                        typography = edited.typography.copy(
                                            translationTracking = value
                                        )
                                    )
                            }
                        }
                        PreferenceWordSpacing(
                            if (arabic) edited.typography.arabicWordSpacing else edited.typography.translationWordSpacing,
                            "$prefix.customize.wordSpacing"
                        ) { value ->
                            draft =
                                edited.copy(
                                    typography = if (arabic) {
                                        edited.typography.copy(
                                            arabicWordSpacing = value
                                        )
                                    } else {
                                        edited.typography.copy(translationWordSpacing = value)
                                    }
                                )
                        }
                        PreferenceLineSpacing(spacing, "$prefix.customize.spacing") { value ->
                            draft =
                                edited.copy(
                                    typography = if (arabic) {
                                        edited.typography.copy(
                                            arabicSpacing = value
                                        )
                                    } else {
                                        edited.typography.copy(translationSpacing = value)
                                    }
                                )
                        }
                        val margin = if (arabic) edited.typography.arabicMargin else edited.typography.translationMargin
                        PreferenceTextMargin(margin, "$prefix.customize.margin") { value ->
                            draft =
                                edited.copy(
                                    typography = if (arabic) {
                                        edited.typography.copy(
                                            arabicMargin = value
                                        )
                                    } else {
                                        edited.typography.copy(translationMargin = value)
                                    }
                                )
                        }
                        PreferenceSwitch(
                            "Justify text",
                            if (arabic) edited.typography.arabicJustified else edited.typography.translationJustified,
                            "$prefix.customize.justify"
                        ) { value ->
                            draft =
                                edited.copy(
                                    typography = if (arabic) {
                                        edited.typography.copy(
                                            arabicJustified = value
                                        )
                                    } else {
                                        edited.typography.copy(translationJustified = value)
                                    }
                                )
                        }
                    }
                    val defaults = ReaderPreferences()
                    val preset = preferences.readerStyle?.preset ?: ReaderPreset.ORIGINAL
                    val modified = if (panel == "Arabic type") {
                        edited.arabicFont != preset.arabic ||
                            edited.arabicFontSize != defaults.arabicFontSize ||
                            spacing != 0 ||
                            edited.typography.arabicMargin != 0 ||
                            edited.typography.arabicJustified ||
                            edited.typography.arabicWordSpacing != 0
                    } else {
                        edited.translationFont != preset.translation ||
                            edited.translationFontSize != defaults.translationFontSize ||
                            edited.typography.translationBold ||
                            spacing != 0 ||
                            edited.typography.translationMargin != 0 ||
                            edited.typography.translationTracking != 0 ||
                            edited.typography.translationWordSpacing != 0 ||
                            edited.typography.translationJustified
                    }
                    OutlinedButton(
                        onClick = {
                            draft = if (panel == "Arabic type") {
                                edited.copy(
                                    arabicFont = preset.arabic,
                                    arabicFontSize = defaults.arabicFontSize,
                                    typography = edited.typography.copy(
                                        arabicBold = false,
                                        arabicSpacing = 0,
                                        arabicMargin = 0,
                                        arabicJustified = false,
                                        arabicWordSpacing = 0
                                    )
                                )
                            } else {
                                edited.copy(
                                    translationFont = preset.translation,
                                    translationFontSize = defaults.translationFontSize,
                                    typography = edited.typography.copy(
                                        translationBold = false,
                                        translationSpacing = 0,
                                        translationMargin = 0,
                                        translationTracking = 0,
                                        translationWordSpacing = 0,
                                        translationJustified = false
                                    )
                                )
                            }
                        },
                        enabled = modified,
                        modifier = Modifier.fillMaxWidth().padding(
                            top = Spacing.lg
                        ).testTag("$prefix.customize.reset"),
                        colors = ButtonDefaults.outlinedButtonColors(
                            contentColor = colors.interactive
                        )
                    ) {
                        Icon(
                            Icons.Filled.RestartAlt,
                            contentDescription = null,
                            modifier = Modifier.size(18.dp)
                        )
                        Spacer(Modifier.width(8.dp))
                        Text(nativeText("Reset"))
                    }
                }
                panel == null -> {
                    if (prefix == "reader" && panel == null) {
                        Row(
                            Modifier.fillMaxWidth().padding(top = Spacing.sm),
                            horizontalArrangement = Arrangement.spacedBy(Spacing.md)
                        ) {
                            Box(Modifier.weight(1f)) {
                                Surface(color = colors.surface, shape = ChromeShapes.pill) {
                                    Row(
                                        Modifier.fillMaxWidth(),
                                        horizontalArrangement = Arrangement.SpaceEvenly
                                    ) {
                                        listOf(false, true).forEach { larger ->
                                            val canChange =
                                                (
                                                    preferences.arabicVisible &&
                                                        if (larger) {
                                                            preferences.arabicFontSize <
                                                                ReaderPreferences.MAX_ARABIC_FONT_SIZE
                                                        } else {
                                                            preferences.arabicFontSize >
                                                                ReaderPreferences.MIN_ARABIC_FONT_SIZE
                                                        }
                                                    ) ||
                                                    (
                                                        preferences.translationVisible &&
                                                            if (larger) {
                                                                preferences.translationFontSize <
                                                                    22f
                                                            } else {
                                                                preferences.translationFontSize >
                                                                    14f
                                                            }
                                                        )
                                            val label =
                                                nativeText(
                                                    if (larger) "Larger type" else "Smaller type"
                                                )
                                            val arabicSize =
                                                readerTypeSizeLabel(preferences.arabicFontSize)
                                            val translationSize =
                                                readerTypeSizeLabel(preferences.translationFontSize)
                                            val sizeValue = if (preferences.arabicVisible &&
                                                preferences.translationVisible
                                            ) {
                                                "${nativeText(
                                                    "Arabic type"
                                                )}: $arabicSize, ${nativeText(
                                                    "Translation"
                                                )}: $translationSize"
                                            } else if (preferences.arabicVisible) {
                                                arabicSize
                                            } else {
                                                translationSize
                                            }
                                            TextButton(
                                                onClick = {
                                                    onStepVisibleTextSize(larger)
                                                    showSizeFeedback = true
                                                    sizeFeedbackRevision++
                                                },
                                                enabled = canChange,
                                                modifier = Modifier.weight(
                                                    1f
                                                ).testTag(
                                                    "reader.quickSize.${if (larger) "larger" else "smaller"}"
                                                ).semantics {
                                                    stateDescription =
                                                        sizeValue
                                                }
                                            ) {
                                                Text(
                                                    "A",
                                                    fontSize = if (larger) 24.sp else 18.sp,
                                                    fontWeight = FontWeight.Bold,
                                                    modifier = Modifier.clearAndSetSemantics {
                                                        contentDescription =
                                                            label
                                                    }
                                                )
                                            }
                                        }
                                    }
                                }
                                if (showSizeFeedback) {
                                    val steps = if (preferences.arabicVisible) ReaderPreferences.ARABIC_FONT_SIZE_STEPS else ReaderPreferences.TRANSLATION_FONT_SIZE_STEPS
                                    val size = if (preferences.arabicVisible) preferences.arabicFontSize else preferences.translationFontSize
                                    val selected =
                                        steps.indices.minByOrNull {
                                            kotlin.math.abs(steps[it] - size)
                                        }
                                            ?: 0
                                    Row(
                                        Modifier.align(
                                            Alignment.BottomCenter
                                        ).offset(y = 10.dp).testTag("reader.quickSize.feedback"),
                                        horizontalArrangement = Arrangement.spacedBy(3.dp)
                                    ) {
                                        steps.indices.forEach { index ->
                                            Box(
                                                Modifier.size(4.dp).background(
                                                    colors.interactive.copy(
                                                        alpha = if (index <=
                                                            selected
                                                        ) {
                                                            0.8f
                                                        } else {
                                                            0.2f
                                                        }
                                                    ),
                                                    CircleShape
                                                )
                                            )
                                        }
                                    }
                                }
                            }
                            val pageTurnValue = nativeText(pageTransition.title)
                            Surface(color = colors.surface, shape = ChromeShapes.pill) {
                                Box(contentAlignment = Alignment.Center) {
                                    IconButton(
                                        onClick = { pageTurnMenuOpen = true },
                                        modifier = Modifier.testTag(
                                            "reader.pageTransition"
                                        ).semantics {
                                            stateDescription = pageTurnValue
                                        }
                                    ) {
                                        Icon(
                                            Icons.Filled.MenuBook,
                                            contentDescription = nativeText("Page turn"),
                                            tint = colors.textPrimary
                                        )
                                    }
                                    DropdownMenu(expanded = pageTurnMenuOpen, onDismissRequest = {
                                        pageTurnMenuOpen =
                                            false
                                    }) {
                                        ReaderPageTransition.entries.forEach { mode ->
                                            DropdownMenuItem(
                                                text = { Text(nativeText(mode.title)) },
                                                leadingIcon = {
                                                    val icon = when (mode) {
                                                        ReaderPageTransition.SLIDE -> Icons.Filled.ViewCarousel
                                                        ReaderPageTransition.CURL -> Icons.Filled.MenuBook
                                                        ReaderPageTransition.FAST_FADE -> Icons.Filled.BlurOn
                                                    }
                                                    Icon(icon, contentDescription = null)
                                                },
                                                trailingIcon = {
                                                    if (pageTransition ==
                                                        mode
                                                    ) {
                                                        Icon(
                                                            Icons.Filled.Check,
                                                            contentDescription = null
                                                        )
                                                    }
                                                },
                                                onClick = {
                                                    experience.setPageTransition(mode)
                                                    pageTurnMenuOpen =
                                                        false
                                                },
                                                modifier = Modifier.testTag(
                                                    "reader.pageTransition.${mode.wire}"
                                                ).semantics {
                                                    role = Role.RadioButton
                                                    selected = pageTransition == mode
                                                }
                                            )
                                        }
                                    }
                                }
                            }
                            Surface(color = colors.surface, shape = ChromeShapes.pill) {
                                Box(contentAlignment = Alignment.Center) {
                                    val effectiveTheme = if (preferences.usesSeparateReaderTheme) preferences.readerTheme else preferences.appTheme
                                    val appearance =
                                        preferences.readerStyle?.appearance
                                            ?: when (effectiveTheme) {
                                                ReaderTheme.DARK -> ReaderAppearance.DARK
                                                ReaderTheme.LIGHT, ReaderTheme.PAPER -> ReaderAppearance.LIGHT
                                                ReaderTheme.SYSTEM -> ReaderAppearance.DEVICE
                                            }
                                    val appearanceValue = nativeText(appearance.title)
                                    IconButton(
                                        onClick = {
                                            appearanceMenuOpen = true
                                        },
                                        modifier = Modifier.testTag("reader.appearance").semantics {
                                            stateDescription = appearanceValue
                                        }
                                    ) {
                                        Icon(
                                            Icons.Filled.Brightness6,
                                            contentDescription = nativeText("Appearance"),
                                            tint = colors.textPrimary
                                        )
                                    }
                                    DropdownMenu(expanded = appearanceMenuOpen, onDismissRequest = {
                                        appearanceMenuOpen =
                                            false
                                    }) {
                                        ReaderAppearance.entries.forEach { mode ->
                                            DropdownMenuItem(
                                                text = { Text(nativeText(mode.title)) },
                                                leadingIcon = {
                                                    val icon = when (mode) {
                                                        ReaderAppearance.LIGHT -> Icons.Filled.WbSunny
                                                        ReaderAppearance.DARK -> Icons.Filled.DarkMode
                                                        ReaderAppearance.DEVICE -> Icons.Filled.SettingsBrightness
                                                        ReaderAppearance.SURROUNDINGS -> Icons.Filled.Brightness6
                                                    }
                                                    Icon(icon, contentDescription = null)
                                                },
                                                trailingIcon = {
                                                    if (appearance ==
                                                        mode
                                                    ) {
                                                        Icon(
                                                            Icons.Filled.Check,
                                                            contentDescription = null,
                                                            tint = colors.interactive
                                                        )
                                                    }
                                                },
                                                onClick = {
                                                    onReaderAppearance(mode)
                                                    appearanceMenuOpen =
                                                        false
                                                },
                                                modifier = Modifier.testTag(
                                                    "reader.appearance.${mode.name.lowercase()}"
                                                ).semantics {
                                                    role = Role.RadioButton
                                                    selected = appearance == mode
                                                }
                                            )
                                        }
                                    }
                                }
                            }
                        }
                        if (brightness != null) {
                            val label = nativeText("Brightness")
                            Row(
                                Modifier.fillMaxWidth().padding(top = Spacing.sm),
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(Spacing.md)
                            ) {
                                Icon(
                                    Icons.Filled.WbSunny,
                                    contentDescription = null,
                                    tint = colors.textSecondary,
                                    modifier = Modifier.size(16.dp)
                                )
                                Slider(
                                    value = brightness.value,
                                    onValueChange = brightness::set,
                                    valueRange = 0.05f..1f,
                                    modifier = Modifier.weight(
                                        1f
                                    ).testTag("reader.brightness").semantics {
                                        contentDescription =
                                            label
                                    },
                                    colors = SliderDefaults.colors(
                                        thumbColor = colors.interactive,
                                        activeTrackColor = colors.interactive
                                    )
                                )
                                Icon(
                                    Icons.Filled.WbSunny,
                                    contentDescription = null,
                                    tint = colors.textPrimary,
                                    modifier = Modifier.size(24.dp)
                                )
                            }
                        }
                        ReaderQuickThemes(preferences, onReaderPreset)
                    }
                    PreferenceSection("Reader settings") {
                        PreferenceLink(
                            "Arabic type",
                            "${nativeText(
                                readerFontLabel(preferences.arabicFont)
                            )} · ${readerTypeSizeLabel(preferences.arabicFontSize)}",
                            "$prefix.settings.arabic"
                        ) {
                            panel =
                                "Arabic type"
                        }
                        val textPanel = if (layeredTextSettings == null) {
                            "Translation"
                        } else {
                            UNIFIED_TEXT_PANEL
                        }
                        val textSize = readerTypeSizeLabel(preferences.translationFontSize)
                        PreferenceLink(
                            textPanel,
                            "${preferences.translationLocale.uppercase()} · $textSize",
                            "$prefix.settings.translation"
                        ) { panel = textPanel }
                        val theme = if (preferences.usesSeparateReaderTheme) preferences.readerTheme else preferences.appTheme
                        if (prefix != "reader") {
                            PreferenceLink(
                                "Appearance",
                                nativeText(
                                    theme.wire.replaceFirstChar {
                                        it.uppercase()
                                    }
                                ),
                                "$prefix.settings.appearance"
                            ) {
                                panel =
                                    "Appearance"
                            }
                        }
                    }
                    if (layeredTextSettings == null) {
                        PreferenceSection("Show on page") {
                            PreferenceSwitch(
                                "Arabic",
                                preferences.arabicVisible,
                                "$prefix.visibility.arabic"
                            ) { onVisibility(it, null) }
                            PreferenceSwitch(
                                "Translation",
                                preferences.translationVisible,
                                "$prefix.visibility.translation"
                            ) { onVisibility(null, it) }
                        }
                        Text(
                            nativeText("At least one text layer stays visible."),
                            style = MaterialTheme.typography.bodySmall,
                            color = colors.textSecondary,
                            modifier = Modifier.padding(top = Spacing.sm, start = Spacing.lg)
                        )
                    }
                    extraContent()
                }
                panel == "Appearance" -> PreferenceSection("Reader appearance") {
                    ReaderTheme.entries.forEach { theme ->
                        PreferenceChoice(
                            theme.wire.replaceFirstChar { it.uppercase() },
                            (if (preferences.usesSeparateReaderTheme) preferences.readerTheme else preferences.appTheme) ==
                                theme,
                            "$prefix.theme.${theme.wire}"
                        ) { onTheme(theme) }
                    }
                }
                panel == "Arabic type" -> {
                    PreferenceSection(if (pinsPreview) null else "Preview") {
                        if (!pinsPreview) {
                            ReaderTypePreviewArea(
                                panel,
                                preferences,
                                prefix,
                                pinned = false
                            )
                        }
                        PreferenceSize(
                            preferences.arabicFontSize,
                            preferences.arabicFontSize > 18f,
                            preferences.arabicFontSize < 40f,
                            "$prefix.arabicSize",
                            {
                                onArabicFontSize(
                                    ArabicTypeSize.stepDown(preferences.arabicFontSize)
                                )
                            },
                            { onArabicFontSize(ArabicTypeSize.stepUp(preferences.arabicFontSize)) }
                        )
                    }
                    if (prefix == "reader") CustomizeButton { draft = preferences }
                    Spacer(Modifier.height(16.dp))
                    PreferenceSection(null) {
                        PreferenceDisclosure(
                            "Arabic font",
                            nativeText(readerFontLabel(preferences.arabicFont)),
                            fontsExpanded,
                            "$prefix.fonts"
                        ) {
                            fontsExpanded = !fontsExpanded
                        }
                        if (fontsExpanded) {
                            ArabicFont.entries.forEach { font ->
                                PreferenceChoice(
                                    readerFontLabel(font),
                                    preferences.arabicFont == font,
                                    "$prefix.font.${font.wire}",
                                    fontFamily = ArabicTypefaces.forFont(font),
                                    sample = "الحديث"
                                ) {
                                    onArabicFont(font)
                                }
                            }
                        }
                    }
                }
                panel == UNIFIED_TEXT_PANEL && layeredTextSettings != null -> {
                    UnifiedTextChoices(
                        preferences,
                        publishedLocales.orEmpty(),
                        layeredTextSettings,
                        onLanguage,
                        onVisibility,
                        prefix
                    )
                    PreferenceLink(
                        "Translation type",
                        readerTypeSizeLabel(preferences.translationFontSize),
                        "$prefix.settings.translationType"
                    ) { panel = "Translation" }
                }
                panel == "Translation" -> {
                    PreferenceSection(if (pinsPreview) null else "Preview") {
                        if (!pinsPreview) {
                            ReaderTypePreviewArea(
                                panel,
                                preferences,
                                prefix,
                                pinned = false
                            )
                        }
                        PreferenceSize(
                            preferences.translationFontSize,
                            preferences.translationFontSize > 14f,
                            preferences.translationFontSize < 22f,
                            "$prefix.translationSize",
                            {
                                onTranslationFontSize(preferences.translationFontSize - 2f)
                            },
                            { onTranslationFontSize(preferences.translationFontSize + 2f) }
                        )
                    }
                    if (prefix == "reader") CustomizeButton { draft = preferences }
                    Spacer(Modifier.height(16.dp))
                    PreferenceSection(null) {
                        PreferenceDisclosure(
                            "Translation Font",
                            nativeText(preferences.translationFont.displayName),
                            fontsExpanded,
                            "$prefix.translationFonts"
                        ) {
                            fontsExpanded = !fontsExpanded
                        }
                        if (fontsExpanded) {
                            TranslationFont.entries.forEach { font ->
                                PreferenceChoice(
                                    font.displayName,
                                    preferences.translationFont == font,
                                    "$prefix.translationFont.${font.wire}",
                                    fontFamily = TranslationTypefaces.forFont(font)
                                ) {
                                    onTranslationFont(font)
                                }
                            }
                        }
                    }
                    Spacer(Modifier.height(8.dp))
                    if (layeredTextSettings == null) {
                        PreferenceSection(null) {
                            val languages = publishedLocales?.map { code ->
                                val locale = java.util.Locale.forLanguageTag(code)
                                val label =
                                    SupportedLanguages.all.firstOrNull { it.first == code }?.second
                                        ?: locale.getDisplayName(locale).ifBlank { code }
                                code to label
                            } ?: SupportedLanguages.all
                            val language =
                                languages.firstOrNull {
                                    it.first == preferences.translationLocale
                                }?.second
                                    ?: preferences.translationLocale
                            PreferenceDisclosure(
                                "Translation Language",
                                language,
                                languagesExpanded,
                                "$prefix.translationLanguages"
                            ) {
                                languagesExpanded = !languagesExpanded
                            }
                            if (languagesExpanded) {
                                languages.forEach { (code, name) ->
                                    PreferenceChoice(
                                        name,
                                        preferences.translationLocale == code,
                                        "$prefix.language.$code",
                                        flag = SupportedLanguages.flag(code)
                                    ) {
                                        onLanguage(code)
                                    }
                                }
                            }
                        }
                    }
                    if (publishedLocales == null && layeredTextSettings == null) {
                        Text(
                            nativeText(
                                "AI translations are labeled and may contain errors. Source details appear when available."
                            ),
                            style = MaterialTheme.typography.bodySmall,
                            color = colors.textSecondary,
                            modifier = Modifier.padding(top = Spacing.sm, start = Spacing.lg)
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun CustomizeButton(onClick: () -> Unit) {
    val colors = LocalHadithlyColors.current
    Surface(
        onClick = onClick,
        color = colors.surface,
        shape = ChromeShapes.pill,
        modifier = Modifier.fillMaxWidth().padding(top = Spacing.lg).testTag("reader.customize")
    ) {
        Row(
            Modifier.fillMaxWidth().heightIn(min = 48.dp),
            horizontalArrangement = Arrangement.Center,
            verticalAlignment = Alignment.CenterVertically
        ) {
            Icon(Icons.Filled.Tune, contentDescription = null, tint = colors.textPrimary)
            Spacer(Modifier.width(8.dp))
            Text(
                nativeText("Customize"),
                style = MaterialTheme.typography.titleSmall,
                color = colors.textPrimary
            )
        }
    }
}

@Composable
private fun ReaderTypePreviewArea(panel: String?, preferences: ReaderPreferences, prefix: String, pinned: Boolean) {
    val colors = LocalHadithlyColors.current
    Column {
        ReaderTypePreview(panel, preferences, prefix, pinned)
        HorizontalDivider(color = colors.divider)
        Spacer(Modifier.fillMaxWidth().height(5.dp).background(
            Brush.verticalGradient(listOf(Color.Black.copy(alpha = 0.10f), Color.Transparent)),
        ))
    }
}

@Composable
private fun ReaderTypePreview(
    panel: String?,
    preferences: ReaderPreferences,
    prefix: String,
    pinned: Boolean
) {
    val colors = LocalHadithlyColors.current
    val padding = if (pinned) 12.dp else 16.dp
    when (panel) {
        "Arabic type" -> Text(
            com.hadithly.app.core.theme.readerWordSpacedText(
                "اقرأ النص الأصلي، وافهم معناه بلغتك، وتابع القراءة بالخط الذي يناسبك.",
                LocalTextStyle.current.letterSpacing,
                preferences.arabicFontSize,
                0,
                preferences.typography.arabicWordSpacing
            ),
            fontSize = preferences.arabicFontSize.sp,
            fontFamily = ArabicTypefaces.forFont(preferences.arabicFont),
            fontWeight = FontWeight.Medium,
            lineHeight = (
                preferences.arabicFontSize *
                    (1f + 0.75f * (1f + preferences.typography.arabicSpacing / 100f))
                ).sp,
            textAlign = if (preferences.typography.arabicJustified) TextAlign.Justify else TextAlign.Right,
            style = LocalTextStyle.current.copy(textDirection = TextDirection.Rtl),
            color = colors.textPrimary,
            modifier = Modifier.fillMaxWidth().padding(
                horizontal =
                Spacing.xl + preferences.typography.arabicMargin.dp,
                vertical = padding
            ).testTag("$prefix.typePreview")
        )
        "Translation" -> Text(
            com.hadithly.app.core.theme.readerWordSpacedText(
                LocaleFallback.fallbackChain(preferences.translationLocale).firstNotNullOfOrNull {
                    com.hadithly.app.features.onboarding.PreparedTranslationExample.translations[it]
                }
                    ?: com.hadithly.app.features.onboarding.PreparedTranslationExample.translations.getValue(
                        "en"
                    ),
                LocalTextStyle.current.letterSpacing,
                preferences.translationFontSize,
                preferences.typography.translationTracking,
                preferences.typography.translationWordSpacing
            ),
            fontSize = preferences.translationFontSize.sp,
            fontFamily = TranslationTypefaces.forFont(preferences.translationFont),
            fontWeight = if (preferences.typography.translationBold) FontWeight.Bold else FontWeight.Normal,
            lineHeight = (
                preferences.translationFontSize +
                    7f * (1f + preferences.typography.translationSpacing / 100f)
                ).sp,
            letterSpacing = com.hadithly.app.core.theme.translationLetterSpacing(
                LocalTextStyle.current.letterSpacing,
                preferences.translationFontSize,
                preferences.typography.translationTracking
            ),
            color = colors.textPrimary,
            textAlign = if (preferences.typography.translationJustified) {
                TextAlign.Justify
            } else if (LocaleFallback.isRTL(
                    preferences.translationLocale
                )
            ) {
                TextAlign.Right
            } else {
                TextAlign.Left
            },
            style = LocalTextStyle.current.copy(
                textDirection = if (LocaleFallback.isRTL(
                        preferences.translationLocale
                    )
                ) {
                    TextDirection.Rtl
                } else {
                    TextDirection.Ltr
                }
            ),
            modifier = Modifier.fillMaxWidth().padding(
                horizontal =
                padding + preferences.typography.translationMargin.dp,
                vertical = padding
            ).testTag("$prefix.translationPreview")
        )
    }
}

@Composable
private fun ReaderQuickThemes(preferences: ReaderPreferences, onPreset: (ReaderPreset) -> Unit) {
    val colors = LocalHadithlyColors.current
    val current = if (preferences.usesSeparateReaderTheme) preferences.readerTheme else preferences.appTheme
    val systemDark = isSystemInDarkTheme()
    val surroundings = LocalReaderSurroundings.current
    val currentPreset =
        preferences.readerStyle?.preset
            ?: if (current == ReaderTheme.PAPER) ReaderPreset.PAPER else ReaderPreset.ORIGINAL
    val appearance = preferences.readerStyle?.appearance ?: when (current) {
        ReaderTheme.DARK -> ReaderAppearance.DARK
        ReaderTheme.LIGHT, ReaderTheme.PAPER -> ReaderAppearance.LIGHT
        ReaderTheme.SYSTEM -> ReaderAppearance.DEVICE
    }
    val largeText = androidx.compose.ui.platform.LocalDensity.current.fontScale >= 1.3f
    Column(
        verticalArrangement = Arrangement.spacedBy(Spacing.md),
        modifier = Modifier.padding(top = Spacing.lg)
    ) {
        ReaderPreset.entries.chunked(if (largeText) 2 else 3).forEach { row ->
            Row(
                horizontalArrangement = Arrangement.spacedBy(Spacing.sm),
                modifier = Modifier.fillMaxWidth()
            ) {
                row.forEach { preset ->
                    val sample = ReaderPalettes.resolved(
                        ReaderStyle(preset, appearance, current),
                        current,
                        systemDark,
                        surroundings
                    )
                    val selected = currentPreset == preset
                    Surface(
                        color = sample.background,
                        shape = ChromeShapes.control,
                        border = androidx.compose.foundation.BorderStroke(
                            if (selected) 2.dp else 1.dp,
                            if (selected) colors.interactive else colors.divider
                        ),
                        modifier = Modifier.weight(
                            1f
                        ).selectable(selected, role = Role.RadioButton, onClick = {
                            onPreset(preset)
                        }).testTag("reader.quickTheme.${preset.name.lowercase()}")
                    ) {
                        Column(
                            horizontalAlignment = Alignment.CenterHorizontally,
                            verticalArrangement = Arrangement.Center,
                            modifier = Modifier.heightIn(min = 84.dp).padding(Spacing.xs)
                        ) {
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                modifier = Modifier.clearAndSetSemantics {
                                }
                            ) {
                                Text(
                                    "Aa",
                                    fontSize = 21.sp,
                                    fontFamily = TranslationTypefaces.forFont(preset.translation),
                                    color = sample.textPrimary
                                )
                                Spacer(Modifier.width(4.dp))
                                Text(
                                    "ع",
                                    fontSize = 21.sp,
                                    fontFamily = ArabicTypefaces.forFont(preset.arabic),
                                    color = sample.textPrimary
                                )
                            }
                            Text(
                                nativeText(preset.title),
                                style = MaterialTheme.typography.labelSmall,
                                color = sample.textPrimary,
                                maxLines = if (largeText) Int.MAX_VALUE else 1
                            )
                        }
                    }
                }
            }
        }
    }
}

@Composable
internal fun PreferenceSection(title: String?, content: @Composable ColumnScope.() -> Unit) {
    val colors = LocalHadithlyColors.current
    if (title != null) {
        Text(
            nativeText(title),
            style = MaterialTheme.typography.labelMedium,
            color = colors.textSecondary,
            modifier = Modifier.padding(start = Spacing.lg, top = Spacing.xl, bottom = Spacing.sm)
        )
    }
    Surface(color = colors.surface, shape = ChromeShapes.control) { Column(content = content) }
}

@Composable
internal fun PreferenceSwitch(title: String, checked: Boolean, tag: String, onChange: (Boolean) -> Unit) {
    val colors = LocalHadithlyColors.current
    ListItem(
        headlineContent = { Text(nativeText(title), color = colors.textPrimary) },
        trailingContent = { Switch(checked = checked, onCheckedChange = null, colors = paletteSwitchColors()) },
        colors = ListItemDefaults.colors(containerColor = colors.surface),
        modifier = Modifier.toggleable(checked, role = Role.Switch, onValueChange = onChange).testTag(tag),
    )
}

@Composable
internal fun PreferenceLink(title: String, value: String, tag: String, onClick: () -> Unit) {
    val colors = LocalHadithlyColors.current
    Surface(onClick = onClick, color = colors.surface, modifier = Modifier.testTag(tag)) {
        ListItem(headlineContent = { Text(nativeText(title), color = colors.textPrimary) }, supportingContent = { Text(value, color = colors.textSecondary) }, trailingContent = { Icon(Icons.AutoMirrored.Filled.NavigateNext, null, tint = colors.textSecondary) }, colors = ListItemDefaults.colors(containerColor = colors.surface))
    }
}

@Composable
internal fun PreferenceDisclosure(
    title: String,
    value: String,
    expanded: Boolean,
    tag: String,
    onClick: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    val state = nativeText(if (expanded) "Expanded" else "Collapsed")
    ListItem(
        headlineContent = { Text(nativeText(title), color = colors.textPrimary, fontWeight = FontWeight.Medium) },
        supportingContent = { Text(value, color = colors.textSecondary) },
        trailingContent = {
            Icon(if (expanded) Icons.Filled.ExpandLess else Icons.Filled.ExpandMore, contentDescription = null, tint = colors.textSecondary)
        },
        colors = ListItemDefaults.colors(containerColor = colors.surface),
        modifier = Modifier.testTag(tag)
            .semantics { stateDescription = state }
            .clickable(role = Role.Button, onClick = onClick),
    )
}

@Composable
internal fun PreferenceChoice(
    title: String,
    selected: Boolean,
    tag: String,
    flag: String? = null,
    fontFamily: FontFamily? = null,
    sample: String? = null,
    onClick: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    ListItem(
        leadingContent = if (flag !=
            null
        ) {
            (
                {
                    Text(
                        flag,
                        style = androidx.compose.material3.MaterialTheme.typography.headlineSmall,
                        modifier = Modifier.clearAndSetSemantics {
                        }
                    )
                }
                )
        } else {
            null
        },
        headlineContent = {
            Text(nativeText(title), color = colors.textPrimary, fontFamily = fontFamily)
        },
        trailingContent = {
            Row(verticalAlignment = Alignment.CenterVertically) {
                if (sample !=
                    null
                ) {
                    Text(
                        sample,
                        fontSize = 23.sp,
                        fontFamily = fontFamily,
                        color = colors.textSecondary,
                        maxLines = 1,
                        modifier = Modifier.padding(end = Spacing.sm).clearAndSetSemantics {
                        }
                    )
                }
                RadioButton(
                    selected,
                    onClick = null,
                    colors = RadioButtonDefaults.colors(
                        selectedColor = colors.interactive,
                        unselectedColor = colors.textSecondary
                    )
                )
            }
        },
        colors = ListItemDefaults.colors(containerColor = colors.surface),
        modifier = Modifier.selectable(
            selected,
            role = Role.RadioButton,
            onClick = onClick
        ).testTag(tag)
    )
}

@Composable
private fun PreferenceWordSpacing(value: Int, tag: String, onChange: (Int) -> Unit) {
    val colors = LocalHadithlyColors.current
    val locale = androidx.compose.ui.platform.LocalConfiguration.current.locales[0]
    val valueLabel = String.format(locale, "%.1f", value / 10f)
    Column(Modifier.fillMaxWidth().padding(horizontal = Spacing.lg, vertical = Spacing.sm)) {
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            Text(nativeText("Word spacing"), color = colors.textPrimary)
            Text(valueLabel, color = colors.textSecondary)
        }
        Slider(value = value / 10f, onValueChange = { onChange((kotlin.math.round(it * 2.5f).toInt() * 4).coerceIn(0, 40)) },
            valueRange = 0f..4f, steps = 9, modifier = Modifier.testTag(tag).semantics { stateDescription = valueLabel },
            colors = SliderDefaults.colors(thumbColor = colors.interactive, activeTrackColor = colors.interactive))
    }
}

@Composable
private fun PreferenceCharacterSpacing(value: Int, tag: String, onChange: (Int) -> Unit) {
    val colors = LocalHadithlyColors.current
    val locale = androidx.compose.ui.platform.LocalConfiguration.current.locales[0]
    val valueLabel = String.format(locale, "%.1f", value / 10f)
    Column(Modifier.fillMaxWidth().padding(horizontal = Spacing.lg, vertical = Spacing.sm)) {
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            Text(nativeText("Character spacing"), color = colors.textPrimary)
            Text(valueLabel, color = colors.textSecondary)
        }
        Slider(value = value / 10f, onValueChange = { onChange(kotlin.math.round(it * 10).toInt().coerceIn(0, 10)) },
            valueRange = 0f..1f, steps = 9, modifier = Modifier.testTag(tag).semantics { stateDescription = valueLabel },
            colors = SliderDefaults.colors(thumbColor = colors.interactive, activeTrackColor = colors.interactive))
    }
}

@Composable
private fun PreferenceTextMargin(value: Int, tag: String, onChange: (Int) -> Unit) {
    val colors = LocalHadithlyColors.current
    Column(Modifier.fillMaxWidth().padding(horizontal = Spacing.lg, vertical = Spacing.sm)) {
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            Text(nativeText("Text margins"), color = colors.textPrimary)
            Text(readerTypeSizeLabel(value.toFloat()), color = colors.textSecondary)
        }
        Slider(
            value = value.toFloat(),
            onValueChange = { onChange((kotlin.math.round(it / 4f).toInt() * 4).coerceIn(0, 24)) },
            valueRange = 0f..24f,
            steps = 5,
            modifier = Modifier.testTag(tag),
            colors = SliderDefaults.colors(thumbColor = colors.interactive, activeTrackColor = colors.interactive),
        )
    }
}

@Composable
private fun PreferenceLineSpacing(value: Int, tag: String, onChange: (Int) -> Unit) {
    val colors = LocalHadithlyColors.current
    Column(Modifier.fillMaxWidth().padding(horizontal = Spacing.lg, vertical = Spacing.sm)) {
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            Text(nativeText("Line spacing"), color = colors.textPrimary)
            Text("${if (value > 0) "+" else ""}$value%", color = colors.textSecondary)
        }
        Slider(
            value = value.toFloat(),
            onValueChange = { onChange((kotlin.math.round(it / 10f).toInt() * 10).coerceIn(ReaderTypography.MIN_SPACING, ReaderTypography.MAX_SPACING)) },
            valueRange = ReaderTypography.MIN_SPACING.toFloat()..ReaderTypography.MAX_SPACING.toFloat(),
            steps = 5,
            modifier = Modifier.testTag(tag),
            colors = SliderDefaults.colors(thumbColor = colors.interactive, activeTrackColor = colors.interactive),
        )
    }
}

@Composable
private fun PreferenceSize(value: Float, canDecrease: Boolean, canIncrease: Boolean, tag: String, decrease: () -> Unit, increase: () -> Unit) {
    val colors = LocalHadithlyColors.current
    ListItem(headlineContent = { Text(nativeText("Text size"), color = colors.textPrimary) }, supportingContent = { Text(readerTypeSizeLabel(value), color = colors.textSecondary) }, trailingContent = {
        Row {
            IconButton(onClick = decrease, enabled = canDecrease, modifier = Modifier.testTag("$tag.smaller")) { Icon(Icons.Filled.Remove, nativeText("Smaller type"), tint = if (canDecrease) colors.textPrimary else colors.textSecondary) }
            IconButton(onClick = increase, enabled = canIncrease, modifier = Modifier.testTag("$tag.larger")) { Icon(Icons.Filled.Add, nativeText("Larger type"), tint = if (canIncrease) colors.textPrimary else colors.textSecondary) }
        }
    }, colors = ListItemDefaults.colors(containerColor = colors.surface))
}

@Composable
private fun readerTypeSizeLabel(value: Float): String {
    val locale = androidx.compose.ui.platform.LocalConfiguration.current.locales[0]
    return nativeText("%@ pt", java.text.NumberFormat.getIntegerInstance(locale).format(value.toInt()))
}

private fun readerFontLabel(font: ArabicFont): String = when (font) {
    ArabicFont.SYSTEM -> "System"
    ArabicFont.AMIRI -> "Amiri"
    ArabicFont.SCHEHERAZADE_NEW -> "Scheherazade New"
    ArabicFont.NOTO_NASKH_ARABIC -> "Noto Naskh Arabic"
}
