package com.hadithly.app.features.library

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Delete
import androidx.compose.material.icons.filled.Download
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.hadithly.app.core.data.SupportedLanguages
import com.hadithly.app.core.offline.CollectionCoverageSnapshot
import com.hadithly.app.core.offline.CollectionCoverageSplit
import com.hadithly.app.core.offline.LayeredInstallation
import com.hadithly.app.core.offline.OfflineCollectionStatus
import com.hadithly.app.core.offline.OfflineEnqueueResult
import com.hadithly.app.core.offline.OfflineStore
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.FloatingSheet
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.Spacing
import com.hadithly.app.core.theme.floatingSheetScrollEdge
import com.hadithly.app.core.theme.sheetCloseGlass
import com.hadithly.app.features.reader.layeredAiLocales
import com.hadithly.app.features.settings.LegacyLibraryDownloadRow
import java.text.NumberFormat
import java.util.Locale
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

internal data class CollectionCoverageRequest(
    val slug: String,
    val title: String,
    val edition: String,
    val downloads: Boolean = false
)

@Composable
internal fun CollectionCoverageSheet(
    request: CollectionCoverageRequest,
    preferredLanguage: String,
    onDismiss: () -> Unit,
    load: suspend (String) -> CollectionCoverageSnapshot?
) {
    var result by remember(request) { mutableStateOf<CollectionCoverageSnapshot?>(null) }
    var loading by remember(request) { mutableStateOf(true) }
    var retry by remember(request) { mutableIntStateOf(0) }
    LaunchedEffect(request, retry) {
        result = null
        loading = true
        val value = load(request.slug)
        loading = false
        result = value
        if (value != null) {
            delay((value.expiresAt - System.currentTimeMillis()).toLong().coerceAtLeast(0L))
            result = null
        }
    }
    val colors = LocalHadithlyColors.current
    val published = colors.interactive
    val ai = colors.brand
    val missing = colors.divider
    val unknown = colors.textSecondary.copy(alpha = .24f)
    val locale = LocalConfiguration.current.locales[0] ?: Locale.ENGLISH
    val scroll = rememberScrollState()
    FloatingSheet(fraction = .84f, onDismiss = onDismiss) { close, _ ->
        Column(Modifier.fillMaxSize().padding(top = 14.dp, bottom = 16.dp)) {
            Row(
                Modifier.fillMaxWidth().padding(horizontal = 20.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    nativeText("Translation coverage"),
                    modifier = Modifier.weight(1f).semantics {
                        heading()
                    },
                    style = ChromeType.title,
                    color = colors.textPrimary
                )
                IconButton(
                    onClick = {
                        close()
                    },
                    modifier = Modifier.size(
                        44.dp
                    ).sheetCloseGlass().testTag("library.coverage.close")
                ) {
                    Icon(Icons.Filled.Close, nativeText("Close"), tint = colors.textPrimary)
                }
            }
            Column(
                Modifier.fillMaxWidth().weight(1f).floatingSheetScrollEdge(scroll)
                    .verticalScroll(scroll).padding(horizontal = 20.dp),
                verticalArrangement = Arrangement.spacedBy(Spacing.md)
            ) {
                Text(request.title, style = ChromeType.title, color = colors.textPrimary)
                Text(request.edition, style = ChromeType.caption, color = colors.textSecondary)
                val snapshot = result
                if (snapshot != null) {
                    if (snapshot.installedOnly) {
                        Text(
                            nativeText("Installed editions only"),
                            style = ChromeType.caption,
                            color = colors.textSecondary
                        )
                    }
                    Column(verticalArrangement = Arrangement.spacedBy(5.dp)) {
                        Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                            CoverageLegend(nativeText("Published"), published)
                            CoverageLegend(nativeText("AI translation"), ai)
                        }
                        Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                            CoverageLegend(nativeText("Missing"), missing)
                            CoverageLegend(nativeText("Not measured"), unknown)
                        }
                    }
                    Text(
                        nativeText("AI and missing coverage are not measured yet."),
                        style = ChromeType.caption,
                        color = colors.textSecondary
                    )
                    val languages = (
                        snapshot.availableLocales + layeredAiLocales +
                            SupportedLanguages.all.map { it.first } -
                            "ar"
                        ).sortedWith(
                        compareBy<String> {
                            it != preferredLanguage
                        }.thenBy { Locale.forLanguageTag(it).getDisplayName(locale) }
                    )
                    for (language in languages) {
                        val row = snapshot.row(language) ?: continue
                        CoverageRow(row, language, locale, published, ai, missing, unknown)
                    }
                } else if (loading) {
                    Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
                        CircularProgressIndicator()
                    }
                } else {
                    Text(
                        nativeText("Coverage unavailable"),
                        style = ChromeType.body,
                        color = colors.textSecondary
                    )
                    TextButton(onClick = { retry++ }) { Text(nativeText("Try again")) }
                }
            }
        }
    }
}

