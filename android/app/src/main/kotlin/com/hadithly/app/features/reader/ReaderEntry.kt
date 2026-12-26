package com.hadithly.app.features.reader

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.lerp
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.hideFromAccessibility
import androidx.compose.ui.unit.Dp
import androidx.lifecycle.ViewModelStore
import androidx.lifecycle.ViewModelStoreOwner
import androidx.lifecycle.viewmodel.compose.LocalViewModelStoreOwner
import com.hadithly.app.core.data.FirstReadingDocument
import com.hadithly.app.core.data.HadithRef
import com.hadithly.app.core.data.ProgressEntry
import com.hadithly.app.core.data.ReaderEntryPassage
import com.hadithly.app.core.data.ReaderTargetSource
import com.hadithly.app.core.data.ReadingPosition
import com.hadithly.app.core.links.CanonicalHadithLink
import com.hadithly.app.core.offline.GuestLayeredContinue
import com.hadithly.app.core.offline.ReviewedTopicLanding
import com.hadithly.app.core.preferences.ReaderPreferences
import com.hadithly.app.core.preferences.UnifiedReadingProfile
import com.hadithly.app.core.theme.ChromeShapes
import com.hadithly.app.core.theme.InterfaceMotion
import com.hadithly.app.core.theme.rememberMotionAllowed
data class ReaderOpenTarget(
    val slug: String,
    val name: String,
    val volumeId: String? = null,
    val hadithNumber: String? = null,
    val source: ReaderTargetSource = ReaderTargetSource.COLLECTION,
    val position: ReadingPosition? = null,
    val instanceKey: Long = System.nanoTime(),
    val entryOrigin: ReaderEntryOrigin? = null,
    val guestPosition: GuestLayeredContinue? = null,
    val guestEpoch: Long? = null,
    val savedHadithId: String? = null,
    val exactPassage: ReaderEntryPassage? = null,
    val reviewedTopic: ReviewedTopicLanding? = null,
    val savedReferenceProvider: String? = null
) {
    companion object {
        internal fun firstReading(
            reading: FirstReadingDocument,
            origin: ReaderEntryOrigin?
        ): ReaderOpenTarget? {
            val passage = ReaderEntryPassage(
                reading.canonicalId,
                ReaderEntryPassage.ProviderReference(
                    "provider",
                    reading.provider,
                    reading.collectionSlug,
                    reading.providerHadithId
                )
            )
            if (!passage.isValid()) return null
            return ReaderOpenTarget(
                slug = reading.collectionSlug,
                name = reading.collectionName,
                volumeId = reading.volumeId,
                hadithNumber = reading.providerHadithId,
                source = ReaderTargetSource.CANONICAL_LINK,
                entryOrigin = origin,
                exactPassage = passage
            )
        }

        internal fun hasExactLibraryProgress(entry: ProgressEntry): Boolean {
            val hadith = entry.hadith ?: return false
            val position = entry.position ?: return false
            return hadith.collectionSlug == entry.collectionSlug &&
                position.anchor.collectionSlug == entry.collectionSlug &&
                (hadith.provider == null || hadith.provider == position.anchor.provider)
        }

        internal fun collection(
            slug: String,
            name: String,
            progress: List<ProgressEntry>,
            origin: ReaderEntryOrigin?,
            guest: ReaderOpenTarget? = null
        ): ReaderOpenTarget {
            val saved = progress.filter {
                it.collectionSlug == slug && hasExactLibraryProgress(it)
            }.maxByOrNull(ProgressEntry::updatedAt)
            val scoped = guest?.takeIf {
                it.slug == slug && it.guestEpoch != null && it.guestPosition?.collectionId == slug
            }
            val guestAt = scoped?.guestPosition?.updatedAt?.toDouble()
            if (scoped != null && guestAt != null && guestAt > (saved?.updatedAt ?: 0.0)) {
                return scoped.copy(entryOrigin = origin)
            }
            return saved?.let { resume(it, origin) }
                ?: ReaderOpenTarget(slug, name, entryOrigin = origin)
        }

        internal fun resume(
            entry: ProgressEntry,
            origin: ReaderEntryOrigin? = null
        ): ReaderOpenTarget? {
            val hadith = entry.hadith ?: return null
            val position = entry.position
            if (hadith.collectionSlug != entry.collectionSlug ||
                (position != null && !hasExactLibraryProgress(entry))
            ) {
                return null
            }
            return ReaderOpenTarget(
                slug = entry.collectionSlug,
                name = hadith.collectionName,
                volumeId = position?.volumeId ?: hadith.volumeId,
                hadithNumber = position?.anchor?.providerHadithId ?: hadith.hadithNumber,
                source = ReaderTargetSource.CONTINUE_READING,
                position = position,
                entryOrigin = origin
            )
        }

        internal fun daily(
            passage: ReaderEntryPassage,
            name: String,
            volumeId: String?,
            source: ReaderTargetSource,
            origin: ReaderEntryOrigin? = null
        ): ReaderOpenTarget? {
            val reference = passage.reference
            if (!passage.isValid()) return null
            return ReaderOpenTarget(
                slug = reference.collectionSlug,
                name = name,
                volumeId = volumeId,
                hadithNumber = reference.providerHadithId,
                source = source,
                entryOrigin = origin,
                exactPassage = passage
            )
        }

        internal fun guestResume(
            position: GuestLayeredContinue,
            collectionName: String,
            epoch: Long
        ) = ReaderOpenTarget(
            slug = position.collectionId,
            name = collectionName,
            source = ReaderTargetSource.CONTINUE_READING,
            guestPosition = position,
            guestEpoch = epoch
        )

        internal fun saved(hadith: HadithRef, origin: ReaderEntryOrigin?) = ReaderOpenTarget(
            slug = hadith.collectionSlug,
            name = hadith.collectionName,
            volumeId = hadith.volumeId,
            hadithNumber = hadith.hadithNumber,
            source = ReaderTargetSource.SAVED,
            savedHadithId = hadith.hadithId,
            entryOrigin = origin,
            savedReferenceProvider = hadith.provider
        )

        internal fun link(link: CanonicalHadithLink) = ReaderOpenTarget(
            slug = link.collectionSlug,
            name = link.collectionName,
            hadithNumber = link.providerHadithId,
            source = ReaderTargetSource.CANONICAL_LINK,
            exactPassage = link.provider?.let { provider ->
                ReaderEntryPassage(
                    "$provider:${link.collectionSlug}:${link.providerHadithId}",
                    ReaderEntryPassage.ProviderReference(
                        "provider",
                        provider,
                        link.collectionSlug,
                        link.providerHadithId
                    )
                )
            }
        )
    }
}

