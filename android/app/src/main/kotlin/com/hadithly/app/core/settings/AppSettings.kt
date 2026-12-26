package com.hadithly.app.core.settings

import android.content.Context
import android.content.SharedPreferences
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

data class GoalReminderPreferences(
    val enabled: Boolean = true,
    val time: String = "20:00",
    val smart: Boolean = false
) {
    val fallbackMinute: Int
        get() {
            val pieces = time.split(":")
            val hour = pieces.getOrNull(0)?.toIntOrNull()
            val minute = pieces.getOrNull(1)?.toIntOrNull()
            return if (pieces.size == 2 && hour != null && minute != null &&
                hour in 0..23 && minute in 0..59
            ) {
                hour * 60 + minute
            } else {
                20 * 60
            }
        }

    internal companion object {
        const val ENABLED = "notifications.goalReminderEnabled"
        const val TIME = "notifications.goalReminderTime"
        const val SMART = "notifications.goalReminderSmart"

        fun read(prefs: SharedPreferences) = GoalReminderPreferences(
            prefs.getBoolean(ENABLED, true),
            prefs.getString(TIME, "20:00") ?: "20:00",
            prefs.getBoolean(SMART, false)
        )
    }
}

/**
 * Small preference store backing the reader and onboarding. Mirrors the iOS
 * UserDefaults keys so behavior matches feature for feature.
 */
class AppSettings internal constructor(private val prefs: SharedPreferences) {
    constructor(
        context: Context
    ) : this(context.getSharedPreferences("hadithly", Context.MODE_PRIVATE))

    private val _onboardingCompleted = MutableStateFlow(prefs.getBoolean(KEY_ONBOARDED, false))
    val onboardingCompleted: StateFlow<Boolean> = _onboardingCompleted

    private val _onboardingNotificationPromptPending =
        MutableStateFlow(prefs.getBoolean(KEY_NOTIFICATION_PROMPT_PENDING, false))
    val onboardingNotificationPromptPending: StateFlow<Boolean> = _onboardingNotificationPromptPending
    private val _telemetryPromptPending =
        MutableStateFlow(prefs.getBoolean(KEY_TELEMETRY_PENDING, false))
    val telemetryPromptPending: StateFlow<Boolean> = _telemetryPromptPending

    private val _showTabLabels = MutableStateFlow(prefs.getBoolean(KEY_TAB_LABELS, false))
    val showTabLabels: StateFlow<Boolean> = _showTabLabels

    fun setShowTabLabels(enabled: Boolean) {
        if (_showTabLabels.value == enabled) return
        prefs.edit().putBoolean(KEY_TAB_LABELS, enabled).apply()
        _showTabLabels.value = enabled
    }

    private val _hapticsEnabled = MutableStateFlow(AppHaptics.isEnabled(prefs))
    val hapticsEnabled: StateFlow<Boolean> = _hapticsEnabled

    fun setHapticsEnabled(enabled: Boolean) {
        if (_hapticsEnabled.value == enabled) return
        prefs.edit().putBoolean(AppHaptics.KEY, enabled).apply()
        _hapticsEnabled.value = enabled
    }

    private val _goalReminder = MutableStateFlow(GoalReminderPreferences.read(prefs))
    val goalReminder: StateFlow<GoalReminderPreferences> = _goalReminder

    fun setGoalReminder(value: GoalReminderPreferences) {
        prefs.edit()
            .putBoolean(GoalReminderPreferences.ENABLED, value.enabled)
            .putString(GoalReminderPreferences.TIME, value.time)
            .putBoolean(GoalReminderPreferences.SMART, value.smart)
            .apply()
        _goalReminder.value = value
    }

    private val _dailyNotificationEnabled =
        MutableStateFlow(prefs.getBoolean(KEY_DAILY_ENABLED, false))
    val dailyNotificationEnabled: StateFlow<Boolean> = _dailyNotificationEnabled

    private val _dailyNotificationTime =
        MutableStateFlow(prefs.getString(KEY_DAILY_TIME, "08:00") ?: "08:00")
    val dailyNotificationTime: StateFlow<String> = _dailyNotificationTime

