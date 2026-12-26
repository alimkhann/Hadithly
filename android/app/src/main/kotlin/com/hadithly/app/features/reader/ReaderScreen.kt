@file:OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)

package com.hadithly.app.features.reader

import android.accessibilityservice.AccessibilityServiceInfo
import android.content.ClipData
import android.content.Intent
import android.view.ViewTreeObserver
import android.view.accessibility.AccessibilityManager
import androidx.activity.ComponentActivity
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedContent
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.SizeTransform
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.FiniteAnimationSpec
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
import androidx.compose.animation.togetherWith
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.waitForUpOrCancellation
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.DragInteraction
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.statusBarsIgnoringVisibility
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.union
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.PagerScope
import androidx.compose.foundation.pager.PagerState
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.List
import androidx.compose.material.icons.automirrored.filled.NavigateNext
import androidx.compose.material.icons.automirrored.filled.Note
import androidx.compose.material.icons.filled.AutoAwesome
import androidx.compose.material.icons.filled.Bookmark
import androidx.compose.material.icons.filled.BookmarkBorder
import androidx.compose.material.icons.filled.ChatBubbleOutline
import androidx.compose.material.icons.filled.CheckCircle
import androidx.compose.material.icons.filled.ChevronLeft
import androidx.compose.material.icons.filled.ChevronRight
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.ErrorOutline
import androidx.compose.material.icons.filled.ExpandLess
import androidx.compose.material.icons.filled.ExpandMore
import androidx.compose.material.icons.filled.Favorite
import androidx.compose.material.icons.filled.FormatSize
import androidx.compose.material.icons.filled.HourglassEmpty
import androidx.compose.material.icons.filled.Menu
import androidx.compose.material.icons.filled.Note
import androidx.compose.material.icons.filled.PersonOutline
import androidx.compose.material.icons.filled.Schedule
import androidx.compose.material.icons.filled.ScreenLockRotation
import androidx.compose.material.icons.filled.ScreenRotation
import androidx.compose.material.icons.filled.Search
import androidx.compose.material.icons.filled.Translate
import androidx.compose.material.icons.filled.VerticalAlignTop
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.ClipEntry
import androidx.compose.ui.platform.LocalClipboard
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.pluralStringResource
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.CustomAccessibilityAction
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextDirection
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.Velocity
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.zIndex
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.hadithly.app.R
import com.hadithly.app.TranslationFeedbackReference
import com.hadithly.app.TranslationFeedbackTarget
import com.hadithly.app.core.data.CuratedCorrectionTarget
import com.hadithly.app.core.data.CuratedGenerationStatus
import com.hadithly.app.core.data.CuratedTranslationState
import com.hadithly.app.core.data.EnglishSearchResult
import com.hadithly.app.core.data.HadithRef
import com.hadithly.app.core.data.OutlineChapter
import com.hadithly.app.core.data.OutlineVolume
import com.hadithly.app.core.data.ReaderEntryPassage
import com.hadithly.app.core.data.ReaderHadith
import com.hadithly.app.core.data.ReaderPageResult
import com.hadithly.app.core.data.ReaderTargetSource
import com.hadithly.app.core.data.ReaderTranslation
import com.hadithly.app.core.data.ReadingPosition
import com.hadithly.app.core.data.ReadingWidthClass
import com.hadithly.app.core.data.SavedEntry
import com.hadithly.app.core.data.SavedItemEntry
import com.hadithly.app.core.data.TranslationFailure
import com.hadithly.app.core.data.UserLibraryModel
import com.hadithly.app.core.links.CanonicalHadithUrl
import com.hadithly.app.core.offline.LayeredReaderSession
import com.hadithly.app.core.offline.LayeredReadingTranslation
import com.hadithly.app.core.offline.LayeredTranslationOption
import com.hadithly.app.core.offline.ReadingTopics
import com.hadithly.app.core.offline.ReviewedTopicLanding
import com.hadithly.app.core.preferences.LocaleFallback
import com.hadithly.app.core.preferences.PageDirection
import com.hadithly.app.core.preferences.ReaderPageTurn
import com.hadithly.app.core.preferences.ReaderPagingPolicy
import com.hadithly.app.core.preferences.ReaderPreferences
import com.hadithly.app.core.preferences.SwipeDirection
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.theme.ChromeElevation
import com.hadithly.app.core.theme.ChromeOpacity
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.LocalReaderSheetBackdrop
import com.hadithly.app.core.theme.QuietEmptyState
import com.hadithly.app.core.theme.SemanticInk
import com.hadithly.app.core.theme.Spacing
import com.hadithly.app.core.theme.rememberMotionAllowed
import com.hadithly.app.core.theme.rememberReaderSheetBackdrop
import com.hadithly.app.core.theme.rememberReaderSheetSurface
import com.hadithly.app.core.theme.rememberStrongGlassContrast
import com.hadithly.app.core.theme.sheetGlassSurface
import com.hadithly.app.core.theme.wadiGlass
import com.hadithly.app.features.activity.LocalGuestReadingActivity
import com.hadithly.app.features.library.collectionDisplayReference
import com.hadithly.app.features.library.collectionDisplayTitle
import com.hadithly.app.features.library.libraryWorkCards
import com.hadithly.app.features.purchases.QuotaPaywallSheet
import com.hadithly.app.features.saved.SavedFacet
import com.hadithly.app.features.settings.LayeredTextSettings
import com.hadithly.app.features.settings.publishedLanguageLabel
import com.hadithly.app.feedbackSettingsAccess
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.debounce
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

@Composable
fun ReaderScreen(
    collectionSlug: String,
    collectionName: String,
    openVolumeId: String?,
    openHadithNumber: String?,
    openPosition: ReadingPosition?,
    targetSource: ReaderTargetSource,
    instanceKey: Long,
    onClose: () -> Unit,
    onOpenSaved: () -> Unit = {},
    onOpenReferenceEdition: ((String, String) -> Unit)? = null,
    openGuestPosition: com.hadithly.app.core.offline.GuestLayeredContinue? = null,
    openGuestEpoch: Long? = null,
    savedHadithId: String? = null,
    exactPassage: ReaderEntryPassage? = null,
    reviewedTopic: ReviewedTopicLanding? = null,
    onOpenSavedReference: ((HadithRef) -> Unit)? = null,
    savedReferenceProvider: String? = null
) {
    val app = com.hadithly.app.features.main.rememberApp()
    val localExcerpt =
        exactPassage == null && openGuestPosition == null && reviewedTopic == null &&
            com.hadithly.app.core.theme.LocalWadiFixtures.current &&
            collectionSlug == "bukhari" && (openHadithNumber == null || openHadithNumber == "1")
    val viewModel: ReaderViewModel = androidx.lifecycle.viewmodel.compose.viewModel(
        key = "reader-$instanceKey" + reviewedTopic?.let {
            "${it.scope.accountEpoch}:${it.scope.arabicDigest}:${it.scope.topicDigest}:${it.location.canonicalId}"
        }.orEmpty()
    ) {
        if (localExcerpt) {
            localReadingModel(app, targetSource)
        } else {
            ReaderViewModel(
                app = app,
                collectionSlug = collectionSlug,
                openVolumeId = openVolumeId,
                openHadithNumber = openHadithNumber,
                openPosition = openPosition,
                targetSource = targetSource,
                pageStore = app.readerPages.also { it.beginReading() },
                openGuestPosition = openGuestPosition,
                openGuestEpoch = openGuestEpoch,
                savedHadithId = savedHadithId,
                savedReferenceProvider = savedReferenceProvider,
                exactPassage = exactPassage,
                reviewedTopic = reviewedTopic
            )
        }
    }
    val state by viewModel.state.collectAsStateWithLifecycle()
    val catalogRevision by app.offline.revision.collectAsStateWithLifecycle()
    androidx.lifecycle.compose.LifecycleEventEffect(androidx.lifecycle.Lifecycle.Event.ON_RESUME) {
        viewModel.refreshLayeredAuthorization()
    }
    androidx.lifecycle.compose.LifecycleEventEffect(androidx.lifecycle.Lifecycle.Event.ON_PAUSE) {
        viewModel.flushMeasuredGuestCapture()
        viewModel.closeLayeredAi()
    }
    val clerkSession by com.clerk.api.Clerk.sessionFlow.collectAsStateWithLifecycle()
    val clerkReady by com.clerk.api.Clerk.isInitialized.collectAsStateWithLifecycle()
    val activeSession = clerkSession?.takeIf {
        clerkReady && it.status == com.clerk.api.session.Session.SessionStatus.ACTIVE
    }
    LaunchedEffect(activeSession?.id, activeSession?.user?.id) {
        viewModel.refreshLayeredAuthorization()
        viewModel.updateRecentPositionAccount(activeSession?.id)
        viewModel.resetTranslationRequestsForAccount()
    }
    val isReading = state.phase == ReaderViewModel.Phase.Reading
    LaunchedEffect(viewModel, state.selectedVolumeId, isReading) {
        if (isReading) {
            state.selectedVolumeId?.let { viewModel.loadLayeredVolumeTitle(it) }
        }
    }
    DisposableEffect(viewModel) {
        viewModel.beginMeasurement()
        onDispose {
            viewModel.saveCurrentProgress(flushGuest = true)
            viewModel.closeLayeredAi()
            viewModel.endMeasurement()
        }
    }
    val readingWidthClass = ReadingWidthClass.fromWidthDp(
        LocalConfiguration.current.screenWidthDp.toDouble()
    )
    LaunchedEffect(viewModel, readingWidthClass) {
        viewModel.setReadingWidthClass(readingWidthClass)
    }
    // Personal-data writes update a separate shared model. Observe its
    // lists here so bookmark/favorite/note affordances repaint immediately.
    val bookmarks by viewModel.library.bookmarks.collectAsStateWithLifecycle()
    val favorites by viewModel.library.favorites.collectAsStateWithLifecycle()
    val notes by viewModel.library.notes.collectAsStateWithLifecycle()
    val savedItems by viewModel.library.savedItems.collectAsStateWithLifecycle()
    val savedFolders by viewModel.library.folders.collectAsStateWithLifecycle()
    val storedPreferences by app.preferences.preferences.collectAsStateWithLifecycle()
    val preferences = if (viewModel.isLayeredReading) {
        val profile = state.readingProfile
        storedPreferences.copy(
            translationLocale = state.language,
            arabicVisible = profile.arabicVisible ?: storedPreferences.arabicVisible,
            translationVisible = profile.translationVisible ?: storedPreferences.translationVisible
        )
    } else {
        storedPreferences
    }
    val brightness = com.hadithly.app.core.theme.rememberReaderBrightness()
    val systemDark = androidx.compose.foundation.isSystemInDarkTheme()
    val appSettingsColors = LocalHadithlyColors.current
    // R4: the reader honors the ReaderTheme preference; everything outside
    // keeps the app-wide dark canvas.
    val effectiveReaderTheme = if (preferences.usesSeparateReaderTheme) preferences.readerTheme else preferences.appTheme
    val effectiveReaderStyle = preferences.readerStyle.takeIf {
        preferences.usesSeparateReaderTheme
    }
    val surroundings = com.hadithly.app.core.theme.rememberReaderSurroundings(
        effectiveReaderStyle?.appearance ==
            com.hadithly.app.core.preferences.ReaderAppearance.SURROUNDINGS
    )
    val colors = com.hadithly.app.core.theme.ReaderPalettes.resolved(
        effectiveReaderStyle,
        effectiveReaderTheme,
        systemDark,
        surroundings
    )
    com.hadithly.app.core.theme.ReaderSystemBars(
        colors,
        com.hadithly.app.core.theme.ReaderPalettes.resolved(preferences.appTheme, systemDark)
    )

    var showContents by remember { mutableStateOf(false) }
    var showSettings by remember { mutableStateOf(false) }
    var showQuotaPaywall by remember { mutableStateOf(false) }
    var showPageJump by remember { mutableStateOf(false) }
    val aiPanel by viewModel.layeredAiState.collectAsState()
    val modalVisible =
        showContents || showSettings || showPageJump || showQuotaPaywall || aiPanel != null
    val canShowReaderSheets = state.phase == ReaderViewModel.Phase.Reading
    LaunchedEffect(canShowReaderSheets) {
        if (!canShowReaderSheets) {
            showContents = false
            showSettings = false
            showPageJump = false
        }
    }

    fun closeReader() {
        viewModel.closeReaderSession()
        onClose()
    }
    BackHandler {
        when {
            aiPanel != null -> viewModel.closeLayeredAi()
            showQuotaPaywall -> showQuotaPaywall = false
            showPageJump -> showPageJump = false
            showSettings -> showSettings = false
            showContents -> showContents = false
            else -> closeReader()
        }
    }

    // Round 7: the themed reader palette drives EVERY reader surface —
    // the page, the reader menu, and all sheets/dialogs presented from the
    // reader (contents, settings, bookmark, search, saved, paywall) — in
    // all four palettes, never the global app theme.
    val sheetBackdrop = rememberReaderSheetBackdrop()
    CompositionLocalProvider(
        LocalHadithlyColors provides colors,
        LocalReaderSheetBackdrop provides sheetBackdrop,
        com.hadithly.app.core.theme.LocalReaderGlass provides true,
        com.hadithly.app.core.theme.LocalReaderSurroundings provides surroundings,
        com.hadithly.app.core.theme.LocalReaderBrightness provides brightness,
    ) {
        val scenery = com.hadithly.app.core.theme.readerScenery(
            app = com.hadithly.app.core.theme.LocalAppScenery.current,
            reader = com.hadithly.app.core.theme.LocalReaderScenery.current,
            separate = preferences.usesSeparateReaderTheme,
            preset = effectiveReaderStyle?.preset?.let {
                com.hadithly.app.core.theme.WadiScene.entries[it.ordinal]
            }
        )
        val scenicMotionAllowed = com.hadithly.app.core.theme.rememberScenicParallax().enabled
        val scenicOffset = remember(instanceKey) { mutableFloatStateOf(0f) }
        com.hadithly.app.core.theme.ProvideScenery(scenery) {
            MaterialTheme(
                colorScheme = com.hadithly.app.core.theme.nativeColorScheme(
                    colors,
                    colors.background.luminance() < 0.5f
                )
            ) {
                Box(
                    modifier = Modifier
                        .fillMaxSize()
                        .graphicsLayer { renderEffect = sheetBackdrop?.effect }
                        .background(colors.background)
                ) {
                    com.hadithly.app.core.theme.WadiBackdrop(
                        profile = com.hadithly.app.core.theme.WadiBackdropProfile.Reader,
                        readerScroll = scenicOffset.takeIf {
                            scenicMotionAllowed && scenery.visible
                        }
                    )
                    when (val phase = state.phase) {
                        is ReaderViewModel.Phase.LoadingOutline,
                        is ReaderViewModel.Phase.Failed -> ReaderOpeningView(
                            collectionSlug,
                            collectionDisplayTitle(collectionSlug, collectionName),
                            (phase as? ReaderViewModel.Phase.Failed)?.failure,
                            viewModel::retryOpening,
                            ::closeReader
                        )
                        is ReaderViewModel.Phase.Reading -> ReadingView(
                            collectionName = collectionDisplayTitle(collectionSlug, collectionName),
                            viewModel = viewModel,
                            state = state,
                            arabicFontSize = preferences.arabicFontSize,
                            preferences = preferences,
                            instanceKey = instanceKey,
                            modalVisible = modalVisible,
                            sceneryMotionEnabled =
                            scenicMotionAllowed && scenery.visible && scenery.dim < 1f,
                            onSceneryOffset = { scenicOffset.floatValue = it },
                            onOpenContents = { showContents = true },
                            onOpenSettings = { showSettings = true },
                            onOpenPageJump = { showPageJump = true },
                            onShowPaywall = { showQuotaPaywall = true },
                            onClose = ::closeReader,
                            onOpenSaved = {
                                viewModel.closeReaderSession()
                                onOpenSaved()
                            },
                            onOpenSavedReference = onOpenSavedReference
                        )
                    }
                }

                aiPanel?.takeIf { canShowReaderSheets }?.let {
                    LayeredAiSheet(
                        panel = it,
                        readingLocale = state.language,
                        onLocale = viewModel::checkLayeredAi,
                        onExplanation = viewModel::selectLayeredExplanation,
                        onGenerate = viewModel::generateLayeredAi,
                        onCancel = viewModel::cancelLayeredAi,
                        onDismiss = viewModel::closeLayeredAi
                    )
                }

                if (showContents && canShowReaderSheets) {
                    // Long list: settles expanded with the drag handle; sized to
                    // content, never full-screen (no fillMaxHeight anywhere inside).
                    val contentsSheetState =
                        androidx.compose.material3.rememberModalBottomSheetState(
                            skipPartiallyExpanded = false
                        )
                    ModalBottomSheet(
                        onDismissRequest = { showContents = false },
                        sheetState = contentsSheetState,
                        containerColor = rememberReaderSheetSurface(),
                        contentColor = colors.textPrimary
                    ) {
                        val layered = viewModel.isLayeredReading
                        ContentsSheet(
                            volumes = state.volumes,
                            translation = if (preferences.translationVisible) {
                                viewModel.contentsTranslation()
                            } else {
                                null
                            },
                            loadTitles = viewModel::chapterTitles,
                            source = if (layered) {
                                viewModel.currentPageHadiths().firstOrNull()
                            } else {
                                null
                            },
                            selectedVolumeId = state.selectedVolumeId,
                            collectionName = collectionDisplayTitle(collectionSlug, collectionName),
                            arabicVisible = preferences.arabicVisible,
                            readingLocale = if (preferences.translationVisible) {
                                preferences.translationLocale
                            } else {
                                "ar"
                            },
                            onSelect = {
                                viewModel.selectVolume(it)
                                showContents = false
                            },
                            loadVolumeContents = (viewModel::loadLayeredContents).takeIf {
                                layered
                            },
                            loadVolumeTitle = if (layered) {
                                { viewModel.loadLayeredVolumeTitle(it) }
                            } else {
                                null
                            },
                            onSelectChapter = { volumeId, chapter ->
                                viewModel.selectChapter(volumeId, chapter)
                                showContents = false
                            },
                            onJumpToReference = { viewModel.jumpToReference(it) },
                            onJumpToLayeredReference = (viewModel::jumpToLayeredReference).takeIf {
                                layered
                            },
                            onDismiss = { showContents = false }
                        )
                    }
                }

                if (showSettings && canShowReaderSheets) {
                    val referenceOptions = remember(catalogRevision, collectionSlug) {
                        if (onOpenReferenceEdition == null) {
                            emptyList()
                        } else {
                            libraryWorkCards(
                                com.hadithly.app.core.data.Collections.all +
                                    app.offline.curatedCollections()
                            ).firstOrNull { card ->
                                card.editions.any { it.slug == collectionSlug }
                            }
                                ?.editions.orEmpty()
                        }
                    }
                    LaunchedEffect(viewModel) { viewModel.loadLayeredLocales() }
                    val settingsSheetState =
                        androidx.compose.material3.rememberModalBottomSheetState(
                            skipPartiallyExpanded = false
                        )
                    val settingsScope = rememberCoroutineScope()
                    CompositionLocalProvider(
                        LocalHadithlyColors provides appSettingsColors,
                        com.hadithly.app.core.theme.LocalReaderGlass provides false
                    ) {
                        MaterialTheme(
                            colorScheme = com.hadithly.app.core.theme.nativeColorScheme(
                                appSettingsColors,
                                appSettingsColors.background.luminance() < 0.5f
                            )
                        ) {
                            ModalBottomSheet(
                                onDismissRequest = { showSettings = false },
                                sheetState = settingsSheetState,
                                containerColor = rememberReaderSheetSurface(),
                                contentColor = appSettingsColors.textPrimary
                            ) {
                                SettingsSheet(
                                    modifier = Modifier.fillMaxHeight(),
                                    preferences = preferences,
                                    language = state.language,
                                    onLanguage = { viewModel.setLanguage(it) },
                                    publishedLocales = viewModel.publishedTranslationLocales,
                                    layeredTextSettings = if (viewModel.isLayeredReading) {
                                        LayeredTextSettings(
                                            state.readingProfile.copy(
                                                preferredSource = state.readingProfile.preferredFor(
                                                    state.language
                                                )
                                            ),
                                            state.translationOptions,
                                            state.publishedPassages.values
                                                .firstNotNullOfOrNull { block ->
                                                    if (block.selectedBySearch) {
                                                        null
                                                    } else {
                                                        when (val primary = block.primary) {
                                                            is LayeredReadingTranslation.Available ->
                                                                primary.option
                                                            is LayeredReadingTranslation.MissingText ->
                                                                primary.option
                                                            else -> null
                                                        }
                                                    }
                                                },
                                            collectionSlug,
                                            state.referenceSubtitle ?: collectionName,
                                            referenceOptions,
                                            onChooseSource = viewModel::choosePublishedSource,
                                            onChooseComparison = viewModel::chooseComparison,
                                            onFillMissing = viewModel::setPublishedFallback,
                                            estimateOffline = viewModel::downloadEstimate,
                                            downloadOffline = viewModel::downloadReference,
                                            onShowPublisherExplanations = {
                                                app.preferences.setShowPublisherExplanations(it)
                                            },
                                            onReference = { edition ->
                                                if (viewModel.rememberReferenceEdition(
                                                        edition.slug
                                                    )
                                                ) {
                                                    viewModel.closeReaderSession()
                                                    onOpenReferenceEdition?.invoke(
                                                        edition.slug,
                                                        edition.name
                                                    )
                                                }
                                            }
                                        )
                                    } else {
                                        null
                                    },
                                    onArabicFontSize = app.preferences::setArabicFontSize,
                                    onStepVisibleTextSize = app.preferences::stepVisibleTextSize,
                                    onTranslationFontSize = app.preferences::setTranslationFontSize,
                                    onTranslationFont = app.preferences::setTranslationFont,
                                    onArabicType = app.preferences::setArabicType,
                                    onTranslationType = app.preferences::setTranslationType,
                                    onReaderPreset = app.preferences::setReaderPreset,
                                    onReaderAppearance = app.preferences::setReaderAppearance,
                                    onTheme = {
                                        app.preferences.setSeparateReaderTheme(true)
                                        app.preferences.setReaderTheme(it)
                                    },
                                    onArabicFont = app.preferences::setArabicFont,
                                    onVisibility = { arabic: Boolean?, translation: Boolean? ->
                                        if (viewModel.isLayeredReading) {
                                            viewModel.setLayeredTextVisibility(arabic, translation)
                                        } else {
                                            app.preferences.setVisibility(
                                                arabic = arabic,
                                                translation = translation
                                            )
                                        }
                                    },
                                    onDismiss = { showSettings = false },
                                    onExpand = {
                                        settingsScope.launch {
                                            settingsSheetState.expand()
                                        }
                                    }
                                )
                            }
                        }
                    }
                }

                if (showPageJump && canShowReaderSheets) {
                    val initialJump =
                        remember(showPageJump) { state.selectedVolumeId to state.pageIndex }
                    ModalBottomSheet(
                        onDismissRequest = { showPageJump = false },
                        sheetState = androidx.compose.material3.rememberModalBottomSheetState(
                            skipPartiallyExpanded = true
                        ),
                        dragHandle = {
                            Box(
                                Modifier
                                    .padding(top = Spacing.sm, bottom = Spacing.sm)
                                    .width(36.dp)
                                    .height(4.dp)
                                    .background(
                                        colors.textSecondary.copy(alpha = 0.4f),
                                        CircleShape
                                    )
                            )
                        },
                        containerColor = rememberReaderSheetSurface(),
                        contentColor = colors.textPrimary
                    ) {
                        val volumeId = initialJump.first
                        if (volumeId != null) {
                            ReaderJumpSheet(
                                viewModel = viewModel,
                                initialVolumeId = volumeId,
                                initialPageIndex = initialJump.second,
                                onDismiss = { showPageJump = false }
                            )
                        }
                    }
                }

                if (showQuotaPaywall) {
                    QuotaPaywallSheet(
                        purchases = app.purchases,
                        onDismiss = { showQuotaPaywall = false },
                        onUnlocked = {
                            app.appScope.launch {
                                kotlinx.coroutines.delay(1_000)
                                viewModel.retryTranslationsAfterPurchase()
                            }
                        }
                    )
                }
            }
        }
    }
}

@Composable
private fun ReaderOpeningView(
    collectionSlug: String,
    collectionName: String,
    failure: ReaderViewModel.OpeningFailure?,
    onRetry: () -> Unit,
    onClose: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(Spacing.md, Alignment.CenterVertically),
        modifier = Modifier
            .fillMaxSize()
            .statusBarsPadding()
            .navigationBarsPadding()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = Spacing.xxl, vertical = Spacing.lg)
    ) {
        com.hadithly.app.features.library.CollectionCover(
            collectionSlug,
            Modifier.size(62.dp, 94.dp)
        )
        Text(
            collectionName,
            style = MaterialTheme.typography.headlineSmall,
            color = colors.textPrimary,
            textAlign = TextAlign.Center
        )
        if (failure == null) {
            Text(
                nativeText("Loading…"),
                color = colors.textSecondary,
                modifier = Modifier.testTag("reader.loading").semantics {
                    liveRegion =
                        LiveRegionMode.Polite
                }
            )
        } else {
            val title = when (failure) {
                ReaderViewModel.OpeningFailure.Connection -> R.string.reader_opening_unreachable
                ReaderViewModel.OpeningFailure.Outline -> R.string.reader_opening_outline_failed
                ReaderViewModel.OpeningFailure.Page -> R.string.reader_opening_page_failed
                ReaderViewModel.OpeningFailure.ExactPassage -> R.string.reader_opening_exact_passage
                ReaderViewModel.OpeningFailure.EmptyOutline -> R.string.reader_opening_empty_outline
                ReaderViewModel.OpeningFailure.EmptyPage -> R.string.reader_opening_empty_page
            }
            Text(
                stringResource(title),
                color = colors.textPrimary,
                textAlign = TextAlign.Center,
                modifier = Modifier.testTag("reader.opening.error").semantics {
                    liveRegion =
                        LiveRegionMode.Polite
                }
            )
            if (failure == ReaderViewModel.OpeningFailure.Connection) {
                Text(
                    nativeText("Check your connection and try again."),
                    style = ChromeType.label,
                    color = colors.textSecondary,
                    textAlign = TextAlign.Center
                )
            }
        }
        val buttonColors = ButtonDefaults.buttonColors(
            containerColor = colors.interactive,
            contentColor = colors.onInteractive
        )
        val padding = PaddingValues(horizontal = Spacing.lg, vertical = Spacing.sm)
        val buttonSize = Modifier.sizeIn(minWidth = 100.dp, minHeight = 48.dp)
        FlowRow(
            horizontalArrangement = Arrangement.spacedBy(Spacing.sm, Alignment.CenterHorizontally),
            verticalArrangement = Arrangement.spacedBy(Spacing.sm)
        ) {
            Button(
                onClick = onClose,
                modifier = buttonSize.testTag("reader.opening.close"),
                shape = CircleShape,
                colors = buttonColors,
                contentPadding = padding
            ) { Text(nativeText("Close"), fontWeight = FontWeight.SemiBold) }
            if (failure != null) {
                Button(
                    onClick = onRetry,
                    modifier = buttonSize.testTag("reader.opening.retry"),
                    shape = CircleShape,
                    colors = buttonColors,
                    contentPadding = padding
                ) { Text(nativeText("Retry"), fontWeight = FontWeight.SemiBold) }
            }
        }
    }
}

private class FrozenReaderPage(
    val page: ReaderViewModel.PreparedPage,
    val state: ReaderViewModel.ReaderState,
    val firstItem: Int,
    val offset: Int,
    ready: Boolean,
) {
    val destinationAlpha = Animatable(0f)
    var ready by mutableStateOf(ready)
}

internal object ReaderCurlPrototype {
    var enabled by mutableStateOf(false)
    @Volatile var observedTouch = false
    @Volatile var observedProgress = 0f
    @Volatile var observedDragX = 0f
    @Volatile var observedDragY = 0f
    @Volatile var observedMeshDragX = 0f
    @Volatile var observedMeshDragY = 0f
    @Volatile var observedMeshReady = false
    @Volatile var observedMeshActive = false
    @Volatile var observedMeshRecorded = false
    @Volatile var observedMeshDrawn = false
}