internal fun GuestLayeredContinue.matchesReaderDisplay(
    language: String,
    profile: UnifiedReadingProfile,
    prefs: ReaderPreferences
): Boolean = prefs.translationLocale == language && acceptsDisplay(
    language = language,
    arabic = publishedArabicVisible(true, language, profile.arabicVisible ?: prefs.arabicVisible),
    translated = language != "ar" && (profile.translationVisible ?: prefs.translationVisible),
    preferredDigest = profile.preferredFor(language)?.manifestDigest,
    compares = profile.comparison != null,
    allowsFallback = profile.fillsMissing
)

data class ReaderEntryOrigin(val bounds: Rect, val cornerRadius: Dp)

internal class ReaderCardOrigin(private val cornerRadius: Dp) {
    private var coordinates: LayoutCoordinates? = null
    val modifier = Modifier.onGloballyPositioned { coordinates = it }

    fun capture(): ReaderEntryOrigin? =
        coordinates?.takeIf { it.isAttached }?.boundsInRoot()
            ?.takeUnless { it.isEmpty }?.let { ReaderEntryOrigin(it, cornerRadius) }
}

@Composable
internal fun rememberReaderCardOrigin(
    cornerRadius: Dp = ChromeShapes.panelRadius
): ReaderCardOrigin = remember(cornerRadius) { ReaderCardOrigin(cornerRadius) }

internal fun Modifier.readerEntryBackdrop(covered: Boolean): Modifier =
    if (covered) clearAndSetSemantics { hideFromAccessibility() } else this

@Composable
internal fun ReaderEntry(
    target: ReaderOpenTarget,
    onClose: () -> Unit,
    onOpenSaved: () -> Unit = {},
    onOpenReferenceEdition: ((String, String) -> Unit)? = null,
    onOpenSavedReference: ((HadithRef) -> Unit)? = null
) {
    ReaderEntry(target, content = {
        ReaderScreen(
            collectionSlug = target.slug,
            collectionName = target.name,
            openVolumeId = target.volumeId,
            openHadithNumber = target.hadithNumber,
            openPosition = target.position,
            targetSource = target.source,
            instanceKey = target.instanceKey,
            onClose = onClose,
            onOpenSaved = onOpenSaved,
            onOpenReferenceEdition = onOpenReferenceEdition,
            onOpenSavedReference = onOpenSavedReference,
            openGuestPosition = target.guestPosition,
            openGuestEpoch = target.guestEpoch,
            savedHadithId = target.savedHadithId,
            savedReferenceProvider = target.savedReferenceProvider,
            exactPassage = target.exactPassage,
            reviewedTopic = target.reviewedTopic
        )
    })
}

@Composable
internal fun ReaderEntry(target: ReaderOpenTarget, content: @Composable () -> Unit) {
    key(target.instanceKey) {
        val owner = remember { object : ViewModelStoreOwner { override val viewModelStore = ViewModelStore() } }
        DisposableEffect(owner) { onDispose { owner.viewModelStore.clear() } }
        val motionAllowed = rememberMotionAllowed()
        val origin = target.entryOrigin
        val progress = remember { Animatable(0f) }
        LaunchedEffect(motionAllowed) {
            if (motionAllowed) {
                progress.animateTo(1f, tween(if (origin == null) InterfaceMotion.QUICK else InterfaceMotion.STEP))
            } else {
                progress.snapTo(1f)
            }
        }

        var position by remember { mutableStateOf(Offset.Zero) }
        val motion = if (!motionAllowed) {
            Modifier
        } else if (origin == null) {
            Modifier.graphicsLayer { alpha = progress.value }
        } else {
            Modifier.onGloballyPositioned { position = it.positionInRoot() }
                .graphicsLayer { alpha = (progress.value / 0.3f).coerceAtMost(1f) }
                .drawWithContent {
                    val fraction = progress.value
                    if (fraction == 1f) {
                        drawContent()
                    } else {
                        val full = Rect(Offset.Zero, size)
                        val frame = lerp(origin.bounds.translate(-position), full, fraction)
                        val corner = CornerRadius(origin.cornerRadius.toPx() * (1f - fraction))
                        val path = Path().apply { addRoundRect(RoundRect(frame, corner)) }
                        val offset = frame.center - full.center
                        clipPath(path) {
                            translate(offset.x, offset.y) { this@drawWithContent.drawContent() }
                        }
                    }
                }
        }
        Box(Modifier.fillMaxSize().then(motion).pointerInput(Unit) {
            // Keep taps in the reader's layer while its visible bounds are expanding.
            awaitPointerEventScope { while (true) awaitPointerEvent() }
        }) {
            CompositionLocalProvider(LocalViewModelStoreOwner provides owner) {
                content()
            }
        }
    }
}
