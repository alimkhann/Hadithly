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
    @Test
    fun automaticExceptionUsesFilteredTransportAndWithdrawalPurgesCache() {
        val args = androidx.test.platform.app.InstrumentationRegistry.getArguments()
        org.junit.Assume.assumeTrue(args.getString("had38Disposable") == "1")
        val context = ApplicationProvider.getApplicationContext<Context>()
        val prefs = context.getSharedPreferences("diagnostics", Context.MODE_PRIVATE)
        org.junit.Assume.assumeTrue(
            com.hadithly.app.BuildConfig.DIAGNOSTICS_DSN.isEmpty() && prefs.all.isEmpty()
        )
        val cache = java.io.File(context.cacheDir, "HadithlyDiagnostics")
        val envelopes = java.util.concurrent.CopyOnWriteArrayList<String>()
        val sink = io.sentry.ITransportFactory { options, _ ->
            object : io.sentry.transport.ITransport {
                override fun send(envelope: io.sentry.SentryEnvelope, hint: io.sentry.Hint) {
                    val bytes = java.io.ByteArrayOutputStream()
                    options.serializer.serialize(envelope, bytes)
                    envelopes.add(bytes.toString("UTF-8"))
                    options.envelopeDiskCache.store(envelope, hint)
                    io.sentry.util.HintUtils.getSentrySdkHint(hint).let {
                        (it as? io.sentry.hints.DiskFlushNotification)?.markFlushed()
                    }
                }

                override fun flush(timeoutMillis: Long) = Unit

                override fun getRateLimiter(): io.sentry.transport.RateLimiter? = null

                override fun close(isRestarting: Boolean) = Unit

                override fun close() = Unit
            }
        }
        val prior = Thread.getDefaultUncaughtExceptionHandler()
        val completed = java.util.concurrent.CountDownLatch(1)
        val downstream = Thread.UncaughtExceptionHandler { _, _ -> completed.countDown() }
        try {
            CrashReporting.initialize(context, sink)
            assertFalse(io.sentry.Sentry.isEnabled())
            CrashReporting.setConsent(true)
            Thread.setDefaultUncaughtExceptionHandler(downstream)
            CrashReporting.initialize(context, sink)
            val handler = Thread.getDefaultUncaughtExceptionHandler()
            assertTrue(handler is io.sentry.UncaughtExceptionHandlerIntegration)
            val fields = "hadith translation notes search readingHistory token accountId"
            fields.split(" ").forEach { io.sentry.Sentry.setExtra(it, "H38_PRIVATE_$it") }
            val worker = Thread({ throw IllegalStateException("H38_PRIVATE_failure") }, "fixture")
            worker.uncaughtExceptionHandler = handler
            Thread.setDefaultUncaughtExceptionHandler(prior)
            worker.start()
            assertTrue(completed.await(8, java.util.concurrent.TimeUnit.SECONDS))
            val body = envelopes.single()
            assertTrue(body.contains("native_crash"))
            assertTrue(body.contains("fatal"))
            assertTrue(body.contains(DIAGNOSTICS_RELEASE))
            assertTrue(body.contains("development"))
            assertFalse(body.contains("H38_PRIVATE_"))
            val queued = cache.walkTopDown().filter { it.extension == "envelope" }.single()
            assertTrue(queued.readText().contains("native_crash"))
            assertFalse(queued.readText().contains("H38_PRIVATE_"))
            CrashReporting.setConsent(false)
            assertFalse(cache.exists())
            CrashReporting.initialize(context, sink)
            assertFalse(io.sentry.Sentry.isEnabled())
            io.sentry.Sentry.captureException(IllegalStateException("withdrawn"))
            assertTrue(envelopes.size == 1)
        } finally {
            CrashReporting.setConsent(false)
            Thread.setDefaultUncaughtExceptionHandler(prior)
            prefs.edit().clear().commit()
        }
    }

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
