package com.hadithly.app.core.widgets

import kotlinx.serialization.Serializable

@Serializable
internal enum class ReadingWidgetAppearance {
    System,
    Gold,
    Teal,
    WadiRum,
    ErgChebbi,
    AlAhsa,
    Petra,
    Sinai,
    Musandam;

    val premium: Boolean get() = this != System
}

@Serializable
internal data class ScopedReadingWidgetAppearance(
    val scope: String,
    val appearance: ReadingWidgetAppearance,
    val entitlementExpiresAt: Long? = null
)

/** Premium appearance is decorative only; an unverified/changed session is always neutral. */
internal fun effectiveReadingWidgetAppearance(
    saved: ScopedReadingWidgetAppearance?,
    entitledScope: String?,
    now: Long = System.currentTimeMillis()
): ReadingWidgetAppearance = saved?.appearance?.takeIf {
    entitledScope != null && saved.scope == entitledScope &&
        saved.entitlementExpiresAt?.let { it > now } == true
}
    ?: ReadingWidgetAppearance.System
