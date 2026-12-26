package com.hadithly.app.features.onboarding

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Search
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextField
import androidx.compose.material3.TextFieldDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import com.hadithly.app.core.preferences.LanguageSearchIndex
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.settingsTopScrollEdge
import com.hadithly.app.core.theme.wadiGlass
import java.util.Locale

@Composable
internal fun SearchableLanguages(
    prefix: String,
    inset: Dp,
    onSelect: (String) -> Unit,
    scrollingHeader: (@Composable () -> Unit)? = null,
    currentOnly: Pair<String, String>? = null,
    availableLocales: List<String>? = null,
    content: @Composable (List<Pair<String, String>>, Boolean, (String) -> Unit) -> Unit
) {
    val colors = LocalHadithlyColors.current
    val locale = LocalConfiguration.current.locales[0] ?: Locale.ENGLISH
    val context = LocalContext.current
    val released = remember { orderedLanguages(context) }
    val options = remember(released, currentOnly, availableLocales) {
        val allowed = availableLocales?.let { codes ->
            val requested = codes.toSet()
            val known = released.filter { it.first in requested }
            val remaining = requested - known.map { it.first }.toSet()
            known + remaining.sorted().map { code ->
                val language = Locale.forLanguageTag(code)
                code to language.getDisplayName(language).ifBlank { code }
            }
        } ?: released
        if (currentOnly != null && allowed.none { it.first == currentOnly.first }) {
            listOf(currentOnly) + allowed
        } else {
            allowed
        }
    }
    val index = remember(options, locale) { LanguageSearchIndex(options, locale) }
    var query by rememberSaveable(prefix) { mutableStateOf("") }
    val filtered = remember(index, query) { index.matching(query) }
    val focus = LocalFocusManager.current
    val label = nativeText("Search")
    val scroll = rememberScrollState()
    Column(
        Modifier.fillMaxSize().imePadding().then(
            if (scrollingHeader != null) {
                Modifier.settingsTopScrollEdge {
                    scroll.value.toFloat()
                }.verticalScroll(scroll).testTag("settings.pageScroll")
            } else {
                Modifier
            }
        )
    ) {
        scrollingHeader?.invoke()
        TextField(
            value = query,
            onValueChange = { query = it },
            singleLine = true,
            shape = ChromeShapes.pill,
            textStyle = ChromeType.body,
            placeholder = { Text(label, color = colors.textSecondary) },
            leadingIcon = { Icon(Icons.Filled.Search, null, tint = colors.textPrimary) },
            trailingIcon = {
                if (query.isNotEmpty()) {
                    IconButton(
                        onClick = {
                            query = ""
                            focus.clearFocus()
                        },
                        modifier = Modifier.testTag("$prefix.search.clear")
                    ) { Icon(Icons.Filled.Close, nativeText("Reset"), tint = colors.textPrimary) }
                }
            },
            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search),
            keyboardActions = KeyboardActions(onSearch = { focus.clearFocus() }),
            colors = TextFieldDefaults.colors(
                focusedTextColor = colors.textPrimary,
                unfocusedTextColor = colors.textPrimary,
                cursorColor = colors.textPrimary,
                focusedIndicatorColor = Color.Transparent,
                unfocusedIndicatorColor = Color.Transparent,
                focusedContainerColor = Color.Transparent,
                unfocusedContainerColor = Color.Transparent
            ),
            modifier = Modifier.fillMaxWidth().padding(horizontal = inset).padding(top = 12.dp)
                .wadiGlass(ChromeShapes.pill).testTag("$prefix.search")
        )
        Box(
            Modifier.then(
                if (scrollingHeader ==
                    null
                ) {
                    Modifier.weight(1f)
                } else {
                    Modifier
                }
            ).fillMaxWidth(),
            contentAlignment = Alignment.TopCenter
        ) {
            if (filtered.isEmpty()) {
                Text(
                    nativeText("No results"),
                    style = ChromeType.body,
                    color = colors.textPrimary,
                    modifier = Modifier.padding(top = 24.dp).testTag("$prefix.search.empty")
                        .semantics { liveRegion = LiveRegionMode.Polite }
                )
            } else {
                content(filtered, query.isNotBlank()) { code ->
                    onSelect(code)
                    if (query.isNotEmpty()) {
                        query = ""
                        focus.clearFocus()
                    }
                }
            }
        }
    }
}
