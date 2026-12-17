package com.hadithly.app.features.today

import android.content.ClipData
import android.content.Intent
import androidx.compose.animation.Crossfade
import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.MenuBook
import androidx.compose.material.icons.automirrored.filled.NavigateNext
import androidx.compose.material.icons.filled.Bookmark
import androidx.compose.material.icons.filled.BookmarkBorder
import androidx.compose.material.icons.filled.MenuBook
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.ClipEntry
import androidx.compose.ui.platform.LocalClipboard
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.lifecycle.viewmodel.compose.viewModel
import com.clerk.api.Clerk
import com.hadithly.app.R
import com.hadithly.app.core.data.Collections
import com.hadithly.app.core.data.DailyHadith
import com.hadithly.app.core.data.HadithRef
import com.hadithly.app.core.data.ReaderEntryPassage
import com.hadithly.app.core.data.ReaderPrefetch
import com.hadithly.app.core.data.ReaderTargetSource
import com.hadithly.app.core.data.UserLibraryModel
import com.hadithly.app.core.data.latestContinueEntry
import com.hadithly.app.core.links.CanonicalHadithUrl
import com.hadithly.app.core.preferences.LocaleFallback
import com.hadithly.app.core.preferences.ReaderPreferences
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.ContentSkeleton
import com.hadithly.app.core.theme.HadithlyColors
import com.hadithly.app.core.theme.InterfaceMotion
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.QuietEmptyState
import com.hadithly.app.core.theme.ReaderPalettes
import com.hadithly.app.core.theme.SkeletonKind
import com.hadithly.app.core.theme.Spacing
import com.hadithly.app.core.theme.insetPanel
import com.hadithly.app.core.theme.wadiGlass
import com.hadithly.app.core.widgets.WidgetSnapshotStore
import com.hadithly.app.features.library.ContinueReadingRail
import com.hadithly.app.features.library.LibraryViewModel
import com.hadithly.app.features.library.SectionTitleRow
import com.hadithly.app.features.library.continueReadingEntries
import com.hadithly.app.features.main.RootTabHeading
import com.hadithly.app.features.main.mainTabContentPadding
import com.hadithly.app.features.main.rememberApp
import com.hadithly.app.features.reader.ReaderGrade
import com.hadithly.app.features.reader.ReaderOpenTarget
import com.hadithly.app.features.reader.ReaderShare
import com.hadithly.app.features.reader.gradeDotColor
import com.hadithly.app.features.reader.rememberReaderCardOrigin
import com.hadithly.app.features.widgets.refreshDailyWidgets
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
/** Legacy character heuristic, retained for compatibility. DailyCard uses its rendered text layout. */
object TodayContentPolicy {
    const val COLLAPSED_CHARACTER_LIMIT = 680
    fun needsCollapsedPreview(arabic: String, translation: String?): Boolean =
        arabic.length + (translation?.length ?: 0) > COLLAPSED_CHARACTER_LIMIT
}

private const val DAILY_PREVIEW_LINE_LIMIT = 7

private const val DAILY_CACHE_KEY = "today.daily-hadith.cache.v1"

@Composable
internal fun todayGreeting(name: String?): String {
    val display = name?.trim()?.takeIf { it.isNotEmpty() }
    return if (display == null) nativeText("As-salamu alaykum") else nativeText("As-salamu alaykum, %@", display)
}

