package com.hadithly.app

import android.graphics.Bitmap
import androidx.test.platform.app.InstrumentationRegistry
import java.io.File
import java.io.FileInputStream

internal fun captureAcceptance(name: String) {
    require(name.matches(Regex("[a-z0-9-]+")))
    val instrumentation = InstrumentationRegistry.getInstrumentation()
    val image = checkNotNull(instrumentation.uiAutomation.takeScreenshot())
    val destination = File(instrumentation.targetContext.getExternalFilesDir(null), "qa-$name.png")
    destination.outputStream().use { image.compress(Bitmap.CompressFormat.PNG, 100, it) }
    image.recycle()
    instrumentation.uiAutomation.executeShellCommand(
        "cp ${destination.absolutePath} /data/local/tmp/${destination.name}"
    ).use {
        FileInputStream(it.fileDescriptor).use { input -> input.readBytes() }
    }
}