@Composable
private fun CoverageLegend(label: String, color: Color) {
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        Box(Modifier.size(8.dp).background(color, CircleShape))
        Text(label, color = LocalHadithlyColors.current.textSecondary, style = ChromeType.caption)
    }
}

@Composable
private fun CoverageRow(
    row: CollectionCoverageSplit,
    language: String,
    locale: Locale,
    published: Color,
    ai: Color,
    missing: Color,
    unknown: Color
) {
    val colors = LocalHadithlyColors.current
    val formatter = remember(locale) { NumberFormat.getIntegerInstance(locale) }
    val languageName = Locale.forLanguageTag(language).getDisplayName(locale).ifBlank { language }
    Column(
        Modifier.fillMaxWidth().semantics(mergeDescendants = true) {
        },
        verticalArrangement = Arrangement.spacedBy(6.dp)
    ) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Text(
                languageName,
                modifier = Modifier.weight(1f),
                style = ChromeType.label,
                color = colors.textPrimary
            )
            val prefix = if (row.publishedExact) "" else "≥"
            val count = if (row.published == 0 &&
                !row.publishedExact
            ) {
                "—"
            } else {
                "$prefix${formatter.format(row.published)}/${formatter.format(row.total)}"
            }
            Text(count, style = ChromeType.caption, color = colors.textSecondary)
        }
        Row(Modifier.fillMaxWidth().height(9.dp).clip(CircleShape)) {
            for ((count, color) in listOf(
                row.published to published,
                (row.aiExclusive ?: 0) to ai,
                (row.missing ?: 0) to missing,
                row.unmeasured to unknown
            )) {
                if (count > 0) Box(Modifier.weight(count.toFloat()).height(9.dp).background(color))
            }
        }
    }
}

private sealed interface DownloadRemoval {
    data class Base(val identity: List<String>) : DownloadRemoval
    data class Translation(val slot: LayeredInstallation.InstalledTranslation) : DownloadRemoval
}

