package com.hadithly.app.features.onboarding

import android.content.Context
import android.util.AtomicFile
import android.view.HapticFeedbackConstants
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.MutableTransitionState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.animation.expandVertically
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.GenericShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Language
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.BlendMode
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.hideFromAccessibility
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import com.hadithly.app.BuildConfig
import com.hadithly.app.core.settings.performAppHapticFeedback
import com.hadithly.app.core.theme.ArabicTypefaces
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.HadithReadingText
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.LocalOnboardingGlassBackdrop
import com.hadithly.app.core.theme.OnboardingGlassLayer
import com.hadithly.app.core.theme.SemanticInk
import com.hadithly.app.core.theme.onboardingGlass
import com.hadithly.app.core.theme.rememberMotionAllowed
import java.io.File
import java.io.IOException
import java.security.MessageDigest
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit
import kotlin.coroutines.resume
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import okhttp3.Authenticator
import okhttp3.Call
import okhttp3.Callback
import okhttp3.CookieJar
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import org.json.JSONObject

// API-owner consent for owner-local private reading only; no edition is
// admitted to public distribution through this preview.
private object PreviewFawazReadingSource {
    internal data class Edition(
        val code: String,
        val translator: String?,
        val sha256: String,
        val publisherSourceUrl: String? = null
    ) {
        val url: String
            get() = "https://raw.githubusercontent.com/fawazahmed0/hadith-api/" +
                "df57907be35291c91ad6a6691180e22ca9920784/editions/$code-bukhari/69.min.json"
    }

    internal data class Record(val edition: Edition, val text: String)
    internal data class Pair(val arabic: Record, val translation: Record? = null)

    private val editions = mapOf(
        "ar" to
            Edition(
                "ara",
                null,
                "906f3e25696371cd0b4d8b0fc80e7f305b1e7113063685d66a4483dc45941e2e"
            ),
        "bn" to
            Edition(
                "ben",
                null,
                "7da8d6d08543724f6805e91e08d7bc15ebb158e2da5cfd0937dc7fdcac5cde6b"
            ),
        "en" to
            Edition(
                "eng",
                "Muhsin Khan",
                "6bb0d07a5943696e62c98b76ba1f837071781ab708f3713b56077fdc087d4777"
            ),
        "fr" to
            Edition(
                "fra",
                null,
                "54d1ef0880b3d33a7463fe839cee3c6abdc7e8e697ae5693d33d6ba039933e3b"
            ),
        "id" to
            Edition(
                "ind",
                null,
                "c0393f8501ad4cd19d86b3d766e8e93add0ad7d55a815979aadda1f96744777c"
            ),
        "ru" to Edition(
            "rus",
            "Abdullah Nirsha And Editors Of Daura.com",
            "1b0b5c981e9eb2243cbe9390541ce4dddab953472a77872c47b2eb609852bdf6",
            "https://isnad.link/book/sahih-al-buhari"
        ),
        "tr" to
            Edition(
                "tur",
                null,
                "ce989bb571b4858c61759f218d0e83d38329ee3bafeebbbc84c27ecb81190f76"
            ),
        "ur" to
            Edition("urd", null, "46ff9461f2250a4c7b6603415d273c2ebe37b1e5d76e85d2c045285900913d21")
    )
    private val records = ConcurrentHashMap<String, Record>()
    private val editionLocks = editions.keys.associateWith { Mutex() }
    private val client by lazy {
        OkHttpClient.Builder()
            .cookieJar(CookieJar.NO_COOKIES)
            .authenticator(Authenticator.NONE)
            .proxyAuthenticator(Authenticator.NONE)
            .cache(null)
            .followRedirects(false)
            .followSslRedirects(false)
            .retryOnConnectionFailure(false)
            .callTimeout(4, TimeUnit.SECONDS)
            .connectTimeout(3, TimeUnit.SECONDS)
            .readTimeout(3, TimeUnit.SECONDS)
            .build()
    }

    fun available(code: String): Boolean =
        BuildConfig.DEBUG && !BuildConfig.AUTOMATION && editions.containsKey(code)

    fun cachedPair(code: String, wantsTranslation: Boolean): Pair? {
        if (!available(code)) return null
        val original = records["ar"] ?: return null
        if (!wantsTranslation ||
            code == "ar"
        ) {
            return Pair(original, records[code].takeIf { code != "ar" })
        }
        return records[code]?.let { Pair(original, it) }
    }