@Composable
private fun ReadingView(
    collectionName: String,
    viewModel: ReaderViewModel,
    state: ReaderViewModel.ReaderState,
    arabicFontSize: Float,
    preferences: ReaderPreferences,
    instanceKey: Long,
    modalVisible: Boolean,
    sceneryMotionEnabled: Boolean,
    onSceneryOffset: (Float) -> Unit,
    onOpenContents: () -> Unit,
    onOpenSettings: () -> Unit,
    onOpenPageJump: () -> Unit,
    onShowPaywall: () -> Unit,
    onClose: () -> Unit,
    onOpenSaved: () -> Unit,
    onOpenSavedReference: ((HadithRef) -> Unit)?
) {
    val colors = LocalHadithlyColors.current
    val experience = com.hadithly.app.HadithlyApplication.instance().readerExperience
    val speaker = rememberReaderSpeaker()
    val androidView = LocalView.current
    var readerMenuExpanded by remember { mutableStateOf(false) }
    var showSearch by remember { mutableStateOf(false) }
    var showReaderSaved by remember { mutableStateOf(false) }
    var showSavedOpenError by remember { mutableStateOf(false) }
    val headerConfiguration = LocalConfiguration.current
    val headerDensity = LocalDensity.current
    var progressHeaderHeight by remember(
        headerConfiguration.locales[0].toLanguageTag(),
        headerConfiguration.screenWidthDp,
        headerDensity.fontScale
    ) {
        mutableStateOf(56.dp)
    }
    var showBookmarkPlacement by remember { mutableStateOf(false) }
    val menuVisible = readerMenuExpanded && (state.chromeVisible || state.speechPassage != null)
    val menuFrost = LocalReaderSheetBackdrop.current?.frost
    val readerOverlayVisible = showBookmarkPlacement || showSearch || showReaderSaved || menuVisible
    BackHandler(enabled = !modalVisible && readerOverlayVisible) {
        when {
            showBookmarkPlacement -> showBookmarkPlacement = false
            showSearch -> showSearch = false
            showReaderSaved -> showReaderSaved = false
            else -> readerMenuExpanded = false
        }
    }
    val bookmarks by viewModel.library.bookmarks.collectAsStateWithLifecycle()
    val favorites by viewModel.library.favorites.collectAsStateWithLifecycle()
    val notes by viewModel.library.notes.collectAsStateWithLifecycle()
    val savedItems by viewModel.library.savedItems.collectAsStateWithLifecycle()
    val savedFolders by viewModel.library.folders.collectAsStateWithLifecycle()
    val coroutine = rememberCoroutineScope()
    val pagingPolicy = remember(preferences) { ReaderPagingPolicy(preferences) }
    val reduceMotion = !com.hadithly.app.core.theme.rememberMotionAllowed()
    val pageTransition by experience.pageTransition.collectAsStateWithLifecycle()
    val curl =
        !reduceMotion &&
            (
                pageTransition == com.hadithly.app.core.preferences.ReaderPageTransition.CURL ||
                    (com.hadithly.app.BuildConfig.DEBUG && ReaderCurlPrototype.enabled)
                )
    val fastFade =
        pageTransition == com.hadithly.app.core.preferences.ReaderPageTransition.FAST_FADE &&
            !reduceMotion &&
            !curl
    var activeListState by remember { mutableStateOf<LazyListState?>(null) }
    val fadeListState = rememberLazyListState()
    val curlPreviousState = rememberLazyListState()
    val curlCurrentState = rememberLazyListState()
    val curlNextState = rememberLazyListState()
    val curlListStates = listOf(curlPreviousState, curlCurrentState, curlNextState)
    val curlTouch = remember { ReaderCurlTouch() }
    var fadingPage by remember { mutableStateOf<FrozenReaderPage?>(null) }
    LaunchedEffect(fastFade) { if (!fastFade) fadingPage = null }

    fun toggleChrome() {
        if (!state.chromeVisible) readerMenuExpanded = false
        viewModel.toggleChrome()
    }

    val currentPage = viewModel.preparedCurrent()
    val previousPage = viewModel.preparedNeighbor(ReaderPageTurn.PREVIOUS)
    val nextPage = viewModel.preparedNeighbor(ReaderPageTurn.NEXT)
    val freshSlots = listOf(previousPage, currentPage, nextPage)
    var frozenSlots by remember { mutableStateOf<List<ReaderViewModel.PreparedPage?>?>(null) }
    val frozenCurrent = frozenSlots?.getOrNull(1)
    val frozenOriginIsCurrent =
        currentPage != null && frozenCurrent?.volume == currentPage.volume &&
            frozenCurrent.index == currentPage.index && frozenCurrent.page == currentPage.page &&
            frozenCurrent.epoch == currentPage.epoch
    val slots = if (frozenOriginIsCurrent) frozenSlots ?: freshSlots else freshSlots
    val pagerState = rememberPagerState(initialPage = 1, pageCount = { 3 })
    LaunchedEffect(curl, pagerState) {
        if (curl) {
            snapshotFlow {
                pagerState.currentPage - pagerState.settledPage +
                    pagerState.currentPageOffsetFraction
            }
                .collect { ReaderCurlPrototype.observedProgress = it }
        }
    }
    val committedIdentity = currentPage?.let { listOf(it.volume, it.index, it.page, it.epoch) }
    val currentReaderState = rememberUpdatedState(state)
    fun beginFade() {
        val page = currentPage ?: return
        val list = activeListState ?: return
        if (fastFade) {
            val index = list.firstVisibleItemIndex
            val offset = list.firstVisibleItemScrollOffset
            fadingPage = FrozenReaderPage(
                page,
                state,
                index,
                offset,
                fadeListState.firstVisibleItemIndex == index &&
                    fadeListState.firstVisibleItemScrollOffset == offset
            )
        }
    }
    LaunchedEffect(activeListState, curl) {
        val active = activeListState ?: return@LaunchedEffect
        if (!curl) return@LaunchedEffect
        snapshotFlow { active.firstVisibleItemIndex to active.firstVisibleItemScrollOffset }
            .distinctUntilChanged().collect { (index, offset) ->
                curlCurrentState.scrollToItem(index, offset)
            }
    }
    LaunchedEffect(activeListState, fastFade) {
        val active = activeListState ?: return@LaunchedEffect
        if (!fastFade) return@LaunchedEffect
        snapshotFlow {
            if (fadingPage ==
                null
            ) {
                active.firstVisibleItemIndex to active.firstVisibleItemScrollOffset
            } else {
                null
            }
        }.filterNotNull().distinctUntilChanged().collect { (index, offset) ->
            fadeListState.scrollToItem(index, offset)
        }
    }
    LaunchedEffect(fadingPage) {
        val frozen = fadingPage ?: return@LaunchedEffect
        if (!frozen.ready) {
            fadeListState.scrollToItem(frozen.firstItem, frozen.offset)
            withFrameNanos { }
            frozen.ready = true
        }
    }
    val lastIdentity = remember { arrayOf(committedIdentity) }
    SideEffect {
        if (lastIdentity[0] != committedIdentity) {
            lastIdentity[0] = committedIdentity
            frozenSlots = null
            pagerState.requestScrollToPage(1)
        }
    }
    LaunchedEffect(fadingPage, committedIdentity) {
        val frozen = fadingPage ?: return@LaunchedEffect
        if (committedIdentity ==
            listOf(frozen.page.volume, frozen.page.index, frozen.page.page, frozen.page.epoch)
        ) {
            return@LaunchedEffect
        }
        snapshotFlow {
            !pagerState.isScrollInProgress && pagerState.currentPage == 1 &&
                pagerState.settledPage == 1
        }
            .first { it }
        withFrameNanos { }
        frozen.destinationAlpha.animateTo(1f, tween(180))
        if (fadingPage === frozen) fadingPage = null
    }
    val currentFirstHadithId = state.pages.getOrNull(state.pageIndex)?.items?.firstOrNull()?._id
    LaunchedEffect(currentFirstHadithId) {
        if (currentFirstHadithId != null) viewModel.saveCurrentProgress()
    }
    LaunchedEffect(pagerState) {
        snapshotFlow { pagerState.isScrollInProgress to pagerState.settledPage }
            .distinctUntilChanged().collect { (scrolling, slot) ->
                if (!scrolling && !curlTouch.pressed) {
                    curlTouch.start = null
                    curlTouch.current = null
                    curlTouch.releasedProgress = null
                }
                if (!scrolling && slot != 1) {
                    val committed =
                        frozenSlots?.getOrNull(slot)?.let {
                            viewModel.commitPreparedNeighbor(it)
                        } ==
                            true
                    if (!committed) {
                        frozenSlots = null
                        pagerState.requestScrollToPage(1)
                    }
                } else if (!scrolling && slot == 1) {
                    frozenSlots = null
                    if (fadingPage?.page?.let {
                            it.volume ==
                                currentReaderState.value.selectedVolumeId &&
                                it.index == currentReaderState.value.pageIndex
                        } ==
                        true
                    ) {
                        fadingPage = null
                    }
                }
            }
    }

    // A layout-affecting preference change (font, size, visibility, transla-
    // tion locale) invalidates the raw offset; the semantic anchor restores
    // the exact position against the new layout signature.
    LaunchedEffect(
        preferences.layoutProjection,
        state.readingProfile,
        state.publishedPassages[currentPage?.page?.items?.firstOrNull()?.internalId],
        headerConfiguration.orientation
    ) {
        viewModel.reanchorAfterLayoutChange()
    }

    // Reduce Motion: follow the system animator scale; snap instead of
    // animating page turns when animation is disabled.
    val context = androidx.compose.ui.platform.LocalContext.current

    // The page remains full-bleed while native window insets animate the
    // status bar with focused mode. Reader controls animate independently.
    // Page content never moves or re-composes layout.
    val focused = !state.chromeVisible
    val accessibility = context.getSystemService(AccessibilityManager::class.java)
    fun accessibilityInUse() = accessibility.getEnabledAccessibilityServiceList(
        AccessibilityServiceInfo.FEEDBACK_ALL_MASK
    ).isNotEmpty()
    var accessibilityActive by remember(accessibility) { mutableStateOf(accessibilityInUse()) }
    var windowFocused by remember(androidView) { mutableStateOf(androidView.hasWindowFocus()) }
    DisposableEffect(androidView, accessibility) {
        val windowListener = ViewTreeObserver.OnWindowFocusChangeListener { hasFocus ->
            windowFocused = hasFocus
            if (hasFocus) accessibilityActive = accessibilityInUse()
        }
        val accessibilityListener = AccessibilityManager.AccessibilityStateChangeListener {
            accessibilityActive = accessibilityInUse()
        }
        androidView.viewTreeObserver.addOnWindowFocusChangeListener(windowListener)
        accessibility.addAccessibilityStateChangeListener(accessibilityListener)
        onDispose {
            androidView.viewTreeObserver.removeOnWindowFocusChangeListener(windowListener)
            accessibility.removeAccessibilityStateChangeListener(accessibilityListener)
        }
    }
    val sceneryStationary =
        !sceneryMotionEnabled || reduceMotion || accessibilityActive ||
            headerDensity.fontScale >= 1.5f
    LaunchedEffect(activeListState, committedIdentity, headerDensity.density, sceneryStationary) {
        val list = activeListState
        if (list == null || sceneryStationary) {
            onSceneryOffset(0f)
            return@LaunchedEffect
        }
        val offsets = com.hadithly.app.core.theme.ReaderScenicOffset()
        snapshotFlow {
            val density = headerDensity.density
            Triple(
                list.firstVisibleItemIndex,
                list.firstVisibleItemScrollOffset / density,
                list.layoutInfo.visibleItemsInfo.filter { it.index < 32 }.map {
                    it.index to
                        it.size / density
                }
            )
        }.collect { (index, offset, sizes) ->
            onSceneryOffset(offsets.measure(index, offset, sizes))
        }
    }
    var touching by remember { mutableStateOf(false) }
    val canResolvePassage = windowFocused && !modalVisible && !readerOverlayVisible
    val guestActivity = LocalGuestReadingActivity.current
    val guestReaderTicket = remember(viewModel, instanceKey) { Any() }
    val currentRows = currentPage?.window?.rows ?: currentPage?.page?.items.orEmpty()
    val countsGuestReading = guestActivity != null && canResolvePassage && currentRows.isNotEmpty()
    androidx.lifecycle.compose.LifecycleResumeEffect(
        guestActivity,
        countsGuestReading,
        guestReaderTicket
    ) {
        if (countsGuestReading) guestActivity?.readerVisible(guestReaderTicket, true)
        onPauseOrDispose { guestActivity?.readerVisible(guestReaderTicket, false) }
    }
    val recordsGuestReading = countsGuestReading && guestActivity?.progress?.trackingEnabled == true
    LaunchedEffect(guestActivity, recordsGuestReading, guestReaderTicket) {
        if (guestActivity != null && recordsGuestReading) {
            while (true) {
                delay(15_000)
                guestActivity.checkpoint(guestReaderTicket)
            }
        }
    }
    val recordGuestInteraction by rememberUpdatedState<() -> Unit>({
        if (countsGuestReading) guestActivity?.interact(guestReaderTicket)
    })
    androidx.lifecycle.compose.LifecycleResumeEffect(
        viewModel,
        canResolvePassage,
        preferences.automaticTranslationChoice
    ) {
        viewModel.setOpenedTranslationVisible(canResolvePassage)
        onPauseOrDispose { viewModel.setOpenedTranslationVisible(false) }
    }
    val activity = remember(androidView) {
        generateSequence(androidView.context) { context ->
            (context as? android.content.ContextWrapper)?.baseContext
        }.filterIsInstance<ComponentActivity>().firstOrNull()
    }
    val orientation = activity?.let { rememberReaderOrientation(it, androidView, instanceKey) }
    DisposableEffect(activity) {
        onDispose {
            activity?.window?.let { window ->
                WindowInsetsControllerCompat(window, androidView)
                    .show(WindowInsetsCompat.Type.statusBars())
            }
        }
    }
    LaunchedEffect(activity, focused, colors.background) {
        activity?.window?.let { window ->
            val controller = WindowInsetsControllerCompat(window, androidView)
            controller.isAppearanceLightStatusBars = colors.background.luminance() > 0.5f
            controller.systemBarsBehavior =
                WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            if (focused) {
                controller.hide(WindowInsetsCompat.Type.statusBars())
            } else {
                controller.show(WindowInsetsCompat.Type.statusBars())
            }
        }
    }
    val chromeAnim: FiniteAnimationSpec<Float> =
        if (reduceMotion) snap() else tween(200)
    // Unfocused chrome (pills row, bottom chrome, corner label): visible in
    // unfocused mode — shrinks while fading out, grows while fading in.
    val chromeAlpha = animateFloatAsState(
        targetValue = if (state.chromeVisible) 1f else 0f,
        animationSpec = chromeAnim,
        label = "readerChromeAlpha"
    )
    val chromeScale = animateFloatAsState(
        targetValue = if (state.chromeVisible) 1f else 0.96f,
        animationSpec = chromeAnim,
        label = "readerChromeScale"
    )

    fun turnPage(turn: ReaderPageTurn): Boolean {
        val pill = if (turn ==
            ReaderPageTurn.PREVIOUS
        ) {
            viewModel.pagePills().previous
        } else {
            viewModel.pagePills().next
        }
        if (pill == null) return false
        val slot = if (turn == ReaderPageTurn.PREVIOUS) 0 else 2
        if (slots[slot] == null) {
            viewModel.followPill(pill)
        } else {
            if (frozenSlots == null) frozenSlots = slots
            beginFade()
            if (reduceMotion) {
                coroutine.launch { pagerState.scrollToPage(slot) }
            } else {
                coroutine.launch { pagerState.animateScrollToPage(slot) }
            }
        }
        return true
    }

    val previousPageAction = nativeText("Previous page")
    val nextPageAction = nativeText("Next page")
    val controlsAction =
        nativeText(if (state.chromeVisible) "Hide reader controls" else "Show reader controls")
    val accessibilityActions = buildList {
        add(
            CustomAccessibilityAction(
                controlsAction,
                action = {
                    toggleChrome()
                    true
                }
            )
        )
        if (viewModel.pagePills().previous != null) {
            add(CustomAccessibilityAction(previousPageAction) { turnPage(ReaderPageTurn.PREVIOUS) })
        }
        if (viewModel.pagePills().next != null) {
            add(CustomAccessibilityAction(nextPageAction) { turnPage(ReaderPageTurn.NEXT) })
        }
    }

    // Intra-page scroll fraction drives the dynamic page bars (item 6).
    // Reset on every page turn; ReaderPage reports (page, fraction) pairs
    // so a stale late emission cannot move another page's bar.
    val pageScroll = remember { mutableStateOf(0 to 0f) }
    LaunchedEffect(state.selectedVolumeId, state.pageIndex) {
        pageScroll.value = state.pageIndex to 0f
    }

    val totalPages = viewModel.totalPages()
    val volumeFraction = volumeProgressFraction(
        volumeCount = state.volumes.size,
        selectedIndex = state.volumes.indexOfFirst { it.volumeId == state.selectedVolumeId }
    )
    // Unfocused pills (Sajda `208 page` + `11 juz` style): the Page pill
    // fills with the intra-page scroll fraction; the Volume pill fills with
    // the current page fraction within the volume (static outline fraction
    // only until the backend reports a page total).
    val activeOutlineVolume = state.volumes.firstOrNull { it.volumeId == state.selectedVolumeId }
    val unfocusedVolumeNumber = activeOutlineVolume?.let(::volumeHeaderNumber)
        ?: state.volumes
            .indexOfFirst { it.volumeId == state.selectedVolumeId }
            .takeIf { it >= 0 }
            ?.plus(1)

    Box(
        modifier = Modifier
            .fillMaxSize()
            .windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Horizontal))
            .onPreviewKeyEvent {
                recordGuestInteraction()
                false
            }
            .pointerInput(curl) {
                awaitEachGesture {
                    val down =
                        awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
                    if (curl) {
                        ReaderCurlPrototype.observedTouch = true
                        curlTouch.start = down.position
                        curlTouch.current = down.position
                        curlTouch.releasedProgress = null
                        curlTouch.pressed = true
                    }
                    touching = true
                    recordGuestInteraction()
                    try {
                        do {
                            val event = awaitPointerEvent(PointerEventPass.Final)
                            if (curl) {
                                event.changes.firstOrNull { it.id == down.id }?.let {
                                    curlTouch.current = it.position
                                    ReaderCurlPrototype.observedDragX =
                                        it.position.x - down.position.x
                                    ReaderCurlPrototype.observedDragY =
                                        it.position.y - down.position.y
                                }
                            }
                        } while (event.changes.any { it.pressed })
                    } finally {
                        if (curl) {
                            val progress =
                                pagerState.currentPage - pagerState.settledPage +
                                    pagerState.currentPageOffsetFraction
                            curlTouch.releasedProgress =
                                progress.takeIf { kotlin.math.abs(it) > .0001f }
                            curlTouch.pressed = false
                            if (curlTouch.releasedProgress == null &&
                                !pagerState.isScrollInProgress
                            ) {
                                curlTouch.start = null
                                curlTouch.current = null
                            }
                        }
                        touching = false
                        recordGuestInteraction()
                    }
                }
            }
            .semantics { customActions = accessibilityActions }
    ) {
        val frozen = fadingPage
        val previewPage = frozen?.page ?: currentPage
        val previewState = frozen?.state ?: state
        if (fastFade && previewPage != null) {
            val frozenPills =
                pagePillsForPage(
                    previewPage.index,
                    previewState.pages,
                    previewState.volumes,
                    previewPage.volume,
                    skipEmptyVolumes = viewModel.isLayeredReading
                )
            Box(Modifier.fillMaxSize().background(colors.background).clearAndSetSemantics {}) {
                key(previewPage.volume, previewPage.index, previewPage.page) {
                    ReaderPage(
                        viewModel = viewModel, state = previewState,
                        collectionName = collectionName,
                        hadiths = previewPage.window?.rows ?: previewPage.page.items,
                        arabicFontSize = arabicFontSize, preferences = preferences, pagingPolicy = pagingPolicy,
                        pageIndex = previewPage.index, isActivePage = false, pillState = frozenPills,
                        verticalLanding = null, topContentPadding = progressHeaderHeight, isSentinel = false,
                        chromeAlpha = chromeAlpha, chromeScale = chromeScale, onFollowPill = {
                        }, onTap = {},
                        onScrollChrome = {}, onPageScrollFraction = { _, _ -> }, onShowPaywall = {},
                        listStateOverride = fadeListState, isVisualCopy = true
                    )
                }
            }
        }
        @Composable fun CurlPage(slot: Int, visualCopy: Boolean) {
            val context = slots[slot]
            if (context == null) {
                Box(Modifier.fillMaxSize()) {
                    if (slot ==
                        1
                    ) {
                        com.hadithly.app.core.theme.ArticleLoadingView(
                            nativeText("Loading page")
                        )
                    }
                }
            } else {
                val active =
                    !visualCopy && state.selectedVolumeId == context.volume &&
                        state.pageIndex == context.index &&
                        state.pages.getOrNull(state.pageIndex) == context.page
                val pages = (
                    if (state.selectedVolumeId ==
                        context.volume
                    ) {
                        state.pages
                    } else {
                        emptyList()
                    }
                    ).toMutableList().apply {
                    while (size <= context.index) add(ReaderPageResult())
                    this[context.index] = context.page
                }
                val preview = context.takeIf {
                    viewModel.isLayeredReading &&
                        (state.selectedVolumeId != it.volume || state.pageIndex != it.index)
                }?.let { viewModel.previewPassages(it) }
                val pageState = state.copy(
                    publishedPassages = preview ?: state.publishedPassages,
                    selectedVolumeId = context.volume,
                    pageIndex = context.index,
                    pages = pages,
                    translations = if (preview != null) {
                        preview.loadedTexts()
                    } else if (state.selectedVolumeId ==
                        context.volume
                    ) {
                        state.translations
                    } else {
                        emptyMap()
                    },
                    translationAllowances = if (state.selectedVolumeId ==
                        context.volume
                    ) {
                        state.translationAllowances
                    } else {
                        emptyMap()
                    },
                    verticalLanding = if (active) state.verticalLanding else context.landing
                )
                val pagePillState = pagePillsForPage(
                    context.index,
                    pages,
                    state.volumes,
                    context.volume,
                    skipEmptyVolumes = viewModel.isLayeredReading
                )
                ReaderPage(
                    viewModel = viewModel,
                    state = pageState,
                    collectionName = collectionName,
                    hadiths = context.window?.rows ?: context.page.items,
                    window = context.window,
                    mayExtend = active && slot == 1 && windowFocused && !touching &&
                        !modalVisible && !readerOverlayVisible && frozenSlots == null &&
                        fadingPage == null && !pagerState.isScrollInProgress &&
                        pagerState.currentPage == 1 && pagerState.settledPage == 1 &&
                        pagerState.currentPageOffsetFraction == 0f,
                    arabicFontSize = arabicFontSize,
                    preferences = preferences,
                    pagingPolicy = pagingPolicy,
                    pageIndex = context.index,
                    isActivePage = active,
                    pillState = if (active) viewModel.pagePills() else pagePillState,
                    verticalLanding = if (active) state.verticalLanding else context.landing,
                    topContentPadding = progressHeaderHeight,
                    isSentinel = false,
                    chromeAlpha = chromeAlpha,
                    chromeScale = chromeScale,
                    onFollowPill = { if (active) turnPage(it.turn) },
                    onCurlEdgeTap = if (curl &&
                        active
                    ) {
                        { if (!pagerState.isScrollInProgress) turnPage(it) }
                    } else {
                        null
                    },
                    onTap = {
                        if (active) {
                            ReaderHaptics.perform(androidView, ReaderHapticKind.TAP_TOGGLE)
                            toggleChrome()
                        }
                    },
                    onScrollChrome = { visible ->
                        if (active && windowFocused && !accessibilityActive &&
                            !modalVisible && !readerOverlayVisible && state.speechPassage == null
                        ) {
                            if (!visible) readerMenuExpanded = false
                            viewModel.setChromeVisible(visible)
                        }
                    },
                    onPageScrollFraction = { page, fraction ->
                        if (active) {
                            pageScroll.value =
                                page to fraction
                        }
                    },
                    onShowPaywall = { if (active) onShowPaywall() },
                    onActiveListState = { activeListState = it },
                    listStateOverride = if (visualCopy) curlListStates[slot] else null,
                    isVisualCopy = visualCopy
                )
            }
        }
        if (curl) {
            val origin = pagerState.settledPage
            val progress = pagerState.currentPage - origin + pagerState.currentPageOffsetFraction
            val underlay = if (progress > 0f) origin + 1 else origin
            for (slot in slots.indices) {
                Box(
                    Modifier.fillMaxSize().graphicsLayer {
                        alpha = if (progress != 0f && slot ==
                            underlay
                        ) {
                            1f
                        } else {
                            0f
                        }
                    }
                        .clearAndSetSemantics {}
                ) {
                    key(slots[slot]?.volume, slots[slot]?.index, slots[slot]?.page) {
                        CurlPage(slot, visualCopy = true)
                    }
                }
            }
        }
        DirectionAwareHorizontalPager(
            state = pagerState,
            policy = pagingPolicy,
            layeredSlide = !reduceMotion && !curl,
            curl = curl,
            curlTouch = curlTouch,
            pageKey = { slot ->
                slots[slot]?.let { context ->
                    val page = context.page
                    val items = page.items.joinToString("|") { it.internalId }
                    "${context.volume}:${context.index}:${page.pageKey}:" +
                        "${page.contentVersion}:${page.paginationVersion}:$items"
                } ?: "empty-slot-$slot"
            },
            isMissingPage = { slot -> slots.getOrNull(slot) == null },
            onMissingPage = { slot ->
                turnPage(
                    if (slot ==
                        0
                    ) {
                        ReaderPageTurn.PREVIOUS
                    } else {
                        ReaderPageTurn.NEXT
                    }
                )
            },
            captureGestureValidity = {
                val origin = viewModel.preparedCurrent()
                val pills = viewModel.pagePills()
                val valid: () -> Boolean = {
                    viewModel.isPreparedOriginCurrent(origin) &&
                        viewModel.pagePills() == pills
                }
                valid
            },
            onUserDragStart = {
                if (frozenSlots == null) frozenSlots = slots
                beginFade()
                viewModel.cancelPendingTurn()
            },
            modifier = Modifier.fillMaxSize().graphicsLayer {
                renderEffect = if (menuVisible) menuFrost else null
                alpha =
                    if (menuVisible && menuFrost == null) {
                        .16f
                    } else if (fastFade) {
                        fadingPage?.takeIf {
                            it.ready
                        }?.destinationAlpha?.value ?: 1f
                    } else {
                        1f
                    }
            }
        ) { slot -> CurlPage(slot, visualCopy = false) }

        state.pendingTurn?.let { pending ->
            Surface(
                modifier = Modifier.align(
                    Alignment.TopCenter
                ).statusBarsPadding().padding(top = 56.dp)
                    .testTag("reader.pendingTurn")
                    .semantics { liveRegion = LiveRegionMode.Polite },
                shape = ChromeShapes.panel
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier.padding(horizontal = Spacing.md)
                ) {
                    Text(
                        nativeText(
                            if (pending.status ==
                                ReaderViewModel.TurnStatus.LOADING
                            ) {
                                "Loading page"
                            } else {
                                "Could not load page"
                            }
                        )
                    )
                    if (pending.status == ReaderViewModel.TurnStatus.FAILED) {
                        TextButton(onClick = viewModel::retryPendingTurn) {
                            Text(nativeText("Retry"))
                        }
                    }
                    TextButton(onClick = viewModel::cancelPendingTurn) {
                        Text(nativeText("Cancel"))
                    }
                }
            }
        }

        if (!showReaderSaved) {
            Column(
                modifier = Modifier.align(Alignment.BottomCenter)
                    .navigationBarsPadding()
                    .padding(horizontal = Spacing.xl)
                    .padding(bottom = if (state.chromeVisible) 96.dp else 20.dp),
                verticalArrangement = Arrangement.spacedBy(Spacing.sm),
                horizontalAlignment = Alignment.CenterHorizontally
            ) {
                if (!state.chromeVisible ||
                    !readerMenuExpanded
                ) {
                    ReaderActionHint(experience, Modifier.fillMaxWidth())
                }
                com.hadithly.app.features.saved.SavedUndoBanner(
                    testTag = "reader.undoBanner",
                    controller = viewModel.library.undo
                )
            }
        }

        ReaderProgressHUD(
            pageScroll,
            pageScroll.value.first.takeIf {
                it in state.pageIndex..(currentPage?.window?.lastIndex ?: state.pageIndex)
            } ?: state.pageIndex,
            totalPages, unfocusedVolumeNumber, volumeFraction,
            state.chromeVisible, reduceMotion, onHeaderHeight = {
                progressHeaderHeight =
                    maxOf(progressHeaderHeight, it + 8.dp)
            },
            onOpenJump = if (currentPage != null) onOpenPageJump else null,
            unfocusedSectionNumber = activeOutlineVolume?.sourceSectionNumber
        )

        AnimatedVisibility(
            visible = orientation?.showCorner == true && windowFocused,
            enter = fadeIn(chromeAnim),
            exit = fadeOut(chromeAnim),
            modifier = Modifier.align(Alignment.TopEnd)
                .padding(top = progressHeaderHeight, end = Spacing.lg)
        ) {
            orientation?.let {
                ReaderOrientationButton(it, Modifier.size(52.dp), "reader.orientation.corner")
            }
        }

        AnimatedVisibility(
            visible = state.chromeVisible || state.speechPassage != null,
            enter = fadeIn(chromeAnim) + scaleIn(chromeAnim, initialScale = 0.96f),
            exit = fadeOut(chromeAnim) + scaleOut(chromeAnim, targetScale = 0.96f),
            modifier = Modifier.align(Alignment.BottomCenter)
        ) {
            Column(
                horizontalAlignment = Alignment.End,
                modifier = Modifier.fillMaxWidth().navigationBarsPadding().padding(
                    horizontal = Spacing.xl,
                    vertical = Spacing.lg
                )
            ) {
                if (readerMenuExpanded) {
                    val positioned = viewModel.positionedHadith()
                    ReaderMenuStack(
                        modifier = Modifier.weight(1f, fill = false),
                        orientation = orientation,
                        positionedReference = positioned?.readingReference,
                        isPositionedBookmarked = positioned?.let(viewModel::isBookmarked) == true,
                        readingLanguage = state.language,
                        onContents = {
                            viewModel.cancelPendingTurn()
                            readerMenuExpanded = false
                            onOpenContents()
                        },
                        onSaved = {
                            readerMenuExpanded = false
                            viewModel.cancelPendingTurn()
                            showReaderSaved = true
                        },
                        onSettings = {
                            readerMenuExpanded = false
                            onOpenSettings()
                        },
                        onBookmark = {
                            // Round 8: the menu closes before the centered
                            // placement dialog presents — a single dialog over
                            // a single scrim, never menu cards ghosting
                            // behind the card.
                            readerMenuExpanded = false
                            showBookmarkPlacement = true
                        },
                        onSearch = {
                            viewModel.cancelPendingTurn()
                            readerMenuExpanded = false
                            showSearch = true
                        }
                    )
                    Spacer(Modifier.height(12.dp))
                }
                Row(
                    modifier = Modifier.fillMaxWidth(),
                    horizontalArrangement = Arrangement.SpaceBetween
                ) {
                    val backIcon = if (LocalLayoutDirection.current == LayoutDirection.Rtl) {
                        Icons.Filled.ChevronRight
                    } else {
                        Icons.Filled.ChevronLeft
                    }
                    ReaderChromeCircle(backIcon, "Back", onClose)
                    if (state.speechPassage != null) {
                        Box(Modifier.weight(1f).padding(horizontal = Spacing.sm)) {
                            ReaderSpeechDock(
                                viewModel,
                                state,
                                preferences,
                                currentPage,
                                previousPage,
                                nextPage,
                                speaker
                            )
                        }
                    }
                    ReaderChromeCircle(
                        if (readerMenuExpanded) Icons.Filled.Close else Icons.Filled.Menu,
                        if (readerMenuExpanded) "Close reader menu" else "Open reader menu"
                    ) {
                        ReaderHaptics.perform(androidView, ReaderHapticKind.MENU_OPEN_CLOSE)
                        readerMenuExpanded = !readerMenuExpanded
                    }
                }
            }
        }

        if (showBookmarkPlacement) {
            // Round 7: bookmark placement is a centered dialog (dimmed
            // scrim, centered card), not a bottom sheet. Content, actions,
            // and test tags are unchanged.
            val placementTargets = bookmarkPlacementTargets(
                pageHadiths = viewModel.currentPageHadiths(),
                positioned = viewModel.positionedHadith()
            )
            fun choosePlacement(hadith: ReaderHadith?) {
                if (hadith != null) {
                    val adding = !viewModel.isBookmarked(hadith)
                    viewModel.toggleBookmark(hadith)
                    if (adding) {
                        ReaderHaptics.perform(
                            androidView,
                            ReaderHapticKind.BOOKMARK_FAVORITE_ADD
                        )
                    }
                }
                showBookmarkPlacement = false
                readerMenuExpanded = false
            }
            BookmarkPlacementSheet(
                targets = placementTargets,
                isBookmarked = viewModel::isBookmarked,
                onChoose = { choosePlacement(it) },
                onDismiss = { showBookmarkPlacement = false }
            )
        }

        if (showSearch) {
            // Round 6: default half/full behavior (no forced expansion);
            // the inner column fills the allotted height instead.
            ModalBottomSheet(
                onDismissRequest = { showSearch = false },
                containerColor = rememberReaderSheetSurface(),
                contentColor = colors.textPrimary
            ) {
                val searchRevision by viewModel.layeredSearchRevision.collectAsStateWithLifecycle()
                androidx.compose.runtime.key(searchRevision) {
                    ReaderSearchSheet(
                        collectionName = collectionName,
                        onDismiss = { showSearch = false },
                        search = { query -> viewModel.searchEnglish(query) },
                        meaning = viewModel::searchMeaning.takeIf { viewModel.canSearchMeaning },
                        layeredCoverage = viewModel::searchCoverage.takeIf {
                            viewModel.isLayeredReading
                        },
                        onNavigate = { result ->
                            if (viewModel.openSearchResult(result)) showSearch = false
                        }
                    )
                }
            }
        }

        if (showReaderSaved) {
            // Round 6: default half/full behavior (no forced expansion);
            // the inner column fills the allotted height instead.
            ModalBottomSheet(
                onDismissRequest = { showReaderSaved = false },
                containerColor = rememberReaderSheetSurface(),
                contentColor = colors.textPrimary
            ) {
                ReaderSavedSheet(
                    onDismiss = { showReaderSaved = false },
                    items = savedItems,
                    folders = savedFolders,
                    library = viewModel.library,
                    onOpen = { ref ->
                        if (onOpenSavedReference != null && !ref.hadithNumber.isNullOrBlank() &&
                            ref.hadithId.isNotBlank()
                        ) {
                            viewModel.saveCurrentProgress()
                            showReaderSaved = false
                            onOpenSavedReference(ref)
                        } else if (onOpenSavedReference == null && viewModel.navigateToSaved(ref)) {
                            showReaderSaved = false
                        } else {
                            showSavedOpenError = true
                        }
                    },
                    onEdit = {
                        showReaderSaved = false
                        onOpenSaved()
                    }
                )
                if (showSavedOpenError) {
                    AlertDialog(
                        onDismissRequest = { showSavedOpenError = false },
                        title = { Text(nativeText("Could not open this collection")) },
                        confirmButton = {
                            TextButton(onClick = {
                                showSavedOpenError = false
                            }) { Text(nativeText("OK")) }
                        }
                    )
                }
            }
        }
    }
}

@Composable
internal fun ReaderActionHint(
    experience: com.hadithly.app.core.preferences.ReaderExperiencePreferences,
    modifier: Modifier = Modifier
) {
    val colors = LocalHadithlyColors.current
    val visible by experience.showsActionHint.collectAsStateWithLifecycle()
    LaunchedEffect(experience) {
        experience.offerActionHint()
        if (experience.showsActionHint.value) {
            try {
                kotlinx.coroutines.delay(7000)
            } finally {
                experience.dismissActionHint()
            }
        }
    }
    AnimatedVisibility(
        visible = visible,
        enter =
        fadeIn(tween(180)) + androidx.compose.animation.slideInVertically(tween(180)) {
            it / 3
        },
        exit =
        fadeOut(tween(150)) +
            androidx.compose.animation.slideOutVertically(tween(150)) { it / 3 }
    ) {
        Surface(
            shape = ChromeShapes.panel,
            color = colors.surface.copy(alpha = ChromeOpacity.GLASS),
            contentColor = colors.textPrimary,
            shadowElevation = ChromeElevation.floating,
            border = androidx.compose.foundation.BorderStroke(
                0.5.dp,
                colors.divider.copy(alpha = ChromeOpacity.GLASS_BORDER)
            ),
            modifier = modifier.testTag("reader.actionHint")
        ) {
            Row(
                Modifier.padding(
                    start = Spacing.lg,
                    end = Spacing.sm,
                    top = Spacing.xs,
                    bottom = Spacing.xs
                ),
                verticalAlignment = Alignment.CenterVertically
            ) {
                Text(
                    nativeText("Touch and hold a hadith to bookmark, add a note or share."),
                    color = colors.textPrimary,
                    style = ChromeType.caption,
                    modifier = Modifier.weight(1f)
                )
                IconButton(onClick = experience::dismissActionHint) {
                    Icon(
                        Icons.Filled.Close,
                        nativeText("Dismiss hint"),
                        tint = colors.textSecondary
                    )
                }
            }
        }
    }
}

@Composable
internal fun ReaderChromeCircle(
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    label: String,
    onClick: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    val accessibleLabel = nativeText(label)
    val interaction = remember { MutableInteractionSource() }
    val motionAllowed = com.hadithly.app.core.theme.rememberMotionAllowed()
    Box(
        modifier = Modifier.size(52.dp)
            .clip(CircleShape)
            .clickable(
                interactionSource = interaction,
                indication = null,
                role = Role.Button,
                onClick = onClick
            )
            .semantics { contentDescription = accessibleLabel },
        contentAlignment = Alignment.Center
    ) {
        Box(
            modifier = Modifier.matchParentSize().readerGlassPress(interaction, motionAllowed)
                .wadiGlass(CircleShape, strength = .68f),
            contentAlignment = Alignment.Center
        ) {
            Icon(icon, null, tint = colors.textPrimary, modifier = Modifier.size(21.dp))
        }
    }
}

