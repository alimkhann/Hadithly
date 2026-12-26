package com.hadithly.app.features.settings

import androidx.compose.foundation.gestures.scrollBy
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import com.hadithly.app.core.data.SupportedLanguages
import com.hadithly.app.core.offline.LayeredTranslationOption
import com.hadithly.app.core.offline.OfflineEnqueueResult
import com.hadithly.app.core.preferences.PublishedReadingSource
import com.hadithly.app.core.preferences.ReaderPreferences
import com.hadithly.app.core.preferences.UnifiedReadingProfile
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.Spacing
import com.hadithly.app.core.theme.wadiGlass
import com.hadithly.app.features.library.LibraryEdition
import com.hadithly.app.features.library.LibraryEditionSource
import com.hadithly.app.features.onboarding.SearchableLanguages

internal data class LayeredTextSettings(
    val profile: UnifiedReadingProfile,
    val translations: List<LayeredTranslationOption>,
    val renderedSource: LayeredTranslationOption?,
    val referenceSlug: String,
    val referenceSubtitle: String,
    val editions: List<LibraryEdition>,
    val onChooseSource: (LayeredTranslationOption?) -> Unit,
    val onChooseComparison: (LayeredTranslationOption?) -> Unit,
    val onFillMissing: (Boolean) -> Unit,
    val estimateOffline: suspend (PublishedReadingSource?) -> Long?,
    val downloadOffline: (
        PublishedReadingSource?
    ) -> OfflineEnqueueResult?,
    val onShowPublisherExplanations: (Boolean) -> Unit,
    val onReference: (LibraryEdition) -> Unit
)

internal const val UNIFIED_TEXT_PANEL = "Text and translations"
internal const val READER_LANGUAGE_PANEL = "Reading language"

@Composable
internal fun ReaderLanguagePreferenceRow(language: String, prefix: String, onClick: () -> Unit) {
    PreferenceLink(
        "Reading language",
        publishedLanguageLabel(language),
        "$prefix.translationLanguages",
        inlineValue = androidx.compose.ui.platform.LocalDensity.current.fontScale < 1.3f &&
            androidx.compose.ui.platform.LocalConfiguration.current.screenWidthDp >= 340,
        onClick = onClick
    )
}

@Composable
internal fun ReaderLanguageAndSourceContent(
    language: String,
    availableLocales: List<String>?,
    layeredTextSettings: LayeredTextSettings?,
    prefix: String,
    onLanguage: (String) -> Unit
) {
    Column(Modifier.fillMaxSize()) {
        if (layeredTextSettings != null && language != "ar") {
            Column(Modifier.fillMaxWidth().padding(horizontal = Spacing.lg)) {
                PreferenceSection(null) {
                    PublishedSourceChoices(language, layeredTextSettings, prefix)
                }
            }
        }
        val available = if (layeredTextSettings != null) {
            (availableLocales.orEmpty() + listOf("ar", language)).distinct()
        } else {
            availableLocales ?: SupportedLanguages.all.map { it.first }
        }
        SearchableLanguages(
            prefix = "$prefix.language",
            inset = Spacing.lg,
            onSelect = onLanguage,
            availableLocales = available
        ) { options, searching, choose ->
            val list = rememberLazyListState(
                initialFirstVisibleItemIndex = if (searching) {
                    0
                } else {
                    options.indexOfFirst {
                        it.first ==
                            language
                    }.coerceAtLeast(0)
                }
            )
            LaunchedEffect(options, searching, language) {
                val index = if (searching) 0 else options.indexOfFirst { it.first == language }
                if (index >= 0 && options.isNotEmpty()) {
                    list.scrollToItem(index)
                    if (!searching) {
                        withFrameNanos { }
                        val layout = list.layoutInfo
                        val row = layout.visibleItemsInfo.firstOrNull { it.index == index }
                        if (row != null) {
                            val center =
                                (layout.viewportStartOffset + layout.viewportEndOffset) / 2f
                            list.scrollBy(row.offset + row.size / 2f - center)
                        }
                    }
                }
            }
            LazyColumn(
                state = list,
                modifier = Modifier.fillMaxSize().padding(horizontal = Spacing.lg)
                    .wadiGlass().selectableGroup().testTag("$prefix.language.list")
            ) {
                items(options, key = { it.first }) { (code, name) ->
                    PreferenceChoice(
                        name,
                        code == language,
                        "$prefix.language.$code",
                        flag = SupportedLanguages.flag(code)
                    ) {
                        choose(code)
                    }
                }
            }
        }
    }
}

