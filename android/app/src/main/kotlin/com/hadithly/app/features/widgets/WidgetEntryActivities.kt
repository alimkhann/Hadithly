package com.hadithly.app.features.widgets

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.widget.Toast
import com.hadithly.app.HadithlyApplication
import com.hadithly.app.MainActivity
import com.hadithly.app.R
import com.hadithly.app.core.widgets.WidgetSnapshotStore
import kotlinx.coroutines.launch

class DailyWidgetEntryActivity : Activity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        val target = dailyWidgetTapTarget(intent.action, WidgetSnapshotStore(this).daily())
        if (target == null) {
            Toast.makeText(
                this,
                R.string.daily_widget_passage_unavailable,
                Toast.LENGTH_SHORT
            ).show()
            val app = application as HadithlyApplication
            app.appScope.launch { refreshDailyWidgets(app) }
        } else {
            val reference = target.reference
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
        finish()
    }
}

class ContinueWidgetEntryActivity : Activity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        startActivity(
            Intent(this, MainActivity::class.java).apply {
                putExtra(
                    "widgetContinue",
                    hasVerifiedWidgetAccess(application as HadithlyApplication)
                )
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
            }
        )
        finish()
    }
}

class ReadingWidgetEntryActivity : Activity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        val route = com.hadithly.app.core.widgets.ReadingWidgetRoute.fromAction(intent.action)
        if (route != null) {
            startActivity(
                Intent(this, MainActivity::class.java).apply {
                    if (hasVerifiedWidgetAccess(application as HadithlyApplication)) {
                        action =
                            route.action
                    }
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
                }
            )
        }
        finish()
    }
}
