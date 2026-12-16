package com.hadithly.app.features.widgets

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import com.hadithly.app.MainActivity
import com.hadithly.app.core.data.ReaderEntryPassage
import com.hadithly.app.core.widgets.WidgetSnapshotStore

/**
 * Private relays keep widget data out of external URLs. They exist only to
 * turn a host click into the same canonical/Continue Reading intents the app
 * already understands, then immediately finish.
 */
class DailyWidgetEntryActivity : Activity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        WidgetSnapshotStore(this).daily()?.let { snapshot ->
            val target = snapshot.readerTarget ?: ReaderEntryPassage.legacyDaily(
                snapshot.collectionSlug,
                snapshot.providerHadithId
            )
            val reference = target?.reference
            if (target != null && reference != null && reference.isValid() &&
                reference.collectionSlug == snapshot.collectionSlug &&
                reference.providerHadithId == snapshot.providerHadithId
            ) {
                startActivity(
                    Intent(this, MainActivity::class.java).apply {
                        putExtra("widgetDaily", true)
                        putExtra("collectionSlug", reference.collectionSlug)
                        putExtra("providerHadithId", reference.providerHadithId)
                        putExtra("provider", reference.provider)
                        putExtra("canonicalId", target.canonicalId)
                        flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                    }
                )
            }
        }
        finish()
    }
}

class ContinueWidgetEntryActivity : Activity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        startActivity(Intent(this, MainActivity::class.java).apply {
            putExtra("widgetContinue", true)
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        })
        finish()
    }
}
