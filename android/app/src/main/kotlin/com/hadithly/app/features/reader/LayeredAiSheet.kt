package com.hadithly.app.features.reader

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.FilterChip
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.ModalBottomSheetProperties
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.SecureFlagPolicy
import com.hadithly.app.R
import com.hadithly.app.core.preferences.LocaleFallback
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.rememberReaderSheetSurface
import java.text.DateFormat
import java.util.Date
import java.util.Locale

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun LayeredAiSheet(
    panel: LayeredAiPanel,
    readingLocale: String = panel.locale,
    onLocale: (String) -> Unit,
    onExplanation: (Boolean) -> Unit = {},
    onGenerate: () -> Unit,
    onCancel: () -> Unit,
    onDismiss: () -> Unit
) {
    val labels = LocalConfiguration.current.locales[0]
    fun displayName(locale: String): String = Locale.forLanguageTag(locale).getDisplayName(labels)
    val colors = LocalHadithlyColors.current
    var choosingLocale by remember { mutableStateOf(false) }
    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = rememberReaderSheetSurface(),
        contentColor = colors.textPrimary,
        properties = ModalBottomSheetProperties(securePolicy = SecureFlagPolicy.SecureOn)
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(12.dp),
            modifier = Modifier
                .fillMaxWidth()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 20.dp)
                .padding(bottom = 24.dp)
                .testTag("reader.ai.sheet")
        ) {
            ReaderSheetHeader(
                stringResource(R.string.reader_ai_options),
                onDismiss,
                "reader.ai.close"
            )
            Text(panel.reference, color = colors.textSecondary)
            Text(stringResource(R.string.unified_reading_language), color = colors.textSecondary)
            Box {
                OutlinedButton(
                    onClick = { choosingLocale = true },
                    modifier = Modifier.testTag("reader.ai.language")
                ) {
                    Text(displayName(panel.locale))
                }
                DropdownMenu(
                    expanded = choosingLocale,
                    onDismissRequest = { choosingLocale = false }
                ) {
                    val choices = (layeredAiLocales + readingLocale + panel.locale)
                        .filter { it.isNotBlank() && it != "ar" }
                        .distinct()
                    choices.sortedBy(::displayName).forEach { locale ->
                        DropdownMenuItem(
                            text = { Text(displayName(locale)) },
                            onClick = {
                                choosingLocale = false
                                if (locale != panel.locale) onLocale(locale)
                            },
                            modifier = Modifier.testTag("reader.ai.language.$locale")
                        )
                    }
                }
            }
            panel.explanationCredit?.let { credit ->
                FilterChip(
                    selected = panel.explanation,
                    onClick = { onExplanation(!panel.explanation) },
                    label = { Text(stringResource(R.string.reader_ai_explanation)) },
                    modifier = Modifier.testTag("reader.ai.explanation")
                )
                if (panel.explanation) Text(credit, color = colors.textSecondary)
            }
            val stage = panel.stage
            Column(
                verticalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier.semantics { liveRegion = LiveRegionMode.Polite }
            ) {
                when (stage) {
                    LayeredAiStage.Checking -> Text(nativeText("Checking…"))
                    LayeredAiStage.Publisher -> Text(stringResource(R.string.reader_ai_publisher))
                    LayeredAiStage.Eligible -> Text(stringResource(R.string.reader_ai_private_note))
                    LayeredAiStage.Starting -> Text(nativeText("Preparing translation…"))
                    is LayeredAiStage.Pending -> {
                        Text(nativeText("AI translation…"))
                        if (stage.cancelFailed) {
                            Text(
                                nativeText("This action could not be completed. Please try again.")
                            )
                        }
                    }
                    is LayeredAiStage.Blocked -> {
                        Text(stringResource(stage.reason.messageResource()))
                        stage.retryAt?.takeIf(Double::isFinite)?.let {
                            val formatted = remember(it, labels) {
                                DateFormat.getDateTimeInstance(
                                    DateFormat.SHORT,
                                    DateFormat.SHORT,
                                    labels
                                )
                                    .format(Date(it.toLong()))
                            }
                            Text(nativeText("Try again %@", formatted))
                        }
                    }
                    is LayeredAiStage.Complete -> {
                        Text(
                            when (stage.shared?.kind) {
                                "community" -> nativeText("Community")
                                "gemini_ai" -> nativeText("AI translation")
                                else -> stringResource(R.string.reader_ai_private)
                            },
                            style = MaterialTheme.typography.titleSmall
                        )
                        if (stage.shared?.kind != "community") {
                            Text(
                                stringResource(R.string.reader_ai_brand),
                                style = MaterialTheme.typography.labelLarge
                            )
                        }
                        CompositionLocalProvider(
                            LocalLayoutDirection provides if (LocaleFallback.isRTL(panel.locale)) {
                                LayoutDirection.Rtl
                            } else {
                                LayoutDirection.Ltr
                            }
                        ) {
                            Text(stage.text, modifier = Modifier.testTag("reader.ai.privateResult"))
                        }
                        if (stage.shared == null) {
                            Text(
                                stringResource(R.string.reader_ai_private_note),
                                style = MaterialTheme.typography.bodySmall,
                                color = colors.textSecondary
                            )
                        }
                    }
                }
            }
            when (stage) {
                LayeredAiStage.Eligible -> Button(
                    onClick = onGenerate,
                    modifier = Modifier.testTag("reader.ai.generate")
                ) { Text(stringResource(R.string.q1_generate)) }
                is LayeredAiStage.Pending -> TextButton(
                    onClick = onCancel,
                    enabled = !stage.cancelRequested,
                    modifier = Modifier.testTag("reader.ai.cancel")
                ) { Text(nativeText("Cancel")) }
                is LayeredAiStage.Blocked -> if (stage.reason in checkAgainReasons) {
                    TextButton(onClick = { onLocale(panel.locale) }) {
                        Text(nativeText("Try again"))
                    }
                }
                else -> Unit
            }
        }
    }
}

private val checkAgainReasons = setOf(
    "offline", "cancelled", "held", "temporary_failure", "failed",
    "superseded", "quota_exhausted", "AI_GENERATION_RETRY", "AI_RATE_LIMITED",
    "AI_GENERATION_BUSY", "AI_GENERATION_QUOTA_EXCEEDED", "AI_SERVICE_LIMIT",
    "AI_PROVIDER_UNAVAILABLE"
)

private fun String.messageResource() = when (this) {
    "sign_in_required", "UNAUTHENTICATED", "Unauthenticated" -> R.string.native_32735d17694d
    "offline" -> R.string.unified_offline_translation
    "processing_denied" -> R.string.reader_ai_denied
    "source_changed", "source_missing", "superseded", "AI_SOURCE_UNAVAILABLE" ->
        R.string.unified_selected_unavailable
    "quota_exhausted", "AI_GENERATION_QUOTA_EXCEEDED" -> R.string.q1_quota_exhausted
    "cancelled" -> R.string.native_2f5022ad8edc
    else -> R.string.native_ca64b6451ae0
}
