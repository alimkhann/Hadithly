package com.hadithly.app.features.activity

import android.Manifest
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.os.Build
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import com.hadithly.app.MainActivity
import com.hadithly.app.R
import com.hadithly.app.core.settings.GoalReminderPreferences
import com.hadithly.app.core.widgets.ReadingWidgetRoute
import java.time.Instant
import java.time.LocalDate
import java.time.ZonedDateTime
import java.util.Locale
import java.util.UUID

internal data class GoalReminderPlan(
    val weekdays: Int,
    val minute: Int,
    val day: LocalDate,
    val completedToday: Boolean,
    val timezone: String,
    val locale: String
) {
    companion object {
        fun resolve(
            prefs: GoalReminderPreferences,
            progress: ReadingProgress?,
            locale: String,
            now: ZonedDateTime
        ): GoalReminderPlan? {
            val goal = progress?.goal ?: return null
            if (!prefs.enabled || !progress.trackingEnabled || !goal.isValid) return null
            return GoalReminderPlan(
                weekdays = goal.weekdays,
                minute = if (prefs.smart) {
                    progress.smartReminderMinute?.takeIf {
                        it in
                            360 until 1320
                    }
                        ?: prefs.fallbackMinute
                } else {
                    prefs.fallbackMinute
                },
                day = now.toLocalDate(),
                completedToday =
                progress.today == now.toLocalDate().toString() && progress.completedToday,
                timezone = now.zone.id,
                locale = locale
            )
        }
    }

    fun next(after: ZonedDateTime, consumedDay: LocalDate?): ZonedDateTime? {
        for (offset in 0L..7L) {
            val date = after.toLocalDate().plusDays(offset)
            if (weekdays and (1 shl (date.dayOfWeek.value - 1)) == 0 || date == consumedDay ||
                (date == day && completedToday)
            ) {
                continue
            }
            val candidate = date.atTime(minute / 60, minute % 60).atZone(after.zone)
            if (candidate.toLocalDate() == date && candidate.isAfter(after)) return candidate
        }
        return null
    }

    fun nextDue(now: ZonedDateTime, pendingDue: Instant?, lastDelivered: LocalDate?): Instant? {
        val scheduledToday = now.toLocalDate().atTime(minute / 60, minute % 60)
            .atZone(now.zone).toInstant()
        return pendingDue?.takeIf { it == scheduledToday && canDeliver(now, it, lastDelivered) }
            ?: next(now, lastDelivered)?.toInstant()
    }

    fun canDeliver(now: ZonedDateTime, due: Instant, lastDelivered: LocalDate?): Boolean {
        val date = due.atZone(now.zone).toLocalDate()
        return now.zone.id == timezone && now.toLocalDate() == date && date != lastDelivered &&
            weekdays and (1 shl (date.dayOfWeek.value - 1)) != 0 &&
            !(date == day && completedToday) &&
            !now.toInstant().isBefore(due) &&
            now.toInstant().isBefore(due.plusSeconds(6 * 60 * 60L))
    }
}

internal object GoalReminderScheduler {
    private const val FILE = "reading-goal-reminder-schedule.v1"
    private const val ACTION = "com.hadithly.app.READING_GOAL_REMINDER"
    private const val CHANNEL = "reading_goal_reminder"
    private const val REQUEST = 1117
    private const val NOTIFICATION = 1118
    private var hasReconciled = false
    private var lastPlan: GoalReminderPlan? = null

    @Synchronized
    fun reconcile(
        context: Context,
        preferences: GoalReminderPreferences,
        progress: ReadingProgress?,
        locale: String,
        force: Boolean = false
    ) {
        if (System.getProperty("hadithly.disableAutomaticLibrarySync") == "true") return
        val now = ZonedDateTime.now()
        val plan = GoalReminderPlan.resolve(preferences, progress, locale, now)
        if (!force && hasReconciled && lastPlan == plan) return
        hasReconciled = true
        lastPlan = plan
        if (plan == null || !allowed(context)) {
            clear(context)
            return
        }
        val store = context.getSharedPreferences(FILE, Context.MODE_PRIVATE)
        if (plan.completedToday) NotificationManagerCompat.from(context).cancel(NOTIFICATION)
        store.edit().putInt("weekdays", plan.weekdays)
            .putInt("minute", plan.minute)
            .putString("day", plan.day.toString())
            .putBoolean("completed", plan.completedToday)
            .putString("zone", plan.timezone)
            .putString("locale", plan.locale)
            .commit()
        schedule(context, plan, now)
    }

