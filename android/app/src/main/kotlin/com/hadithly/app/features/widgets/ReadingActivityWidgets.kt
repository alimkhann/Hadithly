package com.hadithly.app.features.widgets

import android.app.AlarmManager
import android.app.KeyguardManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.LinearGradient
import android.graphics.Paint
import android.graphics.Path
import android.graphics.RectF
import android.graphics.Shader
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.LocalSize
import androidx.glance.action.clickable
import androidx.glance.appwidget.GlanceAppWidget
import androidx.glance.appwidget.GlanceAppWidgetManager
import androidx.glance.appwidget.GlanceAppWidgetReceiver
import androidx.glance.appwidget.SizeMode
import androidx.glance.appwidget.action.actionStartActivity
import androidx.glance.appwidget.provideContent
import androidx.glance.background
import androidx.glance.layout.Alignment
import androidx.glance.layout.Column
import androidx.glance.layout.ContentScale
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.size
import androidx.glance.layout.width
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextAlign
import androidx.glance.text.TextStyle
import androidx.glance.unit.ColorProvider
import com.clerk.api.Clerk
import com.hadithly.app.HadithlyApplication
import com.hadithly.app.R
import com.hadithly.app.core.data.LibrarySyncSession
import com.hadithly.app.core.data.SubscriptionStatusResult
import com.hadithly.app.core.preferences.LocaleFallback
import com.hadithly.app.core.session.currentLibrarySession
import com.hadithly.app.core.theme.ReadingWidgetMaterialColors
import com.hadithly.app.core.theme.Scenery
import com.hadithly.app.core.theme.ThemeColors
import com.hadithly.app.core.theme.WadiScene
import com.hadithly.app.core.theme.WidgetScenicMaterial
import com.hadithly.app.core.theme.readScenery
import com.hadithly.app.core.widgets.ReadingWidgetAppearance
import com.hadithly.app.core.widgets.ReadingWidgetRoute
import com.hadithly.app.core.widgets.ReadingWidgetSnapshot
import com.hadithly.app.core.widgets.ScopedReadingWidgetAppearance
import com.hadithly.app.core.widgets.WidgetSnapshotStore
import com.hadithly.app.core.widgets.authorizedReadingWidgetSnapshot
import com.hadithly.app.features.activity.currentReadingWidgetScope
import java.text.NumberFormat
import java.time.LocalDate
import java.time.YearMonth
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.TextStyle as DateTextStyle
import java.util.Locale
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.launch

internal fun visibleReadingWidgetSnapshot(
    context: Context,
    snapshot: ReadingWidgetSnapshot?
): ReadingWidgetSnapshot? {
    val app = context.applicationContext as? HadithlyApplication ?: return null
    return authorizedReadingWidgetSnapshot(
        snapshot,
        currentReadingWidgetScope(app),
        context.getSystemService(KeyguardManager::class.java)?.isDeviceLocked != false,
        LocalDate.now(),
        ZoneId.systemDefault()
    )
}

internal data class ReadingWidgetPalette(
    val background: Color,
    val foreground: Color,
    val secondary: Color,
    val accent: Color = foreground,
    val bottom: Color = background
) {
    companion object {
        fun forDark(
            dark: Boolean,
            appearance: ReadingWidgetAppearance = ReadingWidgetAppearance.System
        ): ReadingWidgetPalette {
            val base = if (dark) {
                ReadingWidgetPalette(
                    ThemeColors.Surface,
                    ThemeColors.TextPrimary,
                    ThemeColors.TextSecondary
                )
            } else {
                ReadingWidgetPalette(
                    ReadingWidgetMaterialColors.lightBackground,
                    ReadingWidgetMaterialColors.lightForeground,
                    ReadingWidgetMaterialColors.lightSecondary
                )
            }
            return when (appearance) {
                ReadingWidgetAppearance.System -> base
                ReadingWidgetAppearance.Gold -> base.copy(
                    accent = if (dark) {
                        ReadingWidgetMaterialColors.goldOnDark
                    } else {
                        ReadingWidgetMaterialColors.goldOnLight
                    }
                )
                ReadingWidgetAppearance.Teal -> base.copy(
                    accent = if (dark) {
                        ReadingWidgetMaterialColors.tealOnDark
                    } else {
                        ReadingWidgetMaterialColors.tealOnLight
                    }
                )
                ReadingWidgetAppearance.WadiRum -> scene(ReadingWidgetMaterialColors.wadiRum)
                ReadingWidgetAppearance.ErgChebbi -> scene(ReadingWidgetMaterialColors.ergChebbi)
                ReadingWidgetAppearance.AlAhsa -> scene(ReadingWidgetMaterialColors.alAhsa)
                ReadingWidgetAppearance.Petra -> scene(ReadingWidgetMaterialColors.petra)
                ReadingWidgetAppearance.Sinai -> scene(ReadingWidgetMaterialColors.sinai)
                ReadingWidgetAppearance.Musandam -> scene(ReadingWidgetMaterialColors.musandam)
            }
        }
        private fun scene(material: WidgetScenicMaterial) = ReadingWidgetPalette(
            material.top,
            ReadingWidgetMaterialColors.scenicForeground,
            ReadingWidgetMaterialColors.scenicSecondary,
            material.accent,
            material.bottom
        )
    }
}

