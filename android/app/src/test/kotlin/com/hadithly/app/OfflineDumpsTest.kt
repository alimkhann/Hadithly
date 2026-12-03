package com.hadithly.app

import com.hadithly.app.core.offline.InstalledContentAccess
import com.hadithly.app.core.offline.OfflineBaseDump
import com.hadithly.app.core.offline.OfflineCollectionRecord
import com.hadithly.app.core.offline.OfflineDownloadRecord
import com.hadithly.app.core.offline.OfflineDumpException
import com.hadithly.app.core.offline.OfflineDumps
import com.hadithly.app.core.offline.OfflineEnqueueResult
import com.hadithly.app.core.offline.OfflineManifest
import com.hadithly.app.core.offline.OfflineModels
import com.hadithly.app.core.offline.OfflineRegistry
import com.hadithly.app.core.offline.OfflineStore
import com.hadithly.app.core.offline.OfflineTranslationPack
import com.hadithly.app.core.offline.ProtectedContentOrigin
import com.hadithly.app.core.offline.PublishedContentCatalog
import com.hadithly.app.core.offline.PublishedContentCollection
import com.hadithly.app.core.offline.PublishedContentProvider
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Test

/**
 * O1 gate: native manifest/dump decoders plus fixture validation.
 * Mirrors `backend/convex/offlineDumps.test.ts` and iOS `OfflineDumpsTests`.
 * O2 owns download UI; this proves corrupt, incompatible, and unlicensed
 * fixtures fail before anything activates.
 */
class OfflineDumpsTest {

    private val json = Json { ignoreUnknownKeys = true }

    private fun license(verified: Boolean = true): String {
        val terms = if (verified) {
            """"terms":{"kind":"verified","licenseName":"Sunnah.now early-access data grant","licenseUrl":"https://github.com/sunnah-now/database","permitsDisplay":true,"permitsRedistribution":false,"permitsOfflineDistribution":true,"verifiedAt":1700000000000}"""
        } else {
            """"terms":{"kind":"unverified"}"""
        }
        return """{"sourceKey":"sunnah_now","sourceName":"Sunnah.now","sourceUrl":"https://sunnah.now",$terms}"""
    }

    private val hadith7 = """
        {"canonicalId":"sunnah_now:bukhari:7","provider":"sunnah_now","collectionSlug":"bukhari",
        "providerHadithId":"7","volumeId":"2","chapterId":"42","arabicText":"نص الحديث",
        "englishText":"Hadith text","narrator":"Narrated Aisha",
        "referenceDisplay":"Sahih al-Bukhari · Hadith 7","collectionName":"Sahih al-Bukhari",
        "chapterName":"Chapter of faith",
        "authenticity":{"kind":"collection_scope","normalizedGrade":"sahih","claimScope":"collection",
        "sourceLabel":"Documented Sahih collection","sourceName":"Sunnah.now",
        "sourceUrl":"https://sunnah.now","verificationMethod":"manual_collection_mapping"}}
    """.trimIndent()

    private val hadith2 = """
        {"canonicalId":"sunnah_now:bukhari:2","provider":"sunnah_now","collectionSlug":"bukhari",
        "providerHadithId":"2","volumeId":"2","chapterId":"42","arabicText":"ثان",
        "referenceDisplay":"Sahih al-Bukhari · Hadith 2","collectionName":"Sahih al-Bukhari",
        "authenticity":{"kind":"unverified","claimScope":"none","sourceLabel":"Authenticity not verified",
        "sourceName":"Sunnah.now","sourceUrl":"https://sunnah.now","verificationMethod":"unavailable"}}
    """.trimIndent()

    private val baseVersion = "od1:${"a".repeat(64)}"
    private val baseDumpJson = """
        {"format":"hadithly-base-dump","schemaVersion":1,"collectionSlug":"bukhari",
        "collectionName":"Sahih al-Bukhari","contentVersion":"$baseVersion",
        "generatedAt":1700000000000,"license":${license()},"hadiths":[$hadith2,$hadith7]}
    """.trimIndent()

    private fun manifestJson(sha: String, byteSize: Int, verified: Boolean = true): String {
        return """
        {"format":"hadithly-offline-manifest","schemaVersion":1,"kind":"base","collectionSlug":"bukhari",
        "contentVersion":"$baseVersion","byteSize":$byteSize,"sha256":"$sha",
        "minAppVersion":"0.1.0","generatedAt":1700000000000,"license":${license(verified)},"compatiblePacks":[]}
        """.trimIndent()
    }

