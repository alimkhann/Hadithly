package com.hadithly.app.features.onboarding

import android.view.HapticFeedbackConstants
import androidx.activity.compose.BackHandler
import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.MutableTransitionState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.scaleIn
import androidx.compose.animation.scaleOut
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
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.requiredWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.wrapContentSize
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.shape.GenericShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.Language
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalLayoutDirection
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
import com.hadithly.app.core.settings.performAppHapticFeedback
import com.hadithly.app.core.theme.ArabicTypefaces
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.LocalOnboardingGlassBackdrop
import com.hadithly.app.core.theme.OnboardingGlassLayer
import com.hadithly.app.core.theme.onboardingGlass
import com.hadithly.app.core.theme.rememberMotionAllowed

/** An optional owner-preview notification; shipping variants cannot supply one. */
internal data class OwnerReadingNotification(val text: String, val reference: String)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun OnboardingReadingStage(
    enableOwnerReading: Boolean,
    readingLanguage: String,
    uiLocale: String,
    arabicVisible: Boolean,
    translationVisible: Boolean,
    onLanguage: (String) -> Unit,
    onVisibility: (Boolean, Boolean) -> Unit,
    fallback: @Composable (chooseLanguage: () -> Unit) -> Unit
) {
    val colors = LocalHadithlyColors.current
    val view = LocalView.current
    val motion = rememberMotionAllowed()
    val focus = LocalFocusManager.current
    val showsTranslation = readingLanguage != "ar" && translationVisible
    val showsArabic = readingLanguage == "ar" || arabicVisible || !showsTranslation
    var showingLanguage by remember { mutableStateOf(false) }
    fun closeLanguage() {
        focus.clearFocus(force = true)
        showingLanguage = false
    }
    val popup = remember { MutableTransitionState(false) }
    popup.targetState = showingLanguage
    val popupActive = popup.currentState || popup.targetState
    BackHandler(enabled = popupActive) { closeLanguage() }
    BoxWithConstraints(Modifier.fillMaxSize()) {
        val paneWidth = (maxWidth - 24.dp).coerceAtLeast(1.dp).coerceAtMost(328.dp)
        val paneHeight = (maxHeight - 60.dp).coerceAtLeast(1.dp).coerceAtMost(430.dp)
        Column(
            Modifier.fillMaxSize().then(
                if (popupActive) {
                    Modifier.clearAndSetSemantics {
                        hideFromAccessibility()
                    }
                } else {
                    Modifier
                }
            ),
            verticalArrangement = Arrangement.spacedBy(12.dp)
        ) {
            Row(
                Modifier.fillMaxWidth().padding(horizontal = 24.dp).padding(top = 12.dp)
                    .previewRouteBeat(0, 3),
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                verticalAlignment = Alignment.CenterVertically
            ) {
                IntroHeading(
                    PreviewOnboardingCopy.get("First reading", uiLocale),
                    Modifier.weight(1f).testTag("onboarding.firstReading.title")
                )
                val interaction = remember { MutableInteractionSource() }
                val pressed by interaction.collectIsPressedAsState()
                val scale by animateFloatAsState(
                    if (pressed && motion) 1.035f else 1f,
                    if (motion) tween(130) else snap(),
                    label = "reading language touch"
                )
                Box(
                    Modifier.size(48.dp).graphicsLayer {
                        scaleX = scale
                        scaleY = scale
                    }.onboardingGlass(ChromeShapes.pill, pressed = pressed)
                        .clickable(
                            interactionSource = interaction,
                            indication = null,
                            role = Role.Button
                        ) {
                            view.performAppHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                            if (showingLanguage) closeLanguage() else showingLanguage = true
                        }.testTag("onboarding.readingLanguage"),
                    contentAlignment = Alignment.Center
                ) {
                    Icon(
                        Icons.Filled.Language,
                        PreviewOnboardingCopy.get("Reading language", uiLocale),
                        tint = colors.textPrimary,
                        modifier = Modifier.size(22.dp)
                    )
                }
            }
            Box(
                Modifier.fillMaxWidth().weight(1f).previewRouteBeat(1, 3),
                contentAlignment = Alignment.Center
            ) {
                OwnerReadingPreview.Content(
                    enabled = enableOwnerReading,
                    readingLanguage = readingLanguage,
                    uiLocale = uiLocale,
                    showsArabic = showsArabic,
                    showsTranslation = showsTranslation,
                    fallback = { fallback { showingLanguage = true } }
                )
            }
            PreviewReadingModes(
                readingLanguage,
                uiLocale,
                showsArabic,
                showsTranslation,
                modifier = Modifier.previewRouteBeat(2, 3)
            ) { arabic, translation ->
                view.performAppHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                onVisibility(arabic, translation)
            }
        }

        if (popupActive) {
            Box(
                Modifier.matchParentSize().clickable(
                    interactionSource = remember { MutableInteractionSource() },
                    indication = null,
                    onClick = ::closeLanguage
                ).clearAndSetSemantics { hideFromAccessibility() }
            )
        }
        val direction = LocalLayoutDirection.current
        val origin = TransformOrigin(if (direction == LayoutDirection.Ltr) 1f else 0f, 0f)
        val easing = CubicBezierEasing(.23f, 1f, .32f, 1f)
        AnimatedVisibility(
            visibleState = popup,
            modifier = Modifier.align(Alignment.TopEnd).padding(top = 60.dp, end = 8.dp),
            enter = scaleIn(
                tween(if (motion) 230 else 0, easing = easing),
                initialScale = if (motion) .94f else 1f,
                transformOrigin = origin
            ) +
                fadeIn(tween(if (motion) 185 else 0, easing = easing)),
            exit = scaleOut(
                tween(if (motion) 170 else 0, easing = easing),
                targetScale = if (motion) .97f else 1f,
                transformOrigin = origin
            ) +
                fadeOut(tween(if (motion) 140 else 0, easing = easing))
        ) {
            PreviewReadingLanguageDropdown(
                selection = readingLanguage,
                uiLocale = uiLocale,
                modifier = Modifier.width(paneWidth).height(paneHeight),
                onSelect = onLanguage,
                onClose = {
                    view.performAppHapticFeedback(HapticFeedbackConstants.KEYBOARD_TAP)
                    closeLanguage()
                }
            )
        }
    }
}