/** Glance cannot refract the live launcher. This inexpensive specular sheen is
 * drawn into the same static material shared with the in-app preview. */
private fun widgetGlassSheen(canvas: Canvas, width: Float, height: Float) {
    val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        shader = LinearGradient(
            0f,
            0f,
            0f,
            height,
            intArrayOf(0x13FFFFFF, 0x06FFFFFF, 0x00FFFFFF, 0x09FFFFFF),
            floatArrayOf(0f, .14f, .68f, 1f),
            Shader.TileMode.CLAMP
        )
    }
    canvas.drawRect(0f, 0f, width, height, paint)
}

/** Shared real themed artwork for Glance and the in-app picker; no sample data. */
internal fun readingWidgetBackground(palette: ReadingWidgetPalette): Bitmap {
    val bitmap = Bitmap.createBitmap(96, 96, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bitmap)
    val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        shader = LinearGradient(
            0f,
            0f,
            84f,
            96f,
            intArrayOf(palette.background.toArgb(), palette.bottom.toArgb()),
            floatArrayOf(.12f, 1f),
            Shader.TileMode.CLAMP
        )
    }
    canvas.drawRect(0f, 0f, 96f, 96f, paint)
    widgetGlassSheen(canvas, 96f, 96f)
    return bitmap
}

internal fun sceneryWidgetPalette(scenery: Scenery): ReadingWidgetPalette =
    ReadingWidgetPalette.forDark(true, ReadingWidgetAppearance.entries[scenery.scene.ordinal + 3])

internal fun sceneryWidgetArtwork(context: Context, scenery: Scenery, wide: Boolean): Bitmap {
    val palette = sceneryWidgetPalette(scenery)
    val width = if (wide) 288 else 192
    val height = 192
    val fallback = readingWidgetBackground(palette)
    if (!scenery.visible) return fallback
    val source =
        BitmapFactory.decodeResource(
            context.resources,
            scenery.scene.photo,
            BitmapFactory.Options().apply {
                inSampleSize =
                    4
            }
        )
            ?: return fallback
    val canvasBitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(canvasBitmap)
    val scale = maxOf(width.toFloat() / source.width, height.toFloat() / source.height)
    val outW = source.width * scale
    val outH = source.height * scale
    val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.FILTER_BITMAP_FLAG)
    val soft = Bitmap.createScaledBitmap(
        source,
        maxOf(1, source.width / 3),
        maxOf(1, source.height / 3),
        true
    )
    canvas.drawBitmap(
        soft,
        null,
        RectF(
            (width - outW) / 2,
            (height - outH) / 2,
            (width + outW) / 2,
            (height + outH) / 2
        ),
        paint
    )
    if (soft !== source) soft.recycle()
    source.recycle()
    fun shade(base: Int): Int = ((base + (255 - base) * scenery.dim).toInt() shl 24)
    paint.shader =
        LinearGradient(
            0f,
            0f,
            0f,
            height.toFloat(),
            intArrayOf(shade(176), shade(136), shade(208)),
            floatArrayOf(0f, .5f, 1f),
            Shader.TileMode.CLAMP
        )
    canvas.drawRect(0f, 0f, width.toFloat(), height.toFloat(), paint)
    widgetGlassSheen(canvas, width.toFloat(), height.toFloat())
    return canvasBitmap
}

