package com.hadithly.app

import com.hadithly.app.core.data.EvidenceClientPolicy
import com.hadithly.app.core.data.EvidencePicker
import com.hadithly.app.core.data.EvidencePickerScope
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class EvidenceClientPolicyTest {
    @Test fun fileSelectionIsOneShotAndBoundToItsLaunchingDraft() {
        val picker = EvidencePicker()
        val first = EvidencePickerScope("session-a", "a", "draft-a", "initial", "screen-1")
        val other = EvidencePickerScope("session-b", "b", "draft-b", "initial", "screen-2")
        val returned = first.copy(generation = "screen-3")
        val replacement = first.copy(draftKey = "replacement")
        for (scope in listOf(other, returned, replacement, null)) {
            assertTrue(picker.begin(first, "item-a"))
            assertFalse(picker.begin(other, null))
            assertNull(picker.finish(scope, hasSelection = true))
            assertNull(picker.finish(first, hasSelection = true))
        }
        assertTrue(picker.begin(first, null))
        assertNull(picker.finish(first, hasSelection = false))
        assertTrue(picker.begin(first, "item-a"))
        assertEquals(
            EvidencePicker.Request(first, "item-a"),
            picker.finish(first, hasSelection = true)
        )
        assertNull(picker.finish(first, hasSelection = true))
    }

    @Test fun progressKeepsWholePercentTruncationInEveryLocale() {
        for (tag in listOf("en", "ar", "ru", "kk", "ky", "uz", "tr", "id", "ur", "fr", "es-419", "pt-BR", "sw", "hi", "bn")) {
            val locale = java.util.Locale.forLanguageTag(tag)
            val formatter = java.text.NumberFormat.getPercentInstance(locale).apply { maximumFractionDigits = 0 }
            for ((value, percent) in listOf(0.0 to 0, 0.001 to 0, 0.429 to 42, 0.999 to 99, 1.0 to 100)) {
                assertEquals(formatter.format(percent / 100.0), com.hadithly.app.features.reader.evidenceUploadProgressLabel(value, locale))
            }
        }
    }

    @Test fun fileSizeAndHttpsPreflightBoundaries() {
        assertFalse(EvidenceClientPolicy.acceptsFileSize(0))
        assertTrue(EvidenceClientPolicy.acceptsFileSize(10_000_000))
        assertFalse(EvidenceClientPolicy.acceptsFileSize(10_000_001))
        assertEquals("example.org", EvidenceClientPolicy.httpsURL(" https://example.org/source ")?.host)
        listOf("http://example.org", "https://user:password@example.org", "https:/source").forEach {
            assertNull(EvidenceClientPolicy.httpsURL(it))
        }
    }
}