    private fun allowed(context: Context): Boolean {
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return false
        }
        if (!NotificationManagerCompat.from(context).areNotificationsEnabled()) return false
        val manager = context.getSystemService(NotificationManager::class.java) ?: return false
        return Build.VERSION.SDK_INT < 26 ||
            manager.getNotificationChannel(CHANNEL)?.importance !=
            NotificationManager.IMPORTANCE_NONE
    }

    private fun currentPreferences(context: Context) =
        GoalReminderPreferences.read(context.getSharedPreferences("hadithly", Context.MODE_PRIVATE))

    private fun readPlan(context: Context): GoalReminderPlan? {
        val store = context.getSharedPreferences(FILE, Context.MODE_PRIVATE)
        return runCatching {
            val weekdays = store.getInt("weekdays", 0)
            val minute = store.getInt("minute", -1)
            if (weekdays !in 1..127 || minute !in 0..1439) return null
            GoalReminderPlan(
                weekdays,
                minute,
                LocalDate.parse(store.getString("day", null) ?: return null),
                store.getBoolean("completed", false),
                store.getString("zone", null) ?: return null,
                store.getString("locale", "en") ?: "en"
            )
        }.getOrNull()
    }

    private fun lastDelivered(context: Context): LocalDate? = runCatching {
        context.getSharedPreferences(
            FILE,
            Context.MODE_PRIVATE
        ).getString("delivered", null)?.let(LocalDate::parse)
    }.getOrNull()

    private fun pending(context: Context, token: String?, flags: Int): PendingIntent? {
        val intent = Intent(context, GoalReminderReceiver::class.java).setAction(ACTION)
        if (token != null) intent.putExtra("token", token)
        return PendingIntent.getBroadcast(
            context,
            REQUEST,
            intent,
            flags or PendingIntent.FLAG_IMMUTABLE
        )
    }

    private fun cancelAlarm(context: Context) {
        pending(context, null, PendingIntent.FLAG_NO_CREATE)?.let { alarm ->
            context.getSystemService(AlarmManager::class.java)?.cancel(alarm)
            alarm.cancel()
        }
    }

    private fun clear(context: Context) {
        cancelAlarm(context)
        val store = context.getSharedPreferences(FILE, Context.MODE_PRIVATE)
        val last = store.getString("delivered", null)
        store.edit().clear().apply { if (last != null) putString("delivered", last) }.commit()
        NotificationManagerCompat.from(context).cancel(NOTIFICATION)
    }

    private fun schedule(
        context: Context,
        plan: GoalReminderPlan,
        now: ZonedDateTime,
        retainDue: Boolean = true
    ) {
        val store = context.getSharedPreferences(FILE, Context.MODE_PRIVATE)
        val pendingDue = store.getLong("due", 0L).takeIf { retainDue && it > 0L }
            ?.let(Instant::ofEpochMilli)
        val next = plan.nextDue(now, pendingDue, lastDelivered(context))
        cancelAlarm(context)
        if (next == null) {
            store.edit().remove("token").remove("due").commit()
            return
        }
        val token = UUID.randomUUID().toString()
        val due = next.toEpochMilli()
        if (!store.edit().putString(
                "token",
                token
            ).putLong("due", due).putString("zone", now.zone.id).commit()
        ) {
            return
        }
        val permit = pending(context, token, PendingIntent.FLAG_UPDATE_CURRENT) ?: return
        runCatching {
            context.getSystemService(
                AlarmManager::class.java
            )?.setAndAllowWhileIdle(
                AlarmManager.RTC_WAKEUP,
                maxOf(due, now.toInstant().toEpochMilli()),
                permit
            )
        }.onFailure { store.edit().remove("token").remove("due").commit() }
    }

    @Synchronized
    fun receive(context: Context, intent: Intent) {
        val plan = readPlan(context)
        if (plan == null || !currentPreferences(context).enabled || !allowed(context)) {
            clear(context)
            return
        }
        val now = ZonedDateTime.now()
        if (intent.action == ACTION) {
            val store = context.getSharedPreferences(FILE, Context.MODE_PRIVATE)
            val expected = store.getString("token", null)
            if (expected == null || intent.getStringExtra("token") != expected) return
            val due = Instant.ofEpochMilli(store.getLong("due", 0L))
            if (plan.canDeliver(now, due, lastDelivered(context)) && show(context, plan.locale)) {
                store.edit().putString("delivered", now.toLocalDate().toString()).commit()
            }
        }
        schedule(
            context,
            plan.copy(timezone = now.zone.id),
            now,
            retainDue = intent.action != ACTION && plan.timezone == now.zone.id
        )
    }

    private fun show(context: Context, locale: String): Boolean {
        val resources = context.createConfigurationContext(
            Configuration(context.resources.configuration).apply {
                setLocale(Locale.forLanguageTag(locale.replace('_', '-')))
            }
        ).resources
        val title = resources.getString(R.string.activity_goal)
        val body = resources.getString(R.string.reading_goal_notification_text)
        if (Build.VERSION.SDK_INT >= 26) {
            context.getSystemService(NotificationManager::class.java)?.createNotificationChannel(
                NotificationChannel(CHANNEL, title, NotificationManager.IMPORTANCE_DEFAULT)
            )
        }
        val open = Intent(
            context,
            MainActivity::class.java
        ).setAction(ReadingWidgetRoute.Goal.action)
            .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val tap = PendingIntent.getActivity(
            context,
            REQUEST,
            open,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        val notification = NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_launcher_foreground)
            .setContentTitle(title)
            .setContentText(body)
            .setContentIntent(tap)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setAutoCancel(true)
            .build()
        if (Build.VERSION.SDK_INT >= 33 &&
            ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return false
        }
        if (!allowed(context)) return false
        return runCatching {
            NotificationManagerCompat.from(context).notify(NOTIFICATION, notification)
        }.isSuccess
    }
}

class GoalReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        GoalReminderScheduler.receive(context.applicationContext, intent)
    }
}