internal fun canRenderPaidWidget(
    saved: ScopedReadingWidgetAppearance?,
    entitledScope: String?,
    now: Long = System.currentTimeMillis()
): Boolean = saved != null && entitledScope != null && saved.scope == entitledScope &&
    saved.entitlementExpiresAt?.let { it > now } == true

internal fun hasVerifiedWidgetAccess(
    app: HadithlyApplication,
    store: WidgetSnapshotStore = WidgetSnapshotStore(app)
): Boolean = canRenderPaidWidget(store.readingAppearance(), entitledReadingWidgetScope(app))

internal fun paidWidgetAccessFlow(app: HadithlyApplication, store: WidgetSnapshotStore) =
    combine(store.observeReadingAppearance(), readingWidgetAppearanceUpdates(app)) { saved, scope ->
        canRenderPaidWidget(saved, scope)
    }.distinctUntilChanged()

internal fun verifiedCosmeticExpiry(
    app: HadithlyApplication,
    status: SubscriptionStatusResult?,
    owner: LibrarySyncSession?,
    now: Long = System.currentTimeMillis()
): Long? {
    if (owner == null || owner != currentLibrarySession() || !app.purchases.hasVerifiedProFor(
            owner
        ) ||
        status?.accountId != owner.subject || status.subscriptionTier != "pro"
    ) {
        return null
    }
    val expiry = status.entitlementExpiresAt ?: return null
    return expiry.takeIf { it.isFinite() && it > now && it < Long.MAX_VALUE.toDouble() }?.toLong()
}

internal fun entitledReadingWidgetScope(app: HadithlyApplication): String? {
    val session = currentLibrarySession() ?: return null
    if (!app.purchases.hasVerifiedProEntitlement(session.subject)) return null
    return currentReadingWidgetScope(app)?.takeIf { currentLibrarySession() == session }
}

// Refresh the device-hosted paid widgets on owner/entitlement changes. In-app reading goals remain free.
internal fun readingWidgetAppearanceUpdates(app: HadithlyApplication) = combine(
    Clerk.clientFlow,
    Clerk.sessionFlow,
    Clerk.isInitialized,
    app.purchases.state,
    app.librarySync.owner
) {
        _,
        _,
        _,
        _,
        _
    ->
    entitledReadingWidgetScope(app)
}.distinctUntilChanged()

internal suspend fun refreshWidgetsForScenery(app: HadithlyApplication) {
    refreshReadingWidgets(app)
    refreshDailyWidgets(app)
    refreshContinueWidgets(app)
}

internal suspend fun observePremiumWidgetAppearance(app: HadithlyApplication) {
    val store = WidgetSnapshotStore(app)
    var first = true
    var lastGranted = false
    var refreshAfterRevocation = false
    combine(
        store.observeReadingAppearance(),
        readingWidgetAppearanceUpdates(app),
        Clerk.sessionFlow,
        Clerk.isInitialized
    ) {
            saved,
            scope,
            active,
            ready
        ->
        Triple(saved, scope, ready to active?.id)
    }.distinctUntilChanged().collectLatest { (saved, scope, auth) ->
        // Only discard another account's grant after identity is known; startup
        // uncertainty must never be interpreted as a verified sign-out.
        if (saved != null && auth.first) {
            val knownScope = currentReadingWidgetScope(app)
            if ((auth.second == null && Clerk.user == null) ||
                (knownScope != null && knownScope != saved.scope)
            ) {
                // The store write restarts collectLatest. Carry the refresh obligation
                // into the next emission rather than cancelling our own repaint.
                refreshAfterRevocation = true
                store.saveReadingAppearance(null)
                scheduleWidgetAppearanceExpiry(app, null)
                return@collectLatest
            }
        }
        scheduleWidgetAppearanceExpiry(app, saved?.entitlementExpiresAt)
        val effective = canRenderPaidWidget(saved, scope)
        if (refreshAfterRevocation || effective != lastGranted || (first && saved != null)) {
            refreshWidgetsForScenery(app)
            refreshAfterRevocation = false
        }
        lastGranted = effective
        first = false
        val expiry = saved?.entitlementExpiresAt ?: return@collectLatest
        if (expiry > System.currentTimeMillis()) {
            delay((expiry - System.currentTimeMillis()).coerceAtLeast(0))
            // The in-memory/store receipt cannot outlive the backend's finite deadline.
            if (lastGranted) {
                refreshWidgetsForScenery(app)
                lastGranted = false
            }
        }
    }
}