@Composable
fun TodayScreen(
    onOpenTarget: (ReaderOpenTarget) -> Unit,
    previewState: String? = null,
    onOpenShelf: (ReaderOpenTarget) -> Unit = onOpenTarget
) {
    val app = rememberApp()
    val homeColors = LocalHadithlyColors.current
    val preferences by app.preferences.preferences.collectAsStateWithLifecycle()
    val progress by app.library.progress.collectAsStateWithLifecycle()
    val guestProgress by app.guestContinue.entry.collectAsStateWithLifecycle()
    val catalogRevision by app.offline.revision.collectAsStateWithLifecycle()
    val libraryModel: LibraryViewModel = viewModel()
    val summaries by libraryModel.summaries.collectAsStateWithLifecycle()
    val progressLoading by libraryModel.loading.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val dailyColors = homeColors
    val wadiFixture = com.hadithly.app.core.theme.LocalWadiFixtures.current
    var daily by remember { mutableStateOf<DailyHadith?>(null) }
    var loading by remember { mutableStateOf(true) }
    var failed by remember { mutableStateOf(false) }
    var offline by remember { mutableStateOf(false) }
    var reloadKey by remember { mutableStateOf(0) }

    LaunchedEffect(reloadKey, preferences.translationLocale, preferences.arabicVisible, preferences.translationVisible, previewState) {
        if (wadiFixture && preferences.translationLocale == "en") {
            val example = withContext(Dispatchers.IO) {
                context.assets.open("first-reading/wadi-en.json").bufferedReader().use {
                    Json.decodeFromString<com.hadithly.app.core.data.FirstReadingResult>(
                        it.readText()
                    )
                } as com.hadithly.app.core.data.FirstReadingResult.Ready
            }
            daily = with(example.reading) {
                DailyHadith(
                    "wadi-local-sample", provider, canonicalId, providerHadithId, collectionSlug,
                    collectionName, volumeId, arabicText, text.text,
                    com.hadithly.app.core.data.DailyTranslation(
                        text.text,
                        text.language,
                        "fixture",
                        text.sourceLabel,
                        false
                    ),
                    referenceDisplay, authenticity
                )
            }
            loading = false
            return@LaunchedEffect
        }
        if (com.hadithly.app.BuildConfig.DEBUG && previewState != null) {
            loading = previewState == "loading"
            failed = previewState == "failure"
            daily = if (previewState == "ready") dailyInterfaceExample() else null
            offline = false
            return@LaunchedEffect
        }
        val dailyCacheKey = "$DAILY_CACHE_KEY:${LocalDate.now(ZoneId.systemDefault())}:${ZoneId.systemDefault().id}:${preferences.translationLocale}"
        loading = daily == null
        runCatching { app.repository.getDailyHadith(preferences.translationLocale) }
            .onSuccess { result ->
                daily = result
                if (result != null) context.getSharedPreferences("hadithly", 0).edit()
                    .putString(dailyCacheKey, Json.encodeToString(DailyHadith.serializer(), result)).apply()
                failed = false; offline = false
            }
            .onFailure {
                val cached = context.getSharedPreferences("hadithly", 0).getString(dailyCacheKey, null)
                    ?.let { encoded -> runCatching { Json.decodeFromString(DailyHadith.serializer(), encoded) }.getOrNull() }
                if (cached != null) {
                    daily = cached
                    WidgetSnapshotStore(context).markDailyOffline(preferences.translationLocale, ZoneId.systemDefault().id)
                    app.appScope.launch { refreshDailyWidgets(context) }
                    offline = true; failed = false
                } else failed = true
            }
        if (!offline && !failed) {
            WidgetSnapshotStore(context).saveDaily(
                runCatching { app.repository.getDailyWidgetPayload(preferences.translationLocale, preferences.arabicVisible, preferences.translationVisible) }.getOrNull(),
            )
            app.appScope.launch { refreshDailyWidgets(context) }
        }
        loading = false
    }

    LaunchedEffect(Unit) {
        if (wadiFixture ||
            com.hadithly.app.BuildConfig.DEBUG && previewState != null
        ) {
            return@LaunchedEffect
        }
        withContext(Dispatchers.IO) {
            ReaderPrefetch.warmEntryCache(app.repository, app.library.progress.value, app.readerPages)
        }
    }

    Column(
        verticalArrangement = Arrangement.spacedBy(28.dp),
        modifier = Modifier
            .fillMaxSize()
            .verticalScroll(rememberScrollState())
            .padding(mainTabContentPadding())
    ) {
        Column(
            verticalArrangement = Arrangement.spacedBy(Spacing.lg),
            modifier = Modifier.padding(start = Spacing.lg, end = Spacing.lg, top = Spacing.lg)
        ) {
            RootTabHeading(stringResource(R.string.app_today))
            val name = Clerk.user?.username?.takeIf { it.isNotBlank() }
                ?: Clerk.user?.firstName?.takeIf { it.isNotBlank() }
            val locale = LocalConfiguration.current.locales[0]
            val date = LocalDate.now().format(
                DateTimeFormatter.ofLocalizedDate(FormatStyle.MEDIUM).withLocale(locale)
            )
            Text(
                listOf(todayGreeting(name), date).joinToString(" · "),
                style = ChromeType.label,
                color = homeColors.textSecondary
            )
        }
        val readingOwner = app.library.actionScope
        val entries = continueReadingEntries(progress)
        val latest = latestContinueEntry(progress)
        val guest = guestProgress?.takeIf {
            !wadiFixture && previewState == null &&
                it.position.updatedAt.toDouble() > (latest?.updatedAt ?: 0.0) &&
                app.guestContinue.targetFor(it) != null
        }
        val collectionName = remember(guest, catalogRevision) {
            guest?.position?.collectionId?.let { collection ->
                app.offline.curatedCollections().firstOrNull { it.first == collection }?.second
                    ?: Collections.all.firstOrNull { it.first == collection }?.second
            }
        }
        val positionUnavailable = latest?.isUnavailable == true && guest == null
        if (entries.isNotEmpty() || collectionName != null || positionUnavailable) {
            Column(verticalArrangement = Arrangement.spacedBy(Spacing.md)) {
                SectionTitleRow(
                    nativeText("Continue reading"),
                    Modifier.padding(horizontal = Spacing.lg)
                )
                if (guest != null && collectionName != null) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(Spacing.md),
                        modifier = Modifier
                            .padding(horizontal = Spacing.lg)
                            .fillMaxWidth()
                            .wadiGlass()
                            .clickable {
                                app.guestContinue.targetFor(guest)?.let { exact ->
                                    onOpenTarget(
                                        ReaderOpenTarget.guestResume(
                                            exact,
                                            collectionName,
                                            guest.epoch
                                        )
                                    )
                                }
                            }
                            .padding(Spacing.md)
                            .testTag("today.guestContinue")
                    ) {
                        Icon(
                            Icons.AutoMirrored.Filled.MenuBook,
                            contentDescription = null,
                            tint = homeColors.textSecondary
                        )
                        Text(
                            collectionName,
                            style = ChromeType.body,
                            color = homeColors.textPrimary
                        )
                    }
                }
                if (positionUnavailable) {
                    Text(
                        stringResource(R.string.continue_passage_unavailable),
                        style = ChromeType.body,
                        color = homeColors.textSecondary,
                        modifier = Modifier.padding(horizontal = Spacing.lg)
                            .testTag("today.continueUnavailable")
                    )
                } else {
                    ContinueReadingRail(
                        entries.filterNot {
                            collectionName != null &&
                                it.collectionSlug == guest?.position?.collectionId
                        },
                        onOpen = {
                            if (app.library.isActionCurrent(readingOwner)) onOpenTarget(it)
                        }
                    )
                }
            }
        }
        val dailyPresentation = when {
            daily != null -> DailyPresentation.Ready(daily!!)
            loading -> DailyPresentation.Loading
            failed -> DailyPresentation.Failed
            else -> DailyPresentation.Empty
        }
        Column(verticalArrangement = Arrangement.spacedBy(Spacing.md)) {
            SectionTitle(
                stringResource(R.string.app_daily_hadith),
                homeColors,
                Modifier.padding(horizontal = Spacing.lg)
            )
            Crossfade(
                targetState = dailyPresentation,
                animationSpec = tween(InterfaceMotion.REVEAL),
                label = "Daily content reveal",
                modifier = Modifier.fillMaxWidth().padding(horizontal = Spacing.lg)
            ) { presentation ->
                when (presentation) {
                    is DailyPresentation.Ready -> DailyCard(
                        presentation.hadith,
                        preferences,
                        dailyColors,
                        offline,
                        app.library,
                        onOpenTarget
                    )
                    DailyPresentation.Loading -> CardShell(homeColors) {
                        ContentSkeleton(
                            SkeletonKind.Daily,
                            label = nativeText("Bringing today's hadith…"),
                            modifier = Modifier.testTag("today.dailyLoading")
                        )
                    }
                    DailyPresentation.Failed -> CardShell(homeColors) {
                        Column {
                            Text(
                                nativeText("Today's hadith could not load"),
                                fontWeight = FontWeight.Medium,
                                color = homeColors.textPrimary
                            )
                            TextButton(onClick = { reloadKey++ }) {
                                Text(nativeText("Try again"), color = homeColors.interactive)
                            }
                        }
                    }
                    DailyPresentation.Empty -> CardShell(homeColors) {
                        QuietEmptyState(
                            "Your daily reading",
                            "Today’s hadith is not available yet. Choose a collection below to keep reading.",
                            Icons.Filled.MenuBook
                        )
                    }
                }
            }
        }
        Column(verticalArrangement = Arrangement.spacedBy(Spacing.md)) {
            SectionTitle(
                stringResource(R.string.app_library),
                homeColors,
                Modifier.padding(horizontal = Spacing.lg)
            )
            TodayCollectionShelf(progress, summaries, progressLoading, onOpenShelf)
        }
        Spacer(Modifier.height(24.dp))
    }
}

