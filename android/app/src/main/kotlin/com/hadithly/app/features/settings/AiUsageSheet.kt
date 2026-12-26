package com.hadithly.app.features.settings

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.currentStateAsState
import com.hadithly.app.R
import com.hadithly.app.core.data.LibrarySyncSession
import com.hadithly.app.core.data.TranslationAllowance
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.session.currentLibrarySession
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.FloatingSheet
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.PrimaryAction
import com.hadithly.app.core.theme.floatingSheetScrollEdge
import com.hadithly.app.core.theme.sheetCloseGlass
import com.hadithly.app.features.activity.ReadingTrendPreview
import java.text.DateFormat
import java.text.NumberFormat
import java.util.Date
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.withTimeoutOrNull

internal sealed interface AiUsageTarget {
    data object Guest : AiUsageTarget
    data class Account(val session: LibrarySyncSession) : AiUsageTarget

    fun matches(owner: LibrarySyncSession?, confirmedGuest: Boolean): Boolean = when (this) {
        Guest -> owner == null && confirmedGuest
        is Account -> session == owner
    }
}

internal data class AiUsageSnapshot(
    val limit: Int,
    val remaining: Int,
    val used: Int?,
    val reserved: Int?,
    val windowMs: Long?,
    val retryAt: Long?,
    val nextCreditAt: Long?
) {
    fun refreshAt(now: Long): Long? =
        listOfNotNull(retryAt, nextCreditAt).filter { it > now }.minOrNull()
    fun displayDate(now: Long): Long? =
        retryAt?.takeIf { remaining == 0 && it > now } ?: nextCreditAt?.takeIf { it > now }
    fun isAvailabilityDate(value: Long): Boolean = remaining == 0 && retryAt == value

    companion object {
        private fun count(value: Double?): Int? = value?.takeIf {
            it.isFinite() && it >= 0 && it <= Int.MAX_VALUE.toDouble() && it % 1.0 == 0.0
        }?.toInt()
        private fun positiveLong(value: Double?): Long? = value?.takeIf {
            it.isFinite() && it > 0 && it < Long.MAX_VALUE.toDouble()
        }?.toLong()

        fun from(value: TranslationAllowance): AiUsageSnapshot? {
            val limit = count(value.limit) ?: return null
            val remaining = count(value.remaining)?.takeIf { it <= limit } ?: return null
            return AiUsageSnapshot(
                limit,
                remaining,
                count(value.used),
                count(value.reserved),
                positiveLong(value.windowMs),
                positiveLong(value.retryAt),
                positiveLong(value.nextCreditAt)
            )
        }

        fun preview(plan: ReadingTrendPreview): AiUsageSnapshot? = when (plan) {
            ReadingTrendPreview.ACCOUNT -> null
            ReadingTrendPreview.FREE -> AiUsageSnapshot(5, 5, 0, 0, 7 * 86_400_000L, null, null)
            ReadingTrendPreview.PLUS -> AiUsageSnapshot(100, 100, 0, 0, 7 * 86_400_000L, null, null)
        }
    }
}

internal sealed interface AiUsageLoad {
    data object Loading : AiUsageLoad
    data object Unavailable : AiUsageLoad
    data object AccountChanged : AiUsageLoad
    data class Loaded(val snapshot: AiUsageSnapshot) : AiUsageLoad
}

/** Only accepts an in-flight value if the entire captured Clerk session still owns it. */
internal suspend fun readScopedAiUsage(
    owner: LibrarySyncSession,
    current: () -> LibrarySyncSession?,
    fetch: suspend (String) -> TranslationAllowance?
): AiUsageLoad {
    if (current() != owner) return AiUsageLoad.AccountChanged
    val snapshot = try {
        withTimeoutOrNull(12_000L) { fetch(owner.subject)?.let(AiUsageSnapshot::from) }
    } catch (cancelled: CancellationException) {
        throw cancelled
    } catch (_: Exception) {
        null
    }
    if (current() != owner) return AiUsageLoad.AccountChanged
    return snapshot?.let(AiUsageLoad::Loaded) ?: AiUsageLoad.Unavailable
}