internal fun renewWidgetAppearanceGrant(
    app: HadithlyApplication,
    status: SubscriptionStatusResult?,
    owner: LibrarySyncSession?
) {
    if (owner == null || owner != currentLibrarySession() ||
        status?.accountId != owner.subject
    ) {
        return
    }
    val scope = currentReadingWidgetScope(app) ?: return
    val store = WidgetSnapshotStore(app)
    val saved = store.readingAppearance()
    // A verified status explicitly downgraded/revoked by the server invalidates
    // the old grant immediately. A missing/offline status does not extend it.
    val expiry = status.entitlementExpiresAt
    if (status.subscriptionTier != "pro" || expiry == null || !expiry.isFinite() ||
        expiry <= System.currentTimeMillis()
    ) {
        store.saveReadingAppearance(null)
        return
    }
    val verifiedExpiry = verifiedCosmeticExpiry(app, status, owner) ?: return
    if (saved?.scope != scope || saved.entitlementExpiresAt != verifiedExpiry ||
        saved.appearance != ReadingWidgetAppearance.System
    ) {
        store.saveReadingAppearance(
            ScopedReadingWidgetAppearance(scope, ReadingWidgetAppearance.System, verifiedExpiry)
        )
    }
}

/** Subscribe only for a verified Plus owner. A single authoritative status stream
 * renews the finite widget grant even when the profile is closed. */
internal suspend fun observePaidWidgetGrant(app: HadithlyApplication) {
    combine(
        Clerk.sessionFlow,
        Clerk.isInitialized,
        app.purchases.state,
        app.repository.authState,
        app.librarySync.owner
    ) {
            _,
            _,
            _,
            _,
            _
        ->
        currentLibrarySession()?.takeIf(app.purchases::hasVerifiedProFor)?.takeIf {
            entitledReadingWidgetScope(app) !=
                null
        }
    }.distinctUntilChanged().collectLatest { owner ->
        if (owner == null) return@collectLatest
        try {
            app.repository.observeSubscriptionStatus().collect { status ->
                if (owner == currentLibrarySession()) renewWidgetAppearanceGrant(app, status, owner)
            }
        } catch (
            cancelled: kotlinx.coroutines.CancellationException
        ) {
            throw cancelled
        } catch (
            _: Exception
        ) { /* Existing finite receipt expires without network. */ }
    }
}

private const val ACTION_APPEARANCE_EXPIRY = "com.hadithly.app.widget.APPEARANCE_EXPIRY"

private fun scheduleWidgetAppearanceExpiry(context: Context, expiry: Long?) {
    val alarm = context.getSystemService(AlarmManager::class.java) ?: return
    val pending = PendingIntent.getBroadcast(
        context,
        285,
        Intent(
            context,
            ReadingWidgetRolloverReceiver::class.java
        ).setAction(ACTION_APPEARANCE_EXPIRY),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
    )
    if (expiry == null || expiry <= System.currentTimeMillis()) {
        alarm.cancel(pending)
    } else {
        alarm.setAndAllowWhileIdle(AlarmManager.RTC, expiry, pending)
    }
}

internal fun readingWidgetRing(fraction: Float, palette: ReadingWidgetPalette): Bitmap {
    val bitmap = Bitmap.createBitmap(144, 144, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bitmap)
    val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        style = Paint.Style.STROKE
        strokeWidth = 12f
        strokeCap =
            Paint.Cap.ROUND
    }
    val bounds = RectF(12f, 12f, 132f, 132f)
    paint.color = palette.secondary.copy(alpha = .28f).toArgb()
    canvas.drawArc(bounds, -90f, 360f, false, paint)
    if (fraction > 0f) {
        paint.color = palette.accent.toArgb()
        canvas.drawArc(bounds, -90f, 360f * fraction.coerceIn(0f, 1f), false, paint)
    }
    return bitmap
}

