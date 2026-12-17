package com.hadithly.app

import android.content.Intent
import android.net.Uri
import androidx.lifecycle.viewModelScope
import androidx.test.core.app.ActivityScenario
import androidx.test.core.app.ApplicationProvider
import androidx.test.platform.app.InstrumentationRegistry
import com.hadithly.app.core.data.AuthenticityClaim
import com.hadithly.app.core.data.CollectionOutlineResult
import com.hadithly.app.core.data.OutlineVolume
import com.hadithly.app.core.data.ReaderHadith
import com.hadithly.app.core.data.ReaderPageResult
import com.hadithly.app.core.links.CanonicalHadithUrl
import com.hadithly.app.core.offline.OfflineStore
import com.hadithly.app.features.reader.ReaderOpenTarget
import com.hadithly.app.features.reader.ReaderTranslationReads
import com.hadithly.app.features.reader.ReaderViewModel
import com.hadithly.app.features.reader.savedReference
import java.io.File
import java.util.UUID
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class CanonicalShareJourneyTest {
    private val app = ApplicationProvider.getApplicationContext<HadithlyApplication>()
    private val original = ReaderHadith(
        _id = "default",
        provider = "sunnah_now",
        canonicalId = "sunnah_now:bukhari:9",
        providerHadithId = "9",
        collectionSlug = "bukhari",
        volumeId = "1",
        arabicText = "النص الأول",
        referenceDisplay = "Bukhari 9",
        collectionName = "Bukhari",
        authenticity = AuthenticityClaim(
            "unknown",
            null,
            "hadith",
            "Fixture",
            "Fixture",
            "",
            "fixture"
        )
    )
    private val shared = original.copy(
        _id = "shared",
        provider = "sunnah_com",
        canonicalId = "sunnah_com:bukhari:9",
        arabicText = "النص الثاني"
    )

    private fun intent(row: ReaderHadith): Intent {
        val url = requireNotNull(CanonicalHadithUrl.share(row.savedReference()))
        return Intent(Intent.ACTION_VIEW, Uri.parse(url))
            .setPackage(app.packageName)
            .addCategory(Intent.CATEGORY_BROWSABLE)
            .putExtra("fixture", "r4")
    }

    @Test
    fun activityCreationAndNewIntentKeepTheExactSource() {
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        ActivityScenario.launch<MainActivity>(
            intent(shared).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        ).use { scenario ->
            lateinit var cold: ReaderOpenTarget
            lateinit var warm: ReaderOpenTarget
            scenario.onActivity { activity ->
                cold = requireNotNull(activity.canonicalTarget)
                val scenarioIntent = activity.intent
                try {
                    instrumentation.callActivityOnNewIntent(activity, intent(original))
                    warm = requireNotNull(activity.canonicalTarget)
                } finally {
                    activity.intent = scenarioIntent
                }
            }
            assertNotEquals(cold.instanceKey, warm.instanceKey)
            assertEquals(shared.canonicalId, cold.exactPassage?.canonicalId)
            assertEquals(original.canonicalId, warm.exactPassage?.canonicalId)
            assertEquals(shared, read(cold, shared).pages.single().items.single())
            assertEquals(original, read(warm, original).pages.single().items.single())
            val missing = read(cold, original)
            assertEquals(
                ReaderViewModel.Phase.Failed(ReaderViewModel.OpeningFailure.ExactPassage),
                missing.phase
            )
            assertTrue(missing.pages.isEmpty())
        }
    }

    private fun read(target: ReaderOpenTarget, row: ReaderHadith): ReaderViewModel.ReaderState {
        val directory = File(app.cacheDir, "share-${UUID.randomUUID()}")
        val reader = ReaderViewModel(
            app, target.slug, target.volumeId, target.hadithNumber, target.position, target.source,
            outlineLoader = {
                CollectionOutlineResult(listOf(OutlineVolume("1", "Volume 1", hadithCount = 9.0)))
            },
            pageLoader = { _, _, _ ->
                ReaderPageResult(items = listOf(row), page = 1.0, totalPages = 1.0)
            },
            offlineStore = OfflineStore(directory),
            translationReads = ReaderTranslationReads(
                defaults = { _, _ -> emptyList() },
                publications = { flow { awaitCancellation() } }
            ),
            exactPassage = target.exactPassage
        )
        try {
            return runBlocking {
                withTimeout(10_000) {
                    reader.state.first {
                        it.phase !=
                            ReaderViewModel.Phase.LoadingOutline
                    }
                }
            }
        } finally {
            reader.viewModelScope.cancel()
            directory.deleteRecursively()
        }
    }
}
