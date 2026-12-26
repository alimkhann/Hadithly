package com.hadithly.app

import android.app.Application
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import com.clerk.api.Clerk
import com.clerk.api.network.serialization.ClerkResult
import com.google.firebase.FirebaseApp
import com.hadithly.app.core.data.CollectionProgressSummary
import com.hadithly.app.core.data.Collections
import com.hadithly.app.core.data.ConvexRepository
import com.hadithly.app.core.data.GuestDataStore
import com.hadithly.app.core.data.LibrarySync
import com.hadithly.app.core.data.SavedSafetyPreferences
import com.hadithly.app.core.data.UserLibraryModel
import com.hadithly.app.core.offline.DevelopmentContent
import com.hadithly.app.core.offline.GuestContinueAccess
import com.hadithly.app.core.offline.GuestLayeredContinueStore
import com.hadithly.app.core.offline.InstalledContentAccess
import com.hadithly.app.core.offline.LayeredContentClient
import com.hadithly.app.core.offline.OfflineManifest
import com.hadithly.app.core.offline.OfflineStore
import com.hadithly.app.core.offline.OfflineTranslationOverlayResponse
import com.hadithly.app.core.offline.PublishedContentCatalog
import com.hadithly.app.core.offline.PublishedContentProvider
import com.hadithly.app.core.offline.isLayeredNetworkUnavailable
import com.hadithly.app.core.preferences.PreferencesStore
import com.hadithly.app.core.preferences.ReaderPreferences
import com.hadithly.app.core.preferences.toWireMap
import com.hadithly.app.core.purchases.PurchaseManager
import com.hadithly.app.core.push.DevicePushProfile
import com.hadithly.app.core.push.PushNotificationManager
import com.hadithly.app.core.session.SessionManager
import com.hadithly.app.core.session.currentLibrarySession
import com.hadithly.app.core.settings.AppSettings
import com.hadithly.app.core.widgets.DailyWidgetRefresh
import com.hadithly.app.core.widgets.WidgetSnapshotStore
import com.hadithly.app.core.widgets.continueWidgetKey
import com.hadithly.app.features.widgets.guestContinueWidgetTarget
import com.hadithly.app.features.widgets.refreshContinueWidgets
import com.hadithly.app.features.widgets.refreshDailyWidgets
import java.time.ZoneId
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext

/**
 * Process-wide dependency graph. Views observe auth through Clerk flows;
 * personal data follows the Convex auth state, never Clerk's alone.
 */
class HadithlyApplication : Application() {

    val appScope = CoroutineScope(SupervisorJob() + Dispatchers.Main)

    private val dailyWidgetRefresh = DailyWidgetRefresh {
        dailyWidgetKey(preferences.preferences.value)
    }

    private fun dailyWidgetKey(preferences: ReaderPreferences) = DailyWidgetRefresh.Key(
        preferences.translationLocale,
        preferences.arabicVisible,
        preferences.translationVisible,
        ZoneId.systemDefault().id
    )

    internal fun observeDailyWidgetRefresh(
        preferences: ReaderPreferences
    ): DailyWidgetRefresh.Observation = dailyWidgetRefresh.observe(dailyWidgetKey(preferences))

    internal fun scheduleDailyWidgetRefresh(
        preferences: ReaderPreferences,
        offline: Boolean = false,
        observation: DailyWidgetRefresh.Observation? = null
    ): Job? {
        val key = dailyWidgetKey(preferences)
        val request = dailyWidgetRefresh.begin(key, offline, observation) ?: return null
        return appScope.launch {
            try {
                finishDailyWidgetRefresh(request, offline)
            } finally {
                dailyWidgetRefresh.finish(request)
            }
        }
    }

    private suspend fun finishDailyWidgetRefresh(
        request: DailyWidgetRefresh.Request,
        offline: Boolean
    ) {
        if (!dailyWidgetRefresh.isCurrent(request)) return
        val key = request.key
        val result = if (offline) {
            null
        } else {
            runCatching {
                repository.getDailyWidgetPayload(
                    key.locale,
                    key.arabicVisible,
                    key.translationVisible,
                    key.timezone
                )
            }
        }
        (result?.exceptionOrNull() as? CancellationException)?.let { throw it }
        currentCoroutineContext().ensureActive()
        val written = dailyWidgetRefresh.complete(request) {
            val store = WidgetSnapshotStore(this)
            if (result == null || result.isFailure) {
                store.markDailyOffline(key)
            } else {
                val payload = result.getOrNull()
                if (payload == null || key.matches(payload)) store.saveDaily(payload)
            }
        }
        if (written) {
            appScope.launch { refreshDailyWidgets(this@HadithlyApplication) }
        }
    }