/** Native widget and gallery share the same bar geometry and actual local goal fractions. */
internal fun readingWidgetWeeklyBars(
    snapshot: ReadingWidgetSnapshot,
    locale: Locale,
    rtl: Boolean,
    palette: ReadingWidgetPalette,
    width: Int,
    height: Int
): Bitmap {
    val bitmap = Bitmap.createBitmap(
        width.coerceIn(7, 1200),
        height.coerceIn(1, 600),
        Bitmap.Config.ARGB_8888
    )
    val canvas = Canvas(bitmap)
    val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        textAlign = Paint.Align.CENTER
        textLocale = locale
    }
    val w = bitmap.width.toFloat()
    val h = bitmap.height.toFloat()
    val gap = (w * .025f).coerceAtMost(12f)
    val cellWidth = (w - 6 * gap) / 7
    val radius = minOf(cellWidth * .30f, h * .18f)
    snapshot.weeklyBars().forEachIndexed { index, day ->
        val x = (if (rtl) 6 - index else index) * (cellWidth + gap)
        val box = RectF(x, 0f, x + cellWidth, h)
        paint.color = palette.secondary.copy(alpha = if (day.scheduled) .29f else .10f).toArgb()
        canvas.drawRoundRect(box, radius, radius, paint)
        val label = day.date.dayOfWeek.getDisplayName(DateTextStyle.NARROW, locale)
        paint.textSize = minOf(cellWidth * .55f, h * .22f, 32f)
        val labelWidth = paint.measureText(label)
        if (labelWidth > cellWidth * .8f) paint.textSize *= cellWidth * .8f / labelWidth
        val labelBottom = (paint.descent() - paint.ascent()) + h * .07f
        if (day.fraction > 0f && labelBottom < h) {
            val clip = Path().apply { addRoundRect(box, radius, radius, Path.Direction.CW) }
            canvas.save()
            canvas.clipPath(clip)
            paint.color = palette.accent.toArgb()
            canvas.drawRect(x, h - (h - labelBottom) * day.fraction, x + cellWidth, h, paint)
            canvas.restore()
        }
        paint.color = (if (day.scheduled) palette.foreground else palette.secondary).toArgb()
        canvas.drawText(label, box.centerX(), h * .055f - paint.ascent(), paint)
    }
    return bitmap
}

internal fun readingWidgetWeeklyCount(snapshot: ReadingWidgetSnapshot, locale: Locale): String {
    val (done, planned) = snapshot.weeklyProgress()
    val formatter = NumberFormat.getIntegerInstance(locale)
    return "${formatter.format(done)}/${formatter.format(planned)}"
}

internal fun readingWidgetHeatmap(
    snapshot: ReadingWidgetSnapshot,
    locale: Locale,
    rtl: Boolean,
    palette: ReadingWidgetPalette
): Bitmap {
    val today = LocalDate.parse(snapshot.date)
    val leading = snapshot.leadingDays(locale)
    val rows = (leading + snapshot.cells.size + 6) / 7
    val cell = 20f
    val gap = 5f
    val bitmap = Bitmap.createBitmap(175, rows * 25, Bitmap.Config.ARGB_8888)
    val canvas = Canvas(bitmap)
    val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    snapshot.cells.forEachIndexed { index, state ->
        val position = leading + index
        val column = position % 7
        val x = (if (rtl) 6 - column else column) * (cell + gap) + 2f
        val y = position / 7 * (cell + gap) + 2f
        val box = RectF(x, y, x + cell, y + cell)
        val future = index + 1 > today.dayOfMonth
        paint.style = Paint.Style.FILL
        paint.color = when {
            future -> palette.secondary.copy(alpha = .10f)
            state == 2 -> palette.accent
            state == 1 -> if (palette.accent ==
                palette.foreground
            ) {
                palette.secondary.copy(alpha = .86f)
            } else {
                palette.accent.copy(alpha = .56f)
            }
            else -> palette.secondary.copy(alpha = .27f)
        }.toArgb()
        canvas.drawRoundRect(box, 4f, 4f, paint)
        if (index + 1 == today.dayOfMonth) {
            paint.style = Paint.Style.STROKE
            paint.strokeWidth = 1.7f
            paint.color =
                palette.foreground.toArgb()
            canvas.drawRoundRect(box, 4f, 4f, paint)
        }
    }
    return bitmap
}

