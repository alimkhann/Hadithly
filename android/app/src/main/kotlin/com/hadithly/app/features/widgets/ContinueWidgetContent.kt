package com.hadithly.app.features.widgets

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import com.hadithly.app.HadithlyApplication
import com.hadithly.app.core.data.ReaderHadith
import com.hadithly.app.core.offline.LayeredReaderSession
import com.hadithly.app.core.offline.LayeredReadingTranslation
import com.hadithly.app.core.preferences.ReaderPreferences
import com.hadithly.app.core.preferences.UnifiedReadingProfile
import com.hadithly.app.core.session.currentLibrarySession
import com.hadithly.app.core.widgets.ContinueWidgetExcerpt
import com.hadithly.app.core.widgets.ContinueWidgetSnapshot
import com.hadithly.app.core.widgets.WidgetSnapshotStore
import com.hadithly.app.core.widgets.boundedWidgetExcerpt
import com.hadithly.app.core.widgets.continueDisplayKey
import com.hadithly.app.core.widgets.continueWidgetKey
import com.hadithly.app.features.activity.currentReadingWidgetScope
import com.hadithly.app.features.library.libraryWorkIdentity
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

internal const val CONTINUE_EXCERPT_EXPIRY = "com.hadithly.app.widget.CONTINUE_EXCERPT_EXPIRY"

internal fun scheduleContinueExcerptExpiry(context: Context, deadline: Long?) {
    val alarm = context.getSystemService(AlarmManager::class.java) ?: return
    val pending = PendingIntent.getBroadcast(
        context,
        286,
        Intent(
            context,
            ReadingWidgetRolloverReceiver::class.java
        ).setAction(CONTINUE_EXCERPT_EXPIRY),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
    )
    if (deadline == null || deadline <= System.currentTimeMillis()) {
        alarm.cancel(pending)
    } else {
        alarm.setAndAllowWhileIdle(AlarmManager.RTC, deadline, pending)
    }
}

internal fun visibleContinueExcerpt(
    app: HadithlyApplication,
    snapshot: ContinueWidgetSnapshot?,
    excerpt: ContinueWidgetExcerpt?
): ContinueWidgetExcerpt? {
    val value = excerpt ?: return null
    val scope = currentReadingWidgetScope(app)
    val profile = app.preferences.readingProfile(
        libraryWorkIdentity(value.referenceCollectionSlug),
        currentLibrarySession()?.subject
    ).forReference(value.referenceCollectionSlug)
    if (!value.matches(
            snapshot,
            scope,
            continueDisplayKey(app.preferences.preferences.value, profile),
            System.currentTimeMillis()
        )
    ) {
        return null
    }
    return value.takeIf {
        runCatching {
            app.offline.allowsContinueWidgetExcerpt(
                it.baseDigest,
                it.translationDigest,
                it.expiresAt
            )
        }.getOrDefault(false)
    }
}

/** Same verified publisher/AI capture shape for actual Reader and installed preview hydration. */
internal fun makeContinueExcerpt(
    scope: String,
    positionKey: String,
    row: ReaderHadith,
    session: LayeredReaderSession,
    prefs: ReaderPreferences,
    profile: UnifiedReadingProfile,
    locale: String,
    publisher: LayeredReadingTranslation.Available?,
    sharedAiText: String? = null,
    sharedAiUntil: Double? = null,
    resumeCollection: String = row.collectionSlug
): ContinueWidgetExcerpt? {
    if (profile.comparison != null || locale != (profile.language ?: prefs.translationLocale) ||
        !session.isCurrentAccount()
    ) {
        return null
    }
    val now = System.currentTimeMillis()
    if (row.provider != "layered" || row.collectionSlug != session.referenceCollectionId ||
        row.layeredArabicEdition != session.referenceEdition ||
        !session.stillAllows(session.referenceDigest, session.deadline)
    ) {
        return null
    }
    val showArabic = locale == "ar" || (profile.arabicVisible ?: prefs.arabicVisible)
    val showTranslation = locale != "ar" && (profile.translationVisible ?: prefs.translationVisible)
    val exactPublisher = publisher?.takeIf {
        showTranslation && it.option.locale == locale &&
            session.stillAllows(it.option.manifestDigest, it.expiresAt)
    }
    val ai = showTranslation && exactPublisher == null && !sharedAiText.isNullOrBlank() &&
        sharedAiUntil?.let { it.isFinite() && it > now } == true
    val arabic = boundedWidgetExcerpt(row.arabicText.takeIf { showArabic })
    val translation =
        boundedWidgetExcerpt(exactPublisher?.text?.translation ?: sharedAiText.takeIf { ai })
    if (arabic == null && translation == null) return null
    val expiry = minOf(
        session.deadline,
        exactPublisher?.expiresAt ?: Double.MAX_VALUE,
        if (ai) sharedAiUntil ?: 0.0 else Double.MAX_VALUE
    )
    if (!expiry.isFinite() || expiry <= now || expiry >= Long.MAX_VALUE.toDouble()) return null
    val grade = row.authenticity.normalizedGrade?.takeIf {
        row.authenticity.claimScope == "hadith" &&
            com.hadithly.app.features.reader.ReaderGrade.from(it) !=
            com.hadithly.app.features.reader.ReaderGrade.OTHER
    }
    return ContinueWidgetExcerpt(
        scope, positionKey, resumeCollection, row.collectionSlug,
        continueDisplayKey(
            prefs,
            profile
        ),
        locale,
        arabic, translation, ai, grade, row.authenticity.displayLabel.takeIf { grade != null },
        session.referenceDigest, exactPublisher?.option?.manifestDigest, expiry.toLong()
    )
}

