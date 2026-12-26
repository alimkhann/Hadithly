package com.hadithly.app

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.speech.RecognizerIntent
import android.view.PixelCopy
import android.view.WindowManager
import androidx.activity.compose.LocalActivity
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.Image
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.AddPhotoAlternate
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.MicNone
import androidx.compose.material.icons.filled.VideoLibrary
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledTonalIconButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Switch
import androidx.compose.material3.SwitchDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.clerk.api.Clerk
import com.hadithly.app.core.data.LibrarySyncSession
import com.hadithly.app.core.data.SupportedLanguages
import com.hadithly.app.core.preferences.LocaleFallback
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.session.currentLibrarySession
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.FloatingSheet
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.floatingSheetScrollEdge
import com.hadithly.app.core.theme.sheetCloseGlass
import com.hadithly.app.features.library.readerCatalogRows
import com.hadithly.app.features.settings.SettingsLinks
import java.io.File
import java.util.concurrent.atomic.AtomicReference
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

internal class ShakeDetector {
    private var lastPeak = -1L
    private var peaks = 0
    private var resting = true

    fun shake(timeMs: Long, accelerationSquared: Float): Boolean {
        if (accelerationSquared < 225f) resting = true
        if (!resting || accelerationSquared < 625f) return false
        resting = false
        if (lastPeak >= 0 && timeMs - lastPeak < 80) return false
        if (timeMs - lastPeak > 450) peaks = 0
        lastPeak = timeMs
        if (++peaks < 3) return false
        peaks = 0
        return true
    }
}

internal enum class FeedbackEntry { Settings, Shake, Manual, Translation }

internal class FeedbackAttachment<T>(
    val entry: FeedbackEntry,
    private val discard: (T) -> Unit = {
    }
) {
    val capturesWindow get() = entry == FeedbackEntry.Shake
    var items by mutableStateOf<List<T>>(emptyList())
        private set
    var pending by mutableStateOf<Any?>(null)
        private set
    var failed by mutableStateOf(false)
        private set

    fun begin(): Any = Any().also {
        pending = it
        failed = false
    }

    fun finish(token: Any, result: T?, accepts: (List<T>) -> Boolean = { true }) {
        if (pending !== token) {
            result?.let(discard)
            return
        }
        pending = null
        if (result != null && accepts(items + result)) {
            items = items + result
            failed = false
        } else {
            result?.let(discard)
            failed = true
        }
    }

    fun cancel(token: Any) {
        if (pending === token) {
            pending = null
            failed = false
        }
    }
    fun remove(item: T) {
        items = items - item
        discard(item)
        failed = false
    }
    fun clear() {
        pending = null
        val removed = items
        items = emptyList()
        removed.forEach(discard)
        failed = false
    }
}

private class FeedbackDraft(
    val entry: FeedbackEntry,
    val session: LibrarySyncSession?,
    val target: TranslationFeedbackTarget? = null
) {
    val attachments = FeedbackAttachment<FeedbackMedia>(entry, FeedbackMedia::discard)
    val identity = FeedbackAttemptIdentity()
}

private class FeedbackControls(
    context: Context,
    val open: (FeedbackEntry, TranslationFeedbackTarget?) -> Unit
) {
    private val prefs = context.getSharedPreferences("feedback", Context.MODE_PRIVATE)
    var enabled by mutableStateOf(prefs.getBoolean("shake", true))
        private set

    fun updateEnabled(value: Boolean) {
        enabled = value
        prefs.edit().putBoolean("shake", value).apply()
    }

    @Composable
    fun Toggle(interactive: Boolean) {
        ListItem(
            headlineContent = { Text(stringResource(R.string.beta_shake)) },
            supportingContent = { Text(stringResource(R.string.beta_hint)) },
            trailingContent = {
                val ink = MaterialTheme.colorScheme.onSurface
                Switch(
                    checked = enabled,
                    onCheckedChange = null,
                    enabled = interactive,
                    colors = SwitchDefaults.colors(
                        uncheckedThumbColor = ink,
                        uncheckedTrackColor = ink.copy(alpha = 0.15f),
                        uncheckedBorderColor = ink.copy(alpha = 0.65f)
                    )
                )
            },
            modifier = Modifier.clip(
                MaterialTheme.shapes.extraLarge
            ).testTag("settings.feedback.shake")
                .toggleable(value = enabled, enabled = interactive, role = Role.Switch) {
                    updateEnabled(it)
                },
            colors = ListItemDefaults.colors(
                containerColor = MaterialTheme.colorScheme.surfaceContainerHigh
            )
        )
    }
}