@Composable
private fun Modifier.readerGlassPress(
    interaction: MutableInteractionSource,
    motionAllowed: Boolean
): Modifier {
    val pressed by interaction.collectIsPressedAsState()
    val tint = LocalHadithlyColors.current.textPrimary.copy(alpha = .08f)
    val scale by animateFloatAsState(
        targetValue = if (pressed && motionAllowed) .93f else 1f,
        animationSpec = if (motionAllowed) tween(if (pressed) 105 else 180) else snap(),
        label = "readerGlassPress"
    )
    val moving = if (motionAllowed) {
        graphicsLayer {
            scaleX = scale
            scaleY = scale
        }
    } else {
        this
    }
    return moving.drawWithContent {
        drawContent()
        if (pressed) drawRoundRect(tint, cornerRadius = CornerRadius(size.minDimension / 2))
    }
}

/** Observe per-frame scroll only in the HUD, outside the pager's composition scope. */
@Composable
@OptIn(androidx.compose.foundation.layout.ExperimentalLayoutApi::class)
internal fun ReaderProgressHUD(
    pageScroll: State<Pair<Int, Float>>,
    pageIndex: Int,
    totalPages: Int?,
    unfocusedVolumeNumber: Int?,
    volumeFraction: Double?,
    chromeVisible: Boolean,
    reduceMotion: Boolean,
    onHeaderHeight: (androidx.compose.ui.unit.Dp) -> Unit = {},
    onOpenJump: (() -> Unit)? = null,
    unfocusedSectionNumber: Int? = null
) {
    val density = LocalDensity.current
    val focused = !chromeVisible
    val chromeAnim: FiniteAnimationSpec<Float> = if (reduceMotion) snap() else tween(200)
    val intraPageFraction = if (pageScroll.value.first == pageIndex) pageScroll.value.second else 0f
    val dynamicPageFraction = focusedProgressFraction(
        pageIndex = pageIndex,
        totalPages = totalPages,
        intraPageFraction = intraPageFraction
    )
    val unfocusedPageFill = pagePillFillFraction(intraPageFraction)
    val unfocusedVolumeFill = (
        volumePillFillFraction(pageIndex, totalPages, intraPageFraction)
            ?: volumeFraction ?: 0.0
        )
    val topSafeInsets = WindowInsets.statusBarsIgnoringVisibility.union(WindowInsets.displayCutout)
        .only(WindowInsetsSides.Top)
    Box(Modifier.fillMaxSize()) {
        // Round 7, focused: ONE 4dp narrow dynamic PAGE bar, ~1/4 width,
        // centered near the top safe area. ALWAYS rendered
        // in focused mode in every palette — the null-total fallback keeps
        // the track visible instead of hiding the capsule. Fades + grows in
        // with the toggle; the page underneath never moves.
        AnimatedVisibility(
            visible = focused,
            enter = fadeIn(chromeAnim) + scaleIn(chromeAnim, initialScale = 0.96f),
            exit = fadeOut(chromeAnim) + scaleOut(chromeAnim, targetScale = 0.96f),
            modifier = Modifier.align(Alignment.TopCenter)
        ) {
            Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier.fillMaxWidth().windowInsetsPadding(topSafeInsets)
            ) {
                ReaderProgressCapsule(
                    fraction = dynamicPageFraction ?: 0.0,
                    thickness = 4.dp,
                    testTag = "reader.focusedPageBar",
                    reduceMotion = reduceMotion,
                    modifier = Modifier.fillMaxWidth(0.25f).padding(top = Spacing.sm)
                )
            }
        }

        // Item 6, unfocused: TWO pills side by side (Sajda style: bold
        // number + lighter suffix) — Page pill filled by intra-page scroll,
        // Volume pill filled by the page fraction within the volume. The
        // status bar is visible here, so the row sits below it. Fades +
        // scales with the toggle; the page underneath never moves.
        val pillAlpha by animateFloatAsState(
            if (chromeVisible) 1f else 0f,
            chromeAnim,
            label = "progressPillsVisibility"
        )
        Box(
            Modifier.align(Alignment.TopCenter).graphicsLayer {
                alpha = pillAlpha
                scaleX = 0.96f + 0.04f * pillAlpha
                scaleY = 0.96f + 0.04f * pillAlpha
            }.then(if (chromeVisible) Modifier else Modifier.clearAndSetSemantics {})
        ) {
            FlowRow(
                horizontalArrangement = Arrangement.spacedBy(
                    Spacing.sm,
                    Alignment.CenterHorizontally
                ),
                verticalArrangement = Arrangement.spacedBy(Spacing.sm),
                maxItemsInEachRow = 2,
                modifier = Modifier.fillMaxWidth()
                    .onSizeChanged { onHeaderHeight(with(density) { it.height.toDp() }) }
                    .windowInsetsPadding(topSafeInsets)
                    .padding(start = Spacing.xl, end = Spacing.xl, top = Spacing.sm)
            ) {
                ReaderProgressPill(
                    number = java.text.NumberFormat.getIntegerInstance(
                        LocalConfiguration.current.locales[0]
                    ).format(pageIndex + 1),
                    suffix = nativeText("page"),
                    accessibilityLabel = nativeText(
                        "Page %1$@",
                        java.text.NumberFormat.getIntegerInstance(
                            LocalConfiguration.current.locales[0]
                        ).format(pageIndex + 1)
                    ),
                    fraction = unfocusedPageFill.toDouble(),
                    testTag = "reader.unfocusedPageBar",
                    reduceMotion = reduceMotion,
                    onClick = onOpenJump,
                    interactive = chromeVisible
                )
                val divisionNumber = unfocusedSectionNumber ?: unfocusedVolumeNumber
                if (divisionNumber != null) {
                    val number = java.text.NumberFormat.getIntegerInstance(
                        LocalConfiguration.current.locales[0]
                    ).format(divisionNumber)
                    val suffix = stringResource(R.string.reader_volume_pill_suffix)
                    ReaderProgressPill(
                        number = number,
                        suffix = suffix,
                        accessibilityLabel = nativeText("Volume %lld", divisionNumber),
                        fraction = unfocusedVolumeFill,
                        testTag = "reader.unfocusedVolumeBar",
                        reduceMotion = reduceMotion,
                        onClick = onOpenJump,
                        interactive = chromeVisible
                    )
                }
            }
        }
    }
}

@Composable
internal fun ReaderMenuStack(
    positionedReference: String?,
    isPositionedBookmarked: Boolean,
    onContents: () -> Unit,
    onSaved: () -> Unit,
    onSettings: () -> Unit,
    onBookmark: () -> Unit,
    onSearch: () -> Unit,
    readingLanguage: String,
    modifier: Modifier = Modifier,
    orientation: ReaderOrientation? = null
) {
    val colors = LocalHadithlyColors.current
    val view = LocalView.current
    fun tapped(item: () -> Unit) {
        ReaderHaptics.perform(view, ReaderHapticKind.MENU_ITEM)
        item()
    }
    BoxWithConstraints(modifier) {
        Surface(
            shape = ChromeShapes.panel,
            color = colors.sheetGlassSurface(
                blurred = LocalReaderSheetBackdrop.current != null,
                highContrast = rememberStrongGlassContrast()
            ),
            contentColor = colors.textPrimary,
            shadowElevation = 0.dp,
            border = androidx.compose.foundation.BorderStroke(
                0.5.dp,
                colors.divider.copy(alpha = ChromeOpacity.GLASS_BORDER)
            ),
            modifier = Modifier.widthIn(max = 340.dp).fillMaxWidth().heightIn(
                max = minOf(maxHeight, LocalConfiguration.current.screenHeightDp.dp)
            ).testTag("reader.menu")
        ) {
            Column(
                Modifier.verticalScroll(rememberScrollState()).padding(Spacing.xs),
                verticalArrangement = Arrangement.spacedBy(0.dp)
            ) {
                ReaderMenuCard(
                    title = "Contents",
                    subtitle = nativeText("Volumes and chapters"),
                    icon = Icons.AutoMirrored.Filled.List,
                    onClick = { tapped(onContents) },
                    testTag = "reader.menu.contents"
                )
                HorizontalDivider(Modifier.padding(start = 52.dp), color = colors.divider)
                ReaderMenuCard(
                    title = "Bookmarks & Notes",
                    subtitle = nativeText("Your private saved reading"),
                    icon = Icons.Filled.Bookmark,
                    onClick = { tapped(onSaved) },
                    testTag = "reader.menu.saved"
                )
                HorizontalDivider(Modifier.padding(start = 52.dp), color = colors.divider)
                ReaderMenuCard(
                    title = "Settings",
                    subtitle = publishedLanguageLabel(readingLanguage),
                    icon = Icons.Filled.FormatSize,
                    onClick = { tapped(onSettings) },
                    testTag = "reader.menu.settings"
                )
                // Bottom row: icon-only, equal size. Active bookmark colors only
                // the icon, keeping the background neutral in every palette.
                Row(
                    Modifier.padding(Spacing.xs),
                    horizontalArrangement = Arrangement.spacedBy(Spacing.sm)
                ) {
                    ReaderMenuIconButton(
                        icon = if (isPositionedBookmarked) {
                            Icons.Filled.Bookmark
                        } else {
                            Icons.Filled.BookmarkBorder
                        },
                        contentDescription = if (isPositionedBookmarked) {
                            nativeText("Remove bookmark for positioned hadith")
                        } else if (positionedReference !=
                            null
                        ) {
                            nativeText("Bookmark %@", positionedReference)
                        } else {
                            nativeText("Bookmark current hadith")
                        },
                        iconTint = if (isPositionedBookmarked) colors.bookmark else null,
                        onClick = { tapped(onBookmark) },
                        modifier = Modifier.weight(1f).height(50.dp),
                        testTag = "reader.menu.bookmark"
                    )
                    orientation?.let {
                        ReaderOrientationButton(
                            it,
                            Modifier.weight(1f).height(50.dp),
                            "reader.menu.orientation"
                        )
                    }
                    ReaderMenuIconButton(
                        icon = Icons.Filled.Search,
                        contentDescription = nativeText("Search"),
                        onClick = { tapped(onSearch) },
                        modifier = Modifier.weight(1f).height(50.dp),
                        testTag = "reader.menu.search"
                    )
                }
            }
        }
    }
}

@Composable
private fun ReaderOrientationButton(orientation: ReaderOrientation, modifier: Modifier, testTag: String) {
    val locked = orientation.isLocked
    ReaderMenuIconButton(
        icon = if (locked) Icons.Filled.ScreenLockRotation else Icons.Filled.ScreenRotation,
        contentDescription = stringResource(if (locked) R.string.reader_orientation_unlock else R.string.reader_orientation_lock),
        onClick = orientation::toggle,
        modifier = modifier,
        testTag = testTag,
    )
}

@Composable
private fun ReaderMenuIconButton(
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    contentDescription: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    iconTint: androidx.compose.ui.graphics.Color? = null,
    testTag: String? = null
) {
    val colors = LocalHadithlyColors.current
    Surface(
        onClick = onClick,
        shape = ChromeShapes.panel,
        color = colors.surface.copy(alpha = ChromeOpacity.GLASS_CONTROL),
        contentColor = colors.textPrimary,
        shadowElevation = ChromeElevation.floating,
        border = androidx.compose.foundation.BorderStroke(
            0.5.dp,
            colors.divider.copy(alpha = ChromeOpacity.GLASS_BORDER)
        ),
        modifier = modifier.semantics { this.contentDescription = contentDescription }
            .then(if (testTag != null) Modifier.testTag(testTag) else Modifier)
    ) {
        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
            Icon(
                icon,
                null,
                tint = iconTint ?: colors.textSecondary,
                modifier = Modifier.size(22.dp)
            )
        }
    }
}

@Composable
private fun ReaderMenuCard(
    title: String,
    subtitle: String,
    icon: androidx.compose.ui.graphics.vector.ImageVector,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    iconTint: androidx.compose.ui.graphics.Color? = null,
    testTag: String? = null
) {
    val colors = LocalHadithlyColors.current
    Row(
        modifier = modifier.fillMaxWidth().heightIn(min = 54.dp)
            .clickable(onClick = onClick)
            .then(if (testTag != null) Modifier.testTag(testTag) else Modifier)
            .padding(horizontal = Spacing.lg, vertical = Spacing.sm),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Spacing.md)
    ) {
        Icon(icon, null, tint = iconTint ?: colors.textPrimary, modifier = Modifier.size(22.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(Spacing.xs)) {
            Text(
                nativeText(title),
                style = ChromeType.body,
                fontWeight = FontWeight.SemiBold,
                color = colors.textPrimary
            )
            Text(subtitle, style = ChromeType.caption, color = colors.textSecondary)
        }
        Icon(
            Icons.AutoMirrored.Filled.NavigateNext,
            null,
            tint = colors.textSecondary,
            modifier = Modifier.size(18.dp)
        )
    }
}

@Composable
internal fun SynchronizeReaderPager(state: PagerState, pageIndex: Int, pageCount: Int) {
    LaunchedEffect(pageIndex, pageCount) {
        val draggingFromModelPage = state.isScrollInProgress && state.settledPage == pageIndex
        if (!draggingFromModelPage && pageIndex in 0 until maxOf(pageCount, 1) && state.currentPage != pageIndex) {
            state.scrollToPage(pageIndex)
        }
    }
}

@Composable
internal fun DirectionAwareHorizontalPager(
    state: PagerState,
    policy: ReaderPagingPolicy,
    layeredSlide: Boolean = false,
    curl: Boolean = false,
    curlTouch: ReaderCurlTouch = remember { ReaderCurlTouch() },
    onOutwardEdgeTurn: ((ReaderPageTurn) -> Boolean)? = null,
    pageKey: ((Int) -> Any)? = null,
    isMissingPage: (Int) -> Boolean = { false },
    onMissingPage: (Int) -> Unit = {},
    captureGestureValidity: () -> (() -> Boolean) = { { true } },
    onUserDragStart: (() -> Unit)? = null,
    modifier: Modifier = Modifier,
    content: @Composable PagerScope.(page: Int) -> Unit,
) {
    // A user drag collapses the reader to focused (no haptic) and closes
    // the menu. DragInteraction.Start fires only for real drags —
    // programmatic turns and cancel-backs never emit it.
    LaunchedEffect(state, onUserDragStart) {
        state.interactionSource.interactions.collect { interaction ->
            if (interaction is DragInteraction.Start) onUserDragStart?.invoke()
        }
    }
    val missingPage = rememberUpdatedState(isMissingPage)
    val requestMissingPage = rememberUpdatedState(onMissingPage)
    val captureValidity = rememberUpdatedState(captureGestureValidity)
    val missingGesture = remember(state, policy) { MissingPageGesture() }
    val missingConnection = remember(state, policy) {
        object : NestedScrollConnection {
            override fun onPreScroll(available: Offset, source: NestedScrollSource): Offset {
                if (source != NestedScrollSource.UserInput || available.x == 0f) return Offset.Zero
                if (!missingGesture.isValid()) return Offset(available.x, 0f)
                val logicalDirection = if (policy.reverseLayout) 1f else -1f
                val pageExtent = (state.layoutInfo.pageSize + state.layoutInfo.pageSpacing).toFloat()
                if (pageExtent <= 0f) return Offset.Zero
                val position = (state.currentPage - missingGesture.originSlot + state.currentPageOffsetFraction) * pageExtent
                val delta = available.x * logicalDirection
                val destination = position + delta
                val turn = if (destination > 0f) ReaderPageTurn.NEXT else if (destination < 0f) ReaderPageTurn.PREVIOUS else return Offset.Zero
                val target = policy.destination(missingGesture.originSlot, state.pageCount, turn) ?: return Offset.Zero
                if (!missingPage.value(target)) return Offset.Zero
                val allowed = if (position * delta < 0f) -position else 0f
                val consumed = delta - allowed
                if (consumed == 0f) return Offset.Zero
                missingGesture.blockedTarget = target
                return Offset(consumed * logicalDirection, 0f)
            }

            override suspend fun onPreFling(available: Velocity): Velocity {
                if (!missingGesture.isValid()) return Velocity(available.x, 0f)
                val direction = if (available.x < 0f) SwipeDirection.LEFT else SwipeDirection.RIGHT
                val target = policy.destination(missingGesture.originSlot, state.pageCount, policy.turn(direction))
                return if (available.x != 0f && target != null && missingPage.value(target)) Velocity(available.x, 0f) else Velocity.Zero
            }
        }
    }
    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
        HorizontalPager(
            state = state,
            key = pageKey,
            reverseLayout = policy.reverseLayout,
            // Neighbors stay rendered during drags so a mid-gesture
            // cancel-back never flashes an empty page.
            beyondViewportPageCount = 1,
            modifier = modifier.missingPageSwipe(state, policy, missingGesture, requestMissingPage, captureValidity)
                .nestedScroll(missingConnection)
                .edgeVolumeSwipe(state, policy, onOutwardEdgeTurn),
            pageContent = { page ->
                val origin = state.settledPage
                val progress = state.currentPage - origin + state.currentPageOffsetFraction
                val movingForward = progress > 0f
                val movingBackward = progress < 0f
                val isUnderlying = (movingForward && page == origin + 1) || (movingBackward && page == origin)
                val isMovingSheet = (movingForward && page == origin) || (movingBackward && page == origin - 1)
                val target = if (movingForward) origin + 1 else if (movingBackward) origin - 1 else origin
                val curlTop = (movingForward && page == origin) || (movingBackward && page == origin - 1)
                val fromLeft = !policy.reverseLayout
                val colors = LocalHadithlyColors.current
                val background = colors.background
                val slideOffset = if (movingForward) progress else 1f + progress
                val sheetLift = if (layeredSlide && isMovingSheet) slideOffset.coerceIn(0f, 1f) else 0f
                val cornerAmount = (sheetLift * 8f).coerceIn(0f, 1f)
                val sheetShape = RoundedCornerShape((60f * cornerAmount).dp)
                val sheetBackground = if ((curl || layeredSlide) && isMovingSheet) {
                    lerp(background, colors.surfaceElevated, sheetLift * 0.65f)
                } else {
                    Color.Transparent
                }
                val underlayDim = if (layeredSlide && isUnderlying) (kotlin.math.abs(progress) * 4f).coerceIn(0f, 1f) * 0.12f else 0f
                val mesh = if (curl) rememberReaderCurlMesh(curlTop, fromLeft, movingForward, curlTouch, background) {
                    val amount = kotlin.math.abs(state.currentPage - state.settledPage + state.currentPageOffsetFraction)
                    if (movingForward) amount else 1f - amount
                } else Modifier
                Box(
                    Modifier.fillMaxSize()
                        .zIndex(if (curl && curlTop) 2f else if (layeredSlide && page < origin) 2f else if (page == origin) 1f else 0f)
                        .graphicsLayer {
                            if (curl || (layeredSlide && isUnderlying)) {
                                val physicalDirection = if (policy.reverseLayout) -1f else 1f
                                translationX = -(page - state.currentPage - state.currentPageOffsetFraction) * size.width * physicalDirection
                            }
                            if (curl && page != origin && page != target) alpha = 0f
                            if (layeredSlide && isMovingSheet) {
                                shape = sheetShape
                                clip = true
                                shadowElevation = (8f * cornerAmount).dp.toPx()
                            }
                        }
                        .then(if (layeredSlide && isMovingSheet) Modifier.border(0.5.dp, colors.divider.copy(alpha = 0.7f * cornerAmount), sheetShape) else Modifier)
                        .then(mesh)
                        .background(sheetBackground),
                ) {
                    content(page)
                    if (underlayDim > 0f) {
                        Box(Modifier.matchParentSize().background(Color.Black.copy(alpha = underlayDim)))
                    }
                }
            },
        )
    }
}

private class MissingPageGesture {
    var blockedTarget: Int? = null
    var originSlot = 0
    var isValid: () -> Boolean = { false }
    fun begin(slot: Int, validity: () -> Boolean) { blockedTarget = null; originSlot = slot; isValid = validity }
}

private fun Modifier.missingPageSwipe(
    state: PagerState,
    policy: ReaderPagingPolicy,
    gesture: MissingPageGesture,
    onMissingPage: State<(Int) -> Unit>,
    captureValidity: State<() -> (() -> Boolean)>,
): Modifier = pointerInput(state, policy, gesture) {
    awaitEachGesture {
        val down = awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
        gesture.begin(state.settledPage, captureValidity.value())
        var deltaX = 0f
        do {
            val event = awaitPointerEvent(PointerEventPass.Initial)
            val change = event.changes.firstOrNull { it.id == down.id } ?: break
            deltaX = change.position.x - down.position.x
        } while (change.pressed)
        val direction = if (deltaX < 0f) SwipeDirection.LEFT else SwipeDirection.RIGHT
        val target = policy.destination(gesture.originSlot, state.pageCount, policy.turn(direction))
        if (gesture.isValid() && target != null && target == gesture.blockedTarget && kotlin.math.abs(deltaX) >= 96f) onMissingPage.value(target)
    }
}

/**
 * Observes, without consuming, an outward swipe at a pager boundary. Normal
 * in-volume paging and vertical reader scrolling remain owned by
 * HorizontalPager and LazyColumn. Only the otherwise-dead overscroll at an
 * edge reaches [onOutwardEdgeTurn].
 */
private fun Modifier.edgeVolumeSwipe(
    state: PagerState,
    policy: ReaderPagingPolicy,
    onOutwardEdgeTurn: ((ReaderPageTurn) -> Boolean)?,
): Modifier {
    if (onOutwardEdgeTurn == null) return this
    return pointerInput(state.currentPage, state.pageCount, policy) {
        awaitPointerEventScope {
            var startX: Float? = null
            while (true) {
                // Observe before HorizontalPager consumes the drag. At Final
                // the pager may have already consumed an outward boundary
                // swipe, which made the first cross-volume swipe disappear.
                val change = awaitPointerEvent(PointerEventPass.Initial).changes.firstOrNull() ?: continue
                if (startX == null && change.pressed) {
                    startX = change.position.x
                }
                if (startX != null && !change.pressed) {
                    val delta = change.position.x - startX
                    startX = null
                    val swipe = when {
                        delta <= -96f -> SwipeDirection.LEFT
                        delta >= 96f -> SwipeDirection.RIGHT
                        else -> null
                    } ?: continue
                    val turn = policy.turn(swipe)
                    val outward = when (turn) {
                        ReaderPageTurn.PREVIOUS -> state.currentPage == 0
                        ReaderPageTurn.NEXT -> state.currentPage == state.pageCount - 1
                    }
                    if (outward) onOutwardEdgeTurn(turn)
                }
            }
        }
    }
}

private fun Modifier.curlEdgeTapGesture(direction: PageDirection, onTurn: (ReaderPageTurn) -> Unit): Modifier =
    pointerInput(direction, onTurn) {
        awaitEachGesture {
            val down = awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
            val x = down.position.x / size.width
            val y = down.position.y / size.height
            val isLeft = x <= .12f
            if ((!isLeft && x < .88f) || y < .15f || y > .85f) return@awaitEachGesture
            val downTime = android.os.SystemClock.uptimeMillis()
            var moved = false
            do {
                val event = awaitPointerEvent(PointerEventPass.Initial)
                if (event.changes.count { it.pressed } > 1) moved = true
                val change = event.changes.firstOrNull { it.id == down.id } ?: break
                if ((change.position - down.position).getDistance() > viewConfiguration.touchSlop) moved = true
                if (!change.pressed) {
                    if (!moved && isConfirmedTap(down.position.x, down.position.y, change.position.x, change.position.y,
                            android.os.SystemClock.uptimeMillis() - downTime, viewConfiguration.touchSlop)) {
                        change.consume()
                        val previous = isLeft == (direction == PageDirection.LTR)
                        onTurn(if (previous) ReaderPageTurn.PREVIOUS else ReaderPageTurn.NEXT)
                    }
                    break
                }
            } while (true)
        }
    }

/**
 * Round 7 tap-vs-drag disambiguation for the page-level chrome toggle.
 * Fires [onConfirmedTap] only for a confirmed tap: every pointer up,
 * within the platform touch slop of the down position, and within
 * [CONFIRMED_TAP_TIMEOUT_MILLIS]. A touch that becomes a drag/swipe/scroll
 * is consumed by the pager/list (no up is ever observed) or exceeds the
 * slop, so it never toggles chrome and never fires haptics. The tick lives
 * with the toggle at the call site — confirmed taps only.
 */
private fun Modifier.confirmedTapGesture(onConfirmedTap: () -> Unit): Modifier =
    pointerInput(onConfirmedTap) {
        awaitEachGesture {
            val down = awaitFirstDown()
            val downTime = android.os.SystemClock.uptimeMillis()
            val up = waitForUpOrCancellation()
            if (up != null) {
                val duration = android.os.SystemClock.uptimeMillis() - downTime
                if (
                    isConfirmedTap(
                        downX = down.position.x,
                        downY = down.position.y,
                        upX = up.position.x,
                        upY = up.position.y,
                        durationMillis = duration,
                        slopPx = viewConfiguration.touchSlop,
                    )
                ) {
                    onConfirmedTap()
                }
            }
        }
    }

@OptIn(kotlinx.coroutines.FlowPreview::class)
internal fun Flow<Triple<Int, Int, Int>?>.settledReaderAnchors(
    onMotion: (Triple<Int, Int, Int>?) -> Unit
) = distinctUntilChanged().onEach { onMotion(it) }.debounce(500).filterNotNull()

private class PassageProbe(val row: ReaderHadith, val publication: LayeredPublishedPassage) {
    val height = kotlinx.coroutines.CompletableDeferred<Int>()
}