    suspend fun pair(context: Context, code: String, wantsTranslation: Boolean): Pair? =
        coroutineScope {
            if (!available(code)) return@coroutineScope null
            cachedPair(code, wantsTranslation)?.let { return@coroutineScope it }
            if (!wantsTranslation ||
                code == "ar"
            ) {
                return@coroutineScope record(context, "ar")?.let { Pair(it) }
            }
            val original = async { record(context, "ar") }
            val translation = async { record(context, code) }
            val arabic = original.await() ?: return@coroutineScope null
            translation.await()?.let { Pair(arabic, it) }
        }

    // The reminder can be restored directly after process death; it must not
    // depend on the reader composable having appeared in the current process.
    fun cachedNotificationRecord(code: String): Record? =
        if (available(code)) records[code] else null

    suspend fun notificationRecord(context: Context, code: String): Record? = record(context, code)

    private suspend fun record(context: Context, code: String): Record? {
        if (!available(code)) return null
        return editionLocks.getValue(code).withLock {
            records[code]?.let { return@withLock it }
            val edition = editions.getValue(code)
            val file = File(
                context.applicationContext.noBackupFilesDir,
                "preview-fawaz-readings/${edition.code}-${edition.sha256}.json"
            )
            val cached = withContext(Dispatchers.IO) {
                runCatching {
                    if (file.length() >=
                        8192L
                    ) {
                        null
                    } else {
                        decode(edition, AtomicFile(file).readFully())
                    }
                }.getOrNull()
            }
            if (cached != null) {
                records[code] = cached
                return@withLock cached
            }

            val bytes = fetch(edition) ?: return@withLock null
            val row = runCatching { decode(edition, bytes) }.getOrNull() ?: return@withLock null
            records[code] = row
            // Only the exact pinned response is stored. It remains in the app's
            // private non-backed-up owner-preview cache and is reverified on read.
            // No unverified text or public-catalog admission is created here.
            withContext(Dispatchers.IO) {
                runCatching {
                    file.parentFile?.mkdirs()
                    val cache = AtomicFile(file)
                    val output = cache.startWrite()
                    try {
                        output.write(bytes)
                        cache.finishWrite(output)
                    } catch (error: IOException) {
                        cache.failWrite(output)
                        throw error
                    }
                }
            }
            row
        }
    }

    private suspend fun fetch(edition: Edition): ByteArray? =
        suspendCancellableCoroutine { continuation ->
            val request = Request.Builder().url(edition.url).build()
            val call = client.newCall(request)
            continuation.invokeOnCancellation { call.cancel() }
            call.enqueue(object : Callback {
                override fun onFailure(call: Call, e: IOException) {
                    if (continuation.isActive) continuation.resume(null)
                }

                override fun onResponse(call: Call, response: Response) {
                    val bytes = runCatching {
                        response.use {
                            if (!it.isSuccessful) return@use null
                            val body = it.body ?: return@use null
                            if (body.contentLength() >= 8192L) return@use null
                            val source = body.source()
                            if (source.request(8192L)) null else source.readByteArray()
                        }
                    }.getOrNull()
                    if (continuation.isActive) continuation.resume(bytes)
                }
            })
        }

    private fun decode(edition: Edition, bytes: ByteArray): Record? {
        if (bytes.size >= 8_192) return null
        val sha = MessageDigest.getInstance("SHA-256").digest(bytes)
            .joinToString("") { "%02x".format(Locale.ROOT, it.toInt() and 0xff) }
        if (sha != edition.sha256) return null
        val rows = JSONObject(bytes.toString(Charsets.UTF_8)).getJSONArray("hadiths")
        if (rows.length() != 1) return null
        val row = rows.getJSONObject(0)
        val reference = row.getJSONObject("reference")
        if (row.getInt("hadithnumber") != 69 || row.getInt("arabicnumber") != 69 ||
            reference.getInt("book") != 3 || reference.getInt("hadith") != 11
        ) {
            return null
        }
        val text = row.getString("text")
        return text.takeIf { it.isNotBlank() }?.let { Record(edition, it) }
    }
}

/** Deliberately compiled only in the owner/debug build type. */
internal object OwnerReadingPreview {
    fun available(locale: String): Boolean = PreviewFawazReadingSource.available(locale)

    fun cachedNotification(locale: String): OwnerReadingNotification? =
        PreviewFawazReadingSource.cachedNotificationRecord(locale)?.let(::notification)

    suspend fun notification(context: Context, locale: String): OwnerReadingNotification? =
        PreviewFawazReadingSource.notificationRecord(context, locale)?.let(::notification)

