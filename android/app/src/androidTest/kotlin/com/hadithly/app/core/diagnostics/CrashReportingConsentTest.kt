package com.hadithly.app.core.diagnostics

import android.content.Context
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import java.util.UUID
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class CrashReportingConsentTest {
    @Test fun crashReportsRequireOptInAndRespectStoredChoices() {
        val context = ApplicationProvider.getApplicationContext<Context>()
        val name = "diagnostics-fixture-${UUID.randomUUID()}"
        val prefs = context.getSharedPreferences(name, Context.MODE_PRIVATE)
        try {
            assertFalse(CrashReporting.readConsent(prefs))
            assertTrue(prefs.edit().putString("consent", "true").commit())
            assertFalse(CrashReporting.readConsent(prefs))
            assertTrue(prefs.edit().putBoolean("consent", true).commit())
            assertTrue(CrashReporting.readConsent(prefs))
            assertTrue(prefs.edit().putBoolean("consent", false).commit())
            assertFalse(CrashReporting.readConsent(prefs))
        } finally {
            context.deleteSharedPreferences(name)
        }
    }
}