@Composable
internal fun AiUsageSheet(
    target: AiUsageTarget,
    authReady: Boolean,
    preview: ReadingTrendPreview,
    previewAllowed: Boolean,
    canUpgrade: Boolean,
    fetch: suspend (String) -> TranslationAllowance?,
    onDismiss: () -> Unit,
    onSignIn: () -> Unit,
    onUpgrade: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    val locale = LocalConfiguration.current.locales[0]
    val simulated = if (previewAllowed) AiUsageSnapshot.preview(preview) else null
    val owner = (target as? AiUsageTarget.Account)?.session
    val lifecycle by LocalLifecycleOwner.current.lifecycle.currentStateAsState()
    val active = lifecycle.isAtLeast(Lifecycle.State.RESUMED)
    var revision by remember(target) { mutableIntStateOf(0) }
    var load by remember(target, simulated) { mutableStateOf<AiUsageLoad>(AiUsageLoad.Loading) }
    val fetchCurrent by rememberUpdatedState(fetch)
    LaunchedEffect(owner, authReady, active, revision, simulated) {
        if (owner == null || simulated != null || !active) return@LaunchedEffect
        load = if (!authReady) {
            AiUsageLoad.Unavailable
        } else {
            load = AiUsageLoad.Loading
            readScopedAiUsage(owner, ::currentLibrarySession, fetchCurrent)
        }
    }
    val snapshot = simulated ?: (load as? AiUsageLoad.Loaded)?.snapshot
    LaunchedEffect(snapshot, owner, active) {
        if (!active || owner == null || simulated != null) return@LaunchedEffect
        val at = snapshot?.refreshAt(System.currentTimeMillis()) ?: return@LaunchedEffect
        // One deadline wake only while this account's sheet is active, no background polling.
        while (System.currentTimeMillis() <
            at
        ) {
            delay((at - System.currentTimeMillis()).coerceAtLeast(1))
        }
        if (currentLibrarySession() == owner) revision++
    }

    // A guest prompt needs only a compact card. Account loading and final usage use
    // one fixed detent, so fetching data cannot move the sheet underneath a tap.
    val fraction = when {
        owner == null && simulated == null -> .32f
        simulated != null -> .50f
        else -> .61f
    }
    FloatingSheet(fraction = fraction, onDismiss = onDismiss, fitContent = true) {
            close,
            closeThen
        ->
        Column(
            Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(14.dp)
        ) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text(
                    stringResource(R.string.ai_usage_title),
                    style = ChromeType.title,
                    color = colors.textPrimary,
                    modifier = Modifier.weight(1f).semantics {
                        heading()
                    }
                )
                IconButton(
                    onClick = close,
                    modifier = Modifier.size(44.dp).sheetCloseGlass().testTag("aiUsage.close")
                ) {
                    Icon(Icons.Filled.Close, nativeText("Close"), tint = colors.textPrimary)
                }
            }
            val bodyScroll = rememberScrollState()
            Column(
                Modifier.fillMaxWidth().weight(
                    1f,
                    fill = false
                ).floatingSheetScrollEdge(bodyScroll).verticalScroll(bodyScroll),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                when {
                    owner == null && simulated == null -> Text(
                        stringResource(R.string.ai_usage_guest),
                        style = ChromeType.body,
                        color = colors.textSecondary,
                        modifier = Modifier.testTag("aiUsage.guest")
                    )
                    snapshot != null -> {
                        if (simulated !=
                            null
                        ) {
                            Text(
                                stringResource(R.string.ai_usage_preview),
                                style = ChromeType.caption,
                                color = colors.textSecondary,
                                modifier = Modifier.testTag("aiUsage.preview")
                            )
                        }
                        val format = remember(locale) { NumberFormat.getIntegerInstance(locale) }
                        Text(
                            stringResource(R.string.ai_usage_remaining),
                            style = ChromeType.caption,
                            color = colors.textSecondary
                        )
                        Text(
                            format.format(snapshot.remaining),
                            style = ChromeType.rootHeading,
                            color = colors.textPrimary,
                            modifier = Modifier.testTag("aiUsage.remaining")
                        )
                        LinearProgressIndicator(
                            progress = {
                                if (snapshot.limit >
                                    0
                                ) {
                                    (snapshot.remaining.toFloat() / snapshot.limit).coerceIn(0f, 1f)
                                } else {
                                    0f
                                }
                            },
                            color = colors.interactive,
                            trackColor = colors.divider,
                            modifier = Modifier.fillMaxWidth()
                        )
                        UsageRow(
                            stringResource(R.string.ai_usage_limit),
                            format.format(snapshot.limit),
                            "aiUsage.limit"
                        )
                        UsageRow(
                            stringResource(R.string.ai_usage_used),
                            snapshot.used?.let(format::format) ?: "—",
                            "aiUsage.used"
                        )
                        UsageRow(
                            stringResource(R.string.ai_usage_pending),
                            snapshot.reserved?.let(format::format) ?: "—",
                            "aiUsage.pending"
                        )
                        snapshot.windowMs?.takeIf {
                            it % 86_400_000L == 0L &&
                                it / 86_400_000L in 1..365
                        }?.let {
                            Text(
                                stringResource(
                                    R.string.ai_usage_rolling,
                                    (it / 86_400_000L).toInt()
                                ),
                                color = colors.textSecondary,
                                style = ChromeType.caption
                            )
                        }
                        val next = snapshot.displayDate(System.currentTimeMillis())
                        if (next != null) {
                            HorizontalDivider(color = colors.divider)
                            val date =
                                remember(next, locale) {
                                    DateFormat.getDateTimeInstance(
                                        DateFormat.MEDIUM,
                                        DateFormat.SHORT,
                                        locale
                                    ).format(Date(next))
                                }
                            UsageRow(
                                stringResource(
                                    if (snapshot.isAvailabilityDate(
                                            next
                                        )
                                    ) {
                                        R.string.ai_usage_available_again
                                    } else {
                                        R.string.ai_usage_next_credit
                                    }
                                ),
                                date,
                                "aiUsage.nextCredit"
                            )
                        } else if (simulated == null && snapshot.remaining < snapshot.limit) {
                            Text(
                                stringResource(R.string.ai_usage_time_unknown),
                                color = colors.textSecondary,
                                style = ChromeType.caption
                            )
                        }
                        Text(
                            stringResource(R.string.ai_usage_cached),
                            color = colors.textSecondary,
                            style = ChromeType.caption
                        )
                    }
                    load == AiUsageLoad.Loading -> Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp)
                    ) {
                        CircularProgressIndicator(
                            Modifier.size(22.dp),
                            color = colors.textPrimary,
                            strokeWidth = 2.dp
                        )
                        Text(
                            stringResource(R.string.ai_usage_loading),
                            color = colors.textSecondary
                        )
                    }
                    else -> Text(
                        stringResource(R.string.ai_usage_unavailable),
                        color = colors.textSecondary,
                        style = ChromeType.body,
                        modifier = Modifier.testTag("aiUsage.unavailable")
                    )
                }
            }
            when {
                owner == null && simulated == null -> PrimaryAction(
                    text = stringResource(R.string.ai_usage_sign_in),
                    enabled = true,
                    onClick = {
                        closeThen(onSignIn)
                    },
                    modifier = Modifier.fillMaxWidth().testTag("aiUsage.signIn")
                )
                owner != null && simulated == null && snapshot != null && canUpgrade &&
                    snapshot.limit <= 5 ->
                    PrimaryAction(
                        text = stringResource(R.string.ai_usage_upgrade),
                        enabled = true,
                        onClick = {
                            closeThen {
                                if (currentLibrarySession() ==
                                    owner
                                ) {
                                    onUpgrade()
                                }
                            }
                        },
                        modifier = Modifier.fillMaxWidth().testTag("aiUsage.upgrade")
                    )
                owner != null && simulated == null && load == AiUsageLoad.Unavailable ->
                    PrimaryAction(
                        text = stringResource(R.string.ai_usage_retry),
                        enabled = true,
                        onClick = { if (currentLibrarySession() == owner) revision++ },
                        modifier = Modifier.fillMaxWidth().testTag("aiUsage.retry")
                    )
            }
        }
    }
}

@Composable
private fun UsageRow(label: String, value: String, tag: String) {
    val colors = LocalHadithlyColors.current
    Column(Modifier.fillMaxWidth().testTag(tag), verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Row(
            Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Text(
                label,
                style = ChromeType.body,
                color = colors.textSecondary,
                modifier = Modifier.weight(1f)
            )
            Text(
                value,
                style = ChromeType.tabular,
                color = colors.textPrimary,
                modifier = Modifier.weight(1f),
                textAlign = TextAlign.End
            )
        }
    }
}