internal fun readingWidgetLabel(
    context: Context,
    locale: String,
    id: Int,
    vararg args: Any
): String {
    val resources = context.createConfigurationContext(
        Configuration(context.resources.configuration).apply {
            setLocale(Locale.forLanguageTag(locale))
        }
    ).resources
    return resources.getString(id, *args)
}

internal fun readingWidgetValue(
    context: Context,
    locale: String,
    snapshot: ReadingWidgetSnapshot?
): String {
    if (snapshot == null) return readingWidgetLabel(context, locale, R.string.widget_reading_open)
    val formatter = NumberFormat.getIntegerInstance(Locale.forLanguageTag(locale))
    val minutes = formatter.format(snapshot.minutes)
    return if (snapshot.target >
        0
    ) {
        readingWidgetLabel(
            context,
            locale,
            R.string.widget_goal_minutes,
            minutes,
            formatter.format(snapshot.target)
        )
    } else {
        readingWidgetLabel(context, locale, R.string.widget_reading_minutes, minutes)
    }
}

internal fun readingWidgetMonth(snapshot: ReadingWidgetSnapshot, locale: String): String =
    YearMonth.from(LocalDate.parse(snapshot.date))
        .atDay(1).format(DateTimeFormatter.ofPattern("LLLL yyyy", Locale.forLanguageTag(locale)))

internal fun readingWidgetDays(
    context: Context,
    locale: String,
    snapshot: ReadingWidgetSnapshot
): String = readingWidgetLabel(
    context,
    locale,
    R.string.widget_days_read,
    NumberFormat.getIntegerInstance(Locale.forLanguageTag(locale)).format(snapshot.daysRead)
)