    lateinit var settings: AppSettings
        private set
    lateinit var analytics: com.hadithly.app.core.analytics.UsageStatistics
        private set
    lateinit var preferences: PreferencesStore
        private set
    lateinit var readerPages: com.hadithly.app.core.data.ReaderPageContentStore
        private set
    lateinit var repository: ConvexRepository
        private set
    lateinit var guestData: GuestDataStore
        private set
    internal lateinit var guestContinue: GuestContinueAccess
        private set
    lateinit var library: UserLibraryModel
        private set
    lateinit var librarySync: LibrarySync
        private set
    lateinit var readerExperience: com.hadithly.app.core.preferences.ReaderExperiencePreferences
        private set
    lateinit var savedSafety: SavedSafetyPreferences
        private set
    lateinit var session: SessionManager
        private set
    lateinit var push: PushNotificationManager
        private set
    lateinit var purchases: PurchaseManager
        private set
    lateinit var offline: OfflineStore
        private set
    private var widgetProgressSummaries: Map<String, CollectionProgressSummary> = emptyMap()

    override fun onCreate() {
        super.onCreate()
        com.hadithly.app.core.diagnostics.CrashReporting.initialize(this)
        java.io.File(filesDir, "evidenceDrafts").listFiles()?.forEach { file ->
            if (System.currentTimeMillis() - file.lastModified() > 7L * 24 * 60 * 60 * 1000) file.delete()
        }
        sharedInstance = this
        val publishableKey = BuildConfig.CLERK_PUBLISHABLE_KEY
        check(!publishableKey.startsWith("PLACEHOLDER")) {
            "Missing CLERK_PUBLISHABLE_KEY. Copy android/secrets.properties.example to android/secrets.properties."
        }
        Clerk.initialize(context = this, publishableKey = publishableKey)
        if (BuildConfig.FIREBASE_CONFIGURED) FirebaseApp.initializeApp(this)
        purchases = PurchaseManager(this, BuildConfig.REVENUECAT_API_KEY, appScope)

        settings = AppSettings(this)
        val sharedPreferences = getSharedPreferences("hadithly", MODE_PRIVATE)
        val analyticsFixture = (BuildConfig.DEBUG || BuildConfig.AUTOMATION) &&
            BuildConfig.CONVEX_URL == "http://127.0.0.1:3210"
        analytics = com.hadithly.app.core.analytics.UsageStatistics(
            getSharedPreferences(
                if (analyticsFixture) "usageStatisticsFixture" else "usageStatistics",
                MODE_PRIVATE
            ),
            BuildConfig.CONVEX_URL,
            appScope,
            collectionAllowed = analyticsFixture || (!BuildConfig.DEBUG && !BuildConfig.AUTOMATION)
        )
        purchases.analytics = analytics
        preferences =
            PreferencesStore(
                sharedPreferences,
                resources.configuration.locales.let { locales ->
                    (
                        0 until
                            locales.size()
                        ).map { locales[it].toLanguageTag() }
                }
            )
        preferences.automaticTranslationAudienceKnown = {
            Clerk.isInitialized.value &&
                (currentLibrarySession() != null || (Clerk.session == null && Clerk.user == null))
        }
        preferences.refreshAutomaticTranslationAudience()
        appScope.launch {
            combine(Clerk.sessionFlow, Clerk.userFlow, Clerk.isInitialized) { _, _, _ ->
                Unit
            }.collect {
                preferences.refreshAutomaticTranslationAudience()
            }
        }
        savedSafety = SavedSafetyPreferences(sharedPreferences)
        readerExperience =
            com.hadithly.app.core.preferences.ReaderExperiencePreferences(sharedPreferences)
        repository = ConvexRepository(this)
        readerPages = com.hadithly.app.core.data.ReaderPageContentStore { request ->
            repository.getReaderPage(
                request.collection,
                request.volume,
                request.index,
                request.target
            )
        }
        purchases.verifyBackendAccess = { repository.refreshSubscriptionAccess(it) }
        guestData = GuestDataStore(this)
        guestContinue = GuestContinueAccess(
            GuestLayeredContinueStore(noBackupFilesDir, repository.namespace),
            appScope,
            isConfirmedGuest = { Clerk.isInitialized.value && Clerk.session == null }
        )
        appScope.launch {
            combine(Clerk.sessionFlow, Clerk.isInitialized) { _, _ -> Unit }.collect {
                guestContinue.authChanged()
            }
        }
        appScope.launch {
            try {
                guestData.clearAbandonedOutcomeExports()
            } catch (
                cancelled: CancellationException
            ) {
                throw cancelled
            } catch (
                _: Exception
            ) { /* Export retries cleanup before creating an artifact. */ }
        }
        librarySync = LibrarySync(guestData, repository, appScope, ::currentLibrarySession)
        library =
            UserLibraryModel(repository, guestData, appScope, librarySync, ::currentLibrarySession)
        librarySync.onOwnerChange = { library.refresh() }
        librarySync.onPartitionChange = library::partitionChanged
        appScope.launch {
            com.hadithly.app.features.widgets.observePremiumWidgetAppearance(
                this@HadithlyApplication
            )
        }
        appScope.launch {
            com.hadithly.app.features.widgets.observePaidWidgetGrant(this@HadithlyApplication)
        }
        // W2: widgets receive a bounded display snapshot only. The private
        // R1 position stays in the library and is resolved after a generic tap.
        appScope.launch {
            combine(library.progress, guestContinue.entry, Clerk.isInitialized) { _, _, _ -> Unit }
                .collect { updateContinueWidgetSnapshot() }
        }
        appScope.launch(Dispatchers.IO) {
            while (true) {
                try {
                    repository.subscribe<List<CollectionProgressSummary>>("library:listCollectionProgressSummaries").collect { summaries ->
                        widgetProgressSummaries = summaries.associateBy { it.collectionSlug }
                        updateContinueWidgetSnapshot()
                    }
                } catch (cancelled: CancellationException) {
                    throw cancelled
                } catch (_: Exception) {
                    // The cached widget stays usable while Convex reconnects.
                    delay(5_000)
                }
            }
        }
        push = PushNotificationManager(
            context = this,
            repository = repository,
            scope = appScope,
            isSignedIn = { currentLibrarySession() != null },
            deviceProfile = {
                val current = preferences.preferences.value
                DevicePushProfile(
                    timezoneId = PushNotificationManager.timezoneId(),
                    uiLocale = current.uiLocale,
                    translationLocale = current.translationLocale,
                )
            },
        )
        val connectivity = getSystemService(ConnectivityManager::class.java)
        offline = OfflineStore(
            root = java.io.File(filesDir, "offline"),
            isWifiConnected = {
                connectivity?.getNetworkCapabilities(connectivity.activeNetwork)
                    ?.hasTransport(NetworkCapabilities.TRANSPORT_WIFI) == true
            },
            appVersion = BuildConfig.VERSION_NAME,
            chunkDirectory = java.io.File(cacheDir, "reading-cache"),
            contentControlPlane = BuildConfig.CONVEX_URL,
            publishedContentProvider = PublishedContentProvider(
                catalog = { after ->
                    withContext(Dispatchers.IO) {
                        repository.subscribe<PublishedContentCatalog>(
                            "contentReleases:listPublishedCatalog",
                            buildMap {
                                if (after != null) put("after", after)
                                if (BuildConfig.PROTECTED_CORPUS_ENABLED) {
                                    put(
                                        "accountRestricted",
                                        true
                                    )
                                }
                            }
                        ).first()
                    }
                },
                manifest = { slug ->
                    withContext(Dispatchers.IO) {
                        repository.subscribe<OfflineManifest?>(
                            "contentReleases:getPublishedManifest",
                            buildMap {
                                put("collectionSlug", slug)
                                if (BuildConfig.PROTECTED_CORPUS_ENABLED) {
                                    put(
                                        "accountRestricted",
                                        true
                                    )
                                }
                            }
                        ).first()
                    }
                },
                installedAccess = { slug, version ->
                    repository.subscribe<InstalledContentAccess?>(
                        "contentReleases:getInstalledAccess",
                        buildMap {
                            put("collectionSlug", slug)
                            put("contentVersion", version)
                            if (BuildConfig.PROTECTED_CORPUS_ENABLED) put("accountRestricted", true)
                        }
                    )
                },
                translationOverlay = { slug, version, locale, knownVersion ->
                    val arguments = buildMap {
                        put("collectionSlug", slug)
                        put("contentVersion", version)
                        put("locale", locale)
                        if (knownVersion != null) put("knownVersion", knownVersion)
                    }
                    repository.subscribe<OfflineTranslationOverlayResponse>(
                        "v2TranslationOverlays:download",
                        arguments
                    ).first()
                },
                accountSubject = {
                    currentLibrarySession()?.subject.takeIf { BuildConfig.PROTECTED_CORPUS_ENABLED }
                },
                accountToken = { subject ->
                    val session = currentLibrarySession()
                    if (!BuildConfig.PROTECTED_CORPUS_ENABLED || session?.subject != subject) {
                        null
                    } else {
                        val result = Clerk.auth.getToken()
                        if (currentLibrarySession() == session &&
                            result is ClerkResult.Success
                        ) {
                            result.value
                        } else {
                            null
                        }
                    }
                }
            ),
            manifestProvider = { locale -> repository.getOfflineManifests(locale) },
            developmentManifestProvider = if (BuildConfig.DEBUG &&
                DevelopmentContent.isLocalBackend(BuildConfig.CONVEX_URL)
            ) {
                {
                    withContext(Dispatchers.IO) {
                        repository.subscribe<OfflineManifest?>(
                            "offlineDumps:getDevelopmentContentManifest"
                        ).first()
                    }
                }
            } else {
                null
            },
            ioScope = appScope,
            layeredLocalApi = BuildConfig.CONVEX_URL.takeIf { BuildConfig.DEBUG },
            layeredHostedApi = BuildConfig.CONVEX_URL.takeIf { it.startsWith("https://") },
            layeredDevelopmentAccountApi = BuildConfig.CONVEX_URL.takeIf {
                LayeredContentClient.permitsDevelopmentAccount(
                    it,
                    BuildConfig.DEBUG,
                    BuildConfig.AUTOMATION,
                    BuildConfig.PROTECTED_CORPUS_ENABLED || BuildConfig.LOCAL_QA_KEY.isNotEmpty(),
                    BuildConfig.CLERK_PUBLISHABLE_KEY
                )
            },
            currentLayeredSession = ::currentLibrarySession,
            layeredToken = { subject ->
                val session = currentLibrarySession()
                if (session?.subject != subject) {
                    null
                } else {
                    val result = Clerk.auth.getToken()
                    if (currentLibrarySession() != session) {
                        null
                    } else {
                        when (result) {
                            is ClerkResult.Success -> result.value
                            is ClerkResult.Failure -> {
                                result.throwable?.takeIf(::isLayeredNetworkUnavailable)?.let {
                                    throw it
                                }
                                null
                            }
                        }
                    }
                }
            }
        )
        for ((slug, _) in Collections.all + (DevelopmentContent.SLUG to DevelopmentContent.NAME)) {
            offline.analytics = analytics
            offline.setAnchorProvider(slug) { offlineAnchors(slug) }
        }
        offline.publishedAnchorProvider = ::offlineAnchors
        session = SessionManager(
            context = this,
            scope = appScope,
            preferences = preferences,
            repository = repository,
            guestData = guestData,
            library = library,
            sync = librarySync,
            push = push,
            purchases = purchases,
            onAccountChanged = {
                guestContinue.authChanged()
                offline.layeredAccountChanged()
                if (!BuildConfig.PROTECTED_CORPUS_ENABLED) {
                    appScope.launch { offline.refreshContentCatalog() }
                }
            }
        )
        session.start()
        push.start()
        appScope.launch {
            combine(offline.revision, preferences.readingProfileRevision) { _, _ -> Unit }.collect {
                refreshContinueWidgets(this@HadithlyApplication)
            }
        }
        appScope.launch {
            WidgetSnapshotStore(
                this@HadithlyApplication
            ).observeContinueExcerpt().collectLatest { excerpt ->
                val deadline = excerpt?.expiresAt ?: return@collectLatest
                if (deadline >
                    System.currentTimeMillis()
                ) {
                    delay((deadline - System.currentTimeMillis()).coerceAtLeast(0))
                }
                refreshContinueWidgets(this@HadithlyApplication)
            }
        }
        appScope.launch { updateContinueWidgetSnapshot() }
        if (BuildConfig.PROTECTED_CORPUS_ENABLED) {
            appScope.launch {
                combine(Clerk.sessionFlow, repository.authState) { _, _ -> Unit }.collectLatest {
                    offline.publishedAccountChanged()
                    offline.refreshContentCatalog()
                }
            }
        }

        // Explicit preference changes sync to Convex while signed in; while
        // signed out they stay device-local and merge on the next sign-in.
        preferences.onPreferencesChanged = { updated ->
            appScope.launch { updateContinueWidgetSnapshot() }
            scheduleDailyWidgetRefresh(updated)
            val capturedSession = currentLibrarySession()
            val context = runCatching { librarySync.captureWriteContext() }.getOrNull()
            if (capturedSession != null && context != null) {
                appScope.launch {
                    if (currentLibrarySession() != capturedSession) return@launch
                    runCatching { repository.updateReaderPreferences(updated.toWireMap(includeTranslationFont = preferences.translationFontSyncSession == capturedSession), librarySync.capability(context)) }
                    if (currentLibrarySession() != capturedSession) return@launch
                    // N1: a locale change must also reach this device's push
                    // row so the next notification uses the new translation.
                    runCatching { push.syncToken() }
                }
            }
        }
    }

