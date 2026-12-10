package com.hadithly.app

import com.hadithly.app.core.data.LibrarySyncSession
import com.hadithly.app.features.reader.LayeredReaderAccountBinding
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class LayeredReaderAccountBindingTest {
    @Test
    fun reusableSubjectAndSessionDoNotAcceptAnEarlierOpenAfterSwitching() {
        val a = LibrarySyncSession("session-a", "account-a")
        val b = LibrarySyncSession("session-b", "account-b")
        val reader = LayeredReaderAccountBinding(a)
        val firstOpen = reader.current

        assertTrue(reader.isCurrent(firstOpen, a))
        assertFalse(reader.observe(a))
        assertFalse(reader.isCurrent(firstOpen, b))

        assertTrue(reader.observe(b))
        assertTrue(reader.observe(a))
        assertFalse(reader.isCurrent(firstOpen, a))
        assertTrue(reader.isCurrent(reader.current, a))
    }
}