@Composable
private fun PreviewReadingLanguageDropdown(
    selection: String,
    uiLocale: String,
    modifier: Modifier,
    onSelect: (String) -> Unit,
    onClose: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    val density = LocalDensity.current
    val shape = remember(density) {
        val corner = with(density) { 28.dp.toPx() }
        val arrowHeight = with(density) { 10.dp.toPx() }
        val half = with(density) { 11.dp.toPx() }
        val inset = with(density) { 40.dp.toPx() }
        GenericShape { size, direction ->
            val r = corner.coerceAtMost(size.width / 4f).coerceAtMost(size.height / 4f)
            val center = if (direction == LayoutDirection.Ltr) size.width - inset else inset
            val tip = center.coerceIn(r + half, (size.width - r - half).coerceAtLeast(r + half))
            moveTo(r, arrowHeight)
            lineTo(tip - half, arrowHeight)
            lineTo(tip, 0f)
            lineTo(tip + half, arrowHeight)
            lineTo(size.width - r, arrowHeight)
            quadraticTo(size.width, arrowHeight, size.width, arrowHeight + r)
            lineTo(size.width, size.height - r)
            quadraticTo(size.width, size.height, size.width - r, size.height)
            lineTo(r, size.height)
            quadraticTo(0f, size.height, 0f, size.height - r)
            lineTo(0f, arrowHeight + r)
            quadraticTo(0f, arrowHeight, r, arrowHeight)
            close()
        }
    }
    Column(
        modifier.onboardingGlass(shape).pointerInput(Unit) {
            awaitPointerEventScope { while (true) awaitPointerEvent() }
        }
            .padding(top = 18.dp, bottom = 8.dp).testTag("onboarding.readingLanguage.dropdown"),
        verticalArrangement = Arrangement.spacedBy(8.dp)
    ) {
        Row(
            Modifier.fillMaxWidth().padding(horizontal = 16.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            Text(
                PreviewOnboardingCopy.get("Reading language", uiLocale),
                Modifier.weight(1f),
                style = ChromeType.section.copy(fontWeight = FontWeight.SemiBold),
                color = colors.textPrimary
            )
            val events = remember { MutableInteractionSource() }
            val pressed by events.collectIsPressedAsState()
            Box(
                Modifier.size(
                    48.dp
                ).onboardingGlass(
                    ChromeShapes.pill,
                    pressed = pressed,
                    layer = OnboardingGlassLayer.Embedded
                )
                    .clickable(
                        interactionSource = events,
                        indication = null,
                        role = Role.Button,
                        onClick = onClose
                    )
                    .testTag("onboarding.readingLanguage.close"),
                contentAlignment = Alignment.Center
            ) {
                Icon(
                    Icons.Filled.Close,
                    PreviewOnboardingCopy.get("Close", uiLocale),
                    modifier = Modifier.size(18.dp),
                    tint = colors.textPrimary
                )
            }
        }
        PreviewReadingLanguagePicker(selection, uiLocale, Modifier.weight(1f), onSelect)
    }
}

private enum class PreviewReadingMode(
    val label: String,
    val arabic: Boolean,
    val translation: Boolean,
    val tag: String
) {
    Both("Arabic and translation", true, true, "both"),
    Translation("Translation only", false, true, "translation"),
    Arabic("Arabic only", true, false, "arabic")
}

@Composable
private fun PreviewReadingModes(
    code: String,
    uiLocale: String,
    arabic: Boolean,
    translation: Boolean,
    modifier: Modifier = Modifier,
    onVisibility: (Boolean, Boolean) -> Unit
) {
    val stacked = LocalDensity.current.fontScale >= 1.3f
    val choices = PreviewReadingMode.entries
    val option: @Composable (PreviewReadingMode, Modifier) -> Unit = { choice, tile ->
        val enabled = !choice.translation || code != "ar"
        val selected = choice.arabic == arabic && choice.translation == translation
        PreviewReadingModeTile(choice, selected, enabled, stacked, uiLocale, tile) {
            onVisibility(choice.arabic, choice.translation)
        }
    }
    if (stacked) {
        Column(
            modifier.fillMaxWidth().padding(horizontal = 24.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            choices.forEach { option(it, Modifier.fillMaxWidth()) }
        }
    } else {
        Row(
            modifier.fillMaxWidth().padding(horizontal = 24.dp),
            horizontalArrangement = Arrangement.spacedBy(8.dp)
        ) {
            choices.forEach { option(it, Modifier.weight(1f)) }
        }
    }
}

@Composable
private fun PreviewReadingModeTile(
    mode: PreviewReadingMode,
    selected: Boolean,
    enabled: Boolean,
    stacked: Boolean,
    uiLocale: String,
    modifier: Modifier,
    action: () -> Unit
) {
    val colors = LocalHadithlyColors.current
    val motion = rememberMotionAllowed()
    val richGlass = LocalOnboardingGlassBackdrop.current != null
    val events = remember { MutableInteractionSource() }
    val pressed by events.collectIsPressedAsState()
    val scale by animateFloatAsState(
        if (!pressed ||
            !motion
        ) {
            1f
        } else if (richGlass) {
            1.035f
        } else {
            .975f
        },
        if (motion) tween(130) else snap(),
        label = "reading mode touch"
    )
    val engraving by animateFloatAsState(
        if (!enabled) {
            .11f
        } else if (selected) {
            .46f
        } else {
            .24f
        },
        if (motion) tween(220) else snap(),
        label = "reading mode engraving"
    )
    Box(
        modifier.heightIn(min = if (stacked) 58.dp else 108.dp)
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
            }
            .onboardingGlass(
                ChromeShapes.panel,
                selected = selected && !richGlass,
                pressed = pressed
            )
            .selectable(
                selected,
                enabled = enabled,
                interactionSource = events,
                indication = null,
                role = Role.RadioButton,
                onClick = action
            )
            .testTag("onboarding.readingText." + mode.tag)
    ) {
        if (!stacked) {
            Box(
                Modifier.matchParentSize().clip(ChromeShapes.panel)
                    .clearAndSetSemantics { hideFromAccessibility() }
            ) {
                PreviewReadingEngraving(
                    mode,
                    colors.textPrimary.copy(alpha = engraving),
                    Modifier.align(Alignment.TopEnd)
                )
            }
        }
        Box(
            Modifier.fillMaxWidth().align(
                if (stacked) Alignment.CenterStart else Alignment.BottomStart
            )
                .padding(12.dp)
        ) {
            Text(
                PreviewOnboardingCopy.get(mode.label, uiLocale),
                style = ChromeType.label.copy(
                    fontSize = 14.sp,
                    lineHeight = 18.sp,
                    fontWeight = FontWeight.Medium
                ),
                color = if (enabled) colors.textPrimary else colors.textSecondary.copy(alpha = .6f)
            )
        }
    }
}

@Composable
private fun PreviewReadingEngraving(mode: PreviewReadingMode, ink: Color, modifier: Modifier) {
    when (mode) {
        PreviewReadingMode.Both -> Box(
            modifier.requiredSize(90.dp).offset(x = 20.dp, y = (-14).dp),
            contentAlignment = Alignment.Center
        ) {
            Canvas(Modifier.matchParentSize()) {
                val w = size.width
                val h = size.height
                val outline = Path().apply {
                    moveTo(.31f * w, .08f * h)
                    lineTo(.78f * w, .08f * h)
                    quadraticTo(.92f * w, .08f * h, .92f * w, .22f * h)
                    lineTo(.92f * w, .66f * h)
                    quadraticTo(.92f * w, .8f * h, .78f * w, .8f * h)
                    lineTo(.52f * w, .8f * h)
                    lineTo(.31f * w, .96f * h)
                    lineTo(.31f * w, .8f * h)
                    quadraticTo(.11f * w, .8f * h, .11f * w, .64f * h)
                    lineTo(.11f * w, .24f * h)
                    quadraticTo(.11f * w, .08f * h, .31f * w, .08f * h)
                    close()
                }
                drawPath(
                    outline,
                    ink,
                    style = Stroke(
                        width = 5.dp.toPx(),
                        cap = StrokeCap.Round,
                        join = StrokeJoin.Round
                    )
                )
            }
            Text(
                "A",
                color = ink,
                fontSize = 48.sp,
                lineHeight = 52.sp,
                fontWeight = FontWeight.Normal,
                fontFamily = FontFamily.Default,
                modifier = Modifier.offset(y = (-3).dp)
            )
        }
        PreviewReadingMode.Translation -> Text(
            "Aa",
            modifier.requiredWidth(110.dp)
                .offset(x = 22.dp, y = (-14).dp),
            color = ink,
            fontSize = 74.sp, lineHeight = 78.sp, fontWeight = FontWeight.Normal,
            fontFamily = FontFamily.Default,
            softWrap = false,
            maxLines = 1,
            textAlign = TextAlign.Center
        )
        PreviewReadingMode.Arabic -> Text(
            "ع",
            modifier.wrapContentSize(Alignment.TopEnd, unbounded = true)
                .requiredSize(width = 116.dp, height = 190.dp).offset(x = 16.dp, y = (-70).dp),
            color = ink,
            fontFamily = ArabicTypefaces.amiri,
            fontSize = 108.sp,
            lineHeight = 190.sp,
            textAlign = TextAlign.Center
        )
    }
}