    private fun notification(record: PreviewFawazReadingSource.Record) =
        OwnerReadingNotification(record.text, "Sahih al-Bukhari 69")

    @OptIn(ExperimentalMaterial3Api::class)
    @Composable
    fun Content(
        enabled: Boolean,
        readingLanguage: String,
        uiLocale: String,
        showsArabic: Boolean,
        showsTranslation: Boolean,
        fallback: @Composable () -> Unit
    ) {
        val colors = LocalHadithlyColors.current
        val context = LocalContext.current.applicationContext
        val view = LocalView.current
        var showingSources by remember { mutableStateOf(false) }
        val ownerSourceAvailable = enabled && available(readingLanguage)
        var pair by remember(readingLanguage, showsTranslation, ownerSourceAvailable) {
            mutableStateOf(
                if (ownerSourceAvailable) {
                    PreviewFawazReadingSource.cachedPair(
                        readingLanguage,
                        showsTranslation
                    )
                } else {
                    null
                }
            )
        }
        var loading by remember(readingLanguage, showsTranslation, ownerSourceAvailable) {
            mutableStateOf(pair == null && ownerSourceAvailable)
        }
        LaunchedEffect(readingLanguage, showsTranslation, ownerSourceAvailable) {
            if (pair == null && ownerSourceAvailable) {
                pair = PreviewFawazReadingSource.pair(context, readingLanguage, showsTranslation)
            }
            loading = false
        }
        val current = pair
        when {
            loading -> Box(
                Modifier.fillMaxWidth().padding(horizontal = 24.dp)
                    .onboardingGlass(ChromeShapes.panel).padding(28.dp),
                contentAlignment = Alignment.Center
            ) {
                val loadingLabel = PreviewOnboardingCopy.get("Loading…", uiLocale)
                CircularProgressIndicator(
                    modifier = Modifier.semantics { contentDescription = loadingLabel },
                    color = colors.textPrimary
                )
            }
            current != null -> PreviewReadingViewport {
                PreviewPublisherCard(current, readingLanguage, showsArabic, showsTranslation) {
                    view.performAppHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                    showingSources = true
                }
            }
            else -> fallback()
        }
        if (showingSources && current != null) {
            ModalBottomSheet(
                onDismissRequest = { showingSources = false },
                containerColor = colors.surface,
                contentColor = colors.textPrimary
            ) {
                PreviewPublisherSources(current, showsTranslation, uiLocale)
            }
        }
    }
}

@Composable
private fun PreviewReadingViewport(content: @Composable () -> Unit) {
    val scroll = rememberScrollState()
    val needsFade by remember { derivedStateOf { scroll.maxValue in 1 until Int.MAX_VALUE } }
    BoxWithConstraints(Modifier.fillMaxSize().padding(horizontal = 24.dp)) {
        val viewport = maxHeight
        val fade = if (needsFade) {
            Modifier.graphicsLayer {
                compositingStrategy = CompositingStrategy.Offscreen
            }.drawWithContent {
                drawContent()
                val edge = (12.dp.toPx() / size.height).coerceIn(0f, .25f)
                drawRect(
                    Brush.verticalGradient(
                        0f to Color.Transparent,
                        edge to Color.Black,
                        1f - edge to Color.Black,
                        1f to Color.Transparent
                    ),
                    blendMode = BlendMode.DstIn
                )
            }
        } else {
            Modifier
        }
        Column(
            Modifier.fillMaxWidth().then(fade).verticalScroll(scroll).heightIn(min = viewport),
            verticalArrangement = Arrangement.Center
        ) {
            Spacer(Modifier.height(12.dp))
            content()
            Spacer(Modifier.height(12.dp))
        }
    }
}

