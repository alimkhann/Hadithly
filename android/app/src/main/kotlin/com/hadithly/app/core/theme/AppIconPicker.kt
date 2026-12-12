package com.hadithly.app.core.theme

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.annotation.RequiresApi
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.core.graphics.drawable.toBitmap
import com.hadithly.app.R
import com.hadithly.app.core.preferences.nativeText
import kotlin.math.abs
import kotlinx.coroutines.launch

private val WadiScene.launcherIcon: Int
    get() = when (this) {
        WadiScene.WADI_RUM -> R.mipmap.ic_launcher
        WadiScene.ERG_CHEBBI -> R.mipmap.ic_launcher_erg_chebbi
        WadiScene.AL_AHSA -> R.mipmap.ic_launcher_al_ahsa
        WadiScene.PETRA -> R.mipmap.ic_launcher_petra
        WadiScene.SINAI -> R.mipmap.ic_launcher_sinai
        WadiScene.MUSANDAM -> R.mipmap.ic_launcher_musandam
    }

private fun Context.launcherAlias(scene: WadiScene) =
    ComponentName(packageName, "com.hadithly.app.launcher.${scene.name}")

@RequiresApi(33)
private fun Context.currentIcon(): WadiScene? {
    val intent = Intent(Intent.ACTION_MAIN)
        .addCategory(Intent.CATEGORY_LAUNCHER)
        .setPackage(packageName)
    val flags = PackageManager.ResolveInfoFlags.of(0)
    val matches = packageManager.queryIntentActivities(intent, flags)
    val resolved = matches.singleOrNull()?.activityInfo?.name
    return WadiScene.entries.firstOrNull { launcherAlias(it).className == resolved }
}

@RequiresApi(33)
private fun Context.switchIcon(scene: WadiScene) {
    val changes = WadiScene.entries.map { option ->
        PackageManager.ComponentEnabledSetting(
            launcherAlias(option),
            if (scene == option) {
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED
            } else {
                PackageManager.COMPONENT_ENABLED_STATE_DISABLED
            },
            PackageManager.DONT_KILL_APP
        )
    }
    packageManager.setComponentEnabledSettings(changes)
}

@Composable
internal fun AppIconPickerRow() {
    if (Build.VERSION.SDK_INT < 33) return
    val context = LocalContext.current
    val colors = LocalHadithlyColors.current
    var installed by remember(context) { mutableStateOf(context.currentIcon()) }
    val current = installed ?: return
    var open by rememberSaveable { mutableStateOf(false) }
    Row(
        Modifier.fillMaxWidth().wadiGlass().clickable(role = Role.Button) { open = true }
            .padding(Spacing.lg).testTag("settings.appearance.icon"),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Spacing.md)
    ) {
        LauncherArt(current, Modifier.size(44.dp))
        Text(
            nativeText("App icon"),
            Modifier.weight(1f),
            color = colors.textPrimary,
            style = ChromeType.body
        )
        Text(current.title, color = colors.textSecondary, style = ChromeType.label)
    }
    if (open) {
        LauncherPicker(current, onDismiss = { open = false }) { candidate ->
            val result = runCatching {
                context.switchIcon(candidate)
                context.currentIcon()
            }.getOrNull()
            if (result != null) installed = result
            if (result == candidate) open = false
            result == candidate
        }
    }
}

@Composable
private fun LauncherArt(scene: WadiScene, modifier: Modifier) {
    val context = LocalContext.current
    val image = remember(context, scene) {
        requireNotNull(context.getDrawable(scene.launcherIcon)).toBitmap(320, 320).asImageBitmap()
    }
    Image(image, contentDescription = null, modifier = modifier)
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun LauncherPicker(
    current: WadiScene,
    onDismiss: () -> Unit,
    apply: (WadiScene) -> Boolean
) {
    val pager = rememberPagerState(initialPage = current.ordinal) { WadiScene.entries.size }
    val candidate = WadiScene.entries[pager.currentPage]
    val colors = LocalHadithlyColors.current
    val motion = rememberMotionAllowed()
    val scope = rememberCoroutineScope()
    var failed by remember(candidate) { mutableStateOf(false) }
    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = colors.surface
    ) {
        Column(
            Modifier.verticalScroll(rememberScrollState()).padding(bottom = Spacing.xl),
            verticalArrangement = Arrangement.spacedBy(Spacing.lg),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Text(nativeText("App icon"), style = ChromeType.section, color = colors.textPrimary)
            BoxWithConstraints(
                Modifier.fillMaxWidth().height(184.dp),
                contentAlignment = Alignment.Center
            ) {
                val width = minOf(150.dp, maxWidth * .40f)
                HorizontalPager(
                    pager,
                    contentPadding = PaddingValues(horizontal = (maxWidth - width) / 2),
                    pageSpacing = Spacing.xl,
                    modifier = Modifier.fillMaxWidth()
                ) { page ->
                    val scene = WadiScene.entries[page]
                    LauncherArt(
                        scene,
                        Modifier.size(width)
                            .graphicsLayer {
                                val distance = abs(
                                    page - pager.currentPage - pager.currentPageOffsetFraction
                                ).coerceAtMost(1f)
                                scaleX = if (motion) 1f - .26f * distance else 1f
                                scaleY = scaleX
                                alpha = 1f - .44f * distance
                            }
                            .semantics { contentDescription = scene.title }
                            .selectable(scene == candidate, role = Role.RadioButton) {
                                scope.launch {
                                    if (motion) {
                                        pager.animateScrollToPage(page)
                                    } else {
                                        pager.scrollToPage(page)
                                    }
                                }
                            }.testTag("settings.appearance.icon.${scene.name}")
                    )
                }
            }
            Text(candidate.title, style = ChromeType.title, color = colors.textPrimary)
            Row(horizontalArrangement = Arrangement.spacedBy(Spacing.sm)) {
                WadiScene.entries.forEach { scene ->
                    val selected = scene == candidate
                    Box(
                        Modifier.width(if (selected) 15.dp else 6.dp).height(6.dp)
                            .background(
                                colors.textPrimary.copy(alpha = if (selected) 1f else .3f),
                                ChromeShapes.pill
                            )
                    )
                }
            }
            if (failed) {
                Text(
                    nativeText("Couldn’t change the app icon"),
                    color = MaterialTheme.colorScheme.error
                )
            }
            Button(
                onClick = { failed = !apply(candidate) },
                enabled = candidate != current && !pager.isScrollInProgress,
                modifier = Modifier.padding(
                    horizontal = Spacing.xl
                ).fillMaxWidth().testTag("settings.appearance.icon.apply")
            ) {
                Text(nativeText(if (candidate == current) "Current icon" else "Apply"))
            }
        }
    }
}
