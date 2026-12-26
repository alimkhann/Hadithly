@file:OptIn(
    androidx.compose.foundation.ExperimentalFoundationApi::class,
    androidx.compose.material3.ExperimentalMaterial3Api::class
)

package com.hadithly.app.features.saved

import androidx.compose.animation.animateContentSize
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.*
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.customActions
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.hadithly.app.R
import com.hadithly.app.TranslationFeedbackReference
import com.hadithly.app.TranslationFeedbackTarget
import com.hadithly.app.core.data.*
import com.hadithly.app.core.links.CanonicalHadithUrl
import com.hadithly.app.core.preferences.LocaleFallback
import com.hadithly.app.core.preferences.ReaderAppearance
import com.hadithly.app.core.preferences.ReaderPreferences
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.InterfaceMotion
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.LocalReaderSurroundings
import com.hadithly.app.core.theme.ReaderPalettes
import com.hadithly.app.core.theme.Spacing
import com.hadithly.app.core.theme.rememberMotionAllowed
import com.hadithly.app.core.theme.rememberReaderSheetSurface
import com.hadithly.app.core.theme.rememberReaderSurroundings
import com.hadithly.app.core.theme.wadiGlass
import com.hadithly.app.features.library.collectionDisplayReference
import com.hadithly.app.features.reader.HadithContextMenu
import com.hadithly.app.features.reader.HadithMenuAction
import com.hadithly.app.features.reader.HadithSourceSheet
import com.hadithly.app.features.reader.NoteEditorSheet
import com.hadithly.app.features.reader.ReaderArabicText
import com.hadithly.app.features.reader.TranslationText
import com.hadithly.app.features.reader.customActionsFor
import com.hadithly.app.features.reader.hadithMenuActions
import com.hadithly.app.features.reader.localizedHadithMenuActions
import com.hadithly.app.feedbackSettingsAccess
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch

enum class SavedFacet { BOOKMARK, FAVORITE, NOTE }