@Composable
private fun PublishedSourceChoices(language: String, content: LayeredTextSettings, prefix: String) {
    var expanded by remember(language) { mutableStateOf(false) }
    val preferred = content.profile.preferredFor(language)
    val options = content.translations.filter { it.locale == language }.sortedBy { it.label }
    val selectedOption = preferred?.let { pin ->
        options.firstOrNull {
            it.manifestDigest ==
                pin.manifestDigest
        }
    }
    val default = options.firstOrNull { it.isDefault == true }
        ?: options.singleOrNull { it.isDefault == null }
    val displayed = if (preferred == null) {
        default?.label ?: nativeText("No verified translation in this language.")
    } else {
        selectedOption?.label ?: nativeText("Selected edition unavailable")
    }
    Box {
        PreferenceDisclosure("Published source", displayed, expanded, "$prefix.publishedSource") {
            expanded = !expanded
        }
        DropdownMenu(expanded = expanded, onDismissRequest = { expanded = false }) {
            DropdownMenuItem(
                text = { Text(nativeText("Available verified translations")) },
                trailingIcon = if (preferred == null) {
                    { Icon(Icons.Filled.Check, contentDescription = null) }
                } else {
                    null
                },
                modifier = Modifier.testTag("$prefix.publishedSource.default").semantics {
                    role = Role.RadioButton
                    selected = preferred == null
                },
                onClick = {
                    content.onChooseSource(null)
                    expanded = false
                }
            )
            options.forEachIndexed { index, option ->
                DropdownMenuItem(
                    text = { Text(option.label) },
                    trailingIcon = if (option.manifestDigest == preferred?.manifestDigest) {
                        { Icon(Icons.Filled.Check, contentDescription = null) }
                    } else {
                        null
                    },
                    modifier = Modifier.testTag("$prefix.publishedSource.$index").semantics {
                        role = Role.RadioButton
                        selected = option.manifestDigest == preferred?.manifestDigest
                    },
                    onClick = {
                        content.onChooseSource(option)
                        expanded = false
                    }
                )
            }
        }
    }
}

@Composable
internal fun ReadingLanguageChoices(
    language: String,
    availableLocales: List<String>,
    prefix: String,
    expanded: Boolean,
    onToggle: () -> Unit,
    onLanguage: (String) -> Unit
) {
    PreferenceDisclosure(
        "Reading language",
        publishedLanguageLabel(language),
        expanded,
        "$prefix.translationLanguages",
        inlineValue = prefix == "reader" &&
            androidx.compose.ui.platform.LocalDensity.current.fontScale < 1.3f &&
            androidx.compose.ui.platform.LocalConfiguration.current.screenWidthDp >= 340,
        onClick = onToggle
    )
    if (expanded) {
        availableLocales.forEach { code ->
            PreferenceChoice(
                publishedLanguageLabel(code),
                language == code,
                "$prefix.language.$code"
            ) {
                onLanguage(code)
                onToggle()
            }
        }
    }
}

