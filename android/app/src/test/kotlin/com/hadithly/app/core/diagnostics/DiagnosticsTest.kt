package com.hadithly.app.core.diagnostics

import io.sentry.JsonSerializer
import io.sentry.SentryEvent
import io.sentry.SentryLevel
import io.sentry.SentryOptions
import io.sentry.protocol.Message
import io.sentry.protocol.User
import io.sentry.protocol.SentryException
import io.sentry.protocol.SentryStackFrame
import io.sentry.protocol.SentryStackTrace
import org.junit.Assert.*
import org.junit.Test

class DiagnosticsTest {
    @Test fun actualSdkSerializationRemovesSensitiveDataAndPreservesCodeFrame() {
        val marker = "PRIVATE_TEST_CANARY"
        val event = SentryEvent().apply {
            level = SentryLevel.FATAL
            user = User().apply { id = marker; email = marker }
            message = Message().apply { formatted = marker }
            val fields = "hadith translation notes search readingHistory token accountId"
            fields.split(" ").forEach {
                setExtra(it, "H38_PRIVATE_$it")
            }
            setTag("account", marker)
            contexts["reading"] = mapOf("arabicText" to "نص الاختبار")
            exceptions = listOf(SentryException().apply {
                type = marker; value = marker
                stacktrace = SentryStackTrace(listOf(SentryStackFrame().apply {
                    module = "com.hadithly.app.Reader"; function = "load"; filename = "Reader.kt"; lineno = 42
                    contextLine = marker; vars = mapOf("token" to marker)
                }))
            })
            release = "hadithly@123456abcdef"; environment = "development"
        }
        val safe = CrashReporting.redacted(event)
        val serializer = JsonSerializer(SentryOptions())
        val envelope = io.sentry.SentryEnvelope.from(serializer, safe, null)
        val sink = java.io.ByteArrayOutputStream()
        serializer.serialize(envelope, sink)
        val body = sink.toString("UTF-8")
        assertTrue(body.contains("hadithly@123456abcdef"))
        assertTrue(body.contains("development"))
        assertFalse(body.contains("H38_PRIVATE_"))
        assertFalse(body.contains(marker)); assertFalse(body.contains("نص الاختبار"))
        assertTrue(body.contains("Reader.kt")); assertTrue(body.contains("42"))
        assertEquals(event.release, safe.release); assertEquals("android", safe.getTag("surface"))
        assertNull(safe.user); assertNull(safe.throwable)
    }
}