@Composable
internal fun SharedSavedItemRow(
    item: SavedItemEntry,
    folders: List<SavedFolder>,
    showFolder: Boolean,
    onOpen: (HadithRef) -> Unit,
    onRemove: (SavedFacet, SavedItemEntry, HadithRef) -> Unit,
    onMove: (String?) -> Unit,
    onCopy: (String) -> Unit,
    onShare: (String) -> Unit,
    onOpenReader: (HadithRef) -> Unit,
    loadPreview: suspend (HadithRef) -> HadithRef = { it },
    preferences: ReaderPreferences = ReaderPreferences(),
    loadTranslation: suspend (HadithRef, String) -> ReaderTranslation? = { _, _ -> null },
    actionScope: String? = null,
    isActionCurrent: (String?) -> Boolean = { true },
    onAddBookmark: ((HadithRef) -> Unit)? = null,
    onAddFavorite: ((HadithRef) -> Unit)? = null,
    onSaveNote: (suspend (HadithRef, String) -> Boolean)? = null,
    loadSource: (suspend (HadithRef) -> ReaderHadith)? = null,
    allowsInlineDetails: Boolean = true
) {
    val ref = item.hadith ?: return
    val colors = LocalHadithlyColors.current
    val savedStates = listOfNotNull(
        if (item.bookmarkCreatedAt != null) nativeText("Bookmarked") else null,
        if (item.favoriteCreatedAt != null) nativeText("Favorited") else null,
        if (item.noteContent != null) nativeText("Has note") else null,
    ).joinToString(", ")
    val actionsLabel = nativeText("Saved item actions")
    val motionAllowed = rememberMotionAllowed()
    var expanded by remember(item.hadithId, actionScope) { mutableStateOf(false) }
    var preview by remember(ref, actionScope) { mutableStateOf(ref) }
    var loading by remember(ref) { mutableStateOf(false) }
    var failed by remember(ref) { mutableStateOf(false) }
    var retry by remember(ref) { mutableStateOf(0) }
    var menuOpen by remember(item.hadithId, actionScope) { mutableStateOf(false) }
    var folderMenuOpen by remember(item.hadithId, actionScope) { mutableStateOf(false) }
    val language = preferences.translationLocale
    var translationResult by remember(ref, language, actionScope) {
        mutableStateOf<Result<ReaderTranslation?>?>(null)
    }
    LaunchedEffect(expanded, ref, language, preferences.translationVisible, retry, actionScope) {
        if (!expanded || !preferences.translationVisible) return@LaunchedEffect
        translationResult = null
        translationResult = try {
            Result.success(loadTranslation(ref, language)).takeIf { isActionCurrent(actionScope) }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (error: Exception) {
            Result.failure(error)
        }
    }
    val needsArabic = preferences.arabicVisible && ref.arabicText.isBlank()
    val needsEnglish =
        preferences.translationVisible && language == "en" && ref.englishText.isNullOrBlank()
    LaunchedEffect(expanded, ref, needsArabic, needsEnglish, retry, actionScope) {
        if (!expanded || (!needsArabic && !needsEnglish)) return@LaunchedEffect
        if ((!needsArabic || preview.arabicText.isNotBlank()) && (!needsEnglish || !preview.englishText.isNullOrBlank())) return@LaunchedEffect
        loading = true
        failed = false
        try {
            val loaded = loadPreview(ref)
            if (!isActionCurrent(actionScope)) return@LaunchedEffect
            preview = loaded
            failed = needsArabic && preview.arabicText.isBlank()
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            failed = true
        } finally {
            loading = false
        }
    }
    val scope = rememberCoroutineScope()
    var noteScope by remember(item.hadithId, actionScope) { mutableStateOf<String?>(null) }
    var sourceHadith by remember(item.hadithId, actionScope) { mutableStateOf<ReaderHadith?>(null) }
    var sourceLoading by remember(item.hadithId, actionScope) { mutableStateOf(false) }
    var sourceFailed by remember(item.hadithId, actionScope) { mutableStateOf(false) }
    val renderedTranslation = translationResult?.getOrNull()?.takeIf {
        expanded &&
            preferences.translationVisible &&
            language != "ar" &&
            it.translation.isNotBlank()
    }
    val selectedTranslation = if (preferences.translationVisible && language != "ar") {
        renderedTranslation?.translation
            ?: preview.englishText?.takeIf { language == "en" && it.isNotBlank() }
    } else {
        null
    }
    val feedback = feedbackSettingsAccess()
    val reportTarget = renderedTranslation?.let {
        savedTranslationFeedback(ref, language, it, selectedTranslation)
    }
    fun remove(facet: SavedFacet) {
        if (isActionCurrent(actionScope)) onRemove(facet, item, ref)
    }
    val nativeAiLabel = nativeText("AI translation")
    fun copySelected() {
        if (!isActionCurrent(actionScope)) return
        val original = preview.arabicText.takeIf { preferences.arabicVisible && it.isNotBlank() }
        onCopy(
            savedCopyText(
                ref,
                original,
                selectedTranslation,
                renderedTranslation?.sourceLabel,
                renderedTranslation?.source == "gemini_ai",
                nativeAiLabel
            )
        )
    }
    val common = hadithMenuActions(
        isBookmarked = item.bookmarkCreatedAt != null, isFavorite = item.favoriteCreatedAt != null,
        hasNote = item.noteContent != null, loadedTranslation = null,
        onToggleBookmark = {
            if (item.bookmarkCreatedAt != null) {
                remove(SavedFacet.BOOKMARK)
            } else if (isActionCurrent(actionScope)) {
                onAddBookmark?.invoke(ref)
            }
        },
        onToggleFavorite = {
            if (item.favoriteCreatedAt != null) {
                remove(SavedFacet.FAVORITE)
            } else if (isActionCurrent(actionScope)) {
                onAddFavorite?.invoke(ref)
            }
        },
        onEditNote = { if (isActionCurrent(actionScope)) noteScope = actionScope },
        onCopy = ::copySelected,
        onShare = CanonicalHadithUrl.share(ref)?.let { url ->
            { if (isActionCurrent(actionScope)) onShare(url) }
        },
        onReport = {}, onSuggest = null,
        onReportSupport = if (allowsInlineDetails &&
            feedback != null &&
            reportTarget != null
        ) {
            { if (isActionCurrent(actionScope)) feedback.translation(reportTarget) }
        } else {
            null
        }
    ).filter { action ->
        when (action.testTag) {
            "reader.bookmark" -> item.bookmarkCreatedAt != null || onAddBookmark != null
            "reader.favorite" -> item.favoriteCreatedAt != null || onAddFavorite != null
            "reader.note" -> allowsInlineDetails && actionScope != null && onSaveNote != null
            else -> true
        }
    }.map { it.copy(testTag = it.testTag.replace("reader.", "saved.menu.")) }
    val moveLabel = stringResource(R.string.saved_move_folder)
    val removeBookmarkLabel = stringResource(R.string.saved_remove_bookmark)
    val removeFavoriteLabel = stringResource(R.string.saved_remove_favorite)
    val shareLabel = stringResource(R.string.saved_share)
    val deleteNoteLabel = stringResource(R.string.saved_delete_note)
    val actions = localizedHadithMenuActions(
        buildList {
            add(
                HadithMenuAction("saved.menu.open", "Open in reader") {
                    if (isActionCurrent(actionScope)) onOpenReader(ref)
                }
            )
            addAll(common)
            add(
                HadithMenuAction("saved.menu.move", "Move to folder") {
                    if (isActionCurrent(actionScope)) {
                        folderMenuOpen =
                            true
                    }
                }
            )
            if (item.noteContent !=
                null
            ) {
                add(
                    HadithMenuAction("saved.menu.deleteNote", "Delete note") {
                        remove(SavedFacet.NOTE)
                    }
                )
            }
            if (allowsInlineDetails && loadSource != null && ref.hasExactLegacySource() &&
                !sourceLoading
            ) {
                add(
                    HadithMenuAction("saved.menu.source", "Source", secondary = true) {
                        if (isActionCurrent(actionScope) && !sourceLoading) {
                            sourceLoading = true
                            scope.launch {
                                try {
                                    val loaded = loadSource(ref)
                                    if (isActionCurrent(actionScope)) sourceHadith = loaded
                                } catch (
                                    cancelled: CancellationException
                                ) {
                                    throw cancelled
                                } catch (
                                    _: Exception
                                ) {
                                    if (isActionCurrent(actionScope)) sourceFailed = true
                                } finally {
                                    sourceLoading = false
                                }
                            }
                        }
                    }
                )
            }
        }
    ).map { action ->
        when (action.testTag) {
            "saved.menu.move" -> action.copy(label = moveLabel)
            "saved.menu.bookmark" -> if (item.bookmarkCreatedAt !=
                null
            ) {
                action.copy(label = removeBookmarkLabel)
            } else {
                action
            }
            "saved.menu.favorite" -> if (item.favoriteCreatedAt !=
                null
            ) {
                action.copy(label = removeFavoriteLabel)
            } else {
                action
            }
            "saved.menu.share" -> action.copy(label = shareLabel)
            "saved.menu.deleteNote" -> action.copy(label = deleteNoteLabel)
            else -> action
        }
    }
    Column(
        Modifier.fillMaxWidth().wadiGlass()
        .animateContentSize(if (motionAllowed) tween(InterfaceMotion.STEP) else snap())
            .padding(Spacing.md).testTag("saved.row.${item.hadithId}")
    ) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Column(
                Modifier.weight(
                    1f
                ).combinedClickable(role = androidx.compose.ui.semantics.Role.Button, onClick = {
                    if (isActionCurrent(actionScope)) onOpen(ref)
                }, onLongClick = {
                    menuOpen =
                        true
                }, onLongClickLabel = actionsLabel).semantics {
                    stateDescription = savedStates
                    customActions = customActionsFor(actions)
                }.testTag("saved.open.${item.hadithId}").padding(vertical = Spacing.sm)
            ) {
                Text(
                    collectionDisplayReference(
                        ref.collectionSlug,
                        ref.collectionName,
                        ref.referenceDisplay
                    ),
                    fontWeight = FontWeight.SemiBold,
                    color = colors.textPrimary,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis
                )
                Row(
                    horizontalArrangement = Arrangement.spacedBy(Spacing.sm),
                    verticalAlignment = Alignment.CenterVertically
                ) {
                    if (item.bookmarkCreatedAt !=
                        null
                    ) {
                        Icon(
                            Icons.Filled.Bookmark,
                            null,
                            Modifier.size(12.dp),
                            tint = colors.bookmark
                        )
                    }
                    if (item.favoriteCreatedAt !=
                        null
                    ) {
                        Icon(
                            Icons.Filled.Favorite,
                            null,
                            Modifier.size(12.dp),
                            tint = colors.favorite
                        )
                    }
                    if (item.noteContent !=
                        null
                    ) {
                        Icon(
                            Icons.Filled.EditNote,
                            null,
                            Modifier.size(12.dp),
                            tint = colors.interactive
                        )
                    }
                    Text(
                        relativeSavedTime(
                            item.sortDate,
                            System.currentTimeMillis().toDouble(),
                            androidx.compose.ui.platform.LocalConfiguration.current.locales[0]
                        ),
                        style = ChromeType.caption,
                        color = colors.textSecondary
                    )
                }
            }
            IconButton(onClick = { menuOpen = true }, modifier = Modifier.testTag("saved.actions.${item.hadithId}")) { Icon(Icons.Filled.MoreHoriz, nativeText("Saved item actions"), tint = colors.textSecondary) }
            IconButton(onClick = { expanded = !expanded }, modifier = Modifier.testTag("saved.preview.${item.hadithId}")) { Icon(if (expanded) Icons.Filled.KeyboardArrowUp else Icons.Filled.KeyboardArrowDown, stringResource(if (expanded) R.string.saved_hide_preview else R.string.saved_show_preview), tint = colors.textSecondary) }
        }
        if (showFolder) {
            folders.firstOrNull {
                it.id == item.folderId
            }?.let { Text(it.name, style = ChromeType.caption, color = colors.textSecondary) }
        }
        item.noteContent?.takeIf {
            it.isNotBlank()
        }?.let {
            Text(
                it,
                style = ChromeType.label,
                color = colors.textSecondary,
                maxLines = if (expanded) Int.MAX_VALUE else 2
            )
        }
        if (expanded) {
            val inheritedSurroundings = LocalReaderSurroundings.current
            val measuredSurroundings = rememberReaderSurroundings(
                !inheritedSurroundings.managed && preferences.readerStyle?.appearance == ReaderAppearance.SURROUNDINGS,
            )
            val surroundings = if (inheritedSurroundings.managed) inheritedSurroundings else measuredSurroundings
            val legacy = if (preferences.usesSeparateReaderTheme) preferences.readerTheme else preferences.appTheme
            val previewColors = if (preferences.readerStyle == null) colors else ReaderPalettes.resolved(preferences.readerStyle, legacy, isSystemInDarkTheme(), surroundings)
            val previewModifier = if (preferences.readerStyle == null) {
                Modifier
            } else {
                Modifier
                    .fillMaxWidth()
                    .padding(top = Spacing.sm)
                    .background(previewColors.background, ChromeShapes.control)
                    .padding(Spacing.md)
            }
            CompositionLocalProvider(LocalHadithlyColors provides previewColors) {
                Column(previewModifier) {
                    if (preferences.arabicVisible && preview.arabicText.isNotBlank()) {
                        ReaderArabicText(preview.arabicText, preferences.arabicFontSize, preferences.arabicFont, preferences.typography.arabicSpacing, preferences.typography.arabicMargin, preferences.typography.arabicJustified, preferences.typography.arabicWordSpacing)
                    }
                    val translationText = translationResult?.getOrNull()?.translation
                        ?: preview.englishText?.takeIf { language == "en" && it.isNotBlank() }
                    if (preferences.translationVisible && translationText != null) {
                        val direction = if (LocaleFallback.isRTL(language)) LayoutDirection.Rtl else LayoutDirection.Ltr
                        CompositionLocalProvider(LocalLayoutDirection provides direction) {
                            TranslationText(translationText, preferences.translationFontSize, font = preferences.translationFont, bold = preferences.typography.translationBold, spacing = preferences.typography.translationSpacing, margin = preferences.typography.translationMargin, tracking = preferences.typography.translationTracking, wordSpacing = preferences.typography.translationWordSpacing, justified = preferences.typography.translationJustified)
                        }
                    }
                    if (loading || (preferences.translationVisible && translationResult == null && translationText == null)) {
                        CircularProgressIndicator(Modifier.size(20.dp).testTag("saved.preview.loading"), color = previewColors.textSecondary)
                    } else if (((needsArabic || needsEnglish) && failed) || (preferences.translationVisible && translationResult?.isFailure == true && translationText == null)) {
                        TextButton(onClick = { retry++ }, modifier = Modifier.testTag("saved.preview.retry")) {
                            Text(stringResource(R.string.saved_preview_retry), color = previewColors.textSecondary)
                        }
                    } else if (preferences.translationVisible && translationText == null) {
                        Text(nativeText("No translation yet"), color = previewColors.textSecondary)
                    }
                }
            }
        }
        DropdownMenu(expanded = folderMenuOpen, onDismissRequest = { folderMenuOpen = false }) {
            DropdownMenuItem(text = {
                Text(
                    stringResource(R.string.saved_no_folder),
                    color = if (item.folderId ==
                        null
                    ) {
                        colors.accent
                    } else {
                        colors.textSecondary
                    }
                )
            }, onClick = {
                if (isActionCurrent(actionScope)) onMove(null)
                folderMenuOpen =
                    false
            })
            folders.forEach { folder ->
                DropdownMenuItem(text = {
                    Text(
                        folder.name,
                        color = if (item.folderId ==
                            folder.id
                        ) {
                            colors.accent
                        } else {
                            colors.textSecondary
                        }
                    )
                }, onClick = {
                    if (isActionCurrent(actionScope)) onMove(folder.id)
                    folderMenuOpen =
                        false
                })
            }
        }
        HadithContextMenu(
            collectionDisplayReference(
                ref.collectionSlug,
                ref.collectionName,
                ref.referenceDisplay
            ),
            actions,
            menuOpen
        ) { menuOpen = false }
    }
    noteScope?.let { captured ->
        if (onSaveNote != null) {
            ModalBottomSheet(
                onDismissRequest = { noteScope = null },
                containerColor = rememberReaderSheetSurface(),
                contentColor = colors.textPrimary
            ) {
                NoteEditorSheet(
                    initialContent = item.noteContent,
                    initialScope = captured,
                    isScopeCurrent = isActionCurrent,
                    onSave = { content ->
                        val saved = isActionCurrent(captured) && onSaveNote(ref, content)
                        if (saved) noteScope = null
                        saved
                    },
                    onCancel = { noteScope = null }
                )
            }
        }
    }
    sourceHadith?.let { hadith ->
        if (isActionCurrent(actionScope)) {
            ModalBottomSheet(
                onDismissRequest = { sourceHadith = null },
                containerColor = rememberReaderSheetSurface(),
                contentColor = colors.textPrimary
            ) {
                HadithSourceSheet(hadith, translation = renderedTranslation, onDismiss = {
                    sourceHadith =
                        null
                })
            }
        }
    }
    if (sourceFailed) {
        AlertDialog(
            onDismissRequest = { sourceFailed = false },
            title = { Text(nativeText("Could not load this hadith")) },
            confirmButton = {
                TextButton(onClick = { sourceFailed = false }) { Text(nativeText("OK")) }
            }
        )
    }
}

