package com.hadithly.app.features.settings

import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone

enum class SettingsDestination(
    val id: String,
    val title: String,
    val subtitle: String,
) {
    PROFILE("profile", "Profile", "Picture, name, username"),
    APPEARANCE("appearance", "Appearance", "System, Light, Paper, Dark"),
    APP_LANGUAGE("appLanguage", "App language", "Interface language"),
    HADITH_TRANSLATION("hadithTranslation", "Hadith translation", "Translation language"),
    READING_AND_TYPE("readingAndType", "Reading & type", "Direction, visibility, Arabic type"),
    OFFLINE_STORAGE("offlineStorage", "Offline storage", "Collections, updates, usage"),
    NOTIFICATIONS("notifications", "Notifications", "Daily hadith reminder"),
    SUBSCRIPTION("subscription", "Subscription", "Free or Pro"),
    PRIVACY_AND_DATA("privacyAndData", "Privacy & data", "Export, policies, deletion"),
    HELP_AND_SUPPORT("helpAndSupport", "Help & support", "Contact, FAQ, share"),
    ABOUT_AND_LEGAL("aboutAndLegal", "About & legal", "Version, licenses, terms"),
    ;

    val testTag: String get() = "settings.row.$id"
}

object SettingsLinks {
    const val PRIVACY = "https://hadithly.app/privacy"
    const val TERMS = "https://hadithly.app/terms"
    const val SUPPORT = "https://hadithly.app/support"
    const val DELETE_ACCOUNT_INFO = "https://hadithly.app/delete-account"
    const val PLAY_SUBSCRIPTIONS = "https://play.google.com/store/account/subscriptions"
    const val SUPPORT_EMAIL = "support@hadithly.app"
    const val SHARE_URL = "https://hadithly.app"
}

object SettingsDeletionCopy {
    const val TITLE = "Delete account permanently?"
    const val MESSAGE =
        "This removes your synced bookmarks, favorites, notes, reading " +
            "progress, submissions, and sign-in. It cannot be undone."
    const val SUBSCRIPTION_WARNING =
        "Your Play Store subscription is separate: deleting your Hadithly " +
            "account does not cancel it. Manage or cancel it in your Google " +
            "Play subscriptions first if you do not want to keep paying."
}

object SettingsExport {
    fun fileName(date: Date = Date()): String {
        val formatter = SimpleDateFormat("yyyy-MM-dd", Locale.US).apply {
            timeZone = TimeZone.getTimeZone("UTC")
        }
        return "hadithly-export-${formatter.format(date)}.json"
    }

    suspend fun removeFailedDocument(resolver: android.content.ContentResolver, uri: android.net.Uri): Boolean =
        kotlinx.coroutines.withContext(kotlinx.coroutines.NonCancellable + kotlinx.coroutines.Dispatchers.IO) {
            try {
                if (android.provider.DocumentsContract.deleteDocument(resolver, uri)) return@withContext true
            } catch (_: Exception) { }
            try { resolver.delete(uri, null, null) > 0 } catch (_: Exception) { false }
        }

    val forbiddenFragments = listOf("pushTokens", "adminAuditLog", "revenueCatAppUserId")
}

object SettingsSubscription {
    fun displayName(tier: String?): String = when (tier) {
        "pro" -> "Hadithly Pro"
        "trial" -> "Pro trial"
        else -> "Free"
    }


}
