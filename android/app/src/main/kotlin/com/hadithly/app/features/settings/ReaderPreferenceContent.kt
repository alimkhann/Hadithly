package com.hadithly.app.features.settings

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.ArrowBack
import androidx.compose.material.icons.automirrored.filled.NavigateNext
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Remove
import androidx.compose.material.icons.filled.MenuBook
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Tune
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDirection
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.hadithly.app.core.data.SupportedLanguages
import com.hadithly.app.core.preferences.*
import com.hadithly.app.core.theme.ArabicTypefaces
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.ReaderPalettes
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
    extraContent: @Composable () -> Unit = {},
) {
    val colors = LocalHadithlyColors.current
    val experience = com.hadithly.app.HadithlyApplication.instance().readerExperience
    val automatic by experience.automaticallyTranslates.collectAsState()
    val pageTransition by experience.pageTransition.collectAsState()
    var panel by remember { mutableStateOf<String?>(null) }
    var pageTurnMenuOpen by remember { mutableStateOf(false) }
    fun back() { panel = if (prefix == "reader" && panel in listOf("Arabic type", "Translation")) "Reader settings" else null }
    BackHandler(enabled = panel != null) { back() }
    val scrollState = key(panel) { rememberScrollState() }
    val pinsPreview = prefix == "reader" && panel in listOf("Arabic type", "Translation") &&
        androidx.compose.ui.platform.LocalDensity.current.fontScale < 1.3f
    val pinsCustomization = prefix == "reader" && panel == "Reader settings" &&
        androidx.compose.ui.platform.LocalDensity.current.fontScale < 1.3f
    Column(modifier.testTag("$prefix.settings.sheet").fillMaxWidth()) {
        if (onDismiss != null || panel != null) {
            Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth().padding(horizontal = 20.dp)) {
                if (prefix == "reader" && panel == null && onDismiss != null) {
                    IconButton(onClick = onDismiss, modifier = Modifier.testTag("$prefix.settings.close")) {
                        Icon(Icons.Filled.Close, contentDescription = nativeText("Done"), tint = colors.textPrimary)
                    }
                }
                if (panel != null) {
                    IconButton(onClick = { back() }, modifier = Modifier.testTag("$prefix.settings.back")) {
                        Icon(Icons.AutoMirrored.Filled.ArrowBack, contentDescription = nativeText("Back"), tint = colors.textPrimary)
                    }
                }
                Text(nativeText(panel ?: "Settings"), style = MaterialTheme.typography.titleLarge, color = colors.textPrimary, modifier = Modifier.weight(1f).testTag("$prefix.settings.title"))
                if (onDismiss != null && (prefix != "reader" || panel != null)) {
                    TextButton(onClick = onDismiss, modifier = Modifier.testTag("$prefix.settings.close")) { Text(nativeText("Done"), color = colors.textPrimary) }
                }
            }
        }
        if (pinsPreview) {
            ReaderTypePreview(panel, preferences, prefix, pinned = true)
        }
        if (pinsCustomization) {
            if (preferences.arabicVisible) ReaderTypePreview("Arabic type", preferences, prefix, pinned = true)
            if (preferences.translationVisible) ReaderTypePreview("Translation", preferences, prefix, pinned = true)
        }
        Column(Modifier.weight(1f, fill = false).verticalScroll(scrollState).padding(horizontal = 20.dp).padding(bottom = 24.dp)) {
        when (panel) {
            null, "Reader settings" -> {
                if (prefix == "reader" && panel == null) {
                    Row(Modifier.fillMaxWidth().padding(top = 8.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                        Surface(color = colors.surface, shape = RoundedCornerShape(50), modifier = Modifier.weight(1f)) {
                            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceEvenly) {
                                listOf(false, true).forEach { larger ->
                                    val canChange = (preferences.arabicVisible && if (larger) preferences.arabicFontSize < ReaderPreferences.MAX_ARABIC_FONT_SIZE else preferences.arabicFontSize > ReaderPreferences.MIN_ARABIC_FONT_SIZE) ||
                                        (preferences.translationVisible && if (larger) preferences.translationFontSize < 22f else preferences.translationFontSize > 14f)
                                    val label = nativeText(if (larger) "Larger type" else "Smaller type")
                                    TextButton(onClick = { onStepVisibleTextSize(larger) }, enabled = canChange, modifier = Modifier.weight(1f).testTag("reader.quickSize.${if (larger) "larger" else "smaller"}")) {
                                        Text("A", fontSize = if (larger) 24.sp else 18.sp, modifier = Modifier.clearAndSetSemantics { contentDescription = label })
                                    }
                                }
                            }
                        }
                        val pageTurnValue = nativeText(pageTransition.title)
                        Surface(color = colors.surface, shape = RoundedCornerShape(50)) {
                            Box(contentAlignment = Alignment.Center) {
                                IconButton(
                                    onClick = { pageTurnMenuOpen = true },
                                    modifier = Modifier.testTag("reader.pageTransition").semantics {
                                        stateDescription = pageTurnValue
                                    },
                                ) {
                                    Icon(Icons.Filled.MenuBook, contentDescription = nativeText("Page turn"), tint = colors.textPrimary)
                                }
                                DropdownMenu(expanded = pageTurnMenuOpen, onDismissRequest = { pageTurnMenuOpen = false }) {
                                    ReaderPageTransition.entries.forEach { mode ->
                                        DropdownMenuItem(
                                            text = { Text(nativeText(mode.title)) },
                                            leadingIcon = { if (pageTransition == mode) Icon(Icons.Filled.Check, contentDescription = null) },
                                            onClick = { experience.setPageTransition(mode); pageTurnMenuOpen = false },
                                            modifier = Modifier.testTag("reader.pageTransition.${mode.wire}").semantics {
                                                role = Role.RadioButton
                                                selected = pageTransition == mode
                                            },
                                        )
                                    }
                                }
                            }
                        }
                    }
                    ReaderQuickThemes(preferences, onTheme)
                    Surface(onClick = { panel = "Reader settings" }, color = colors.surface,
                        shape = RoundedCornerShape(50), modifier = Modifier.fillMaxWidth().padding(top = 16.dp).testTag("reader.settings.customization")) {
                        Row(Modifier.fillMaxWidth().heightIn(min = 48.dp), horizontalArrangement = Arrangement.Center, verticalAlignment = Alignment.CenterVertically) {
                            Icon(Icons.Filled.Tune, contentDescription = null, tint = colors.textPrimary)
                            Spacer(Modifier.width(8.dp))
                            Text(nativeText("Reader settings"), style = MaterialTheme.typography.titleSmall, color = colors.textPrimary)
                        }
                    }
                } else {
                    if (prefix == "reader" && !pinsCustomization) {
                        if (preferences.arabicVisible) ReaderTypePreview("Arabic type", preferences, prefix, pinned = true)
                        if (preferences.translationVisible) ReaderTypePreview("Translation", preferences, prefix, pinned = true)
                    }
                    PreferenceSection("Reader settings") {
                        PreferenceLink("Arabic type", "${nativeText(readerFontLabel(preferences.arabicFont))} · ${readerTypeSizeLabel(preferences.arabicFontSize)}", "$prefix.settings.arabic") { panel = "Arabic type" }
                        PreferenceLink("Translation", "${preferences.translationLocale.uppercase()} · ${readerTypeSizeLabel(preferences.translationFontSize)}", "$prefix.settings.translation") { panel = "Translation" }
                        val theme = if (preferences.usesSeparateReaderTheme) preferences.readerTheme else preferences.appTheme
                        if (prefix != "reader") {
                            PreferenceLink("Appearance", nativeText(theme.wire.replaceFirstChar { it.uppercase() }), "$prefix.settings.appearance") { panel = "Appearance" }
                        }
                    }
                    PreferenceSection("Show on page") {
                        PreferenceSwitch("Arabic", preferences.arabicVisible, "$prefix.visibility.arabic") { onVisibility(it, null) }
                        PreferenceSwitch("Translation", preferences.translationVisible, "$prefix.visibility.translation") { onVisibility(null, it) }
                    }
                    Text(nativeText("At least one text layer stays visible."), style = MaterialTheme.typography.bodySmall, color = colors.textSecondary, modifier = Modifier.padding(top = 6.dp, start = 16.dp))
                    PreferenceSection("Translation") {
                        PreferenceSwitch("Automatic translation", automatic, "$prefix.automaticTranslation", experience::setAutomaticTranslation)
                    }
                    Text(nativeText("Translate missing text automatically, within your allowance. Turn off to translate on request."), style = MaterialTheme.typography.bodySmall, color = colors.textSecondary, modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp))
                    extraContent()
                }
            }
            "Appearance" -> PreferenceSection("Reader appearance") {
                ReaderTheme.entries.forEach { theme ->
                    PreferenceChoice(theme.wire.replaceFirstChar { it.uppercase() }, (if (preferences.usesSeparateReaderTheme) preferences.readerTheme else preferences.appTheme) == theme, "$prefix.theme.${theme.wire}") { onTheme(theme) }
                }
            }
            "Arabic type" -> {
                PreferenceSection(if (pinsPreview) null else "Preview") {
                    if (!pinsPreview) ReaderTypePreview(panel, preferences, prefix, pinned = false)
                    PreferenceSize(preferences.arabicFontSize, preferences.arabicFontSize > 18f, preferences.arabicFontSize < 40f, "$prefix.arabicSize", { onArabicFontSize(ArabicTypeSize.stepDown(preferences.arabicFontSize)) }, { onArabicFontSize(ArabicTypeSize.stepUp(preferences.arabicFontSize)) })
                }
                PreferenceSection("Arabic font") {
                    ArabicFont.entries.forEach { font -> PreferenceChoice(readerFontLabel(font), preferences.arabicFont == font, "$prefix.font.${font.wire}") { onArabicFont(font) } }
                }
            }
            "Translation" -> {
                PreferenceSection(if (pinsPreview) null else "Preview") {
                    if (!pinsPreview) ReaderTypePreview(panel, preferences, prefix, pinned = false)
                    PreferenceSize(preferences.translationFontSize, preferences.translationFontSize > 14f, preferences.translationFontSize < 22f, "$prefix.translationSize", { onTranslationFontSize(preferences.translationFontSize - 2f) }, { onTranslationFontSize(preferences.translationFontSize + 2f) })
                }
                PreferenceSection("Translation") {
                    TranslationFont.entries.forEach { font ->
                        PreferenceChoice(font.displayName, preferences.translationFont == font, "$prefix.translationFont.${font.wire}", fontFamily = TranslationTypefaces.forFont(font)) { onTranslationFont(font) }
                    }
                }
                PreferenceSection("Language") {
                    SupportedLanguages.all.forEach { (code, name) -> PreferenceChoice(name, preferences.translationLocale == code, "$prefix.language.$code", flag = SupportedLanguages.flag(code)) { onLanguage(code) } }
                }
                Text(nativeText("AI translations are labeled and may contain errors. Source details appear when available."), style = MaterialTheme.typography.bodySmall, color = colors.textSecondary, modifier = Modifier.padding(top = 6.dp, start = 16.dp))
            }
        }
        }
    }
}

