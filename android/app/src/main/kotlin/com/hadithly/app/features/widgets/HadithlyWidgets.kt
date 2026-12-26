package com.hadithly.app.features.widgets

import android.app.KeyguardManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Paint
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.GlanceId
import androidx.glance.GlanceModifier
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.LocalSize
import androidx.glance.action.actionStartActivity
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
import com.hadithly.app.HadithlyApplication
import com.hadithly.app.core.data.Collections
import com.hadithly.app.core.data.ProgressEntry
import com.hadithly.app.core.data.latestContinueEntry
import com.hadithly.app.core.offline.GuestContinueAccess
import com.hadithly.app.core.preferences.LocaleFallback
import com.hadithly.app.core.theme.Spacing
import com.hadithly.app.core.theme.ThemeColors
import com.hadithly.app.core.theme.readScenery
import com.hadithly.app.core.widgets.ContinueWidgetPresentation
import com.hadithly.app.core.widgets.DailyWidgetSnapshot
import com.hadithly.app.core.widgets.WidgetCopy
import com.hadithly.app.core.widgets.WidgetRefreshPolicy
import com.hadithly.app.core.widgets.WidgetSnapshotStore
import com.hadithly.app.core.widgets.showsAITranslation
import com.hadithly.app.features.reader.ReaderOpenTarget
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
private val background = ColorProvider(ThemeColors.Surface)
private val foreground = ColorProvider(ThemeColors.TextPrimary)
private val secondary = ColorProvider(ThemeColors.TextSecondary)

private fun isLocked(context: Context): Boolean =
    context.getSystemService(KeyguardManager::class.java)?.isDeviceLocked == true

private fun widgetLocales() = HadithlyApplication.instance().preferences.preferences
    .map { it.uiLocale }
    .distinctUntilChanged()

class DailyHadithWidget : GlanceAppWidget() {
    override val sizeMode = SizeMode.Exact

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val locked = isLocked(context)
        val store = WidgetSnapshotStore(context)
        val initial = store.daily()
        val updates = store.observeDaily()
        val locales = widgetLocales()
        val initialLocale = locales.first()
        val app = context.applicationContext as HadithlyApplication
        provideContent {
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
            val foreground = ColorProvider(palette.foreground)
            val secondary = ColorProvider(palette.secondary)
            val current by updates.collectAsState(initial)
            val fallbackLocale by locales.collectAsState(initialLocale)
            val snapshot = if (locked) {
                null
            } else {
                current?.takeIf {
                    runCatching {
                        it.localDate ==
                            java.time.LocalDate.now(java.time.ZoneId.of(it.timezone)).toString()
                    }.getOrDefault(false)
                }
            }
            val locale = snapshot?.locale ?: fallbackLocale
            val alignment = if (LocaleFallback.isRTL(locale)) TextAlign.Right else TextAlign.Left
            val size = dailyWidgetSize(LocalSize.current)
            val open = snapshot?.let(::dailyWidgetAction)?.let { action ->
                GlanceModifier.clickable(
                    actionStartActivity(
                        Intent(context, DailyWidgetEntryActivity::class.java).setAction(action)
                    )
                )
            }
                ?: GlanceModifier.clickable(
                    actionStartActivity(
                        ComponentName(context, com.hadithly.app.MainActivity::class.java)
                    )
                )
            Column(
                modifier = GlanceModifier.fillMaxSize()
                    .background(ImageProvider(artwork), ContentScale.FillBounds)
                    .then(open)
                    .padding(Spacing.md),
                verticalAlignment = Alignment.Top
            ) {
                Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        WidgetCopy.text(WidgetCopy.Key.dailyTitle, locale),
                        modifier = GlanceModifier.defaultWeight(),
                        style = TextStyle(
                            color = secondary,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Medium,
                            textAlign = alignment
                        ),
                        maxLines = 1
                    )
                    if (snapshot?.showsAITranslation ==
                        true
                    ) {
                        Text("AI", style = TextStyle(color = secondary, fontSize = 11.sp))
                    }
                }
                Spacer(GlanceModifier.height(Spacing.xs))
                if (snapshot == null) {
                    val message = if (locked) {
                        WidgetCopy.Key.dailyLocked
                    } else {
                        WidgetCopy.Key.dailyEmpty
                    }
                    Text(
                        WidgetCopy.text(message, locale),
                        modifier = GlanceModifier.fillMaxWidth(),
                        style = TextStyle(color = foreground, textAlign = alignment)
                    )
                } else {
                    Row(
                        GlanceModifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        snapshot.authenticityMark?.let { widgetAuthenticityDot(it) }?.let {
                            Image(
                                ImageProvider(it),
                                snapshot.sourceScope,
                                GlanceModifier.size(7.dp)
                            )
                            Spacer(GlanceModifier.width(5.dp))
                        }
                        Text(
                            snapshot.reference,
                            modifier = GlanceModifier.defaultWeight(),
                            style = TextStyle(
                                color = foreground,
                                fontSize = if (size ==
                                    DailyWidgetSize.COMPACT
                                ) {
                                    13.sp
                                } else {
                                    16.sp
                                },
                                fontWeight = FontWeight.Bold,
                                textAlign = alignment
                            ),
                            maxLines = 1
                        )
                    }
                    val showArabic =
                        snapshot.arabicVisible &&
                            (!snapshot.translationVisible || size == DailyWidgetSize.LARGE)
                    if (showArabic) {
                        Text(
                            snapshot.arabicText,
                            modifier = GlanceModifier.fillMaxWidth().defaultWeight(),
                            style = TextStyle(
                                color = foreground,
                                fontSize = if (size ==
                                    DailyWidgetSize.COMPACT
                                ) {
                                    12.sp
                                } else {
                                    15.sp
                                },
                                textAlign = TextAlign.Right
                            ),
                            maxLines = if (snapshot.translationVisible) 3 else size.previewLines
                        )
                    }
                    if (snapshot.translationVisible) {
                        Text(
                            snapshot.text,
                            modifier = GlanceModifier.fillMaxWidth().defaultWeight(),
                            style = TextStyle(
                                color = foreground,
                                fontSize = if (size ==
                                    DailyWidgetSize.COMPACT
                                ) {
                                    12.sp
                                } else {
                                    15.sp
                                },
                                textAlign = alignment
                            ),
                            maxLines = if (showArabic) 4 else size.previewLines
                        )
                    }
                }
            }
        }
    }
}