@Composable
internal fun UnifiedTextChoices(
    preferences: ReaderPreferences,
    content: LayeredTextSettings,
    onVisibility: (Boolean?, Boolean?) -> Unit,
    prefix: String,
    onOpenLanguage: () -> Unit
) {
    var expandedGroup by remember { mutableStateOf<String?>(null) }
    var pendingEdition by remember { mutableStateOf<LibraryEdition?>(null) }
    fun toggle(group: String) {
        expandedGroup = if (expandedGroup == group) null else group
    }

    val colors = LocalHadithlyColors.current
    val language = preferences.translationLocale
    val preferred = content.profile.preferredFor(language)
    val comparison = content.profile.comparison
    val primaryOptions = content.translations.filter { it.locale == language }.sortedBy { it.label }
    val default = content.renderedSource?.takeIf { it.locale == language }
        ?: primaryOptions.singleOrNull { it.isDefault != false }
    val excluded = preferred?.manifestDigest ?: default?.manifestDigest
    val comparisonOptions = content.translations.filter {
        it.manifestDigest != excluded && (it.locale != language || excluded != null)
    }.sortedWith(compareBy({ it.locale }, { it.label }))
    fun layerName(source: PublishedReadingSource?, unselected: String): String {
        if (source == null) return unselected
        return content.translations.firstOrNull {
            it.manifestDigest == source.manifestDigest
        }?.label
            ?: "Selected edition unavailable"
    }

    PreferenceSection("Text layers") {
        ReaderLanguagePreferenceRow(language, prefix, onOpenLanguage)
        if (language != "ar") {
            PreferenceSwitch("Arabic", preferences.arabicVisible, "$prefix.visibility.arabic") {
                onVisibility(it, null)
            }
        }
        PreferenceSwitch(
            "Translation",
            preferences.translationVisible,
            "$prefix.visibility.translation"
        ) {
            onVisibility(null, it)
        }
    }
    PreferenceSection("Main translation") {
        PreferenceSwitch(
            "Fill missing translations",
            content.profile.fillsMissing,
            "$prefix.fillMissing",
            content.onFillMissing
        )
    }
    Text(
        nativeText("Only a verified translation of the same passage can fill missing text."),
        color = colors.textSecondary,
        style = MaterialTheme.typography.bodySmall,
        modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp)
    )
    PreferenceSection("Comparison") {
        PreferenceDisclosure(
            "Second translation",
            nativeText(layerName(comparison, "Off")),
            expandedGroup == "comparison",
            "$prefix.comparison.options"
        ) { toggle("comparison") }
        if (expandedGroup == "comparison") {
            PreferenceChoice("Off", comparison == null, "$prefix.comparison.off") {
                content.onChooseComparison(null)
                expandedGroup = null
            }
            if (comparisonOptions.isEmpty()) {
                Text(
                    nativeText("No other verified translation for this edition."),
                    color = colors.textSecondary,
                    style = MaterialTheme.typography.bodySmall,
                    modifier = Modifier.padding(16.dp)
                )
            }
            comparisonOptions.forEachIndexed { index, option ->
                PreferenceChoice(
                    "${publishedLanguageLabel(option.locale)} · ${option.label}",
                    option.manifestDigest == comparison?.manifestDigest,
                    "$prefix.comparison.$index"
                ) {
                    content.onChooseComparison(option)
                    expandedGroup = null
                }
            }
        }
    }
    PreferenceSection(null) {
        PreferenceDisclosure(
            "Source edition",
            content.referenceSubtitle,
            expandedGroup == "reference",
            "$prefix.sourceEdition"
        ) { toggle("reference") }
        if (expandedGroup == "reference") {
            Text(
                nativeText("This edition sets the passage order and numbering."),
                color = colors.textSecondary,
                style = MaterialTheme.typography.bodySmall,
                modifier = Modifier.padding(16.dp)
            )
            content.editions.forEach { edition ->
                val source = when (edition.source) {
                    LibraryEditionSource.STANDARD -> "Sunnah.now"
                    LibraryEditionSource.SUNNAH_COM -> "Sunnah.com"
                    LibraryEditionSource.FAWAZ -> "Fawaz · Arabic edition 1"
                    LibraryEditionSource.FAWAZ_ALTERNATE -> "Fawaz · Arabic edition 2"
                    LibraryEditionSource.SAMT -> "Samt"
                    LibraryEditionSource.MHASHIM -> "mhashim6"
                    null -> edition.name
                }
                PreferenceChoice(
                    source,
                    edition.slug == content.referenceSlug,
                    "$prefix.sourceEdition.${edition.slug}"
                ) {
                    if (edition.slug != content.referenceSlug) pendingEdition = edition
                }
            }
        }
    }
    UnifiedReadingDownloads(
        content,
        listOfNotNull(
            preferred
                ?: default?.let {
                    PublishedReadingSource(it.locale, it.manifestDigest)
                },
            comparison
        ).distinct(),
        prefix
    )
    pendingEdition?.let { edition ->
        AlertDialog(
            onDismissRequest = { pendingEdition = null },
            title = { Text(nativeText("Open another edition?")) },
            text = {
                Text(
                    nativeText(
                        "It opens at its own beginning. Your place in this edition stays saved."
                    )
                )
            },
            confirmButton = {
                TextButton(onClick = {
                    pendingEdition = null
                    content.onReference(edition)
                }) {
                    Text(nativeText("Open edition"))
                }
            },
            dismissButton = {
                TextButton(onClick = { pendingEdition = null }) { Text(nativeText("Cancel")) }
            }
        )
    }
}