internal suspend fun HadithlyApplication.publishContinueExcerpt(excerpt: ContinueWidgetExcerpt) {
    if (excerpt.scope != currentReadingWidgetScope(this)) return
    val store = WidgetSnapshotStore(this)
    val previous = store.continueExcerpt()
    if (previous?.scope == excerpt.scope && previous.capturedAt > excerpt.capturedAt) return
    if (previous?.copy(capturedAt = excerpt.capturedAt) == excerpt) return
    if (store.saveContinueExcerpt(excerpt)) {
        scheduleContinueExcerptExpiry(this, excerpt.expiresAt)
        refreshContinueWidgets(this)
    }
}

/** Gallery-only opportunistic fill from an installed, admitted exact page.
 * No backend reads or AI generation, no reader tracking or position mutations. */
internal suspend fun HadithlyApplication.hydrateInstalledContinueExcerpt() {
    val store = WidgetSnapshotStore(this)
    val snapshot = store.continueReading() ?: return
    if (visibleContinueExcerpt(this, snapshot, store.continueExcerpt()) != null) return
    val scope = currentReadingWidgetScope(this) ?: return
    if (snapshot.scope != scope || snapshot.positionKey == null ||
        snapshot.collectionSlug == null ||
        snapshot.unavailable
    ) {
        return
    }
    val entry = library.continueReading?.position?.takeIf {
        it.continueWidgetKey() ==
            snapshot.positionKey
    }
    val guest = guestContinueWidgetTarget(guestContinue.entry.value)?.guestPosition?.takeIf {
        it.continueWidgetKey() ==
            snapshot.positionKey
    }
    if ((entry == null) == (guest == null)) return
    val prefs = preferences.preferences.value
    val rawProfile = preferences.readingProfile(
        libraryWorkIdentity(snapshot.collectionSlug),
        currentLibrarySession()?.subject
    )
    val initialReference = rawProfile.referenceEdition ?: snapshot.collectionSlug
    val profile = rawProfile.forReference(initialReference)
    if (profile.comparison != null) return
    val locale = profile.language ?: prefs.translationLocale
    val excerpt = try {
        withContext(Dispatchers.IO) {
            val local =
                offline.installedContinuePreview(
                    entry,
                    guest,
                    locale,
                    profile.preferredFor(locale)?.manifestDigest,
                    initialReference
                )
                    ?: return@withContext null
            val actualProfile = rawProfile.forReference(local.row.collectionSlug)
            val publisher = if (locale != "ar" &&
                (actualProfile.translationVisible ?: prefs.translationVisible)
            ) {
                local.session.readingTranslation(
                    local.row,
                    locale,
                    expected = actualProfile.preferredFor(locale)?.manifestDigest,
                    networkAvailable = false
                ) as? LayeredReadingTranslation.Available
            } else {
                null
            }
            makeContinueExcerpt(
                scope,
                snapshot.positionKey,
                local.row,
                local.session,
                prefs,
                actualProfile,
                locale,
                publisher,
                resumeCollection = snapshot.collectionSlug
            )
        }
    } catch (
        cancelled: CancellationException
    ) {
        throw cancelled
    } catch (_: Exception) {
        null
    } ?: return
    if (store.continueReading()?.positionKey != snapshot.positionKey ||
        scope != currentReadingWidgetScope(this)
    ) {
        return
    }
    if (visibleContinueExcerpt(this, snapshot, store.continueExcerpt()) != null) return
    if (visibleContinueExcerpt(this, snapshot, excerpt) != null) publishContinueExcerpt(excerpt)
}