private enum class DailyWidgetSize(val previewLines: Int) { COMPACT(3), MEDIUM(5), LARGE(10) }

private fun dailyWidgetSize(size: androidx.compose.ui.unit.DpSize): DailyWidgetSize = when {
    size.height >= 250.dp || size.width >= 280.dp && size.height >= 188.dp -> DailyWidgetSize.LARGE
    size.width >= 220.dp || size.height >= 160.dp -> DailyWidgetSize.MEDIUM
    else -> DailyWidgetSize.COMPACT
}

internal fun widgetAuthenticityDot(mark: String): android.graphics.Bitmap? {
    val grade = com.hadithly.app.features.reader.ReaderGrade.from(mark)
    if (grade == com.hadithly.app.features.reader.ReaderGrade.OTHER) return null
    val color = com.hadithly.app.features.reader.gradeDotColor(grade, ThemeColors.Surface).toArgb()
    val bitmap = android.graphics.Bitmap.createBitmap(
        20,
        20,
        android.graphics.Bitmap.Config.ARGB_8888
    )
    android.graphics.Canvas(bitmap).drawCircle(
        10f,
        10f,
        9f,
        android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG).apply {
            this.color =
                color
        }
    )
    return bitmap
}

class DailyHadithWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget = DailyHadithWidget()
}

class ContinueReadingWidget : GlanceAppWidget() {
    override val sizeMode = SizeMode.Exact