    fun isSignedIn(): Boolean = currentLibrarySession() != null

    /**
     * Canonical ids the O2 activation gate must find in a replacement dump
     * before the pointer flips: every Saved hadith (`sunnah_now` is the only
     * provider writing Saved rows today) plus every stored R1 position
     * anchor for the collection.
     */
    private suspend fun updateContinueWidgetSnapshot() = withContext(Dispatchers.Main.immediate) {
        if (!::offline.isInitialized || !Clerk.isInitialized.value) return@withContext
        val locale = preferences.preferences.value.uiLocale
        val scope = library.actionScope
        val entry = library.continueReading.takeIf {
            library.isActionCurrent(scope) && it?.position != null
        }
        val guest = guestContinueWidgetTarget(guestContinue.entry.value)
        val measuredAt = guest?.guestPosition?.updatedAt
        val store = WidgetSnapshotStore(this@HadithlyApplication)
        val widgetScope = com.hadithly.app.features.activity.currentReadingWidgetScope(
            this@HadithlyApplication
        )
        // Never expose a previous session; wait for positively known scope before pruning.
        if (widgetScope != null &&
            store.continueExcerpt()?.scope?.let { it != widgetScope } == true
        ) {
            store.saveContinueExcerpt(null)
        }
        if (guest != null && measuredAt != null &&
            measuredAt.toDouble() > (entry?.updatedAt ?: 0.0)
        ) {
            store.saveGuestContinue(
                com.hadithly.app.features.library.collectionDisplayTitle(
                    guest.guestPosition?.collectionId.orEmpty(),
                    guest.name
                ),
                locale,
                measuredAt,
                widgetScope,
                guest.guestPosition?.continueWidgetKey(),
                guest.guestPosition?.collectionId
            )
        } else {
            val ordinal = entry?.hadith?.hadithNumber?.toDoubleOrNull()
            val total = entry?.let { widgetProgressSummaries[it.collectionSlug]?.totalHadiths }
            store.saveContinue(
                entry,
                locale,
                if (ordinal != null && total != null && total > 0) {
                    (ordinal / total).coerceIn(0.0, 1.0)
                } else {
                    null
                },
                ordinal?.toInt(),
                total?.toInt(),
                widgetScope
            )
        }
        com.hadithly.app.features.widgets.scheduleContinueExcerptExpiry(
            this@HadithlyApplication,
            store.continueExcerpt()?.expiresAt
        )
        refreshContinueWidgets(this@HadithlyApplication)
    }