private fun HadithRef.hasExactLegacySource(): Boolean = CanonicalHadithUrl.share(this) != null

internal fun savedTranslationFeedback(
    ref: HadithRef,
    language: String,
    translation: ReaderTranslation,
    visibleText: String?
): TranslationFeedbackTarget? {
    if (!ref.hasExactLegacySource() || language == "ar" || visibleText.isNullOrBlank() ||
        visibleText != translation.translation || translation.translationId.length !in 24..128 ||
        translation.source !in setOf("official", "gemini_ai", "community")
    ) {
        return null
    }
    val target = TranslationFeedbackReference.Legacy(translation.translationId, language)
    if (target.wire() == null) return null
    return TranslationFeedbackTarget(target, ref.referenceDisplay, translation.sourceLabel)
}

internal fun savedCopyText(
    ref: HadithRef,
    arabic: String?,
    translation: String?,
    translationSource: String?,
    isAi: Boolean,
    aiLabel: String
): String {
    val parts =
        listOfNotNull(
            arabic?.trim()?.takeIf {
                it.isNotEmpty()
            },
            translation?.trim()?.takeIf { it.isNotEmpty() }
        )
    var credit = ref.referenceDisplay
    if (!translation.isNullOrBlank() &&
        !translationSource.isNullOrBlank()
    ) {
        credit += " · $translationSource"
    }
    if (!translation.isNullOrBlank() && isAi) credit += " · $aiLabel"
    return (parts + credit).joinToString("\n\n")
}