    override suspend fun provideGlance(context: Context, id: GlanceId) {
        val locked = isLocked(context)
        val store = WidgetSnapshotStore(context)
        val initial = store.continueReading()
        val updates = store.observeContinue()
        val excerptUpdates = store.observeContinueExcerpt()
        val initialExcerpt = store.continueExcerpt()
        scheduleContinueExcerptExpiry(context, initialExcerpt?.expiresAt)
        val locales = widgetLocales()
        val initialLocale = locales.first()
        val app = context.applicationContext as HadithlyApplication
        val access = paidWidgetAccessFlow(app, store)
        val initialAccess = hasVerifiedWidgetAccess(app, store)
        provideContent {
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
            val foreground = ColorProvider(palette.foreground)
            val secondary = ColorProvider(palette.secondary)
            val cached by updates.collectAsState(initial)
            val cachedExcerpt by excerptUpdates.collectAsState(initialExcerpt)
            val fallbackLocale by locales.collectAsState(initialLocale)
            val observedAccess by access.collectAsState(initialAccess)
            val granted = observedAccess && hasVerifiedWidgetAccess(app, store)
            val snapshot = if (locked ||
                !granted
            ) {
                null
            } else {
                cached?.takeIf {
                    it.scope != null &&
                        it.scope == entitledReadingWidgetScope(app)
                }
            }
            val excerpt = if (snapshot ==
                null
            ) {
                null
            } else {
                visibleContinueExcerpt(app, snapshot, cachedExcerpt)
            }
            val copy = ContinueWidgetPresentation(
                reference = snapshot?.reference.orEmpty(),
                progressFraction = snapshot?.progressFraction,
                progressOrdinal = snapshot?.progressOrdinal,
                progressTotal = snapshot?.progressTotal,
                locale = snapshot?.locale ?: fallbackLocale
            )
            val alignment = if (copy.isRightToLeft) TextAlign.Right else TextAlign.Left
            val size = continueWidgetSize(LocalSize.current)
            val open = if (snapshot != null && !snapshot.unavailable) {
                GlanceModifier.clickable(
                    actionStartActivity(
                        ComponentName(context, ContinueWidgetEntryActivity::class.java)
                    )
                )
            } else {
                GlanceModifier.clickable(
                    actionStartActivity(
                        ComponentName(context, com.hadithly.app.MainActivity::class.java)
                    )
                )
            }
            Column(
                modifier = GlanceModifier.fillMaxSize()
                    .background(ImageProvider(artwork), ContentScale.FillBounds)
                    .then(open)
                    .padding(Spacing.md),
                verticalAlignment = Alignment.Top
            ) {
                Row(GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    Text(
                        copy.title,
                        modifier = GlanceModifier.defaultWeight(),
                        style = TextStyle(
                            color = secondary,
                            fontSize = 12.sp,
                            fontWeight = FontWeight.Medium,
                            textAlign = alignment
                        ),
                        maxLines = 1
                    )
                    if (excerpt?.translatedByAI ==
                        true
                    ) {
                        Text("AI", style = TextStyle(color = secondary, fontSize = 11.sp))
                    }
                }
                Spacer(GlanceModifier.height(6.dp))
                if (snapshot == null || snapshot.unavailable) {
                    val message = when {
                        !granted -> readingWidgetLabel(
                            context,
                            fallbackLocale,
                            com.hadithly.app.R.string.widget_requires_plus
                        )
                        locked -> copy.lockMessage
                        snapshot?.unavailable == true -> context.getString(
                            com.hadithly.app.R.string.continue_passage_unavailable
                        )
                        else -> copy.emptyMessage
                    }
                    Text(
                        message,
                        modifier = GlanceModifier.fillMaxWidth(),
                        style = TextStyle(color = foreground, textAlign = alignment)
                    )
                } else {
                    Row(
                        GlanceModifier.fillMaxWidth(),
                        verticalAlignment = Alignment.CenterVertically
                    ) {
                        excerpt?.authenticityMark?.let(::widgetAuthenticityDot)?.let {
                            Image(ImageProvider(it), excerpt.sourceScope, GlanceModifier.size(7.dp))
                            Spacer(GlanceModifier.width(5.dp))
                        }
                        Text(
                            copy.reference,
                            modifier = GlanceModifier.defaultWeight(),
                            style = TextStyle(
                                color = foreground,
                                fontSize = if (size ==
                                    ContinueWidgetSize.COMPACT
                                ) {
                                    13.sp
                                } else {
                                    16.sp
                                },
                                fontWeight = FontWeight.Bold,
                                textAlign = alignment
                            ),
                            maxLines = 1
                        )
                    }
                    if (excerpt != null) {
                        val translation = excerpt.translation
                        val arabic = excerpt.arabic
                        val both =
                            size == ContinueWidgetSize.LARGE && arabic != null &&
                                translation != null
                        if (arabic != null && (translation == null || both)) {
                            Text(
                                arabic,
                                modifier = GlanceModifier.fillMaxWidth().defaultWeight(),
                                style = TextStyle(
                                    color = foreground,
                                    fontSize = if (size ==
                                        ContinueWidgetSize.COMPACT
                                    ) {
                                        12.sp
                                    } else {
                                        15.sp
                                    },
                                    textAlign = TextAlign.Right
                                ),
                                maxLines = when (size) {
                                    ContinueWidgetSize.COMPACT -> 2
                                    ContinueWidgetSize.MEDIUM -> 4
                                    ContinueWidgetSize.LARGE -> if (both) 4 else 9
                                }
                            )
                        }
                        if (translation != null) {
                            Text(
                                translation,
                                modifier = GlanceModifier.fillMaxWidth().defaultWeight(),
                                style = TextStyle(
                                    color = foreground,
                                    fontSize = if (size ==
                                        ContinueWidgetSize.COMPACT
                                    ) {
                                        12.sp
                                    } else {
                                        15.sp
                                    },
                                    textAlign = if (LocaleFallback.isRTL(
                                            excerpt.locale
                                        )
                                    ) {
                                        TextAlign.Right
                                    } else {
                                        TextAlign.Left
                                    }
                                ),
                                maxLines = when (size) {
                                    ContinueWidgetSize.COMPACT -> 2
                                    ContinueWidgetSize.MEDIUM -> 4
                                    ContinueWidgetSize.LARGE -> if (both) 5 else 10
                                }
                            )
                        }
                    } else {
                        val progressLabel = copy.progressLabel
                            ?: copy.resumeText.takeIf { size == ContinueWidgetSize.COMPACT }
                        if (progressLabel != null) {
                            Text(
                                progressLabel,
                                modifier = GlanceModifier.fillMaxWidth(),
                                style = TextStyle(
                                    color = secondary,
                                    fontSize = 13.sp,
                                    textAlign = alignment
                                ),
                                maxLines = 2
                            )
                        }
                        if (size != ContinueWidgetSize.COMPACT &&
                            WidgetRefreshPolicy.isStale(snapshot.updatedAt)
                        ) {
                            Text(
                                copy.staleMessage,
                                modifier = GlanceModifier.fillMaxWidth(),
                                style = TextStyle(
                                    color = secondary,
                                    fontSize = 11.sp,
                                    textAlign = alignment
                                ),
                                maxLines = 1
                            )
                        }
                        Spacer(GlanceModifier.defaultWeight())
                    }
                    val progress = copy.progressFraction
                    if (progress != null && progress.isFinite() &&
                        size != ContinueWidgetSize.COMPACT
                    ) {
                        val strip = remember(progress, copy.isRightToLeft, palette) {
                            widgetProgressStrip(progress, copy.isRightToLeft, palette)
                        }
                        Image(
                            provider = ImageProvider(strip),
                            contentDescription = null,
                            modifier = GlanceModifier.fillMaxWidth().height(5.dp),
                            contentScale = ContentScale.FillBounds
                        )
                    }
                }
            }
        }
    }
}