@Composable
private fun ReaderPage(
    viewModel: ReaderViewModel,
    state: ReaderViewModel.ReaderState,
    collectionName: String,
    hadiths: List<ReaderHadith>,
    arabicFontSize: Float,
    preferences: ReaderPreferences,
    pagingPolicy: ReaderPagingPolicy,
    pageIndex: Int,
    isActivePage: Boolean,
    pillState: ReaderPagePills.State,
    verticalLanding: ReaderVerticalLandingRequest?,
    isSentinel: Boolean,
    topContentPadding: androidx.compose.ui.unit.Dp,
    // Round 7: the animated chrome fade+scale driven in ReadingView. The
    // inline corner label rides these through graphicsLayer — always
    // composed, so page layout never moves.
    chromeAlpha: State<Float>,
    chromeScale: State<Float>,
    onFollowPill: (ReaderPagePills.Pill) -> Unit,
    onCurlEdgeTap: ((ReaderPageTurn) -> Unit)? = null,
    onTap: () -> Unit,
    onScrollChrome: (Boolean) -> Unit,
    onPageScrollFraction: (Int, Float) -> Unit,
    onShowPaywall: () -> Unit,
    listStateOverride: LazyListState? = null,
    onActiveListState: (LazyListState) -> Unit = {},
    isVisualCopy: Boolean = false,
    window: ReaderPassageWindow? = null,
    mayExtend: Boolean = false
) {
    val colors = LocalHadithlyColors.current
    var sourceHadith by remember { mutableStateOf<ReaderHadith?>(null) }
    var noteTarget by remember { mutableStateOf<ReaderHadith?>(null) }
    var submissionTarget by remember { mutableStateOf<ReaderEvidenceSelection?>(null) }
    var reportTarget by remember { mutableStateOf<Pair<String, suspend (String) -> Unit>?>(null) }
    var initialLanding by remember {
        mutableStateOf(
            if (isActivePage &&
                verticalLanding == null
            ) {
                viewModel.recentLandingForPage(pageIndex)
            } else {
                null
            }
        )
    }
    val landing = (verticalLanding ?: initialLanding)?.takeIf {
        it.page == ReaderVerticalLandingPage(state.selectedVolumeId.orEmpty(), pageIndex)
    }
    val rememberedListState = rememberLazyListState()
    val listState = listStateOverride ?: rememberedListState
    LaunchedEffect(state.speechPassage, isActivePage, listState) {
        val target = state.speechPassage ?: return@LaunchedEffect
        if (isActivePage) {
            val index = hadiths.indexOfFirst { it.internalId == target }
            if (index >= 0) listState.scrollToItem(index + 1)
        }
    }
    SideEffect { if (isActivePage) onActiveListState(listState) }
    var appliedLandingToken by remember { mutableStateOf<Int?>(null) }
    var appliedLandingLayout by remember { mutableStateOf<ReaderViewportLayout?>(null) }
    var resumePadding by remember(listState, hadiths.firstOrNull()?._id) { mutableStateOf(0) }
    val density = LocalDensity.current
    val viewportSize by remember { derivedStateOf { listState.layoutInfo.viewportSize } }
    val selectedLayoutVolume = remember(state.volumes, state.selectedVolumeId) {
        state.volumes.firstOrNull { it.volumeId == state.selectedVolumeId }
    }
    val layoutTranslations =
        remember(hadiths, state.translations) { hadiths.map { state.translations[it.internalId] } }
    val layoutAllowances =
        remember(hadiths, state.translationAllowances) {
            hadiths.map { state.translationAllowances[it.internalId] }
        }
    val configuration = androidx.compose.ui.platform.LocalConfiguration.current
    val inlinePanel by viewModel.openedTranslationState.collectAsStateWithLifecycle()
    val publishedLayout = state.publishedPassages.values.map { block ->
        listOf(
            block.locale,
            block.primary?.javaClass?.simpleName,
            block.comparisonLocale,
            block.comparison?.javaClass?.simpleName,
            block.selectedBySearch,
            block.filledFromAlternative
        )
    }
    val revision = preferences.layoutProjection +
        "|${preferences.uiLocale}|${configuration.locales}|${state.language}|${density.density}|${density.fontScale}|$topContentPadding"
    val layoutProjection = "$revision|$publishedLayout"
    fun viewportLayout() = ReaderViewportLayout(
        layoutProjection,
        listState.layoutInfo.viewportSize.width,
        listState.layoutInfo.viewportSize.height,
        hadiths,
        selectedLayoutVolume,
        layoutTranslations,
        layoutAllowances
    )
    val chapterOpenings = remember(hadiths) { ReaderChapterBoundaries.openingIndices(hadiths) }
    val selectedVolume = remember(state.volumes, state.selectedVolumeId) {
        state.volumes.firstOrNull { it.volumeId == state.selectedVolumeId }
    }
    val volumeChapters = remember(selectedVolume) { selectedVolume?.chapters.orEmpty() }
    val arabicOnly = preferences.arabicVisible &&
        (!preferences.translationVisible || state.language == "ar")
    val readingResources = volumeResources(if (arabicOnly) "ar" else preferences.translationLocale)
    val arabicResources = volumeResources("ar")
    val localizedVolumeName: (Int) -> String = { number ->
        readingResources.getString(R.string.reader_volume_title, number)
    }
    val collectionTitle = fawazWrapperTitle(hadiths.firstOrNull(), state.volumes)
    val section = remember(selectedVolume, readingResources) {
        selectedVolume?.let { sourceSectionHeading(it, readingResources) }
    }
    val cornerTitle = collectionTitle ?: section?.title ?: section?.label
        ?: selectedVolume?.let { volume ->
            volume.title.takeIf(String::isNotBlank)?.let {
                volumeCornerTitle(it, localizedVolumeName)
            } ?: volumeHeaderNumber(volume)?.let(localizedVolumeName)
        }
    val cornerRange = remember(state.selectedVolumeId, state.pages, state.preparedCacheRevision) {
        val volumeId = state.selectedVolumeId ?: return@remember null
        val page = state.pages.getOrNull(pageIndex) ?: return@remember null
        viewModel.knownVolumeRange(volumeId, page)
            ?: ReaderViewModel.cachedVolumeRange(state.pages, volumeId)
    }
    // Volume start: the pages list resets on every volume select/jump, so
    // page index 0 with content is the volume's first page. The header slot
    // itself is emitted synchronously (see below); only the header CONTENT
    // waits on the volume resolving.
    val volumeHeading = selectedVolume?.takeIf { collectionTitle == null && section == null }?.let {
        volumeHeading(it, readingResources, arabicResources, preferences.arabicVisible, arabicOnly)
    }
    val fullOpening = selectedVolume?.sourceSectionNumber == 1
    val volumeStartTitle = when {
        fullOpening -> collectionName
        section != null -> section.title ?: section.label
        else -> collectionTitle ?: volumeHeading?.title
    }
    val volumeStartEyebrow = (
        section?.label ?: selectedVolume
            ?.let(::volumeHeaderNumber)
            ?.let(localizedVolumeName)
        )
        ?.takeUnless { it == volumeStartTitle }

    // Consume no input ourselves. Only the vertical list's actual user-consumed
    // distance can change the chrome; flings, edge bounce and programmatic
    // landing/relayout are not direction signals.
    val scrollChrome = remember(listState, pageIndex, state.selectedVolumeId) {
        ReaderChromeScroll()
    }
    val currentScrollCallback by rememberUpdatedState(onScrollChrome)
    val chromeIsVisible by rememberUpdatedState(state.chromeVisible)
    val canChangeChrome by rememberUpdatedState(isActivePage && !isVisualCopy && landing == null)
    val densityScale by rememberUpdatedState(density.density)
    val verticalChromeConnection = remember(scrollChrome) {
        object : NestedScrollConnection {
            override fun onPostScroll(
                consumed: Offset,
                available: Offset,
                source: NestedScrollSource
            ): Offset {
                if (source == NestedScrollSource.UserInput && canChangeChrome) {
                    scrollChrome.observe(consumed.y / densityScale, chromeIsVisible)
                        ?.let(currentScrollCallback)
                }
                return Offset.Zero
            }
        }
    }
    LaunchedEffect(listState, isActivePage, scrollChrome) {
        if (!isActivePage) return@LaunchedEffect
        listState.interactionSource.interactions.collect { interaction ->
            if (interaction is DragInteraction.Start ||
                interaction is DragInteraction.Stop || interaction is DragInteraction.Cancel
            ) {
                scrollChrome.reset()
            }
        }
    }

    // This is the only vertical-scroll writer. A command waits through a
    // sentinel/unloaded page, then applies once the matching list exists.
    LaunchedEffect(
        landing?.token, hadiths.firstOrNull()?._id, pageIndex, isActivePage,
        hadiths.firstOrNull()?.let { state.publishedPassages[it.internalId] },
        layoutProjection,
        hadiths,
        selectedLayoutVolume,
        layoutTranslations,
        layoutAllowances,
        viewportSize
    ) {
        val request = landing ?: return@LaunchedEffect
        if (!viewModel.isRecentLandingValid(request)) {
            if (initialLanding == request) initialLanding = null
            return@LaunchedEffect
        }
        if (hadiths.isEmpty()) return@LaunchedEffect
        if (request.waitForPublishedDisplay &&
            (
                !isActivePage || viewportSize.width <= 0 || viewportSize.height <= 0 ||
                    !viewModel.publishedLandingReady(request, state)
                )
        ) {
            return@LaunchedEffect
        }
        if (isActivePage && window != null && hadiths.size > 1 &&
            request.landing is ReaderVerticalLanding.Semantic &&
            hadiths.any { it.internalId !in state.publishedPassages }
        ) {
            return@LaunchedEffect
        }
        val layout = viewportLayout()
        if (appliedLandingToken == request.token && appliedLandingLayout == layout) {
            if (isActivePage) viewModel.acknowledgeVerticalLanding(request)
            return@LaunchedEffect
        }
        val snapshot = request.viewport
        if (snapshot != null &&
            (viewportSize.width == 0 || viewportSize.height == 0)
        ) {
            return@LaunchedEffect
        }
        if (snapshot != null && snapshot.layout == layout) {
            listState.scrollToItem(snapshot.firstItemIndex, snapshot.firstItemOffset)
        } else {
            when (val destination = request.landing) {
                ReaderVerticalLanding.Header -> listState.scrollToItem(0, 0)
                is ReaderVerticalLanding.Semantic -> {
                    val itemIndex = hadiths.indexOfFirst {
                        it.providerHadithId == destination.providerHadithId
                    }.takeIf { it >= 0 }?.plus(1) ?: return@LaunchedEffect
                    listState.scrollToItem(itemIndex)
                    if (destination.normalizedOffset > 0.0) {
                        withFrameNanos { }
                        if (!viewModel.isRecentLandingValid(request) ||
                            !viewModel.publishedLandingReady(request, state)
                        ) {
                            return@LaunchedEffect
                        }
                        val size = listState.layoutInfo.visibleItemsInfo
                            .firstOrNull { it.index == itemIndex }
                            ?.size
                            ?: return@LaunchedEffect
                        val requested = (size * destination.normalizedOffset).roundToInt()
                        val pixels = if (request.waitForPublishedDisplay) {
                            requested.coerceAtMost((size - 1).coerceAtLeast(0))
                        } else {
                            requested
                        }
                        listState.scrollToItem(itemIndex, pixels)
                        if (request.waitForPublishedDisplay) {
                            val info = listState.layoutInfo
                            val actual = info.visibleItemsInfo.firstOrNull { it.index == itemIndex }
                                ?: return@LaunchedEffect
                            val end = info.visibleItemsInfo.lastOrNull()
                                ?.takeIf { it.index == info.totalItemsCount - 1 }
                                ?.let { it.offset + it.size + info.afterContentPadding }
                            val padding = readerLandingPadding(
                                actual.offset + pixels,
                                info.viewportEndOffset,
                                end
                            )
                            if (padding > 0) {
                                val expected = info.afterContentPadding + padding
                                resumePadding += padding
                                snapshotFlow { listState.layoutInfo.afterContentPadding }
                                    .first { it >= expected }
                                if (!viewModel.publishedLandingReady(request, state)) {
                                    return@LaunchedEffect
                                }
                                listState.scrollToItem(itemIndex, pixels)
                            }
                        }
                    }
                }
            }
        }
        appliedLandingToken = request.token
        appliedLandingLayout = layout
        if (initialLanding == request) initialLanding = null
        if (isActivePage) viewModel.acknowledgeVerticalLanding(request)
    }

    // Clearing the command cancels its effect; observe the acknowledged frame separately.
    LaunchedEffect(
        isActivePage,
        state.verticalLanding,
        state.pageIndex,
        hadiths,
        state.translations,
        state.curatedTranslations,
        state.curatedGeneration,
        preferences.arabicVisible,
        preferences.translationVisible
    ) {
        if (state.verticalLanding != null || !isActivePage ||
            hadiths.isEmpty()
        ) {
            return@LaunchedEffect
        }
        withFrameNanos { }
        val visible = listState.layoutInfo.visibleItemsInfo.mapNotNull { item ->
            readerHadithIndex(item.index, hadiths.size)?.let { index ->
                Triple(
                    hadiths[index].providerHadithId,
                    item.offset.toDouble(),
                    item.size.toDouble()
                )
            }
        }
        viewModel.inspectInitialTarget(visible, listState.layoutInfo.viewportEndOffset.toDouble())
        visible.forEach { anchor ->
            viewModel.observeVisibleEntry(
                anchor.first,
                anchor.second,
                anchor.third,
                listState.layoutInfo.viewportEndOffset.toDouble()
            )
        }
    }

    LaunchedEffect(listState, hadiths, isActivePage, window) {
        if (!isActivePage) return@LaunchedEffect
        snapshotFlow {
            val info = listState.layoutInfo
            val first = info.visibleItemsInfo.firstOrNull()
            if (window != null && hadiths.size > 1) {
                val leading = info.visibleItemsInfo.firstOrNull {
                    it.index in 1..hadiths.size && it.offset + it.size > 0
                }
                when {
                    leading != null ->
                        pageIndex + leading.index - 1 to
                            (
                                -leading.offset.toFloat() / leading.size.coerceAtLeast(
                                    1
                                )
                                ).coerceIn(0f, 1f)
                    first?.index == 0 -> pageIndex to 0f
                    else -> window.lastIndex to 1f
                }
            } else {
                val consumed = first?.let {
                    (-it.offset).coerceAtLeast(0).toFloat() / it.size.coerceAtLeast(1)
                } ?: 0f
                pageIndex to
                    (((first?.index ?: 0) + consumed) / info.totalItemsCount.coerceAtLeast(1))
                        .coerceIn(0f, 1f)
            }
        }.distinctUntilChanged { a, b -> a.first == b.first && abs(a.second - b.second) < 0.005f }
            .collect { (index, fraction) -> onPageScrollFraction(index, fraction) }
    }

    LaunchedEffect(
        listState,
        hadiths,
        isActivePage,
        initialLanding,
        state.verticalLanding,
        layoutProjection,
        selectedLayoutVolume,
        layoutTranslations,
        layoutAllowances
    ) {
        if (!isActivePage || hadiths.isEmpty() || landing != null) return@LaunchedEffect
        snapshotFlow {
            val info = listState.layoutInfo
            info.visibleItemsInfo.firstOrNull { item ->
                readerHadithIndex(item.index, hadiths.size) != null &&
                    item.offset + item.size > 0 && item.offset < info.viewportEndOffset
            }?.let {
                Triple(it.index, it.offset, it.size)
            }
        }
            .settledReaderAnchors { anchor ->
                if (anchor == null) {
                    viewModel.clearOpenedTranslation()
                    return@settledReaderAnchors
                }
                val (index, offset, size) = anchor
                viewModel.captureStableScroll(
                    hadiths,
                    readerHadithIndex(index, hadiths.size) ?: return@settledReaderAnchors,
                    (-offset).coerceAtLeast(0).toDouble(),
                    (-offset).coerceAtLeast(0).toDouble() / size.coerceAtLeast(1),
                    persist = false,
                    atHeader =
                    listState.firstVisibleItemIndex == 0 &&
                        listState.firstVisibleItemScrollOffset == 0,
                    viewport = ReaderViewportSnapshot(
                        viewportLayout(),
                        listState.firstVisibleItemIndex,
                        listState.firstVisibleItemScrollOffset
                    )
                )
            }
            .collect { (index, offset, size) ->
                readerHadithIndex(index, hadiths.size)?.let { hadithIndex ->
                    viewModel.observeVisibleEntry(
                        hadiths[hadithIndex].providerHadithId,
                        offset.toDouble(),
                        size.toDouble(),
                        listState.layoutInfo.viewportEndOffset.toDouble()
                    )
                }
                viewModel.captureStableScroll(
                    hadiths = hadiths,
                    leadingIndex = readerHadithIndex(index, hadiths.size) ?: return@collect,
                    rawPageOffset = (-offset).coerceAtLeast(0).toDouble(),
                    normalizedOffset = (-offset).coerceAtLeast(
                        0
                    ).toDouble() / size.coerceAtLeast(1),
                    atHeader =
                    listState.firstVisibleItemIndex == 0 &&
                        listState.firstVisibleItemScrollOffset == 0,
                    viewport = ReaderViewportSnapshot(
                        viewportLayout(),
                        listState.firstVisibleItemIndex,
                        listState.firstVisibleItemScrollOffset
                    )
                )
            }
    }

    @Composable
    fun Passage(
        hadith: ReaderHadith,
        opensChapter: Boolean,
        publication: LayeredPublishedPassage?
    ) {
        Column {
            if (opensChapter) {
                val primary = publication?.primary as? LayeredReadingTranslation.Available
                val localized = primary?.takeIf {
                    !arabicOnly && it.option.locale == state.language &&
                        it.expiresAt > System.currentTimeMillis()
                }?.chapterTitle
                val chapterName = localized ?: hadith.chapterName.orEmpty()
                val arabicTitleFor = if (localized != null) {
                    hadith.chapterName
                } else {
                    ReaderChapterBoundaries.arabicTitleFor(
                        volumeChapters,
                        chapterName,
                        hadith.chapterId
                    )
                }
                ReaderChapterHeader(
                    title = chapterTitleForDisplay(
                        chapterName,
                        arabicTitleFor,
                        arabicOnly
                    ),
                    typeScale = preferences.headingTypeScale,
                    arabicTypeScale = preferences.arabicTypeScale,
                    arabicTitle = if (arabicOnly) {
                        null
                    } else {
                        visibleArabicChapterTitle(
                            arabicVisible = preferences.arabicVisible,
                            title = chapterName,
                            arabicTitle = arabicTitleFor
                        )
                    }
                )
            }
            HadithBlock(
                hadith = hadith,
                translationState = state.translations[hadith.internalId],
                onSpeech = if (isActivePage) {
                    { viewModel.selectSpeech(hadith.internalId) }
                } else {
                    null
                },
                highlighted = isActivePage && state.speechHighlight == hadith.internalId,
                publishedPassage = publication,
                openedTranslation = inlinePanel?.takeIf {
                    isActivePage && it.passageId == hadith.internalId &&
                        it.locale == state.language
                }?.stage as? LayeredAiStage.Complete,
                onOpenLayeredAi = if (hadith.provider == "layered") {
                    { viewModel.openLayeredAi(hadith) }
                } else {
                    null
                },
                searchSelection = state.searchSelection?.takeIf {
                    it.canonicalId == hadith.canonicalId
                },
                curatedTranslation = state.curatedTranslations[hadith.internalId],
                curatedGeneration = state.curatedGeneration[hadith.internalId],
                startingCuratedGeneration = hadith.internalId in state.startingCuratedGeneration,
                onCancelCuratedGeneration = {
                    viewModel.cancelCuratedGeneration(hadith)
                },
                allowance = state.translationAllowances[hadith.internalId],
                language = state.language,
                arabicFontSize = arabicFontSize,
                preferences = preferences,
                deps = remember(viewModel, hadith) {
                    object : HadithBlockDeps {
                        override val isBookmarked: Boolean
                            get() = viewModel.isBookmarked(hadith)
                        override val isFavorite: Boolean
                            get() = viewModel.isFavorite(hadith)
                        override val hasNote: Boolean
                            get() = viewModel.noteContent(hadith) != null
                        override fun onToggleBookmark() = viewModel.toggleBookmark(hadith)
                        override fun onToggleFavorite() = viewModel.toggleFavorite(hadith)
                    }
                },
                onTap = onTap,
                onRetry = { viewModel.retryTranslation(hadith) },
                onShowSource = { sourceHadith = hadith },
                onEditNote = { noteTarget = hadith },
                onSuggest = { translation ->
                    val initial = if (state.language == "en") {
                        hadith.englishText.orEmpty()
                    } else {
                        translation?.translation.orEmpty()
                    }
                    submissionTarget = ReaderEvidenceSelection(
                        hadith,
                        initial,
                        translation
                    )
                },
                onSuggestShared = { translation ->
                    viewModel.correctionTarget(hadith, translation)?.let { target ->
                        submissionTarget = ReaderEvidenceSelection(
                            hadith,
                            translation.content,
                            correction = target
                        )
                    }
                },
                onReport = { translation ->
                    val submit: suspend (String) -> Unit = { reason ->
                        viewModel.reportTranslation(translation, reason)
                    }
                    reportTarget = hadith.referenceDisplay to submit
                },
                onReportShared = { translation ->
                    viewModel.sharedTranslationReport(
                        hadith,
                        translation
                    )?.let { submit ->
                        reportTarget = hadith.referenceDisplay to submit
                    }
                },
                onShowPaywall = onShowPaywall,
                library = viewModel.library,
                modifier = Modifier.padding(vertical = Spacing.xl)
            )
        }
    }

    if (window != null && isActivePage && viewportSize.width > 0 && viewportSize.height > 0) {
        val layout = ReaderPassageWindow.Layout(
            viewportSize.width,
            viewportSize.height,
            "$revision|${state.readingProfile}"
        )
        var probe by remember(window, layout) { mutableStateOf<PassageProbe?>(null) }
        var contentHeight by remember(window.origin, layout) { mutableStateOf(0) }
        var firstHeight by remember(window.origin, layout) { mutableStateOf(0) }
        val scrolling = listState.isScrollInProgress
        val ready = mayExtend && landing == null && !state.isLoadingPage &&
            state.pendingTurn == null && sourceHadith == null && noteTarget == null &&
            submissionTarget == null && reportTarget == null
        LaunchedEffect(
            layout,
            window,
            ready,
            scrolling,
            state.publishedPassages,
            state.readingProfile
        ) {
            if (!ready || scrolling) return@LaunchedEffect
            viewModel.reflowWindow(layout)
            if (window.nextIndex == null) return@LaunchedEffect
            withFrameNanos { }
            fun atRest() = !listState.isScrollInProgress
            if (!atRest()) return@LaunchedEffect
            val info = listState.layoutInfo
            val first = info.visibleItemsInfo.firstOrNull { it.key == hadiths.first()._id }
            if (first != null) firstHeight = first.size
            if (hadiths.size == 1 && first != null) {
                contentHeight =
                    first.offset.coerceAtLeast(0) + first.size + info.beforeContentPadding
            }
            if (!layout.hasRoom(firstHeight, contentHeight)) return@LaunchedEffect
            var measured = 0
            try {
                viewModel.extendWindow(window, layout, contentHeight) { row, publication ->
                    val next = PassageProbe(row, publication)
                    probe = next
                    val size = next.height.await()
                    withFrameNanos { }
                    measured = size.takeIf { atRest() } ?: 0
                    measured
                }
                if (viewModel.currentPageHadiths().size == hadiths.size + 1) {
                    contentHeight += measured
                    resumePadding = (resumePadding - measured).coerceAtLeast(0)
                }
            } finally {
                probe = null
            }
        }
        probe?.let { next ->
            androidx.compose.ui.layout.Layout(
                modifier = Modifier.clearAndSetSemantics { }.padding(horizontal = 22.dp),
                content = {
                    Passage(
                        next.row,
                        hadiths.size in ReaderChapterBoundaries.openingIndices(hadiths + next.row),
                        next.publication
                    )
                }
            ) { children, constraints ->
                val measured = children.single().measure(
                    constraints.copy(
                        minHeight = 0,
                        maxHeight = androidx.compose.ui.unit.Constraints.Infinity
                    )
                )
                next.height.complete(measured.height)
                layout(constraints.minWidth, constraints.minHeight) {}
            }
        }
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .then(
                if (isVisualCopy) {
                    Modifier.clearAndSetSemantics {
                    }
                } else {
                    Modifier.testTag("reader.pageViewport")
                }
            )
            .then(
                if (isActivePage ||
                    isVisualCopy
                ) {
                    Modifier
                } else {
                    Modifier.clearAndSetSemantics { }.pointerInput(Unit) {
                        awaitEachGesture {
                            awaitFirstDown(
                                requireUnconsumed = false,
                                pass = PointerEventPass.Initial
                            ).consume()
                            do {
                                val event = awaitPointerEvent(PointerEventPass.Initial)
                                event.changes.forEach { it.consume() }
                            } while (event.changes.any { it.pressed })
                        }
                    }
                }
            )
            .then(
                if (onCurlEdgeTap !=
                    null
                ) {
                    Modifier.curlEdgeTapGesture(pagingPolicy.pageDirection, onCurlEdgeTap)
                } else {
                    Modifier
                }
            )
            .then(
                if (isVisualCopy) {
                    Modifier
                } else {
                    Modifier.confirmedTapGesture {
                        if (isActivePage) onTap()
                    }
                }
            )
    ) {
        if (isSentinel || hadiths.isEmpty()) {
            Box(
                modifier = Modifier.fillMaxSize().testTag("reader.pageLoading"),
                contentAlignment = Alignment.TopCenter
            ) {
                com.hadithly.app.core.theme.ArticleLoadingView(nativeText("Loading page"))
            }
        } else {
            LazyColumn(
                state = listState,
                verticalArrangement = Arrangement.spacedBy(0.dp),
                // Round 7 full-bleed (pre-round-4 behavior): edge-to-edge
                // is on and the page flows INTO the system-bar zones with
                // no status/navigation inset on the list — exactly as
                // before commit 6409bbd. The status bar stays visible; the
                // chrome overlays carry their own statusBars/
                // navigationBars padding.
                modifier = Modifier.fillMaxSize().nestedScroll(verticalChromeConnection),
                contentPadding = androidx.compose.foundation.layout.PaddingValues(
                    start = 22.dp,
                    end = 22.dp,
                    top = topContentPadding,
                    bottom = with(density) { (80.dp.roundToPx() + resumePadding).toDp() }
                )
            ) {
                // Round 8, no top jerk (mirrors iOS headerSlot): the first
                // page of a volume shows ONLY the volume-start header slot;
                // every other page shows ONLY the corner slot. Each slot is
                // composed synchronously at its FINAL height from the first
                // frame — real content when the volume has resolved, an
                // invisible same-layout placeholder until then — so nothing
                // pops in late and content never shifts down. Placeholders
                // carry no test tags, so queries only match real content.
                if (pageIndex == 0) {
                    item(key = "reader-volume-start") {
                        val volumeTitle = volumeStartTitle
                        val volume = selectedVolume
                        if (volume != null && volumeTitle != null) {
                            VolumeStartHeader(
                                title = volumeTitle,
                                eyebrow = volumeStartEyebrow,
                                arabicTitle = volumeHeading?.arabicTitle,
                                hadithCount = volume.hadithCount.toInt(),
                                typeScale = preferences.headingTypeScale
                            )
                        } else {
                            VolumeStartHeaderPlaceholder(preferences.headingTypeScale)
                        }
                    }
                } else {
                    item(key = "reader-volume-corner") {
                        VolumeCornerLabel(
                            title = cornerTitle ?: " ",
                            range = cornerRange,
                            placeholder = cornerTitle == null,
                            typeScale = preferences.headingTypeScale,
                            modifier = Modifier.graphicsLayer {
                                alpha = chromeAlpha.value
                                scaleX = chromeScale.value
                                scaleY = chromeScale.value
                            }
                        )
                    }
                }
                itemsIndexed(hadiths, key = { _, hadith -> hadith._id }) { index, hadith ->
                    Passage(
                        hadith,
                        index in chapterOpenings,
                        state.publishedPassages[hadith.internalId]
                    )
                }
                item(key = "reader-end-navigation") {
                    ReaderVolumePills(
                        policy = pagingPolicy,
                        state = pillState,
                        onFollow = onFollowPill,
                        volumeResources = readingResources
                    )
                }
            }
        }

        // R6A: one tap on the grade-dot label opens the small source sheet.
        // Copy/share payloads keep the full source line (ReaderShare).
        sourceHadith?.let { hadith ->
            ModalBottomSheet(
                onDismissRequest = { sourceHadith = null },
                containerColor = rememberReaderSheetSurface(),
                contentColor = colors.textPrimary
            ) {
                val loaded = state.translations[hadith.internalId] as? TranslationUiState.Loaded
                HadithSourceSheet(
                    hadith = hadith,
                    translation = loaded?.translation,
                    primary = state.publishedPassages[hadith.internalId]?.primary
                        as? LayeredReadingTranslation.Available,
                    onDismiss = { sourceHadith = null }
                )
            }
        }

        noteTarget?.let { hadith ->
            ModalBottomSheet(
                onDismissRequest = { noteTarget = null },
                containerColor = rememberReaderSheetSurface(),
                contentColor = colors.textPrimary
            ) {
                NoteEditorSheet(
                    initialContent = viewModel.noteContent(hadith),
                    initialScope = viewModel.libraryActionScope,
                    isScopeCurrent = viewModel::isLibraryActionCurrent,
                    onSave = { content ->
                        val saved = viewModel.saveNote(hadith, content).await()
                        if (saved) noteTarget = null
                        saved
                    },
                    onCancel = { noteTarget = null }
                )
            }
        }

        submissionTarget?.let { selection ->
            ModalBottomSheet(
                onDismissRequest = { submissionTarget = null },
                containerColor = rememberReaderSheetSurface(),
                contentColor = colors.textPrimary
            ) {
                TranslationSubmissionSheet(
                    viewModel = viewModel,
                    hadith = selection.hadith,
                    existingTranslation = selection.legacyTranslation,
                    initialContent = selection.initialContent,
                    correction = selection.correction,
                    onDone = { submissionTarget = null }
                )
            }
        }

        reportTarget?.let { (referenceDisplay, submit) ->
            ModalBottomSheet(
                onDismissRequest = { reportTarget = null },
                containerColor = rememberReaderSheetSurface(),
                contentColor = colors.textPrimary
            ) {
                TranslationReportSheet(
                    referenceDisplay = referenceDisplay,
                    sendReport = submit,
                    onDone = { reportTarget = null }
                )
            }
        }
    }
}

/** Pure counterpart to iOS `ReaderPagePills`: labels never derive a volume
 * number, and an edge target always lands on the neighbor's correct edge. */
internal object ReaderPagePills {
    sealed interface Target {
        data class Page(val index: Int) : Target
        data class VolumeFirst(val volumeId: String) : Target
        data class VolumeLast(val volumeId: String) : Target
    }

    data class Pill(
        val label: String,
        val target: Target,
        val turn: ReaderPageTurn,
        val crossesVolume: Boolean,
    )

    data class State(val previous: Pill?, val next: Pill?)

    fun neighboringVolume(
        turn: ReaderPageTurn,
        volumes: List<OutlineVolume>,
        selectedVolumeId: String?,
        skipEmptyVolumes: Boolean
    ): OutlineVolume? {
        val index = volumes.indexOfFirst { it.volumeId == selectedVolumeId }
        if (index < 0) return null
        val eligible: (OutlineVolume) -> Boolean = { !skipEmptyVolumes || it.hadithCount > 0 }
        return when (turn) {
            ReaderPageTurn.PREVIOUS -> volumes.take(index).lastOrNull(eligible)
            ReaderPageTurn.NEXT -> volumes.drop(index + 1).firstOrNull(eligible)
        }
    }

    fun state(
        pageIndex: Int,
        hasPreviousPage: Boolean,
        hasNextPage: Boolean,
        atLoadedPage: Boolean,
        volumes: List<OutlineVolume>,
        selectedVolumeId: String?,
        skipEmptyVolumes: Boolean = false
    ): State {
        val previous = when {
            hasPreviousPage -> Pill("Page $pageIndex", Target.Page(pageIndex - 1), ReaderPageTurn.PREVIOUS, false)
            atLoadedPage -> neighboringVolume(
                ReaderPageTurn.PREVIOUS,
                volumes,
                selectedVolumeId,
                skipEmptyVolumes
            )?.let { volume ->
                Pill(
                    volume.navigationTitle,
                    Target.VolumeLast(volume.volumeId),
                    ReaderPageTurn.PREVIOUS,
                    true
                )
            }
            else -> null
        }
        val next = when {
            hasNextPage -> Pill("Page ${pageIndex + 2}", Target.Page(pageIndex + 1), ReaderPageTurn.NEXT, false)
            atLoadedPage -> neighboringVolume(
                ReaderPageTurn.NEXT,
                volumes,
                selectedVolumeId,
                skipEmptyVolumes
            )?.let { volume ->
                Pill(
                    volume.navigationTitle,
                    Target.VolumeFirst(volume.volumeId),
                    ReaderPageTurn.NEXT,
                    true
                )
            }
            else -> null
        }
        return State(previous, next)
    }
}

/**
 * R6 round two end-of-page navigation: two calm, independently tappable
 * pills. At a volume edge the outward pill names the adjacent volume and
 * takes the same path as the matching accessibility action or edge swipe.
 */
@Composable
internal fun ReaderVolumePills(
    policy: ReaderPagingPolicy,
    state: ReaderPagePills.State,
    onFollow: (ReaderPagePills.Pill) -> Unit,
    volumeResources: android.content.res.Resources = LocalResources.current
) {
    CompositionLocalProvider(LocalLayoutDirection provides if (policy.pageDirection == PageDirection.RTL) LayoutDirection.Rtl else LayoutDirection.Ltr) {
        Row(
            horizontalArrangement = Arrangement.spacedBy(Spacing.md),
            verticalAlignment = Alignment.CenterVertically,
            modifier = Modifier
                .fillMaxWidth()
                .padding(top = Spacing.md)
                .testTag("reader.pagePills"),
        ) {
            state.previous?.let {
                PagePill(it, policy, onFollow, Modifier.weight(1f), volumeResources)
            } ?: Spacer(Modifier.weight(1f))
            state.next?.let {
                PagePill(it, policy, onFollow, Modifier.weight(1f), volumeResources)
            } ?: Spacer(Modifier.weight(1f))
        }
    }
}

@Composable
private fun PagePill(
    pill: ReaderPagePills.Pill,
    policy: ReaderPagingPolicy,
    onFollow: (ReaderPagePills.Pill) -> Unit,
    modifier: Modifier,
    resources: android.content.res.Resources
) {
    val colors = LocalHadithlyColors.current
    val numbers = java.text.NumberFormat.getIntegerInstance(LocalConfiguration.current.locales[0])
    val label = when (val target = pill.target) {
        is ReaderPagePills.Target.Page -> nativeText("Page %1$@", numbers.format(target.index + 1))
        is ReaderPagePills.Target.VolumeFirst, is ReaderPagePills.Target.VolumeLast ->
            volumeCornerTitle(pill.label) { resources.getString(R.string.reader_volume_title, it) }
    }
    val accessibleLabel = nativeText(if (pill.turn == ReaderPageTurn.PREVIOUS) "Previous page, %1$@" else "Next page, %1$@", label)
    val pointsLeft = when (policy.pageDirection) {
        com.hadithly.app.core.preferences.PageDirection.LTR -> pill.turn == ReaderPageTurn.PREVIOUS
        com.hadithly.app.core.preferences.PageDirection.RTL -> pill.turn == ReaderPageTurn.NEXT
    }
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.Center,
        modifier = modifier
            .heightIn(min = 48.dp)
            .wadiGlass(ChromeShapes.pill)
            .clickable { onFollow(pill) }
            .padding(horizontal = Spacing.sm, vertical = Spacing.xs)
            .testTag(if (pill.turn == ReaderPageTurn.PREVIOUS) "reader.previousPage" else "reader.nextPage")
            .semantics { contentDescription = accessibleLabel },
    ) {
        if (pill.turn == ReaderPageTurn.PREVIOUS) {
            PagePillChevron(pointsLeft)
        }
        Text(
            text = label,
            color = colors.textSecondary,
            style = ChromeType.label,
            fontWeight = FontWeight.Medium,
            maxLines = 1,
        )
        if (pill.turn == ReaderPageTurn.NEXT) {
            PagePillChevron(pointsLeft)
        }
    }
}

@Composable
private fun PagePillChevron(pointsLeft: Boolean) {
    val colors = LocalHadithlyColors.current
    Icon(
        imageVector = if (pointsLeft) Icons.Filled.ChevronLeft else Icons.Filled.ChevronRight,
        contentDescription = null,
        tint = colors.textSecondary,
        modifier = Modifier.size(22.dp),
    )
}

/**
 * Historical R6A component retained for the typographic fixture and pager
 * regression tests. The production reader uses [ReaderVolumePills].
 *
 * R6A end-of-page navigation: one centered cluster with the chevrons
 * immediately adjacent to the page pill (`‹ Page X of Y ›`). Direction-aware:
 * the chevron glyphs follow the explicit reading direction and the
 * logical previous/next order follows the paging policy. A missing
 * destination hides its chevron; the separated corner buttons are gone.
 */
@Composable
internal fun ReaderEndNavigation(
    policy: ReaderPagingPolicy,
    currentPageIndex: Int,
    pageCount: Int,
    onTurn: (ReaderPageTurn) -> Unit
) {
    val colors = LocalHadithlyColors.current
    val numbers = java.text.NumberFormat.getIntegerInstance(LocalConfiguration.current.locales[0])
    CompositionLocalProvider(
        LocalLayoutDirection provides
            if (policy.pageDirection ==
                PageDirection.RTL
            ) {
                LayoutDirection.Rtl
            } else {
                LayoutDirection.Ltr
            }
    ) {
        Row(
            horizontalArrangement = Arrangement.Center,
            verticalAlignment = Alignment.CenterVertically,
            modifier = Modifier
                .fillMaxWidth()
                .padding(top = Spacing.md)
                .testTag("reader.pageCluster")
                .semantics(mergeDescendants = true) {}
        ) {
            val previous = policy.destination(currentPageIndex, pageCount, ReaderPageTurn.PREVIOUS)
            val next = policy.destination(currentPageIndex, pageCount, ReaderPageTurn.NEXT)
            // R6A fix: ONE tight pill — the chevrons sit snug against the label
            // (a few dp inside one capsule), never at the outer corners. The
            // volume pill stays text-only; no volume chevrons yet.
            Row(
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(Spacing.xs),
                modifier = Modifier.background(colors.surface, ChromeShapes.pill)
            ) {
                if (previous != null) {
                    PageChevron(
                        turn = ReaderPageTurn.PREVIOUS,
                        destination = previous,
                        pointsLeft = when (policy.pageDirection) {
                            com.hadithly.app.core.preferences.PageDirection.LTR -> true
                            com.hadithly.app.core.preferences.PageDirection.RTL -> false
                        },
                        onTurn = onTurn
                    )
                }
                Text(
                    text = if (pageCount > 0) {
                        nativeText(
                            "Page %1$@ of %2$@",
                            numbers.format(currentPageIndex + 1),
                            numbers.format(pageCount)
                        )
                    } else {
                        nativeText("Page %1$@", numbers.format(currentPageIndex + 1))
                    },
                    color = colors.textSecondary,
                    style = ChromeType.label,
                    fontWeight = FontWeight.Medium,
                    modifier = Modifier
                        .padding(horizontal = Spacing.sm, vertical = Spacing.md)
                        .testTag("reader.pagePill")
                )
                if (next != null) {
                    PageChevron(
                        turn = ReaderPageTurn.NEXT,
                        destination = next,
                        pointsLeft = when (policy.pageDirection) {
                            com.hadithly.app.core.preferences.PageDirection.LTR -> false
                            com.hadithly.app.core.preferences.PageDirection.RTL -> true
                        },
                        onTurn = onTurn
                    )
                }
            }
        }
    }
}

@Composable
private fun PageChevron(
    turn: ReaderPageTurn,
    destination: Int,
    pointsLeft: Boolean,
    onTurn: (ReaderPageTurn) -> Unit,
) {
    val colors = LocalHadithlyColors.current
    val number = java.text.NumberFormat.getIntegerInstance(LocalConfiguration.current.locales[0]).format(destination + 1)
    val page = nativeText("Page %1$@", number)
    val accessibleLabel = nativeText(if (turn == ReaderPageTurn.PREVIOUS) "Previous page, %1$@" else "Next page, %1$@", page)
    val actionLabel = nativeText(if (turn == ReaderPageTurn.PREVIOUS) "Previous page" else "Next page")
    IconButton(
        onClick = { onTurn(turn) },
        modifier = Modifier
            .size(48.dp)
            .testTag(
                if (turn == ReaderPageTurn.PREVIOUS) {
                    "reader.previousPage"
                } else {
                    "reader.nextPage"
                },
            )
            .semantics {
                contentDescription = accessibleLabel
                customActions = listOf(
                    CustomAccessibilityAction(
                        actionLabel,
                    ) {
                        onTurn(turn)
                        true
                    },
                )
            },
    ) {
        Icon(
            if (pointsLeft) {
                Icons.Filled.ChevronLeft
            } else {
                Icons.Filled.ChevronRight
            },
            contentDescription = null,
            tint = colors.textSecondary,
            modifier = Modifier.size(22.dp),
        )
    }
}

/**
 * The unfocused progress pill (Sajda `208 page` / `11 juz` style): a short
 * capsule with a neutral fill plus a bold number and a lighter suffix
 * (`Page N`, `Volume N`). Non-interactive, hidden from traversal.
 */
