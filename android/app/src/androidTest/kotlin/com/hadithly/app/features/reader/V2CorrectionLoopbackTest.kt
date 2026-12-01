package com.hadithly.app.features.reader

import android.content.Context
import android.util.Base64
import androidx.test.core.app.ApplicationProvider
import com.hadithly.app.BuildConfig
import com.hadithly.app.core.data.ConvexRepository
import com.hadithly.app.core.data.CuratedCorrectionTarget
import com.hadithly.app.core.data.CuratedGenerationTarget
import com.hadithly.app.core.data.EvidenceDraftView
import com.hadithly.app.core.data.EvidenceSubmitResult
import dev.convex.android.AuthProvider
import dev.convex.android.ConvexClientWithAuth
import java.io.File
import java.net.URL
import java.security.MessageDigest
import java.util.UUID
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Assume.assumeTrue
import org.junit.Test

class V2CorrectionLoopbackTest {
    @Test
    fun accountSwitchCancellationAndPrivateUpload() = runBlocking {
        val cloud = "http://127.0.0.1:3290"
        assumeTrue(BuildConfig.CONVEX_URL == cloud)
        withTimeout(60_000) {
            val context = ApplicationProvider.getApplicationContext<Context>()
            val fixture = withContext(Dispatchers.IO) {
                val connection = URL(
                    "http://127.0.0.1:3292/native-correction/android"
                ).openConnection()
                connection.connectTimeout = 5_000
                connection.readTimeout = 5_000
                JSONObject(connection.getInputStream().bufferedReader().use { it.readText() })
            }
            val ownerToken = fixture.getString("token")
            val otherToken = fixture.getString("otherToken")
            val auth = LoopbackAuth(ownerToken)
            val client = ConvexClientWithAuth(cloud, auth)
            val repository = ConvexRepository(context, client)
            client.loginFromCache().getOrThrow()
            val passage = CuratedGenerationTarget(
                fixture.getString("collectionSlug"),
                fixture.getString("contentVersion"),
                fixture.getString("canonicalId"),
                fixture.getString("locale")
            )
            val target =
                CuratedCorrectionTarget(
                    passage,
                    fixture.getString("originalRevision"),
                    fixture.getString("revisionId")
                )
            val png = Base64.decode(fixture.getString("png"), Base64.DEFAULT)
            val file = File.createTempFile("v2-correction-", ".png", context.cacheDir)
            try {
                file.writeBytes(png)
                val digest = MessageDigest.getInstance("SHA-256").digest(png)
                val checksum = digest.joinToString("") { "%02x".format(it) }
                val descriptor = mapOf(
                    "kind" to "file",
                    "clientItemKey" to "android-fixture-png",
                    "declaredMime" to "image/png",
                    "declaredSize" to png.size.toDouble(),
                    "displayName" to "android-fixture.png",
                    "declaredSha256" to checksum
                )
                suspend fun create(
                    key: String = UUID.randomUUID().toString(),
                    correction: CuratedCorrectionTarget = target
                ) = repository.createEvidenceDraft(
                    hadithInternalId = "unused",
                    language = passage.locale,
                    proposedContent = "Исправление для проверки.",
                    replacesTranslationId = null,
                    legacySubmissionId = null,
                    draftKey = key,
                    items = listOf(descriptor),
                    correction = correction,
                    expectedSubject = fixture.getString("subject")
                )
                suspend fun latest() =
                    repository.getOwnEvidenceForTarget("unused", passage.locale, target)
                suspend fun upload(
                    draft: EvidenceDraftView,
                    token: String,
                    progress: (Double) -> Unit = {}
                ) = repository.sendEvidenceUpload(
                    URL("http://127.0.0.1:3291/evidence/upload"),
                    token,
                    draft.submissionId,
                    draft.items.single().itemId,
                    "image/png",
                    file,
                    progress
                )

                expectFailure("V2_TRANSLATION_REVISION_CHANGED") {
                    create(correction = target.copy(originalRevision = "a".repeat(64)))
                }
                val cancelled = create()
                assertTrue(repository.deleteEvidenceDraft(cancelled.submissionId))
                assertEquals(
                    "expired",
                    repository.getOwnEvidenceDraft(cancelled.submissionId)?.status
                )
                expectFailure("HTTP 400") { upload(cancelled, ownerToken) }

                val key = UUID.randomUUID().toString()
                val draft = create(key)
                assertEquals(draft.submissionId, create(key).submissionId)
                assertEquals("reserved", draft.items.single().state)
                assertEquals(
                    draft.submissionId,
                    repository.getOwnEvidenceDraft(draft.submissionId)?.submissionId
                )

                client.logout(context).getOrThrow()
                expectFailure("Unauthenticated") {
                    repository.getOwnEvidenceDraft(draft.submissionId)
                }
                auth.token = otherToken
                client.loginFromCache().getOrThrow()
                assertNull(latest())
                expectFailure("Evidence draft not found") {
                    repository.getOwnEvidenceDraft(draft.submissionId)
                }
                expectFailure("V2_CORRECTION_ACCOUNT_CHANGED") { create() }
                expectFailure("Evidence draft not found") {
                    repository.deleteEvidenceDraft(draft.submissionId)
                }
                expectFailure("HTTP 400") { upload(draft, otherToken) }

                client.logout(context).getOrThrow()
                auth.token = ownerToken
                client.loginFromCache().getOrThrow()
                assertEquals(
                    draft.submissionId,
                    repository.getOwnEvidenceDraft(draft.submissionId)?.submissionId
                )
                val progress = mutableListOf<Double>()
                upload(draft, ownerToken) { progress.add(it) }
                assertEquals(1.0, progress.last(), 0.0)
                assertEquals(
                    "quarantined_unscanned",
                    repository.getOwnEvidenceDraft(draft.submissionId)?.items?.single()?.state
                )
                expectFailure("Contribution consent is required") {
                    client.mutation<EvidenceSubmitResult>(
                        "evidence:finalizeEvidenceDraft",
                        mapOf("submissionId" to draft.submissionId)
                    )
                }
                assertEquals(
                    "awaiting_processing",
                    repository.finalizeEvidenceDraft(draft.submissionId).status
                )
                assertEquals(draft.submissionId, latest()?.submissionId)
                client.logout(context).getOrThrow()
                auth.token = otherToken
                client.loginFromCache().getOrThrow()
                assertNull(latest())
                client.logout(context).getOrThrow()
                auth.token = ownerToken
                client.loginFromCache().getOrThrow()
                assertTrue(repository.deleteEvidenceDraft(draft.submissionId))
                assertNull(latest())
            } finally {
                file.delete()
                client.logout(context)
            }
        }
        Unit
    }

    private suspend fun expectFailure(message: String, operation: suspend () -> Unit) {
        val failure = try {
            operation()
            null
        } catch (expected: Exception) {
            if (expected is kotlinx.coroutines.CancellationException) throw expected
            expected
        }
        if (failure == null) fail("Expected failure containing $message")
        assertTrue(failure.toString(), failure.toString().contains(message, ignoreCase = true))
    }

    private class LoopbackAuth(@Volatile var token: String) : AuthProvider<String> {
        override suspend fun login(context: Context, onIdToken: (String?) -> Unit) =
            Result.success(token)
        override suspend fun loginFromCache(onIdToken: (String?) -> Unit) = Result.success(token)
        override suspend fun logout(context: Context) = Result.success(null as Void?)
        override fun extractIdToken(authResult: String) = authResult
    }
}
