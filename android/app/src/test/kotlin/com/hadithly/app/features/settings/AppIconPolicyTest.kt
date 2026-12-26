package com.hadithly.app.features.settings

import android.content.pm.PackageManager
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class AppIconPolicyTest {
    private val defaults = LauncherIcon.entries.associateWith {
        PackageManager.COMPONENT_ENABLED_STATE_DEFAULT
    }

    @Test fun manifestDefaultIsTheOnlyEnabledAlias() {
        assertEquals(LauncherIcon.Default, AppIconPolicy.selected(defaults))
        assertTrue(AppIconPolicy.changes(defaults, LauncherIcon.Default).isEmpty())
        assertEquals(
            LauncherIcon.entries.size,
            LauncherIcon.entries.map {
                it.alias
            }.distinct().size
        )
    }

    @Test fun everySelectionEnablesTargetFirstAndDisablesPrevious() {
        for (target in LauncherIcon.entries) {
            val changes = AppIconPolicy.changes(defaults, target)
            if (target != LauncherIcon.Default) {
                assertEquals(target, changes.keys.first())
                assertEquals(PackageManager.COMPONENT_ENABLED_STATE_ENABLED, changes[target])
                assertEquals(
                    PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                    changes[LauncherIcon.Default]
                )
            }
            val updated = defaults + changes
            assertEquals(target, AppIconPolicy.selected(updated))
            assertTrue(AppIconPolicy.changes(updated, target).isEmpty())
            assertEquals(
                LauncherIcon.Default,
                AppIconPolicy.selected(
                    updated + AppIconPolicy.changes(updated, LauncherIcon.Default)
                )
            )
        }
    }

    @Test fun ambiguousStateNeverReportsSuccessAndNextSelectionRepairsIt() {
        val twoEnabled =
            defaults + (LauncherIcon.Petra to PackageManager.COMPONENT_ENABLED_STATE_ENABLED)
        assertNull(AppIconPolicy.selected(twoEnabled))
        assertEquals(
            LauncherIcon.Petra,
            AppIconPolicy.selected(
                twoEnabled + AppIconPolicy.changes(twoEnabled, LauncherIcon.Petra)
            )
        )
    }
}
