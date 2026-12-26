package com.hadithly.app.core.offline

import com.hadithly.app.core.data.AuthenticityClaim
import com.hadithly.app.core.data.CollectionOutlineResult
import com.hadithly.app.core.data.CuratedTranslationState
import com.hadithly.app.core.data.OutlineChapter
import com.hadithly.app.core.data.OutlineVolume
import com.hadithly.app.core.data.ReaderHadith
import com.hadithly.app.core.data.ReaderPageResult
import com.hadithly.app.core.data.ReadingPosition
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.delay
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.coroutines.yield
import kotlinx.serialization.ExperimentalSerializationApi
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.decodeFromStream
import java.io.File
import java.io.RandomAccessFile
import java.nio.file.Files
import java.nio.file.StandardCopyOption

private const val ROLLBACK_UNAVAILABLE = "The previous edition is unavailable."

@Serializable
data class OfflineManifestsResponse(
    val bases: List<OfflineManifest> = emptyList(),
    val packs: List<OfflineManifest> = emptyList(),
)

/**
 * O2 download manager. Owns the on-disk layout, the device-local registry,
 * and the verify → stage → migrate-check → activate pipeline:
 *
 *     <root>/<slug>/base/<od1-hex>/dump.json (+ manifest.json)
 *     <root>/<slug>/pack-<locale>/<od1-hex>/pack.json (+ manifest.json)
 *     <root>/registry.json
 *
 * The reader only ever touches the registry's `activeBase` pointer. Every
 * mutation is idempotent: re-running boot, refresh, download, activation, or
 * deletion converges to the same end state, and a crash at any point leaves
 * the previous version usable. Mirrors the iOS `OfflineStore`.
 */