    private fun expectCode(code: String, block: () -> Unit) {
        try {
            block()
        } catch (error: OfflineDumpException) {
            assertEquals(code, error.code)
            return
        }
        fail("expected OfflineDumpException $code")
    }

    @Test
    fun `published grant binds the index pack and deadline`() {
        val hash = "a".repeat(64)
        val origin = "https://content.example.test"
        val redistributableLicense = license().replace(
            "\"permitsRedistribution\":false",
            "\"permitsRedistribution\":true"
        )
        val manifestJson = """
            {"format":"hadithly-offline-manifest","schemaVersion":2,"kind":"base","collectionSlug":"curated-fixture",
            "contentVersion":"od2:$hash","byteSize":500,"sha256":"$hash","minAppVersion":"0.1.0",
            "generatedAt":1700000000000,"offlineAccessUntil":1800000000000,"license":$redistributableLicense,"compatiblePacks":[],
            "downloadUrl":"$origin/pack-$hash.json",
            "index":{"byteSize":200,"sha256":"$hash","count":1,"downloadUrl":"$origin/index-$hash.json"},
            "editions":[{"locale":"ar","edition":"fixture-ar","version":"v1","snapshotSHA256":"$hash","count":1}],
            "locales":[{"locale":"ar","version":"v1","count":1}]}
        """.trimIndent()
        val manifest = json.decodeFromString<OfflineManifest>(manifestJson)
        OfflineDumps.validateManifest(manifest)
        val access = InstalledContentAccess(hash, hash, 1_800_000_000_000.0)
        assertTrue(access.matches(manifest))
        assertFalse(access.copy(indexSHA256 = "b".repeat(64)).matches(manifest))
        assertTrue(manifest.isWithinOfflineAccessWindow(1_799_999_999_000))
        assertFalse(manifest.isWithinOfflineAccessWindow(1_800_000_000_000))
        val inconsistent = manifest.copy(
            editions = manifest.editions!!.map {
                it.copy(version = "v2")
            }
        )
        expectCode("bad_reference") { OfflineDumps.validateManifest(inconsistent) }
        val slug = manifest.collectionSlug
        val control = "https://test.eu-west-1.convex.cloud"
        val saved = "https://test.eu-west-1.convex.site/content/v2/saved" +
            "?collectionSlug=$slug&contentVersion=od2%3A$hash"
        val protected = manifest.copy(
            restrictedToAccount = true,
            protectedAccountSubject = "owner"
        )
        val restored = json.decodeFromString<OfflineManifest>(
            json.encodeToString(OfflineManifest.serializer(), protected)
        )
        OfflineDumps.validateManifest(restored)
        assertTrue(
            ProtectedContentOrigin.permitsSaved(saved, control, slug, manifest.contentVersion)
        )
        assertFalse(
            ProtectedContentOrigin.permitsSaved(
                "$saved&extra=1",
                control,
                slug,
                manifest.contentVersion
            )
        )
        assertFalse(
            ProtectedContentOrigin.permitsSaved(
                saved.replace("test.", "other."),
                control,
                slug,
                manifest.contentVersion
            )
        )
        assertFalse(ProtectedContentOrigin.permitsObject("$origin/pack-$hash.json", "pack", hash))
        assertTrue(
            ProtectedContentOrigin.permitsObject(
                "https://content-dev.hadithly.app/pack-$hash.json",
                "pack",
                hash
            )
        )
        val root = kotlin.io.path.createTempDirectory().toFile()
        try {
            var subject: String? = "owner"
            val item = PublishedContentCollection(
                slug,
                "Protected",
                manifest.contentVersion,
                1.0,
                500.0,
                4_000_000_000_000.0,
                emptyList(),
                protectedAccountSubject = "owner"
            )
            val store = OfflineStore(
                root,
                publishedContentProvider = PublishedContentProvider(
                    catalog = { PublishedContentCatalog(listOf(item), null) },
                    manifest = {
                        null
                    },
                    installedAccess = { _, _ -> emptyFlow() },
                    accountSubject = { subject }
                )
            )
            runBlocking { store.refreshContentCatalog() }
            assertTrue(store.allowsPublishedAccount(restored))
            assertEquals(listOf(slug to "Protected"), store.curatedCollections())
            val priorRevision = store.revision.value
            subject = "other"
            store.publishedAccountChanged()
            assertFalse(store.allowsPublishedAccount(restored))
            assertTrue(store.revision.value > priorRevision)
            assertTrue(store.curatedCollections().isEmpty())
            runBlocking { store.refreshContentCatalog() }
            assertTrue(store.curatedCollections().isEmpty())
            subject = null
            assertFalse(store.allowsPublishedAccount(restored))
        } finally {
            root.deleteRecursively()
        }
    }

