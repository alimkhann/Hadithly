package com.hadithly.app.features.settings

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import com.hadithly.app.R

internal enum class LauncherIcon(val alias: String, val iconResource: Int, val labelResource: Int) {
    Default("LauncherDefault", R.mipmap.ic_launcher, R.string.app_icon_default),
    ErgChebbi("LauncherErgChebbi", R.mipmap.ic_launcher_erg_chebbi, R.string.app_icon_erg_chebbi),
    AlAhsa("LauncherAlAhsa", R.mipmap.ic_launcher_al_ahsa, R.string.app_icon_al_ahsa),
    Petra("LauncherPetra", R.mipmap.ic_launcher_petra, R.string.app_icon_petra),
    Sinai("LauncherSinai", R.mipmap.ic_launcher_sinai, R.string.app_icon_sinai),
    Musandam("LauncherMusandamCoast", R.mipmap.ic_launcher_musandam, R.string.app_icon_musandam)
}

// PackageManager is the source of truth. Never claim a selected icon from an app preference.
internal object AppIconPolicy {
    fun enabled(icon: LauncherIcon, state: Int): Boolean = when (state) {
        PackageManager.COMPONENT_ENABLED_STATE_DEFAULT -> icon == LauncherIcon.Default
        PackageManager.COMPONENT_ENABLED_STATE_ENABLED -> true
        else -> false
    }

    fun selected(states: Map<LauncherIcon, Int>): LauncherIcon? =
        LauncherIcon.entries.filter { icon ->
            states[icon]?.let { enabled(icon, it) } == true
        }.singleOrNull()

    fun changes(states: Map<LauncherIcon, Int>, target: LauncherIcon): Map<LauncherIcon, Int> =
        // Enable the target first for older platforms; an interruption cannot leave zero launchers.
        (listOf(target) + LauncherIcon.entries.filterNot { it == target }).mapNotNull { icon ->
            val desired = icon == target
            if (states[icon]?.let { enabled(icon, it) } == desired) {
                null
            } else {
                icon to if (desired) {
                    PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                } else {
                    PackageManager.COMPONENT_ENABLED_STATE_DISABLED
                }
            }
        }.toMap()
}

internal class LauncherIconController(context: Context) {
    private val packageName = context.packageName
    private val pm = context.packageManager
    private fun component(icon: LauncherIcon) =
        ComponentName(packageName, "com.hadithly.app.${icon.alias}")

    private fun readStates(): Map<LauncherIcon, Int> =
        LauncherIcon.entries.associateWith { pm.getComponentEnabledSetting(component(it)) }

    fun current(): LauncherIcon? = runCatching { AppIconPolicy.selected(readStates()) }.getOrNull()

    fun select(target: LauncherIcon): Boolean = synchronized(lock) {
        val before = runCatching { readStates() }.getOrElse { return@synchronized false }
        val changes = AppIconPolicy.changes(before, target)
        if (changes.isEmpty()) return@synchronized AppIconPolicy.selected(before) == target
        try {
            apply(changes)
            check(AppIconPolicy.selected(readStates()) == target)
            true
        } catch (_: Exception) {
            // Atomic on API 33+. On older systems undo any partial change while preserving
            // at least one usable entry: restore previously enabled aliases before disabling.
            runCatching {
                val actual = readStates()
                val restore = before.filter { (icon, state) -> actual[icon] != state }
                    .entries.sortedByDescending { (icon, state) ->
                        AppIconPolicy.enabled(icon, state)
                    }
                    .associate { it.toPair() }
                apply(restore)
            }
            false
        }
    }

    private fun apply(changes: Map<LauncherIcon, Int>) {
        if (changes.isEmpty()) return
        val flags = PackageManager.DONT_KILL_APP
        if (Build.VERSION.SDK_INT >= 33) {
            pm.setComponentEnabledSettings(
                changes.map { (icon, state) ->
                    PackageManager.ComponentEnabledSetting(component(icon), state, flags)
                }
            )
        } else {
            changes.forEach { (icon, state) ->
                pm.setComponentEnabledSetting(component(icon), state, flags)
            }
        }
    }

    private companion object {
        val lock = Any()
    }
}