@Composable
private fun PreviewPublisherCard(
    pair: PreviewFawazReadingSource.Pair,
    code: String,
    showsArabic: Boolean,
    showsTranslation: Boolean,
    openSources: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    val motion = rememberMotionAllowed()
    val easing = CubicBezierEasing(.25f, .46f, .3f, 1f)
    val sourceStyle = ChromeType.label.copy(fontSize = 13.sp, lineHeight = 18.sp)
    val interaction = remember { MutableInteractionSource() }
    Column(
        Modifier.fillMaxWidth().onboardingGlass(ChromeShapes.panel)
            .padding(horizontal = 16.dp).padding(top = 8.dp, bottom = 16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Row(
                Modifier.weight(1f).heightIn(min = 48.dp)
                    .clickable(
                        interactionSource = interaction,
                        indication = null,
                        role = Role.Button,
                        onClick = openSources
                    )
                    .testTag("onboarding.readingReference"),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(8.dp)
            ) {
                Box(
                    Modifier.size(
                        8.dp
                    ).background(SemanticInk.sahih.on(colors.background), ChromeShapes.pill)
                )
                Text(
                    "Bukhari – 69",
                    style = sourceStyle.copy(fontWeight = FontWeight.SemiBold),
                    color = colors.textPrimary
                )
            }
            Text(
                "F",
                style = sourceStyle.copy(fontWeight = FontWeight.Medium),
                color = colors.textSecondary,
                modifier = Modifier.semantics { contentDescription = "Fawaz Hadith API" }
                    .testTag("onboarding.fawazSourceLabel")
            )
        }
        Column(
            Modifier.fillMaxWidth().testTag("onboarding.dailyText"),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            val enter = expandVertically(tween(if (motion) 260 else 0, easing = easing)) +
                fadeIn(
                    tween(
                        if (motion) 220 else 0,
                        delayMillis = if (motion) 75 else 0,
                        easing = easing
                    )
                )
            val exit =
                shrinkVertically(
                    tween(
                        if (motion) 260 else 0,
                        delayMillis = if (motion) 65 else 0,
                        easing = easing
                    )
                ) +
                    fadeOut(tween(if (motion) 160 else 0, easing = easing))
            AnimatedVisibility(showsArabic, enter = enter, exit = exit) {
                HadithReadingText(
                    pair.arabic.text,
                    null,
                    "ar",
                    colors.textPrimary,
                    arabicFontSize = 29.sp,
                    arabicLineHeight = 43.sp
                )
            }
            val translation = pair.translation
            if (translation != null) {
                AnimatedVisibility(showsTranslation, enter = enter, exit = exit) {
                    AnimatedContent(
                        targetState = PreviewTranslationDisplay(code, translation.text),
                        transitionSpec = {
                            (
                                fadeIn(
                                    tween(
                                        if (motion) 220 else 0,
                                        delayMillis = if (motion) 70 else 0,
                                        easing = easing
                                    )
                                )
                                    togetherWith
                                    fadeOut(tween(if (motion) 150 else 0, easing = easing))
                                )
                                .using(SizeTransform(clip = false))
                        },
                        label = "reading translation"
                    ) { displayed ->
                        HadithReadingText(
                            "",
                            displayed.text,
                            displayed.locale,
                            colors.textPrimary,
                            arabicVisible = false,
                            translationVisible = true,
                            translationFontSize = 20.sp,
                            translationLineHeight = 30.sp
                        )
                    }
                }
            }
        }
    }
}

private data class PreviewTranslationDisplay(val locale: String, val text: String)

@Composable
private fun PreviewPublisherSources(
    pair: PreviewFawazReadingSource.Pair,
    showsTranslation: Boolean,
    uiLocale: String
) {
    val colors = LocalHadithlyColors.current
    val uri = LocalUriHandler.current
    Column(
        Modifier.fillMaxWidth().heightIn(max = 500.dp).verticalScroll(rememberScrollState())
            .padding(horizontal = 24.dp, vertical = 16.dp),
        verticalArrangement = Arrangement.spacedBy(12.dp)
    ) {
        Text(PreviewOnboardingCopy.get("Sources", uiLocale), style = ChromeType.title)
        Text("Sahih al-Bukhari 69", style = ChromeType.section)
        Text(PreviewOnboardingCopy.get("Original source", uiLocale), style = ChromeType.section)
        TextButton(onClick = { uri.openUri(pair.arabic.edition.url) }) {
            Text("Fawaz Hadith API — ara-bukhari 69", color = colors.textPrimary)
        }
        if (showsTranslation) {
            pair.translation?.let { record ->
                Text(
                    PreviewOnboardingCopy.get("Translation source", uiLocale),
                    style = ChromeType.section
                )
                TextButton(onClick = { uri.openUri(record.edition.url) }) {
                    Text(
                        "Fawaz Hadith API — ${record.edition.code}-bukhari 69",
                        color = colors.textPrimary
                    )
                }
                Text(
                    record.edition.translator
                        ?: PreviewOnboardingCopy.get("Unknown translator", uiLocale),
                    style = ChromeType.caption,
                    color = colors.textSecondary
                )
                record.edition.publisherSourceUrl?.let { source ->
                    TextButton(onClick = { uri.openUri(source) }) {
                        Text("isnad.link", color = colors.textPrimary, style = ChromeType.caption)
                    }
                }
            }
        }
    }
}
