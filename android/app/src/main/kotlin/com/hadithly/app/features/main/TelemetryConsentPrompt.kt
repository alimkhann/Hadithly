package com.hadithly.app.features.main

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.BarChart
import androidx.compose.material.icons.filled.BugReport
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import com.hadithly.app.R
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.paletteSwitchColors

internal fun shouldOfferTelemetryConsent(
    pending: Boolean,
    genuineHome: Boolean,
    otherPrompt: Boolean,
    usageExplicit: Boolean,
    crashExplicit: Boolean
): Boolean = pending && genuineHome && !otherPrompt && !usageExplicit && !crashExplicit

/** The switch defaults are suggestions, not stored consent. Only the explicit buttons write a choice. */
@Composable
internal fun TelemetryConsentPrompt(
    onShare: (Boolean, Boolean) -> Unit,
    onDontShare: () -> Unit,
    onDismiss: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    var usage by rememberSaveable { mutableStateOf(true) }
    var crashes by rememberSaveable { mutableStateOf(true) }
    Dialog(
        onDismissRequest = onDismiss,
        properties = DialogProperties(usePlatformDefaultWidth = false)
    ) {
        Surface(
            shape = ChromeShapes.panel,
            color = colors.surface,
            modifier = Modifier.fillMaxWidth().padding(
                horizontal = 12.dp,
                vertical = 16.dp
            ).testTag("telemetry.prompt")
        ) {
            Column(
                Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(24.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(18.dp)
            ) {
                Box(
                    Modifier.size(
                        88.dp
                    ).background(colors.textPrimary.copy(alpha = .07f), CircleShape),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        Icons.Filled.BarChart,
                        null,
                        modifier = Modifier.size(36.dp),
                        tint = colors.textPrimary
                    )
                }
                Text(
                    stringResource(R.string.telemetry_help_title),
                    style = ChromeType.rootHeading.copy(
                        fontSize = 34.sp,
                        lineHeight = 39.sp,
                        fontWeight = FontWeight.Bold
                    ),
                    color = colors.textPrimary,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.semantics { heading() }
                )
                Text(
                    stringResource(R.string.telemetry_help_detail),
                    style = ChromeType.body,
                    color = colors.textSecondary,
                    textAlign = TextAlign.Center
                )
                Surface(
                    shape = ChromeShapes.panel,
                    color = colors.textPrimary.copy(alpha = .055f)
                ) {
                    Column(Modifier.padding(horizontal = 16.dp, vertical = 6.dp)) {
                        ConsentOption(
                            stringResource(R.string.telemetry_usage),
                            Icons.Filled.BarChart,
                            usage,
                            "telemetry.usage"
                        ) {
                            usage =
                                it
                        }
                        HorizontalDivider(color = colors.textPrimary.copy(alpha = .08f))
                        ConsentOption(
                            stringResource(R.string.telemetry_crashes),
                            Icons.Filled.BugReport,
                            crashes,
                            "telemetry.crashes"
                        ) {
                            crashes =
                                it
                        }
                    }
                }
                Text(
                    stringResource(R.string.onboarding_choose_language_subtitle),
                    style = ChromeType.caption,
                    color = colors.textSecondary,
                    textAlign = TextAlign.Center
                )
                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    Button(
                        onClick = {
                            onShare(usage, crashes)
                        },
                        modifier = Modifier.weight(
                            1f
                        ).heightIn(min = 52.dp).testTag("telemetry.share"),
                        shape = ChromeShapes.pill,
                        colors = ButtonDefaults.buttonColors(
                            containerColor = colors.textPrimary,
                            contentColor = colors.background
                        )
                    ) {
                        Text(stringResource(R.string.telemetry_share), textAlign = TextAlign.Center)
                    }
                    Button(
                        onClick = onDontShare,
                        modifier = Modifier.weight(
                            1f
                        ).heightIn(min = 52.dp).testTag("telemetry.dontShare"),
                        shape = ChromeShapes.pill,
                        colors = ButtonDefaults.buttonColors(
                            containerColor = colors.textPrimary.copy(alpha = .10f),
                            contentColor = colors.textPrimary
                        )
                    ) {
                        Text(
                            stringResource(R.string.telemetry_dont_share),
                            textAlign = TextAlign.Center
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun ConsentOption(
    title: String,
    icon: ImageVector,
    enabled: Boolean,
    tag: String,
    onChange: (Boolean) -> Unit
) {
    val colors = LocalHadithlyColors.current
    Row(
        Modifier.fillMaxWidth().heightIn(
            min = 58.dp
        ).toggleable(enabled, role = Role.Switch, onValueChange = onChange).testTag(tag),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Icon(icon, null, modifier = Modifier.size(22.dp), tint = colors.textPrimary)
        Text(
            title,
            style = ChromeType.body,
            color = colors.textPrimary,
            modifier = Modifier.weight(1f)
        )
        Switch(checked = enabled, onCheckedChange = null, colors = paletteSwitchColors())
    }
}