@Composable
private fun ReaderProgressPill(
    number: String,
    suffix: String,
    accessibilityLabel: String,
    fraction: Double,
    testTag: String,
    modifier: Modifier = Modifier,
    reduceMotion: Boolean = false,
    onClick: (() -> Unit)? = null,
    interactive: Boolean = true
) {
    val colors = LocalHadithlyColors.current
    val progress by animateFloatAsState(
        targetValue = fraction.toFloat().coerceIn(0f, 1f),
        animationSpec = if (reduceMotion) snap() else tween(250),
        label = "readerPillFill"
    )
    val interaction = remember { MutableInteractionSource() }
    val touch = if (onClick != null && interactive) {
        Modifier.clickable(
            interactionSource = interaction,
            indication = null,
            role = Role.Button,
            onClick = onClick
        )
    } else {
        Modifier
    }
    val fill = colors.textSecondary.copy(alpha = .35f)
    Box(
        contentAlignment = Alignment.Center,
        modifier = modifier.heightIn(min = if (onClick != null) 48.dp else 30.dp)
            .then(touch).testTag(testTag)
            .semantics(mergeDescendants = true) { contentDescription = accessibilityLabel }
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(Spacing.xs, Alignment.CenterHorizontally),
            modifier = Modifier.sizeIn(minWidth = 104.dp, minHeight = 30.dp)
                .readerGlassPress(interaction, !reduceMotion)
                .wadiGlass(ChromeShapes.pill, strength = .68f)
                .drawBehind {
                    val width = size.width * progress
                    val start = if (layoutDirection ==
                        LayoutDirection.Rtl
                    ) {
                        size.width - width
                    } else {
                        0f
                    }
                    if (width > 0f) {
                        drawRoundRect(
                            fill,
                            Offset(start, 0f),
                            Size(width, size.height),
                            CornerRadius(size.height / 2)
                        )
                    }
                }
                .padding(horizontal = Spacing.lg, vertical = Spacing.xs)
        ) {
            Text(
                text = number,
                style = ChromeType.tabular,
                fontWeight = FontWeight.Bold,
                color = colors.textPrimary
            )
            Text(text = suffix, style = ChromeType.caption, color = colors.textPrimary)
        }
    }
}

/**
 * The short neutral progress capsule (item 6): a narrow track with a
 * neutral fill, never green, never full-width. The one mid-screen bar is
 * gone; focused shows one thin capsule, unfocused a static volume capsule
 * plus a thicker page capsule. Non-interactive and hidden from traversal.
 */
@Composable
private fun ReaderProgressCapsule(
    fraction: Double,
    thickness: androidx.compose.ui.unit.Dp,
    testTag: String,
    modifier: Modifier = Modifier,
    reduceMotion: Boolean = false
) {
    val colors = LocalHadithlyColors.current
    // Round 7: the fill animates to its new fraction on page switch
    // instead of jumping (~250ms; snapped on Reduce Motion).
    val animatedFraction by animateFloatAsState(
        targetValue = fraction.toFloat().coerceIn(0.02f, 1f),
        animationSpec = if (reduceMotion) snap() else tween(250),
        label = "readerCapsuleFill"
    )
    Box(
        modifier = modifier
            .height(thickness)
            .clip(ChromeShapes.pill)
            .background(colors.surfaceElevated.copy(alpha = 0.76f))
            .testTag(testTag)
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth(animatedFraction)
                .height(thickness)
                .background(colors.textSecondary.copy(alpha = 0.8f), ChromeShapes.pill)
        )
    }
}

internal fun volumeCornerText(title: String, range: Pair<String, String>?): String = when {
    range == null || title.isBlank() -> title
    range.first == range.second -> "$title: ${range.first}"
    else -> "$title: ${range.first}–${range.second}"
}

private val ReaderPreferences.arabicTypeScale: Float
    get() = arabicFontSize / ReaderPreferences.DEFAULT_ARABIC_FONT_SIZE
private val ReaderPreferences.translationTypeScale: Float
    get() = translationFontSize / ReaderPreferences.DEFAULT_TRANSLATION_FONT_SIZE
private val ReaderPreferences.headingTypeScale: Float
    get() = if (translationVisible) translationTypeScale else arabicTypeScale

@Composable
internal fun VolumeCornerLabel(
    title: String,
    range: Pair<String, String>?,
    modifier: Modifier = Modifier,
    placeholder: Boolean = false,
    typeScale: Float = 1f,
) {
    val colors = LocalHadithlyColors.current
    // Round 8: the placeholder is an invisible same-font single space —
    // same line height as real text — and carries no test tag, so element
    // queries only ever match real content (mirrors iOS headerSlot).
    if (placeholder) {
        Text(
            text = " ",
            fontSize = (12 * typeScale).sp,
            color = Color.Transparent,
            textAlign = TextAlign.Start,
            minLines = 1,
            maxLines = 1,
            overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis,
            modifier = modifier.fillMaxWidth(),
        )
        return
    }
    Text(
        text = volumeCornerText(title, range),
        fontSize = (12 * typeScale).sp,
        color = colors.textSecondary,
        textAlign = TextAlign.Start,
        minLines = 1,
        maxLines = 1,
        overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis,
        modifier = modifier
            .fillMaxWidth()
            .testTag("reader.volumeCorner"),
    )
}

/**
 * R6A volume start: the ACTUAL volume name as the big centered title with
 * a small quiet localized `Volume N` eyebrow above it and a localized
 * ICU-plural count line beneath (e.g. "10 hadiths"). Rendered on the
 * volume's first page only.
 *
 * Round 8: every line slot is always composed — a missing eyebrow or count
 * renders as invisible same-font text — so the header height is identical
 * before and after each piece of data lands. Real lines keep their test
 * tags; invisible slots carry none.
 */
@Composable
internal fun VolumeStartHeader(
    title: String,
    eyebrow: String? = null,
    hadithCount: Int,
    typeScale: Float = 1f,
    arabicTitle: String? = null
) {
    val colors = LocalHadithlyColors.current
    val invisible = Color.Transparent
    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = Spacing.sm, bottom = Spacing.lg)
    ) {
        Text(
            text = eyebrow ?: " ",
            fontSize = (12 * typeScale).sp,
            fontWeight = FontWeight.Medium,
            color = if (eyebrow != null) colors.textSecondary else invisible,
            textAlign = TextAlign.Center,
            maxLines = 1,
            overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis,
            modifier = if (eyebrow != null) Modifier.testTag("reader.volumeEyebrow") else Modifier
        )
        Text(
            text = title,
            fontSize = (20 * typeScale).sp,
            fontWeight = FontWeight.SemiBold,
            color = colors.textPrimary,
            textAlign = TextAlign.Center,
            modifier = Modifier.testTag("reader.volumeStartTitle")
        )
        if (arabicTitle != null) {
            Text(
                text = arabicTitle,
                fontSize = (13 * typeScale).sp,
                color = colors.textSecondary,
                textAlign = TextAlign.Center
            )
        }
        Text(
            text = if (hadithCount > 0) {
                pluralStringResource(R.plurals.reader_hadith_count, hadithCount, hadithCount)
            } else {
                " "
            },
            fontSize = (13 * typeScale).sp,
            color = if (hadithCount > 0) colors.textSecondary else invisible,
            textAlign = TextAlign.Center,
            maxLines = 1,
            overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis,
            modifier = Modifier.padding(top = Spacing.xs)
        )
    }
}

/**
 * Round 8: identifier-free stand-in with the exact font stack, weights,
 * and padding of [VolumeStartHeader], so the first-page slot keeps its
 * height before the volume arrives. Hidden from assistive tech and element
 * queries (mirrors iOS ReaderVolumeHeaderPlaceholder).
 */
@Composable
internal fun VolumeStartHeaderPlaceholder(typeScale: Float = 1f) {
    val colors = LocalHadithlyColors.current
    val invisible = Color.Transparent
    Column(
        horizontalAlignment = Alignment.CenterHorizontally,
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = Spacing.sm, bottom = Spacing.lg)
            .clearAndSetSemantics {}
    ) {
        Text(
            text = " ",
            fontSize = (12 * typeScale).sp,
            fontWeight = FontWeight.Medium,
            color = invisible,
            textAlign = TextAlign.Center,
            maxLines = 1,
            overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis
        )
        Text(
            text = " ",
            fontSize = (20 * typeScale).sp,
            fontWeight = FontWeight.SemiBold,
            color = invisible,
            textAlign = TextAlign.Center
        )
        Text(
            text = " ",
            fontSize = (13 * typeScale).sp,
            color = invisible,
            textAlign = TextAlign.Center,
            maxLines = 1,
            overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis,
            modifier = Modifier.padding(top = Spacing.xs)
        )
    }
}

/**
 * The quiet, source-provided chapter opening (R6A fix). A single name-only
 * line — never the word "Chapter" — at near-body size in the primary text
 * color, with generous space above. The source Arabic subtitle stays a
 * smaller secondary second line. Never synthesized: rendered only when the
 * provider data carries a chapter name.
 */
@Composable
internal fun ReaderChapterHeader(title: String, arabicTitle: String? = null, typeScale: Float = 1f, arabicTypeScale: Float = 1f) {
    val colors = LocalHadithlyColors.current
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(top = 28.dp, bottom = Spacing.sm)
            .semantics(mergeDescendants = true) {}
            .testTag("reader.chapterHeader"),
    ) {
        Text(
            text = title,
            fontSize = (16 * typeScale).sp,
            fontWeight = FontWeight.SemiBold,
            color = colors.textPrimary,
            textAlign = TextAlign.Start,
            modifier = Modifier.fillMaxWidth(),
        )
        if (!arabicTitle.isNullOrEmpty()) {
            Text(
                text = arabicTitle,
                fontSize = (13 * arabicTypeScale).sp,
                color = colors.textSecondary,
                textAlign = TextAlign.Start,
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(top = 2.dp),
            )
        }
    }
}

/** A source Arabic name is a secondary line only while Arabic text is on. */
internal fun visibleArabicChapterTitle(
    arabicVisible: Boolean,
    title: String,
    arabicTitle: String?,
): String? = arabicTitle
    ?.trim()
    ?.takeIf { arabicVisible && it.isNotEmpty() && it != title }

// One hadith

/**
 * The normalized authenticity grade behind the R6A grade dot. Anything
 * outside sahih/hasan/daif (including absent grades) renders gray.
 */
internal enum class ReaderGrade {
    SAHIH,
    HASAN,
    DAIF,
    OTHER;

    companion object {
        fun from(normalizedGrade: String?): ReaderGrade =
            when (normalizedGrade?.trim()?.lowercase()) {
                "sahih", "ṣaḥīḥ", "صحيح" -> SAHIH
                "hasan", "ḥasan", "حسن" -> HASAN
                "daif", "dhaif", "da'if", "daeef", "da’if", "ḍaʿīf", "ضعيف" -> DAIF
                else -> OTHER
            }

        fun consensus(
            assessments: List<com.hadithly.app.core.offline.LayeredPassageGrade>
        ): ReaderGrade {
            val resolved = assessments.map { item ->
                if (item.authority.isBlank() ||
                    !com.hadithly.app.core.offline.LayeredContent.isSourceUrl(item.sourceUrl)
                ) {
                    return OTHER
                }
                val normalized = from(item.grade)
                val literal = from(item.label)
                when {
                    normalized != OTHER -> if (literal == OTHER ||
                        literal == normalized
                    ) {
                        normalized
                    } else {
                        OTHER
                    }
                    item.grade.trim().lowercase() == "unknown" -> literal
                    else -> OTHER
                }
            }
            val first = resolved.firstOrNull() ?: return OTHER
            return if (first != OTHER && resolved.all { it == first }) first else OTHER
        }

        fun forHadith(hadith: ReaderHadith): ReaderGrade = hadith.layeredGrades?.let(::consensus)
            ?: from(
                hadith.authenticity.normalizedGrade.takeIf {
                    hadith.authenticity.claimScope ==
                        "hadith"
                }
            )
    }

    /** Screen-reader grade name, mirroring the iOS header label. */
    val displayName: String
        get() = when (this) {
            SAHIH -> "Sahih"
            HASAN -> "Hasan"
            DAIF -> "Daif"
            OTHER -> "Unverified"
        }
}

internal fun publisherProvenanceMark(publisher: String): String {
    val value = publisher.trim()
    return when (value.lowercase()) {
        "fawaz", "fawaz hadith api", "isnad.link (via fawaz hadith api)" -> "F"
        "sunnah.now" -> "SN"
        "sunnah.com" -> "SC"
        "samt", "samt.io", "samt-qa" -> "ST"
        "hadeethenc", "hadeethenc.com" -> "HE"
        "islamhouse", "islamhouse.com" -> "IH"
        "rowad", "rowad translation center" -> "RT"
        "mhashim6" -> "MH"
        else -> if (value.startsWith("OpenITI / HadithHub (")) {
            "OI"
        } else {
            val words = value.split(Regex("[^\\p{L}\\p{N}]+")).filter(String::isNotBlank)
            if (words.size > 1) {
                words.take(3).map { it.first() }.joinToString("").uppercase()
            } else {
                value.take(3).uppercase()
            }
        }
    }
}

internal fun gradeDotColor(grade: ReaderGrade, surface: Color): Color = when (grade) {
    ReaderGrade.SAHIH -> SemanticInk.sahih
    ReaderGrade.HASAN -> SemanticInk.hasan
    ReaderGrade.DAIF -> SemanticInk.daif
    ReaderGrade.OTHER -> SemanticInk.unverified
}.on(surface)

/**
 * The saved-state reads and toggles a hadith block needs. ReaderPage
 * supplies the ViewModel-backed implementation; tests supply a fake so the
 * real block (long-press menu, TalkBack actions) stays covered.
 */
internal interface HadithBlockDeps {
    val isBookmarked: Boolean
    val isFavorite: Boolean
    val hasNote: Boolean
    fun onToggleBookmark()
    fun onToggleFavorite()
}

internal fun Modifier.readerSpeechHighlight(color: Color): Modifier = drawBehind {
    val outset = Spacing.md.toPx()
    drawRoundRect(
        color = color,
        topLeft = Offset(-outset, -outset),
        size = Size(size.width + outset * 2, size.height + outset * 2),
        cornerRadius = CornerRadius(ChromeShapes.controlRadius.toPx())
    )
}

@Composable
internal fun HadithBlock(
    hadith: ReaderHadith,
    translationState: TranslationUiState?,
    language: String,
    allowance: com.hadithly.app.core.data.TranslationAllowance? = null,
    arabicFontSize: Float,
    preferences: ReaderPreferences,
    deps: HadithBlockDeps,
    modifier: Modifier = Modifier,
    onTap: () -> Unit,
    onRetry: () -> Unit,
    onShowSource: () -> Unit,
    onEditNote: () -> Unit,
    onSuggest: (ReaderTranslation?) -> Unit,
    onReport: (ReaderTranslation) -> Unit,
    onShowPaywall: () -> Unit,
    library: UserLibraryModel? = null,
    curatedTranslation: CuratedTranslationState? = null,
    curatedGeneration: CuratedGenerationStatus? = null,
    startingCuratedGeneration: Boolean = false,
    onCancelCuratedGeneration: () -> Unit = {},
    onReportShared: ((CuratedTranslationState.Shared) -> Unit)? = null,
    onSuggestShared: ((CuratedTranslationState.Shared) -> Unit)? = null,
    onSpeech: (() -> Unit)? = null,
    highlighted: Boolean = false,
    publishedPassage: LayeredPublishedPassage? = null,
    openedTranslation: LayeredAiStage.Complete? = null,
    searchSelection: ReaderViewModel.LayeredSearchSelection? = null,
    onOpenLayeredAi: (() -> Unit)? = null
) {
    val colors = LocalHadithlyColors.current
    val clipboard = LocalClipboard.current
    val clipboardScope = rememberCoroutineScope()
    val context = LocalContext.current
    val hapticView = LocalView.current
    var menuExpanded by remember { mutableStateOf(false) }
    val app = com.hadithly.app.HadithlyApplication.instance()
    val savedLibrary = library ?: app.library
    var pendingRemoval by remember { mutableStateOf<String?>(null) }
    val bookmarkRemovedLabel = stringResource(R.string.saved_bookmark_removed)
    val favoriteRemovedLabel = stringResource(R.string.saved_favorite_removed)
    val savedRef = hadith.savedReference()

    fun toggleBookmarkSafely() {
        if (deps.isBookmarked) {
            val createdAt = savedLibrary.savedItems.value.firstOrNull { it.hadithId == hadith._id }?.bookmarkCreatedAt
            deps.onToggleBookmark()
            if (createdAt != null) savedLibrary.undo.show(bookmarkRemovedLabel) { savedLibrary.restoreBookmark(savedRef, createdAt) }
        } else deps.onToggleBookmark()
    }
    fun toggleFavoriteSafely() {
        if (deps.isFavorite) {
            val createdAt = savedLibrary.savedItems.value.firstOrNull { it.hadithId == hadith._id }?.favoriteCreatedAt
            deps.onToggleFavorite()
            if (createdAt != null) savedLibrary.undo.show(favoriteRemovedLabel) { savedLibrary.restoreFavorite(savedRef, createdAt) }
        } else deps.onToggleFavorite()
    }

    val loadedTranslation = (translationState as? TranslationUiState.Loaded)?.translation
    val showsArabic = publishedArabicVisible(
        hadith.provider == "layered",
        language,
        preferences.arabicVisible
    ) || searchSelection?.locale == "ar"
    val showsTranslation =
        preferences.translationVisible ||
            (searchSelection != null && searchSelection.locale != "ar")
    val shareUrl = CanonicalHadithUrl.share(savedRef)
    fun doShare(url: String) {
        val send = Intent(Intent.ACTION_SEND).apply {
            type = "text/plain"
            putExtra(Intent.EXTRA_TEXT, url)
        }
        context.startActivity(Intent.createChooser(send, null))
    }

    // One code path: the long-press menu opens the shared DropdownMenu
    // content. The R5 overflow button is deleted with no visual replacement;
    // TalkBack custom actions below are the screen-reader equivalent.
    val editions = hadith.sourceEditions
    val shared = curatedTranslation?.translation?.takeIf {
        preferences.translationVisible && editions != null &&
            editions[language]?.firstOrNull()?.text == null && language != "ar" &&
            it.locale == language
    }
    val requestedTranslationLocale = translationLocaleForSearch(language, searchSelection?.locale)
    val hasSpeechText = onSpeech != null && speechTracks(
        hadith,
        showsArabic,
        showsTranslation,
        requestedTranslationLocale,
        loadedTranslation,
        publishedPassage
    ).isNotEmpty()
    val support = feedbackSettingsAccess()
    val displayLocale = publishedPassage?.locale ?: requestedTranslationLocale
    val reportLocale = LocaleFallback.canonicalizeLocaleTag(displayLocale)
    val availablePrimary = publishedPassage?.primary as? LayeredReadingTranslation.Available
    // Choose the exact primary edition drawn by TranslationSection; never infer a manifest from the preferred locale.
    val renderedLayer = availablePrimary?.takeIf {
        displayLocale != "ar" &&
            it.option.locale == displayLocale
    }
    val legacyBuiltIn =
        hadith.sourceEditions == null && displayLocale == "en" &&
            loadedTranslation?.source != "official" &&
            !hadith.englishText.isNullOrEmpty()
    val renderedLegacy = loadedTranslation?.takeIf {
        hadith.provider != "layered" &&
            hadith.sourceEditions == null &&
            !legacyBuiltIn &&
            it.translation.isNotBlank()
    }
    val visibleEdition = editions?.get(displayLocale)?.firstOrNull()?.takeIf {
        !it.text.isNullOrBlank()
    }
    val visiblePrivateDraft =
        curatedGeneration?.result?.let {
            curatedTranslation?.generationAvailable == true &&
                it.expiresAt > System.currentTimeMillis() &&
                it.content.isNotBlank()
        } ==
            true
    val copyHadithLabel = nativeText("Hadith")
    val copyAiLabel = nativeText("AI translation")
    val copyCommunityLabel = nativeText("Community")
    val copyAiBrand = stringResource(R.string.reader_ai_brand)
    fun doCopy() {
        val original = hadith.arabicText.takeIf { showsArabic && it.isNotBlank() }
        val translation = ReaderShare.visibleTranslation(
            hadith, displayLocale, showsTranslation, availablePrimary?.text, loadedTranslation,
            curatedTranslation, curatedGeneration, openedTranslation, System.currentTimeMillis(),
            copyCommunityLabel, copyAiBrand
        )
        val originalSource =
            hadith.layeredArabicEdition?.publisher ?: hadith.authenticity.sourceName
        val source = translation?.takeIf { it.text.isNotBlank() }?.let {
            listOfNotNull(
                originalSource.takeIf {
                    original != null
                },
                it.source
            ).distinct().joinToString(" · ")
        } ?: originalSource
        val text = ReaderShare.formatCopyText(
            arabicText = original,
            translationText = translation?.text,
            translationIsAi = translation?.isAi == true,
            collectionName = hadith.collectionName,
            providerHadithId = hadith.rangeDisplayNumber,
            sourceName = source,
            hadithLabel = copyHadithLabel,
            aiLabel = copyAiLabel
        )
        clipboardScope.launch {
            clipboard.setClipEntry(ClipEntry(ClipData.newPlainText(hadith.readingReference, text)))
        }
    }
    val actuallyRendered = if (hadith.provider ==
        "layered"
    ) {
        renderedLayer != null ||
            (displayLocale != "ar" && openedTranslation?.text?.isNotBlank() == true)
    } else {
        renderedLegacy != null || legacyBuiltIn || visibleEdition != null || shared != null ||
            visiblePrivateDraft
    }
    val supportTarget = if (showsTranslation && reportLocale != null && actuallyRendered &&
        displayLocale != "ar"
    ) {
        val layered = renderedLayer?.let { value ->
            hadith.arabicManifestDigest?.let { arabicDigest ->
                TranslationFeedbackReference.Layered(
                    hadith.collectionSlug,
                    hadith.canonicalId,
                    reportLocale,
                    arabicDigest,
                    value.option.manifestDigest
                )
            }
        }?.takeIf { it.wire() != null }
        val legacy = renderedLegacy?.takeIf {
            it.translationId.length in 24..128 &&
                it.source in setOf("official", "gemini_ai", "community")
        }
            ?.let { TranslationFeedbackReference.Legacy(it.translationId, reportLocale) }?.takeIf {
                it.wire() !=
                    null
            }
        val fallback = TranslationFeedbackReference.Manual(
            hadith.collectionName.trim(),
            (hadith.layeredPrimaryNumber ?: hadith.providerHadithId).trim(),
            reportLocale
        )
        (layered ?: legacy ?: fallback).takeIf { it.wire() != null }?.let { ref ->
            TranslationFeedbackTarget(
                ref,
                "${hadith.readingReference} · ${java.util.Locale.forLanguageTag(
                    reportLocale
                ).getDisplayName(java.util.Locale.forLanguageTag(reportLocale))}",
                renderedLayer?.option?.label ?: renderedLegacy?.sourceLabel
                    ?: visibleEdition?.source?.label
                    ?: when {
                        shared?.kind == "community" ||
                            openedTranslation?.shared?.kind == "community" -> nativeText(
                            "Community"
                        )
                        shared != null || visiblePrivateDraft ||
                            openedTranslation != null -> stringResource(
                            R.string.reader_ai_brand
                        )
                        else -> null
                    },
                fallback.takeIf {
                    ref !is TranslationFeedbackReference.Manual && it.wire() != null
                }
            )
        }
    } else {
        null
    }
    val menuActions = localizedHadithMenuActions(
        hadithMenuActions(
            isBookmarked = deps.isBookmarked,
            isFavorite = deps.isFavorite,
            hasNote = deps.hasNote,
            loadedTranslation = loadedTranslation.takeIf {
                hadith.sourceEditions == null &&
                    showsTranslation
            },
            onToggleBookmark = {
                val adding = !deps.isBookmarked
                if (!adding &&
                    app.savedSafety.confirmsRemoval
                ) {
                    pendingRemoval = "bookmark"
                } else {
                    toggleBookmarkSafely()
                }
                if (adding) {
                    ReaderHaptics.perform(
                        hapticView,
                        ReaderHapticKind.BOOKMARK_FAVORITE_ADD
                    )
                }
            },
            onToggleFavorite = {
                val adding = !deps.isFavorite
                if (!adding &&
                    app.savedSafety.confirmsRemoval
                ) {
                    pendingRemoval = "favorite"
                } else {
                    toggleFavoriteSafely()
                }
                if (adding) {
                    ReaderHaptics.perform(
                        hapticView,
                        ReaderHapticKind.BOOKMARK_FAVORITE_ADD
                    )
                }
            },
            onEditNote = onEditNote,
            onPlay = onSpeech.takeIf { hasSpeechText },
            onCopy = { doCopy() },
            onShare = shareUrl?.let { { doShare(it) } },
            onReport = onReport,
            onReportSupport = supportTarget?.let { target ->
                support?.let { { it.translation(target) } }
            },
            onSuggest = onSuggest.takeIf { editions == null },
            onSuggestShared = if (shared != null && onSuggestShared != null) {
                { onSuggestShared(shared) }
            } else {
                null
            },
            onReportShared = if (shared != null && onReportShared != null) {
                { onReportShared(shared) }
            } else {
                null
            }
        )
    ) + if (onOpenLayeredAi == null) {
        emptyList()
    } else {
        listOf(
            HadithMenuAction(
                testTag = "reader.ai.options",
                label = stringResource(R.string.reader_ai_options),
                secondary = true,
                onInvoke = onOpenLayeredAi
            )
        )
    }

    Column(
        verticalArrangement = Arrangement.spacedBy(Spacing.lg),
        modifier = modifier
            .then(
                if (highlighted) {
                    Modifier.readerSpeechHighlight(colors.interactiveSoft)
                } else {
                    Modifier
                }
            )
            .combinedClickable(
                interactionSource = remember { MutableInteractionSource() },
                indication = null,
                // Tap still toggles the chrome; the block consumes the press
                // so the page-level tap detector must be invoked explicitly.
                onClick = onTap,
                onLongClick = {
                    app.readerExperience.dismissActionHint()
                    ReaderHaptics.perform(hapticView, ReaderHapticKind.LONG_PRESS_MENU)
                    menuExpanded = true
                },
            )
            .semantics {
                customActions = customActionsFor(menuActions)
            }
            .testTag("reader.hadithBlock"),
    ) {
        fun publisher(name: String?): Pair<String, String>? =
            name?.takeIf(String::isNotBlank)?.let { publisherProvenanceMark(it) to it }
        val aiMark = "AI" to nativeText("AI translation")
        val communityMark = "C" to nativeText("Community")
        fun sharedMark(kind: String?): Pair<String, String>? = when (kind) {
            "gemini_ai" -> aiMark
            "community" -> communityMark
            else -> null
        }
        val provenance = if (!showsTranslation) {
            null
        } else {
            when {
                renderedLayer != null -> publisher(renderedLayer.option.publisher)
                hadith.provider == "layered" && openedTranslation?.text?.isNotBlank() == true ->
                    if (openedTranslation.shared ==
                        null
                    ) {
                        aiMark
                    } else {
                        sharedMark(openedTranslation.shared.kind)
                    }
                visibleEdition != null -> publisher(visibleEdition.source.publisher)
                shared != null -> sharedMark(shared.kind)
                legacyBuiltIn -> publisher(
                    when (hadith.provider) {
                        "sunnah_now" -> "Sunnah.now"
                        "sunnah_com" -> "Sunnah.com"
                        "fawaz_private" -> "Fawaz Hadith API"
                        else -> null
                    }
                )
                renderedLegacy != null -> if (renderedLegacy.source ==
                    "official"
                ) {
                    publisher(renderedLegacy.sourceLabel)
                } else {
                    sharedMark(renderedLegacy.source)
                }
                visiblePrivateDraft -> aiMark
                else -> null
            }
        }
        HadithHeader(
            hadith = hadith,
            isBookmarked = deps.isBookmarked,
            isFavorite = deps.isFavorite,
            hasNote = deps.hasNote,
            onShowSource = onShowSource,
            provenance = provenance
        )

        HadithContextMenu(
            referenceDisplay = hadith.readingReference,
            actions = menuActions,
            expanded = menuExpanded,
            onDismiss = { menuExpanded = false },
        )

        val arabicOnly = showsArabic && !showsTranslation
        val narratorText = narratorForMode(hadith, arabicOnly, displayLocale)
        if (arabicOnly) {
            NarratorLine(narratorText, preferences, arabicAligned = true)
        }

        if (showsArabic) {
            ReaderArabicText(hadith.arabicText, arabicFontSize, preferences.arabicFont, preferences.typography.arabicSpacing, preferences.typography.arabicMargin, preferences.typography.arabicJustified, preferences.typography.arabicWordSpacing)
        }

        if (showsTranslation) {
            NarratorLine(narratorText, preferences, arabicAligned = false)
            CompositionLocalProvider(
                LocalLayoutDirection provides if (LocaleFallback.isRTL(displayLocale)) {
                    LayoutDirection.Rtl
                } else {
                    LayoutDirection.Ltr
                },
            ) {
                TranslationSection(
                    hadith = hadith,
                    translationState = translationState,
                    publishedPassage = publishedPassage,
                    openedTranslation = openedTranslation,
                    onShowSource = onShowSource,
                    curatedTranslation = curatedTranslation,
                    curatedGeneration = curatedGeneration,
                    startingCuratedGeneration = startingCuratedGeneration,
                    onCancelCuratedGeneration = onCancelCuratedGeneration,
                    language = displayLocale,
                    publisherExplanationLocale = if (preferences.showPublisherExplanations) {
                        requestedTranslationLocale
                    } else {
                        null
                    },
                    fontSize = preferences.translationFontSize,
                    font = preferences.translationFont,
                    bold = preferences.typography.translationBold,
                    spacing = preferences.typography.translationSpacing,
                    margin = preferences.typography.translationMargin,
                    tracking = preferences.typography.translationTracking,
                    wordSpacing = preferences.typography.translationWordSpacing,
                    justified = preferences.typography.translationJustified,
                    onRetry = onRetry,
                    onShowPaywall = onShowPaywall,
                    allowance = allowance,
                )

            }
        }

        // R6A fix: no bottom label — the top header is the single per-hadith
        // header (source sheet tap lives there; copy/share payloads keep
        // the full source line via ReaderShare).
    }
    if (pendingRemoval != null) AlertDialog(onDismissRequest = { pendingRemoval = null }, title = { Text(nativeText("Remove saved item?")) }, text = { Text(stringResource(R.string.saved_removal_undo_message)) }, confirmButton = { TextButton(onClick = { if (pendingRemoval == "bookmark") toggleBookmarkSafely() else toggleFavoriteSafely(); pendingRemoval = null }) { Text(nativeText("Remove")) } }, dismissButton = { Column { TextButton(onClick = { app.savedSafety.confirmsRemoval = false; if (pendingRemoval == "bookmark") toggleBookmarkSafely() else toggleFavoriteSafely(); pendingRemoval = null }) { Text(nativeText("Remove and don't ask again")) }; TextButton(onClick = { pendingRemoval = null }) { Text(nativeText("Cancel")) } } })
}

/**
 * The narrator is present whenever either visible text layer has content.
 * Arabic-only reading puts it in the Arabic flow; mixed and translation-only
 * reading uses the translation's leading edge.
 */
internal fun shouldShowNarrator(
    narrator: String?,
    arabicVisible: Boolean,
    translationVisible: Boolean,
): Boolean = !narrator.isNullOrBlank() && (arabicVisible || translationVisible)

@Composable
private fun NarratorLine(narrator: String?, preferences: ReaderPreferences, arabicAligned: Boolean) {
    if (!shouldShowNarrator(narrator, preferences.arabicVisible, preferences.translationVisible)) return
    val colors = LocalHadithlyColors.current
    val direction = if (arabicAligned || LocaleFallback.isRTL(preferences.translationLocale)) {
        LayoutDirection.Rtl
    } else {
        LayoutDirection.Ltr
    }
    CompositionLocalProvider(LocalLayoutDirection provides direction) {
        val typeScale = if (arabicAligned) preferences.arabicTypeScale else preferences.translationTypeScale
        Text(
            text = narrator.orEmpty(),
            fontSize = (12 * typeScale).sp,
            color = colors.textSecondary,
            textAlign = if (arabicAligned) TextAlign.End else TextAlign.Start,
            modifier = Modifier
                .fillMaxWidth()
                .testTag("reader.narrator"),
        )
    }
}

/**
 * R6A fix: non-interactive saved-state indicators trailing the header
 * label. Bookmark and favorite plus the R6 round 3 green note dot — like
 * the Sajda verse markers, indicators only, never buttons.
 */
internal enum class SavedMiniMarker {
    BOOKMARK,
    FAVORITE,
    NOTE;
}

internal fun savedMiniMarkers(
    isBookmarked: Boolean,
    isFavorite: Boolean,
    hasNote: Boolean = false,
): List<SavedMiniMarker> = buildList {
    if (isBookmarked) add(SavedMiniMarker.BOOKMARK)
    if (isFavorite) add(SavedMiniMarker.FAVORITE)
    if (hasNote) add(SavedMiniMarker.NOTE)
}

/**
 * R6A fix: the bracketed per-hadith header label (`[Bukhari – 57]`).
 * The full source line stays in copy/share payloads; the header shows
 * only this quiet label with the grade dot before it.
 */
internal fun hadithHeaderText(collectionSlug: String, collectionName: String, providerHadithId: String): String =
    "${ReaderViewModel.shortCollectionName(collectionSlug, collectionName)} – $providerHadithId"