    fun setOnboardingCompleted(completed: Boolean) {
        prefs.edit().putBoolean(KEY_ONBOARDED, completed).apply()
        _onboardingCompleted.value = completed
    }

    fun finishOnboarding(promptPending: Boolean = true, telemetryPending: Boolean = false) {
        if (_onboardingCompleted.value) return
        val pending = telemetryPending && !prefs.getBoolean(KEY_TELEMETRY_SEEN, false)
        prefs.edit().putBoolean(KEY_ONBOARDED, true)
            .putBoolean(KEY_NOTIFICATION_PROMPT_PENDING, promptPending)
            .putBoolean(KEY_TELEMETRY_PENDING, pending).commit()
        _onboardingNotificationPromptPending.value = promptPending
        _telemetryPromptPending.value = pending
        _onboardingCompleted.value = true
    }

    /** Consume before displaying, so cancellation or process loss cannot create repeated prompts. */
    @Synchronized fun consumeTelemetryPrompt(): Boolean {
        if (!_telemetryPromptPending.value ||
            prefs.getBoolean(KEY_TELEMETRY_SEEN, false)
        ) {
            return false
        }
        if (!prefs.edit().putBoolean(
                KEY_TELEMETRY_PENDING,
                false
            ).putBoolean(KEY_TELEMETRY_SEEN, true).commit()
        ) {
            return false
        }
        _telemetryPromptPending.value = false
        return true
    }

    fun consumeOnboardingNotificationPrompt(subject: String?) {
        prefs.edit().putBoolean(KEY_NOTIFICATION_PROMPT_PENDING, false)
            .putString(KEY_NOTIFICATION_PROMPT_OWNER, subject ?: GUEST_OWNER).commit()
        _onboardingNotificationPromptPending.value = false
    }

    fun onboardingPromptOwner(): String? = prefs.getString(KEY_NOTIFICATION_PROMPT_OWNER, null)
    fun clearOnboardingPromptOwner() { prefs.edit().remove(KEY_NOTIFICATION_PROMPT_OWNER).commit() }

    fun recordOnboardingNotificationGrant() {
        val owner = onboardingPromptOwner() ?: return
        prefs.edit().putString(KEY_NOTIFICATION_GRANT_OWNER, owner).remove(KEY_NOTIFICATION_PROMPT_OWNER).commit()
    }

    fun claimOnboardingNotificationGrant(subject: String): Boolean {
        val owner = prefs.getString(KEY_NOTIFICATION_GRANT_OWNER, null) ?: return false
        if (owner == GUEST_OWNER) prefs.edit().putString(KEY_NOTIFICATION_GRANT_OWNER, subject).commit()
        return owner == GUEST_OWNER || owner == subject
    }

    fun clearOnboardingNotificationGrant() { prefs.edit().remove(KEY_NOTIFICATION_GRANT_OWNER).commit() }

    fun setDailyNotificationEnabled(enabled: Boolean) {
        prefs.edit().putBoolean(KEY_DAILY_ENABLED, enabled).apply()
        _dailyNotificationEnabled.value = enabled
    }

    fun setDailyNotificationTime(time: String) {
        prefs.edit().putString(KEY_DAILY_TIME, time).apply()
        _dailyNotificationTime.value = time
    }

    private companion object {
        const val KEY_ONBOARDED = "onboarding.completed"
        const val KEY_TELEMETRY_PENDING = "telemetry.onboardingPromptPending.v1"
        const val KEY_TELEMETRY_SEEN = "telemetry.onboardingPromptSeen.v1"
        const val KEY_NOTIFICATION_PROMPT_PENDING = "notifications.onboardingPromptPending"
        const val KEY_NOTIFICATION_PROMPT_OWNER = "notifications.onboardingPromptOwner"
        const val KEY_NOTIFICATION_GRANT_OWNER = "notifications.onboardingGrantOwner"
        const val GUEST_OWNER = "guest"
        const val KEY_TAB_LABELS = "ui.showTabLabels.v1"
        const val KEY_DAILY_ENABLED = "notifications.dailyEnabled"
        const val KEY_DAILY_TIME = "notifications.dailyTime"
    }
}