private data class OfflineReadingChoice(val source: PublishedReadingSource?, val label: String)

@Composable
private fun UnifiedReadingDownloads(
    content: LayeredTextSettings,
    sources: List<PublishedReadingSource>,
    prefix: String
) {
    val colors = LocalHadithlyColors.current
    var expanded by remember { mutableStateOf(false) }
    var selected by remember { mutableStateOf<OfflineReadingChoice?>(null) }
    var estimate by remember { mutableStateOf<Long?>(null) }
    var checking by remember { mutableStateOf(false) }
    var notice by remember { mutableStateOf<String?>(null) }
    val context = androidx.compose.ui.platform.LocalContext.current
    LaunchedEffect(selected) {
        val choice = selected ?: return@LaunchedEffect
        checking = true
        estimate = content.estimateOffline(choice.source)
        checking = false
    }
    PreferenceSection(null) {
        PreferenceDisclosure("Offline downloads", "", expanded, "$prefix.offlineDownloads") {
            expanded = !expanded
        }
        if (expanded) {
            val choices =
                listOf(OfflineReadingChoice(null, nativeText("Arabic"))) + sources.map { source ->
                    OfflineReadingChoice(
                        source,
                        content.translations.firstOrNull {
                            it.manifestDigest == source.manifestDigest
                        }?.label
                            ?: publishedLanguageLabel(source.locale)
                    )
                }
            choices.forEachIndexed { index, choice ->
                val option = content.translations.firstOrNull {
                    it.manifestDigest ==
                        choice.source?.manifestDigest
                }
                val subtitle = option?.passageCount?.let {
                    nativeText("Published passages: %1\$s", it.toString())
                }
                PreferenceLink(
                    choice.label,
                    subtitle.orEmpty(),
                    "$prefix.offlineDownloads.$index"
                ) {
                    estimate = null
                    checking = true
                    selected = choice
                    notice = null
                }
            }
        }
    }
    notice?.let {
        Text(
            nativeText(it),
            color = colors.textSecondary,
            style = MaterialTheme.typography.bodySmall,
            modifier = Modifier.padding(16.dp)
        )
    }
    selected?.let { choice ->
        val bytes = estimate
        AlertDialog(
            onDismissRequest = { selected = null },
            title = { Text(choice.label) },
            text = {
                val description = when {
                    checking -> nativeText("Loading…")
                    bytes != null -> nativeText(
                        "Up to %1\$s, including the required Arabic text.",
                        android.text.format.Formatter.formatShortFileSize(context, bytes)
                    )
                    else -> nativeText("This exact download is unavailable.")
                }
                Text(description)
            },
            confirmButton = {
                TextButton(
                    enabled = bytes != null && !checking,
                    onClick = {
                        notice = when (val result = content.downloadOffline(choice.source)) {
                            is OfflineEnqueueResult.Blocked -> result.reason
                            OfflineEnqueueResult.Started -> "Download started."
                            else -> "This exact download is unavailable."
                        }
                        selected = null
                    }
                ) { Text(nativeText("Download")) }
            },
            dismissButton = {
                TextButton(onClick = { selected = null }) { Text(nativeText("Cancel")) }
            }
        )
    }
}

internal fun publishedLanguageLabel(code: String): String {
    val locale = java.util.Locale.forLanguageTag(code)
    return SupportedLanguages.all.firstOrNull { it.first == code }?.second
        ?: locale.getDisplayName(locale).ifBlank { code }
}