internal fun widgetProgressStrip(
    fraction: Double,
    rtl: Boolean,
    palette: ReadingWidgetPalette? = null
): Bitmap {
    val width = 768
    val height = 12
    val image = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
    val painter = Canvas(image)
    val paint = Paint(Paint.ANTI_ALIAS_FLAG)
    paint.color = (palette?.secondary?.copy(alpha = .30f) ?: ThemeColors.SurfaceElevated).toArgb()
    val radius = height / 2f
    painter.drawRoundRect(0f, 0f, width.toFloat(), height.toFloat(), radius, radius, paint)
    val progress = fraction.coerceIn(0.0, 1.0).toFloat() * width
    if (progress > 0f) {
        if (rtl) painter.scale(-1f, 1f, width / 2f, radius)
        painter.clipRect(0f, 0f, progress, height.toFloat())
        paint.color = (palette?.accent ?: ThemeColors.TextPrimary).toArgb()
        painter.drawRoundRect(0f, 0f, width.toFloat(), height.toFloat(), radius, radius, paint)
    }
    return image
}

internal enum class ContinueWidgetSize(val referenceLines: Int, val detailLines: Int) {
    COMPACT(1, 1),
    MEDIUM(2, 2),
    LARGE(4, 2)
}

internal fun continueWidgetSize(size: DpSize): ContinueWidgetSize = when {
    size.height >= 250.dp -> ContinueWidgetSize.LARGE
    size.height >= 160.dp -> ContinueWidgetSize.MEDIUM
    else -> ContinueWidgetSize.COMPACT
}

fun continueWidgetTarget(entries: List<ProgressEntry>): ReaderOpenTarget? =
    latestContinueEntry(entries)?.let { ReaderOpenTarget.resume(it) }

internal fun continueWidgetTarget(
    entries: List<ProgressEntry>,
    guest: ReaderOpenTarget?
): ReaderOpenTarget? {
    val newest = latestContinueEntry(entries)
    val guestAt = guest?.guestPosition?.updatedAt?.toDouble()
    return if (guestAt != null && guestAt > (newest?.updatedAt ?: 0.0)) {
        guest
    } else {
        newest?.let { ReaderOpenTarget.resume(it) }
    }
}

internal fun HadithlyApplication.guestContinueWidgetTarget(
    entry: GuestContinueAccess.Entry?
): ReaderOpenTarget? {
    val current = entry ?: return null
    val position = guestContinue.targetFor(current) ?: return null
    val collectionName = (offline.curatedCollections() + Collections.all).firstOrNull {
        it.first == position.collectionId
    }?.second ?: position.collectionId
    return ReaderOpenTarget.guestResume(position, collectionName, current.epoch)
}

class ContinueReadingWidgetReceiver : GlanceAppWidgetReceiver() {
    override val glanceAppWidget = ContinueReadingWidget()
}

suspend fun refreshDailyWidgets(context: Context) {
    val widget = DailyHadithWidget()
    GlanceAppWidgetManager(context).getGlanceIds(DailyHadithWidget::class.java)
        .forEach { widget.update(context, it) }
}

suspend fun refreshContinueWidgets(context: Context) {
    val widget = ContinueReadingWidget()
    GlanceAppWidgetManager(context).getGlanceIds(ContinueReadingWidget::class.java)
        .forEach { widget.update(context, it) }
}