internal fun relativeSavedTime(timestamp: Double, now: Double, locale: java.util.Locale): String {
    val seconds = ((now - timestamp).coerceAtLeast(0.0) / 1000).toLong()
    val formatter = android.icu.text.RelativeDateTimeFormatter.getInstance(locale)
    if (seconds < 60) return formatter.format(android.icu.text.RelativeDateTimeFormatter.Direction.PLAIN, android.icu.text.RelativeDateTimeFormatter.AbsoluteUnit.NOW)
    val (quantity, unit) = when {
        seconds < 3_600 -> seconds / 60 to android.icu.text.RelativeDateTimeFormatter.RelativeUnit.MINUTES
        seconds < 86_400 -> seconds / 3_600 to android.icu.text.RelativeDateTimeFormatter.RelativeUnit.HOURS
        seconds < 7 * 86_400 -> seconds / 86_400 to android.icu.text.RelativeDateTimeFormatter.RelativeUnit.DAYS
        seconds < 30 * 86_400 -> seconds / (7 * 86_400) to android.icu.text.RelativeDateTimeFormatter.RelativeUnit.WEEKS
        seconds < 365 * 86_400 -> seconds / (30 * 86_400) to android.icu.text.RelativeDateTimeFormatter.RelativeUnit.MONTHS
        else -> seconds / (365 * 86_400) to android.icu.text.RelativeDateTimeFormatter.RelativeUnit.YEARS
    }
    return formatter.format(quantity.toDouble(), android.icu.text.RelativeDateTimeFormatter.Direction.LAST, unit)
}