@Composable
private fun ReaderTypePreview(panel: String?, preferences: ReaderPreferences, prefix: String, pinned: Boolean) {
    val colors = LocalHadithlyColors.current
    val padding = if (pinned) 12.dp else 16.dp
    when (panel) {
        "Arabic type" -> Text(
            com.hadithly.app.features.onboarding.PreparedTranslationExample.arabic,
            fontSize = preferences.arabicFontSize.sp,
            fontFamily = ArabicTypefaces.forFont(preferences.arabicFont),
            lineHeight = (preferences.arabicFontSize * 1.75).sp,
            textAlign = TextAlign.Center,
            color = colors.textPrimary,
            maxLines = if (pinned) 3 else Int.MAX_VALUE,
            modifier = Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = padding).testTag("$prefix.typePreview"),
        )
        "Translation" -> Text(
            LocaleFallback.fallbackChain(preferences.translationLocale).firstNotNullOfOrNull { com.hadithly.app.features.onboarding.PreparedTranslationExample.translations[it] }
                ?: com.hadithly.app.features.onboarding.PreparedTranslationExample.translations.getValue("en"),
            fontSize = preferences.translationFontSize.sp,
            fontFamily = TranslationTypefaces.forFont(preferences.translationFont),
            color = colors.textPrimary,
            textAlign = if (LocaleFallback.isRTL(preferences.translationLocale)) TextAlign.Right else TextAlign.Left,
            style = LocalTextStyle.current.copy(textDirection = if (LocaleFallback.isRTL(preferences.translationLocale)) TextDirection.Rtl else TextDirection.Ltr),
            maxLines = if (pinned) 3 else Int.MAX_VALUE,
            modifier = Modifier.fillMaxWidth().padding(horizontal = padding, vertical = padding).testTag("$prefix.translationPreview"),
        )
    }
}