class OfflineStore(
    private val root: File,
    private val transport: OfflineDownloadTransport = HttpOfflineTransport(),
    private val appVersion: String = "0.1.0",
    private val manifestProvider: (suspend (String?) -> OfflineManifestsResponse)? = null,
    private val developmentManifestProvider: (suspend () -> OfflineManifest?)? = null,
    private val chunkDirectory: File = File(root, "reading-cache"),
    private val contentControlPlane: String? = null,
    private val publishedContentProvider: PublishedContentProvider? = null,
    private val ioScope: CoroutineScope = CoroutineScope(SupervisorJob() + Dispatchers.Main),
    layeredLocalApi: String? = null,
    private val layeredHostedApi: String? = null,
    private val layeredDevelopmentAccountApi: String? = null,
    private val isWifiConnected: () -> Boolean = { false },
    private val currentLayeredSession: () -> com.hadithly.app.core.data.LibrarySyncSession? = {
        null
    },
    private val layeredToken: suspend (String) -> String? = { null }
) {
    var analytics: com.hadithly.app.core.analytics.UsageStatistics? = null
    private var developmentRefreshGeneration = 0
    private var publishedCollections: List<PublishedContentCollection> = emptyList()
    private var catalogCursor: String? = null
    private class CatalogRequest(val account: String?)
    private var catalogRequest: CatalogRequest? = null
    private val layeredGuestClient = layeredLocalApi?.let(LayeredContentClient::local)
    private var layeredClient = layeredGuestClient
    private val layeredDirectory = layeredLocalApi?.takeIf { layeredClient != null }?.let {
        File(File(root, "layered"), LayeredContent.digest(it.encodeToByteArray()))
    }
    private var layeredInstallation = layeredDirectory?.let { LayeredInstallation(it, appVersion) }
    private var layeredCatalogFile = layeredDirectory?.let { File(it, "catalog") }
    private var layeredSession: com.hadithly.app.core.data.LibrarySyncSession? = null
    private var publisherTopicAccountEpoch = java.util.UUID.randomUUID().toString()
    private val layeredScopeIsCurrent: Boolean
        get() = !waitsForLayeredAccount || layeredSession == currentLayeredSession()
    private var layeredCatalog = readLayeredCatalog(layeredCatalogFile)

    private fun readLayeredCatalog(file: File?) = file?.takeIf {
        it.length() in 1L..(256L * 1024)
    }?.let {
        runCatching {
            LayeredContent.json.decodeFromString<List<LayeredCatalogPage.Item>>(it.readText())
                .filter { item ->
                    layeredClient?.permitsSubject(item.protectedAccountSubject) == true
                }
        }.getOrNull()
    }.orEmpty()
    var layeredCursor: String? = null
        private set
    internal var layeredCatalogOffline = false
        private set
    private var catalogLoaded = false
    private var layeredCatalogRequest: Any? = null
    private var loadedRetainedCollections = false
    private val installedLayered = mutableMapOf<String, LayeredSelection>()
    private val layeredRollback = mutableSetOf<String>()
    private val layeredTranslations =
        mutableMapOf<String, List<LayeredInstallation.InstalledTranslation>>()
    var retainedLayeredCollections: List<Pair<String, String>> = emptyList()
        private set
    private val layeredRuns = mutableMapOf<String, Job>()
    private val layeredProgress = mutableMapOf<String, OfflineCollectionStatus>()
    private data class LayeredRequest(
        val locale: String?,
        val arabic: String?,
        val translation: String?
    )
    private val layeredRequests = mutableMapOf<String, LayeredRequest>()
    private val layeredStopped = mutableMapOf<String, OfflineCollectionStatus>()

    internal fun layeredAccountChanged() {
        val api = layeredHostedApi ?: layeredDevelopmentAccountApi ?: return
        val session = currentLayeredSession()
        if (layeredSession == session) return
        layeredSession = session
        publisherTopicAccountEpoch = java.util.UUID.randomUUID().toString()
        catalogLoaded = false
        layeredCatalog = emptyList()
        layeredCatalogOffline = false
        layeredCursor = null
        layeredCatalogRequest = null
        loadedRetainedCollections = false
        installedLayered.clear()
        layeredRollback.clear()
        layeredTranslations.clear()
        retainedLayeredCollections = emptyList()
        layeredRuns.values.toList().forEach { it.cancel() }
        layeredRuns.clear()
        layeredProgress.clear()
        layeredRequests.clear()
        layeredStopped.clear()
        layeredClient = null
        layeredInstallation = null
        layeredCatalogFile = null
        if (session == null && layeredGuestClient != null) {
            layeredClient = layeredGuestClient
            layeredInstallation = layeredDirectory?.let { LayeredInstallation(it, appVersion) }
            layeredCatalogFile = layeredDirectory?.let { File(it, "catalog") }
            layeredCatalog = readLayeredCatalog(layeredCatalogFile)
        } else if (session != null) {
            val subject = session.subject
            val account = LayeredContentClient.Account(subject, {
                currentLayeredSession() == session
            }) {
                layeredToken(subject)
            }
            layeredClient = if (api == layeredDevelopmentAccountApi) {
                LayeredContentClient.developmentAccount(api, account)
            } else {
                LayeredContentClient.hosted(api, account)
            }
            if (layeredClient != null) {
                val namespace = LayeredContent.digest(("$api|$subject").encodeToByteArray())
                val directory = File(File(root, "layered"), namespace)
                layeredInstallation = LayeredInstallation(directory, appVersion)
                layeredCatalogFile = File(directory, "catalog")
                layeredCatalog = readLayeredCatalog(layeredCatalogFile)
            }
        }
        changed()
    }
    private val publishedManifests = mutableMapOf<String, OfflineManifest>()
    private val publisherManifestsRefreshedSinceCatalog = mutableSetOf<String>()
    private val deniedVersions = mutableSetOf<String>()
    private val publishedRefreshGenerations = mutableMapOf<String, Int>()
    var publishedAnchorProvider: ((String) -> Set<String>)? = null
    var developmentManifest: OfflineManifest? = null
        private set
    private val json = Json { ignoreUnknownKeys = true }
    private val maxOverlayBytes = 512 * 1024
    private val overlaySyncs = mutableSetOf<File>()

    private val _revision = MutableStateFlow(0L)
    /** Bumped on every registry/progress change so Compose recomposes. */
    val revision: StateFlow<Long> = _revision

    private val _progress = MutableStateFlow(emptyMap<String, Double>())
    val progress: StateFlow<Map<String, Double>> = _progress

    @Volatile
    private var registry: OfflineRegistry = OfflineRegistry()
    private var bases: Map<String, OfflineManifest> = emptyMap()
    private var packs: Map<String, OfflineManifest> = emptyMap()
    /**
     * One live run per collection: starting a second collection must never
     * cancel the first. A single shared job meant only one collection could
     * download at a time.
     */
    private var runJobs: MutableMap<String, Job> = mutableMapOf()
    private var runGenerations: MutableMap<String, Int> = mutableMapOf()
    private var dumpCache: MutableMap<String, CachedDump> = mutableMapOf()

    private class CachedDump(val dump: OfflineBaseDump) {
        private data class VolumePages(
            val volumeId: String?,
            val chunks: List<List<OfflineDumpHadith>>
        )

        @Volatile
        private var lastPages: VolumePages? = null

        fun pages(volumeId: String?): List<List<OfflineDumpHadith>>? =
            lastPages?.takeIf { it.volumeId == volumeId }?.chunks

        fun rememberPages(volumeId: String?, chunks: List<List<OfflineDumpHadith>>) {
            if (dump.schemaVersion == 1.0) {
                lastPages = VolumePages(volumeId, chunks)
            }
        }
    }
    private var packCache: MutableMap<String, OfflineTranslationPack> = mutableMapOf()
    private val anchorProviders: MutableMap<String, () -> Set<String>> = mutableMapOf()
    var lastError: String? = null
        private set

    init {
        root.mkdirs()
        if (developmentManifestProvider != null) {
            developmentManifest = runCatching {
                json.decodeFromString<OfflineManifest>(developmentManifestFile.readText()).also {
                    OfflineDumps.validateManifest(it)
                    require(it.schemaVersion == 2.0 && it.chunks.isNotEmpty())
                }
            }.getOrNull()
            developmentManifest?.let { bases = bases + (DevelopmentContent.SLUG to it) }
        }
        if (publishedContentProvider != null) {
            publishedCollections = runCatching {
                json.decodeFromString<List<PublishedContentCollection>>(
                    publishedCatalogFile.readText()
                )
            }.getOrDefault(emptyList())
        }
        loadRegistry()
        reconcile()
    }

    private fun changed() {
        _revision.value += 1
    }

    // MARK: - Registry persistence (atomic)

    private fun registryFile(): File = File(root, "registry.json")

    private fun registryBackupFile() = File(root, "registry.backup.json")

    private fun loadRegistry() {
        val file = registryFile()
        readRegistry(file)?.let {
            registry = it
            return
        }
        if (file.exists()) {
            file.renameTo(File(root, "registry.corrupt-${java.util.UUID.randomUUID()}"))
        }
        readRegistry(registryBackupFile())?.let {
            registry = it
            return
        }
        registry = OfflineRegistry()
        rebuildRegistryByScanning()
    }

    private fun readRegistry(file: File): OfflineRegistry? = runCatching {
        json.decodeFromString<OfflineRegistry>(file.readText())
            .takeIf { it.version == OfflineRegistry.CURRENT_VERSION }
    }.getOrNull()

    private fun saveRegistry(): Boolean = runCatching {
        val data = json.encodeToString(OfflineRegistry.serializer(), registry).encodeToByteArray()
        writeAtomically(registryFile(), data)
        runCatching { writeAtomically(registryBackupFile(), data) }
            .onFailure { registryBackupFile().delete() }
    }.isSuccess

    private fun updateRecord(slug: String, update: (OfflineCollectionRecord) -> OfflineCollectionRecord) {
        val current = registry.collections[slug] ?: OfflineCollectionRecord()
        registry = registry.copy(collections = registry.collections + (slug to update(current)))
        saveRegistry()
        changed()
    }

    fun recordFor(slug: String): OfflineCollectionRecord =
        registry.collections[slug] ?: OfflineCollectionRecord()

    fun isWifiOnly(): Boolean = registry.wifiOnly

    fun setWifiOnly(value: Boolean) {
        registry = registry.copy(wifiOnly = value)
        if (!value && lastError == "Wi-Fi only") lastError = null
        saveRegistry()
        changed()
    }

    fun lastManifestCheck(): Double? = registry.lastManifestCheck

    /** Test and preview support: swaps cached manifests without network. */
    fun noteManifests(bases: List<OfflineManifest>, packs: List<OfflineManifest> = emptyList()) {
        this.bases = bases.associateBy { it.collectionSlug }
        this.packs = packs.associateBy { OfflineModels.packKey(it.collectionSlug, it.locale ?: "") }
        changed()
    }

    private fun rebuildRegistryByScanning() {
        val slugs = root.listFiles()?.filter { it.isDirectory } ?: return
        for (slugDir in slugs) {
            val slug = slugDir.name
            if (!slug.matches(Regex("^[a-z][a-z0-9-]{1,31}$"))) continue
            val baseRoot = File(slugDir, "base")
            val versions = baseRoot.listFiles()?.filter { it.isDirectory } ?: continue
            var newest: Pair<String, Double>? = null
            for (versionDir in versions) {
                val dumpFile = File(versionDir, "dump.json")
                if (!dumpFile.isFile) continue
                val dump = runCatching {
                    json.decodeFromString<OfflineBaseDump>(dumpFile.readText())
                }.getOrNull() ?: continue
                if (dump.schemaVersion != 1.0) continue
                runCatching { OfflineDumps.validateBaseDump(dump) }.onFailure { continue }
                if (newest == null || dump.generatedAt > newest.second) {
                    newest = dump.contentVersion to dump.generatedAt
                }
            }
            val found = newest ?: continue
            updateRecord(slug) {
                it.copy(activeBase = found.first, activeBaseGeneratedAt = found.second)
            }
        }
    }

    // MARK: - Boot reconciliation (idempotent)

    /**
     * Convergent startup: orphan `.tmp` files without a download record are
     * removed; interrupted downloads become paused; staged entries without
     * their manifest pairing are dropped. The active pointer is never
     * touched here.
     */
    fun reconcile() {
        val slugs = root.listFiles()?.filter { it.isDirectory } ?: return
        var touched = false
        for (slugDir in slugs) {
            val slug = slugDir.name
            if (!slug.matches(Regex("^[a-z][a-z0-9-]{1,31}$"))) continue
            val record = recordFor(slug)
            val download = record.download
            if (download != null) {
                when (OfflineDownloadState.fromWire(download.state)) {
                    OfflineDownloadState.QUEUED,
                    OfflineDownloadState.DOWNLOADING,
                    OfflineDownloadState.VERIFYING,
                    -> {
                        updateRecord(slug) {
                            it.copy(download = download.copy(state = OfflineDownloadState.PAUSED.wire, reason = null))
                        }
                        touched = true
                    }
                    OfflineDownloadState.PAUSED, OfflineDownloadState.FAILED -> Unit
                }
            } else {
                slugDir.walkTopDown().filter { it.isFile && it.extension == "tmp" }.forEach { it.delete() }
            }
            if (record.stagedBase != null &&
                stagedManifest(slug, "base", record.stagedBase, null) == null
            ) {
                updateRecord(slug) { it.copy(stagedBase = null) }
                touched = true
            }
            val badPacks = record.stagedPacks.filter { (locale, version) ->
                stagedManifest(slug, "pack", version, locale) == null
            }.keys
            if (badPacks.isNotEmpty()) {
                updateRecord(slug) { it.copy(stagedPacks = it.stagedPacks - badPacks) }
                touched = true
            }
        }
        if (touched) changed()
    }

    // MARK: - Manifests

    /**
     * Manifest fetches share the reader's bounded-wait discipline: a hung
     * subscription must surface "could not reach the server", never a
     * permanently queued download.
     */
    private val manifestTimeoutMs = 15_000L

    suspend fun refresh(translationLocale: String?) {
        refreshRetainedLayeredCollections()
        refreshLayeredCatalog()
        val provider = manifestProvider ?: return
        try {
            val response = withTimeout(manifestTimeoutMs) { provider(translationLocale) }
            bases = response.bases.associateBy { it.collectionSlug }
            developmentManifest?.let { bases = bases + (DevelopmentContent.SLUG to it) }
            bases = bases + publishedManifests
            refreshLegacyCatalog()
            packs = response.packs.associateBy {
                OfflineModels.packKey(it.collectionSlug, it.locale ?: translationLocale ?: "")
            }
            registry = registry.copy(lastManifestCheck = System.currentTimeMillis().toDouble())
            saveRegistry()
            lastError = null
            changed()
        } catch (error: Exception) {
            com.hadithly.app.core.diagnostics.CrashReporting.failure(com.hadithly.app.core.diagnostics.DiagnosticFailure.OfflineManifest)
            lastError = "Could not check for updates (${error.message?.take(120)}). Your downloads keep working offline."
            changed()
        }
    }

    private val developmentManifestFile: File get() = File(root, "development-content.json")

    private val publishedCatalogFile: File get() = File(root, "published-catalog.json")
    private val publishedAccountSubject: String?
        get() = publishedContentProvider?.accountSubject?.invoke()

    internal fun allowsPublishedAccount(manifest: OfflineManifest): Boolean =
        if (manifest.restrictedToAccount == true) {
            manifest.protectedAccountSubject?.let { it == publishedAccountSubject } == true
        } else {
            manifest.protectedAccountSubject == null
        }

    internal fun publishedAccountChanged() {
        publisherManifestsRefreshedSinceCatalog.clear()
        val foreignManifests = publishedManifests.filterValues { !allowsPublishedAccount(it) }.keys
        val foreignDownloads = registry.collections.filterValues { record ->
            record.download?.protectedAccountSubject?.let { it != publishedAccountSubject } == true
        }.keys
        (foreignManifests + foreignDownloads).forEach(::pause)
        publishedCollections = publishedCollections.filter {
            it.protectedAccountSubject == null ||
                it.protectedAccountSubject == publishedAccountSubject
        }
        changed()
    }

    fun curatedCollections(): List<Pair<String, String>> {
        val active = publishedCollections.filter {
            it.isAvailable &&
                (
                    it.protectedAccountSubject == null ||
                        it.protectedAccountSubject == publishedAccountSubject
                    )
        }
        val legacy = developmentManifest?.takeUnless { isPublishedCollection(it.collectionSlug) }
        val layered = layeredCatalog.filter {
            layeredScopeIsCurrent &&
                it.offlineAccessUntil > System.currentTimeMillis()
        }
            .map { it.collectionId to it.collectionName }
        val installed = installedLayered.mapNotNull { (slug, selection) ->
            if (layeredLibraryAvailability(slug, "ar")?.availableOffline == true) {
                slug to selection.arabic.manifest.collectionName
            } else {
                null
            }
        }
        return (
            active.map { it.collectionSlug to it.collectionName } + layered + installed +
                listOfNotNull(
                    legacy?.let {
                        it.collectionSlug to it.developmentDisplayName
                    }
                )
            ).distinctBy { it.first }
    }

    /** Metadata-only current exact guest receipt check; opening still verifies the passage/index. */
    internal fun guestLibraryPositionCurrent(receipt: GuestLayeredContinue): Boolean {
        if (!permitsLocalLayeredDiscovery || !layeredScopeIsCurrent || layeredSession != null ||
            currentLayeredSession() != null ||
            layeredInstallation?.isDenied(receipt.manifestSHA256) != false ||
            receipt.translation?.let {
                layeredInstallation?.isDenied(it.manifestSHA256) != false
            } ==
            true
        ) {
            return false
        }
        val now = System.currentTimeMillis()
        val installed = installedLayered[receipt.collectionId]
        if (installed != null && receipt.matchesBase(
                installed.arabic.manifest.collectionId,
                installed.arabic.manifest.edition.editionId,
                installed.arabic.access,
                now
            ) && installed.arabicContentSHA256 == receipt.arabicContentSHA256
        ) {
            return true
        }
        return layeredCatalog.any {
            it.protectedAccountSubject == null && it.offlineAccessUntil > now &&
                it.collectionId == receipt.collectionId && it.editionId == receipt.editionId &&
                it.manifestSHA256 == receipt.manifestSHA256
        }
    }

    fun isLayeredCollection(slug: String): Boolean = layeredScopeIsCurrent &&
        (
            layeredCatalog.any { it.collectionId == slug } || installedLayered.containsKey(
                slug
            ) ||
                retainedLayeredCollections.any { it.first == slug }
            )

    internal val usesAuthoritativeReaderCatalog: Boolean
        get() = publishedContentProvider != null || layeredGuestClient != null ||
            layeredHostedApi != null || layeredDevelopmentAccountApi != null

    internal val permitsLocalLayeredDiscovery: Boolean
        get() = layeredHostedApi == null && layeredClient != null

    private suspend fun loadLayeredCatalog(after: String?, pageLimit: Int = 8) {
        layeredAccountChanged()
        val client = layeredClient ?: return
        if (layeredCatalogRequest != null) return
        val request = Any()
        layeredCatalogRequest = request
        try {
            var cursor = after
            val visible = if (after == null) mutableListOf() else layeredCatalog.toMutableList()
            val seen = visible.mapTo(mutableSetOf()) { it.collectionId }
            for (pageNumber in 0 until pageLimit) {
                val page = client.catalog(cursor)
                val additions = page.items.filter { seen.add(it.collectionId) }
                visible.addAll(additions)
                require(page.next == null || page.next != cursor) {
                    "Layered catalog did not advance"
                }
                cursor = page.next
                if (additions.isNotEmpty() || cursor == null) break
            }
            if (layeredCatalogRequest !== request || !layeredScopeIsCurrent) return
            layeredCatalogOffline = false
            catalogLoaded = true
            layeredCursor = cursor
            layeredCatalog = visible
            val file = layeredCatalogFile ?: return
            withContext(Dispatchers.IO) {
                val bytes = LayeredContent.json.encodeToString(visible).encodeToByteArray()
                if (bytes.size <= 256 * 1024) {
                    file.parentFile?.mkdirs()
                    val pending = File(file.parentFile, "catalog.pending")
                    pending.writeBytes(bytes)
                    Files.move(
                        pending.toPath(),
                        file.toPath(),
                        StandardCopyOption.REPLACE_EXISTING,
                        StandardCopyOption.ATOMIC_MOVE
                    )
                }
            }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (error: Exception) {
            if (after == null && layeredCatalogRequest === request && layeredScopeIsCurrent &&
                isLayeredNetworkUnavailable(error)
            ) {
                layeredCatalogOffline = true
            }
        } finally {
            if (layeredCatalogRequest === request) layeredCatalogRequest = null
            changed()
        }
    }

    internal val waitsForLayeredAccount: Boolean
        get() = layeredHostedApi != null || layeredDevelopmentAccountApi != null

    internal suspend fun openGuestContinueReader(
        target: GuestLayeredContinue,
        offlineOnly: Boolean = false
    ): LayeredReaderSession? {
        layeredAccountChanged()
        if (layeredSession != null) return null
        val client = layeredClient ?: return null
        val installation = layeredInstallation ?: return null
        val locale = target.translation?.locale
        val digest = target.translation?.manifestSHA256
        val installed = installation.active(target.collectionId, locale, digest)?.takeIf {
            target.matchesBase(
                it.arabic.manifest.collectionId,
                it.arabic.manifest.edition.editionId,
                it.arabic.access,
                System.currentTimeMillis()
            )
        }
        var usingOfflineReceipt = offlineOnly
        val local = if (!offlineOnly && installed != null) {
            try {
                installation.reauthorize(
                    target.collectionId,
                    locale,
                    expectedArabic = target.manifestSHA256,
                    translationDigest = digest,
                    check = client::check
                ) ?: return null
            } catch (error: java.io.IOException) {
                if (!isLayeredNetworkUnavailable(error)) throw error
                usingOfflineReceipt = true
                installed
            }
        } else {
            installed
        }
        val remote = if (offlineOnly || local != null) {
            null
        } else {
            client.selection(
                target.collectionId,
                locale = null,
                expectedArabicDigest = target.arabicContentSHA256
            )
        }
        val selection = remote ?: local ?: return null
        client.requireCurrentAccount()
        if (client !== layeredClient || !layeredScopeIsCurrent ||
            selection.arabicContentSHA256 != target.arabicContentSHA256 ||
            !target.matchesBase(
                selection.arabic.manifest.collectionId,
                selection.arabic.manifest.edition.editionId,
                selection.arabic.access,
                System.currentTimeMillis()
            )
        ) {
            return null
        }
        if (remote == null && target.translation != null) {
            val layer = selection.translation ?: return null
            if (layer.access.protectedAccountSubject != null ||
                layer.manifest.edition.editionId != target.translation.editionId ||
                layer.manifest.edition.revision != target.translation.revision
            ) {
                return null
            }
        }
        if (remote?.translation != null) return null
        val base = selection.copy(translation = null)
        base.validate(target.collectionId, null, appVersion, System.currentTimeMillis())
        return LayeredReaderSession(
            base,
            installation,
            client,
            appVersion,
            source = if (usingOfflineReceipt) {
                LayeredReaderSession.Source.OFFLINE_RECEIPT
            } else {
                LayeredReaderSession.Source.REMOTE
            }
        )
    }

    internal suspend fun openRecentLayeredReader(
        position: ReadingPosition,
        locale: String?,
        preferredDigest: String?,
        stillGuest: () -> Boolean = { true }
    ): LayeredReaderSession? {
        layeredAccountChanged()
        val client = layeredGuestClient ?: return null
        val installation = layeredInstallation ?: return null
        fun guest() = permitsLocalLayeredDiscovery && layeredSession == null &&
            currentLayeredSession() == null && client === layeredClient &&
            installation === layeredInstallation && stillGuest()
        val slug = position.anchor.collectionSlug
        if (!guest() || installation.active(slug, null) != null) return null
        val recent = installation.recentWindow() ?: return null
        val base = recent.selection.arabic.access.manifestSHA256
        val pack = recent.selection.translation?.access?.manifestSHA256
        if (!guest() || preferredDigest != null && pack != preferredDigest) return null
        try {
            withContext(Dispatchers.IO) {
                recent.validate(position, locale, appVersion, System.currentTimeMillis())
            }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            return null
        }
        if (!guest()) return null
        val access = try {
            client.check(base, pack)
        } catch (error: java.io.IOException) {
            currentCoroutineContext().ensureActive()
            if (!isLayeredNetworkUnavailable(error)) return null
            if (!guest() || !installation.allowsRecent(recent)) return null
            return LayeredReaderSession(
                recent.selection,
                installation,
                client,
                appVersion,
                source = LayeredReaderSession.Source.OFFLINE_RECEIPT,
                recent = recent,
                recentGuestIsCurrent = stillGuest
            )
        }
        if (guest()) {
            val now = System.currentTimeMillis()
            if (access?.arabic?.manifestSHA256 != base || !access.arabic.allowsReading(now)) {
                installation.markDenied(base)
            } else if (pack != null &&
                (
                    access.translation?.manifestSHA256 != pack ||
                        !access.translation.allowsReading(now)
                    )
            ) {
                installation.markDenied(pack)
            }
        }
        return null
    }

    /** Installed artifacts only. Do not call the normal location resolver: it can
     * request a missing alias remotely. A mismatched revision/page fails closed. */
    internal data class ContinuePreviewPage(
        val row: ReaderHadith,
        val session: LayeredReaderSession
    )
    internal suspend fun installedContinuePreview(
        position: com.hadithly.app.core.data.ReadingPosition?,
        guest: GuestLayeredContinue?,
        locale: String,
        preferredDigest: String?,
        referenceHint: String
    ): ContinuePreviewPage? {
        if (!layeredScopeIsCurrent || (position == null) == (guest == null)) return null
        val installation = layeredInstallation ?: return null
        val client = layeredClient ?: return null
        val collection = position?.anchor?.collectionSlug ?: guest?.collectionId ?: return null
        val candidates = if (guest != null) {
            listOf(collection)
        } else {
            (
                listOf(referenceHint, collection) + curatedCollections().map { it.first }.filter {
                    com.hadithly.app.features.library.libraryWorkIdentity(it) ==
                        com.hadithly.app.features.library.libraryWorkIdentity(collection)
                }
                ).distinct().take(8)
        }
        var matched: LayeredSelection? = null
        for (candidate in candidates) {
            if (com.hadithly.app.features.library.libraryWorkIdentity(candidate) !=
                com.hadithly.app.features.library.libraryWorkIdentity(collection)
            ) {
                continue
            }
            val selected = installation.active(candidate, locale, preferredDigest) ?: continue
            if (position != null &&
                position.contentVersion != "cv1:layered:" + selected.arabicContentSHA256
            ) {
                continue
            }
            if (guest != null &&
                selected.arabic.access.manifestSHA256 != guest.manifestSHA256
            ) {
                continue
            }
            matched = selected
            break
        }
        val selection = matched ?: return null
        if (!client.permits(selection.arabic.access) ||
            selection.translation?.let { !client.permits(it.access) } == true
        ) {
            return null
        }
        val location = if (position != null) {
            if (position.contentVersion !=
                "cv1:layered:" + selection.arabicContentSHA256
            ) {
                return null
            }
            installation.savedAlias(position.anchor, selection.arabic.access)
                ?.takeIf { it.legacyAnchor == position.anchor && it.volumeId == position.volumeId }
        } else {
            val target = guest ?: return null
            if (target.arabicContentSHA256 != selection.arabicContentSHA256 ||
                !target.matchesBase(
                    collection,
                    selection.arabic.manifest.edition.editionId,
                    selection.arabic.access,
                    System.currentTimeMillis()
                )
            ) {
                return null
            }
            installation.installedCanonicalLocation(
                target.canonicalId,
                selection.arabic,
                target.volumeId
            )?.takeIf(target::matchesLocation)
        } ?: return null
        val reader =
            LayeredReaderSession(
                selection,
                installation,
                client,
                appVersion,
                source = LayeredReaderSession.Source.OFFLINE_RECEIPT
            )
        val page = reader.page(location.volumeId, 0, location)
        if (position != null &&
            (position.pageKey != page.pageKey || position.contentVersion != page.contentVersion)
        ) {
            return null
        }
        val row = page.items.singleOrNull() ?: return null
        if (position != null && row.layeredLegacyAnchor != position.anchor ||
            guest != null && !guest.matchesPassage(row)
        ) {
            return null
        }
        if (!layeredScopeIsCurrent || client !== layeredClient ||
            installation !== layeredInstallation ||
            !reader.isCurrentAccount()
        ) {
            return null
        }
        return ContinuePreviewPage(row, reader)
    }

    internal fun allowsContinueWidgetExcerpt(
        base: String,
        translation: String?,
        expiresAt: Long
    ): Boolean {
        if (!layeredScopeIsCurrent || expiresAt <= System.currentTimeMillis()) return false
        val installation = layeredInstallation ?: return false
        val client = layeredClient ?: return false
        return runCatching { client.requireCurrentAccount() }.isSuccess &&
            !installation.isDenied(base) &&
            (translation == null || !installation.isDenied(translation))
    }

    internal suspend fun openLayeredReader(
        slug: String,
        locale: String,
        offlineOnly: Boolean = false,
        hasExplicitTranslation: Boolean = false
    ): LayeredReaderSession? {
        layeredAccountChanged()
        val client = layeredClient ?: return null
        val installation = layeredInstallation ?: return null
        val installed = installation.active(slug, locale)
        var usingOfflineReceipt = offlineOnly
        val authorized = if (offlineOnly) {
            installed ?: return null
        } else if (installed != null) {
            try {
                installation.reauthorize(slug, locale, check = client::check)
            } catch (error: java.io.IOException) {
                if (!isLayeredNetworkUnavailable(error)) throw error
                val retained = installation.active(slug, locale)?.takeIf {
                    it.arabic.access.manifestSHA256 == installed.arabic.access.manifestSHA256
                } ?: return null
                usingOfflineReceipt = true
                retained
            }
        } else {
            null
        }
        val refreshed = if (authorized != null && !offlineOnly && !usingOfflineReceipt &&
            client.canRefreshLocalTitleVariant &&
            authorized.canRefreshLocalTitleVariant(locale, hasExplicitTranslation)
        ) {
            try {
                val ready = client.readingTranslation(
                    authorized.arabic.access.manifestSHA256,
                    locale,
                    expected = null
                )
                ready.translation?.takeIf {
                    ready.status == "ready" && ready.artifactPath == authorized.artifactPath &&
                        !installation.isDenied(it.access.manifestSHA256)
                }?.let(authorized::adoptingLocalTitleVariant)?.also {
                    it.validate(slug, locale, appVersion, System.currentTimeMillis())
                }
            } catch (error: CancellationException) {
                throw error
            } catch (_: Exception) {
                null
            }
        } else {
            null
        }
        val selection = refreshed ?: authorized ?: client.selection(slug, locale) ?: return null
        currentCoroutineContext().ensureActive()
        client.requireCurrentAccount()
        if (!client.permits(selection.arabic.access) ||
            selection.translation?.let { !client.permits(it.access) } == true
        ) {
            return null
        }
        selection.validate(slug, locale, appVersion, System.currentTimeMillis())
        val source = when {
            usingOfflineReceipt -> LayeredReaderSession.Source.OFFLINE_RECEIPT
            authorized != null -> LayeredReaderSession.Source.REAUTHORIZED_INSTALL
            else -> LayeredReaderSession.Source.REMOTE
        }
        return LayeredReaderSession(
            selection,
            installation,
            client,
            appVersion,
            source = source,
            recordsRecent = permitsLocalLayeredDiscovery && client === layeredGuestClient &&
                layeredSession == null && currentLayeredSession() == null
        )
    }

    private suspend fun refreshRetainedLayeredCollections() {
        layeredAccountChanged()
        val session = layeredSession
        val installer = layeredInstallation
        val retained = installer?.retainedCollections().orEmpty()
        if (session != layeredSession || installer !== layeredInstallation ||
            !layeredScopeIsCurrent
        ) {
            return
        }
        loadedRetainedCollections = true
        var restored = false
        for (item in retained) {
            val active = item.active ?: continue
            if (item.slug in layeredTranslations) continue
            if (layeredClient?.permits(active.arabic.access) != true) continue
            installedLayered[item.slug] = active
            layeredTranslations[item.slug] = item.translations
            restored = true
        }
        val next = retained.map { it.slug to it.name }
        if (restored || retainedLayeredCollections != next) {
            retainedLayeredCollections = next
            changed()
        }
    }

    suspend fun updateLayeredInstallStatus(slug: String) {
        layeredAccountChanged()
        val session = layeredSession
        val installation = layeredInstallation
        val active = installation?.active(slug, null)
        val available = installation?.hasPrevious(slug) == true
        val options = if (installation != null && active != null) {
            installation.activeTranslations(
                slug,
                active.arabic.access.manifestSHA256,
                includeBackups = true
            )
        } else {
            emptyList()
        }
        if (session != layeredSession || installation !== layeredInstallation ||
            !layeredScopeIsCurrent
        ) {
            return
        }
        val previous = if (active ==
            null
        ) {
            installedLayered.remove(slug)
        } else {
            installedLayered.put(slug, active)
        }
        val changedAvailability = if (available) {
            layeredRollback.add(
                slug
            )
        } else {
            layeredRollback.remove(slug)
        }
        val oldTranslations = layeredTranslations.put(slug, options)
        if (previous != active || changedAvailability || oldTranslations != options) changed()
    }

    internal fun managedLayeredTranslations(
        slug: String
    ): List<LayeredInstallation.InstalledTranslation> {
        if (!layeredScopeIsCurrent) return emptyList()
        val client = layeredClient ?: return emptyList()
        val installation = layeredInstallation ?: return emptyList()
        return layeredTranslations[slug].orEmpty().filter {
            client.permits(it.layer.access) &&
                !installation.isDenied(it.layer.access.manifestSHA256) &&
                it.layer.access.allowsReading(System.currentTimeMillis())
        }
    }

    internal fun publisherTopicScope(
        slug: String,
        locale: String,
        preferredDigest: String?
    ): InstalledPublisherTopics.Scope? {
        if (!layeredScopeIsCurrent) return null
        val installer = layeredInstallation ?: return null
        val base = installedLayered[slug]?.arabic?.takeIf {
            it.manifest.edition.publisher == "HadeethEnc.com" &&
                layeredClient?.permits(it.access) == true &&
                it.access.allowsReading(System.currentTimeMillis()) &&
                !installer.isDenied(it.access.manifestSHA256)
        } ?: return null
        val layer = if (locale == "ar") {
            base
        } else {
            val digest = installedLayered[slug]?.arabicContentSHA256 ?: return null
            managedLayeredTranslations(slug).firstOrNull {
                it.installation === installer && it.isInstalled &&
                    it.layer.manifest.locale == locale &&
                    it.layer.manifest.edition.publisher == "HadeethEnc.com" &&
                    it.layer.manifest.arabicContentSHA256 == digest &&
                    (
                        preferredDigest?.let { expected ->
                            it.layer.access.manifestSHA256 ==
                                expected
                        }
                            ?: it.isDefault
                        )
            }?.layer ?: return null
        }
        return InstalledPublisherTopics.Scope(
            slug,
            base.access.manifestSHA256,
            locale,
            layer.access.manifestSHA256,
            publisherTopicAccountEpoch
        )
    }

    internal suspend fun installedPublisherTopics(
        scope: InstalledPublisherTopics.Scope
    ): InstalledPublisherTopics? {
        val installer = layeredInstallation ?: return null
        if (publisherTopicScope(scope.collection, scope.locale, scope.topicDigest) !=
            scope
        ) {
            return null
        }
        val topics = installer.installedPublisherTopics(scope)
        return topics?.takeIf {
            installer === layeredInstallation &&
                publisherTopicScope(scope.collection, scope.locale, scope.topicDigest) == scope
        }
    }

    internal suspend fun installedPublisherTopicLocation(
        scope: InstalledPublisherTopics.Scope,
        canonicalId: String
    ): LayeredPassageLocation? {
        val installer = layeredInstallation ?: return null
        if (publisherTopicScope(scope.collection, scope.locale, scope.topicDigest) !=
            scope
        ) {
            return null
        }
        val base = installedLayered[scope.collection]?.arabic ?: return null
        val location = installer.installedCanonicalLocation(canonicalId, base, null)
        return location?.takeIf {
            installer === layeredInstallation && location.canonicalId == canonicalId &&
                publisherTopicScope(scope.collection, scope.locale, scope.topicDigest) == scope
        }
    }

    internal suspend fun openInstalledPublisherTopic(
        landing: ReviewedTopicLanding
    ): Pair<LayeredReaderSession, LayeredPassageLocation>? {
        layeredAccountChanged()
        val installer = layeredInstallation ?: return null
        val client = layeredClient ?: return null
        val scope = landing.scope
        if (publisherTopicScope(scope.collection, scope.locale, scope.topicDigest) !=
            scope
        ) {
            return null
        }
        val location =
            installedPublisherTopicLocation(scope, landing.location.canonicalId) ?: return null
        if (!landing.matches(location)) return null
        val selection = installer.installedTopicSelection(scope) ?: return null
        val topicLayer = scope.layer(selection) ?: return null
        client.requireCurrentAccount()
        if (installer !== layeredInstallation ||
            publisherTopicScope(scope.collection, scope.locale, scope.topicDigest) != scope ||
            !client.permits(selection.arabic.access) || !client.permits(topicLayer.access)
        ) {
            return null
        }
        return LayeredReaderSession(
            selection,
            installer,
            client,
            appVersion,
            source = LayeredReaderSession.Source.OFFLINE_RECEIPT,
            installedTopic = true
        ) to location
    }

    fun canRollbackLayered(slug: String): Boolean = layeredScopeIsCurrent && slug in layeredRollback

    internal suspend fun rollbackLayered(
        slug: String,
        translation: LayeredInstallation.InstalledTranslation? = null
    ) {
        layeredAccountChanged()
        val client = layeredClient ?: return
        val installation = layeredInstallation ?: return
        if (translation != null && translation.installation !== installation) return
        try {
            val restored = installation.rollback(
                slug,
                translation?.layer?.manifest?.locale,
                translation?.layer?.manifest?.edition?.editionId,
                translation?.layer?.access?.manifestSHA256,
                check = client::check
            )
            if (!restored) throw java.io.IOException("Previous layered edition is unavailable")
            if (installation === layeredInstallation && layeredScopeIsCurrent) {
                if (lastError == ROLLBACK_UNAVAILABLE) lastError = null
                updateLayeredInstallStatus(slug)
            }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            if (installation !== layeredInstallation || !layeredScopeIsCurrent) return
            lastError = ROLLBACK_UNAVAILABLE
            changed()
        }
    }

    internal suspend fun removeLayered(
        slug: String,
        translation: LayeredInstallation.InstalledTranslation? = null
    ) {
        layeredAccountChanged()
        val installation = layeredInstallation ?: return
        if (translation != null && translation.installation !== installation) return
        try {
            installation.remove(
                slug,
                translation?.layer?.manifest?.locale,
                translation?.layer?.manifest?.edition?.editionId,
                translation?.layer?.access?.manifestSHA256
            )
            if (installation === layeredInstallation && layeredScopeIsCurrent) {
                if (translation == null) {
                    layeredStopped.remove(slug)
                    layeredRequests.remove(slug)
                }
                refreshRetainedLayeredCollections()
                updateLayeredInstallStatus(slug)
            }
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: Exception) {
            if (installation !== layeredInstallation || !layeredScopeIsCurrent) return
            lastError = "Could not remove the selected edition."
            changed()
        }
    }

    private class WifiRequired : java.io.IOException()

    private fun requiresWifi() = registry.wifiOnly && !isWifiConnected()

    fun downloadLayered(
        slug: String,
        locale: String?,
        expectedArabic: String? = null,
        expectedTranslation: String? = null
    ): OfflineEnqueueResult {
        layeredAccountChanged()
        val client =
            layeredClient ?: return OfflineEnqueueResult.Blocked("Layered catalog is unavailable.")
        val installation =
            layeredInstallation
                ?: return OfflineEnqueueResult.Blocked("Offline storage is unavailable.")
        if (layeredRuns.isNotEmpty()) {
            return OfflineEnqueueResult.Blocked(
                "Another collection is downloading."
            )
        }
        if (requiresWifi()) return OfflineEnqueueResult.Blocked("Wi-Fi only")
        lastError = null
        layeredStopped.remove(slug)
        layeredRequests[slug] = LayeredRequest(locale, expectedArabic, expectedTranslation)
        val job = ioScope.launch(start = CoroutineStart.LAZY) {
            try {
                val old = installation.active(slug, null)
                val expected = if (locale == null) null else old?.arabicContentSHA256
                val selection = if (locale != null && expectedTranslation != null &&
                    expectedArabic != null
                ) {
                    val base = client.selection(slug, null, expected)
                        ?: throw java.io.IOException("The Arabic revision changed")
                    if (base.arabic.access.manifestSHA256 != expectedArabic) {
                        throw java.io.IOException("The Arabic revision changed")
                    }
                    val exact = client.readingTranslation(
                        expectedArabic,
                        locale,
                        expectedTranslation
                    )
                    base.copy(translation = exact.translation.takeIf { exact.status == "ready" })
                } else {
                    client.selection(slug, locale, expected)
                        ?: throw java.io.IOException("The Arabic revision changed")
                }
                if (expectedArabic != null &&
                    selection.arabic.access.manifestSHA256 != expectedArabic
                ) {
                    throw java.io.IOException("The Arabic revision changed")
                }
                if (locale != null && locale != "ar" &&
                    (
                        selection.translation == null || expectedTranslation != null &&
                            selection.translation.access.manifestSHA256 != expectedTranslation
                        )
                ) {
                    throw java.io.IOException("Translation is unavailable")
                }
                if (layeredInstallation === installation && layeredScopeIsCurrent) {
                    // Retry the exact selected manifest and locale, not the currently selected app language.
                    layeredRequests[slug] =
                        LayeredRequest(
                            locale,
                            selection.arabic.access.manifestSHA256,
                            selection.translation?.access?.manifestSHA256
                        )
                }
                installation.install(
                    selection,
                    locale,
                    { receipt, base, layer ->
                        if (requiresWifi()) throw WifiRequired()
                        client.artifact(receipt, base, layer)
                    },
                    client::check,
                    { digest, after ->
                        if (requiresWifi()) throw WifiRequired()
                        client.reviewedAliases(digest, after)
                    }
                ) { status ->
                    withContext(Dispatchers.Main.immediate) {
                        if (layeredInstallation === installation && layeredScopeIsCurrent) {
                            layeredProgress[slug] = status
                            changed()
                        }
                    }
                }
                if (layeredInstallation === installation && layeredScopeIsCurrent) {
                    updateLayeredInstallStatus(slug)
                    layeredRequests.remove(slug)
                    layeredStopped.remove(slug)
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (failure: Exception) {
                if (layeredInstallation === installation && layeredScopeIsCurrent) {
                    val reason =
                        if (failure is WifiRequired) {
                            "Wi-Fi only"
                        } else {
                            "Could not download the selected edition."
                        }
                    layeredStopped[slug] = OfflineCollectionStatus.Failed(reason)
                }
            } finally {
                if (layeredInstallation === installation && layeredScopeIsCurrent) {
                    layeredProgress.remove(slug)
                    layeredRuns.remove(slug)
                    changed()
                }
            }
        }
        layeredRuns[slug] = job
        // Lazy job may be cancelled before entering its body; clean up only that same run.
        job.invokeOnCompletion {
            ioScope.launch {
                if (layeredInstallation === installation && layeredScopeIsCurrent &&
                    layeredRuns[slug] === job
                ) {
                    layeredRuns.remove(slug)
                    layeredProgress.remove(slug)
                    changed()
                }
            }
        }
        changed()
        job.start()
        return OfflineEnqueueResult.Started
    }

    fun pauseLayered(slug: String) {
        if (!layeredScopeIsCurrent) return
        val job = layeredRuns[slug] ?: return
        val progress =
            (layeredProgress[slug] as? OfflineCollectionStatus.Downloading)?.progress ?: 0.0
        layeredStopped[slug] = OfflineCollectionStatus.Paused(progress)
        job.cancel()
        changed()
    }

    internal fun retryLayered(slug: String): OfflineEnqueueResult {
        layeredAccountChanged()
        val request =
            layeredRequests[slug]
                ?: return OfflineEnqueueResult.Blocked("Could not download the selected edition.")
        return downloadLayered(slug, request.locale, request.arabic, request.translation)
    }

    internal fun discardLayeredAttempt(slug: String) {
        if (!layeredScopeIsCurrent || slug in layeredRuns) return
        layeredRequests.remove(slug)
        if (layeredStopped.remove(slug) != null) changed()
    }

    internal data class LayeredDownloadChoices(
        val arabicDigest: String,
        val arabicCount: Int,
        val translations: List<LayeredTranslationOption>
    )

    /** On-demand, account-fenced choices by the exact same Arabic manifest used for download. */
    internal suspend fun layeredDownloadChoices(slug: String): LayeredDownloadChoices? {
        layeredAccountChanged()
        val client = layeredClient ?: return null
        val installation = layeredInstallation ?: return null
        val installed = installedLayered[slug]?.arabic?.takeIf {
            client.permits(it.access) &&
                it.access.allowsReading(System.currentTimeMillis())
        }
        val catalog = layeredCatalog.firstOrNull {
            it.collectionId == slug &&
                it.offlineAccessUntil > System.currentTimeMillis()
        }
        val digest = installed?.access?.manifestSHA256 ?: catalog?.manifestSHA256 ?: return null
        val count = installed?.manifest?.passageCount ?: catalog?.passageCount ?: return null
        if (installation.isDenied(digest)) return null
        val choices = linkedMapOf<String, LayeredTranslationOption>()
        var cursor: String? = null
        repeat(16) {
            val page = client.localeCoverage(digest, cursor)
            if (client !== layeredClient || !layeredScopeIsCurrent ||
                installation !== layeredInstallation
            ) {
                return null
            }
            for (row in page.items) {
                val hash = row.manifestSHA256 ?: continue
                if (row.locale == "ar" || !LayeredContent.isDigest(hash) ||
                    installation.isDenied(hash) ||
                    row.passageCount !in 1..count
                ) {
                    continue
                }
                choices[hash] =
                    LayeredTranslationOption(
                        row.locale,
                        hash,
                        row.publisher,
                        row.editionId,
                        row.revision,
                        row.passageCount,
                        row.isDefault
                    )
            }
            if (page.next ==
                null
            ) {
                return LayeredDownloadChoices(digest, count, choices.values.toList())
            }
            if (page.next == cursor) return null
            cursor = page.next
        }
        return null // Never claim a missing locale from a truncated choice list.
    }

    fun hasLayeredTranslation(slug: String, locale: String): Boolean =
        locale != "ar" && layeredLibraryAvailability(slug, locale)?.availableOffline == true

    internal data class LayeredLibraryAvailability(
        val locale: String,
        val arabicCount: Int?,
        val translatedCount: Int?,
        val availableOffline: Boolean
    ) {
        // The requested locale is a preference, not evidence that its layer exists.
        val hasVerifiedTranslation: Boolean
            get() = locale != "ar" && arabicCount != null && translatedCount != null &&
                translatedCount in 1..arabicCount
        val displayLocale: String get() = if (hasVerifiedTranslation) locale else "ar"
    }

    internal fun layeredLibraryAvailability(
        slug: String,
        locale: String,
        preferredManifestDigest: String? = null
    ): LayeredLibraryAvailability? {
        if (!layeredScopeIsCurrent) return null
        val time = System.currentTimeMillis()
        val catalog = layeredCatalog.firstOrNull {
            it.collectionId == slug &&
                it.offlineAccessUntil > time
        }
        val installed = installedLayered[slug]?.takeIf {
            layeredClient?.permits(it.arabic.access) == true &&
                it.arabic.access.allowsReading(time) &&
                layeredInstallation?.isDenied(it.arabic.access.manifestSHA256) == false
        }
        if (catalog == null && installed == null) return null
        val translation = if (installed == null || locale == "ar") {
            null
        } else {
            managedLayeredTranslations(slug).firstOrNull {
                it.isInstalled && it.layer.manifest.locale == locale &&
                    it.layer.manifest.arabicContentSHA256 == installed.arabicContentSHA256 &&
                    if (preferredManifestDigest == null) {
                        it.isDefault
                    } else {
                        it.layer.access.manifestSHA256 == preferredManifestDigest
                    }
            }?.layer
        }
        return LayeredLibraryAvailability(
            locale = locale,
            arabicCount = installed?.arabic?.manifest?.passageCount ?: catalog?.passageCount,
            translatedCount = translation?.manifest?.passageCount,
            availableOffline = if (locale == "ar") installed != null else translation != null
        )
    }

    internal suspend fun prepareLocalReadingCatalog() {
        layeredAccountChanged()
        if (!permitsLocalLayeredDiscovery || !layeredScopeIsCurrent) return
        val client = layeredClient
        if (!loadedRetainedCollections) refreshRetainedLayeredCollections()
        if (layeredCatalogOffline) return
        withTimeoutOrNull(900) {
            while (layeredCatalogRequest != null) delay(50)
        }
        if (client !== layeredClient || !layeredScopeIsCurrent || layeredCatalogOffline ||
            layeredCatalogRequest != null
        ) {
            return
        }
        withTimeoutOrNull(1500) {
            if (!catalogLoaded) loadLayeredCatalog(null, pageLimit = 1)
            if (client === layeredClient && layeredScopeIsCurrent && !layeredCatalogOffline) {
                layeredCursor?.let { loadLayeredCatalog(it, pageLimit = 1) }
            }
        }
    }

    internal fun libraryDownloadIdentity(slug: String): List<String>? {
        if (!layeredScopeIsCurrent) return null
        val client = layeredClient ?: return null
        val installation = layeredInstallation ?: return null
        val base = installedLayered[slug]?.arabic?.access?.takeIf {
            client.permits(it) && it.allowsReading(System.currentTimeMillis()) &&
                !installation.isDenied(it.manifestSHA256)
        } ?: return null
        return listOf(base.manifestSHA256) +
            managedLayeredTranslations(slug).map { it.layer.access.manifestSHA256 }.sorted()
    }

    internal suspend fun collectionTranslationCoverage(
        slug: String,
        includeExactCoverage: Boolean = false
    ): CollectionCoverageSnapshot? {
        val client = layeredClient ?: return null
        val installation = layeredInstallation ?: return null
        if (!layeredScopeIsCurrent) return null
        val session = layeredSession
        fun readableBase() = installedLayered[slug]?.takeIf {
            client.permits(it.arabic.access) &&
                it.arabic.access.allowsReading(System.currentTimeMillis()) &&
                !installation.isDenied(it.arabic.access.manifestSHA256)
        }
        val base = readableBase()
        val catalog = layeredCatalog.firstOrNull {
            it.collectionId == slug && it.offlineAccessUntil > System.currentTimeMillis() &&
                client.permitsSubject(it.protectedAccountSubject)
        }
        val digest = base?.arabic?.access?.manifestSHA256 ?: catalog?.manifestSHA256 ?: return null
        val total = base?.arabic?.manifest?.passageCount ?: catalog?.passageCount ?: return null
        if (total !in 1..131_072 || installation.isDenied(digest)) return null
        fun current(): Boolean =
            layeredScopeIsCurrent && session == layeredSession && client === layeredClient &&
                installation === layeredInstallation && !installation.isDenied(digest) &&
                (
                    if (base != null) {
                        readableBase()?.arabic?.access?.manifestSHA256 == digest
                    } else {
                        catalog != null && catalog in layeredCatalog &&
                            catalog.offlineAccessUntil > System.currentTimeMillis()
                    }
                    )

        fun installedSnapshot(): CollectionCoverageSnapshot? {
            if (!current() || base == null) return null
            val layers = managedLayeredTranslations(slug).filter {
                it.isInstalled && it.layer.manifest.arabicContentSHA256 == base.arabicContentSHA256
            }
            val rows = layers.map { entry ->
                val layer = entry.layer
                val manifest = layer.manifest
                LayeredLocalePage.Coverage(
                    manifest.locale,
                    manifest.edition.editionId,
                    manifest.edition.publisher,
                    manifest.edition.revision,
                    manifest.passageCount,
                    layer.access.manifestSHA256,
                    entry.isDefault
                )
            }
            return CollectionCoverageSnapshot(
                digest,
                total,
                rows,
                true,
                minOf(
                    base.arabic.access.expiresAt,
                    layers.minOfOrNull { it.layer.access.expiresAt } ?: Double.MAX_VALUE
                )
            )
        }
        if (layeredCatalogOffline) return installedSnapshot()
        try {
            val initial = client.check(digest, null)?.arabic ?: return null
            if (!current() || initial.manifestSHA256 != digest ||
                !initial.allowsReading(System.currentTimeMillis())
            ) {
                return null
            }
            val rows = mutableListOf<LayeredLocalePage.Coverage>()
            val aggregate = mutableListOf<LayeredLocalePage.PublisherCoverage>()
            var cursor: String? = null
            repeat(16) {
                if (!current()) return null
                val page = client.localeCoverage(digest, cursor, includeExactCoverage)
                val accepted = page.items.filter { row ->
                    val id = row.manifestSHA256
                    id != null && LayeredContent.isDigest(id) && !installation.isDenied(id) &&
                        row.passageCount in 1..total
                }
                rows += accepted
                if (includeExactCoverage) {
                    val now = System.currentTimeMillis()
                    val matching = page.coverage.orEmpty().filter { summary ->
                        summary.manifests.isNotEmpty() &&
                            summary.manifests.toSet() ==
                            accepted.filter { it.locale == summary.locale }
                                .mapNotNull { it.manifestSHA256 }.toSet()
                    }
                    if (matching.any {
                            !it.validUntil.isFinite() || it.validUntil <= now
                        }
                    ) {
                        return null
                    }
                    aggregate += matching
                }
                if (page.next == null) {
                    client.requireCurrentAccount()
                    val access = client.check(digest, null)?.arabic ?: return null
                    if (!current() || access.manifestSHA256 != digest ||
                        !access.allowsReading(System.currentTimeMillis())
                    ) {
                        return null
                    }
                    val now = System.currentTimeMillis().toDouble()
                    val expiresAt = minOf(
                        access.expiresAt,
                        now + 300_000,
                        aggregate.minOfOrNull { it.validUntil } ?: Double.MAX_VALUE
                    )
                    if (expiresAt <= now) return null
                    return CollectionCoverageSnapshot(
                        digest,
                        total,
                        rows,
                        false,
                        expiresAt,
                        aggregate
                    )
                }
                if (page.next == cursor) return null
                cursor = page.next
            }
            return null
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (error: Exception) {
            return if (isLayeredNetworkUnavailable(error)) installedSnapshot() else null
        }
    }

    internal suspend fun localReadingCoverage(
        slugs: List<String>,
        locale: String
    ): Map<String, LayeredLibraryAvailability> {
        val client = layeredClient ?: return emptyMap()
        if (!layeredScopeIsCurrent || locale == "ar") return emptyMap()
        val session = layeredSession
        val candidates = slugs.distinct().take(8)
        val installed = candidates.mapNotNull { slug ->
            layeredLibraryAvailability(slug, locale)?.takeIf { it.availableOffline }?.let {
                slug to
                    it
            }
        }.toMap()
        val bases = candidates.filterNot { it in installed }.mapNotNull { slug ->
            val catalog = layeredCatalog.firstOrNull { it.collectionId == slug }
                ?: return@mapNotNull null
            if (layeredCatalogOffline || catalog.offlineAccessUntil <= System.currentTimeMillis() ||
                layeredInstallation?.isDenied(catalog.manifestSHA256) != false ||
                installedLayered[slug]?.arabic?.access?.manifestSHA256?.let {
                    it !=
                        catalog.manifestSHA256
                } ==
                true
            ) {
                return@mapNotNull null
            }
            slug to catalog
        }.toMap()
        if (bases.isEmpty()) return installed
        val remote = try {
            withTimeoutOrNull(2_000) {
                client.defaultTranslationCoverage(
                    bases.mapValues {
                        it.value.manifestSHA256
                    },
                    locale
                )
            }.orEmpty()
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: LayeredContentClient.DefaultCoverageUnavailable) {
            // Older backends may not have the compact query. A denial or
            // transient failure must not fan out requests.
            if (client !== layeredClient || !layeredScopeIsCurrent ||
                layeredSession != session
            ) {
                return emptyMap()
            }
            coroutineScope {
                bases.keys.map { slug ->
                    async(Dispatchers.IO) {
                        try {
                            withTimeoutOrNull(1_500) {
                                val selection =
                                    client.selection(slug, locale) ?: return@withTimeoutOrNull null
                                selection.validate(
                                    slug,
                                    locale,
                                    appVersion,
                                    System.currentTimeMillis()
                                )
                                val arabic = selection.arabic
                                val pack = selection.translation ?: return@withTimeoutOrNull null
                                LayeredReadingCoverage(
                                    slug,
                                    locale,
                                    arabic.access,
                                    pack.access,
                                    arabic.manifest.passageCount,
                                    pack.manifest.passageCount,
                                    arabic.manifest.minAppVersion,
                                    pack.manifest.minAppVersion
                                )
                            }
                        } catch (cancelled: CancellationException) {
                            throw cancelled
                        } catch (_: Exception) {
                            null
                        }
                    }
                }.awaitAll().filterNotNull()
            }
        } catch (_: Exception) {
            emptyList()
        }
        if (client !== layeredClient || !layeredScopeIsCurrent ||
            layeredSession != session
        ) {
            return emptyMap()
        }
        val now = System.currentTimeMillis()
        val verified = remote.mapNotNull { row ->
            val base = bases[row.collectionId] ?: return@mapNotNull null
            if (row.locale != locale || layeredCatalogOffline || base !in layeredCatalog ||
                base.offlineAccessUntil <= now ||
                row.arabicAccess.manifestSHA256 != base.manifestSHA256 ||
                row.total != base.passageCount || row.total !in 1..131_072 ||
                row.translated !in 1..row.total ||
                !OfflineModels.appVersionSatisfiesMinimum(appVersion, row.arabicMinAppVersion) ||
                !OfflineModels.appVersionSatisfiesMinimum(
                    appVersion,
                    row.translationMinAppVersion
                ) ||
                installedLayered[row.collectionId]?.arabic?.access?.manifestSHA256?.let {
                    it !=
                        base.manifestSHA256
                } ==
                true ||
                layeredInstallation?.isDenied(row.arabicAccess.manifestSHA256) != false ||
                layeredInstallation?.isDenied(row.translationAccess.manifestSHA256) != false ||
                !client.permits(row.arabicAccess) || !row.arabicAccess.allowsReading(now) ||
                !client.permits(row.translationAccess) || !row.translationAccess.allowsReading(now)
            ) {
                return@mapNotNull null
            }
            row.collectionId to LayeredLibraryAvailability(locale, row.total, row.translated, false)
        }.toMap()
        val retained = candidates.mapNotNull { slug ->
            layeredLibraryAvailability(slug, locale)?.takeIf { it.availableOffline }?.let {
                slug to
                    it
            }
        }.toMap()
        return verified + retained
    }

    fun layeredStatus(slug: String): OfflineCollectionStatus {
        if (!layeredScopeIsCurrent) return OfflineCollectionStatus.NotInstalled
        if (layeredRuns.containsKey(slug)) {
            return layeredProgress[slug]
                ?: OfflineCollectionStatus.Verifying
        }
        layeredStopped[slug]?.let { return it }
        val installed = installedLayered[slug] ?: return OfflineCollectionStatus.NotInstalled
        val receipt = installed.arabic.access
        if (!receipt.allowsReading(
                System.currentTimeMillis()
            )
        ) {
            return OfflineCollectionStatus.NotInstalled
        }
        val current = layeredCatalog.firstOrNull { it.collectionId == slug }
        return OfflineCollectionStatus.Active(
            version = receipt.manifestSHA256,
            updateAvailable = current?.let { it.manifestSHA256 != receipt.manifestSHA256 } ?: false,
            stalePack = false
        )
    }

    fun isPublishedCollection(slug: String): Boolean {
        if (publishedContentProvider == null ||
            !DevelopmentContent.collectionSlug.matches(slug)
        ) {
            return false
        }
        return publishedCollections.any { it.collectionSlug == slug } ||
            publishedManifests.containsKey(slug) ||
            publishedManifestFile(slug).exists()
    }

    suspend fun refreshContentCatalog() {
        layeredAccountChanged()
        if (!loadedRetainedCollections) refreshRetainedLayeredCollections()
        refreshLayeredCatalog()
        refreshLegacyCatalog()
    }

    private suspend fun refreshLayeredCatalog() {
        loadLayeredCatalog(layeredCursor.takeIf { layeredCatalog.isEmpty() })
    }

    private suspend fun refreshLegacyCatalog() {
        loadContentCatalogPage(null)
        if (!isPublishedCollection(DevelopmentContent.SLUG)) refreshDevelopmentManifest()
    }

    internal val publishedCursor: String? get() = catalogCursor

    internal suspend fun loadMorePublishedCollections(cursor: String) {
        if (cursor == catalogCursor) loadContentCatalogPage(cursor)
    }

    internal suspend fun loadMoreLayeredCollections(cursor: String) {
        if (cursor != layeredCursor) return
        loadLayeredCatalog(cursor)
        if (cursor == layeredCursor) {
            delay(300)
            if (cursor == layeredCursor) loadLayeredCatalog(cursor)
        }
    }

    // A successful page with no continuation, not the known taxonomy, proves exhaustion.
    internal val layeredCatalogIncomplete: Boolean
        get() = layeredScopeIsCurrent && layeredClient != null &&
            (!catalogLoaded || layeredCursor != null || layeredCatalogOffline)

    /** Explicit Settings discovery, bounded to six lightweight catalog pages per visit/retry. */
    internal suspend fun discoverSettingsSources() {
        layeredAccountChanged()
        val client = layeredClient ?: return
        val session = layeredSession
        val installation = layeredInstallation
        fun remainsCurrent() = layeredScopeIsCurrent && layeredSession == session &&
            layeredClient === client && layeredInstallation === installation
        repeat(6) { if (layeredCatalogRequest != null) delay(150) }
        if (!remainsCurrent() || layeredCatalogRequest != null) return
        val visited = mutableSetOf<String?>()
        repeat(6) {
            if (!remainsCurrent() || layeredCatalogRequest != null) return
            val cursor = layeredCursor
            if (!layeredCatalogIncomplete) return
            if (!visited.add(cursor)) return
            loadLayeredCatalog(cursor, pageLimit = 1)
            if (!remainsCurrent() || layeredCursor == cursor) return
        }
    }

    private suspend fun loadContentCatalogPage(after: String?) {
        val provider = publishedContentProvider ?: return
        val account = publishedAccountSubject
        if (catalogRequest?.let { it.account == account } == true) return
        val request = CatalogRequest(account)
        catalogRequest = request
        try {
            val page = withTimeout(3_000) { provider.catalog(after) }
            if (catalogRequest !== request || publishedAccountSubject != account) return
            if (after == null) {
                publishedCollections = emptyList()
                publisherManifestsRefreshedSinceCatalog.clear()
            }
            val existing = publishedCollections.mapTo(mutableSetOf()) { it.collectionSlug }
            val incoming = page.items.filter { it.isAvailable && it.collectionSlug !in existing }
            incoming.forEach { publisherManifestsRefreshedSinceCatalog.remove(it.collectionSlug) }
            publishedCollections += incoming
            catalogCursor = page.next
            writeAtomically(
                publishedCatalogFile,
                json.encodeToString(publishedCollections).encodeToByteArray()
            )
            changed()
        } catch (error: Exception) {
            if (error is CancellationException &&
                error !is kotlinx.coroutines.TimeoutCancellationException
            ) {
                throw error
            }
            // Offline discovery retains the last verified catalog.
        } finally {
            if (catalogRequest === request) catalogRequest = null
        }
    }

    private fun publishedManifestFile(slug: String) =
        File(File(root, slug), "published-manifest.json")

    private fun readPublishedManifest(slug: String): OfflineManifest? =
        publishedManifests[slug] ?: runCatching {
            json.decodeFromString<OfflineManifest>(publishedManifestFile(slug).readText()).also {
                OfflineDumps.validateManifest(it)
                require(
                    it.collectionSlug == slug && it.offlineAccessUntil != null &&
                        it.chunks.isNotEmpty()
                )
            }
        }.getOrNull()

    suspend fun refreshPublishedManifest(slug: String): Boolean {
        val provider = publishedContentProvider ?: return false
        if (!DevelopmentContent.collectionSlug.matches(slug)) return false
        val generation = (publishedRefreshGenerations[slug] ?: 0) + 1
        publishedRefreshGenerations[slug] = generation
        val cached = readPublishedManifest(slug)
        var verified = false
        try {
            val requestedAccount = publishedAccountSubject
            val response = withTimeout(3_000) { provider.manifest(slug) }
            if (publishedRefreshGenerations[slug] != generation ||
                publishedAccountSubject != requestedAccount
            ) {
                return false
            }
            val path = publishedManifestFile(slug)
            if (response == null) {
                if (isPublishedCollection(slug)) {
                    runCatching {
                        writeAtomically(path, "null".encodeToByteArray())
                    }.onFailure { path.delete() }
                }
                publishedManifests.remove(slug)
                publisherManifestsRefreshedSinceCatalog.add(slug)
                bases = bases - slug
                changed()
                return false
            }
            val index = response.index ?: return false
            if (response.collectionSlug != slug || response.offlineAccessUntil == null ||
                !response.isWithinOfflineAccessWindow() || !allowsPublishedAccount(response)
            ) {
                return false
            }
            val manifest =
                if (cached != null && cached.copy(chunks = emptyList()) == response) {
                    cached
                } else {
                    withContext(Dispatchers.IO) { loadDevelopmentIndex(response, index) }
                }
            if (publishedRefreshGenerations[slug] != generation ||
                publishedAccountSubject != requestedAccount ||
                !manifest.isWithinOfflineAccessWindow() || !allowsPublishedAccount(manifest)
            ) {
                return false
            }
            if (manifest !== cached) {
                val known = cached?.chunks.orEmpty().associateBy { it.number }
                if (!manifest.chunks.all { entry ->
                        val prior = known[entry.number] ?: return@all true
                        val saved = prior.savedHadithId
                        prior.canonicalId == entry.canonicalId &&
                            (saved == null || saved == entry.savedHadithId)
                    }
                ) {
                    return false
                }
                writeAtomically(path, json.encodeToString(manifest).encodeToByteArray())
            }
            publishedManifests[slug] = manifest
            publisherManifestsRefreshedSinceCatalog.add(slug)
            bases = bases + (slug to manifest)
            verified = true
        } catch (error: Exception) {
            if (error is CancellationException &&
                error !is kotlinx.coroutines.TimeoutCancellationException
            ) {
                throw error
            }
            if (com.hadithly.app.BuildConfig.DEBUG) {
                android.util.Log.d(
                    "PublishedContent",
                    "Could not verify the content manifest",
                    error
                )
            }
            if (publishedRefreshGenerations[slug] == generation &&
                cached?.isWithinOfflineAccessWindow() == true && allowsPublishedAccount(cached)
            ) {
                publishedManifests[slug] = cached
                bases = bases + (slug to cached)
            }
        }
        changed()
        return verified
    }

    private fun denialFile(manifest: OfflineManifest) = File(
        File(File(root, ".content-access"), manifest.collectionSlug),
        OfflineModels.directoryName(manifest.contentVersion)
    )

    private fun hasPublishedAccess(manifest: OfflineManifest): Boolean {
        val file = denialFile(manifest)
        return allowsPublishedAccount(manifest) && manifest.isWithinOfflineAccessWindow() &&
            file.path !in deniedVersions &&
            !file.exists()
    }

    private fun noteInstalledAccess(access: InstalledContentAccess?, manifest: OfflineManifest) {
        val file = denialFile(manifest)
        if (access?.matches(manifest) == true) {
            deniedVersions.remove(file.path)
            file.delete()
        } else {
            deniedVersions.add(file.path)
            runCatching { writeAtomically(file, byteArrayOf()) }.onFailure {
                publishedManifestFile(manifest.collectionSlug).delete()
                stagedManifestFile(
                    manifest.collectionSlug,
                    "base",
                    manifest.contentVersion,
                    null
                ).delete()
            }
        }
    }

    private fun currentInstalledAuthorization(manifest: OfflineManifest): OfflineManifest =
        publishedManifests[manifest.collectionSlug]?.takeIf {
            it.contentVersion == manifest.contentVersion &&
                it.protectedAccountSubject == manifest.protectedAccountSubject &&
                (it.offlineAccessUntil ?: 0.0) > (manifest.offlineAccessUntil ?: 0.0)
        } ?: manifest

    private suspend fun refreshInstalledAccess(
        manifest: OfflineManifest,
        requirePublisherSelection: Boolean = false
    ): Boolean {
        val provider = publishedContentProvider ?: return false
        if (!manifest.isWithinOfflineAccessWindow() ||
            !allowsPublishedAccount(manifest)
        ) {
            return false
        }
        val requested = currentInstalledAuthorization(manifest)
        try {
            val access = withTimeout(3_000) {
                withContext(Dispatchers.IO) {
                    provider.installedAccess(
                        manifest.collectionSlug,
                        manifest.contentVersion
                    ).first()
                }
            }
            if (!allowsPublishedAccount(manifest) ||
                currentInstalledAuthorization(manifest) != requested
            ) {
                return false
            }
            if (requirePublisherSelection &&
                (
                    publishedManifests[manifest.collectionSlug] != manifest ||
                        access?.matches(manifest) != true
                    )
            ) {
                return false
            }
            noteInstalledAccess(access, requested)
        } catch (error: Exception) {
            if (error is CancellationException &&
                error !is kotlinx.coroutines.TimeoutCancellationException
            ) {
                throw error
            }
            // A transport failure retains the still-current prior decision.
        }
        return hasPublishedAccess(manifest)
    }

    suspend fun awaitPublishedDenial(manifest: OfflineManifest): Boolean {
        val provider = publishedContentProvider ?: return false
        if (manifest.offlineAccessUntil == null) return false
        if (!allowsPublishedAccount(manifest)) return true
        val requested = currentInstalledAuthorization(manifest)
        return try {
            val denial =
                withContext(Dispatchers.IO) {
                    provider
                        .installedAccess(manifest.collectionSlug, manifest.contentVersion)
                        .first { it?.matches(manifest) != true }
                }
            if (allowsPublishedAccount(manifest)) {
                val current = currentInstalledAuthorization(manifest)
                if (current == requested) {
                    noteInstalledAccess(denial, requested)
                } else {
                    refreshInstalledAccess(current)
                }
            }
            true
        } catch (error: Exception) {
            if (error is CancellationException) throw error
            false
        }
    }

    suspend fun publishedReaderManifest(slug: String): OfflineManifest? {
        if (!DevelopmentContent.collectionSlug.matches(slug) ||
            publishedContentProvider == null
        ) {
            return null
        }
        refreshPublishedManifest(slug)
        val record = recordFor(slug)
        for (version in listOfNotNull(record.activeBase, record.previousBase)) {
            val installed = stagedManifest(slug, "base", version, null) ?: continue
            if (installed.collectionSlug != slug || installed.offlineAccessUntil == null ||
                !OfflineModels.appVersionSatisfiesMinimum(appVersion, installed.minAppVersion) ||
                !refreshInstalledAccess(installed)
            ) {
                continue
            }
            val first = installed.chunks.firstOrNull() ?: continue
            val readable = withContext(Dispatchers.IO) {
                runCatching { indexedDevelopmentRow(installed, first) }.isSuccess
            }
            if (readable) return installed
        }
        return publishedManifests[slug]?.takeIf {
            hasPublishedAccess(it) &&
                OfflineModels.appVersionSatisfiesMinimum(appVersion, it.minAppVersion)
        }
    }

    suspend fun refreshDevelopmentManifest() {
        val provider = developmentManifestProvider ?: return
        val generation = ++developmentRefreshGeneration
        try {
            val response = withTimeout(3_000) { provider() }
            val manifest = if (response?.index != null) {
                if (developmentManifest?.copy(chunks = emptyList()) == response) return
                withContext(Dispatchers.IO) { loadDevelopmentIndex(response, response.index) }
            } else {
                response
            }
            if (generation != developmentRefreshGeneration) return
            val slug = DevelopmentContent.SLUG
            if (manifest != null) {
                OfflineDumps.validateManifest(manifest)
                require(manifest.schemaVersion == 2.0 && manifest.chunks.isNotEmpty())
                if (manifest == developmentManifest) return
                val known = developmentManifest?.chunks?.associate {
                    it.number to it
                }.orEmpty()
                require(
                    manifest.chunks.all { entry ->
                        val prior = known[entry.number] ?: return@all true
                        prior.canonicalId == entry.canonicalId &&
                            (
                                prior.savedHadithId == null ||
                                    prior.savedHadithId == entry.savedHadithId
                                )
                    }
                )
                writeAtomically(
                    developmentManifestFile,
                    json.encodeToString(OfflineManifest.serializer(), manifest).encodeToByteArray()
                )
                developmentManifest = manifest
                bases = bases + (slug to manifest)
                val keep = manifest.chunks.mapTo(mutableSetOf()) { it.sha256 }
                chunkDirectory.listFiles()?.filter { it.name !in keep }?.forEach { it.delete() }
            } else {
                developmentManifest = null
                bases = bases - slug
                writeAtomically(developmentManifestFile, "null".encodeToByteArray())
                chunkDirectory.deleteRecursively()
                if (registry.collections.containsKey(slug)) delete(slug)
            }
            changed()
        } catch (_: kotlinx.coroutines.TimeoutCancellationException) {
            // Offline access retains the last verified decision.
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (error: Exception) {
            // A failed response does not replace the cached manifest.
            android.util.Log.d("DevelopmentContent", "Could not refresh the local manifest", error)
        }
    }

    suspend fun developmentReaderManifest(): OfflineManifest? {
        val authorized = developmentManifest ?: return null
        val slug = authorized.collectionSlug
        val record = recordFor(slug)
        val installed = withContext(Dispatchers.IO) {
            record.activeBase?.let { readableDevelopmentManifest(it, authorized) }
                ?: record.previousBase?.let { readableDevelopmentManifest(it, authorized) }
        } ?: return authorized
        if (recordFor(slug) == record && installed.contentVersion != record.activeBase) {
            updateRecord(slug) {
                it.copy(
                    activeBase = installed.contentVersion,
                    activeBaseGeneratedAt = installed.generatedAt,
                    previousBase = null
                )
            }
            dumpCache.remove(slug)
        }
        return installed
    }

    private fun readableDevelopmentManifest(
        version: String,
        authorized: OfflineManifest
    ): OfflineManifest? {
        val slug = authorized.collectionSlug
        val installed = stagedManifest(slug, "base", version, null) ?: return null
        return runCatching {
            OfflineDumps.validateManifest(installed)
            require(
                installed.license == authorized.license && installed.collectionSlug == slug &&
                    installed.contentVersion == version
            )
            val first = installed.chunks.first()
            if (first.packRecord != null) {
                indexedDevelopmentRow(installed, first)
            } else {
                checkNotNull(readBaseDump(slug, version))
            }
            installed
        }.getOrNull()
    }

    private fun indexedDevelopmentRow(
        manifest: OfflineManifest,
        chunk: DevelopmentContentChunk
    ): OfflineDumpHadith {
        val slice = requireNotNull(chunk.packRecord)
        val dir = versionDir(manifest.collectionSlug, "base", manifest.contentVersion, null)
        return java.io.RandomAccessFile(File(dir, "dump.json"), "r").use { file ->
            require(file.length().toDouble() == manifest.byteSize)
            file.seek(slice.offset.toLong())
            val bytes = ByteArray(slice.byteSize)
            file.readFully(bytes)
            verifiedDevelopmentRecord(bytes, manifest, chunk, slice)
        }
    }

    private fun verifiedDevelopmentRecord(
        bytes: ByteArray,
        manifest: OfflineManifest,
        chunk: DevelopmentContentChunk,
        slice: DevelopmentPackRecord
    ): OfflineDumpHadith {
        require(OfflineDumps.sha256Hex(bytes) == slice.sha256)
        val row = json.decodeFromString<OfflineDumpHadith>(bytes.decodeToString())
        require(
            row.canonicalId == chunk.canonicalId && row.providerHadithId == chunk.number &&
                row.collectionSlug == manifest.collectionSlug &&
                manifest.permitsReleaseEditions(row)
        )
        return row
    }

    suspend fun developmentPage(
        manifest: OfflineManifest,
        volume: String,
        index: Int,
        target: String?,
        cachedOnly: Boolean = false
    ): ReaderPageResult {
        require(canReadCuratedManifest(manifest) && volume == "1")
        val pageIndex = if (target ==
            null
        ) {
            index
        } else {
            manifest.chunks.indexOfFirst { it.number == target }
        }
        val chunk =
            manifest.chunks.getOrNull(pageIndex) ?: throw java.io.IOException("No content chunk")
        val slug = manifest.collectionSlug
        val record = recordFor(slug)
        if (record.activeBase == manifest.contentVersion ||
            record.previousBase == manifest.contentVersion
        ) {
            val row = withContext(Dispatchers.IO) {
                if (chunk.packRecord != null) {
                    runCatching { indexedDevelopmentRow(manifest, chunk) }.getOrNull()
                } else {
                    readBaseDump(slug, manifest.contentVersion)?.hadiths?.getOrNull(pageIndex)
                }
            }
            check(canReadCuratedManifest(manifest))
            if (row != null) {
                return DevelopmentContent.page(
                    readerHadith(row, null, chunk.savedHadithId),
                    pageIndex,
                    manifest
                )
            }
        }
        val file = File(chunkDirectory, chunk.sha256)
        val cached = withContext(Dispatchers.IO) {
            runCatching { developmentRow(file.readBytes(), manifest, chunk) }
                .onSuccess { file.setLastModified(System.currentTimeMillis()) }
                .getOrNull()
        }
        check(canReadCuratedManifest(manifest))
        if (cached !=
            null
        ) {
            return DevelopmentContent.page(
                readerHadith(cached, null, chunk.savedHadithId),
                pageIndex,
                manifest
            )
        }
        if (cachedOnly) throw java.io.IOException("Passage not cached")
        val bytes = withContext(Dispatchers.IO) {
            val authorization = protectedAuthorization(
                manifest,
                ProtectedContentOrigin.permitsObject(chunk.downloadUrl, "chunk", chunk.sha256)
            )
            fetchDevelopmentObject(chunk.downloadUrl, chunk.byteSize.toInt(), authorization)
        }
        check(canReadCuratedManifest(manifest))
        val row = developmentRow(bytes, manifest, chunk)
        if (bases[manifest.collectionSlug]?.contentVersion == manifest.contentVersion) {
            runCatching {
                writeAtomically(file, bytes)
                chunkDirectory.listFiles()?.sortedByDescending {
                    it.lastModified()
                }?.drop(64)?.forEach { it.delete() }
            }
        }
        return DevelopmentContent.page(
            readerHadith(row, null, chunk.savedHadithId),
            pageIndex,
            manifest
        )
    }

    private fun canReadCuratedManifest(manifest: OfflineManifest): Boolean {
        if (manifest.offlineAccessUntil == null) return developmentManifest != null
        val record = recordFor(manifest.collectionSlug)
        return hasPublishedAccess(manifest) &&
            (
                publishedManifests[manifest.collectionSlug]?.contentVersion ==
                    manifest.contentVersion ||
                    record.activeBase == manifest.contentVersion ||
                    record.previousBase == manifest.contentVersion
                )
    }

    private fun developmentRow(
        bytes: ByteArray,
        manifest: OfflineManifest,
        chunk: DevelopmentContentChunk
    ): OfflineDumpHadith {
        require(
            bytes.size.toDouble() == chunk.byteSize && OfflineDumps.sha256Hex(bytes) == chunk.sha256
        )
        val dump = json.decodeFromString<OfflineBaseDump>(bytes.decodeToString())
        OfflineDumps.validateBaseDump(dump)
        val row = dump.hadiths.single()
        require(
            dump.schemaVersion == 2.0 && dump.collectionSlug == manifest.collectionSlug &&
                (manifest.index != null || dump.contentVersion == manifest.contentVersion) &&
                dump.license == manifest.license &&
                row.canonicalId == chunk.canonicalId && row.providerHadithId == chunk.number &&
                manifest.permitsReleaseEditions(row)
        )
        return row
    }

    private suspend fun loadDevelopmentIndex(
        manifest: OfflineManifest,
        index: DevelopmentContentIndex
    ): OfflineManifest {
        OfflineDumps.validateManifest(manifest)
        val origin =
            requireNotNull(
                DevelopmentContent.objectOrigin(manifest.downloadUrl, "pack", manifest.sha256)
            )
        val authorization = protectedAuthorization(
            manifest,
            ProtectedContentOrigin.permitsObject(index.downloadUrl, "index", index.sha256)
        )
        val bytes = fetchDevelopmentObject(index.downloadUrl, index.byteSize.toInt(), authorization)
        require(OfflineDumps.sha256Hex(bytes) == index.sha256)
        val entries = json.decodeFromString<List<DevelopmentContentChunk>>(bytes.decodeToString())
        require(entries.size.toDouble() == index.count)
        val references = manifest.savedReferences
        require(
            references == null && origin.startsWith("http://") ||
                entries.all { it.savedHadithId == null }
        )
        val ids = references?.let { loadDevelopmentReferences(it, index, manifest) }
        val chunks = entries.mapIndexed { offset, entry ->
            entry.copy(
                downloadUrl = "$origin/chunk-${entry.sha256}.json",
                savedHadithId = ids?.get(offset) ?: entry.savedHadithId
            )
        }
        return manifest.copy(chunks = chunks).also(OfflineDumps::validateManifest)
    }

    private suspend fun loadDevelopmentReferences(
        descriptor: DevelopmentSavedReferences,
        index: DevelopmentContentIndex,
        manifest: OfflineManifest
    ): List<String> {
        val authorization = if (manifest.restrictedToAccount == true) {
            protectedAuthorization(
                manifest,
                ProtectedContentOrigin.permitsSaved(
                    descriptor.downloadUrl,
                    contentControlPlane,
                    manifest.collectionSlug,
                    manifest.contentVersion
                )
            )
        } else {
            require(descriptor.isAllowedOn(contentControlPlane))
            null
        }
        val bytes =
            fetchDevelopmentObject(
                descriptor.downloadUrl,
                descriptor.byteSize.toInt(),
                authorization
            )
        require(OfflineDumps.sha256Hex(bytes) == descriptor.sha256)
        val payload = json.decodeFromString<DevelopmentSavedReferences.Payload>(
            bytes.decodeToString()
        )
        val ids = payload.ids
        val idPattern = Regex("[a-z0-9]{20,64}")
        require(
            payload.indexSHA256 == index.sha256 && ids.size.toDouble() == index.count &&
                ids.toSet().size == ids.size && ids.all(idPattern::matches)
        )
        return ids
    }

    private suspend fun protectedAuthorization(
        manifest: OfflineManifest,
        permitted: Boolean
    ): String? {
        if (manifest.restrictedToAccount != true) return null
        require(permitted && allowsPublishedAccount(manifest))
        val subject = requireNotNull(manifest.protectedAccountSubject)
        val token = publishedContentProvider?.accountToken?.invoke(subject)
        require(!token.isNullOrBlank() && allowsPublishedAccount(manifest))
        return "Bearer $token"
    }

    private fun fetchDevelopmentObject(
        value: String,
        size: Int,
        authorization: String? = null
    ): ByteArray {
        val connection = java.net.URI(value).toURL().openConnection() as java.net.HttpURLConnection
        try {
            connection.instanceFollowRedirects = false
            connection.connectTimeout = 4_000
            connection.readTimeout = 4_000
            connection.setRequestProperty("Accept-Encoding", "gzip")
            if (authorization != null) connection.setRequestProperty("Authorization", authorization)
            check(connection.responseCode == 200)
            val body = connection.inputStream
            val decoded = if (connection.contentEncoding ==
                "gzip"
            ) {
                java.util.zip.GZIPInputStream(body)
            } else {
                body
            }
            return java.io.DataInputStream(decoded).use { stream ->
                ByteArray(size).also {
                    stream.readFully(it)
                    check(stream.read() == -1)
                }
            }
        } finally {
            connection.disconnect()
        }
    }

    private fun writeAtomically(file: File, bytes: ByteArray, createParent: Boolean = true) {
        val directory = requireNotNull(file.parentFile)
        if (createParent) directory.mkdirs()
        val tmp = File.createTempFile("hadithly-", ".tmp", directory)
        try {
            tmp.writeBytes(bytes)
            java.nio.file.Files.move(
                tmp.toPath(),
                file.toPath(),
                java.nio.file.StandardCopyOption.ATOMIC_MOVE,
                java.nio.file.StandardCopyOption.REPLACE_EXISTING
            )
        } finally {
            tmp.delete()
        }
    }

    private fun verifiedBase(bytes: ByteArray, manifest: OfflineManifest): OfflineBaseDump =
        verifiedBase(json.decodeFromString<OfflineBaseDump>(bytes.decodeToString()), manifest)

    private fun verifiedBase(dump: OfflineBaseDump, manifest: OfflineManifest): OfflineBaseDump {
        OfflineDumps.validateBaseDump(dump)
        require(dump.schemaVersion == manifest.schemaVersion)
        if (dump.schemaVersion == 2.0) {
            require(
                dump.collectionSlug == manifest.collectionSlug &&
                    dump.contentVersion == manifest.contentVersion &&
                    dump.license == manifest.license &&
                    dump.hadiths.map { it.canonicalId } == manifest.chunks.map { it.canonicalId } &&
                    dump.hadiths.map { it.providerHadithId } == manifest.chunks.map { it.number }
            )
        }
        return dump
    }

    fun baseManifest(slug: String): OfflineManifest? = bases[slug]

    fun curatedManifest(slug: String): OfflineManifest? =
        publishedManifests[slug] ?: developmentManifest?.takeIf { it.collectionSlug == slug }

    fun installedCuratedManifest(slug: String): OfflineManifest? =
        recordFor(slug).activeBase?.let { stagedManifest(slug, "base", it, null) }
            ?.takeIf { it.schemaVersion == 2.0 } ?: curatedManifest(slug)

    fun canSyncTranslationOverlay(slug: String, locale: String): Boolean {
        val manifest = installedCuratedManifest(slug) ?: return false
        val publishedCount = manifest.editions?.firstOrNull { it.locale == locale }?.count ?: 0.0
        return locale != "ar" && publishedCount < manifest.chunks.size &&
            installedOverlayAccess(manifest) && publishedContentProvider?.translationOverlay != null
    }

    private fun installedOverlayAccess(manifest: OfflineManifest): Boolean =
        manifest.offlineAccessUntil != null && hasPublishedAccess(manifest) &&
            recordFor(manifest.collectionSlug).activeBase == manifest.contentVersion

    private fun overlayFile(manifest: OfflineManifest, locale: String): File {
        val dir = versionDir(manifest.collectionSlug, "base", manifest.contentVersion, null)
        val localeKey = OfflineDumps.sha256Hex(locale.encodeToByteArray())
        return File(dir, "translation-overlay-$localeKey")
    }

    private fun verifiedOverlay(
        bytes: ByteArray,
        version: String,
        manifest: OfflineManifest,
        locale: String
    ): InstalledTranslationOverlay {
        require(bytes.size <= maxOverlayBytes && OfflineDumps.sha256Hex(bytes) == version)
        val deadline = requireNotNull(manifest.offlineAccessUntil)
        val overlay = json.decodeFromString<InstalledTranslationOverlay>(
            bytes.decodeToString(throwOnInvalidSequence = true)
        )
        require(
            overlay.schemaVersion == 1 && overlay.collectionSlug == manifest.collectionSlug &&
                overlay.contentVersion == manifest.contentVersion && overlay.locale == locale &&
                overlay.offlineAccessUntil > System.currentTimeMillis() &&
                overlay.offlineAccessUntil <= deadline
        )
        val availableIds = manifest.chunks.mapTo(mutableSetOf()) { it.canonicalId }
        require(overlay.translations.size in 1..48)
        require(
            overlay.translations.map {
                it.canonicalId
            }.toSet().size == overlay.translations.size
        )
        require(
            overlay.translations.all {
                it.canonicalId in availableIds && it.revisionId.isNotEmpty() &&
                    it.content.isNotEmpty() &&
                    (it.kind == "gemini_ai" || it.kind == "community")
            }
        )
        return overlay
    }

    private fun readOverlay(
        manifest: OfflineManifest,
        locale: String
    ): Pair<String, InstalledTranslationOverlay>? = runCatching {
        val file = overlayFile(manifest, locale)
        require(file.length() <= maxOverlayBytes + 65L)
        val bytes = file.readBytes()
        require(bytes.size in 66..maxOverlayBytes + 65 && bytes[64] == 10.toByte())
        val version = bytes.decodeToString(0, 64, throwOnInvalidSequence = true)
        val overlay =
            verifiedOverlay(bytes.copyOfRange(65, bytes.size), version, manifest, locale)
        version to overlay
    }.getOrNull()

    suspend fun syncTranslationOverlay(slug: String, locale: String): String {
        if (!canSyncTranslationOverlay(slug, locale)) return "unavailable"
        val manifest = installedCuratedManifest(slug) ?: return "unavailable"
        val fetch = publishedContentProvider?.translationOverlay ?: return "unavailable"
        val file = overlayFile(manifest, locale)
        if (!overlaySyncs.add(file)) return "unavailable"
        try {
            val known = withContext(Dispatchers.IO) { readOverlay(manifest, locale)?.first }
            var response =
                withTimeout(6_000) { fetch(slug, manifest.contentVersion, locale, known) }
            if (!installedOverlayAccess(manifest)) return "unavailable"
            if (response.state == "changed") {
                if (file.exists()) check(file.delete())
                response = withTimeout(6_000) { fetch(slug, manifest.contentVersion, locale, null) }
                if (!installedOverlayAccess(manifest)) return "unavailable"
            }
            when (response.state) {
                "ready" -> {
                    val version = requireNotNull(response.version)
                    val payload = requireNotNull(response.payload).encodeToByteArray()
                    verifiedOverlay(payload, version, manifest, locale)
                    writeAtomically(file, (version + "\n").encodeToByteArray() + payload)
                }
                "absent" -> if (file.exists()) check(file.delete())
                "unchanged" -> require(known != null)
                "unavailable" -> Unit
                else -> error("Invalid translation download state")
            }
            return response.state
        } finally {
            overlaySyncs.remove(file)
        }
    }

    suspend fun installedSharedTranslations(
        manifest: OfflineManifest,
        locale: String,
        hadiths: List<ReaderHadith>
    ): Map<String, CuratedTranslationState> {
        if (!installedOverlayAccess(manifest)) return emptyMap()
        val overlay =
            withContext(Dispatchers.IO) { readOverlay(manifest, locale)?.second }
                ?: return emptyMap()
        if (!installedOverlayAccess(manifest)) return emptyMap()
        val rows = overlay.translations.associateBy { it.canonicalId }
        return hadiths.mapNotNull { hadith ->
            val row = rows[hadith.canonicalId] ?: return@mapNotNull null
            if (row.originalRevision !=
                OfflineDumps.sha256Hex(hadith.arabicText.encodeToByteArray())
            ) {
                return@mapNotNull null
            }
            hadith.internalId to CuratedTranslationState(
                "shared",
                CuratedTranslationState.Shared(
                    row.revisionId,
                    row.originalRevision,
                    locale,
                    row.kind,
                    row.content,
                    overlay.offlineAccessUntil
                )
            )
        }.toMap()
    }

    fun packManifest(slug: String, locale: String): OfflineManifest? =
        packs[OfflineModels.packKey(slug, locale)]

    // MARK: - Status derivation

    fun status(slug: String, translationLocale: String?): OfflineCollectionStatus {
        val record = recordFor(slug)
        record.download?.let { download ->
            val fraction = _progress.value[OfflineModels.progressKey(slug, download.kind, download.locale)] ?: 0.0
            return when (OfflineDownloadState.fromWire(download.state)) {
                OfflineDownloadState.QUEUED -> OfflineCollectionStatus.Queued(fraction)
                OfflineDownloadState.DOWNLOADING -> OfflineCollectionStatus.Downloading(fraction)
                OfflineDownloadState.PAUSED -> OfflineCollectionStatus.Paused(fraction)
                OfflineDownloadState.VERIFYING -> OfflineCollectionStatus.Verifying
                OfflineDownloadState.FAILED ->
                    OfflineCollectionStatus.Failed(download.reason ?: "Download failed.")
            }
        }
        val published = publishedCollections.firstOrNull {
            slug !in publisherManifestsRefreshedSinceCatalog &&
                it.collectionSlug == slug && it.isAvailable &&
                (
                    it.protectedAccountSubject == null ||
                        it.protectedAccountSubject == publishedAccountSubject
                    )
        }
        val manifest = bases[slug]
        manifest?.takeIf {
            published == null || published.contentVersion == it.contentVersion
        }?.let {
            if (!OfflineModels.appVersionSatisfiesMinimum(appVersion, it.minAppVersion)) {
                return OfflineCollectionStatus.AppUpdateRequired(it.minAppVersion)
            }
        }
        val active = record.activeBase ?: return OfflineCollectionStatus.NotInstalled
        val offeredVersion = published?.contentVersion ?: manifest?.contentVersion
        val updateAvailable = offeredVersion != null && offeredVersion != active
        if (manifest == null) return OfflineCollectionStatus.Active(active, updateAvailable, false)
        var stalePack = false
        if (translationLocale != null) {
            val pack = packManifest(slug, translationLocale)
            val activePack = record.activePacks[translationLocale]
            stalePack = if (pack != null) {
                pack.contentVersion != activePack || pack.baseContentVersion != active
            } else {
                false
            }
            if (pack != null && activePack == null) stalePack = true
        }
        return OfflineCollectionStatus.Active(active, updateAvailable, stalePack)
    }

    // MARK: - Storage accounting

    fun offlineBytes(): Long = root.walkTopDown().filter {
        it.isFile && it.extension != "tmp" &&
            it.name !in setOf("registry.json", "registry.backup.json", "development-content.json")
    }
        .sumOf { it.length() }

    fun freeBytes(): Long = root.usableSpace

    /**
     * A download uses one file, which is renamed after verification.
     */
    fun storageError(manifest: OfflineManifest, retainedBytes: Long = 0): String? {
        val headroom = 8 * 1024 * 1024L
        val size = manifest.byteSize
        if (!size.isFinite() || size <= 0 || size % 1.0 != 0.0 ||
            size >= (Long.MAX_VALUE - headroom).toDouble()
        ) {
            return "The download size is invalid."
        }
        val retained = retainedBytes.takeIf { it in 0..size.toLong() } ?: 0
        val need = size.toLong() - retained + headroom
        val free = freeBytes()
        if (free < need) {
            return "Not enough storage: need ${OfflineModels.formatBytes(
                need
            )}, ${OfflineModels.formatBytes(free)} free."
        }
        return null
    }

    // MARK: - Download lifecycle

    fun enqueue(slug: String, kind: String, locale: String?): OfflineEnqueueResult =
        enqueue(slug, kind, locale, publisherSelectionVerified = false)

    private fun enqueue(
        slug: String,
        kind: String,
        locale: String?,
        publisherSelectionVerified: Boolean
    ): OfflineEnqueueResult {
        val record = recordFor(slug)
        record.download?.let { download ->
            if (download.protectedAccountSubject?.let { it != publishedAccountSubject } == true) {
                return OfflineEnqueueResult.Blocked(
                    "No offline file is published for this collection yet."
                )
            }
            return OfflineEnqueueResult.Started
        }
        val manifest = if (kind == "pack") {
            if (locale ==
                null
            ) {
                return OfflineEnqueueResult.Blocked("Pick a translation language first.")
            }
            packManifest(slug, locale)
        } else {
            bases[slug]
        }
        if (manifest == null || !allowsPublishedAccount(manifest)) {
            return OfflineEnqueueResult.Blocked(
                "No offline file is published for this collection yet."
            )
        }
        val activeVersion = if (kind == "pack") record.activePacks[locale] else record.activeBase
        if (activeVersion == manifest.contentVersion) return OfflineEnqueueResult.AlreadyActive
        if (!OfflineModels.appVersionSatisfiesMinimum(appVersion, manifest.minAppVersion)) {
            return OfflineEnqueueResult.Blocked("Update Hadithly to download this collection.")
        }
        if (kind == "base") {
            baseUpdateBlock(manifest, record, publisherSelectionVerified)?.let {
                return OfflineEnqueueResult.Blocked(it)
            }
        }
        storageError(manifest)?.let { return OfflineEnqueueResult.Blocked(it) }
        updateRecord(slug) {
            it.copy(
                download = OfflineDownloadRecord(
                    kind = kind,
                    contentVersion = manifest.contentVersion,
                    locale = locale,
                    state = OfflineDownloadState.QUEUED.wire,
                    updatedAt = System.currentTimeMillis().toDouble(),
                    protectedAccountSubject = manifest.protectedAccountSubject
                )
            )
        }
        startRun(slug)
        analytics?.record(
            com.hadithly.app.core.analytics.AnalyticsMetric.offlineActivationResultStarted
        )
        return OfflineEnqueueResult.Started
    }

    fun pause(slug: String) {
        if (recordFor(slug).download == null) return
        invalidateRun(slug)
        updateRecord(slug) { record ->
            val state = OfflineDownloadState.fromWire(record.download?.state ?: "")
            if (state == OfflineDownloadState.DOWNLOADING || state == OfflineDownloadState.QUEUED ||
                state == OfflineDownloadState.VERIFYING
            ) {
                record.copy(
                    download = record.download?.copy(state = OfflineDownloadState.PAUSED.wire)
                )
            } else {
                record
            }
        }
    }

    fun cancel(slug: String) {
        invalidateRun(slug)
        val record = recordFor(slug)
        record.download?.let { download ->
            analytics?.record(com.hadithly.app.core.analytics.AnalyticsMetric.offlineActivationResultCancelled)
            _progress.value = _progress.value - OfflineModels.progressKey(slug, download.kind, download.locale)
        }
        val partial = tmpFile(slug, record)
        val previous = runJobs[slug]
        if (partial != null) {
            partial.delete()
            runJobs[slug] = ioScope.launch(start = CoroutineStart.UNDISPATCHED) {
                withContext(NonCancellable) {
                    previous?.join()
                    partial.delete()
                }
            }
        }
        updateRecord(slug) { it.copy(download = null) }
    }

    fun retry(slug: String) {
        val download = recordFor(slug).download ?: return
        if (download.protectedAccountSubject?.let { it != publishedAccountSubject } == true) return
        if (currentManifest(slug, download)?.let { !allowsPublishedAccount(it) } == true) return
        updateRecord(slug) {
            it.copy(
                download = download.copy(
                    state = OfflineDownloadState.QUEUED.wire,
                    reason = null,
                    updatedAt = System.currentTimeMillis().toDouble(),
                ),
            )
        }
        startRun(slug)
    }

    /**
     * Deletes downloaded files only. Saved items, folders, notes, reading
     * positions, and preferences live in other stores and are untouched.
     */
    fun delete(slug: String) {
        invalidateRun(slug)
        File(root, slug).deleteRecursively()
        registry = registry.copy(collections = registry.collections - slug)
        dumpCache.keys.filter { it == slug }.forEach { dumpCache.remove(it) }
        packCache.keys.filter { it.startsWith("$slug#") }.forEach { packCache.remove(it) }
        saveRegistry()
        changed()
    }

    private fun isRetainedProtectedVersion(
        manifest: OfflineManifest,
        record: OfflineCollectionRecord
    ): Boolean = manifest.schemaVersion == 2.0 && manifest.restrictedToAccount == true &&
        manifest.protectedAccountSubject != null &&
        manifest.contentVersion == record.previousBase

    private suspend fun restoreRetainedVersionAccess(manifest: OfflineManifest): Boolean {
        val slug = manifest.collectionSlug
        val generation = publishedRefreshGenerations[slug]
        if (publishedManifests[slug] != manifest) return false
        if (!hasPublishedAccess(manifest)) {
            refreshInstalledAccess(manifest, requirePublisherSelection = true)
        }
        return generation == publishedRefreshGenerations[slug] &&
            publishedManifests[slug] == manifest &&
            hasPublishedAccess(manifest)
    }

    private fun baseUpdateBlock(
        manifest: OfflineManifest,
        record: OfflineCollectionRecord,
        publisherSelectionVerified: Boolean
    ): String? {
        val activeAt = record.activeBaseGeneratedAt ?: return null
        if (record.activeBase == null || manifest.generatedAt >= activeAt) return null
        if (!isRetainedProtectedVersion(manifest, record)) {
            return "The server offers an older file than your installed copy. " +
                "Your copy stays active."
        }
        return if (publisherSelectionVerified && hasPublishedAccess(manifest)) {
            null
        } else {
            "This file's license could not be verified."
        }
    }

    suspend fun update(slug: String, translationLocale: String?): OfflineEnqueueResult {
        val publisherSelectionVerified =
            isPublishedCollection(slug) && refreshPublishedManifest(slug)
        val selected = publishedManifests[slug]
        if (publisherSelectionVerified && selected != null &&
            isRetainedProtectedVersion(selected, recordFor(slug)) &&
            !restoreRetainedVersionAccess(selected)
        ) {
            return OfflineEnqueueResult.Blocked(
                "The publisher's selected release could not be verified."
            )
        }
        return enqueue(slug, "base", translationLocale, publisherSelectionVerified)
    }

    // MARK: - Download runner (idempotent)

    private fun invalidateRun(slug: String) {
        runGenerations[slug] = (runGenerations[slug] ?: 0) + 1
        runJobs[slug]?.cancel()
    }

    private fun isCurrentRun(slug: String, generation: Int): Boolean =
        (runGenerations[slug] ?: 0) == generation

    private fun startRun(slug: String) {
        val previous = runJobs[slug]
        invalidateRun(slug)
        val generation = runGenerations[slug] ?: 0
        runJobs[slug] = ioScope.launch(start = CoroutineStart.UNDISPATCHED) {
            try {
                withContext(NonCancellable) { previous?.join() }
                yield()
                runLoop(slug, generation)
            } finally {
                // Only the current run clears its own handle; a newer run's
                // job for the same slug must survive.
                if (isCurrentRun(slug, generation)) runJobs.remove(slug)
            }
        }
    }

    private suspend fun runLoop(slug: String, generation: Int) {
        while (isCurrentRun(slug, generation)) {
            var download = recordFor(slug).download
                ?.takeIf { OfflineDownloadState.fromWire(it.state) == OfflineDownloadState.QUEUED }
                ?: return
            if (download.protectedAccountSubject?.let { it != publishedAccountSubject } == true) {
                pause(slug)
                return
            }
            val publisherSelectionVerified: Boolean
            if (download.kind == "base" && isPublishedCollection(slug)) {
                val expectedRefresh = (publishedRefreshGenerations[slug] ?: 0) + 1
                publisherSelectionVerified = refreshPublishedManifest(slug)
                if (!isCurrentRun(slug, generation)) return
                if (publishedRefreshGenerations[slug] != expectedRefresh) {
                    updateRecord(slug) {
                        it.copy(
                            download = it.download?.copy(state = OfflineDownloadState.PAUSED.wire)
                        )
                    }
                    return
                }
            } else {
                publisherSelectionVerified = false
                if (!refreshDownloadManifests(download, slug, generation)) return
            }
            if (!isCurrentRun(slug, generation)) return
            val record = recordFor(slug)
            val manifest = currentManifest(slug, download)
            if (download.kind == "base" && download.protectedAccountSubject != null &&
                download.contentVersion == record.previousBase
            ) {
                val canRestore = publisherSelectionVerified && manifest != null &&
                    isRetainedProtectedVersion(manifest, record) &&
                    restoreRetainedVersionAccess(manifest)
                if (!isCurrentRun(slug, generation)) return
                if (!canRestore) {
                    failDownload(slug, "The publisher's selected release could not be verified.")
                    return
                }
            }
            if (manifest == null ||
                (manifest.offlineAccessUntil != null && !hasPublishedAccess(manifest))
            ) {
                failDownload(slug, "No offline file is published for this collection yet.")
                return
            }
            val installed = if (download.kind ==
                "base"
            ) {
                record.activeBase
            } else {
                download.locale?.let(record.activePacks::get)
            }
            if (installed == manifest.contentVersion) {
                updateRecord(slug) { it.copy(download = null) }
                return
            }
            if (!OfflineModels.appVersionSatisfiesMinimum(appVersion, manifest.minAppVersion)) {
                failDownload(slug, "Update Hadithly to download this collection.")
                return
            }
            if (download.kind == "base") {
                val selectionIsCurrent =
                    publisherSelectionVerified && download.contentVersion == manifest.contentVersion
                baseUpdateBlock(manifest, record, selectionIsCurrent)?.let {
                    failDownload(slug, it)
                    return
                }
            }
            if (manifest.contentVersion != download.contentVersion) {
                tmpFile(slug, record)?.delete()
                download = download.copy(contentVersion = manifest.contentVersion)
                updateRecord(slug) { it.copy(download = download) }
            }
            downloadBytes(slug, download, manifest, generation)
            if (!isCurrentRun(slug, generation)) return
            if (download.kind == "base") {
                val locale = download.locale ?: packLocaleHint(slug)
                if (locale != null) chainPackIfNeeded(slug, locale)
            }
        }
    }

    private suspend fun refreshDownloadManifests(
        download: OfflineDownloadRecord,
        slug: String,
        generation: Int
    ): Boolean {
        val provider = manifestProvider ?: return false
        try {
            val response = withTimeout(manifestTimeoutMs) { provider(download.locale) }
            if (!isCurrentRun(slug, generation)) return false
            if (download.kind == "base") {
                bases = bases + response.bases.associateBy { it.collectionSlug }
            } else {
                packs = packs + response.packs.associateBy {
                    OfflineModels.packKey(it.collectionSlug, it.locale ?: "")
                }
            }
        } catch (_: Exception) {
            if (isCurrentRun(slug, generation)) {
                failDownload(slug, "Could not reach the server. Try again when you are online.")
            }
            return false
        }
        return true
    }

    private fun failDownload(slug: String, reason: String) {
        updateRecord(slug) {
            it.copy(
                download = it.download?.copy(
                    state = OfflineDownloadState.FAILED.wire,
                    reason = reason
                )
            )
        }
    }

    private fun packLocaleHint(slug: String): String? =
        packs.keys.firstOrNull { it.startsWith("$slug#") }?.removePrefix("$slug#")

    private fun chainPackIfNeeded(slug: String, locale: String) {
        val record = recordFor(slug)
        val pack = packManifest(slug, locale) ?: return
        if (record.download != null) return
        if (record.activePacks[locale] == pack.contentVersion) return
        if (pack.baseContentVersion != (record.stagedBase ?: record.activeBase)) return
        updateRecord(slug) {
            it.copy(
                download = OfflineDownloadRecord(
                    kind = "pack",
                    contentVersion = pack.contentVersion,
                    locale = locale,
                    state = OfflineDownloadState.QUEUED.wire,
                    updatedAt = System.currentTimeMillis().toDouble(),
                ),
            )
        }
    }

    private fun currentManifest(slug: String, download: OfflineDownloadRecord): OfflineManifest? =
        if (download.kind == "pack" && download.locale != null) {
            packManifest(slug, download.locale)
        } else {
            bases[slug]
        }

    private fun versionDir(slug: String, kind: String, version: String, locale: String?): File {
        val leaf = if (kind == "pack") "pack-${locale ?: "unknown"}" else "base"
        return File(File(File(root, slug), leaf), OfflineModels.directoryName(version))
    }

    private fun tmpFile(slug: String, record: OfflineCollectionRecord): File? {
        val download = record.download ?: return null
        return File(
            versionDir(slug, download.kind, download.contentVersion, download.locale),
            "download.tmp",
        )
    }

    private suspend fun downloadBytes(
        slug: String,
        download: OfflineDownloadRecord,
        manifest: OfflineManifest,
        generation: Int,
    ) {
        if (!isCurrentRun(slug, generation)) return
        val dir = versionDir(slug, download.kind, download.contentVersion, download.locale)
        val tmp = File(dir, "download.tmp")
        storageError(manifest, retainedBytes = tmp.length())?.let { reason ->
            failDownload(slug, reason)
            return
        }
        updateRecord(slug) {
            it.copy(download = it.download?.copy(state = OfflineDownloadState.DOWNLOADING.wire))
        }
        val key = OfflineModels.progressKey(slug, download.kind, download.locale)
        withContext(Dispatchers.IO) { dir.mkdirs() }
        if (manifest.downloadUrl.isNullOrBlank()) {
            if (isCurrentRun(slug, generation)) {
                updateRecord(slug) {
                    it.copy(
                        download = it.download?.copy(
                            state = OfflineDownloadState.FAILED.wire,
                            reason = "The download link is invalid. Try again.",
                        ),
                    )
                }
            }
            return
        }
        try {
            val progressScope = CoroutineScope(currentCoroutineContext())
            val progress: (Double) -> Unit = { fraction ->
                progressScope.launch {
                    if (isCurrentRun(slug, generation) &&
                        recordFor(slug).download?.state == OfflineDownloadState.DOWNLOADING.wire
                    ) {
                        _progress.value = _progress.value + (key to fraction)
                    }
                }
            }
            val authorization = protectedAuthorization(
                manifest,
                ProtectedContentOrigin.permitsObject(manifest.downloadUrl, "pack", manifest.sha256)
            )
            if (authorization == null) {
                transport.downloadToFile(
                    manifest.downloadUrl,
                    tmp,
                    manifest.byteSize.toLong(),
                    progress
                )
            } else {
                HttpOfflineTransport().downloadToFile(
                    manifest.downloadUrl,
                    tmp,
                    manifest.byteSize.toLong(),
                    authorization,
                    progress
                )
            }
            if (!isCurrentRun(slug, generation)) return
            if (!allowsPublishedAccount(manifest)) {
                pause(slug)
                return
            }
            _progress.value = _progress.value + (key to 1.0)
            updateRecord(slug) {
                it.copy(download = it.download?.copy(state = OfflineDownloadState.VERIFYING.wire))
            }
            verifyAndStage(slug, download, manifest, tmp, generation)
        } catch (_: CancellationException) {
            if (isCurrentRun(slug, generation)) {
                updateRecord(slug) {
                    it.copy(download = it.download?.copy(state = OfflineDownloadState.PAUSED.wire))
                }
            }
        } catch (_: Exception) {
            if (isCurrentRun(slug, generation)) {
                analytics?.record(com.hadithly.app.core.analytics.AnalyticsMetric.offlineActivationResultFailed)
                updateRecord(slug) {
                    it.copy(
                        download = it.download?.copy(
                            state = OfflineDownloadState.FAILED.wire,
                            reason = "The download was interrupted. Your installed copy still works.",
                        ),
                    )
                }
            }
        }
    }

    // MARK: - Verify, stage, activate, rollback

    private fun stagedManifestFile(
        slug: String,
        kind: String,
        version: String,
        locale: String?
    ): File = File(versionDir(slug, kind, version, locale), "manifest.json")

    private fun stagedManifest(
        slug: String,
        kind: String,
        version: String,
        locale: String?
    ): OfflineManifest? {
        val file = stagedManifestFile(slug, kind, version, locale)
        if (!file.isFile) return null
        return runCatching {
            json.decodeFromString<OfflineManifest>(file.readText()).also { manifest ->
                if (version.startsWith("od2:")) {
                    require(
                        manifest.collectionSlug == slug && manifest.contentVersion == version &&
                            manifest.kind == kind && manifest.locale == locale
                    )
                    OfflineDumps.validateManifest(manifest)
                }
            }
        }.getOrNull()
    }

    @OptIn(ExperimentalSerializationApi::class)
    private suspend fun verifyAndStage(
        slug: String,
        download: OfflineDownloadRecord,
        manifest: OfflineManifest,
        tmp: File,
        generation: Int
    ) {
        val record = recordFor(slug)
        val expectedBase = if (download.kind == "pack") {
            record.stagedBase ?: record.activeBase
        } else {
            null
        }
        val verificationFailure = withContext(Dispatchers.IO) {
            if (!tmp.isFile) return@withContext "The download was interrupted. Your installed copy still works."
            try {
                OfflineDumps.assertValidForFile(manifest, tmp, expectedBase)
            } catch (error: OfflineDumpException) {
                return@withContext when (error.code) {
                    "checksum_mismatch" ->
                        "The file failed its checksum. Your installed copy still works."
                    "unsupported_schema" ->
                        "This file needs a newer Hadithly. Update the app and try again."
                    "incompatible_pack" ->
                        "This translation does not match the installed Arabic file."
                    "missing_license", "unlicensed_source" ->
                        "This file's license could not be verified."
                    else -> "This file failed validation. Your installed copy still works."
                }
            } catch (_: Exception) {
                return@withContext "This file failed validation. Your installed copy still works."
            }
            try {
                var problem: String? = null
                if (download.kind == "base") {
                    val dump = tmp.inputStream().use {
                        verifiedBase(json.decodeFromStream<OfflineBaseDump>(it), manifest)
                    }
                    if (manifest.chunks.isNotEmpty()) {
                        RandomAccessFile(tmp, "r").use { file ->
                            for (chunk in manifest.chunks) {
                                val slice = chunk.packRecord ?: continue
                                file.seek(slice.offset.toLong())
                                val bytes = ByteArray(slice.byteSize).also { file.readFully(it) }
                                verifiedDevelopmentRecord(bytes, manifest, chunk, slice)
                            }
                        }
                    }
                    val anchors = pendingAnchors(slug)
                    val activeVersion = record.activeBase
                    if (activeVersion != null && anchors.isNotEmpty()) {
                        val ids = dump.hadiths.map { it.canonicalId }.toSet()
                        // Narrow coverage only when the installed bytes match the manifest.
                        val activeDump = readBaseDump(slug, activeVersion, verifyIntegrity = true)
                        val coveredAnchors = activeDump?.let { dump ->
                            anchors.intersect(dump.hadiths.map { it.canonicalId }.toSet())
                        } ?: anchors
                        val missing = coveredAnchors.count { it !in ids }
                        if (missing > 0) {
                            tmp.delete()
                            problem = "__missing_anchors__:$missing"
                        }
                    }
                } else {
                    val pack = tmp.inputStream().use {
                        json.decodeFromStream<OfflineTranslationPack>(it)
                    }
                    OfflineDumps.validatePack(pack)
                    val baseVersion = record.stagedBase ?: record.activeBase
                    if (pack.baseContentVersion != baseVersion) {
                        problem = "__incompatible_pack__"
                    }
                }
                problem
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                "This file failed validation. Your installed copy still works."
            }
        }
        if (!isCurrentRun(slug, generation)) return
        val failure = verificationFailure ?: run {
            val finalName = if (download.kind == "base") "dump.json" else "pack.json"
            val dir = versionDir(slug, download.kind, download.contentVersion, download.locale)
            val manifestFile = stagedManifestFile(
                slug,
                download.kind,
                download.contentVersion,
                download.locale
            )
            val pendingManifest = File(dir, "manifest.json.tmp")
            try {
                withContext(Dispatchers.IO) {
                    pendingManifest.writeText(
                        json.encodeToString(OfflineManifest.serializer(), manifest)
                    )
                }
                if (download.kind == "base" && isRetainedProtectedVersion(manifest, record)) {
                    val selectionIsCurrent =
                        refreshPublishedManifest(slug) && publishedManifests[slug] == manifest
                    if (!isCurrentRun(slug, generation) ||
                        recordFor(slug).download != record.download
                    ) {
                        return
                    }
                    if (!selectionIsCurrent) {
                        failDownload(
                            slug,
                            "The publisher's selected release could not be verified."
                        )
                        return
                    }
                }
                if (!isCurrentRun(slug, generation)) return
                if (manifest.offlineAccessUntil != null && !hasPublishedAccess(manifest)) {
                    failDownload(slug, "This file's license could not be verified.")
                    return
                }
                currentCoroutineContext().ensureActive()
                Files.move(
                    tmp.toPath(),
                    File(dir, finalName).toPath(),
                    StandardCopyOption.ATOMIC_MOVE,
                    StandardCopyOption.REPLACE_EXISTING
                )
                Files.move(
                    pendingManifest.toPath(),
                    manifestFile.toPath(),
                    StandardCopyOption.ATOMIC_MOVE,
                    StandardCopyOption.REPLACE_EXISTING
                )
                null
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: Exception) {
                "This file failed validation. Your installed copy still works."
            } finally {
                pendingManifest.delete()
            }
        }
        when {
            failure == null -> {
                updateRecord(slug) { current ->
                    if (download.kind == "base") {
                        current.copy(stagedBase = download.contentVersion, download = null)
                    } else if (download.locale != null) {
                        current.copy(
                            stagedPacks = current.stagedPacks + (download.locale to download.contentVersion),
                            download = null,
                        )
                    } else {
                        current
                    }
                }
                activateStaged(slug)
            }
            failure.startsWith("__missing_anchors__:") -> {
                val count = failure.removePrefix("__missing_anchors__:").toIntOrNull() ?: 0
                updateRecord(slug) {
                    it.copy(
                        stagedBase = null,
                        download = it.download?.copy(
                            state = OfflineDownloadState.FAILED.wire,
                            reason = "The new file is missing $count of your saved hadiths. Your copy stays active.",
                        ),
                    )
                }
            }
            failure == "__incompatible_pack__" -> {
                updateRecord(slug) {
                    it.copy(
                        download = it.download?.copy(
                            state = OfflineDownloadState.FAILED.wire,
                            reason = "This translation does not match the installed Arabic file.",
                        ),
                    )
                }
                tmp.delete()
            }
            else -> {
                updateRecord(slug) {
                    it.copy(
                        download = it.download?.copy(
                            state = OfflineDownloadState.FAILED.wire,
                            reason = failure,
                        ),
                    )
                }
                tmp.delete()
            }
        }
    }

    fun setAnchorProvider(slug: String, provider: () -> Set<String>) {
        anchorProviders[slug] = provider
    }

    private fun pendingAnchors(slug: String): Set<String> =
        (if (isPublishedCollection(slug)) publishedAnchorProvider?.invoke(slug) else null)
            ?: anchorProviders[slug]?.invoke().orEmpty()

    /**
     * Flips the active pointer to the staged version. The previous version
     * stays on disk for rollback; older generations are pruned.
     */
    fun activateStaged(slug: String) {
        val record = recordFor(slug)
        val hadStaged = record.stagedBase != null || record.stagedPacks.isNotEmpty()
        val previousBase = record.activeBase
        var next = record
        val staged = record.stagedBase
        if (staged != null) {
            if (staged.startsWith("od2:")) {
                val manifest = stagedManifest(slug, "base", staged, null) ?: return
                if (manifest.restrictedToAccount == true && !hasPublishedAccess(manifest)) return
            }
            val generatedAt = bases[slug]?.takeIf { it.contentVersion == staged }?.generatedAt
                ?: stagedManifest(slug, "base", staged, null)?.generatedAt
            next = next.copy(
                activeBase = staged,
                activeBaseGeneratedAt = generatedAt,
                stagedBase = null,
                previousBase = previousBase.takeIf {
                    staged.startsWith("od1:") || slug == DevelopmentContent.SLUG ||
                        bases[slug]?.schemaVersion == 2.0
                }
            )
            dumpCache.remove(slug)
        }
        if (record.stagedPacks.isNotEmpty()) {
            next = next.copy(
                activePacks = next.activePacks + record.stagedPacks,
                stagedPacks = emptyMap(),
            )
            record.stagedPacks.keys.forEach { packCache.remove("$slug#$it") }
        }
        val oldRegistry = registry
        registry = registry.copy(collections = registry.collections + (slug to next))
        if (!saveRegistry()) {
            registry = oldRegistry
            return
        }
        val keep = buildSet {
            next.activeBase?.let { add(it) }
            if (previousBase != null && previousBase != next.activeBase) add(previousBase)
        }
        prune(slug, keep)
        if (hadStaged) {
            analytics?.record(if (previousBase == null) com.hadithly.app.core.analytics.AnalyticsMetric.offlineActivationResultActivated else com.hadithly.app.core.analytics.AnalyticsMetric.offlineActivationResultUpdated)
            analytics?.flush()
        }
        changed()
    }

    /**
     * Rollback is a pointer flip back to the retained previous version.
     * Used when post-activation reads prove the new bytes unreadable.
     */
    fun rollback(slug: String, version: String): Boolean {
        if (version.startsWith("od2:")) {
            val manifest = stagedManifest(slug, "base", version, null) ?: return false
            if (manifest.restrictedToAccount == true && !hasPublishedAccess(manifest)) return false
        }
        val dumpFile = File(versionDir(slug, "base", version, null), "dump.json")
        if (!dumpFile.isFile) return false
        updateRecord(slug) { it.copy(activeBase = version, stagedBase = null) }
        dumpCache.remove(slug)
        return true
    }

    private fun prune(slug: String, keep: Set<String>) {
        val baseRoot = File(File(root, slug), "base")
        val keepDirs = keep.map(OfflineModels::directoryName).toSet()
        baseRoot.listFiles()?.filter { it.isDirectory && it.name !in keepDirs }
            ?.forEach { it.deleteRecursively() }
    }

    // MARK: - Reader fallback (offline-tolerant, read-first)

    fun loadActiveDump(slug: String): OfflineBaseDump? = loadCachedDump(slug)?.dump

    private fun loadCachedDump(slug: String): CachedDump? {
        if (slug == DevelopmentContent.SLUG && developmentManifest == null) return null
        val record = recordFor(slug)
        val version = record.activeBase ?: return null
        if (version.startsWith("od2:")) {
            val manifest = stagedManifest(slug, "base", version, null) ?: return null
            if (manifest.restrictedToAccount == true && !hasPublishedAccess(manifest)) return null
        }
        dumpCache[slug]?.let { return it }
        val dump = if (version.startsWith("od1:")) {
            val active = stagedManifest(slug, "base", version, null) ?: return null
            if (active.schemaVersion != 1.0 || active.kind != "base" ||
                active.collectionSlug != slug ||
                active.contentVersion != version || !active.license.permitsOfflineUse
            ) {
                return null
            }
            verifiedLegacyDump(active) ?: recoverLegacyBase(record, active)
        } else {
            readBaseDump(slug, version)
                ?: (if (slug == DevelopmentContent.SLUG) recoverDevelopmentPack(version) else null)
        } ?: return null
        return CachedDump(dump).also { dumpCache[slug] = it }
    }

    private fun verifiedLegacyDump(manifest: OfflineManifest): OfflineBaseDump? = runCatching {
        val dir = versionDir(manifest.collectionSlug, "base", manifest.contentVersion, null)
        val bytes = File(dir, "dump.json").readBytes()
        OfflineDumps.assertValidForBytes(manifest, bytes)
        verifiedBase(bytes, manifest).takeIf {
            it.collectionSlug == manifest.collectionSlug &&
                it.contentVersion == manifest.contentVersion &&
                it.license == manifest.license
        }
    }.getOrNull()

    private fun recoverLegacyBase(
        record: OfflineCollectionRecord,
        active: OfflineManifest
    ): OfflineBaseDump? {
        val slug = active.collectionSlug
        val version = record.previousBase?.takeIf {
            it != active.contentVersion && it.startsWith("od1:")
        } ?: return null
        val previous = stagedManifest(slug, "base", version, null) ?: return null
        if (previous.schemaVersion != 1.0 || previous.kind != "base" ||
            previous.collectionSlug != slug ||
            previous.contentVersion != version || previous.license != active.license
        ) {
            return null
        }
        val dump = verifiedLegacyDump(previous) ?: return null
        updateRecord(slug) {
            it.copy(
                activeBase = version,
                activeBaseGeneratedAt = previous.generatedAt,
                previousBase = null
            )
        }
        return dump
    }

    @OptIn(ExperimentalSerializationApi::class)
    private fun readBaseDump(
        slug: String,
        version: String,
        verifyIntegrity: Boolean = false
    ): OfflineBaseDump? {
        val file = File(versionDir(slug, "base", version, null), "dump.json")
        if (!file.isFile) return null
        if (version.startsWith("od2:")) {
            val authorization = stagedManifest(slug, "base", version, null) ?: return null
            if (authorization.restrictedToAccount == true &&
                !hasPublishedAccess(authorization)
            ) {
                return null
            }
        }
        return runCatching {
            if (verifyIntegrity || slug == DevelopmentContent.SLUG) {
                val manifest = stagedManifest(slug, "base", version, null) ?: return null
                if (manifest.kind != "base" ||
                    manifest.collectionSlug != slug ||
                    manifest.contentVersion != version
                ) {
                    return null
                }
                OfflineDumps.assertValidForFile(manifest, file, null)
                return@runCatching file.inputStream().use {
                    verifiedBase(json.decodeFromStream<OfflineBaseDump>(it), manifest)
                }
            }
            file.inputStream().use { json.decodeFromStream<OfflineBaseDump>(it) }
        }.getOrNull()
    }

    private fun recoverDevelopmentPack(excluding: String): OfflineBaseDump? {
        val slug = DevelopmentContent.SLUG
        val version = recordFor(slug).previousBase?.takeUnless { it == excluding } ?: return null
        val previous = readBaseDump(slug, version) ?: return null
        updateRecord(slug) {
            it.copy(
                activeBase = previous.contentVersion,
                activeBaseGeneratedAt = previous.generatedAt,
                previousBase = null
            )
        }
        return previous
    }

    fun loadActivePack(slug: String, locale: String): OfflineTranslationPack? {
        val key = "$slug#$locale"
        packCache[key]?.let { return it }
        val version = recordFor(slug).activePacks[locale] ?: return null
        val file = File(versionDir(slug, "pack", version, locale), "pack.json")
        if (!file.isFile) return null
        val pack = runCatching {
            json.decodeFromString<OfflineTranslationPack>(file.readText())
        }.getOrNull() ?: return null
        packCache[key] = pack
        return pack
    }

    fun translation(canonicalId: String, slug: String, locale: String): String? =
        // Version 1 packs have no per-entry rights or revocation identity.
        null

    fun offlineHadith(canonicalId: String, slug: String, locale: String?): ReaderHadith? {
        val dump = loadActiveDump(slug) ?: return null
        val row = dump.hadiths.firstOrNull { it.canonicalId == canonicalId } ?: return null
        return readerHadith(row, locale?.let { translation(canonicalId, slug, it) })
    }

    private fun readerHadith(
        row: OfflineDumpHadith,
        packContent: String?,
        savedHadithId: String? = null
    ): ReaderHadith {
        val sourceClaim = row.authenticity
        val introduction = row.provider == "sunnah_now" && row.collectionSlug == "muslim" &&
            (row.providerHadithId == "0" || row.volumeId == "1" && row.chapterId == "0") &&
            sourceClaim.kind == "collection_scope"
        return ReaderHadith(
            _id = savedHadithId ?: row.canonicalId,
            provider = row.provider,
            canonicalId = row.canonicalId,
            providerHadithId = row.providerHadithId,
            collectionSlug = row.collectionSlug,
            volumeId = row.volumeId,
            chapterId = row.chapterId,
            arabicText = row.arabicText,
            englishText = packContent ?: row.englishText,
            narrator = row.narrator,
            narratorAr = row.narratorAr,
            referenceDisplay = row.referenceDisplay,
            collectionName = row.collectionName,
            chapterName = row.chapterName,
            authenticity = AuthenticityClaim(
                kind = if (introduction) "unverified" else sourceClaim.kind,
                normalizedGrade = sourceClaim.normalizedGrade.takeUnless { introduction },
                claimScope = if (introduction) "none" else sourceClaim.claimScope,
                sourceLabel = if (introduction) {
                    "Authenticity not verified"
                } else {
                    sourceClaim.sourceLabel
                },
                sourceName = sourceClaim.sourceName,
                sourceUrl = sourceClaim.sourceUrl,
                verificationMethod = if (introduction) {
                    "unavailable"
                } else {
                    sourceClaim.verificationMethod
                }
            ),
            sourceEditions = row.sourceEditions
        )
    }

    private fun orderedRows(rows: List<OfflineDumpHadith>): List<OfflineDumpHadith> {
        val usesSourceChapters = rows.all {
            it.provider == "sunnah_now" &&
                it.chapterId?.toIntOrNull() != null
        }
        return rows.sortedWith { left, right ->
            val chapterOrder = if (usesSourceChapters) {
                left.chapterId!!.toInt().compareTo(
                    right.chapterId!!.toInt()
                )
            } else {
                0
            }
            if (chapterOrder != 0) {
                chapterOrder
            } else {
                OfflineModels.compareProviderHadithIds(
                    left.providerHadithId,
                    right.providerHadithId
                )
            }
        }
    }

    /**
     * Offline page with the same content-sized chunking as the server, over
     * dotted-id-ordered volume hadiths. R1 positions restore by semantic
     * anchor, so approximate page numbers never strand the reader.
     */
    fun offlinePage(slug: String, volumeId: String?, page: Int, locale: String?, targetHadith: String? = null): ReaderPageResult? {
        val cached = loadCachedDump(slug) ?: return null
        val chunks = cached.pages(volumeId) ?: run {
            val matched = cached.dump.hadiths.filter {
                volumeId == null || (it.volumeId ?: "1") == volumeId
            }
            val rows = if (volumeId == null) {
                matched.sortedWith { left, right ->
                    OfflineModels.compareProviderHadithIds(
                        left.providerHadithId,
                        right.providerHadithId
                    )
                }
            } else {
                orderedRows(matched)
            }
            OfflineModels.chunkHadiths(
                rows,
                arabicText = { it.arabicText },
                englishText = { it.englishText },
                narrator = { it.narrator },
                narratorAr = { it.narratorAr }
            ).also { cached.rememberPages(volumeId, it) }
        }
        if (chunks.isEmpty()) return null
        val index = if (targetHadith != null) {
            chunks.indexOfFirst { chunk -> chunk.any { it.providerHadithId == targetHadith } }.takeIf { it >= 0 } ?: return null
        } else page.coerceIn(0, chunks.size - 1)
        val items = chunks[index].map { row ->
            readerHadith(row, locale?.let { translation(row.canonicalId, slug, it) })
        }
        // contentVersion/pageKey stay "legacy": offline chunking is
        // approximate (not the server's cv1 versions), and restoration
        // resolves semantically through the exact canonical anchor.
        // Claiming the dump's od1: version here crashes position saves
        // against the R1 wire contract on device.
        return ReaderPageResult(
            items = items,
            page = (index + 1).toDouble(),
            pageSize = items.size.toDouble(),
            totalPages = chunks.size.toDouble(),
            hasMore = index + 1 < chunks.size,
            contentVersion = "legacy",
            paginationVersion = 1.0,
            pageKey = "legacy",
        )
    }

    /**
     * Outline synthesized from the dump's own volume ids and counts. Titles
     * fall back to the volume id: Hadithly never invents chapter names, and
     * offline volume titles are no exception.
     */
    fun offlineOutline(slug: String): CollectionOutlineResult? {
        val dump = loadActiveDump(slug) ?: return null
        return CollectionOutlineResult(
            volumes = dump.hadiths.groupBy { it.volumeId ?: "1" }.map { (volume, rows) ->
                val labels = rows.mapNotNull {
                    it.providerHadithId.substringBefore('.').toLongOrNull()
                }
                val chapters = orderedRows(rows).groupBy {
                    it.chapterId
                }.mapNotNull { (chapter, members) ->
                    if (chapter == null) return@mapNotNull null
                    val title =
                        members.firstNotNullOfOrNull { it.chapterName?.takeIf(String::isNotEmpty) }
                            ?: members.firstNotNullOfOrNull {
                                it.bookName?.takeIf(String::isNotEmpty)
                            }
                            ?: return@mapNotNull null
                    val arabic = members.firstNotNullOfOrNull {
                        it.bookName?.takeIf { name ->
                            name.isNotEmpty() &&
                                name != title
                        }
                    }
                    OutlineChapter(
                        chapter,
                        title,
                        arabic,
                        members.size.toDouble(),
                        members.first().providerHadithId
                    )
                }
                OutlineVolume(
                    volumeId = volume,
                    title = volume,
                    hadithCount = rows.size.toDouble(),
                    chapters = chapters,
                    minProviderHadithId = labels.minOrNull()?.toString(),
                    maxProviderHadithId = labels.maxOrNull()?.toString()
                )
            },
        )
    }

    fun isCollectionActive(slug: String): Boolean = recordFor(slug).activeBase != null
}
