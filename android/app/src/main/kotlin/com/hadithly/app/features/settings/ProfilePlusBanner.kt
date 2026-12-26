package com.hadithly.app.features.settings

import android.app.ActivityManager
import android.os.PowerManager
import androidx.compose.animation.core.LinearEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.automirrored.filled.NavigateNext
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.graphics.drawscope.rotate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.compose.currentStateAsState
import com.hadithly.app.R
import com.hadithly.app.core.preferences.nativeText
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.LocalWadiScene
import com.hadithly.app.core.theme.PlusMaterialColors
import com.hadithly.app.core.theme.plusThemeAccent
import com.hadithly.app.core.theme.rememberMotionAllowed
import com.hadithly.app.core.theme.rememberStrongGlassContrast
import kotlin.math.PI

/** A decorative ticket, not a plan/entitlement source. The verified route remains with ProfileScreen. */
@Composable
internal fun ProfilePlusBanner(tier: String?, onOpen: () -> Unit) {
    val context = LocalContext.current
    val density = LocalDensity.current
    val window = LocalWindowInfo.current.containerSize
    val rtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    val motion = rememberMotionAllowed()
    val highContrast = rememberStrongGlassContrast()
    val lifecycle by LocalLifecycleOwner.current.lifecycle.currentStateAsState()
    val lowPower = context.getSystemService(PowerManager::class.java)?.isPowerSaveMode == true
    val lowRam = context.getSystemService(ActivityManager::class.java)?.isLowRamDevice == true
    var visible by remember { mutableStateOf(false) }
    val active = tier == "pro" || tier == "trial"
    val animated = !active && motion && visible && lifecycle.isAtLeast(Lifecycle.State.RESUMED) &&
        !lowPower && !lowRam && !highContrast && LocalView.current.isHardwareAccelerated
    val phase = if (animated) {
        rememberInfiniteTransition(label = "profile plus ribbon").animateFloat(
            initialValue = 0f,
            targetValue = 1f,
            animationSpec = infiniteRepeatable(
                tween(3200, easing = LinearEasing),
                RepeatMode.Restart
            ),
            label = "profile plus ribbon phase"
        )
    } else {
        remember { mutableFloatStateOf(0f) }
    }
    val shape = RoundedCornerShape(20.dp)
    val ink = PlusMaterialColors.bannerInk
    val ribbon = plusThemeAccent(LocalWadiScene.current, false)
    val repeatedText = rememberTextMeasurer().measure(
        "Hadithly+",
        style = ChromeType.caption.copy(fontSize = 10.sp, fontWeight = FontWeight.Bold)
    )
    BoxWithConstraints(
        Modifier.fillMaxWidth()
            .onGloballyPositioned { layout ->
                val bounds = layout.boundsInWindow()
                visible = bounds.height > with(density) { 28.dp.toPx() } &&
                    bounds.width > 0f && bounds.top < window.height && bounds.bottom > 0f
            }
            .graphicsLayer {
                // The highlight breathes within the same outer card, never shifting siblings.
                val breath = if (animated) {
                    (1f - kotlin.math.cos(phase.value * 2f * PI).toFloat()) /
                        2f
                } else {
                    0f
                }
                scaleX = 1f + .004f * breath
                scaleY = scaleX
            }
            .clip(shape)
            .background(
                Brush.linearGradient(
                    PlusMaterialColors.bannerMetalGradient
                )
            )
            .border(
                .8.dp,
                Brush.verticalGradient(
                    listOf(
                        Color.White.copy(alpha = .52f),
                        PlusMaterialColors.bannerRimShadow.copy(alpha = .34f)
                    )
                ),
                shape
            )
            .clickable(role = Role.Button, onClick = onOpen)
            .testTag(SettingsDestination.SUBSCRIPTION.testTag)
    ) {
        val compact = maxWidth < 310.dp || density.fontScale > 1.3f
        Canvas(Modifier.matchParentSize()) {
            val position = phase.value
            val breath = if (animated) {
                (
                    1f - kotlin.math.cos(
                        position * 2f * PI
                    ).toFloat()
                    ) / 2f
            } else {
                0f
            }
            // Broad specular highlight in the gold, and the small moving light on the glass edge.
            drawRect(
                Brush.verticalGradient(
                    listOf(
                        Color.White.copy(alpha = .30f + .08f * breath),
                        Color.Transparent,
                        PlusMaterialColors.bannerGroundReflection.copy(alpha = .10f)
                    )
                )
            )
            if (!compact) {
                val pivot = Offset(size.width * if (rtl) .22f else .78f, size.height * .47f)
                val bandHeight = 26.dp.toPx()
                val length = size.width * .84f
                rotate(if (rtl) -30f else 30f, pivot) {
                    val left = pivot.x - length / 2f
                    val top = pivot.y - bandHeight / 2f
                    drawRect(
                        Brush.verticalGradient(
                            0f to lerp(ribbon, Color.White, .09f),
                            .48f to ribbon,
                            1f to lerp(ribbon, Color.Black, .14f),
                            startY = top,
                            endY = top + bandHeight
                        ),
                        topLeft = Offset(left, top),
                        size = Size(length, bandHeight)
                    )
                    drawLine(
                        Color.White.copy(alpha = .30f),
                        Offset(left, top + .8.dp.toPx()),
                        Offset(left + length, top + .8.dp.toPx()),
                        strokeWidth = .6.dp.toPx()
                    )
                    clipRect(left, top, left + length, top + bandHeight) {
                        val unit = repeatedText.size.width + 16.dp.toPx()
                        var x = left - unit + position * unit
                        while (x < left + length) {
                            drawText(
                                repeatedText,
                                color = Color.White,
                                topLeft = Offset(
                                    x,
                                    top + (bandHeight - repeatedText.size.height) / 2f
                                )
                            )
                            drawCircle(
                                Color.White.copy(alpha = .9f),
                                radius = 1.3.dp.toPx(),
                                center = Offset(x + repeatedText.size.width + 8.dp.toPx(), pivot.y)
                            )
                            x += unit
                        }
                    }
                }
            }
        }
        Row(
            Modifier.fillMaxWidth().heightIn(
                min = 102.dp
            ).padding(horizontal = 16.dp, vertical = 14.dp),
            verticalAlignment = Alignment.CenterVertically
        ) {
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(
                    "Hadithly+",
                    style = ChromeType.title.copy(fontWeight = FontWeight.ExtraBold),
                    color = ink
                )
                Text(
                    if (active) {
                        nativeText(
                            "Manage subscription"
                        )
                    } else {
                        stringResource(R.string.profile_plus_detail)
                    },
                    style = ChromeType.caption,
                    color = ink.copy(alpha = .90f)
                )
            }
            Spacer(Modifier.width(10.dp))
            if (!compact) Spacer(Modifier.weight(.75f)) else Spacer(Modifier.width(22.dp))
        }
        Box(
            Modifier.align(Alignment.TopEnd).padding(12.dp).size(26.dp)
                .background(ink, CircleShape),
            contentAlignment = Alignment.Center
        ) {
            Icon(
                Icons.AutoMirrored.Filled.NavigateNext,
                null,
                tint = PlusMaterialColors.bannerChevron,
                modifier = Modifier.size(16.dp)
            )
        }
    }
}