abstract class ReadingActivityWidget(private val route: ReadingWidgetRoute) : GlanceAppWidget() {
    override val sizeMode = SizeMode.Exact
    override suspend fun provideGlance(context: Context, id: GlanceId) {
        scheduleReadingWidgetRollover(context)
        val app = context.applicationContext as HadithlyApplication
        val store = WidgetSnapshotStore(context)
        val snapshots = store.observeReadingActivity()
        val locales = app.preferences.preferences.map { it.uiLocale }.distinctUntilChanged()
        val access = paidWidgetAccessFlow(app, store)
        val initialAccess = hasVerifiedWidgetAccess(app, store)
        val initialLocale = locales.first()
        val initial = store.readingActivity()
        provideContent {
            val raw by snapshots.collectAsState(initial)
            val locale by locales.collectAsState(initialLocale)
            val observedAccess by access.collectAsState(initialAccess)
            val granted = observedAccess && hasVerifiedWidgetAccess(app, store)
            val snapshot = if (granted) visibleReadingWidgetSnapshot(context, raw) else null
            val scenery = context.readScenery("app")
            val palette = sceneryWidgetPalette(scenery)
            val width = LocalSize.current.width
            val artwork = remember(scenery, width) {
                sceneryWidgetArtwork(
                    context,
                    scenery,
                    width >= 220.dp
                )
            }
            val rtl = LocaleFallback.isRTL(locale)
            val medium = LocalSize.current.width >= 220.dp
            val title =
                readingWidgetLabel(
                    context,
                    locale,
                    when (route) {
                        ReadingWidgetRoute.Goal -> R.string.activity_goal
                        ReadingWidgetRoute.Week -> R.string.widget_weekly_goal
                        ReadingWidgetRoute.Consistency -> R.string.widget_reading_consistency
                    }
                )
            val foreground = ColorProvider(palette.foreground)
            val secondary = ColorProvider(palette.secondary)
            val alignment = if (rtl) TextAlign.Right else TextAlign.Left
            val tap = Intent(
                context,
                ReadingWidgetEntryActivity::class.java
            ).setAction(route.action)
            Column(
                GlanceModifier.fillMaxSize().background(
                    ImageProvider(artwork),
                    ContentScale.FillBounds
                ).clickable(actionStartActivity(tap)).padding(12.dp)
            ) {
                Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        title,
                        modifier = GlanceModifier.defaultWeight(),
                        style = TextStyle(
                            color = secondary,
                            fontSize = 12.sp,
                            textAlign = alignment
                        ),
                        maxLines = 1
                    )
                    if (route == ReadingWidgetRoute.Week && snapshot != null) {
                        Text(
                            readingWidgetWeeklyCount(snapshot, Locale.forLanguageTag(locale)),
                            style = TextStyle(color = secondary, fontSize = 11.sp),
                            maxLines = 1
                        )
                    }
                }
                Spacer(GlanceModifier.height(6.dp))
                if (!granted) {
                    Text(
                        readingWidgetLabel(context, locale, R.string.widget_requires_plus),
                        modifier = GlanceModifier.fillMaxWidth(),
                        style = TextStyle(
                            color = foreground,
                            fontSize = 14.sp,
                            textAlign = alignment
                        ),
                        maxLines = 3
                    )
                } else if (snapshot == null) {
                    Text(
                        readingWidgetLabel(context, locale, R.string.widget_reading_open),
                        modifier = GlanceModifier.fillMaxWidth(),
                        style = TextStyle(
                            color = foreground,
                            fontSize = 14.sp,
                            textAlign = alignment
                        ),
                        maxLines = 3
                    )
                } else if (route == ReadingWidgetRoute.Week) {
                    val size = LocalSize.current
                    val bars = remember(snapshot, locale, rtl, palette, size) {
                        readingWidgetWeeklyBars(
                            snapshot,
                            Locale.forLanguageTag(locale),
                            rtl,
                            palette,
                            ((size.width.value - 24) * 2).toInt(),
                            ((size.height.value - 48) * 2).toInt()
                        )
                    }
                    val descriptions = snapshot.weeklyBars().filter {
                        it.scheduled
                    }.joinToString(", ") {
                        val day = it.date.dayOfWeek.getDisplayName(
                            DateTextStyle.FULL,
                            Locale.forLanguageTag(locale)
                        )
                        val ratio = NumberFormat.getPercentInstance(Locale.forLanguageTag(locale))
                        if (it.fraction > 0f) "$day ${ratio.format(it.fraction)}" else day
                    }
                    Image(
                        ImageProvider(bars),
                        descriptions,
                        GlanceModifier.fillMaxWidth().defaultWeight(),
                        contentScale = ContentScale.FillBounds
                    )
                } else if (route == ReadingWidgetRoute.Goal) {
                    val fraction = snapshot.fraction
                    val value = readingWidgetValue(context, locale, snapshot)
                    val ring = remember(fraction, palette) { readingWidgetRing(fraction, palette) }
                    if (medium) {
                        Row(
                            GlanceModifier.fillMaxWidth().defaultWeight(),
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Image(ImageProvider(ring), null, GlanceModifier.size(64.dp))
                            Spacer(GlanceModifier.width(10.dp))
                            Column(GlanceModifier.defaultWeight()) {
                                Text(
                                    value,
                                    style = TextStyle(
                                        color = foreground,
                                        fontSize = 20.sp,
                                        fontWeight = FontWeight.Bold,
                                        textAlign = alignment
                                    ),
                                    maxLines = 2
                                )
                                if (snapshot.target == 0) {
                                    Text(
                                        readingWidgetLabel(
                                            context,
                                            locale,
                                            if (snapshot.goalMinutes ==
                                                null
                                            ) {
                                                R.string.activity_set
                                            } else {
                                                R.string.activity_rest
                                            }
                                        ),
                                        style = TextStyle(
                                            color = secondary,
                                            fontSize = 11.sp,
                                            textAlign = alignment
                                        )
                                    )
                                }
                            }
                        }
                    } else {
                        Column(
                            GlanceModifier.fillMaxWidth().defaultWeight(),
                            horizontalAlignment = Alignment.Start,
                            verticalAlignment = Alignment.Top
                        ) {
                            Image(ImageProvider(ring), null, GlanceModifier.size(42.dp))
                            Text(
                                value,
                                style = TextStyle(
                                    color = foreground,
                                    fontSize = 14.sp,
                                    fontWeight = FontWeight.Bold,
                                    textAlign = alignment
                                ),
                                maxLines = 1
                            )
                            if (snapshot.target == 0) {
                                Text(
                                    readingWidgetLabel(
                                        context,
                                        locale,
                                        if (snapshot.goalMinutes ==
                                            null
                                        ) {
                                            R.string.activity_set
                                        } else {
                                            R.string.activity_rest
                                        }
                                    ),
                                    style = TextStyle(
                                        color = secondary,
                                        fontSize = 10.sp,
                                        textAlign = TextAlign.Center
                                    ),
                                    maxLines = 1
                                )
                            }
                        }
                    }
                } else {
                    val grid =
                        remember(snapshot, locale, palette) {
                            readingWidgetHeatmap(
                                snapshot,
                                Locale.forLanguageTag(locale),
                                rtl,
                                palette
                            )
                        }
                    Row(
                        GlanceModifier.fillMaxWidth().defaultWeight(),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        Image(
                            ImageProvider(grid),
                            null,
                            GlanceModifier.defaultWeight().height(if (medium) 72.dp else 52.dp),
                            contentScale = ContentScale.Fit
                        )
                        if (medium) {
                            Spacer(GlanceModifier.width(8.dp))
                            Column(GlanceModifier.defaultWeight()) {
                                Text(
                                    readingWidgetMonth(snapshot, locale),
                                    style = TextStyle(
                                        color = foreground,
                                        fontSize = 12.sp,
                                        textAlign = alignment
                                    ),
                                    maxLines = 2
                                )
                                Text(
                                    readingWidgetDays(context, locale, snapshot),
                                    style = TextStyle(
                                        color = foreground,
                                        fontSize = 14.sp,
                                        fontWeight = FontWeight.Bold,
                                        textAlign = alignment
                                    ),
                                    maxLines = 2
                                )
                            }
                        }
                    }
                    if (!medium) {
                        Text(
                            readingWidgetDays(context, locale, snapshot),
                            style = TextStyle(
                                color = foreground,
                                fontSize = 12.sp,
                                textAlign = alignment
                            ),
                            maxLines = 1
                        )
                    }
                }
            }
        }
    }
}

