package com.hadithly.app.features.saved

import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialogDefaults
import androidx.compose.material3.BasicAlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.DialogProperties
import com.hadithly.app.R

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun SavedFolderDialog(
    draft: String,
    onDraftChange: (String) -> Unit,
    onDismiss: () -> Unit,
    onCreate: () -> Unit
) {
    val currentDismiss = rememberUpdatedState(onDismiss)
    BasicAlertDialog(
        onDismissRequest = onDismiss,
        modifier = Modifier.fillMaxSize(),
        properties = DialogProperties(
            usePlatformDefaultWidth = false,
            decorFitsSystemWindows = false
        )
    ) {
        val keyboardVisible = WindowInsets.ime.getBottom(LocalDensity.current) > 0
        Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
            // A full-size window has no platform outside region. Keep it behind the card.
            Box(
                Modifier.matchParentSize().pointerInput(Unit) {
                    detectTapGestures { currentDismiss.value() }
                }
            )
            // Read the dialog window's safe drawing insets, including the IME, once.
            Box(
                Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing)
                    .padding(horizontal = 12.dp, vertical = if (keyboardVisible) 4.dp else 12.dp),
                contentAlignment = Alignment.Center
            ) {
                SavedFolderDialogCard(draft, onDraftChange, onDismiss, onCreate, keyboardVisible)
            }
        }
    }
}

@Composable
internal fun SavedFolderDialogCard(
    draft: String,
    onDraftChange: (String) -> Unit,
    onDismiss: () -> Unit,
    onCreate: () -> Unit,
    keyboardVisible: Boolean = false
) {
    Surface(
        modifier = Modifier.widthIn(max = 340.dp).fillMaxWidth(),
        shape = AlertDialogDefaults.shape,
        color = AlertDialogDefaults.containerColor,
        tonalElevation = AlertDialogDefaults.TonalElevation
    ) {
        Column(
            Modifier.padding(horizontal = 24.dp, vertical = if (keyboardVisible) 6.dp else 12.dp),
            verticalArrangement = Arrangement.spacedBy(if (keyboardVisible) 4.dp else 8.dp)
        ) {
            Column(
                Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState()),
                verticalArrangement = Arrangement.spacedBy(12.dp)
            ) {
                Text(
                    stringResource(R.string.saved_new_folder),
                    color = AlertDialogDefaults.titleContentColor,
                    style = MaterialTheme.typography.headlineSmall,
                    modifier = Modifier.semantics { heading() }
                )
                OutlinedTextField(
                    draft,
                    onDraftChange,
                    modifier = Modifier.fillMaxWidth().testTag("saved.folder.name"),
                    label = { Text(stringResource(R.string.saved_folder_name)) },
                    singleLine = true
                )
            }
            FlowRow(
                Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.spacedBy(8.dp, Alignment.End)
            ) {
                TextButton(
                    onClick = onDismiss,
                    modifier = Modifier.testTag("saved.folder.cancel")
                ) {
                    Text(stringResource(R.string.saved_cancel))
                }
                Button(onClick = onCreate, modifier = Modifier.testTag("saved.folder.confirm")) {
                    Text(stringResource(R.string.saved_create))
                }
            }
        }
    }
}
