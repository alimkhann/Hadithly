package com.hadithly.app.features.reader

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalView
import androidx.core.view.ViewCompat
import androidx.core.view.WindowInsetsCompat
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.assertTextContains
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.performTextClearance
import androidx.compose.ui.test.performTextInput
import androidx.test.core.app.ApplicationProvider
import androidx.lifecycle.ViewModelStore
import com.hadithly.app.HadithlyApplication
import com.hadithly.app.core.data.AuthenticityClaim
import com.hadithly.app.core.data.GuestDataStore
import com.hadithly.app.core.data.ReaderHadith
import com.hadithly.app.core.data.ReaderTargetSource
import com.hadithly.app.core.data.UserLibraryModel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.cancel
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import java.io.File
import androidx.compose.ui.unit.Density
import androidx.compose.runtime.CompositionLocalProvider
import com.hadithly.app.core.data.LocalEvidenceChoice
import com.hadithly.app.core.theme.HadithlyTheme
import org.junit.Rule
import org.junit.Test

class TranslationSubmissionFieldsTest {
    @get:Rule val compose = createComposeRule()

    @Test fun signedOutSheetShowsSignInAndClosesWithoutSubmitting() {
        val app = ApplicationProvider.getApplicationContext<HadithlyApplication>()
        assertFalse("The isolated emulator must be signed out", app.isSignedIn())
        val directory = File(app.cacheDir, "submission-guest-${System.nanoTime()}").apply { mkdirs() }
        val context = object : android.content.ContextWrapper(app) { override fun getFilesDir() = directory }
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
        val store = ViewModelStore()
        var closed = false
        try {
            lateinit var model: ReaderViewModel
            compose.runOnUiThread {
                model = ReaderViewModel(app, "fixture", null, null, null, ReaderTargetSource.COLLECTION,
                    library = UserLibraryModel(GuestDataStore(context), scope),
                    outlineLoader = { awaitCancellation() })
                store.put("fixture", model)
            }
            val hadith = ReaderHadith("fixture", "local_dump", "local_dump:fixture:1", "1", "fixture",
                arabicText = "اختبار", referenceDisplay = "Fixture 1", collectionName = "Fixture",
                authenticity = AuthenticityClaim("unknown", claimScope = "hadith", sourceLabel = "Fixture",
                    sourceName = "Fixture", sourceUrl = "", verificationMethod = "fixture"))
            compose.setContent {
                HadithlyTheme { TranslationSubmissionSheet(model, hadith, null, "") { closed = true } }
            }
            compose.onNodeWithTag("submission.signInRequired").assertIsDisplayed()
            compose.onNodeWithTag("submission.editor").assertDoesNotExist()
            compose.onNodeWithTag("submission.submit").assertDoesNotExist()
            compose.onNodeWithText("Done").performClick()
            compose.runOnIdle { assertTrue(closed) }
        } finally {
            compose.runOnUiThread { store.clear() }
            scope.cancel()
            directory.deleteRecursively()
        }
    }

    @Test fun keyboardAndSubmissionFeedbackRemainVisible() {
        var content by mutableStateOf("")
        var stage by mutableStateOf("editing")
        lateinit var view: android.view.View
        compose.setContent {
            view = LocalView.current
            HadithlyTheme {
                Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
                    TranslationSubmissionFields(
                        reference = "Bukhari 7", language = "en", content = content,
                        onContentChange = { content = it }, urlInput = "", onUrlChange = {},
                        choices = emptyList(), editable = true, canRemove = true,
                        onAddLink = {}, onAddFile = {}, onRemove = {},
                    )
                    if (stage == "success") {
                        EvidenceProcessingStatusContent(status = "awaiting_processing", retryItems = emptyList(), onRetry = {})
                    } else {
                        EvidenceSubmissionFeedback(uploading = stage == "uploading", progress = 0.4,
                            error = if (stage == "failure") "Evidence could not be submitted. Please retry." else null,
                            onCancel = { stage = "editing" })
                        EvidenceSubmitButton(enabled = content.isNotBlank() && stage != "uploading",
                            uploading = stage == "uploading", retrying = stage == "failure", onSubmit = { stage = "uploading" })
                    }
                }
            }
        }
        compose.onNodeWithTag("submission.editor").performClick()
        compose.waitUntil(10_000) {
            ViewCompat.getRootWindowInsets(view)?.isVisible(WindowInsetsCompat.Type.ime()) == true
        }
        compose.onNodeWithTag("submission.editor").performTextInput("A proposed translation")
        compose.onNodeWithTag("submission.submit").performScrollTo().performClick()
        compose.onNodeWithTag("submission.uploadProgress").performScrollTo().assertIsDisplayed()
        compose.onNodeWithTag("submission.submit").assertIsNotEnabled()
        compose.runOnIdle { stage = "failure" }
        compose.onNodeWithTag("submission.error").performScrollTo().assertIsDisplayed()
        compose.onNodeWithTag("submission.submit").performScrollTo().assertTextContains("Retry evidence upload").performClick()
        compose.onNodeWithTag("submission.uploadProgress").performScrollTo().assertIsDisplayed()
        compose.runOnIdle { stage = "success" }
        compose.onNodeWithTag("submission.processing").performScrollTo().assertIsDisplayed()
    }

    @Test fun editableFieldsValidateLinksAndStayUsableWithLargeText() {
        var content by mutableStateOf("")
        var url by mutableStateOf("")
        var invalid by mutableStateOf(false)
        val choices = mutableStateListOf<LocalEvidenceChoice>()
        compose.setContent {
            val density = LocalDensity.current
            CompositionLocalProvider(LocalDensity provides Density(density.density, 1.6f)) {
                HadithlyTheme {
                    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState())) {
                        TranslationSubmissionFields(
                            reference = "Bukhari 7", language = "en",
                            content = content, onContentChange = { content = it },
                            urlInput = url, onUrlChange = { url = it }, choices = choices,
                            editable = true, canRemove = true,
                            onAddLink = { parsed ->
                                invalid = parsed == null
                                if (parsed != null) {
                                    choices.add(LocalEvidenceChoice("fixture", "url", parsed.host, url = parsed.toString()))
                                    url = ""
                                }
                            }, onAddFile = {}, onRemove = { choices.remove(it) },
                        )
                        if (invalid) Text("Invalid link", Modifier.testTag("fixture.invalid"))
                    }
                }
            }
        }
        compose.onNodeWithText("Bukhari 7").assertIsDisplayed()
        compose.onNodeWithTag("submission.language").assertIsDisplayed()
        compose.onNodeWithTag("submission.editor").performClick().performTextInput("A proposed translation")
        compose.onNodeWithTag("submission.editor").assertTextContains("A proposed translation")
        compose.onNodeWithTag("submission.evidence.url").performScrollTo().performTextInput("http://example.org")
        compose.onNodeWithTag("submission.evidence.addLink").performScrollTo().performClick()
        compose.onNodeWithTag("fixture.invalid").performScrollTo().assertIsDisplayed()
        compose.onNodeWithTag("submission.evidence.url").performScrollTo().performTextClearance()
        compose.onNodeWithTag("submission.evidence.url").performTextInput("https://example.org/source")
        compose.onNodeWithTag("submission.evidence.addLink").performScrollTo().performClick()
        compose.onNodeWithText("example.org").performScrollTo().assertIsDisplayed()
        compose.onNodeWithText("Remove").performScrollTo().performClick()
        compose.onNodeWithText("example.org").assertDoesNotExist()
        compose.onNodeWithTag("submission.evidence.file").performScrollTo().assertIsDisplayed()
    }
}
