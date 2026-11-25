package com.hadithly.app.core.theme

import org.junit.Assert.assertEquals
import org.junit.Test

class ReaderBrightnessTest {
    private class Window(var brightness: Float) : BrightnessWindow {
        override fun read() = brightness
        override fun write(value: Float) { brightness = value }
    }

    @Test fun closesDialogAndReaderWithoutChangingSystemBrightness() {
        val main = Window(-1f)
        val dialog = Window(-1f)
        var system = 0.6f
        val session = ReaderBrightnessSession(main) { system }
        session.resume()
        assertEquals(0.6f, session.value, 0.001f)
        session.attachDialog(dialog)
        session.set(0.25f)
        assertEquals(0.25f, main.brightness, 0.001f)
        assertEquals(0.25f, dialog.brightness, 0.001f)
        session.detachDialog()
        assertEquals(-1f, dialog.brightness, 0.001f)
        assertEquals(0.25f, main.brightness, 0.001f)
        system = 0.8f
        session.finish()
        assertEquals(-1f, main.brightness, 0.001f)
        assertEquals(0.8f, system, 0.001f)
    }

    @Test fun backgroundRestoresAndResumesOnlyWhenSystemIsUnchanged() {
        val main = Window(-1f)
        var system = 0.6f
        val session = ReaderBrightnessSession(main) { system }
        session.resume()
        session.set(0.3f)
        session.suspend()
        assertEquals(-1f, main.brightness, 0.001f)
        session.resume()
        assertEquals(0.3f, main.brightness, 0.001f)
        session.suspend()
        system = 0.8f
        session.resume()
        assertEquals(-1f, main.brightness, 0.001f)
        assertEquals(0.8f, session.value, 0.001f)
    }

    @Test fun externalWindowChangesAreNotOverwrittenOnExit() {
        val main = Window(0.7f)
        val dialog = Window(-1f)
        val session = ReaderBrightnessSession(main) { 0.6f }
        session.resume()
        session.attachDialog(dialog)
        session.set(0.2f)
        main.brightness = 0.4f
        dialog.brightness = 0.5f
        session.finish()
        assertEquals(0.4f, main.brightness, 0.001f)
        assertEquals(0.5f, dialog.brightness, 0.001f)
    }

    @Test fun externalChangesBeforeFirstAdjustmentBecomeTheRestoreValues() {
        val main = Window(-1f)
        val dialog = Window(-1f)
        val session = ReaderBrightnessSession(main) { 0.6f }
        session.resume()
        session.attachDialog(dialog)
        main.brightness = 0.7f
        dialog.brightness = 0.8f
        session.set(0.2f)
        session.finish()
        assertEquals(0.7f, main.brightness, 0.001f)
        assertEquals(0.8f, dialog.brightness, 0.001f)
    }
}