@Composable
private fun ReaderQuickThemes(preferences: ReaderPreferences, onTheme: (ReaderTheme) -> Unit) {
    val colors = LocalHadithlyColors.current
    val current = if (preferences.usesSeparateReaderTheme) preferences.readerTheme else preferences.appTheme
    val systemDark = isSystemInDarkTheme()
    val largeText = androidx.compose.ui.platform.LocalDensity.current.fontScale >= 1.3f
    Column(verticalArrangement = Arrangement.spacedBy(10.dp), modifier = Modifier.padding(top = 16.dp)) {
        ReaderTheme.entries.chunked(2).forEach { row ->
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp), modifier = Modifier.fillMaxWidth()) {
                row.forEach { theme ->
                    val sample = ReaderPalettes.resolved(theme, systemDark)
                    val selected = current == theme
                    Surface(
                        color = sample.background,
                        shape = RoundedCornerShape(12.dp),
                        border = androidx.compose.foundation.BorderStroke(if (selected) 2.dp else 1.dp, if (selected) colors.interactive else colors.divider),
                        modifier = Modifier.weight(1f).selectable(selected, role = Role.RadioButton, onClick = { onTheme(theme) }).testTag("reader.quickTheme.${theme.wire}"),
                    ) {
                        Column(horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center, modifier = Modifier.heightIn(min = 72.dp).padding(4.dp)) {
                            Text("Aa", style = MaterialTheme.typography.titleLarge, color = sample.textPrimary, modifier = Modifier.clearAndSetSemantics {})
                            Text(nativeText(theme.wire.replaceFirstChar { it.uppercase() }), style = MaterialTheme.typography.labelSmall, color = sample.textPrimary, maxLines = if (largeText) Int.MAX_VALUE else 1)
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
        Text(nativeText(title), style = MaterialTheme.typography.labelMedium, color = colors.textSecondary, modifier = Modifier.padding(start = 16.dp, top = 20.dp, bottom = 8.dp))
    }
    Surface(color = colors.surface, shape = RoundedCornerShape(12.dp)) { Column(content = content) }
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
private fun PreferenceLink(title: String, value: String, tag: String, onClick: () -> Unit) {
    val colors = LocalHadithlyColors.current
    Surface(onClick = onClick, color = colors.surface, modifier = Modifier.testTag(tag)) {
        ListItem(headlineContent = { Text(nativeText(title), color = colors.textPrimary) }, supportingContent = { Text(value, color = colors.textSecondary) }, trailingContent = { Icon(Icons.AutoMirrored.Filled.NavigateNext, null, tint = colors.textSecondary) }, colors = ListItemDefaults.colors(containerColor = colors.surface))
    }
}

@Composable
private fun PreferenceChoice(title: String, selected: Boolean, tag: String, flag: String? = null, fontFamily: FontFamily? = null, onClick: () -> Unit) {
    val colors = LocalHadithlyColors.current
    ListItem(leadingContent = if (flag != null) ({ Text(flag, fontSize = 24.sp, modifier = Modifier.clearAndSetSemantics {}) }) else null, headlineContent = { Text(nativeText(title), color = colors.textPrimary, fontFamily = fontFamily) }, trailingContent = { RadioButton(selected, onClick = null, colors = RadioButtonDefaults.colors(selectedColor = colors.interactive, unselectedColor = colors.textSecondary)) }, colors = ListItemDefaults.colors(containerColor = colors.surface), modifier = Modifier.selectable(selected, role = Role.RadioButton, onClick = onClick).testTag(tag))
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