    @Test
    fun `new account catalog loads while the previous account request is in flight`() =
        runBlocking {
            val root = kotlin.io.path.createTempDirectory().toFile()
            try {
                var subject = "first-owner"
                val started = CompletableDeferred<Unit>()
                val finishFirst = CompletableDeferred<Unit>()
                val store = OfflineStore(
                    root,
                    publishedContentProvider = PublishedContentProvider(
                        catalog = {
                            val owner = subject
                            if (owner == "first-owner") {
                                started.complete(Unit)
                                finishFirst.await()
                            }
                            val item = PublishedContentCollection(
                                owner,
                                owner,
                                "od2:" + "a".repeat(64),
                                1.0,
                                500.0,
                                4_000_000_000_000.0,
                                emptyList(),
                                protectedAccountSubject = owner
                            )
                            PublishedContentCatalog(listOf(item), null)
                        },
                        manifest = {
                            null
                        },
                        installedAccess = { _, _ -> emptyFlow() },
                        accountSubject = { subject }
                    )
                )
                val previous = async { store.refreshContentCatalog() }
                try {
                    started.await()
                    subject = "second-owner"
                    store.publishedAccountChanged()
                    store.refreshContentCatalog()
                    assertEquals(listOf(subject to subject), store.curatedCollections())
                } finally {
                    finishFirst.complete(Unit)
                    previous.await()
                }
                assertEquals(listOf(subject to subject), store.curatedCollections())
            } finally {
                root.deleteRecursively()
            }
        }

    @Test
    fun `signed out account cannot restart a protected download on disk`() {
        val root = java.nio.file.Files.createTempDirectory("protected-download-owner").toFile()
        try {
            val slug = "protected-fixture"
            val version = "od2:" + "a".repeat(64)
            val download = OfflineDownloadRecord(
                kind = "base",
                contentVersion = version,
                state = "paused",
                updatedAt = 1.0,
                protectedAccountSubject = "owner"
            )
            val registry = OfflineRegistry(
                collections = mapOf(
                    slug to OfflineCollectionRecord(download = download)
                )
            )
            val registryFile = root.resolve("registry.json")
            registryFile.writeText(json.encodeToString(OfflineRegistry.serializer(), registry))
            val store = OfflineStore(root, appVersion = "0.1.0")
            store.retry(slug)
            assertEquals(
                OfflineEnqueueResult.Blocked(
                    "No offline file is published for this collection yet."
                ),
                store.enqueue(slug, "base", null)
            )
            assertEquals(
                download,
                json.decodeFromString<OfflineRegistry>(
                    registryFile.readText()
                ).collections[slug]?.download
            )
        } finally {
            root.deleteRecursively()
        }
    }

    @Test
    fun `decodes golden base dump`() {
        val dump = json.decodeFromString<OfflineBaseDump>(baseDumpJson)
        OfflineDumps.validateBaseDump(dump)
        assertEquals(2, dump.hadiths.size)
        assertEquals("sunnah_now:bukhari:2", dump.hadiths[0].canonicalId)
        assertEquals("7", dump.hadiths[1].providerHadithId)
        assertTrue(dump.license.permitsOfflineUse)
    }

    @Test
    fun `accepts matching bytes and hash`() {
        val bytes = baseDumpJson.toByteArray(Charsets.UTF_8)
        val manifest = json.decodeFromString<OfflineManifest>(
            manifestJson(OfflineDumps.sha256Hex(bytes), bytes.size),
        )
        OfflineDumps.assertValidForBytes(manifest, bytes)
    }

    @Test
    fun `rejects corrupt bytes`() {
        val bytes = baseDumpJson.toByteArray(Charsets.UTF_8)
        val manifest = json.decodeFromString<OfflineManifest>(
            manifestJson(OfflineDumps.sha256Hex(bytes), bytes.size),
        )
        val corrupt = bytes.copyOf().also { it[it.size - 10] = (it[it.size - 10].toInt() xor 0xFF).toByte() }
        expectCode("checksum_mismatch") { OfflineDumps.assertValidForBytes(manifest, corrupt) }
        expectCode("checksum_mismatch") { OfflineDumps.assertValidForBytes(manifest, bytes.copyOfRange(0, 64)) }
    }