    private fun offlineAnchors(slug: String): Set<String> {
        if (!::library.isInitialized) return emptySet()
        val anchors = mutableSetOf<String>()
        val content = offline.installedCuratedManifest(slug)
        fun canonicalId(collectionSlug: String, hadithNumber: String?): String? {
            if (collectionSlug != slug || hadithNumber.isNullOrBlank()) return null
            if (content != null) {
                return content.chunks.firstOrNull {
                    it.number == hadithNumber
                }?.canonicalId
            }
            return "sunnah_now:$slug:$hadithNumber"
        }
        for (item in library.savedItems.value) {
            canonicalId(item.hadith?.collectionSlug ?: "", item.hadith?.hadithNumber)?.let { anchors.add(it) }
        }
        for (list in listOf(library.bookmarks.value, library.favorites.value, library.notes.value)) {
            for (entry in list) {
                canonicalId(entry.hadith?.collectionSlug ?: "", entry.hadith?.hadithNumber)?.let { anchors.add(it) }
            }
        }
        for (entry in library.progress.value) {
            if (entry.collectionSlug != slug) continue
            val position = entry.position
            if (position != null) {
                if (content != null) {
                    canonicalId(slug, position.anchor.providerHadithId)?.let { anchors.add(it) }
                } else {
                    anchors.add(
                        "${position.anchor.provider}:$slug:${position.anchor.providerHadithId}"
                    )
                }
            } else {
                canonicalId(slug, entry.hadith?.hadithNumber)?.let { anchors.add(it) }
            }
        }
        return anchors
    }

    companion object {
        @Volatile
        private var sharedInstance: HadithlyApplication? = null

        fun instance(): HadithlyApplication =
            sharedInstance ?: error("HadithlyApplication not created yet")
    }
}