class ReadingGoalWidget : ReadingActivityWidget(ReadingWidgetRoute.Goal)
class WeeklyGoalWidget : ReadingActivityWidget(ReadingWidgetRoute.Week)
class WeeklyGoalWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget = WeeklyGoalWidget()
}
class ReadingConsistencyWidget : ReadingActivityWidget(ReadingWidgetRoute.Consistency)
class ReadingGoalWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget = ReadingGoalWidget()
}
class ReadingConsistencyWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget = ReadingConsistencyWidget()
}

internal suspend fun refreshReadingWidgets(context: Context) {
    val manager = GlanceAppWidgetManager(context)
    manager.getGlanceIds(ReadingGoalWidget::class.java).forEach {
        ReadingGoalWidget().update(context, it)
    }
    manager.getGlanceIds(WeeklyGoalWidget::class.java).forEach {
        WeeklyGoalWidget().update(context, it)
    }
    manager.getGlanceIds(ReadingConsistencyWidget::class.java).forEach {
        ReadingConsistencyWidget().update(context, it)
    }
    scheduleReadingWidgetRollover(context)
}

// A non-wakeup, inexact local midnight refresh: no network, no exact-alarm permission.
internal fun scheduleReadingWidgetRollover(context: Context) {
    val manager = AppWidgetManager.getInstance(context)
    val hasWidgets = listOf(
        ReadingGoalWidgetReceiver::class.java,
        ReadingConsistencyWidgetReceiver::class.java,
        WeeklyGoalWidgetReceiver::class.java
    )
        .any { manager.getAppWidgetIds(ComponentName(context, it)).isNotEmpty() }
    val pending = PendingIntent.getBroadcast(
        context,
        284,
        Intent(context, ReadingWidgetRolloverReceiver::class.java),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
    )
    val alarm = context.getSystemService(AlarmManager::class.java) ?: return
    if (!hasWidgets) {
        alarm.cancel(pending)
        return
    }
    val midnight = LocalDate.now().plusDays(
        1
    ).atStartOfDay(ZoneId.systemDefault()).toInstant().toEpochMilli()
    alarm.set(AlarmManager.RTC, midnight + 1_000, pending)
}

class ReadingWidgetRolloverReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val result = goAsync()
        val app = context.applicationContext as HadithlyApplication
        app.appScope.launch {
            try {
                when (intent.action) {
                    ACTION_APPEARANCE_EXPIRY -> refreshWidgetsForScenery(app)
                    CONTINUE_EXCERPT_EXPIRY -> refreshContinueWidgets(app)
                    else -> {
                        refreshReadingWidgets(app)
                        refreshContinueWidgets(app)
                    }
                }
            } finally {
                result.finish()
            }
        }
    }
}
