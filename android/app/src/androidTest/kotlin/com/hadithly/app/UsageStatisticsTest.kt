package com.hadithly.app

import androidx.test.platform.app.InstrumentationRegistry
import com.hadithly.app.core.analytics.AnalyticsMetric
import com.hadithly.app.core.analytics.ReaderMeasurement
import com.hadithly.app.core.analytics.UsageStatistics
import com.hadithly.app.core.preferences.PreferencesStore
import java.util.UUID
import kotlinx.coroutines.*
import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class UsageStatisticsTest {
    @Test fun missingConsentDiscardsImplicitCountersAndNeverCapturesBeforeChoice() = runBlocking {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val prefs = context.getSharedPreferences("telemetry-consent-" + UUID.randomUUID(), 0)
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
        val submissions = java.util.concurrent.atomic.AtomicInteger(0)
        try {
            prefs.edit().putString(
                "analytics.counts.v1",
                "old implicit counts"
            ).putString("analytics.readingCohort.v1", "start:1:0").commit()
            val usage =
                UsageStatistics(prefs, "https://test.convex.cloud", scope, transport = { _, _ ->
                    submissions.incrementAndGet()
                    204
                })
            assertFalse(usage.hasExplicitPreference)
            assertFalse(usage.sharing.value)
            assertFalse(prefs.contains("analytics.counts.v1"))
            assertFalse(prefs.contains("analytics.readingCohort.v1"))
            usage.startOnboarding()
            usage.record(AnalyticsMetric.readerOpenResultGuestOnline)
            usage.completeOnboarding(AnalyticsMetric.onboardingCompletedGuest)
            usage.flush()
            delay(100)
            assertEquals(0, submissions.get())
            assertFalse(prefs.contains("analytics.counts.v1"))
            assertFalse(prefs.contains("analytics.readingCohort.v1"))
            assertFalse(prefs.contains("analytics.sharing"))
            usage.setConsentPreference(true)
            assertTrue(usage.hasExplicitPreference)
            assertTrue(usage.sharing.value)
            usage.record(AnalyticsMetric.readerOpenResultGuestOnline)
            val restarted = UsageStatistics(prefs, "invalid", scope)
            assertTrue(restarted.sharing.value)
            assertTrue(
                prefs.getString(
                    "analytics.counts.v1",
                    ""
                )!!.contains(AnalyticsMetric.readerOpenResultGuestOnline.wire)
            )
            restarted.setConsentPreference(false)
            assertTrue(restarted.hasExplicitPreference)
            assertFalse(restarted.sharing.value)
            assertFalse(prefs.contains("analytics.counts.v1"))
        } finally {
            scope.cancel()
            prefs.edit().clear().commit()
        }
    }

    @Test fun excludedTransportCanRememberChoiceWithoutCollecting() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val prefs = context.getSharedPreferences("telemetry-local-" + UUID.randomUUID(), 0)
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
        try {
            val usage =
                UsageStatistics(
                    prefs,
                    "https://test.convex.cloud",
                    scope,
                    collectionAllowed = false
                )
            usage.setConsentPreference(true)
            assertTrue(usage.sharingPreference.value)
            assertFalse(usage.sharing.value)
            usage.record(AnalyticsMetric.readerOpenResultGuestOnline)
            usage.flush()
            assertFalse(prefs.contains("analytics.counts.v1"))
        } finally {
            scope.cancel()
            prefs.edit().clear().commit()
        }
    }

    @Test fun developmentNativeTransportFixture() = runBlocking {
        org.junit.Assume.assumeTrue(
            InstrumentationRegistry.getArguments().getString("la2Live") == "1"
        )
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        repeat(5) {
            val prefs = context.getSharedPreferences("la2-live-" + UUID.randomUUID(), 0)
            val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
            try {
                val store =
                    UsageStatistics(
                        prefs,
                        "https://festive-cobra-664.eu-west-1.convex.cloud",
                        scope
                    )
                store.setSharing(true)
                suspend fun waitForUpload() {
                    withTimeout(10_000) {
                        while (JSONObject(
                                prefs.getString("analytics.counts.v1", "{}")!!
                            ).optJSONArray("queue")?.length() !=
                            0
                        ) {
                            delay(100)
                        }
                    }
                }
                store.startOnboarding()
                listOf(
                    AnalyticsMetric.onboardingStepWelcomeViewed,
                    AnalyticsMetric.onboardingStepLanguageViewed,
                    AnalyticsMetric.onboardingStepDemoViewed,
                    AnalyticsMetric.onboardingStepDemoUsed,
                    AnalyticsMetric.onboardingStepEntryViewed
                ).forEach(store::record)
                store.completeOnboarding(AnalyticsMetric.onboardingCompletedGuest)
                waitForUpload()
                val reader = ReaderMeasurement()
                reader.begin(
                    guest = true,
                    restoration = true,
                    notification = true
                ).forEach(store::record)
                (
                    reader.visible(
                        offline = false
                    ) + reader.settleTarget(exact = true)
                    ).forEach(store::record)
                store.firstReaderSucceeded()
                waitForUpload()
                listOf(
                    AnalyticsMetric.offlineActivationResultStarted,
                    AnalyticsMetric.offlineActivationResultActivated,
                    AnalyticsMetric.translationResultStarted,
                    AnalyticsMetric.translationResultQuota, AnalyticsMetric.paywallResultShown, AnalyticsMetric.paywallResultAvailable, AnalyticsMetric.paywallResultPurchaseStarted,
                    AnalyticsMetric.purchaseResultMonthlyStarted, AnalyticsMetric.purchaseResultConfirmed, AnalyticsMetric.paywallResultConfirmed,
                    AnalyticsMetric.recoverableErrorTranslation,
                    AnalyticsMetric.recoverableErrorTranslationRecovered
                ).forEach(store::record)
                store.flush()
                waitForUpload()
                assertEquals(0, store.clipped)
                store.setSharing(false)
            } finally {
                scope.cancel()
                prefs.edit().clear().commit()
            }
        }
    }

    @Test fun sameOperationRecoveryExpiresWithoutKeepingAnIdentity() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val prefs = context.getSharedPreferences("la2-test-" + UUID.randomUUID(), 0)
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
        var now = 3_600_000_000L
        try {
            val store = UsageStatistics(prefs, "invalid", scope, now = { now })
            store.setSharing(true)
            store.record(AnalyticsMetric.translationResultFailed)
            store.record(AnalyticsMetric.offlineActivationResultActivated)
            store.record(AnalyticsMetric.translationResultCache)
            store.record(AnalyticsMetric.purchaseResultRestoreFailed)
            now += 1_801_000
            store.record(AnalyticsMetric.purchaseResultRestoreConfirmed)
            val raw = prefs.getString("analytics.counts.v1", "")!!
            assertTrue(raw.contains("recoverable_error.translation_recovered"))
            assertFalse(raw.contains("recoverable_error.purchase_recovered"))
            store.setSharing(false)
            assertFalse(prefs.contains("analytics.counts.v1"))
        } finally {
            scope.cancel()
            prefs.edit().clear().commit()
        }
    }

    @Test fun readingActivationAndExactDayReturnSurviveRestartWithoutIdentity() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val prefs = context.getSharedPreferences("la2-test-" + UUID.randomUUID(), 0)
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
        val day = 86_400_000L
        var now = day * 100 + 100_000
        val cohortKey = "analytics.readingCohort.v1"
        fun counts() =
            JSONObject(prefs.getString("analytics.counts.v1", "{}")!!).optJSONObject("counts")
                ?: JSONObject()
        try {
            val store = UsageStatistics(prefs, "invalid", scope, now = { now })
            store.setSharing(true)
            store.firstReaderSucceeded()
            assertFalse(prefs.contains(cohortKey))
            store.startOnboarding()
            now += 60_000
            store.completeOnboarding(AnalyticsMetric.onboardingCompletedGuest)
            repeat(2) { store.firstReaderSucceeded() }
            assertEquals(1, counts().getInt("onboarding_completed.activation_under_5m"))
            assertEquals("active:100:0", prefs.getString(cohortKey, null))
            now += day
            val restarted = UsageStatistics(prefs, "invalid", scope, now = { now })
            repeat(2) { restarted.firstReaderSucceeded() }
            assertEquals(1, counts().getInt("onboarding_completed.reading_return_d1"))
            now += day * 2
            restarted.firstReaderSucceeded()
            assertFalse(counts().has("onboarding_completed.reading_return_d7"))
            now += day * 4
            repeat(2) { restarted.firstReaderSucceeded() }
            assertEquals(1, counts().getInt("onboarding_completed.reading_return_d7"))
            assertEquals("done", prefs.getString(cohortKey, null))
            restarted.setSharing(false)
            assertFalse(prefs.contains(cohortKey))
            assertFalse(prefs.contains("analytics.counts.v1"))
        } finally {
            scope.cancel()
            prefs.edit().clear().commit()
        }
    }

    @Test fun onboardingReplayCountsOnlyAVisiblePostCompletionReader() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val prefs = context.getSharedPreferences("la2-test-" + UUID.randomUUID(), 0)
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
        try {
            val store = UsageStatistics(prefs, "invalid", scope)
            store.setSharing(true)
            fun counts() =
                JSONObject(prefs.getString("analytics.counts.v1", "{}")!!).getJSONObject("counts")
            repeat(2) {
                store.record(AnalyticsMetric.onboardingStepWelcomeViewed)
                store.startOnboarding()
                store.record(AnalyticsMetric.onboardingStepLanguageViewed)
            }
            store.record(AnalyticsMetric.onboardingStepDemoViewed)
            store.record(AnalyticsMetric.onboardingStepDemoUsed)
            store.record(AnalyticsMetric.onboardingStepLanguageViewed)
            store.record(AnalyticsMetric.onboardingStepDemoViewed)
            store.firstReaderSucceeded()
            val previewOnly = counts()
            assertEquals(1, previewOnly.getInt("onboarding_step.ordered_started"))
            assertEquals(1, previewOnly.getInt("onboarding_step.ordered_language"))
            assertEquals(1, previewOnly.getInt("onboarding_step.ordered_demo"))
            assertEquals(1, previewOnly.getInt("onboarding_step.demo_used"))
            assertFalse(previewOnly.has("onboarding_step.ordered_completed"))
            assertFalse(previewOnly.has("onboarding_step.ordered_first_reader"))
            assertFalse(previewOnly.has("onboarding_completed.first_reader_success"))

            store.record(AnalyticsMetric.onboardingStepEntryViewed)
            store.completeOnboarding(AnalyticsMetric.onboardingCompletedGuest)
            assertEquals(1, counts().getInt("onboarding_step.ordered_completed"))
            assertFalse(counts().has("onboarding_step.ordered_first_reader"))
            val measurement = ReaderMeasurement()
            measurement.begin(
                guest = true,
                restoration = false,
                notification = false
            ).forEach(store::record)
            assertFalse(counts().has("onboarding_step.ordered_first_reader"))
            measurement.visible(offline = false).forEach(store::record)
            assertTrue(measurement.rendered)
            repeat(2) { store.firstReaderSucceeded() }
            assertEquals(1, counts().getInt("onboarding_step.ordered_first_reader"))
            assertEquals(1, counts().getInt("onboarding_completed.first_reader_success"))
        } finally {
            scope.cancel()
            prefs.edit().clear().commit()
        }
    }

    @Test fun additionalOnboardingStagesAreBoundedAnonymousReachCounts() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val prefs = context.getSharedPreferences("la2-test-" + UUID.randomUUID(), 0)
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
        var now = 3_600_000_000L
        try {
            val store = UsageStatistics(prefs, "invalid", scope, now = { now })
            store.setSharing(true)
            store.record(AnalyticsMetric.onboardingStepOrderedIntent)
            store.record(AnalyticsMetric.onboardingStepWelcomeViewed)
            repeat(2) {
                store.record(AnalyticsMetric.onboardingStepOrderedIntent)
                store.record(AnalyticsMetric.onboardingStepOrderedSource)
                store.record(AnalyticsMetric.onboardingStepOrderedAppearance)
                store.record(AnalyticsMetric.onboardingStepOrderedDailyGoal)
                store.record(AnalyticsMetric.onboardingStepOrderedWeeklyGoal)
            }
            now += 1_801_000
            store.record(AnalyticsMetric.onboardingStepOrderedReminder)
            val counts = JSONObject(
                prefs.getString("analytics.counts.v1", "{}")!!
            ).getJSONObject("counts")
            assertEquals(6, counts.length())
            listOf(
                "started",
                "intent",
                "source",
                "appearance",
                "daily_goal",
                "weekly_goal"
            ).forEach {
                assertEquals(1, counts.getInt("onboarding_step.ordered_" + it))
            }
            store.setSharing(false)
            assertFalse(prefs.contains("analytics.counts.v1"))
            prefs.edit().putString(
                "analytics.counts.v1",
                "existing counters"
            ).putBoolean("analytics.sharing", true).commit()
            val disabled =
                UsageStatistics(
                    prefs,
                    "https://fixture.convex.cloud",
                    scope,
                    collectionAllowed = false
                )
            disabled.setSharing(true)
            disabled.record(AnalyticsMetric.onboardingStepWelcomeViewed)
            disabled.flush()
            disabled.clearPending()
            assertFalse(disabled.sharing.value)
            assertTrue(prefs.getBoolean("analytics.sharing", false))
            assertEquals("existing counters", prefs.getString("analytics.counts.v1", null))
        } finally {
            scope.cancel()
            prefs.edit().clear().commit()
        }
    }

    @Test fun paywallSequenceRejectsOutOfOrderAndRepeatedStages() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val prefs = context.getSharedPreferences("la2-test-" + UUID.randomUUID(), 0)
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
        try {
            val store = UsageStatistics(prefs, "invalid", scope)
            store.setSharing(true)
            store.record(AnalyticsMetric.paywallResultConfirmed)
            repeat(2) {
                store.record(AnalyticsMetric.paywallResultShown)
                store.record(AnalyticsMetric.paywallResultAvailable)
                store.record(AnalyticsMetric.paywallResultPurchaseStarted)
            }
            store.record(AnalyticsMetric.paywallResultConfirmed)
            store.record(AnalyticsMetric.paywallResultConfirmed)
            val counts = JSONObject(
                prefs.getString("analytics.counts.v1", "{}")!!
            ).getJSONObject("counts")
            assertEquals(4, counts.length())
            counts.keys().forEach { assertEquals(1, counts.getInt(it)) }
        } finally {
            scope.cancel()
            prefs.edit().clear().commit()
        }
    }

    @Test
    fun directSessionReplacementCannotRecoverAnotherAccountsFailure() {
        val args = androidx.test.platform.app.InstrumentationRegistry.getArguments()
        org.junit.Assume.assumeTrue(args.getString("had38Disposable") == "1")
        val instrumentation = InstrumentationRegistry.getInstrumentation()
        org.junit.Assume.assumeTrue(BuildConfig.CONVEX_URL == "http://127.0.0.1:3210")
        val app = instrumentation.targetContext.applicationContext as HadithlyApplication
        val prefs = app.getSharedPreferences("usageStatisticsFixture", 0)
        val first = com.hadithly.app.core.data.LibrarySyncSession("a", "H38_PRIVATE_first")
        val refresh = first.copy(id = "a2")
        val second = first.copy(id = "b", subject = "H38_PRIVATE_second")
        instrumentation.runOnMainSync {
            val sharing = app.analytics.sharing.value
            val key = "analytics.counts.v1"
            try {
                app.analytics.setSharing(true)
                app.analytics.record(AnalyticsMetric.translationResultFailed)
                val beforeFirstObservation = prefs.getString(key, null) ?: error("Missing counters")
                app.session.sessionChanged(first)
                assertEquals(beforeFirstObservation, prefs.getString(key, null))
                app.session.sessionChanged(refresh)
                val retained = prefs.getString(key, null) ?: error("Missing retained counters")
                assertTrue(retained.contains(AnalyticsMetric.translationResultFailed.wire))
                app.session.sessionChanged(second)
                assertFalse(prefs.contains(key))
                app.analytics.record(AnalyticsMetric.translationResultCache)
                app.session.sessionChanged(second.copy(id = "b2"))
                val state = prefs.getString(key, null) ?: error("Missing new counters")
                assertTrue(state.contains(AnalyticsMetric.translationResultCache.wire))
                assertFalse(state.contains("translation_recovered"))
                assertFalse(state.contains(AnalyticsMetric.translationResultFailed.wire))
                assertFalse(state.contains("H38_PRIVATE_"))
                app.session.sessionChanged(null)
                assertFalse(prefs.contains(key))
                app.analytics.setSharing(false)
                app.session.sessionChanged(first)
                app.session.sessionChanged(second)
                app.analytics.record(AnalyticsMetric.translationResultCache)
                assertFalse(app.analytics.sharing.value)
                assertFalse(prefs.contains(key))
            } finally {
                app.session.sessionChanged(null)
                app.analytics.setSharing(sharing)
            }
        }
    }

    @Test
    fun withdrawalDuringRetryAndAccountChangeDiscardPriorCounts() = runBlocking {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val prefs = context.getSharedPreferences("la2-test-" + UUID.randomUUID(), 0)
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
        val bodies = java.util.concurrent.CopyOnWriteArrayList<String>()
        val endpoint = "https://test.convex.cloud"
        try {
            val original = UsageStatistics(prefs, endpoint, scope, transport = { _, bytes ->
                bodies.add(String(bytes))
                503
            })
            original.setSharing(true)
            original.record(AnalyticsMetric.restorationResultExact)
            original.flush()
            withTimeout(5000) {
                while (JSONObject(prefs.getString("analytics.counts.v1", "{}")!!)
                        .optJSONArray("queue")?.optJSONObject(0)?.optInt("attempts") != 2
                ) {
                    delay(20)
                }
            }
            original.setSharing(false)
            withTimeout(5000) {
                scope.coroutineContext.job.children.toList().joinAll()
            }
            assertFalse(prefs.contains("analytics.counts.v1"))
            val next = UsageStatistics(prefs, endpoint, scope, transport = { _, bytes ->
                bodies.add(String(bytes))
                204
            })
            assertFalse(next.sharing.value)
            next.setSharing(true)
            next.record(AnalyticsMetric.restorationResultExact)
            next.clearPending()
            next.record(AnalyticsMetric.readerOpenResultGuestOnline)
            next.flush()
            withTimeout(5000) {
                while (bodies.size < 2) delay(20)
            }
            assertTrue(bodies.first().contains(AnalyticsMetric.restorationResultExact.wire))
            assertFalse(bodies.last().contains(AnalyticsMetric.restorationResultExact.wire))
            assertTrue(bodies.last().contains(AnalyticsMetric.readerOpenResultGuestOnline.wire))
            assertEquals(2, bodies.size)
        } finally {
            scope.cancel()
            prefs.edit().clear().commit()
        }
    }

    @Test fun actualSerializedSummaryAndOptOutHaveNoContentOrAccountBinding() = runBlocking {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val prefs = context.getSharedPreferences("la2-test-" + UUID.randomUUID(), 0)
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
        val received = CompletableDeferred<JSONObject>()
        try {
            val statistics =
                UsageStatistics(prefs, "https://test.convex.cloud", scope, transport = { _, bytes ->
                    received.complete(JSONObject(String(bytes)))
                    204
                })
            statistics.setSharing(true)
            statistics.record(AnalyticsMetric.readerOpenResultGuestOnline)
            statistics.flush()
            val body = withTimeout(3000) { received.await() }
            assertEquals(
                setOf("version", "platform", "batchId", "hour", "counters"),
                body.keys().asSequence().toSet()
            )
            assertNotNull(UsageStatistics.validatedPayload(body, System.currentTimeMillis()))
            for (key in listOf(
                "text",
                "notes",
                "locale",
                "email",
                "token",
                "canonicalId",
                "properties"
            )) {
                val dirty = JSONObject(body.toString()).put(key, "PRIVATE_CANARY")
                assertNull(UsageStatistics.validatedPayload(dirty, System.currentTimeMillis()))
            }
            statistics.setSharing(false)
            assertFalse(prefs.contains("analytics.counts.v1"))
            statistics.record(AnalyticsMetric.onboardingCompletedGuest)
            assertFalse(prefs.contains("analytics.counts.v1"))
            assertFalse(UsageStatistics(prefs, "invalid", scope).sharing.value)
        } finally { scope.cancel(); prefs.edit().clear().commit() }
    }
    @Test fun expiryBudgetAndCatalogAreBounded() {
        val context = InstrumentationRegistry.getInstrumentation().targetContext
        val prefs = context.getSharedPreferences("la2-test-" + UUID.randomUUID(), 0)
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)
        var now = 3_600_000_000L
        try {
            val statistics = UsageStatistics(prefs, "invalid", scope, now = { now })
            statistics.setSharing(true)
            repeat(50) { statistics.record(AnalyticsMetric.restorationResultExact) }
            assertEquals(
                40,
                JSONObject(prefs.getString("analytics.counts.v1", "{}")!!).getInt("admitted")
            )
            assertEquals(11, statistics.clipped)
            now += 86_400_000L
            statistics.flush()
            assertFalse(
                prefs.getString("analytics.counts.v1", "")!!.contains("restoration_result.exact")
            )
            statistics.clearPending()
            assertFalse(prefs.contains("analytics.counts.v1"))
            assertEquals(
                10,
                AnalyticsMetric.entries.map {
                    it.wire.substringBefore('.')
                }.toSet().size
            )
            assertEquals(
                "kk",
                PreferencesStore.suggestedLanguage(listOf("de-DE", "kk-KZ", "en-US"))
            )
        } finally {
            scope.cancel()
            prefs.edit().clear().commit()
        }
    }
}