@Composable
private fun SectionTitle(title: String, colors: HadithlyColors, modifier: Modifier = Modifier) {
    Text(title, style = ChromeType.section, color = colors.textPrimary, modifier = modifier)
}

@OptIn(ExperimentalFoundationApi::class, ExperimentalMaterial3Api::class)
@Composable
internal fun DailyCard(
    hadith: DailyHadith,
    preferences: ReaderPreferences,
    colors: HadithlyColors,
    offline: Boolean,
    library: UserLibraryModel,
    onOpenTarget: (ReaderOpenTarget) -> Unit
) {
    val context = LocalContext.current; val clipboard = LocalClipboard.current
    val clipboardScope = androidx.compose.runtime.rememberCoroutineScope()
    val visibleArabic = hadith.arabicText.takeIf { preferences.arabicVisible }
    val visibleTranslation = hadith.translation?.text.takeIf { preferences.translationVisible }
    var expanded by remember(hadith._id, visibleArabic, visibleTranslation) {
        mutableStateOf(false)
    }
    var arabicOverflow by remember(visibleArabic) { mutableStateOf(false) }
    var translationOverflow by remember(visibleTranslation) { mutableStateOf(false) }
    val hasPreviewOverflow =
        (visibleArabic != null && arabicOverflow) ||
            (visibleTranslation != null && translationOverflow)
    val onArabicLayout: ((TextLayoutResult) -> Unit)? = if (expanded) {
        null
    } else {
        { arabicOverflow = it.multiParagraph.didExceedMaxLines }
    }
    val onTranslationLayout: ((TextLayoutResult) -> Unit)? = if (expanded) {
        null
    } else {
        { translationOverflow = it.multiParagraph.didExceedMaxLines }
    }
    var menu by remember { mutableStateOf(false) }
    var note by remember { mutableStateOf(false) }
    var sourceSheet by remember { mutableStateOf(false) }
    var noteText by remember { mutableStateOf(library.noteContentFor(hadith._id) ?: "") }
    val app = com.hadithly.app.HadithlyApplication.instance(); var pendingRemoval by remember { mutableStateOf<String?>(null) }
    val bookmarkRemovedLabel = stringResource(R.string.saved_bookmark_removed); val favoriteRemovedLabel = stringResource(R.string.saved_favorite_removed)
    val reference = HadithRef(
        hadith._id,
        hadith.collectionSlug,
        hadith.collectionName,
        hadith.volumeId,
        hadith.providerHadithId,
        hadith.arabicText,
        hadith.englishText,
        hadith.referenceDisplay,
        hadith.provider.takeIf {
            hadith.canonicalId == "$it:${hadith.collectionSlug}:${hadith.providerHadithId}"
        }
    )
    val origin = rememberReaderCardOrigin(ChromeShapes.panelRadius)
    fun open() {
        val passage = hadith.readerTarget ?: ReaderEntryPassage.daily(
            hadith.collectionSlug,
            hadith.providerHadithId,
            hadith.provider,
            hadith.canonicalId
        ) ?: return
        if (passage.reference.collectionSlug != hadith.collectionSlug ||
            passage.reference.providerHadithId != hadith.providerHadithId ||
            passage.reference.provider != hadith.provider ||
            passage.canonicalId != hadith.canonicalId
        ) {
            return
        }
        ReaderOpenTarget.daily(
            passage,
            hadith.collectionName,
            hadith.volumeId,
            ReaderTargetSource.TODAY,
            origin.capture()
        )?.let(onOpenTarget)
    }
    val copyHadithLabel = nativeText("Hadith")
    val copyAiLabel = nativeText("AI translation")
    fun copy() {
        clipboardScope.launch {
            clipboard.setClipEntry(ClipEntry(ClipData.newPlainText(
                hadith.referenceDisplay,
                ReaderShare.formatCopyText(if (preferences.arabicVisible) hadith.arabicText else null, if (preferences.translationVisible) hadith.translation?.text else null, preferences.translationVisible && hadith.translation?.isAI == true, hadith.collectionName, hadith.providerHadithId, hadith.authenticity.sourceName, copyHadithLabel, copyAiLabel),
            )))
        }
    }
    fun share() {
        val url = CanonicalHadithUrl.share(reference) ?: return
        val send = Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, url)
        context.startActivity(Intent.createChooser(send, null))
    }
    fun toggleBookmark() { val date = library.savedItems.value.firstOrNull { it.hadithId == hadith._id }?.bookmarkCreatedAt; val removing = library.isBookmarked(hadith._id); library.toggleBookmark(reference); if (removing && date != null) library.undo.show(bookmarkRemovedLabel) { library.restoreBookmark(reference, date) } }
    fun toggleFavorite() { val date = library.savedItems.value.firstOrNull { it.hadithId == hadith._id }?.favoriteCreatedAt; val removing = library.isFavorite(hadith._id); library.toggleFavorite(reference); if (removing && date != null) library.undo.show(favoriteRemovedLabel) { library.restoreFavorite(reference, date) } }
    fun requestBookmark() { if (library.isBookmarked(hadith._id) && app.savedSafety.confirmsRemoval) pendingRemoval = "bookmark" else toggleBookmark() }
    fun requestFavorite() { if (library.isFavorite(hadith._id) && app.savedSafety.confirmsRemoval) pendingRemoval = "favorite" else toggleFavorite() }
    val bookmarks by library.bookmarks.collectAsStateWithLifecycle()
    val bookmarked = bookmarks.any { it.hadith?.hadithId == hadith._id }
    val actionLabels = todayAccessibilityActionLabels(
        bookmarked,
        library.isFavorite(hadith._id),
        library.noteContentFor(hadith._id) != null
    )
    val actions =
        listOf(
            CustomAccessibilityAction(actionLabels[0]) {
                open()
                true
            },
            CustomAccessibilityAction(actionLabels[1]) {
                requestBookmark()
                true
            },
            CustomAccessibilityAction(actionLabels[2]) {
                requestFavorite()
                true
            },
            CustomAccessibilityAction(actionLabels[3]) {
                note =
                    true
                true
            },
            CustomAccessibilityAction(actionLabels[4]) {
                copy()
                true
            },
            CustomAccessibilityAction(actionLabels[5]) {
                share()
                true
            },
            CustomAccessibilityAction(actionLabels[6]) {
                open()
                true
            }
        )

    Box {
        val inner: @Composable () -> Unit = {
            Column(
                verticalArrangement = Arrangement.spacedBy(Spacing.md),
                modifier = Modifier.fillMaxWidth().padding(Spacing.lg)
            ) {
                Row(verticalAlignment = Alignment.CenterVertically) {
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(Spacing.sm),
                        modifier = Modifier.weight(1f).heightIn(min = 48.dp)
                            .combinedClickable(onClick = { sourceSheet = true })
                            .testTag("today.authenticity")
                    ) {
                        Box(
                            Modifier.size(8.dp).background(
                                gradeDotColor(
                                    ReaderGrade.from(hadith.authenticity.normalizedGrade),
                                    colors.surface
                                ),
                                CircleShape
                            )
                        )
                        Text(
                            hadith.referenceDisplay,
                            style = ChromeType.caption,
                            fontWeight = FontWeight.SemiBold,
                            color = colors.textPrimary,
                            modifier = Modifier.weight(1f, fill = false)
                        )
                        Icon(
                            Icons.AutoMirrored.Filled.NavigateNext,
                            null,
                            Modifier.size(16.dp),
                            tint = colors.textSecondary
                        )
                        if (offline) {
                            Text(
                                nativeText("Offline"),
                                style = ChromeType.caption,
                                color = colors.textSecondary
                            )
                        }
                    }
                    IconButton(
                        onClick = ::requestBookmark,
                        modifier = Modifier.testTag("today.bookmark")
                    ) {
                        Icon(
                            if (bookmarked) Icons.Filled.Bookmark else Icons.Filled.BookmarkBorder,
                            contentDescription = actionLabels[1],
                            tint = if (bookmarked) colors.bookmark else colors.textPrimary
                        )
                    }
                }
                HorizontalDivider(color = colors.divider)
                com.hadithly.app.core.theme.HadithReadingText(
                    arabicText = hadith.arabicText,
                    translation = hadith.translation?.text,
                    translationLanguage = hadith.translation?.language,
                    textColor = colors.textPrimary,
                    arabicVisible = preferences.arabicVisible,
                    translationVisible = preferences.translationVisible,
                    arabicFontSize = preferences.arabicFontSize.sp,
                    arabicFontFamily = com.hadithly.app.core.theme.ArabicTypefaces.forFont(preferences.arabicFont),
                    arabicLineHeight = (preferences.arabicFontSize * 1.75f).sp,
                    translationLineLimit = if (expanded) {
                        Int.MAX_VALUE
                    } else {
                        DAILY_PREVIEW_LINE_LIMIT
                    },
                    overflow = if (expanded) TextOverflow.Clip else TextOverflow.Ellipsis,
                    onArabicTextLayout = onArabicLayout,
                    onTranslationTextLayout = onTranslationLayout
                )
                if (preferences.translationVisible && hadith.translation == null) {
                    Text(
                        nativeText("No translation yet"),
                        style = ChromeType.caption,
                        color = colors.textSecondary
                    )
                }
                HorizontalDivider(color = colors.divider)
                FlowRow(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.spacedBy(Spacing.sm, Alignment.End)
                ) {
                    if (expanded || hasPreviewOverflow) {
                        TextButton(
                            onClick = { expanded = !expanded },
                            modifier = Modifier.testTag("today.expand")
                        ) {
                            Text(
                                nativeText(if (expanded) "Show less" else "Read more"),
                                color = colors.interactive
                            )
                        }
                    }
                    TextButton(
                        onClick = { open() },
                        colors = androidx.compose.material3.ButtonDefaults.textButtonColors(
                            contentColor = colors.interactive,
                            containerColor = colors.interactiveSoft
                        ),
                        modifier = Modifier.testTag("today.openReader")
                    ) {
                        Text(nativeText("Open in reader"))
                        Icon(Icons.AutoMirrored.Filled.NavigateNext, null)
                    }
                }
            }
        }
        val motionAllowed = com.hadithly.app.core.theme.rememberMotionAllowed()
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .then(origin.modifier)
                .insetPanel()
                .animateContentSize(
                    if (motionAllowed) {
                        tween(com.hadithly.app.core.theme.InterfaceMotion.STEP)
                    } else {
                        snap()
                    }
                )
                .combinedClickable(onClick = { open() }, onLongClick = { menu = true })
                .semantics { customActions = actions }
                .testTag("today.dailyCard")
        ) {
            if (expanded) {
                Box(Modifier.heightIn(max = 420.dp).verticalScroll(rememberScrollState())) {
                    inner()
                }
            } else {
                inner()
            }
        }
        DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
            DropdownMenuItem(text = { Text(nativeText(if (library.isBookmarked(hadith._id)) "Remove bookmark" else "Add bookmark")) }, onClick = { requestBookmark(); menu = false })
            DropdownMenuItem(text = { Text(nativeText(if (library.isFavorite(hadith._id)) "Remove favorite" else "Add to favorites")) }, onClick = { requestFavorite(); menu = false })
            DropdownMenuItem(text = { Text(nativeText(if (library.noteContentFor(hadith._id) == null) "Add note" else "Edit note")) }, onClick = { note = true; menu = false })
            DropdownMenuItem(text = { Text(nativeText("Copy")) }, onClick = { copy(); menu = false })
            DropdownMenuItem(text = { Text(nativeText("Share")) }, onClick = { share(); menu = false })
            DropdownMenuItem(text = { Text(nativeText("Suggest a translation")) }, onClick = { open(); menu = false })
        }
    }
    if (pendingRemoval != null) AlertDialog(onDismissRequest = { pendingRemoval = null }, title = { Text(nativeText("Remove saved item?")) }, text = { Text(nativeText("You can undo this action from the message at the top.")) }, confirmButton = { TextButton(onClick = { if (pendingRemoval == "bookmark") toggleBookmark() else toggleFavorite(); pendingRemoval = null }) { Text(nativeText("Remove")) } }, dismissButton = { Column { TextButton(onClick = { app.savedSafety.confirmsRemoval = false; if (pendingRemoval == "bookmark") toggleBookmark() else toggleFavorite(); pendingRemoval = null }) { Text(nativeText("Remove and don't ask again")) }; TextButton(onClick = { pendingRemoval = null }) { Text(nativeText("Cancel")) } } })
    if (sourceSheet) {
        ModalBottomSheet(onDismissRequest = { sourceSheet = false }, containerColor = colors.surface) {
            Column(
                verticalArrangement = Arrangement.spacedBy(Spacing.sm),
                modifier = Modifier.fillMaxWidth().padding(Spacing.xl).testTag("today.sourceSheet")
            ) {
                Text(
                    hadith.authenticity.sourceName,
                    style = ChromeType.section,
                    color = colors.textPrimary
                )
                Text(
                    com.hadithly.app.core.preferences.authenticityText(
                        hadith.authenticity.claimScope,
                        hadith.authenticity.normalizedGrade,
                        hadith.authenticity.sourceName
                    ),
                    style = ChromeType.label,
                    color = colors.textSecondary
                )
                if (hadith.authenticity.sourceUrl.isNotBlank()) {
                    Text(
                        hadith.authenticity.sourceUrl,
                        style = ChromeType.caption,
                        color = colors.accent
                    )
                }
            }
        }
    }
    if (note) AlertDialog(onDismissRequest = { note = false }, title = { Text(nativeText("Note")) }, text = { OutlinedTextField(noteText, { noteText = it }) }, confirmButton = { TextButton(onClick = { library.saveNote(reference, noteText); note = false }) { Text(nativeText("Save")) } }, dismissButton = { TextButton(onClick = { note = false }) { Text(nativeText("Cancel")) } })
}