private val LocalFeedback = staticCompositionLocalOf<FeedbackControls?> { null }
internal val LocalFeedbackInProgress = staticCompositionLocalOf { false }

internal data class FeedbackSettingsAccess(
    val enabled: Boolean,
    val setEnabled: (Boolean) -> Unit,
    val report: () -> Unit,
    val feedback: () -> Unit,
    val translation: (TranslationFeedbackTarget?) -> Unit
)

@Composable
internal fun feedbackSettingsAccess(): FeedbackSettingsAccess? {
    val controls = LocalFeedback.current ?: return null
    return FeedbackSettingsAccess(
        controls.enabled,
        controls::updateEnabled,
        {
            controls.open(FeedbackEntry.Settings, null)
        },
        {
            controls.open(FeedbackEntry.Manual, null)
        },
        { controls.open(FeedbackEntry.Translation, it) }
    )
}

@Composable
internal fun BetaFeedbackHost(active: Boolean, content: @Composable () -> Unit) {
    val destination = remember { configuredFeedbackDestination() }
    if (destination == null) {
        content()
        return
    }
    val view = LocalView.current
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val isActive by rememberUpdatedState(active)
    val clerkSession by Clerk.sessionFlow.collectAsStateWithLifecycle()
    val clerkInitialized by Clerk.isInitialized.collectAsStateWithLifecycle()
    LaunchedEffect(context) {
        withContext(Dispatchers.IO) {
            val expires = System.currentTimeMillis() - ATTACHMENT_LIFETIME
            File(context.cacheDir, "feedback").listFiles()?.filter {
                it.lastModified() < expires
            }?.forEach { it.delete() }
        }
    }
    var draft by remember { mutableStateOf<FeedbackDraft?>(null) }
    val window = LocalActivity.current?.window
    var capturing by remember { mutableStateOf(false) }
    var alive by remember { mutableStateOf(true) }
    var accountEpoch by remember { mutableStateOf(0L) }
    DisposableEffect(view) {
        onDispose {
            alive = false
            draft?.attachments?.clear()
        }
    }
    LaunchedEffect(clerkSession, clerkInitialized) {
        accountEpoch++
        val open = draft
        if (open != null &&
            open.session != currentLibrarySession()
        ) {
            open.attachments.clear()
            draft = null
        }
    }
    val controls = remember(view, window, destination) {
        FeedbackControls(context) { entry, target ->
            if (alive && isActive && draft == null && !capturing &&
                (entry != FeedbackEntry.Shake || view.hasWindowFocus())
            ) {
                val newDraft = FeedbackDraft(entry, currentLibrarySession(), target)
                val capturedEpoch = accountEpoch
                val attachment = newDraft.attachments
                val canCapture =
                    attachment.capturesWindow && window != null && view.width > 0 &&
                        view.height > 0 &&
                        view.width.toLong() * view.height <= 16_000_000 &&
                        window.attributes.flags and WindowManager.LayoutParams.FLAG_SECURE == 0
                if (!canCapture) {
                    draft = newDraft
                } else {
                    capturing = true
                    val token = attachment.begin()
                    val image = Bitmap.createBitmap(
                        view.width,
                        view.height,
                        Bitmap.Config.ARGB_8888
                    )
                    try {
                        PixelCopy.request(window, image, { status ->
                            if (!alive || !view.hasWindowFocus() || !isActive ||
                                accountEpoch != capturedEpoch ||
                                currentLibrarySession() != newDraft.session
                            ) {
                                capturing = false
                                image.recycle()
                                attachment.clear()
                            } else {
                                val prepared = AtomicReference<FeedbackMedia?>()
                                scope.launch {
                                    try {
                                        val media = withContext(Dispatchers.IO) {
                                            try {
                                                if (status ==
                                                    PixelCopy.SUCCESS
                                                ) {
                                                    encodeFeedbackPhoto(
                                                        context,
                                                        image
                                                    ).also(prepared::set)
                                                } else {
                                                    null
                                                }
                                            } finally {
                                                image.recycle()
                                            }
                                        }
                                        if (alive && isActive && accountEpoch == capturedEpoch &&
                                            currentLibrarySession() == newDraft.session
                                        ) {
                                            attachment.finish(token, media) {
                                                feedbackMediaAllowed(it, destination.totalLimit)
                                            }
                                            prepared.set(null)
                                            draft = newDraft
                                        }
                                    } finally {
                                        prepared.getAndSet(null)?.discard()
                                        capturing =
                                            false
                                    }
                                }
                            }
                        }, view.handler)
                    } catch (
                        _: IllegalArgumentException
                    ) {
                        image.recycle()
                        capturing = false
                        attachment.clear()
                        draft =
                            newDraft
                    }
                }
            }
        }
    }
    CompositionLocalProvider(
        LocalFeedback provides controls,
        LocalFeedbackInProgress provides (draft != null || capturing),
        content = content
    )
    if (active && controls.enabled && draft == null && !capturing) {
        LifecycleResumeEffect(view) {
            val sensors = context.getSystemService(SensorManager::class.java)
            val detector = ShakeDetector()
            val listener = object : SensorEventListener {
                override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
                override fun onSensorChanged(event: SensorEvent) {
                    val (x, y, z) = event.values
                    if (detector.shake(
                            event.timestamp / 1_000_000,
                            x * x + y * y + z * z
                        )
                    ) {
                        controls.open(FeedbackEntry.Shake, null)
                    }
                }
            }
            sensors.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)?.let {
                sensors.registerListener(listener, it, SensorManager.SENSOR_DELAY_GAME)
            }
            onPauseOrDispose { sensors.unregisterListener(listener) }
        }
    }
    draft?.let { open ->
        key(open) {
            val close: () -> Unit = {
                open.attachments.clear()
                if (draft === open) draft = null
            }
            if (open.entry == FeedbackEntry.Manual ||
                open.entry == FeedbackEntry.Translation
            ) {
                ManualFeedbackSheet(open, destination, close)
            } else {
                FeedbackSheet(open, destination, controls, close)
            }
        }
    }
}

