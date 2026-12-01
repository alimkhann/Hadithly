package com.hadithly.app.core.theme

internal enum class NativeLaunchStudy {
    QUIET_FOLD,
    CONTOUR_POOL,
    SPLIT_LIGHT,
}

internal class NativeLaunchStudyGate {
    private var claimed = false

    // Main thread only. An ineligible initial entry still consumes the process opportunity.
    fun take(eligible: Boolean, choose: () -> NativeLaunchStudy): NativeLaunchStudy? {
        if (claimed) return null
        claimed = true
        return if (eligible) choose() else null
    }
}

internal object ProcessLaunchStudy {
    private val gate = NativeLaunchStudyGate()

    fun take(eligible: Boolean): NativeLaunchStudy? =
        gate.take(eligible) { NativeLaunchStudy.entries.random() }
}