/**
 * R6A fix: one header per hadith at the TOP — grade dot plus the bracketed
 * `[short name – id]` (e.g. `● [Bukhari – 57]`). Tapping opens the source
 * bottom sheet. Saved-state mini markers (amber bookmark, pink heart)
 * trail the label as non-interactive indicators only (outside the tap
 * target, like iOS).
 */
@Composable
internal fun HadithHeader(
    hadith: ReaderHadith,
    isBookmarked: Boolean,
    isFavorite: Boolean,
    onShowSource: () -> Unit,
    hasNote: Boolean = false,
    provenance: Pair<String, String>? = null
) {
    val colors = LocalHadithlyColors.current
    val claim = hadith.authenticity
    val heading = if (hadith.provider == "layered") {
        collectionDisplayReference(
            hadith.collectionSlug,
            hadith.collectionName,
            hadith.readingReference
        )
    } else {
        hadithHeaderText(hadith.collectionSlug, hadith.collectionName, hadith.providerHadithId)
    }
    val grade = ReaderGrade.forHadith(hadith)
    val layeredGradeLabel = hadith.layeredGrades?.let { grades ->
        when (grades.size) {
            0 -> nativeText("No assessment supplied")
            1 -> grades.single().let { "${it.authority}: ${it.label}" }
            else -> nativeText("Multiple assessments").let {
                if (grade == ReaderGrade.OTHER) it else "$it, ${nativeText(grade.displayName)}"
            }
        }
    }
    val gradeLabel = layeredGradeLabel ?: if (claim.claimScope == "collection") {
        com.hadithly.app.core.preferences.authenticityText(
            claim.claimScope,
            claim.normalizedGrade,
            claim.sourceName
        )
    } else {
        nativeText(grade.displayName)
    }
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier.fillMaxWidth().testTag("reader.hadithHeaderRow")
    ) {
        // Reserve the trailing indicators' width without expanding the label's touch target.
        Box(Modifier.weight(1f), contentAlignment = Alignment.CenterStart) {
            Row(
                verticalAlignment = Alignment.CenterVertically,
                modifier = Modifier
                    .clickable(
                        onClickLabel = nativeText("Shows source details"),
                        onClick = onShowSource
                    )
                    .testTag("reader.hadithLabel")
                    .semantics {
                        contentDescription = "$heading, $gradeLabel"
                    }
            ) {
                Box(
                    modifier = Modifier
                        .size(8.dp)
                        .background(gradeDotColor(grade, colors.background), CircleShape)
                )
                Spacer(modifier = Modifier.width(8.dp))
                Text(
                    text = heading,
                    style = ChromeType.caption,
                    fontWeight = FontWeight.SemiBold,
                    color = colors.textPrimary,
                    modifier = Modifier.testTag("reader.exactPassage.${hadith.canonicalId}")
                )
            }
        }
        for (marker in savedMiniMarkers(isBookmarked, isFavorite, hasNote)) {
            Spacer(modifier = Modifier.width(7.dp))
            Icon(
                imageVector = when (marker) {
                    SavedMiniMarker.BOOKMARK -> Icons.Filled.Bookmark
                    SavedMiniMarker.FAVORITE -> Icons.Filled.Favorite
                    SavedMiniMarker.NOTE -> Icons.Filled.Note
                },
                contentDescription = nativeText(
                    when (marker) {
                        SavedMiniMarker.BOOKMARK -> "Bookmarked"
                        SavedMiniMarker.FAVORITE -> "Favorited"
                        SavedMiniMarker.NOTE -> "Has note"
                    }
                ),
                tint = when (marker) {
                    SavedMiniMarker.BOOKMARK -> colors.bookmark
                    SavedMiniMarker.FAVORITE -> colors.favorite
                    SavedMiniMarker.NOTE -> colors.interactive
                },
                modifier = Modifier
                    .size(12.dp)
                    .testTag(
                        when (marker) {
                            SavedMiniMarker.BOOKMARK -> "reader.savedBookmark"
                            SavedMiniMarker.FAVORITE -> "reader.savedFavorite"
                            SavedMiniMarker.NOTE -> "reader.savedNote"
                        }
                    )
            )
        }
        if (provenance != null) {
            Spacer(Modifier.width(8.dp))
            Text(
                provenance.first,
                style = ChromeType.caption,
                fontWeight = FontWeight.Medium,
                color = colors.textSecondary,
                modifier = Modifier.testTag("reader.translationProvenance").semantics {
                    contentDescription = provenance.second
                }
            )
        }
    }
}

/**
 * R6A small source bottom sheet: source name, scope/grade text, and the
 * source URL when present.
 */
@Composable
internal fun HadithSourceSheet(
    hadith: ReaderHadith,
    translation: ReaderTranslation? = null,
    primary: LayeredReadingTranslation.Available? = null,
    onDismiss: (() -> Unit)? = null
) {
    val colors = LocalHadithlyColors.current
    Column(
        verticalArrangement = Arrangement.spacedBy(Spacing.sm),
        modifier = Modifier
            .fillMaxWidth().verticalScroll(rememberScrollState())
            .padding(Spacing.xl)
            .testTag("reader.sourceSheet")
    ) {
        if (onDismiss != null) {
            val heading = if (hadith.provider == "layered") {
                hadith.referenceDisplay
            } else {
                hadithHeaderText(
                    hadith.collectionSlug,
                    hadith.collectionName,
                    hadith.providerHadithId
                )
            }
            ReaderSheetHeader(heading, onDismiss, "reader.sourceSheet.close")
        }
        hadith.arabicManifestDigest?.let { digest ->
            val captions = ReadingTopics.captions(digest, hadith.canonicalId)
            val topics = captions[LocalConfiguration.current.locales[0].language] ?: captions["en"]
            if (topics != null) {
                Text(
                    text = topics,
                    style = ChromeType.label,
                    color = colors.textSecondary,
                    modifier = Modifier.testTag("reader.sourceSheet.topics")
                )
            }
        }
        val grades = hadith.layeredGrades.orEmpty()
        if (hadith.layeredGrades != null && grades.isEmpty()) {
            Text(
                nativeText("No assessment supplied"),
                style = ChromeType.label,
                color = colors.textSecondary,
                modifier = Modifier.testTag("reader.sourceSheet.noAssessment")
            )
        } else if (grades.isEmpty()) {
            val claim = hadith.authenticity
            Text(
                text = claim.sourceName,
                style = ChromeType.section,
                color = colors.textPrimary
            )
            Text(
                text = com.hadithly.app.core.preferences.authenticityText(
                    claim.claimScope,
                    claim.normalizedGrade,
                    claim.sourceName
                ),
                style = ChromeType.label,
                color = colors.textSecondary
            )
            if (claim.sourceUrl.isNotBlank()) {
                Text(claim.sourceUrl, style = ChromeType.caption, color = colors.interactive)
            }
        } else {
            grades.forEachIndexed { index, grade ->
                Column(
                    verticalArrangement = Arrangement.spacedBy(Spacing.xs),
                    modifier = Modifier.testTag("reader.sourceSheet.grade.$index")
                ) {
                    Text(
                        grade.authority,
                        style = ChromeType.section,
                        color = colors.textPrimary
                    )
                    Text(grade.label, style = ChromeType.label, color = colors.textSecondary)
                    if (grade.sourceUrl != hadith.layeredArabicEdition?.sourceUrl) {
                        LayeredSourceCitation(
                            grade.sourceUrl,
                            "reader.sourceSheet.gradeURL.$index",
                            "${nativeText("Sources")}: ${grade.authority}, ${grade.label}"
                        )
                    }
                }
            }
        }
        hadith.layeredPublisherDetails?.let {
            PublisherCredit(it, omitGrade = repeatsPublisherGrade(hadith))
            publisherCitation(
                it.sourceUrl,
                hadith.layeredArabicEdition?.sourceUrl,
                grades.map { grade -> grade.sourceUrl }
            )?.let { citation ->
                LayeredSourceCitation(
                    citation,
                    "reader.sourceSheet.publisherURL",
                    nativeText("Original source")
                )
            }
        }
        hadith.layeredArabicEdition?.let { edition ->
            Text(
                edition.publisher,
                style = ChromeType.caption,
                color = colors.textSecondary,
                modifier = Modifier.testTag("reader.arabicEdition")
            )
            if (!isEditionArchive(edition.sourceUrl)) EditionLink(edition)
        }
        translation?.let {
            HorizontalDivider(
                color = colors.divider,
                modifier = Modifier.padding(vertical = Spacing.md)
            )
            Text(
                nativeText("Translation sources"),
                style = ChromeType.section,
                color = colors.textPrimary
            )
            val reference = it.sourceReferenceUrl
            it.layeredPublisherDetails?.let { details ->
                PublisherCredit(details, omitAttribution = repeatsTranslationCredit(it, primary))
                publisherCitation(details.sourceUrl, reference)?.let { citation ->
                    LayeredSourceCitation(
                        citation,
                        "reader.sourceSheet.translationPublisherURL",
                        "${nativeText("Translation source")}: ${details.attribution}"
                    )
                }
            }
            if (it.layeredPublisherDetails != null && reference != null &&
                isPublicSourceUrl(reference) &&
                com.hadithly.app.core.offline.LayeredContent.isSourceUrl(reference)
            ) {
                TranslationSourceDetails(
                    it.copy(sourceReferenceUrl = null),
                    showsTranslation = false
                )
                LayeredSourceCitation(
                    reference,
                    "reader.sourceSheet.translationURL",
                    nativeText("Translation source")
                )
            } else {
                TranslationSourceDetails(it, showsTranslation = false)
            }
        }
        val original = stringResource(R.string.la2_source)
        val translated = nativeText("Translation source")
        hadith.layeredArabicEdition?.let { edition ->
            SourceDisclosure(
                nativeText("Source edition"),
                "reader.sourceSheet.editionDetails",
                edition
            ) {
                Text(
                    "${edition.editionId} · ${edition.revision}",
                    style = ChromeType.caption,
                    color = colors.textSecondary
                )
                if (isEditionArchive(edition.sourceUrl)) EditionLink(edition)
            }
        }
        hadith.layeredPublisherDetails?.let { PublisherReference(it, original) }
        translation?.let {
            PublisherReference(it.layeredPublisherDetails, translated, it.layeredOriginalReference)
        }
        hadith.layeredPublisherDetails?.let {
            PublisherNotes(it, original, "reader.sourceSheet.arabicNotes")
        }
        translation?.layeredPublisherDetails?.let {
            PublisherNotes(it, translated, "reader.sourceSheet.translationNotes")
        }
    }
}

private fun repeatsPublisherGrade(hadith: ReaderHadith): Boolean {
    val edition = hadith.layeredArabicEdition ?: return false
    val details = hadith.layeredPublisherDetails ?: return false
    val citation = details.sourceUrl ?: return false
    if (hadith.provider != "layered" || hadith.canonicalId.isEmpty() ||
        edition.publisher.isBlank() || details.gradeLabel.isBlank() ||
        !com.hadithly.app.core.offline.LayeredContent.isSourceUrl(citation)
    ) {
        return false
    }
    return hadith.layeredGrades.orEmpty().any {
        it.label == details.gradeLabel &&
            it.authority == edition.publisher &&
            it.sourceUrl == citation
    }
}

private fun publisherCitation(
    source: String?,
    reference: String?,
    gradeSources: List<String> = emptyList()
): String? = source?.takeIf {
    it != reference && it !in gradeSources &&
        com.hadithly.app.core.offline.LayeredContent.isSourceUrl(it)
}

private fun repeatsTranslationCredit(
    translation: ReaderTranslation,
    primary: LayeredReadingTranslation.Available?
): Boolean {
    val details = translation.layeredPublisherDetails ?: return false
    val citation = details.sourceUrl ?: return false
    if (primary == null || primary.text !== translation || translation.source != "official" ||
        citation != translation.sourceReferenceUrl || details.attribution.isBlank() ||
        !com.hadithly.app.core.offline.LayeredContent.isSourceUrl(citation)
    ) {
        return false
    }
    val publisher = primary.option.publisher
    return publisher.isNotBlank() && publisher != details.attribution &&
        translation.sourceLabel == "$publisher · ${details.attribution}"
}

private fun isEditionArchive(url: String): Boolean =
    com.hadithly.app.core.offline.LayeredContent.isSourceUrl(url) &&
        java.net.URI(url).rawPath.endsWith(".zip", ignoreCase = true)

@Composable
private fun EditionLink(edition: com.hadithly.app.core.offline.LayeredEdition) {
    LayeredSourceCitation(
        edition.sourceUrl,
        "reader.sourceSheet.editionURL",
        "${nativeText("Source edition")}: ${edition.publisher}"
    )
}

@Composable
private fun LayeredSourceCitation(sourceUrl: String, tag: String, purpose: String) {
    val colors = LocalHadithlyColors.current
    if (com.hadithly.app.core.offline.LayeredContent.isSourceUrl(sourceUrl)) {
        val uriHandler = LocalUriHandler.current
        val uri = java.net.URI(sourceUrl)
        val file = uri.rawPath.substringAfterLast('/')
        val label = if (file.endsWith(".zip", ignoreCase = true)) {
            "${uri.host} · $file"
        } else {
            uri.host
        }
        Box(
            modifier = Modifier.testTag(tag)
                .semantics { contentDescription = "$purpose, $label" }
                .clickable(role = Role.Button) {
                    runCatching { uriHandler.openUri(sourceUrl) }
                }
                .heightIn(min = 48.dp),
            contentAlignment = Alignment.CenterStart
        ) {
            Text(label, style = ChromeType.caption, color = colors.interactive)
        }
    } else {
        Text(sourceUrl, style = ChromeType.caption, color = colors.textSecondary)
    }
}

@Composable
private fun PublisherCredit(
    details: com.hadithly.app.core.offline.LayeredPublisherDetails,
    omitGrade: Boolean = false,
    omitAttribution: Boolean = false
) {
    val colors = LocalHadithlyColors.current
    Column(
        verticalArrangement = Arrangement.spacedBy(Spacing.xs),
        modifier = Modifier.testTag("reader.publisherDetails")
    ) {
        if (!omitGrade && details.gradeLabel.isNotBlank()) {
            Text(details.gradeLabel, style = ChromeType.label, color = colors.textPrimary)
        }
        if (!omitAttribution && details.attribution.isNotBlank()) {
            Text(details.attribution, style = ChromeType.label, color = colors.textPrimary)
        }
    }
}

@Composable
private fun PublisherReference(
    details: com.hadithly.app.core.offline.LayeredPublisherDetails?,
    scope: String,
    printedReference: String? = null
) {
    val lines = listOfNotNull(details?.title, details?.reference, printedReference)
        .filter(String::isNotBlank).distinct()
    if (lines.isEmpty()) return
    val colors = LocalHadithlyColors.current
    Column(verticalArrangement = Arrangement.spacedBy(Spacing.sm)) {
        Text(scope, style = ChromeType.section, color = colors.textPrimary)
        lines.forEach { Text(it, style = ChromeType.label, color = colors.textPrimary) }
    }
}

@Composable
private fun PublisherNotes(
    details: com.hadithly.app.core.offline.LayeredPublisherDetails,
    scope: String,
    tag: String
) {
    val notes = remember(details) {
        details.copy(gradeLabel = "", attribution = "", reference = null).sourceLines
    }
    if (notes.isEmpty()) return
    val colors = LocalHadithlyColors.current
    SourceDisclosure(scope, tag, details, showAction = true) {
        notes.forEach { Text(it, style = ChromeType.label, color = colors.textPrimary) }
    }
}