    @Test
    fun `rejects unsupported schema`() {
        val payload = manifestJson("0".repeat(64), 1).replace("\"schemaVersion\":1", "\"schemaVersion\":2")
        val manifest = json.decodeFromString<OfflineManifest>(payload)
        expectCode("unsupported_schema") {
            OfflineDumps.assertValidForBytes(manifest, ByteArray(1))
        }
    }

    @Test
    fun `rejects unlicensed manifest`() {
        val bytes = "x".toByteArray(Charsets.UTF_8)
        val manifest = json.decodeFromString<OfflineManifest>(manifestJson("0".repeat(64), 1, verified = false))
        expectCode("missing_license") { OfflineDumps.assertValidForBytes(manifest, bytes) }
    }

    @Test
    fun `rejects drifted canonical id`() {
        val drifted = baseDumpJson.replace(
            "\"canonicalId\":\"sunnah_now:bukhari:7\"",
            "\"canonicalId\":\"sunnah_now:bukhari:8\"",
        )
        val dump = json.decodeFromString<OfflineBaseDump>(drifted)
        expectCode("bad_reference") { OfflineDumps.validateBaseDump(dump) }
    }

    @Test
    fun `rejects incompatible pack`() {
        val packVersion = "od1:${"b".repeat(64)}"
        val packJson = """
            {"format":"hadithly-translation-pack","schemaVersion":1,"collectionSlug":"bukhari",
            "language":"ur","baseContentVersion":"$baseVersion",
            "contentVersion":"$packVersion","generatedAt":1700000000000,
            "license":${license()},
            "entries":[{"canonicalId":"sunnah_now:bukhari:7","language":"ur","content":"ترجمہ",
            "source":"official","sourceLabel":"Official"}]}
        """.trimIndent()
        val pack = json.decodeFromString<OfflineTranslationPack>(packJson)
        OfflineDumps.validatePack(pack)
        assertEquals(1, pack.entries.size)

        val manifestJson = """
            {"format":"hadithly-offline-manifest","schemaVersion":1,"kind":"pack",
            "collectionSlug":"bukhari","locale":"ur",
            "contentVersion":"$packVersion",
            "baseContentVersion":"$baseVersion",
            "byteSize":1,"sha256":"${OfflineDumps.sha256Hex("x".toByteArray(Charsets.UTF_8))}","minAppVersion":"0.1.0",
            "generatedAt":1700000000000,"license":${license()},"compatiblePacks":[]}
        """.trimIndent()
        val manifest = json.decodeFromString<OfflineManifest>(manifestJson)
        val probe = "x".toByteArray(Charsets.UTF_8)
        expectCode("incompatible_pack") {
            OfflineDumps.assertValidForBytes(
                manifest,
                probe,
                expectedBaseContentVersion = "od1:${"9".repeat(64)}",
            )
        }
    }

    @Test
    fun `accepts provider id zero`() {
        // Sunnah.now serves real collection content (e.g. Muslim's
        // Muqaddimah) under id "0"; the dump must carry it, ordered first.
        val zero = baseDumpJson
            .replace("\"sunnah_now:bukhari:7\"", "\"sunnah_now:bukhari:0\"")
            .replace("\"providerHadithId\":\"7\"", "\"providerHadithId\":\"0\"")
        val dump = json.decodeFromString<OfflineBaseDump>(zero)
        OfflineDumps.validateBaseDump(dump)
        assertEquals("0", dump.hadiths.first { it.providerHadithId == "0" }.providerHadithId)
        assertTrue(OfflineModels.compareProviderHadithIds("0", "1") < 0)
        assertTrue(OfflineModels.compareProviderHadithIds("1", "0") > 0)
    }

    @Test
    fun `rejects duplicate pack entries`() {
        val dup = """
            {"format":"hadithly-translation-pack","schemaVersion":1,"collectionSlug":"bukhari",
            "language":"ur","baseContentVersion":"$baseVersion",
            "contentVersion":"od1:${"b".repeat(64)}","generatedAt":1700000000000,
            "license":${license()},
            "entries":[{"canonicalId":"sunnah_now:bukhari:7","language":"ur","content":"one",
            "source":"official","sourceLabel":"Official"},
            {"canonicalId":"sunnah_now:bukhari:7","language":"ur","content":"two",
            "source":"official","sourceLabel":"Official"}]}
        """.trimIndent()
        val pack = json.decodeFromString<OfflineTranslationPack>(dup)
        expectCode("duplicate_provider_id") { OfflineDumps.validatePack(pack) }
    }
}
