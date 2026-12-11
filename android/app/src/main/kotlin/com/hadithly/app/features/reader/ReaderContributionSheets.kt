package com.hadithly.app.features.reader

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.PersonOutline
import androidx.compose.material.icons.filled.WarningAmber
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.clerk.api.Clerk
import com.hadithly.app.R
import com.hadithly.app.core.data.ReaderHadith
import com.hadithly.app.core.data.ReaderTranslation
import com.hadithly.app.core.data.SupportedLanguages
import com.hadithly.app.core.data.TranslationSubmissionResult
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.preferences.runtimeNoticeText
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.Spacing
import kotlinx.coroutines.launch

@Composable
fun TranslationReportSheet(
    referenceDisplay: String,
    sendReport: suspend (String) -> Unit,
    onDone: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    val scope = rememberCoroutineScope()
    val account = Clerk.userFlow.collectAsStateWithLifecycle().value?.id
    val initialAccount = remember { account }
    LaunchedEffect(account) { if (account != initialAccount) onDone() }
    var reason by remember { mutableStateOf("") }
    var submitting by remember { mutableStateOf(false) }
    var submitted by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }

    Column(
        verticalArrangement = Arrangement.spacedBy(Spacing.lg),
        modifier = Modifier.fillMaxWidth().padding(Spacing.xl)
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.fillMaxWidth()) {
            Text(
                nativeText("Report translation"),
                style = ChromeType.title,
                fontWeight = FontWeight.Bold,
                color = colors.textPrimary,
                modifier = Modifier.weight(1f)
            )
            TextButton(onClick = onDone) {
                Text(nativeText(if (submitted) "Done" else "Cancel"), color = colors.interactive)
            }
        }
        if (submitted) {
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(Spacing.md),
                modifier = Modifier.fillMaxWidth().padding(
                    vertical = Spacing.xxl
                ).testTag("report.confirmation")
            ) {
                Icon(Icons.Filled.CheckCircle, null, tint = colors.interactive)
                Text(
                    nativeText("Report sent privately"),
                    style = ChromeType.section,
                    color = colors.textPrimary
                )
                Text(
                    stringResource(R.string.e3_report_saved_detail),
                    style = ChromeType.caption,
                    color = colors.textSecondary
                )
            }
        } else {
            Text(referenceDisplay, style = ChromeType.caption, color = colors.textSecondary)
            Text(
                nativeText(
                    "Describe a meaning, wording, or attribution concern. Reports are private and are not votes or ratings."
                ),
                style = ChromeType.caption,
                color = colors.textSecondary
            )
            OutlinedTextField(
                value = reason,
                onValueChange = { reason = it },
                placeholder = { Text(nativeText("Private reason"), color = colors.textSecondary) },
                colors = editorColors(),
                modifier = Modifier.fillMaxWidth().height(130.dp).testTag("report.editor")
            )
            error?.let {
                if (it.contains("V2_TRANSLATION_REPORT_SIGN_IN")) {
                    Text(
                        nativeText("Sign in"),
                        style = ChromeType.caption,
                        color = colors.textSecondary,
                        modifier = Modifier.testTag("report.signIn")
                    )
                } else {
                    Text(
                        runtimeNoticeText(it),
                        style = ChromeType.caption,
                        color = colors.textSecondary
                    )
                }
            }
            Button(
                enabled = !submitting && reason.isNotBlank(),
                onClick = {
                    val trimmed = reason.trim()
                    if (trimmed.isEmpty()) return@Button
                    submitting = true
                    error = null
                    scope.launch {
                        runCatching { sendReport(trimmed) }
                            .onSuccess { submitted = true }
                            .onFailure { error = it.message ?: it.toString() }
                        submitting = false
                    }
                },
                // Round 8: reader-palette button colors (matches the
                // submission sheet) in all four palettes — never the global
                // MaterialTheme defaults.
                colors = ButtonDefaults.buttonColors(
                    containerColor = colors.interactive,
                    contentColor = Color.Black,
                    disabledContainerColor = colors.surfaceElevated,
                    disabledContentColor = colors.textSecondary
                ),
                shape = ChromeShapes.control,
                modifier = Modifier.fillMaxWidth().testTag("report.submit")
            ) {
                Text(
                    nativeText(if (submitting) "Sending…" else "Send private report"),
                    fontWeight = FontWeight.SemiBold
                )
            }
        }
    }
}

@Composable
private fun editorColors() = with(LocalHadithlyColors.current) {
    OutlinedTextFieldDefaults.colors(
        focusedBorderColor = accent,
        unfocusedBorderColor = surfaceElevated,
        focusedTextColor = textPrimary,
        unfocusedTextColor = textPrimary,
        cursorColor = accent,
        focusedContainerColor = surface,
        unfocusedContainerColor = surface,
    )
}