@Composable
private fun SourceDisclosure(
    label: String,
    tag: String,
    identity: Any,
    showAction: Boolean = false,
    content: @Composable () -> Unit
) {
    val colors = LocalHadithlyColors.current
    var expanded by rememberSaveable(identity, tag) { mutableStateOf(false) }
    val state = if (expanded) nativeText("Expanded") else nativeText("Collapsed")
    val action = if (expanded) nativeText("Show less") else nativeText("Read more")
    Row(
        modifier = Modifier.fillMaxWidth()
            .testTag(tag)
            .clickable(role = Role.Button) { expanded = !expanded }
            .semantics { stateDescription = state }
            .heightIn(min = 48.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(Spacing.sm)
    ) {
        Text(
            if (showAction) "$action: $label" else label,
            style = ChromeType.label,
            color = colors.interactive,
            modifier = Modifier.weight(1f)
        )
        Icon(
            if (expanded) Icons.Default.ExpandLess else Icons.Default.ExpandMore,
            contentDescription = null,
            tint = colors.interactive
        )
    }
    if (expanded) content()
}

private data class ReaderEvidenceSelection(
    val hadith: ReaderHadith,
    val initialContent: String,
    val legacyTranslation: ReaderTranslation? = null,
    val correction: CuratedCorrectionTarget? = null
)

/** One hadith context action, shared by the DropdownMenu and TalkBack custom actions. */
internal data class HadithMenuAction(
    val testTag: String,
    val label: String,
    val secondary: Boolean = false,
    val onInvoke: () -> Unit,
)

/**
 * Builds the seven per-hadith actions (R5 set, kept in R6A) from saved state
 * and callbacks. One code path feeds both the long-press DropdownMenu and
 * the TalkBack custom actions. Report targets the translation shown in the reader.
 */
internal fun hadithMenuActions(
    isBookmarked: Boolean,
    isFavorite: Boolean,
    hasNote: Boolean,
    loadedTranslation: ReaderTranslation?,
    onToggleBookmark: () -> Unit,
    onToggleFavorite: () -> Unit,
    onEditNote: () -> Unit,
    onCopy: () -> Unit,
    onShare: (() -> Unit)?,
    onReport: (ReaderTranslation) -> Unit,
    onSuggest: ((ReaderTranslation?) -> Unit)?,
    onReportShared: (() -> Unit)? = null,
    onSuggestShared: (() -> Unit)? = null,
    onPlay: (() -> Unit)? = null,
    onReportSupport: (() -> Unit)? = null
): List<HadithMenuAction> = buildList {
    add(
        HadithMenuAction(
            testTag = "reader.bookmark",
            label = if (isBookmarked) "Remove bookmark" else "Bookmark"
        ) { onToggleBookmark() }
    )
    add(
        HadithMenuAction(
            testTag = "reader.favorite",
            label = if (isFavorite) "Remove from favorites" else "Add to favorites"
        ) { onToggleFavorite() }
    )
    add(
        HadithMenuAction(
            testTag = "reader.note",
            label = if (hasNote) "Edit note" else "Add note"
        ) { onEditNote() }
    )
    if (onPlay != null) {
        add(HadithMenuAction("reader.speech", "Play", onInvoke = onPlay))
    }
    add(HadithMenuAction(testTag = "reader.copy", label = "Copy") { onCopy() })
    if (onShare !=
        null
    ) {
        add(HadithMenuAction(testTag = "reader.share", label = "Share", onInvoke = onShare))
    }
    // Unified support is the primary report; keep the old moderation route when support is unavailable.
    val report = onReportSupport ?: onReportShared ?: loadedTranslation?.let { { onReport(it) } }
    if (report != null) {
        add(
            HadithMenuAction(
                testTag = "reader.reportTranslation",
                label = "Report translation",
                secondary = true,
                onInvoke = report
            )
        )
    }
    val suggest = onSuggestShared ?: onSuggest?.let { { it(loadedTranslation) } }
    if (suggest != null) {
        add(
            HadithMenuAction(
                testTag = "reader.suggestTranslation",
                label = "Suggest translation",
                secondary = true,
                onInvoke = suggest
            )
        )
    }
}

@Composable
internal fun localizedHadithMenuActions(actions: List<HadithMenuAction>): List<HadithMenuAction> = actions.map { action ->
    val key = when (action.label) {
        "Bookmark" -> "Add bookmark"
        "Remove from favorites" -> "Remove favorite"
        "Suggest translation" -> "Suggest a translation"
        else -> action.label
    }
    val label = if (key == "Play") stringResource(R.string.speech_play) else nativeText(key)
    action.copy(label = label)
}

/**
 * The TalkBack custom actions for one hadith block: the same seven actions
 * as the long-press menu, label for label, as the screen-reader equivalent
 * of the deleted overflow button.
 */
internal fun customActionsFor(actions: List<HadithMenuAction>): List<CustomAccessibilityAction> =
    actions.map { action ->
        CustomAccessibilityAction(action.label) {
            action.onInvoke()
            true
        }
    }

/**
 * The native per-hadith context menu (R5, kept in R6A). Opened by long-press
 * only since R6A deleted the overflow button; no playback, Siri,
 * transcription, search, or reciter items.
 */
@Composable
internal fun HadithContextMenu(
    referenceDisplay: String,
    actions: List<HadithMenuAction>,
    expanded: Boolean,
    onDismiss: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    DropdownMenu(
        expanded = expanded,
        onDismissRequest = onDismiss,
        containerColor = colors.surface
    ) {
        Text(
            text = referenceDisplay,
            style = ChromeType.caption,
            fontWeight = FontWeight.SemiBold,
            color = colors.textSecondary,
            modifier = Modifier.padding(horizontal = Spacing.lg, vertical = Spacing.sm)
        )
        val (primary, secondary) = actions.partition { !it.secondary }
        for (action in primary) {
            DropdownMenuItem(
                text = { Text(action.label, style = ChromeType.body, color = colors.textPrimary) },
                onClick = {
                    onDismiss()
                    action.onInvoke()
                },
                modifier = Modifier.testTag(action.testTag)
            )
        }
        if (secondary.isNotEmpty()) {
            HorizontalDivider(color = colors.divider)
            for (action in secondary) {
                DropdownMenuItem(
                    text = {
                        Text(action.label, style = ChromeType.body, color = colors.textPrimary)
                    },
                    onClick = {
                        onDismiss()
                        action.onInvoke()
                    },
                    modifier = Modifier.testTag(action.testTag)
                )
            }
        }
    }
}

private fun publishedAvailabilityLabel(block: LayeredReadingTranslation?): String = when (block) {
    is LayeredReadingTranslation.Available -> error("Available text is rendered separately")
    is LayeredReadingTranslation.MissingText ->
        "The selected source has no translation for this passage."
    LayeredReadingTranslation.NoEligibleSource -> "No verified translation in this language."
    LayeredReadingTranslation.NotDownloaded -> "Translation not downloaded."
    LayeredReadingTranslation.Offline -> "Offline. Connect to check for this translation."
    LayeredReadingTranslation.AccessUnavailable -> "Translation access expired or was withdrawn."
    LayeredReadingTranslation.TransportFailure -> "Couldn’t load this translation."
    LayeredReadingTranslation.UnverifiedMapping ->
        "This translation isn’t verified for this edition."
    null -> "Loading…"
}

@Composable
internal fun TranslationSection(
    hadith: ReaderHadith,
    translationState: TranslationUiState?,
    language: String,
    onRetry: () -> Unit,
    onShowPaywall: () -> Unit,
    allowance: com.hadithly.app.core.data.TranslationAllowance? = null,
    fontSize: Float = 16f,
    font: com.hadithly.app.core.preferences.TranslationFont = com.hadithly.app.core.preferences.TranslationFont.SYSTEM,
    bold: Boolean = false,
    spacing: Int = 0,
    margin: Int = 0,
    tracking: Int = 0,
    wordSpacing: Int = 0,
    justified: Boolean = false,
    curatedTranslation: CuratedTranslationState? = null,
    curatedGeneration: CuratedGenerationStatus? = null,
    startingCuratedGeneration: Boolean = false,
    onCancelCuratedGeneration: () -> Unit = {},
    publishedPassage: LayeredPublishedPassage? = null,
    openedTranslation: LayeredAiStage.Complete? = null,
    onShowSource: (() -> Unit)? = null,
    publisherExplanationLocale: String? = null
) {
    val colors = LocalHadithlyColors.current
    if (hadith.provider == "layered") {
        @Composable
        fun RenderBlock(block: LayeredReadingTranslation?, locale: String, comparison: Boolean) {
            val value = block as? LayeredReadingTranslation.Available
            CompositionLocalProvider(
                LocalLayoutDirection provides
                    if (LocaleFallback.isRTL(locale)) LayoutDirection.Rtl else LayoutDirection.Ltr
            ) {
                Column {
                    if (value != null) {
                        TranslationText(
                            value.text.translation, fontSize = fontSize, font = font, bold = bold,
                            spacing = spacing, margin = margin, tracking = tracking,
                            wordSpacing = wordSpacing, justified = justified,
                            modifier = Modifier.testTag(
                                if (comparison) "reader.comparisonText" else "reader.publishedText"
                            )
                        )
                        if (!comparison && publisherExplanationLocale == locale) {
                            value.publisherExplanation(
                                locale,
                                System.currentTimeMillis()
                            )?.let { note ->
                                Box(
                                    modifier = Modifier.fillMaxWidth()
                                        .padding(
                                            start = margin.dp,
                                            top = Spacing.md,
                                            end = margin.dp
                                        )
                                        .testTag("reader.publisherExplanation")
                                        .background(colors.surface, ChromeShapes.panel)
                                        .padding(Spacing.md)
                                ) {
                                    TranslationText(
                                        note, fontSize = fontSize, font = font,
                                        spacing = spacing, tracking = tracking,
                                        wordSpacing = wordSpacing, justified = justified,
                                        modifier = Modifier.testTag(
                                            "reader.publisherExplanation.text"
                                        ),
                                        color = colors.textSecondary
                                    )
                                }
                            }
                        }
                        if (comparison) {
                            Text(
                                value.text.sourceLabel,
                                style = MaterialTheme.typography.labelSmall,
                                color = colors.textSecondary,
                                modifier = Modifier.testTag("reader.comparisonPublisher")
                            )
                            val reference =
                                value.text.layeredPublisherDetails?.reference?.takeIf(
                                    String::isNotBlank
                                )
                                    ?: value.text.layeredOriginalReference
                            reference?.let {
                                Text(
                                    it,
                                    style = MaterialTheme.typography.labelSmall,
                                    color = colors.textSecondary
                                )
                            }
                        }
                    } else if (!comparison && openedTranslation != null) {
                        TranslationText(
                            openedTranslation.text, fontSize = fontSize, font = font, bold = bold,
                            spacing = spacing, margin = margin, tracking = tracking,
                            wordSpacing = wordSpacing, justified = justified
                        )
                        Text(
                            when (openedTranslation.shared?.kind) {
                                "community" -> nativeText("Community")
                                "gemini_ai" -> stringResource(R.string.reader_ai_brand)
                                else -> stringResource(R.string.reader_ai_brand) + " · " +
                                    stringResource(R.string.reader_ai_private)
                            },
                            style = MaterialTheme.typography.labelSmall,
                            color = colors.textSecondary,
                            modifier = Modifier.testTag("reader.openedTranslationSource")
                        )
                    } else {
                        Text(
                            nativeText(publishedAvailabilityLabel(block)),
                            color = colors.textSecondary,
                            modifier = Modifier.testTag("reader.publishedAvailability")
                        )
                    }
                }
            }
        }
        Column(verticalArrangement = Arrangement.spacedBy(Spacing.md)) {
            if (publishedPassage?.selectedBySearch == true) {
                Text(
                    nativeText("Matched in search"),
                    style = MaterialTheme.typography.labelMedium,
                    color = colors.textSecondary,
                    modifier = Modifier.testTag("reader.matchedTranslation")
                )
            } else if (publishedPassage?.filledFromAlternative == true) {
                Text(
                    nativeText("From another verified edition"),
                    style = MaterialTheme.typography.labelMedium,
                    color = colors.textSecondary
                )
            }
            if (language != "ar") {
                RenderBlock(publishedPassage?.primary, language, comparison = false)
            }
            val secondary = publishedPassage?.comparison
            val secondaryLocale = publishedPassage?.comparisonLocale
            if (secondary != null && secondaryLocale != null) {
                var expanded by rememberSaveable(hadith.canonicalId, secondaryLocale) {
                    mutableStateOf(true)
                }
                TextButton(
                    onClick = { expanded = !expanded },
                    modifier = Modifier.testTag("reader.comparison.toggle").semantics {
                        stateDescription = if (expanded) "Expanded" else "Collapsed"
                    }
                ) {
                    Text(nativeText("Comparison"))
                }
                if (expanded) RenderBlock(secondary, secondaryLocale, comparison = true)
            }
        }
        return
    }
    hadith.sourceEditions?.let { editions ->
        val edition = editions[language]?.firstOrNull()
        val shared = curatedTranslation?.translation?.takeIf {
            it.locale == language && it.validUntil > System.currentTimeMillis()
        }
        val expiry = curatedGeneration?.result?.expiresAt
        var now by remember(expiry) { mutableStateOf(System.currentTimeMillis()) }
        LaunchedEffect(expiry) {
            if (expiry != null && expiry > now) {
                delay((expiry - now).toLong().coerceAtLeast(1))
                now = System.currentTimeMillis()
            }
        }
        val draft =
            curatedGeneration?.result?.takeIf {
                curatedTranslation?.generationAvailable == true && it.expiresAt > now
            }
        val text = edition?.text ?: shared?.content ?: draft?.content
        if (text != null) {
            Column {
                TranslationText(
                    text = text,
                    fontSize = fontSize,
                    font = font,
                    bold = bold,
                    spacing = spacing,
                    margin = margin,
                    tracking = tracking,
                    wordSpacing = wordSpacing,
                    justified = justified
                )
                Text(
                    if (edition?.text != null) {
                        edition.source.label
                    } else if (shared?.kind == "community") {
                        nativeText("Community")
                    } else {
                        stringResource(R.string.reader_ai_brand)
                    },
                    style = MaterialTheme.typography.labelSmall,
                    color = colors.textSecondary,
                    modifier = Modifier.testTag(
                        if (edition?.text !=
                            null
                        ) {
                            "reader.publisherEdition"
                        } else if (shared != null) {
                            "reader.sharedTranslationSource"
                        } else {
                            "reader.privateTranslationSource"
                        }
                    )
                )
                val citation = draft?.comparison?.sourceUrl?.takeIf { it.startsWith("https://") }
                if (edition?.text == null && shared == null && citation != null) {
                    val uriHandler = LocalUriHandler.current
                    TranslationAction("Sources", "reader.privateTranslationCitation") {
                        runCatching { uriHandler.openUri(citation) }
                    }
                }
            }
            return
        }
        val eligible = curatedTranslation?.generationAvailable == true
        if (language == "ar") return
        if (!eligible || translationState !is TranslationUiState.Failed) {
            val status = when (curatedTranslation?.state) {
                "checking" -> "Loading…"
                "offline" -> "Offline"
                "unavailable", "publisher", "shared" -> "Translation temporarily unavailable"
                else -> "No translation yet"
            }
            val phase = curatedGeneration?.phase
            val active =
                eligible &&
                    (
                        startingCuratedGeneration ||
                            phase in setOf("queued", "verifying_source", "generating")
                        )
            Column {
                val label =
                    when {
                        active && phase == "generating" -> "Translating"
                        active && phase == "verifying_source" -> "Verifying source"
                        active -> "Loading…"
                        eligible && phase == "failed" -> "Translation temporarily unavailable"
                        else -> status
                    }
                Text(nativeText(label), color = colors.textSecondary)
                if (active && phase != null) {
                    TranslationAction(
                        "Cancel",
                        "reader.cancelPrivateTranslation",
                        onClick = onCancelCuratedGeneration
                    )
                } else if (eligible && !active) {
                    TranslationAction("Translate", "reader.generateTranslation", onClick = onRetry)
                }
            }
            return
        }
    }
    val stored = (translationState as? TranslationUiState.Loaded)?.translation
    if (hadith.sourceEditions == null && stored?.source != "official" && language == "en" &&
        !hadith.englishText.isNullOrEmpty()
    ) {
        TranslationText(text = hadith.englishText, fontSize = fontSize, font = font, bold = bold, spacing = spacing, margin = margin, tracking = tracking, wordSpacing = wordSpacing, justified = justified)
        return
    }

    val loading = translationState == TranslationUiState.Loading
    var observedLoading by remember(hadith.internalId, language) { mutableStateOf(false) }
    val revealInk =
        remember(stored?.translationId, stored?.translation, hadith.internalId, language) {
            observedLoading &&
                stored?.cached == false
        }
    SideEffect { observedLoading = loading }
    val failure = (translationState as? TranslationUiState.Failed)?.failure
    val retryAt = if (failure ==
        TranslationFailure.QuotaExceeded
    ) {
        allowance?.retryAt
    } else {
        failure?.retryAt
    }
    var now by remember(retryAt) { mutableStateOf(System.currentTimeMillis()) }
    LaunchedEffect(retryAt) {
        if (retryAt != null && retryAt > now) {
            delay((retryAt - System.currentTimeMillis()).toLong().coerceAtLeast(0))
            now = System.currentTimeMillis()
        }
    }
    val waiting = retryAt != null && retryAt > now
    val uiLocale = LocalConfiguration.current.locales[0]
    val translatingLabel = stringResource(R.string.translating)
    val readyLabel = stringResource(R.string.translation_ready)
    val quotaLabel = nativeText("Translation allowance used")
    val missingLabel = nativeText("No translation yet")
    val temporaryLabel = nativeText("Translation temporarily unavailable")
    val failedLabel = nativeText("Translation couldn’t finish")
    val motionAllowed = rememberMotionAllowed()
    val uiDirection = if (LocalConfiguration.current.layoutDirection ==
        android.view.View.LAYOUT_DIRECTION_RTL
    ) {
        LayoutDirection.Rtl
    } else {
        LayoutDirection.Ltr
    }
    AnimatedContent(
        targetState = Triple(translationState, allowance, waiting),
        contentKey = { feedback ->
            if (feedback.first is TranslationUiState.Loaded) "ready" else feedback
        },
        transitionSpec = {
            (
                fadeIn(tween(if (motionAllowed) 220 else 0)) togetherWith
                    fadeOut(tween(if (motionAllowed) 180 else 0))
                )
                .using(
                    SizeTransform(clip = false) { _, _ ->
                        if (!motionAllowed ||
                            targetState.first is TranslationUiState.Loaded
                        ) {
                            snap()
                        } else {
                            tween(220)
                        }
                    }
                )
        },
        contentAlignment = Alignment.TopStart,
        label = "translation feedback"
    ) { (displayedState, allowance, waiting) ->
        val displayed = (displayedState as? TranslationUiState.Loaded)?.translation
        if (displayed != null) {
            Column {
                Box(
                    Modifier.fillMaxWidth().height(
                        1.dp
                    ).testTag("reader.translationAnnouncement").semantics {
                        liveRegion = LiveRegionMode.Polite
                        contentDescription = readyLabel
                    }
                )
                TranslationText(text = displayed.translation, fontSize = fontSize, inkReveal = revealInk, font = font, bold = bold, spacing = spacing, margin = margin, tracking = tracking, wordSpacing = wordSpacing, justified = justified)
                if (displayed.source == "gemini_ai") {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Text(
                            stringResource(R.string.reader_ai_brand),
                            style = MaterialTheme.typography.labelSmall,
                            color = colors.textSecondary
                        )
                        if (displayed.groundingUsed &&
                            displayed.citations.isNotEmpty() &&
                            onShowSource != null
                        ) {
                            androidx.compose.material3.TextButton(
                                onClick = onShowSource,
                                modifier = Modifier.testTag("reader.translationSources")
                            ) {
                                Text(nativeText("Sources"), color = colors.interactive)
                                Spacer(Modifier.width(Spacing.sm))
                                Text(
                                    displayed.citations.size.toString(),
                                    color = colors.interactive
                                )
                            }
                        }
                    }
                }
                if (displayed.glossaryNotes.isNotEmpty()) {
                    Spacer(Modifier.height(8.dp))
                    GlossaryNotes(displayed.glossaryNotes)
                }
            }
        } else {
            val failure = (displayedState as? TranslationUiState.Failed)?.failure
            val retryAt = if (failure ==
                TranslationFailure.QuotaExceeded
            ) {
                allowance?.retryAt
            } else {
                failure?.retryAt
            }
            val loading = displayedState == TranslationUiState.Loading
            val temporary =
                waiting ||
                    failure?.retryAt == null &&
                    (failure as? TranslationFailure.Failed)?.message?.let {
                        it.contains("AI_RATE_LIMITED") || it.contains("AI_GENERATION_BUSY")
                    } == true
            val title = when {
                loading -> translatingLabel
                failure == TranslationFailure.QuotaExceeded -> quotaLabel
                failure == TranslationFailure.RequiresSignIn || failure == null -> missingLabel
                temporary -> temporaryLabel
                else -> failedLabel
            }
            CompositionLocalProvider(LocalLayoutDirection provides uiDirection) {
                Column(
                    Modifier.fillMaxWidth().padding(
                        vertical = Spacing.lg
                    ).testTag("reader.translationStatus"),
                    verticalArrangement = Arrangement.spacedBy(Spacing.sm),
                    horizontalAlignment = Alignment.CenterHorizontally
                ) {
                    TranslationStatusHeading(
                        title = title,
                        loading = loading,
                        failure = failure,
                        temporary = temporary
                    )
                    when (failure) {
                        TranslationFailure.RequiresSignIn ->
                            Text(
                                nativeText("Sign in from Settings to translate this hadith."),
                                textAlign = TextAlign.Center,
                                style = MaterialTheme.typography.bodySmall,
                                color = colors.textSecondary
                            )
                        TranslationFailure.QuotaExceeded ->
                            Text(
                                nativeText("Existing translations are still available."),
                                textAlign = TextAlign.Center,
                                style = MaterialTheme.typography.bodySmall,
                                color = colors.textSecondary
                            )
                        else -> Unit
                    }
                    allowance?.let {
                        val numbers = java.text.NumberFormat.getIntegerInstance(uiLocale)
                        Text(
                            nativeText(
                                "%1$@ of %2$@ translations left",
                                numbers.format(it.remaining.toInt()),
                                numbers.format(it.limit.toInt())
                            ),
                            textAlign = TextAlign.Center,
                            style = MaterialTheme.typography.labelSmall,
                            color = colors.textSecondary,
                            modifier = Modifier.testTag("reader.translationAllowance")
                        )
                    }
                    if (waiting && retryAt != null) {
                        val date = java.text.DateFormat.getDateTimeInstance(
                            java.text.DateFormat.SHORT,
                            java.text.DateFormat.SHORT,
                            uiLocale
                        ).format(java.util.Date(retryAt.toLong()))
                        Text(
                            nativeText("Try again %@", date),
                            textAlign = TextAlign.Center,
                            style = MaterialTheme.typography.labelSmall,
                            color = colors.textSecondary,
                            modifier = Modifier.testTag("reader.translationRetryAt")
                        )
                    }
                    when {
                        displayedState == null -> TranslationAction(
                            "Translate",
                            "reader.generateTranslation",
                            onClick = onRetry
                        )
                        failure == TranslationFailure.QuotaExceeded -> {
                            if (!waiting &&
                                retryAt != null
                            ) {
                                TranslationAction(
                                    "Try again",
                                    "reader.retryTranslation",
                                    onClick = onRetry
                                )
                            } else if (allowance == null ||
                                allowance.limit == 5.0
                            ) {
                                TranslationAction(
                                    "See plans",
                                    "reader.quotaPaywall",
                                    onClick = onShowPaywall
                                )
                            } else if (retryAt ==
                                null
                            ) {
                                TranslationAction(
                                    "Try again",
                                    "reader.retryTranslation",
                                    onClick = onRetry
                                )
                            }
                        }
                        failure is TranslationFailure.Failed -> TranslationAction(
                            "Try again",
                            "reader.retryTranslation",
                            enabled = !waiting,
                            onClick = onRetry
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun TranslationStatusHeading(title: String, loading: Boolean, failure: com.hadithly.app.core.data.TranslationFailure?, temporary: Boolean) {
    val colors = LocalHadithlyColors.current
    Column(
        Modifier.fillMaxWidth().testTag("reader.translationAnnouncement").semantics(mergeDescendants = true) {
            liveRegion = LiveRegionMode.Polite
        },
        verticalArrangement = Arrangement.spacedBy(Spacing.sm),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        val symbol = when {
            loading -> Icons.Default.Translate
            failure == TranslationFailure.QuotaExceeded -> Icons.Default.HourglassEmpty
            failure == TranslationFailure.RequiresSignIn -> Icons.Default.PersonOutline
            failure == null -> Icons.Default.ChatBubbleOutline
            temporary -> Icons.Default.Schedule
            else -> Icons.Default.ErrorOutline
        }
        Icon(symbol, contentDescription = null, tint = colors.textSecondary, modifier = Modifier.size(24.dp))
        val shimmer = if (loading && rememberMotionAllowed()) {
            rememberInfiniteTransition(label = "translating shimmer").animateFloat(
                initialValue = -0.3f,
                targetValue = 1.3f,
                animationSpec = infiniteRepeatable(tween(2400, easing = LinearEasing), RepeatMode.Restart),
                label = "text highlight",
            )
        } else null
        Text(
            title,
            modifier = Modifier
                .then(if (loading) Modifier.testTag("reader.translationLoading") else Modifier)
                .graphicsLayer { compositingStrategy = androidx.compose.ui.graphics.CompositingStrategy.Offscreen }
                .drawWithContent {
                    drawContent()
                    if (shimmer != null) {
                        val center = size.width * shimmer.value
                        drawRect(
                            brush = Brush.linearGradient(
                                colors = listOf(Color.Transparent, colors.textPrimary.copy(alpha = 0.6f), Color.Transparent),
                                start = Offset(center - size.width * 0.3f, 0f),
                                end = Offset(center + size.width * 0.3f, 0f),
                            ),
                            blendMode = androidx.compose.ui.graphics.BlendMode.SrcAtop,
                        )
                    }
                },
            textAlign = TextAlign.Center,
            style = MaterialTheme.typography.titleSmall,
            color = if (loading) colors.textSecondary else colors.textPrimary,
        )
    }
}

@Composable
private fun TranslationAction(title: String, tag: String, enabled: Boolean = true, onClick: () -> Unit) {
    val colors = LocalHadithlyColors.current
    androidx.compose.material3.OutlinedButton(onClick = onClick, enabled = enabled, modifier = Modifier.heightIn(min = 48.dp).testTag(tag)) {
        Text(nativeText(title), color = if (enabled) colors.interactive else colors.textSecondary)
    }
}

@Composable
internal fun ReaderArabicText(
    text: String,
    fontSize: Float,
    font: com.hadithly.app.core.preferences.ArabicFont,
    spacing: Int = 0,
    margin: Int = 0,
    justified: Boolean = false,
    wordSpacing: Int = 0,
) {
    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
        val inherited = androidx.compose.material3.LocalTextStyle.current.letterSpacing
        val spacedText = remember(text, inherited, fontSize, wordSpacing) {
            com.hadithly.app.core.theme.readerWordSpacedText(text, inherited, fontSize, 0, wordSpacing)
        }
        Text(
            text = spacedText,
            fontSize = fontSize.sp,
            fontFamily = com.hadithly.app.core.theme.ArabicTypefaces.forFont(font),
            fontWeight = FontWeight.Normal,
            color = LocalHadithlyColors.current.textPrimary,
            lineHeight = com.hadithly.app.core.theme.ArabicTypefaces.readerLineHeight(
                fontSize,
                spacing
            ),
            textAlign = if (justified) TextAlign.Justify else TextAlign.Start,
            modifier = Modifier.fillMaxWidth().padding(horizontal = margin.dp).testTag("reader.arabic"),
        )
    }
}

@Composable
internal fun TranslationText(
    text: String,
    fontSize: Float,
    inkReveal: Boolean = false,
    font: com.hadithly.app.core.preferences.TranslationFont = com.hadithly.app.core.preferences.TranslationFont.SYSTEM,
    bold: Boolean = false,
    spacing: Int = 0,
    margin: Int = 0,
    tracking: Int = 0,
    wordSpacing: Int = 0,
    justified: Boolean = false,
    modifier: Modifier = Modifier,
    color: Color = LocalHadithlyColors.current.textPrimary.copy(alpha = 0.92f)
) {
    val inherited = androidx.compose.material3.LocalTextStyle.current.letterSpacing
    val spacedText = remember(text, inherited, fontSize, tracking, wordSpacing) {
        com.hadithly.app.core.theme.readerWordSpacedText(
            text,
            inherited,
            fontSize,
            tracking,
            wordSpacing
        )
    }
    Column(
        modifier = Modifier.padding(horizontal = margin.dp),
        verticalArrangement = Arrangement.spacedBy(Spacing.md)
    ) {
        val ink = if (inkReveal) rememberTranslationInk(text) else null
        Text(
            text = spacedText,
            modifier = modifier.then(ink?.modifier ?: Modifier),
            fontSize = fontSize.sp,
            fontFamily = com.hadithly.app.core.theme.TranslationTypefaces.forFont(font),
            fontWeight = if (bold) FontWeight.Bold else null,
            lineHeight = (fontSize + 7f * (1f + spacing / 100f)).sp,
            letterSpacing = com.hadithly.app.core.theme.translationLetterSpacing(
                androidx.compose.material3.LocalTextStyle.current.letterSpacing,
                fontSize,
                tracking
            ),
            textAlign = if (justified) TextAlign.Justify else TextAlign.Start,
            color = color,
            onTextLayout = { ink?.onTextLayout?.invoke(it) }
        )
    }
}

@Composable
private fun GlossaryNotes(notes: List<String>) {
    val colors = LocalHadithlyColors.current
    Column(verticalArrangement = Arrangement.spacedBy(Spacing.xs)) {
        for (note in notes) {
            Text("· $note", style = ChromeType.caption, color = colors.textSecondary)
        }
    }
}

// Contents sheet

/**
 * Dark Sajda card aesthetic shared by the reader sheets (contents,
 * settings, search results, bookmarks and notes): near-black canvas cards
 * with a quiet title, a secondary subtitle, and a trailing count or
 * chevron. No Quran-only modes or tabs.
 */
@Composable
internal fun SajdaCardRow(
    title: String,
    subtitle: String?,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    trailingCount: String? = null,
    showChevron: Boolean = true,
    selected: Boolean = false,
    testTag: String? = null
) {
    val colors = LocalHadithlyColors.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = modifier
            .fillMaxWidth()
            .background(
                if (selected) colors.interactiveSoft else colors.surface,
                ChromeShapes.panel
            )
            .clickable(onClick = onClick)
            .padding(horizontal = 18.dp, vertical = Spacing.lg)
            .then(if (testTag != null) Modifier.testTag(testTag) else Modifier)
    ) {
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = title,
                style = ChromeType.body,
                fontWeight = FontWeight.Medium,
                color = colors.textPrimary
            )
            if (!subtitle.isNullOrEmpty()) {
                Text(
                    text = subtitle,
                    style = ChromeType.caption,
                    color = colors.textSecondary,
                    modifier = Modifier.padding(top = 2.dp)
                )
            }
        }
        if (trailingCount != null) {
            Text(
                text = trailingCount,
                style = ChromeType.label,
                color = colors.textSecondary
            )
            Spacer(modifier = Modifier.width(8.dp))
        }
        if (showChevron) {
            Icon(
                imageVector = Icons.AutoMirrored.Filled.NavigateNext,
                contentDescription = null,
                tint = colors.textSecondary,
                modifier = Modifier.size(18.dp)
            )
        }
    }
}

@Composable
internal fun ReaderSheetHeader(
    title: String,
    onDismiss: (() -> Unit)? = null,
    closeTag: String = "reader.sheet.close",
    subtitle: String? = null,
    onEdit: (() -> Unit)? = null
) {
    val colors = LocalHadithlyColors.current
    val enlargedText = LocalDensity.current.fontScale >= 1.3f
    val heading: @Composable (Modifier) -> Unit = { modifier ->
        Text(
            nativeText(title),
            style = ChromeType.section,
            textAlign = TextAlign.Center,
            color = colors.textPrimary,
            modifier = modifier.testTag("reader.sheet.title")
        )
    }
    Column(Modifier.fillMaxWidth()) {
        BoxWithConstraints(Modifier.fillMaxWidth()) {
            val stacked = enlargedText || maxWidth < 290.dp
            val actionWidth = if (stacked) maxWidth / 2 else 76.dp
            Column {
                if (stacked) heading(Modifier.fillMaxWidth().padding(vertical = Spacing.xs))
                Row(
                    Modifier.fillMaxWidth().heightIn(min = 48.dp),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    Box(Modifier.width(actionWidth), contentAlignment = Alignment.CenterStart) {
                        if (onEdit != null) ReaderSheetAction("EDIT", "reader.saved.edit", onEdit)
                    }
                    if (!stacked) heading(Modifier.weight(1f))
                    Box(Modifier.width(actionWidth), contentAlignment = Alignment.CenterEnd) {
                        if (onDismiss != null) ReaderSheetAction("Done", closeTag, onDismiss)
                    }
                }
            }
        }
        if (!subtitle.isNullOrBlank()) {
            Text(
                subtitle,
                style = ChromeType.caption,
                color = colors.textSecondary,
                modifier = Modifier.padding(vertical = Spacing.sm)
            )
        }
    }
}

@Composable
private fun ReaderSheetAction(label: String, tag: String, onClick: () -> Unit) {
    val colors = LocalHadithlyColors.current
    val hapticView = LocalView.current
    TextButton(
        onClick = {
            ReaderHaptics.perform(hapticView, ReaderHapticKind.MENU_ITEM)
            onClick()
        },
        modifier = Modifier.heightIn(min = 48.dp).testTag(tag),
        contentPadding = androidx.compose.foundation.layout.PaddingValues(horizontal = 2.dp)
    ) {
        Text(
            nativeText(label),
            style = ChromeType.label,
            color = colors.textPrimary,
            textAlign = TextAlign.Center,
            modifier = Modifier.wadiGlass(ChromeShapes.pill, translucentFallback = true)
                .padding(horizontal = Spacing.sm, vertical = Spacing.xs)
        )
    }
}

private fun fawazWrapperTitle(source: ReaderHadith?, volumes: List<OutlineVolume>): String? {
    val edition = source?.layeredArabicEdition ?: return null
    val volume = volumes.singleOrNull() ?: return null
    val origin = "https://github.com/fawazahmed0/hadith-api/blob/${edition.revision}"
    val wrapper = source.provider == "layered" && source.volumeId == "edition" &&
        edition.publisher == "Fawaz Hadith API" && edition.editionId.startsWith("ara-") &&
        source.collectionSlug == "fawaz-${edition.editionId}" && edition.revision.isNotEmpty() &&
        edition.sourceUrl == "$origin/editions/${edition.editionId}.min.json" &&
        volume.volumeId == "edition" && volume.title == "Fawaz edition" &&
        volume.hadithCount > 0
    return source.collectionName.takeIf { wrapper && it.isNotBlank() }
}

@Composable
private fun volumeResources(locale: String): android.content.res.Resources {
    val context = LocalContext.current
    val configuration = LocalConfiguration.current
    return remember(context, configuration, locale) {
        val localized = android.content.res.Configuration(configuration).apply {
            setLocale(java.util.Locale.forLanguageTag(locale.replace('_', '-')))
        }
        context.createConfigurationContext(localized).resources
    }
}

private data class VolumeHeading(val title: String, val arabicTitle: String?)

private data class SourceSectionHeading(val label: String, val title: String?)

private fun sourceSectionHeading(
    volume: OutlineVolume,
    resources: android.content.res.Resources
): SourceSectionHeading? {
    val number = volume.sourceSectionNumber ?: return null
    val sectionLabel = resources.getString(R.string.reader_section_label)
    return SourceSectionHeading(
        resources.nativeText("Volume %lld", number),
        sourceSectionTitle(
            volume,
            listOf("Section", "Volume", "Book", sectionLabel, resources.nativeText("volume"))
        )
    )
}

private fun volumeHeading(
    volume: OutlineVolume,
    reading: android.content.res.Resources,
    arabic: android.content.res.Resources,
    arabicVisible: Boolean,
    arabicOnly: Boolean
): VolumeHeading {
    val name = volumeHeaderTitle(volume, arabicOnly)
    val number = ReaderViewModel.volumeTitleNumber(name)
    val title = number?.let { reading.getString(R.string.reader_volume_title, it) } ?: name
    val original = if (number != null) {
        arabic.getString(R.string.reader_volume_title, number)
    } else {
        volume.chapters.firstOrNull()?.takeIf { it.title.trim() == name }?.arabicTitle
    }
    return VolumeHeading(title, visibleArabicChapterTitle(arabicVisible, title, original))
}

@Composable
internal fun ContentsSheet(
    volumes: List<com.hadithly.app.core.data.OutlineVolume>,
    selectedVolumeId: String?,
    collectionName: String = "",
    arabicVisible: Boolean,
    onSelect: (String) -> Unit,
    onSelectChapter: (String, com.hadithly.app.core.data.OutlineChapter) -> Unit,
    onJumpToReference: (String) -> Boolean,
    onDismiss: () -> Unit,
    translation: LayeredTranslationOption? = null,
    loadTitles: (suspend (String, String) -> Map<String, String>)? = null,
    loadVolumeContents: (suspend (String) -> Unit)? = null,
    loadVolumeTitle: (suspend (String) -> Unit)? = null,
    onJumpToLayeredReference: (suspend (String) -> Boolean)? = null,
    source: ReaderHadith? = null,
    readingLocale: String = LocalConfiguration.current.locales[0].toLanguageTag()
) {
    val reading = volumeResources(readingLocale)
    val arabicResources = volumeResources("ar")
    val colors = LocalHadithlyColors.current
    val booksOnly = fawazWrapperTitle(source, volumes) != null
    val rowDirection = if (booksOnly) LocalLayoutDirection.current else LayoutDirection.Ltr
    var expandedVolumeId by remember(selectedVolumeId) { mutableStateOf(selectedVolumeId) }
    val locale = LocalConfiguration.current.locales[0]
    val numbers = remember(locale) { java.text.NumberFormat.getIntegerInstance(locale) }
    var jumpInput by remember { mutableStateOf("") }
    var jumpError by remember { mutableStateOf<String?>(null) }
    val titleDigest = translation?.takeIf {
        it.editionId == "sunnah-now-bukhari-en" && it.locale == "en"
    }?.manifestDigest
    var titles by remember(expandedVolumeId, titleDigest) {
        mutableStateOf(emptyMap<String, String>())
    }
    LaunchedEffect(expandedVolumeId, titleDigest) {
        val volume = expandedVolumeId ?: return@LaunchedEffect
        if (titleDigest != null && loadTitles != null) titles = loadTitles(volume, titleDigest)
    }
    LaunchedEffect(expandedVolumeId, loadVolumeContents != null) {
        expandedVolumeId?.let { loadVolumeContents?.invoke(it) }
    }

    val contentsScope = rememberCoroutineScope()
    fun submitJump() {
        val target = jumpInput.trim()
        if (onJumpToLayeredReference != null) {
            contentsScope.launch {
                if (onJumpToLayeredReference(target)) {
                    onDismiss()
                } else {
                    jumpError = "This number has no reviewed link. Choose a section in Contents."
                }
            }
        } else if (onJumpToReference(target)) {
            onDismiss()
        } else {
            jumpError = "Enter a hadith number like 57 or 4.5."
        }
    }

    LazyColumn(
        contentPadding = androidx.compose.foundation.layout.PaddingValues(
            start = 20.dp,
            end = 20.dp,
            top = 8.dp,
            bottom = 24.dp
        ),
        modifier = Modifier.testTag("reader.contents.sheet")
    ) {
        item { ReaderSheetHeader("Contents", onDismiss, "reader.contents.close", collectionName) }
        item(key = "contents-jump") {
            val shape = ChromeShapes.panel
            val jumpFieldLabel = nativeText("Jump to hadith number")
            Column(modifier = Modifier.padding(top = Spacing.xs)) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    modifier = Modifier.fillMaxWidth().wadiGlass(shape)
                        .padding(end = Spacing.sm)
                ) {
                    androidx.compose.material3.TextField(
                        value = jumpInput,
                        onValueChange = {
                            jumpInput = it
                            jumpError = null
                        },
                        placeholder = {
                            Text(nativeText("Hadith number"), color = colors.textSecondary)
                        },
                        leadingIcon = {
                            Icon(
                                Icons.Filled.Search,
                                contentDescription = null,
                                tint = colors.textSecondary
                            )
                        },
                        shape = shape,
                        singleLine = true,
                        isError = jumpError != null,
                        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Go),
                        keyboardActions = KeyboardActions(onGo = { submitJump() }),
                        colors = androidx.compose.material3.TextFieldDefaults.colors(
                            focusedIndicatorColor = Color.Transparent,
                            unfocusedIndicatorColor = Color.Transparent,
                            focusedTextColor = colors.textPrimary,
                            unfocusedTextColor = colors.textPrimary,
                            cursorColor = colors.interactive,
                            focusedContainerColor = Color.Transparent,
                            unfocusedContainerColor = Color.Transparent,
                            errorContainerColor = Color.Transparent,
                            errorIndicatorColor = Color.Transparent
                        ),
                        modifier = Modifier
                            .weight(1f)
                            .testTag("reader.contents.jump")
                            .semantics { contentDescription = jumpFieldLabel }
                    )
                    TextButton(
                        onClick = { submitJump() },
                        enabled = jumpInput.isNotBlank(),
                        modifier = Modifier.testTag("reader.contents.go")
                    ) {
                        Text(
                            nativeText("Go"),
                            style = ChromeType.body,
                            fontWeight = FontWeight.SemiBold,
                            color = if (jumpInput.isNotBlank()) {
                                colors.interactive
                            } else {
                                colors.textSecondary
                            }
                        )
                    }
                }
                Text(
                    text = nativeText(jumpError ?: "Jump to a hadith number, e.g. 57."),
                    style = ChromeType.caption,
                    color = if (jumpError == null) colors.textSecondary else colors.destructive,
                    modifier = Modifier.padding(start = Spacing.md, top = Spacing.sm).semantics {
                        liveRegion =
                            LiveRegionMode.Polite
                    }
                )
            }
        }
        if (!booksOnly) {
            item(key = "contents-volumes-label") {
                Text(
                    nativeText("VOLUMES"),
                    style = ChromeType.caption,
                    fontWeight = FontWeight.SemiBold,
                    color = colors.textSecondary,
                    modifier = Modifier.padding(top = Spacing.lg, bottom = Spacing.xs)
                )
            }
        }
        volumes.forEach { volume ->
            val expanded = expandedVolumeId == volume.volumeId
            item(key = "volume:${volume.volumeId}", contentType = "volume") {
                LaunchedEffect(volume.volumeId, loadVolumeTitle != null) {
                    loadVolumeTitle?.invoke(volume.volumeId)
                }
                val selected = volume.volumeId == selectedVolumeId
                val hasChapters = loadVolumeContents != null || volume.chapters.isNotEmpty()
                val expansionState = nativeText(if (expanded) "Expanded" else "Collapsed")
                CompositionLocalProvider(LocalLayoutDirection provides rowDirection) {
                    Column(modifier = Modifier.fillMaxWidth().wadiGlass(ChromeShapes.control)) {
                        val titleWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium
                        val titleColor = if (selected) colors.interactive else colors.textPrimary
                        val background = if (selected) colors.interactiveSoft else Color.Transparent
                        val section = remember(volume, reading) {
                            sourceSectionHeading(volume, reading)
                        }
                        val heading = if (section ==
                            null
                        ) {
                            volumeHeading(
                                volume,
                                reading,
                                arabicResources,
                                arabicVisible,
                                readingLocale == "ar"
                            )
                        } else {
                            null
                        }
                        val title = when {
                            booksOnly -> stringResource(R.string.reader_contents_books)
                            section != null -> section.title?.let { "${section.label}: $it" }
                                ?: section.label
                            heading != null -> {
                                val number = volumeHeaderNumber(volume)?.takeIf { it > 0 }
                                val generic = ReaderViewModel.volumeTitleNumber(
                                    volumeHeaderTitle(volume)
                                )
                                if (generic != null ||
                                    number == null
                                ) {
                                    heading.title
                                } else {
                                    "${numbers.format(number)}. ${heading.title}"
                                }
                            }
                            else -> volume.displayTitle
                        }
                        ListItem(
                            headlineContent = {
                                Text(
                                    text = title,
                                    style = LocalTextStyle.current.merge(contentsLabelStyle),
                                    fontWeight = titleWeight,
                                    color = titleColor,
                                    maxLines = if (booksOnly) Int.MAX_VALUE else 2,
                                    overflow = TextOverflow.Ellipsis
                                )
                            },
                            supportingContent = heading?.arabicTitle?.takeUnless {
                                booksOnly
                            }?.let {
                                {
                                    Text(
                                        it,
                                        style = ChromeType.caption,
                                        color = colors.textSecondary
                                    )
                                }
                            },
                            trailingContent = {
                                Row(
                                    verticalAlignment = Alignment.CenterVertically,
                                    horizontalArrangement = Arrangement.spacedBy(Spacing.md)
                                ) {
                                    Text(
                                        numbers.format(volume.hadithCount.toInt()),
                                        color = colors.textSecondary
                                    )
                                    val icon = when {
                                        !hasChapters -> Icons.AutoMirrored.Filled.NavigateNext
                                        expanded -> Icons.Filled.ExpandLess
                                        else -> Icons.Filled.ExpandMore
                                    }
                                    Icon(
                                        icon,
                                        contentDescription = null,
                                        tint = colors.textSecondary
                                    )
                                }
                            },
                            colors = ListItemDefaults.colors(
                                containerColor = background
                            ),
                            modifier = Modifier.fillMaxWidth()
                                .testTag("reader.contents.volume.${volume.volumeId}")
                                .semantics {
                                    this.selected = selected
                                    if (hasChapters) stateDescription = expansionState
                                }
                                .clip(ChromeShapes.control)
                                .clickable(role = Role.Button) {
                                    if (hasChapters) {
                                        expandedVolumeId =
                                            if (expanded) null else volume.volumeId
                                    } else {
                                        onSelect(volume.volumeId)
                                    }
                                }
                        )
                        if (!booksOnly && expanded && hasChapters &&
                            (volume.hadithCount > 0 || loadVolumeContents == null)
                        ) {
                            ListItem(
                                headlineContent = {
                                    Text(
                                        nativeText("Start of volume"),
                                        color = colors.textSecondary
                                    )
                                },
                                leadingContent = {
                                    Icon(
                                        Icons.Filled.VerticalAlignTop,
                                        contentDescription = null,
                                        tint = colors.textSecondary
                                    )
                                },
                                colors = ListItemDefaults.colors(
                                    containerColor = Color.Transparent
                                ),
                                modifier = Modifier.fillMaxWidth()
                                    .padding(start = Spacing.lg)
                                    .testTag("reader.contents.volumeStart.${volume.volumeId}")
                                    .clickable(role = Role.Button) { onSelect(volume.volumeId) }
                            )
                        }
                    }
                }
                if (!expanded || volume.chapters.isEmpty()) {
                    HorizontalDivider(color = colors.divider.copy(alpha = 0.5f))
                }
            }
            if (expanded) {
                val bookRows = if (booksOnly) {
                    ReaderContentsBookNumber.rows(volume.chapters)
                } else {
                    emptyList()
                }
                val chapters = if (booksOnly) bookRows.map { it.chapter } else volume.chapters
                items(
                    count = chapters.size,
                    key = { index ->
                        val id = chapters[index].chapterId
                        if (id != null) {
                            "chapter:${volume.volumeId}:$id"
                        } else {
                            "chapter-index:${volume.volumeId}:$index"
                        }
                    },
                    contentType = { "chapter" }
                ) { index ->
                    val original = chapters[index]
                    val chapter = titles[original.chapterId]?.let {
                        original.copy(title = it, arabicTitle = original.title)
                    } ?: original
                    CompositionLocalProvider(LocalLayoutDirection provides rowDirection) {
                        val chapterIdentity =
                            chapter.chapterId.takeIf { chapter.isLayeredHeading }
                                ?: chapter.firstProviderHadithId
                        HorizontalDivider(
                            color = colors.divider.copy(alpha = 0.5f),
                            modifier = Modifier.padding(start = Spacing.lg)
                        )
                        val book = bookRows.getOrNull(index)
                        val displayTitle = chapterTitleForDisplay(chapter, readingLocale == "ar")
                        val localized = titles[original.chapterId]
                        val raw = book?.chapter?.let(ReaderContentsBookNumber::raw)
                        val actualArabic = chapter.arabicTitle?.takeIf { it.isNotBlank() }
                        val visibleTitle = when {
                            book?.untitled == true && localized == null ->
                                stringResource(R.string.reader_contents_untitled_passages)
                            raw != null && localized == null && actualArabic != null &&
                                ReaderContentsBookNumber.untitled(
                                    chapter.title,
                                    raw
                                ) -> actualArabic
                            else -> displayTitle
                        }
                        val numberedTitle = book?.number?.let {
                            "${numbers.format(it)}. $visibleTitle"
                        } ?: visibleTitle
                        val arabic = visibleArabicChapterTitle(
                            arabicVisible = arabicVisible,
                            title = visibleTitle,
                            arabicTitle = chapter.arabicTitle
                        )
                        ListItem(
                            headlineContent = {
                                Text(
                                    numberedTitle,
                                    style = LocalTextStyle.current.merge(contentsLabelStyle),
                                    color = colors.textPrimary,
                                    maxLines = if (booksOnly) Int.MAX_VALUE else 2,
                                    overflow = TextOverflow.Ellipsis
                                )
                            },
                            supportingContent = arabic?.let { title ->
                                {
                                    Text(
                                        title,
                                        style = ChromeType.caption.merge(contentsLabelStyle),
                                        color = colors.textSecondary,
                                        maxLines = 1,
                                        overflow = TextOverflow.Ellipsis
                                    )
                                }
                            },
                            trailingContent = {
                                Row(verticalAlignment = Alignment.CenterVertically) {
                                    Text(
                                        if (chapter.isLayeredHeading) {
                                            if (booksOnly) {
                                                numbers.format(chapter.hadithCount.toInt())
                                            } else {
                                                chapter.hadithCount.toInt().toString()
                                            }
                                        } else {
                                            chapter.firstProviderHadithId
                                        },
                                        color = colors.textSecondary
                                    )
                                    if (chapter.firstProviderHadithId.isNotEmpty()) {
                                        Icon(
                                            Icons.AutoMirrored.Filled.NavigateNext,
                                            null,
                                            tint = colors.textSecondary
                                        )
                                    }
                                }
                            },
                            colors = ListItemDefaults.colors(containerColor = Color.Transparent),
                            modifier = Modifier.fillMaxWidth()
                                .padding(
                                    start = if (chapter.isLayeredHeading &&
                                        !chapter.isBookHeading
                                    ) {
                                        32.dp
                                    } else {
                                        16.dp
                                    }
                                )
                                .clickable(
                                    enabled = chapter.firstProviderHadithId.isNotEmpty()
                                ) {
                                    onSelectChapter(volume.volumeId, chapter)
                                }
                                .testTag(
                                    "reader.contents.chapter.${volume.volumeId}.$chapterIdentity"
                                )
                        )
                    }
                    if (index == chapters.lastIndex) {
                        HorizontalDivider(color = colors.divider.copy(alpha = 0.5f))
                    }
                }
            }
        }
    }
}

