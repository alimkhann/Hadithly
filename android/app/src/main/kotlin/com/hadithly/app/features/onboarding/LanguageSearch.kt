package com.hadithly.app.features.onboarding

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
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
import com.hadithly.app.core.theme.wadiGlass
import java.util.Locale

@Composable
internal fun SearchableLanguages(
    prefix: String,
    inset: Dp,
    onSelect: (String) -> Unit,
    available: List<String>? = null,
    content: @Composable (List<Pair<String, String>>, Boolean, (String) -> Unit) -> Unit
) {
    val colors = LocalHadithlyColors.current
    val locale = LocalConfiguration.current.locales[0] ?: Locale.ENGLISH
    val options = remember(available, locale) {
        val ordered = orderedLanguages()
        if (available == null) {
            ordered
        } else {
            val allowed = available.toSet()
            val known = ordered.filter { it.first in allowed }
            val other = (allowed - known.map { it.first }.toSet()).map { code ->
                val language = Locale.forLanguageTag(code)
                code to language.getDisplayName(language).ifBlank { code }
            }
            known + other.sortedBy { it.second }
        }
    }
    val index = remember(options, locale) { LanguageSearchIndex(options, locale) }
    var query by rememberSaveable(prefix) { mutableStateOf("") }
    val filtered = remember(index, query) { index.matching(query) }
    val focus = LocalFocusManager.current
    val label = nativeText("Search")
    Column(Modifier.fillMaxSize().imePadding()) {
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
        Box(Modifier.weight(1f).fillMaxWidth(), contentAlignment = Alignment.TopCenter) {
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