@Composable
internal fun CollectionDownloadsSheet(
    request: CollectionCoverageRequest,
    store: OfflineStore,
    isCurrent: () -> Boolean,
    onDismiss: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    val locale = LocalConfiguration.current.locales[0] ?: Locale.ENGLISH
    val resources = LocalResources.current
    val scope = rememberCoroutineScope()
    val revision by store.revision.collectAsStateWithLifecycle()
    val identity = remember(request.slug, revision) { store.libraryDownloadIdentity(request.slug) }
    val slots = remember(request.slug, revision) { store.managedLayeredTranslations(request.slug) }
    val status = remember(request.slug, revision) { store.layeredStatus(request.slug) }
    val busy =
        status is OfflineCollectionStatus.Downloading || status is OfflineCollectionStatus.Queued ||
            status == OfflineCollectionStatus.Verifying
    var snapshot by remember(request) { mutableStateOf<CollectionCoverageSnapshot?>(null) }
    var pending by remember(request) { mutableStateOf<DownloadRemoval?>(null) }
    var loading by remember(request) { mutableStateOf(true) }
    var retry by remember(request) { mutableIntStateOf(0) }
    var notice by remember(request) { mutableStateOf<String?>(null) }
    LaunchedEffect(request, retry) {
        loading = true
        store.updateLayeredInstallStatus(request.slug)
        val found = store.collectionTranslationCoverage(request.slug)
        if (isCurrent()) snapshot = found
        loading = false
        if (found != null) {
            delay((found.expiresAt - System.currentTimeMillis()).toLong().coerceAtLeast(0L))
            snapshot = null
        }
    }
    fun report(result: OfflineEnqueueResult) {
        notice = (result as? OfflineEnqueueResult.Blocked)?.reason?.let { resources.nativeText(it) }
    }
    fun enqueue(language: String?, digest: String?) {
        val base = snapshot ?: return
        if (!isCurrent() || busy || base.installedOnly ||
            base.expiresAt <= System.currentTimeMillis()
        ) {
            return
        }
        report(store.downloadLayered(request.slug, language, base.arabicDigest, digest))
    }
    fun confirm(removal: DownloadRemoval) {
        pending = null
        if (!isCurrent() || busy) return
        scope.launch {
            if (!isCurrent()) return@launch
            when (removal) {
                is DownloadRemoval.Base -> if (store.libraryDownloadIdentity(
                        request.slug
                    ) ==
                    removal.identity
                ) {
                    store.removeLayered(request.slug)
                }
                is DownloadRemoval.Translation -> if (store.managedLayeredTranslations(
                        request.slug
                    ).any {
                        it.layer.access.manifestSHA256 ==
                            removal.slot.layer.access.manifestSHA256
                    }
                ) {
                    store.removeLayered(request.slug, removal.slot)
                }
            }
        }
    }
    val scroll = rememberScrollState()
    val confirmationScroll = rememberScrollState()
    val removal = pending
    FloatingSheet(
        fraction = .84f,
        fitContent = true,
        onDismiss = onDismiss,
        shouldDismiss = {
            if (pending != null) {
                pending = null
                false
            } else {
                true
            }
        }
    ) { close, _ ->
        Column(Modifier.fillMaxWidth().padding(top = 14.dp, bottom = 16.dp)) {
            Row(
                Modifier.fillMaxWidth().padding(horizontal = 20.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    nativeText(if (removal != null) "Delete download" else "Manage downloads"),
                    modifier = Modifier.weight(1f).semantics {
                        heading()
                    },
                    style = ChromeType.title,
                    color = colors.textPrimary
                )
                IconButton(onClick = {
                    if (removal != null) pending = null else close()
                }, modifier = Modifier.size(44.dp).sheetCloseGlass()) {
                    Icon(
                        Icons.Filled.Close,
                        nativeText(if (removal != null) "Cancel" else "Close"),
                        tint = colors.textPrimary
                    )
                }
            }
            if (removal != null) {
                Column(
                    Modifier.fillMaxWidth().weight(1f, fill = false)
                        .verticalScroll(confirmationScroll).padding(horizontal = 20.dp),
                    verticalArrangement = Arrangement.spacedBy(Spacing.md)
                ) {
                    Text(
                        when (removal) {
                            is DownloadRemoval.Base -> nativeText(
                                "Removing Arabic also removes all downloaded translations for this edition."
                            )
                            is DownloadRemoval.Translation ->
                                Locale.forLanguageTag(
                                    removal.slot.layer.manifest.locale
                                ).getDisplayName(locale) +
                                    " · " + removal.slot.layer.manifest.edition.publisher +
                                    " · " + removal.slot.layer.manifest.edition.revision
                        },
                        color = colors.textPrimary,
                        style = ChromeType.body
                    )
                    Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.End) {
                        TextButton(onClick = { pending = null }) {
                            Text(nativeText("Cancel"), color = colors.textPrimary)
                        }
                        TextButton(onClick = { confirm(removal) }) {
                            Text(nativeText("Remove"), color = colors.destructive)
                        }
                    }
                }
            } else {
                Column(
                    Modifier.fillMaxWidth().weight(
                        1f,
                        fill = false
                    ).floatingSheetScrollEdge(scroll).verticalScroll(scroll)
                        .padding(horizontal = 20.dp),
                    verticalArrangement = Arrangement.spacedBy(Spacing.md)
                ) {
                    Text(request.title, style = ChromeType.title, color = colors.textPrimary)
                    Text(request.edition, style = ChromeType.caption, color = colors.textSecondary)
                    if (store.isLayeredCollection(request.slug)) {
                        when (status) {
                            is OfflineCollectionStatus.Downloading,
                            is OfflineCollectionStatus.Queued,
                            OfflineCollectionStatus.Verifying ->
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    CircularProgressIndicator(Modifier.size(22.dp))
                                    TextButton(onClick = {
                                        if (isCurrent()) store.pauseLayered(request.slug)
                                    }) { Text(nativeText("Pause")) }
                                }
                            is OfflineCollectionStatus.Paused -> TextButton(onClick = {
                                if (isCurrent()) report(store.retryLayered(request.slug))
                            }) { Text(nativeText("Resume")) }
                            is OfflineCollectionStatus.Failed -> TextButton(onClick = {
                                if (isCurrent()) report(store.retryLayered(request.slug))
                            }) { Text(nativeText("Retry")) }
                            else -> Unit
                        }
                        DownloadRow(
                            nativeText("Arabic"),
                            request.edition,
                            installed = identity != null,
                            enabled =
                            !busy && (identity != null || snapshot?.installedOnly == false)
                        ) {
                            if (identity !=
                                null
                            ) {
                                pending = DownloadRemoval.Base(identity)
                            } else {
                                enqueue(null, null)
                            }
                        }
                        for (slot in slots) {
                            val manifest = slot.layer.manifest
                            DownloadRow(
                                Locale.forLanguageTag(manifest.locale).getDisplayName(locale),
                                manifest.edition.publisher,
                                installed = true,
                                enabled = !busy
                            ) {
                                pending =
                                    DownloadRemoval.Translation(slot)
                            }
                        }
                        val available = snapshot
                        if (available != null && !available.installedOnly) {
                            val installed = slots.map { it.layer.access.manifestSHA256 }.toSet()
                            for (pack in available.packs.distinctBy { it.manifestSHA256 }
                                .filter {
                                    it.locale != "ar" && it.manifestSHA256 != null &&
                                        it.manifestSHA256 !in installed
                                }
                                .sortedWith(compareBy({ it.locale }, { it.editionId }))) {
                                DownloadRow(
                                    Locale.forLanguageTag(pack.locale).getDisplayName(locale),
                                    pack.publisher,
                                    installed = false,
                                    enabled =
                                    !busy && available.expiresAt > System.currentTimeMillis()
                                ) {
                                    enqueue(pack.locale, pack.manifestSHA256)
                                }
                            }
                        } else if (loading) {
                            CircularProgressIndicator(Modifier.size(24.dp))
                        } else if (available == null) {
                            Text(nativeText("Coverage unavailable"), color = colors.textSecondary)
                            TextButton(onClick = { retry++ }) { Text(nativeText("Try again")) }
                        }
                    } else {
                        LegacyLibraryDownloadRow(request.slug, request.title)
                    }
                    notice?.let {
                        Text(it, color = colors.textSecondary, style = ChromeType.caption)
                    }
                }
            }
        }
    }
}

@Composable
private fun DownloadRow(
    title: String,
    detail: String,
    installed: Boolean,
    enabled: Boolean,
    action: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) {
            Text(title, style = ChromeType.label, color = colors.textPrimary)
            Text(detail, style = ChromeType.caption, color = colors.textSecondary)
            Text(
                nativeText(if (installed) "Downloaded" else "Not downloaded"),
                style = ChromeType.caption,
                color = colors.textSecondary
            )
        }
        IconButton(onClick = action, enabled = enabled, modifier = Modifier.size(44.dp)) {
            Icon(
                if (installed) Icons.Filled.Delete else Icons.Filled.Download,
                listOf(
                    nativeText(if (installed) "Remove" else "Download"),
                    title,
                    detail
                ).joinToString(", "),
                tint = if (!enabled) {
                    colors.textSecondary
                } else if (installed) {
                    colors.destructive
                } else {
                    colors.interactive
                }
            )
        }
    }
}