@Composable
private fun ManualFeedbackSheet(
    draft: FeedbackDraft,
    destination: FeedbackDestination,
    close: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    val context = LocalContext.current
    val coroutine = rememberCoroutineScope()
    val transport = remember(destination, context) { FeedbackTransport(destination, context) }
    val isTranslation = draft.entry == FeedbackEntry.Translation
    val app = HadithlyApplication.instance()
    val catalogRevision by app.offline.revision.collectAsStateWithLifecycle()
    val catalog =
        remember(catalogRevision) {
            readerCatalogRows(
                app.offline.curatedCollections(),
                app.offline.usesAuthoritativeReaderCatalog
            ).map {
                it.second
            }.distinct()
        }
    var collection by remember { mutableStateOf("") }
    var reference by remember { mutableStateOf("") }
    var locale by remember {
        mutableStateOf(
            LocaleFallback.canonicalizeLocaleTag(
                app.preferences.preferences.value.translationLocale
            )
                ?: "en"
        )
    }
    var useManualReference by remember { mutableStateOf(false) }
    var collectionMenu by remember { mutableStateOf(false) }
    var localeMenu by remember { mutableStateOf(false) }
    var subject by remember { mutableStateOf("") }
    var message by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var accepted by remember { mutableStateOf(false) }
    var failed by remember { mutableStateOf(false) }
    var referenceUnavailable by remember { mutableStateOf(false) }
    // An ambiguous outcome keeps the translation draft unchanged for idempotent retry.
    val retryUnchanged = isTranslation && failed && !referenceUnavailable
    FloatingSheet(fraction = .90f, onDismiss = close, fitContent = true, shouldDismiss = {
        !busy
    }) { dismiss, _ ->
        val focus = LocalFocusManager.current
        val keyboard = LocalSoftwareKeyboardController.current
        val subjectFocus = remember { FocusRequester() }
        val messageFocus = remember { FocusRequester() }
        val scroll = rememberScrollState()
        LaunchedEffect(subjectFocus) {
            if (isTranslation) {
                if (draft.target != null) {
                    messageFocus.requestFocus()
                    keyboard?.show()
                }
            } else {
                subjectFocus.requestFocus()
                keyboard?.show()
            }
        }
        Column(
            Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                Text(
                    if (isTranslation) {
                        nativeText(
                            "Report a translation issue"
                        )
                    } else {
                        stringResource(R.string.feedback_manual_title)
                    },
                    style = ChromeType.title,
                    modifier = Modifier.weight(1f).semantics { heading() }
                )
                IconButton(
                    onClick = {
                        focus.clearFocus(force = true)
                        dismiss()
                    },
                    enabled = !busy,
                    modifier = Modifier.size(
                        44.dp
                    ).sheetCloseGlass().testTag("feedback.manual.close")
                ) {
                    Icon(Icons.Default.Close, stringResource(android.R.string.cancel))
                }
            }
            if (accepted) {
                Text(
                    stringResource(
                        if (isTranslation) {
                            R.string.beta_submitted
                        } else {
                            R.string.feedback_manual_sent
                        }
                    ),
                    style = ChromeType.body,
                    modifier = Modifier.testTag("feedback.manual.sent")
                )
            } else {
                Column(
                    Modifier.fillMaxWidth().weight(
                        1f,
                        fill = false
                    ).floatingSheetScrollEdge(scroll).verticalScroll(scroll),
                    verticalArrangement = Arrangement.spacedBy(12.dp)
                ) {
                    if (isTranslation) {
                        val target = draft.target
                        if (target != null) {
                            Text(
                                target.display,
                                style = ChromeType.body,
                                modifier = Modifier.testTag("feedback.translation.reference")
                            )
                            target.source?.takeUnless {
                                useManualReference
                            }?.let {
                                Text(it, style = ChromeType.caption, color = colors.textSecondary)
                            }
                            if (useManualReference) {
                                Text(
                                    stringResource(R.string.feedback_translation_manual_reference),
                                    style = ChromeType.caption,
                                    color = colors.textSecondary
                                )
                            }
                        } else {
                            OutlinedTextField(
                                collection,
                                {
                                    if (it.codePointCount(0, it.length) <=
                                        120 &&
                                        !it.contains('\n')
                                    ) {
                                        collection = it
                                    }
                                },
                                label = {
                                    Text(stringResource(R.string.feedback_translation_collection))
                                },
                                enabled =
                                !busy && !retryUnchanged,
                                singleLine = true,
                                shape = RoundedCornerShape(20.dp),
                                modifier = Modifier.fillMaxWidth().testTag(
                                    "feedback.translation.collection"
                                )
                            )
                            if (catalog.isNotEmpty()) {
                                Box {
                                    TextButton(
                                        onClick = { collectionMenu = true },
                                        enabled =
                                        !busy && !retryUnchanged
                                    ) {
                                        Text(
                                            stringResource(
                                                R.string.feedback_translation_choose_collection
                                            )
                                        )
                                    }
                                    DropdownMenu(expanded = collectionMenu, onDismissRequest = {
                                        collectionMenu =
                                            false
                                    }) {
                                        catalog.forEach { name ->
                                            DropdownMenuItem(text = { Text(name) }, onClick = {
                                                collection =
                                                    name
                                                collectionMenu = false
                                            })
                                        }
                                    }
                                }
                            }
                            OutlinedTextField(
                                reference,
                                {
                                    if (it.codePointCount(0, it.length) <=
                                        120 &&
                                        !it.contains('\n')
                                    ) {
                                        reference = it
                                    }
                                },
                                label = { Text(nativeText("Hadith number")) },
                                enabled =
                                !busy && !retryUnchanged,
                                singleLine = true,
                                shape = RoundedCornerShape(20.dp),
                                modifier = Modifier.fillMaxWidth().testTag(
                                    "feedback.translation.number"
                                )
                            )
                            Box {
                                val languages = (
                                    SupportedLanguages.all +
                                        listOf(
                                            locale to
                                                java.util.Locale.forLanguageTag(
                                                    locale
                                                ).getDisplayName(
                                                    java.util.Locale.forLanguageTag(locale)
                                                )
                                        )
                                    ).distinctBy {
                                    it.first
                                }
                                TextButton(
                                    onClick = { localeMenu = true },
                                    enabled =
                                    !busy && !retryUnchanged,
                                    modifier = Modifier.testTag("feedback.translation.language")
                                ) {
                                    Text(
                                        stringResource(
                                            R.string.feedback_translation_language,
                                            languages.first {
                                                it.first ==
                                                    locale
                                            }.second
                                        )
                                    )
                                }
                                DropdownMenu(expanded = localeMenu, onDismissRequest = {
                                    localeMenu =
                                        false
                                }) {
                                    languages.forEach { (code, name) ->
                                        DropdownMenuItem(text = { Text(name) }, onClick = {
                                            locale =
                                                code
                                            localeMenu = false
                                        })
                                    }
                                }
                            }
                        }
                    } else {
                        OutlinedTextField(
                            subject,
                            onValueChange = { next ->
                                if (!next.contains('\n') && !next.contains('\r') &&
                                    next.codePointCount(0, next.length) <= 120
                                ) {
                                    subject = next
                                }
                            },
                            label = { Text(stringResource(R.string.feedback_manual_subject)) },
                            placeholder = {
                                Text(stringResource(R.string.feedback_manual_subject_hint))
                            },
                            enabled = !busy, singleLine = true, shape = RoundedCornerShape(20.dp),
                            modifier = Modifier.fillMaxWidth().focusRequester(
                                subjectFocus
                            ).testTag("feedback.manual.subject"),
                            keyboardOptions = KeyboardOptions(imeAction = ImeAction.Next),
                            keyboardActions = KeyboardActions(onNext = {
                                messageFocus.requestFocus()
                            })
                        )
                    }
                    OutlinedTextField(
                        message,
                        onValueChange = { next ->
                            if (next.codePointCount(0, next.length) <=
                                FEEDBACK_TEXT_LIMIT
                            ) {
                                message = next
                            }
                        },
                        label = { Text(stringResource(R.string.feedback_manual_message)) },
                        placeholder = {
                            Text(
                                stringResource(
                                    if (isTranslation) {
                                        R.string.feedback_translation_message_hint
                                    } else {
                                        R.string.feedback_manual_message_hint
                                    }
                                )
                            )
                        },
                        enabled = !busy && !retryUnchanged, minLines = 3, maxLines = 6,
                        shape = RoundedCornerShape(
                            20.dp
                        ),
                        modifier = Modifier.fillMaxWidth().focusRequester(
                            messageFocus
                        ).testTag("feedback.manual.message")
                    )
                    Text(
                        stringResource(R.string.feedback_manual_privacy),
                        style = ChromeType.caption,
                        color = colors.textSecondary
                    )
                    if (failed) {
                        Text(
                            stringResource(R.string.beta_submit_failed),
                            color = MaterialTheme.colorScheme.error
                        )
                        if (referenceUnavailable && draft.target?.manualFallback != null &&
                            !useManualReference
                        ) {
                            TextButton(onClick = {
                                useManualReference = true
                                failed = false
                                referenceUnavailable = false
                            }) {
                                Text(stringResource(R.string.feedback_translation_manual_reference))
                            }
                        }
                    }
                }
            }
            val translation = if (isTranslation) {
                (draft.target?.let { if (useManualReference) it.manualFallback else it.reference })
                    ?: TranslationFeedbackReference.Manual(
                        collection.trim(),
                        reference.trim(),
                        locale
                    )
            } else {
                null
            }
            val payload = if (isTranslation) {
                translation?.wire()?.let {
                    translationFeedbackReason(message)
                }
            } else {
                manualFeedbackMessage(subject, message)
            }
            Button(
                onClick = {
                    focus.clearFocus(force = true)
                    if (accepted) {
                        dismiss()
                    } else if (payload != null && !busy &&
                        currentLibrarySession() == draft.session
                    ) {
                        val title = subject.trim()
                        val body = message.trim()
                        val identity = if (translation !=
                            null
                        ) {
                            "${translation.wire()}\n$body"
                        } else {
                            manualFeedbackMessage(title, body)
                                ?: return@Button
                        }
                        busy = true
                        failed = false
                        referenceUnavailable = false
                        coroutine.launch {
                            try {
                                val media = emptyList<FeedbackMedia>()
                                transport.submit(
                                    draft.identity.requestId(identity, media),
                                    body,
                                    media,
                                    true,
                                    draft.session,
                                    subject = title.takeUnless {
                                        isTranslation
                                    },
                                    translation = translation
                                ) {}
                                if (currentLibrarySession() == draft.session) accepted = true
                            } catch (
                                cancelled: CancellationException
                            ) {
                                throw cancelled
                            } catch (
                                _: FeedbackReferenceUnavailable
                            ) {
                                failed = true
                                referenceUnavailable =
                                    true
                            } catch (_: Exception) {
                                failed = true
                            } finally {
                                busy = false
                            }
                        }
                    }
                },
                enabled = accepted || payload != null && !busy,
                modifier = Modifier.fillMaxWidth().heightIn(
                    min = 48.dp
                ).testTag("feedback.manual.send")
            ) {
                if (busy) {
                    CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
                } else {
                    Text(
                        stringResource(
                            if (accepted) R.string.beta_done else R.string.feedback_manual_send
                        )
                    )
                }
            }
        }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun FeedbackSheet(
    draft: FeedbackDraft,
    destination: FeedbackDestination,
    controls: FeedbackControls,
    close: () -> Unit
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val attachment = draft.attachments
    val haptics = LocalHapticFeedback.current
    val transport = remember(destination, context) { FeedbackTransport(destination, context) }
    var consent by remember { mutableStateOf(false) }
    var accepted by remember { mutableStateOf<String?>(null) }
    var text by remember { mutableStateOf("") }
    var busy by remember { mutableStateOf(false) }
    var progress by remember { mutableStateOf(0f) }
    var voiceUnavailable by remember { mutableStateOf(false) }
    val dictate =
        rememberLauncherForActivityResult(
            ActivityResultContracts.StartActivityForResult()
        ) { result ->
            if (result.resultCode == android.app.Activity.RESULT_OK) {
                val words = result.data?.getStringArrayListExtra(
                    RecognizerIntent.EXTRA_RESULTS
                )?.firstOrNull()
                if (!words.isNullOrBlank()) {
                    text = appendDictation(text, words)
                    consent = false
                } else {
                    voiceUnavailable = true
                }
            }
        }
    var confirmVoice by remember { mutableStateOf(false) }
    fun startDictation() {
        confirmVoice = false
        voiceUnavailable = false
        val speech = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).apply {
            putExtra(
                RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                RecognizerIntent.LANGUAGE_MODEL_FREE_FORM
            )
            putExtra(RecognizerIntent.EXTRA_PREFER_OFFLINE, true)
        }
        try {
            dictate.launch(speech)
        } catch (_: android.content.ActivityNotFoundException) {
            voiceUnavailable = true
        } catch (_: SecurityException) {
            voiceUnavailable = true
        }
    }
    var failed by remember { mutableStateOf(false) }
    FloatingSheet(
        fraction = .87f,
        onDismiss = close,
        fitContent =
        draft.entry == FeedbackEntry.Settings || confirmVoice || accepted != null,
        shouldDismiss = {
            when {
                busy -> false
                confirmVoice -> {
                    confirmVoice = false
                    false
                }
                else -> true
            }
        }
    ) { dismiss, _ ->
        val focus = LocalFocusManager.current
        Column(
            Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 12.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
            horizontalAlignment = Alignment.CenterHorizontally
        ) {
            Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.CenterStart) {
                Text(
                    stringResource(if (confirmVoice) R.string.beta_dictate else R.string.beta_send),
                    Modifier.padding(end = 56.dp).semantics { heading() },
                    style = MaterialTheme.typography.headlineSmall
                )
                IconButton(
                    onClick = {
                        focus.clearFocus(force = true)
                        if (confirmVoice) confirmVoice = false else dismiss()
                    },
                    modifier = Modifier.align(
                        Alignment.CenterEnd
                    ).size(44.dp).sheetCloseGlass().testTag("feedback.close"),
                    enabled = !busy
                ) {
                    Icon(Icons.Default.Close, stringResource(android.R.string.cancel))
                }
            }
            val bodyScroll = rememberScrollState()
            Column(
                Modifier.fillMaxWidth().weight(
                    1f,
                    fill =
                    draft.entry != FeedbackEntry.Settings && !confirmVoice && accepted == null
                ).floatingSheetScrollEdge(bodyScroll).verticalScroll(bodyScroll),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                if (confirmVoice) {
                    // Keep the existing privacy decision in this modal, not a second stacked window.
                    Text(
                        stringResource(R.string.beta_voice_privacy),
                        style = MaterialTheme.typography.bodyMedium
                    )
                } else {
                    if (accepted == null) {
                        Surface(
                            shape = RoundedCornerShape(28.dp),
                            color = MaterialTheme.colorScheme.surfaceContainerHigh
                        ) {
                            Column(
                                Modifier.fillMaxWidth().padding(14.dp),
                                verticalArrangement = Arrangement.spacedBy(12.dp)
                            ) {
                                val color = MaterialTheme.colorScheme.onSurface
                                val placeholderColor = MaterialTheme.colorScheme.onSurfaceVariant
                                val videoLabelStyle = MaterialTheme.typography.labelMedium
                                Row(verticalAlignment = Alignment.Bottom) {
                                    BasicTextField(
                                        value = text,
                                        onValueChange = {
                                            text = truncateFeedbackText(it)
                                            consent =
                                                false
                                        },
                                        modifier = Modifier.weight(1f).testTag("feedback.message"),
                                        enabled = !busy && accepted == null,
                                        cursorBrush = SolidColor(color),
                                        textStyle = MaterialTheme.typography.bodyLarge.copy(
                                            color = color
                                        ),
                                        minLines = 4,
                                        maxLines = 7,
                                        decorationBox = { field ->
                                            Box {
                                                if (text.isEmpty()) {
                                                    Text(
                                                        stringResource(R.string.beta_description),
                                                        color = placeholderColor
                                                    )
                                                }
                                                field()
                                            }
                                        }
                                    )
                                    IconButton(
                                        onClick = {
                                            focus.clearFocus(force = true)
                                            confirmVoice = true
                                        },
                                        modifier = Modifier.testTag("feedback.dictation"),
                                        enabled =
                                        !busy && accepted == null &&
                                            attachment.pending == null &&
                                            text.codePointCount(0, text.length) <
                                            FEEDBACK_TEXT_LIMIT
                                    ) {
                                        Icon(
                                            Icons.Default.MicNone,
                                            stringResource(R.string.beta_dictate)
                                        )
                                    }
                                }
                                if (voiceUnavailable) {
                                    Text(
                                        stringResource(R.string.beta_unavailable),
                                        style = MaterialTheme.typography.bodySmall
                                    )
                                }
                                if (attachment.items.isNotEmpty()) {
                                    attachment.items.chunked(2).forEach { row ->
                                        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                                            row.forEach { media ->
                                                Box(
                                                    Modifier.size(
                                                        114.dp
                                                    ).clip(MaterialTheme.shapes.large),
                                                    contentAlignment = Alignment.Center
                                                ) {
                                                    if (media.preview !=
                                                        null
                                                    ) {
                                                        Image(
                                                            media.preview.asImageBitmap(),
                                                            null,
                                                            Modifier.size(114.dp),
                                                            contentScale = ContentScale.Fit
                                                        )
                                                    } else {
                                                        Column(
                                                            horizontalAlignment =
                                                            Alignment.CenterHorizontally
                                                        ) {
                                                            Icon(Icons.Default.VideoLibrary, null)
                                                            Text(
                                                                stringResource(R.string.beta_video),
                                                                style = videoLabelStyle
                                                            )
                                                        }
                                                    }
                                                    FilledTonalIconButton(
                                                        {
                                                            attachment.remove(media)
                                                            consent =
                                                                false
                                                        },
                                                        Modifier.align(
                                                            Alignment.TopEnd
                                                        ),
                                                        enabled = !busy
                                                    ) {
                                                        Icon(
                                                            Icons.Default.Close,
                                                            stringResource(
                                                                R.string.beta_remove_attachment
                                                            )
                                                        )
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                                FeedbackMediaPicker(
                                    attachment,
                                    destination,
                                    enabled =
                                    !busy && accepted == null,
                                    onChange = { consent = false }
                                )
                            }
                        }
                    }
                    if (accepted == null) {
                        if (draft.entry == FeedbackEntry.Settings) controls.Toggle(!busy)
                        Text(
                            stringResource(R.string.beta_privacy),
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.fillMaxWidth()
                        )
                        Row(
                            Modifier.fillMaxWidth().testTag(
                                "feedback.consent"
                            ).toggleable(consent, enabled = !busy, role = Role.Checkbox) {
                                consent =
                                    it
                            },
                            verticalAlignment = Alignment.CenterVertically
                        ) {
                            Checkbox(checked = consent, onCheckedChange = null, enabled = !busy)
                            Text(
                                stringResource(R.string.beta_consent),
                                Modifier.weight(1f),
                                style = MaterialTheme.typography.bodyMedium
                            )
                        }
                    } else {
                        Text(
                            stringResource(R.string.beta_submitted),
                            style = MaterialTheme.typography.titleMedium
                        )
                    }
                    if (failed) {
                        Text(
                            stringResource(R.string.beta_submit_failed),
                            color = MaterialTheme.colorScheme.error
                        )
                        val links = LocalUriHandler.current
                        Text(
                            stringResource(R.string.beta_support),
                            modifier = Modifier.clickable {
                                links.openUri(SettingsLinks.SUPPORT)
                            }.padding(8.dp),
                            textDecoration = TextDecoration.Underline,
                            style = MaterialTheme.typography.bodySmall
                        )
                    }
                }
            }
            if (confirmVoice) {
                Button(
                    onClick = ::startDictation,
                    modifier = Modifier.fillMaxWidth().testTag("feedback.dictation.confirm")
                ) {
                    Text(stringResource(R.string.beta_dictate))
                }
                TextButton(onClick = {
                    confirmVoice = false
                }, modifier = Modifier.fillMaxWidth().testTag("feedback.dictation.cancel")) {
                    Text(stringResource(android.R.string.cancel))
                }
            } else {
                Button(
                    onClick = {
                        focus.clearFocus(force = true)
                        if (accepted != null) {
                            dismiss()
                        } else {
                            haptics.performHapticFeedback(HapticFeedbackType.TextHandleMove)
                            busy = true
                            failed = false
                            progress = 0f
                            val message = text.trim()
                            val media = attachment.items.toList()
                            val requestId = draft.identity.requestId(message, media)
                            scope.launch {
                                try {
                                    accepted =
                                        transport.submit(
                                            requestId,
                                            message,
                                            media,
                                            consent,
                                            draft.session
                                        ) { fraction ->
                                            scope.launch { if (busy) progress = fraction }
                                        }
                                    attachment.clear()
                                } catch (
                                    cancelled: CancellationException
                                ) {
                                    throw cancelled
                                } catch (
                                    _: Exception
                                ) {
                                    failed = true
                                } finally {
                                    busy = false
                                }
                            }
                        }
                    },
                    colors = ButtonDefaults.buttonColors(
                        containerColor = MaterialTheme.colorScheme.onSurface,
                        contentColor = MaterialTheme.colorScheme.surface,
                        disabledContainerColor = MaterialTheme.colorScheme.onSurface.copy(
                            alpha = 0.68f
                        ),
                        disabledContentColor = MaterialTheme.colorScheme.surface
                    ),
                    enabled =
                    accepted != null ||
                        text.isNotBlank() && consent && !busy && attachment.pending == null,
                    modifier = Modifier.fillMaxWidth().heightIn(
                        min = 48.dp
                    ).testTag("feedback.submit")
                ) {
                    if (busy) {
                        CircularProgressIndicator(
                            Modifier.size(20.dp),
                            color = MaterialTheme.colorScheme.surface,
                            strokeWidth = 2.dp
                        )
                    } else {
                        Text(
                            stringResource(
                                if (accepted !=
                                    null
                                ) {
                                    R.string.beta_done
                                } else {
                                    R.string.beta_submit
                                }
                            )
                        )
                    }
                }
                if (busy) {
                    LinearProgressIndicator(progress = {
                        progress
                    }, modifier = Modifier.fillMaxWidth())
                }
            }
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun FeedbackMediaPicker(
    attachment: FeedbackAttachment<FeedbackMedia>,
    destination: FeedbackDestination,
    enabled: Boolean,
    onChange: () -> Unit
) {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    var kind by remember { mutableStateOf(FeedbackKind.Image) }
    val picker =
        rememberLauncherForActivityResult(ActivityResultContracts.PickVisualMedia()) { uri ->
            val token = attachment.pending ?: return@rememberLauncherForActivityResult
            if (uri == null) {
                attachment.cancel(token)
            } else {
                val selectedKind = kind
                val prepared = AtomicReference<FeedbackMedia?>()
                scope.launch {
                    try {
                        val media =
                            withContext(Dispatchers.IO) {
                                importFeedbackMedia(context, uri, selectedKind).also(prepared::set)
                            }
                        attachment.finish(token, media) {
                            feedbackMediaAllowed(it, destination.totalLimit)
                        }
                        prepared.set(null)
                        onChange()
                    } finally {
                        prepared.getAndSet(null)?.discard()
                    }
                }
            }
        }
    fun pick(value: FeedbackKind) {
        kind = value
        val token = attachment.begin()
        try {
            picker.launch(
                PickVisualMediaRequest(
                    if (value ==
                        FeedbackKind.Image
                    ) {
                        ActivityResultContracts.PickVisualMedia.ImageOnly
                    } else {
                        ActivityResultContracts.PickVisualMedia.VideoOnly
                    }
                )
            )
        } catch (
            _: android.content.ActivityNotFoundException
        ) {
            attachment.finish(token, null)
        } catch (
            _: SecurityException
        ) {
            attachment.finish(token, null)
        }
    }
    if (attachment.pending != null) {
        CircularProgressIndicator(Modifier.size(28.dp))
    } else {
        FlowRow(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            TextButton(
                { pick(FeedbackKind.Image) },
                enabled =
                enabled && attachment.items.count { it.kind == FeedbackKind.Image } < 3
            ) {
                Icon(Icons.Default.AddPhotoAlternate, null)
                Text(stringResource(R.string.beta_add_image), Modifier.padding(start = 8.dp))
            }
            TextButton(
                { pick(FeedbackKind.Video) },
                enabled =
                enabled && attachment.items.none { it.kind == FeedbackKind.Video }
            ) {
                Icon(Icons.Default.VideoLibrary, null)
                Text(stringResource(R.string.beta_add_video), Modifier.padding(start = 8.dp))
            }
        }
    }
    if (attachment.failed) {
        Text(
            stringResource(R.string.beta_media_error),
            style = MaterialTheme.typography.bodySmall
        )
    }
}

internal fun truncateFeedbackText(text: String): String = if (text.codePointCount(0, text.length) <=
    FEEDBACK_TEXT_LIMIT
) {
    text
} else {
    text.substring(0, text.offsetByCodePoints(0, FEEDBACK_TEXT_LIMIT))
}

internal fun appendDictation(text: String, words: String): String {
    val separator = if (text.isEmpty() || text.last().isWhitespace()) "" else " "
    return truncateFeedbackText(text + separator + words.trim())
}