private val contentsLabelStyle = TextStyle(textAlign = TextAlign.Left, textDirection = TextDirection.Content)

// Reader settings sheet

/** Reader controls shared with Reading & type in the Settings tab. */
@Composable
internal fun SettingsSheet(
    preferences: ReaderPreferences,
    language: String,
    onLanguage: (String) -> Unit,
    onArabicFontSize: (Float) -> Unit,
    onTheme: (com.hadithly.app.core.preferences.ReaderTheme) -> Unit,
    onArabicFont: (com.hadithly.app.core.preferences.ArabicFont) -> Unit,
    onVisibility: (arabic: Boolean?, translation: Boolean?) -> Boolean,
    onDismiss: () -> Unit = {},
    onTranslationFontSize: (Float) -> Unit,
    onTranslationFont: (com.hadithly.app.core.preferences.TranslationFont) -> Unit = {},
    onStepVisibleTextSize: (Boolean) -> Unit = {},
    onArabicType: (com.hadithly.app.core.preferences.ArabicFont, Float, Boolean, Int, Int, Boolean, Int) -> Unit = { font, size, _, _, _, _, _ -> onArabicFont(font); onArabicFontSize(size) },
    onTranslationType: (com.hadithly.app.core.preferences.TranslationFont, Float, Boolean, Int, Int, Int, Int, Boolean) -> Unit = { font, size, _, _, _, _, _, _ -> onTranslationFont(font); onTranslationFontSize(size) },
    onReaderPreset: (com.hadithly.app.core.preferences.ReaderPreset) -> Unit = { onTheme(it.legacyTheme) },
    onReaderAppearance: (com.hadithly.app.core.preferences.ReaderAppearance) -> Unit = {},
    modifier: Modifier = Modifier,
    publishedLocales: List<String>? = null,
    layeredTextSettings: LayeredTextSettings? = null,
    onExpand: () -> Unit = {}
) {
    val view = LocalView.current
    com.hadithly.app.features.settings.ReaderPreferenceContent(
        modifier = modifier,
        preferences = preferences.copy(translationLocale = language),
        prefix = "reader",
        onLanguage = onLanguage,
        publishedLocales = publishedLocales,
        layeredTextSettings = layeredTextSettings,
        onExpand = onExpand,
        onArabicFontSize = onArabicFontSize,
        onTranslationFontSize = onTranslationFontSize,
        onTranslationFont = onTranslationFont,
        onArabicType = onArabicType,
        onTranslationType = onTranslationType,
        onReaderPreset = onReaderPreset,
        onReaderAppearance = onReaderAppearance,
        onStepVisibleTextSize = onStepVisibleTextSize,
        onTheme = onTheme,
        onArabicFont = onArabicFont,
        onVisibility = { arabic, translation ->
            if (!onVisibility(arabic, translation)) ReaderHaptics.perform(view, ReaderHapticKind.REJECT_BOTH_HIDDEN)
        },
        onDismiss = onDismiss,
    )
}

// Citations sheet

@Composable
internal fun CitationsSheet(translation: ReaderTranslation) {
    Column(Modifier.verticalScroll(rememberScrollState()).padding(Spacing.xl)) {
        TranslationSourceDetails(translation)
    }
}

@Composable
internal fun TranslationSourceDetails(
    translation: ReaderTranslation,
    showsTranslation: Boolean = true
) {
    val colors = LocalHadithlyColors.current
    val uriHandler = LocalUriHandler.current
    Column(
        verticalArrangement = Arrangement.spacedBy(Spacing.md),
        modifier = Modifier
            .fillMaxWidth()
            .padding(vertical = Spacing.sm)
    ) {
        if (showsTranslation) {
            Text(
                text = translation.translation,
                style = ChromeType.body,
                color = colors.textPrimary
            )
        }
        translation.sourceReferenceUrl?.let { url ->
            TextButton(onClick = { uriHandler.openUri(url) }, enabled = isPublicSourceUrl(url)) {
                Text(
                    nativeText("Reference: %1\$s", url),
                    style = ChromeType.caption,
                    color = colors.interactive
                )
            }
        }
        if (translation.citations.isEmpty() && translation.source != "official") {
            Text(
                nativeText("No external sources were cited for this translation."),
                style = ChromeType.caption,
                color = colors.textSecondary
            )
        } else {
            for (citation in translation.citations) {
                TextButton(onClick = {
                    uriHandler.openUri(citation.url)
                }, enabled = isPublicSourceUrl(citation.url)) {
                    Column(Modifier.fillMaxWidth()) {
                        Text(
                            citation.title ?: citation.url,
                            style = ChromeType.label,
                            color = colors.textPrimary
                        )
                        citation.domain?.let {
                            Text(it, style = ChromeType.caption, color = colors.textSecondary)
                        }
                    }
                }
            }
        }
        val (description, tag) = when (translation.source) {
            "official" -> translation.sourceLabel to "translation.sources.official"
            "gemini_ai" -> nativeText(
                "This translation was generated by AI (%@). It is not an authoritative rendering; verify important meanings against a qualified source.",
                translation.aiModel?.takeIf { it.isNotBlank() } ?: nativeText("model unavailable")
            ) to "translation.sources.ai"
            else -> stringResource(R.string.e3_community_sources_message) to
                "translation.sources.community"
        }
        Text(
            description,
            style = ChromeType.caption,
            color = colors.textSecondary,
            modifier = Modifier.testTag(tag)
        )
    }
}

private fun isPublicSourceUrl(value: String): Boolean = runCatching {
    val uri = java.net.URI(value)
    uri.scheme.equals("https", ignoreCase = true) && !uri.host.isNullOrBlank() &&
        uri.rawUserInfo == null
}.getOrDefault(false)

// Note editor sheet

@Composable
internal fun NoteEditorSheet(
    initialContent: String?,
    initialScope: String,
    isScopeCurrent: (String?) -> Boolean,
    onSave: suspend (String) -> Boolean,
    onCancel: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    var content by remember { mutableStateOf(initialContent ?: "") }
    val editingScope = remember { initialScope }
    val saveScope = rememberCoroutineScope()
    var saving by remember { mutableStateOf(false) }
    var failed by remember { mutableStateOf(false) }
    LaunchedEffect(initialScope) { if (initialScope != editingScope) onCancel() }

    Column(
        verticalArrangement = Arrangement.spacedBy(Spacing.md),
        modifier = Modifier
            .fillMaxWidth()
            .padding(Spacing.xl)
    ) {
        Text(
            nativeText("Note"),
            style = ChromeType.title,
            fontWeight = FontWeight.Bold,
            color = colors.textPrimary
        )
        androidx.compose.material3.OutlinedTextField(
            value = content,
            onValueChange = { content = it },
            placeholder = {
                Text(nativeText("Write a private note…"), color = colors.textSecondary)
            },
            colors = androidx.compose.material3.OutlinedTextFieldDefaults.colors(
                focusedBorderColor = colors.interactive,
                unfocusedBorderColor = colors.surfaceElevated,
                focusedTextColor = colors.textPrimary,
                unfocusedTextColor = colors.textPrimary,
                cursorColor = colors.interactive,
                focusedContainerColor = colors.surfaceElevated,
                unfocusedContainerColor = colors.surfaceElevated
            ),
            modifier = Modifier
                .fillMaxWidth()
                .height(160.dp)
        )
        if (failed) Text(nativeText("Try again"), color = colors.destructive)
        Row(horizontalArrangement = Arrangement.spacedBy(Spacing.md)) {
            TextButton(enabled = !saving, onClick = onCancel) {
                Text(nativeText("Cancel"), color = colors.textSecondary)
            }
            TextButton(
                onClick = {
                    val trimmed = content.trim()
                    if (!isScopeCurrent(editingScope)) {
                        onCancel()
                        return@TextButton
                    }
                    if (trimmed.isNotEmpty() && !saving) {
                        saveScope.launch {
                            saving = true
                            try {
                                failed = !onSave(trimmed)
                            } finally {
                                saving = false
                            }
                        }
                    }
                },
                enabled = !saving && content.isNotBlank()
            ) { Text(nativeText("Save"), color = colors.interactive, fontWeight = FontWeight.Bold) }
        }
    }
}

// Bookmark placement sheet (item 8)

@Composable
internal fun BookmarkPlacementSheet(
    targets: BookmarkPlacementTargets,
    isBookmarked: (ReaderHadith) -> Boolean,
    onChoose: (ReaderHadith) -> Unit,
    onDismiss: () -> Unit,
) {
    val colors = LocalHadithlyColors.current
    // Round 7: centered dialog card content (the caller presents it in a
    // Dialog with a dimmed scrim) — wraps its content, never full-height.
    // Round 8: the rows come from bookmarkDialogRows, which always returns
    // exactly [pageStart, positioned, cancel] — every row renders with its
    // test tag, so a Cancel-only card plus ghosted layers cannot happen.
    // Single presentation: the caller closes the reader menu before showing
    // this one Dialog (single scrim, tap-outside cancels).
    val pageStartRow: BookmarkDialogRow
    val positionedRow: BookmarkDialogRow
    val cancelRow: BookmarkDialogRow
    bookmarkDialogRows(targets, isBookmarked).also {
        pageStartRow = it[0]
        positionedRow = it[1]
        cancelRow = it[2]
    }
    AlertDialog(
        onDismissRequest = onDismiss,
        containerColor = rememberReaderSheetSurface(),
        titleContentColor = colors.textPrimary,
        textContentColor = colors.textSecondary,
        title = { Text(nativeText("Add bookmark")) },
        text = {
            Column(Modifier.testTag("reader.bookmarkSheet")) {
                PlacementRow(pageStartRow.title, if (pageStartRow.target == null) nativeText("This page") else pageStartRow.subtitle, pageStartRow.enabled, pageStartRow.bookmarked, pageStartRow.testTag) { pageStartRow.target?.let(onChoose) }
                HorizontalDivider(color = colors.divider)
                PlacementRow(positionedRow.title, if (positionedRow.target == null) nativeText("Positioned hadith") else positionedRow.subtitle, positionedRow.enabled, positionedRow.bookmarked, positionedRow.testTag) { positionedRow.target?.let(onChoose) }
            }
        },
        confirmButton = {},
        dismissButton = { TextButton(onClick = onDismiss, modifier = Modifier.testTag(cancelRow.testTag)) { Text(nativeText(cancelRow.title)) } },
    )
}

@Composable
private fun PlacementRow(
    title: String,
    subtitle: String,
    enabled: Boolean,
    bookmarked: Boolean,
    testTag: String,
    onClick: () -> Unit,
) {
    val colors = LocalHadithlyColors.current
    Row(
        verticalAlignment = Alignment.CenterVertically,
        modifier = Modifier
            .fillMaxWidth()
            .clickable(enabled = enabled, onClick = onClick)
            .padding(vertical = Spacing.md)
            .testTag(testTag),
    ) {
        Column(modifier = Modifier.weight(1f)) {
            Text(
                text = nativeText(title),
                style = ChromeType.body,
                fontWeight = FontWeight.Medium,
                color = if (enabled) colors.textPrimary else colors.textSecondary,
            )
            Text(
                text = subtitle,
                style = ChromeType.caption,
                color = colors.textSecondary,
                modifier = Modifier.padding(top = 2.dp),
            )
        }
        Icon(
            imageVector = if (bookmarked) Icons.Filled.Bookmark else Icons.Filled.BookmarkBorder,
            contentDescription = nativeText(if (bookmarked) "Bookmarked" else "Not bookmarked"),
            tint = if (bookmarked) colors.bookmark else colors.textSecondary,
            modifier = Modifier.size(22.dp),
        )
    }
}

// Search sheet (item 8)

private data class EnglishSearchBatch(val query: String, val rows: List<EnglishSearchResult>)

internal fun highlightedEnglishSnippet(
    snippet: String,
    query: String,
    highlight: SpanStyle
): AnnotatedString = buildAnnotatedString {
    append(snippet)
    val literal = query.trim()
    if (literal.isEmpty()) return@buildAnnotatedString
    var start = 0
    while (true) {
        val match = snippet.indexOf(literal, startIndex = start, ignoreCase = true)
        if (match < 0) break
        start = match + literal.length
        addStyle(highlight, match, start)
    }
}

@Composable
internal fun ReaderSearchSheet(
    search: suspend (String) -> List<EnglishSearchResult>,
    onNavigate: suspend (EnglishSearchResult) -> Unit,
    onDismiss: (() -> Unit)? = null,
    meaning: (suspend (String, String) -> EnglishSearchResult?)? = null,
    layeredCoverage: (suspend () -> LayeredReaderSession.SearchCoverage)? = null,
    collectionName: String = ""
) {
    val colors = LocalHadithlyColors.current
    var query by remember { mutableStateOf("") }
    val searchFocus = androidx.compose.ui.platform.LocalFocusManager.current
    var findingMeaning by remember { mutableStateOf(false) }
    var meaningHit by remember { mutableStateOf<EnglishSearchResult?>(null) }
    var meaningJob by remember { mutableStateOf<kotlinx.coroutines.Job?>(null) }
    val displayLocale = LocalConfiguration.current.locales[0]
    var results by remember { mutableStateOf(EnglishSearchBatch("", emptyList())) }
    var searching by remember { mutableStateOf(false) }
    var unavailable by remember { mutableStateOf(false) }
    var searchAttempt by remember { mutableIntStateOf(0) }
    var coverage by remember { mutableStateOf<LayeredReaderSession.SearchCoverage?>(null) }
    val scope = rememberCoroutineScope()
    val searchesLayered = layeredCoverage != null
    val offersMeaning = meaning != null &&
        coverage?.meaningLocales?.contains(displayLocale.language) == true
    val hasNoCoverage = coverage?.hasNoIndexes == true
    val searchDeadline = results.rows.mapNotNull { it.searchDeadline }.minOrNull()

    LaunchedEffect(searchesLayered) {
        coverage = layeredCoverage?.invoke()
    }
    LaunchedEffect(searchDeadline) {
        if (searchDeadline != null) {
            delay((searchDeadline - System.currentTimeMillis()).toLong().coerceAtLeast(1))
            results = results.copy(
                rows = results.rows.filter {
                    (it.searchDeadline ?: Double.POSITIVE_INFINITY) > System.currentTimeMillis()
                }
            )
            coverage = layeredCoverage?.invoke()
        }
    }
    LaunchedEffect(query, hasNoCoverage, searchAttempt) {
        val text = query
        unavailable = false
        if (text.isBlank() || hasNoCoverage) {
            results = EnglishSearchBatch("", emptyList())
            searching = false
            return@LaunchedEffect
        }
        searching = true
        delay(350)
        try {
            results = EnglishSearchBatch(text, search(text))
        } catch (cancelled: kotlinx.coroutines.CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            results = EnglishSearchBatch("", emptyList())
            unavailable = true
        }
        searching = false
        if (unavailable || coverage?.onlineUnavailable == true) {
            coverage = layeredCoverage?.invoke()
        }
    }

    Column(
        verticalArrangement = Arrangement.spacedBy(Spacing.sm),
        modifier = Modifier
            .fillMaxWidth()
            // Round 6: the sheet uses the default half/full behavior (no
            // forced expansion); the column fills the allotted height and
            // every state — initial, loading, unavailable, empty, results —
            // owns the full remaining space.
            .fillMaxHeight()
            .padding(Spacing.xl)
            .testTag("reader.search.sheet")
    ) {
        Row(
            Modifier.fillMaxWidth(),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(Spacing.sm)
        ) {
            androidx.compose.material3.TextField(
                value = query,
                onValueChange = {
                    meaningJob?.cancel()
                    findingMeaning = false
                    meaningHit = null
                    query = it
                },
                keyboardOptions = KeyboardOptions(
                    imeAction = if (offersMeaning) ImeAction.Search else ImeAction.Default
                ),
                keyboardActions = KeyboardActions(
                    onSearch = {
                        searchFocus.clearFocus()
                        val submitted = query
                        meaningJob?.cancel()
                        meaningHit = null
                        if (offersMeaning && meaning != null && !hasNoCoverage) {
                            findingMeaning = true
                            meaningJob = scope.launch {
                                val hit = try {
                                    meaning(submitted, displayLocale.language)
                                } catch (cancelled: kotlinx.coroutines.CancellationException) {
                                    throw cancelled
                                } catch (_: Exception) {
                                    null
                                }
                                if (isActive && submitted == query) findingMeaning = false
                                if (isActive && submitted == query && hit?.searchDeadline != null) {
                                    meaningHit = hit
                                    val remaining = hit.searchDeadline - System.currentTimeMillis()
                                    delay(remaining.toLong().coerceAtLeast(1))
                                    meaningHit = null
                                }
                            }
                        }
                    }
                ),
                placeholder = {
                    Text(
                        nativeText(
                            when {
                                !searchesLayered -> "Search English text"
                                offersMeaning || coverage?.online?.isNotEmpty() == true ||
                                    coverage?.onlineUnavailable == true -> "Search this collection"
                                else -> "Search downloaded text"
                            }
                        ),
                        color = colors.textSecondary
                    )
                },
                shape = ChromeShapes.pill,
                leadingIcon = {
                    Icon(
                        Icons.Filled.Search,
                        contentDescription = null,
                        tint = colors.textSecondary
                    )
                },
                singleLine = true,
                colors = androidx.compose.material3.TextFieldDefaults.colors(
                    focusedIndicatorColor = Color.Transparent,
                    unfocusedIndicatorColor = Color.Transparent,
                    focusedTextColor = colors.textPrimary,
                    unfocusedTextColor = colors.textPrimary,
                    cursorColor = colors.interactive,
                    focusedContainerColor = Color.Transparent,
                    unfocusedContainerColor = Color.Transparent
                ),
                modifier = Modifier
                    .weight(1f)
                    .wadiGlass(ChromeShapes.pill, translucentFallback = true)
                    .testTag("reader.search.field")
            )
            if (onDismiss != null) {
                IconButton(
                    onClick = onDismiss,
                    modifier = Modifier.size(48.dp).testTag("reader.search.close")
                        .wadiGlass(ChromeShapes.pill, translucentFallback = true)
                ) {
                    Icon(
                        Icons.Filled.Close,
                        contentDescription = nativeText("Close"),
                        tint = colors.textPrimary
                    )
                }
            }
        }
        if (collectionName.isNotBlank()) {
            Text(collectionName, style = ChromeType.caption, color = colors.textSecondary)
        }
        coverage?.let { supported ->
            for ((title, locales) in listOf(
                nativeText("Offline") to supported.downloaded,
                stringResource(R.string.reader_search_online) to supported.online
            )) {
                if (locales.isEmpty()) continue
                val languages = locales.joinToString(" · ") {
                    java.util.Locale.forLanguageTag(it).getDisplayName(displayLocale)
                }
                Text(
                    "$title · $languages",
                    color = colors.textSecondary,
                    style = ChromeType.caption
                )
            }
        }
        if (offersMeaning && meaningHit == null && !findingMeaning) {
            val online = stringResource(R.string.reader_search_online)
            Text(
                "$online · ${nativeText("By meaning")}",
                color = colors.textSecondary,
                style = ChromeType.caption
            )
        }
        when {
            hasNoCoverage -> com.hadithly.app.core.theme.QuietEmptyState(
                "Search this collection",
                "Download this collection to search its text.",
                Icons.Filled.Search,
                Modifier.weight(1f).testTag("reader.search.hint")
            )

            searching || (findingMeaning && results.rows.isEmpty()) -> Box(
                contentAlignment = Alignment.Center,
                modifier = Modifier.fillMaxWidth().weight(1f)
            ) {
                com.hadithly.app.core.theme.ContentSkeleton(
                    com.hadithly.app.core.theme.SkeletonKind.Rows,
                    label = nativeText("Searching…")
                )
            }

            unavailable && meaningHit == null -> Column(
                verticalArrangement = Arrangement.Center,
                horizontalAlignment = Alignment.CenterHorizontally,
                modifier = Modifier.fillMaxWidth().weight(1f)
            ) {
                Text(
                    nativeText(
                        if (searchesLayered) {
                            "Search is unavailable"
                        } else {
                            "Search is unavailable offline."
                        }
                    ),
                    style = ChromeType.label,
                    color = colors.textSecondary
                )
                if (searchesLayered) {
                    TextButton(onClick = { searchAttempt++ }) { Text(nativeText("Try again")) }
                }
            }

            query.isBlank() -> com.hadithly.app.core.theme.QuietEmptyState(
                "Search this collection",
                if (searchesLayered) {
                    "Find a word, phrase, or printed number."
                } else {
                    "Find a word or phrase in the available English text."
                },
                Icons.Filled.Search,
                Modifier.weight(1f).testTag("reader.search.hint"),
                artwork = com.hadithly.app.R.drawable.entry_search
            )
            results.rows.isEmpty() && meaningHit == null -> QuietEmptyState(
                "No results",
                "Try another word or a shorter phrase.",
                Icons.Filled.Search,
                Modifier.weight(1f).testTag("reader.search.empty")
            )

            else -> Column(
                modifier = Modifier
                    .weight(1f)
                    .verticalScroll(rememberScrollState())
                    .testTag("reader.search.results")
            ) {
                if (results.rows.isNotEmpty()) {
                    val count = java.text.NumberFormat.getIntegerInstance(
                        displayLocale
                    ).format(results.rows.size)
                    Text(
                        if (searchesLayered) {
                            count
                        } else {
                            nativeText("Sunnah.now English (%@)", count)
                        },
                        color = colors.textSecondary,
                        style = ChromeType.caption,
                        modifier = Modifier.testTag("reader.search.section")
                    )
                }
                val extra = meaningHit?.takeUnless { hit ->
                    results.rows.any { it.canonicalId == hit.canonicalId }
                }
                for ((resultIndex, result) in (results.rows + listOfNotNull(extra)).withIndex()) {
                    if (result == extra) {
                        Text(
                            nativeText("By meaning"),
                            color = colors.textSecondary,
                            style = ChromeType.caption
                        )
                    }
                    if (resultIndex > 0) {
                        HorizontalDivider(color = colors.divider.copy(alpha = 0.5f))
                    }
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        modifier = Modifier
                            .fillMaxWidth()
                            .clickable {
                                if (result == extra) {
                                    meaningJob?.cancel()
                                    meaningHit = null
                                    meaningJob = scope.launch { onNavigate(result) }
                                } else {
                                    scope.launch { onNavigate(result) }
                                }
                            }
                            .padding(vertical = Spacing.md)
                            .testTag("reader.search.result.${result.canonicalId}")
                    ) {
                        Column(modifier = Modifier.weight(1f)) {
                            Text(
                                text = result.referenceDisplay.ifEmpty { result.providerHadithId },
                                style = ChromeType.body,
                                fontWeight = FontWeight.Medium,
                                color = colors.textPrimary
                            )
                            if (result.snippet.isNotEmpty()) {
                                Text(
                                    text = highlightedEnglishSnippet(
                                        result.snippet,
                                        results.query,
                                        SpanStyle(
                                            color = colors.textPrimary,
                                            background = colors.interactiveSoft,
                                            fontWeight = FontWeight.SemiBold
                                        )
                                    ),
                                    style = ChromeType.label,
                                    color = colors.textSecondary,
                                    maxLines = 3,
                                    overflow = androidx.compose.ui.text.style.TextOverflow.Ellipsis,
                                    modifier = Modifier.padding(top = 2.dp)
                                )
                            }
                            Text(
                                text = result.searchSource ?: nativeText("Sunnah.now English text"),
                                style = ChromeType.caption,
                                color = colors.textSecondary,
                                modifier = Modifier
                                    .padding(top = Spacing.xs)
                                    .testTag("reader.search.sourceLabel")
                            )
                            val topics = result.topicCaptions[displayLocale.language]
                                ?: result.topicCaptions["en"]
                            if (topics != null) {
                                Text(
                                    text = topics,
                                    style = ChromeType.caption,
                                    color = colors.textSecondary,
                                    modifier = Modifier.padding(top = Spacing.xs)
                                )
                            }
                        }
                        Icon(
                            imageVector = Icons.AutoMirrored.Filled.NavigateNext,
                            contentDescription = null,
                            tint = colors.textSecondary,
                            modifier = Modifier.size(18.dp)
                        )
                    }
                }
            }
        }
    }
}

// Reader Bookmarks and Notes sheet (item 10)

internal enum class ReaderSavedTab(val title: String, val tag: String) {
    ALL("All", "all"),
    BOOKMARKS("Bookmarks", "bookmarks"),
    FAVORITES("Favorites", "favorites"),
    NOTES("Notes", "notes"),
}

@Composable
internal fun ReaderSavedSheet(
    items: List<SavedItemEntry>,
    folders: List<com.hadithly.app.core.data.SavedFolder>,
    library: com.hadithly.app.core.data.UserLibraryModel,
    onOpen: (HadithRef) -> Unit,
    onEdit: () -> Unit,
    onDismiss: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    val app = com.hadithly.app.HadithlyApplication.instance()
    val preferences by app.preferences.preferences.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val clipboard = LocalClipboard.current
    val scope = rememberCoroutineScope()
    val actionScope = library.actionScope
    var removalScope by remember { mutableStateOf<String?>(null) }
    var tab by remember { mutableStateOf(ReaderSavedTab.BOOKMARKS) }
    var folderId by remember { mutableStateOf<String?>(null) }
    var folderMenuOpen by remember { mutableStateOf(false) }
    val loadState by library.loadState.collectAsStateWithLifecycle()
    var removal by remember {
        mutableStateOf<Triple<SavedFacet, SavedItemEntry, HadithRef>?>(
            null
        )
    }
    val bookmarkRemovedLabel = stringResource(R.string.saved_bookmark_removed)
    val favoriteRemovedLabel = stringResource(R.string.saved_favorite_removed)
    val noteDeletedLabel = stringResource(R.string.saved_note_deleted)
    val folderDeletedTemplate = stringResource(R.string.saved_folder_deleted, "%1\$s")
    LaunchedEffect(actionScope) {
        removal = null
        removalScope = null
        folderId = null
        folderMenuOpen =
            false
    }
    val visible = items.filter { item ->
        val matches = when (tab) {
            ReaderSavedTab.ALL -> true
            ReaderSavedTab.BOOKMARKS -> item.bookmarkCreatedAt != null
            ReaderSavedTab.FAVORITES -> item.favoriteCreatedAt != null
            ReaderSavedTab.NOTES -> item.noteContent != null
        }
        matches && (folderId == null || item.folderId == folderId)
    }.sortedByDescending { it.sortDate }
    fun remove(value: Triple<SavedFacet, SavedItemEntry, HadithRef>) {
        if (!library.isActionCurrent(removalScope ?: actionScope)) return
        val (facet, item, ref) = value
        scope.launch {
            when (facet) {
                SavedFacet.BOOKMARK -> item.bookmarkCreatedAt?.let { at ->
                    if (library.removeBookmark(
                            ref,
                            removalScope ?: actionScope
                        ).await()
                    ) {
                        library.undo.show(bookmarkRemovedLabel) { library.restoreBookmark(ref, at) }
                    }
                }
                SavedFacet.FAVORITE -> item.favoriteCreatedAt?.let { at ->
                    if (library.removeFavorite(
                            ref,
                            removalScope ?: actionScope
                        ).await()
                    ) {
                        library.undo.show(favoriteRemovedLabel) { library.restoreFavorite(ref, at) }
                    }
                }
                SavedFacet.NOTE -> item.noteContent?.let { note ->
                    if (library.deleteNote(
                            ref,
                            removalScope ?: actionScope
                        ).await()
                    ) {
                        library.undo.show(noteDeletedLabel) {
                            library.restoreNote(ref, note, item.createdAt, item.updatedAt)
                        }
                    }
                }
            }
        }
    }
    Column(
        Modifier.fillMaxWidth().fillMaxHeight().padding(Spacing.xl).testTag("reader.saved.sheet")
    ) {
        ReaderSheetHeader(
            "Bookmarks & Notes",
            onDismiss,
            "reader.saved.close",
            subtitle = nativeText("Your private saved reading"),
            onEdit = onEdit
        )
        if (folders.isNotEmpty()) {
            Box {
                TextButton(onClick = { folderMenuOpen = true }) {
                    Text(
                        folders.firstOrNull { it.id == folderId }?.name
                            ?: stringResource(R.string.saved_all_folders),
                        color = colors.textSecondary
                    )
                }
                DropdownMenu(expanded = folderMenuOpen, onDismissRequest = {
                    folderMenuOpen = false
                }) {
                    DropdownMenuItem(text = {
                        Text(stringResource(R.string.saved_all_folders))
                    }, onClick = {
                        folderId =
                            null
                        folderMenuOpen = false
                    })
                    folders.forEach { folder ->
                        DropdownMenuItem(text = { Text(folder.name) }, onClick = {
                            folderId = folder.id
                            folderMenuOpen =
                                false
                        })
                        DropdownMenuItem(text = {
                            Text(
                                stringResource(R.string.saved_delete_folder) + ": " + folder.name,
                                color = colors.destructive
                            )
                        }, onClick = {
                            if (folderId == folder.id) folderId = null
                            library.deleteFolder(
                                folder,
                                folderDeletedTemplate.format(folder.name),
                                actionScope
                            )
                            folderMenuOpen =
                                false
                        })
                    }
                }
            }
        }
        if (items.isEmpty() &&
            loadState == UserLibraryModel.LoadState.Loading
        ) {
            Box(Modifier.weight(1f).padding(top = Spacing.lg)) {
                com.hadithly.app.core.theme.ContentSkeleton(
                    com.hadithly.app.core.theme.SkeletonKind.Rows,
                    label = "Loading saved items"
                )
            }
        } else if (items.isEmpty() &&
            loadState == UserLibraryModel.LoadState.Failed
        ) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.Center) {
                Text(nativeText("Saved items could not load"), color = colors.textSecondary)
                TextButton(onClick = library::refresh) { Text(nativeText("Retry")) }
            }
        } else if (visible.isEmpty()) {
            com.hadithly.app.features.saved.SavedEmptyState(
                tab.ordinal,
                folderId != null,
                Icons.Filled.BookmarkBorder,
                Modifier.weight(1f).testTag("reader.saved.empty")
            )
        } else {
            LazyColumn(
                Modifier.weight(1f).testTag("reader.saved.rows"),
                verticalArrangement = Arrangement.spacedBy(Spacing.md)
            ) {
                items(visible, key = { it.hadithId }) { item ->
                    com.hadithly.app.features.saved.SharedSavedItemRow(
                        item, folders,
                        folderId == null, onOpen, { facet, saved, ref ->
                            val request = Triple(facet, saved, ref)
                            removalScope =
                                actionScope
                            if (app.savedSafety.confirmsRemoval) {
                                removal = request
                            } else {
                                remove(
                                    request
                                )
                            }
                        }, {
                            library.assignFolder(item.hadithId, it, actionScope)
                        }, { text ->
                            if (library.isActionCurrent(actionScope)) {
                                scope.launch {
                                    if (library.isActionCurrent(actionScope)) {
                                        clipboard.setClipEntry(
                                            ClipEntry(
                                                ClipData.newPlainText(
                                                    item.hadith?.referenceDisplay,
                                                    text
                                                )
                                            )
                                        )
                                    }
                                }
                            }
                        }, { url ->
                            context.startActivity(
                                Intent.createChooser(
                                    Intent(
                                        Intent.ACTION_SEND
                                    ).setType(
                                        "text/plain"
                                    ).putExtra(
                                        Intent.EXTRA_TEXT,
                                        url
                                    ),
                                    null
                                )
                            )
                        }, onOpen,
                        loadPreview = app.repository::loadSavedPreview,
                        preferences = preferences,
                        loadTranslation = app.repository::savedPreviewTranslation,
                        actionScope = actionScope,
                        isActionCurrent = { captured ->
                            library.isActionCurrent(captured) &&
                                library.savedItems.value.any {
                                    it.hadithId == item.hadithId &&
                                        it.hadith == item.hadith
                                }
                        },
                        onAddBookmark = { ref ->
                            if (library.isActionCurrent(actionScope) &&
                                !library.isBookmarked(ref.hadithId)
                            ) {
                                library.toggleBookmark(ref)
                            }
                        },
                        onAddFavorite = { ref ->
                            if (library.isActionCurrent(actionScope) &&
                                !library.isFavorite(ref.hadithId)
                            ) {
                                library.toggleFavorite(ref)
                            }
                        },
                        allowsInlineDetails = false
                    )
                }
            }
        }
        com.hadithly.app.features.saved.SavedUndoBanner(
            testTag = "reader.saved.undoBanner",
            controller = library.undo
        )
        com.hadithly.app.features.saved.SavedFilterBar(tab.ordinal, {
            tab =
                ReaderSavedTab.entries[it]
        }, "reader.saved.tab", Modifier.padding(top = Spacing.sm))
    }
    removal?.let { request ->
        AlertDialog(onDismissRequest = {
            removal = null
        }, title = {
            Text(nativeText("Remove saved item?"))
        }, text = { Text(stringResource(R.string.saved_removal_undo_message)) }, confirmButton = {
            TextButton(onClick = {
                remove(request)
                removal =
                    null
            }) { Text(nativeText("Remove")) }
        }, dismissButton = {
            Column {
                TextButton(onClick = {
                    app.savedSafety.confirmsRemoval =
                        false
                    remove(request)
                    removal = null
                }) { Text(nativeText("Remove and don't ask again")) }
                TextButton(onClick = {
                    removal =
                        null
                }) { Text(nativeText("Cancel")) }
            }
        })
    }
}