@Composable private fun CardShell(colors: HadithlyColors, content: @Composable () -> Unit) = Box(
    Modifier.fillMaxWidth().wadiGlass().padding(Spacing.lg)
) {
    content()
}

private sealed interface DailyPresentation {
    data class Ready(val hadith: DailyHadith) : DailyPresentation
    data object Loading : DailyPresentation
    data object Failed : DailyPresentation
    data object Empty : DailyPresentation
}

/** Only reached by explicitly requested Debug previews; never provider content. */
private fun dailyInterfaceExample(): DailyHadith = DailyHadith(
    _id = "visual-preview", provider = "fixture", canonicalId = "fixture:preview:1", providerHadithId = "1",
    collectionSlug = "fixture", collectionName = "Prepared interface preview",
    arabicText = com.hadithly.app.features.onboarding.PreparedTranslationExample.arabic,
    translation = com.hadithly.app.core.data.DailyTranslation(
        text = List(12) { com.hadithly.app.features.onboarding.PreparedTranslationExample.translations["en"].orEmpty() }.joinToString(" "),
        language = "en", source = "fixture", sourceLabel = "Prepared example", isAI = false),
    referenceDisplay = "Prepared interface preview",
    authenticity = com.hadithly.app.core.data.AuthenticityClaim("unknown", claimScope = "unknown", sourceLabel = "Prepared example", sourceName = "Interface preview", sourceUrl = "", verificationMethod = "unverified"),
)

@Composable
internal fun todayAccessibilityActionLabels(bookmarked: Boolean, favorite: Boolean, hasNote: Boolean): List<String> = listOf(
    nativeText("Open in reader"),
    nativeText(if (bookmarked) "Remove bookmark" else "Add bookmark"),
    nativeText(if (favorite) "Remove favorite" else "Add to favorites"),
    nativeText(if (hasNote) "Edit note" else "Add note"),
    nativeText("Copy"), nativeText("Share"), nativeText("Suggest a translation"),
)
