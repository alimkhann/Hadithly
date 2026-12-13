package com.hadithly.app

import com.hadithly.app.core.offline.ContentReleaseEdition
import com.hadithly.app.core.offline.DevelopmentContentChunk
import com.hadithly.app.core.offline.DevelopmentContentIndex
import com.hadithly.app.core.offline.DevelopmentContentLocale
import com.hadithly.app.core.offline.DevelopmentPackRecord
import com.hadithly.app.core.offline.OfflineAuthenticity
import com.hadithly.app.core.offline.OfflineBaseDump
import com.hadithly.app.core.offline.OfflineDumpHadith
import com.hadithly.app.core.offline.OfflineDumps
import com.hadithly.app.core.offline.OfflineLicenseRecord
import com.hadithly.app.core.offline.OfflineLicenseTerms
import com.hadithly.app.core.offline.OfflineManifest
import com.hadithly.app.core.offline.PublisherEdition
import java.io.Closeable
import java.net.InetAddress
import java.net.ServerSocket
import java.net.SocketException
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.concurrent.thread
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json

internal class RecentContinueCorpus : Closeable {
    val slug = "recent-synthetic"
    private val origin = "http://127.0.0.1:8745"
    private val url = "https://fixture.invalid"
    private val license = OfflineLicenseRecord(
        slug,
        "Synthetic",
        url,
        OfflineLicenseTerms("verified", "Synthetic", url, true, true, true, 1.0)
    )
    private val objects = mutableMapOf<String, ByteArray>()
    private val version = "od2:" + "a".repeat(64)
    private val locales = listOf("ar", "en")
    private val rows = (1..5).map { number ->
        val editions = locales.associateWith { locale ->
            listOf(
                PublisherEdition(
                    if (locale == "ar") null else "Synthetic passage $number",
                    PublisherEdition.Source(
                        "Synthetic",
                        locale,
                        "v1",
                        slug,
                        "$number",
                        url,
                        url,
                        "b".repeat(64)
                    ),
                    PublisherEdition.Rights(slug, true, true, true, url, url),
                    listOf(PublisherEdition.Grade("fixture", "Synthetic", "Synthetic"))
                )
            )
        }
        OfflineDumpHadith(
            "00000000-0000-4000-8000-00000000000$number",
            "local_dump",
            slug,
            "$number",
            "1",
            arabicText = "نص تجريبي $number",
            collectionName = "Synthetic",
            referenceDisplay = "Fixture $number",
            authenticity = OfflineAuthenticity(
                "unknown",
                null,
                "hadith",
                "Fixture",
                "Fixture",
                url,
                "fixture"
            ),
            sourceEditions = editions
        )
    }

    private fun dump(items: List<OfflineDumpHadith>) = OfflineBaseDump(
        "hadithly-content",
        2.0,
        slug,
        "Synthetic",
        version,
        1.0,
        license,
        items
    )

    private fun register(kind: String, bytes: ByteArray): String {
        val digest = OfflineDumps.sha256Hex(bytes)
        objects["/$kind-$digest.json"] = bytes
        return digest
    }

    val chunks: List<DevelopmentContentChunk>
    val manifest: OfflineManifest

    init {
        val pack = Json.encodeToString(dump(rows))
        val packBytes = pack.encodeToByteArray()
        val packDigest = OfflineDumps.sha256Hex(packBytes)
        chunks = rows.map { row ->
            val chunk = Json.encodeToString(dump(listOf(row))).encodeToByteArray()
            val encoded = Json.encodeToString(row)
            val bytes = encoded.encodeToByteArray()
            DevelopmentContentChunk(
                row.providerHadithId,
                row.canonicalId,
                chunk.size.toDouble(),
                register("chunk", chunk),
                packRecord = DevelopmentPackRecord(
                    pack.substringBefore(encoded).encodeToByteArray().size,
                    bytes.size,
                    OfflineDumps.sha256Hex(bytes)
                )
            )
        }
        val index = Json.encodeToString(chunks).encodeToByteArray()
        val hash = register("index", index)
        manifest = OfflineManifest(
            OfflineDumps.MANIFEST_FORMAT,
            2.0,
            "base",
            slug,
            contentVersion = version,
            byteSize = packBytes.size.toDouble(),
            sha256 = packDigest,
            minAppVersion = "0.1.0",
            generatedAt = 1.0,
            license = license,
            compatiblePacks = emptyList(),
            downloadUrl = "$origin/pack-$packDigest.json",
            index = DevelopmentContentIndex(
                hash,
                index.size.toDouble(),
                5.0,
                "$origin/index-$hash.json"
            ),
            locales = locales.map { DevelopmentContentLocale(it, "v1", 5.0) },
            offlineAccessUntil = System.currentTimeMillis() + 600_000.0,
            editions = locales.map { ContentReleaseEdition(it, it, "v1", "b".repeat(64), 5.0) }
        )
    }

    @Volatile
    var online = true
    val requests = CopyOnWriteArrayList<String>()
    private val server = ServerSocket(8745, 8, InetAddress.getByName("127.0.0.1"))
    private val worker = thread(isDaemon = true) {
        try {
            while (!server.isClosed) {
                server.accept().use { connection ->
                    connection.soTimeout = 3000
                    val reader = connection.getInputStream().bufferedReader()
                    val path = reader.readLine()?.split(" ")?.getOrNull(1) ?: return@use
                    while (!reader.readLine().isNullOrEmpty()) {}
                    requests.add(path)
                    val payload = objects[path]?.takeIf { online }
                    val status = if (payload == null) "503 Offline" else "200 OK"
                    val header = "HTTP/1.1 $status\r\nContent-Length: ${payload?.size ?: 0}\r\n" +
                        "Connection: close\r\n\r\n"
                    val output = connection.getOutputStream()
                    output.write(header.encodeToByteArray())
                    if (payload != null) {
                        output.write(payload)
                    }
                }
            }
        } catch (closed: SocketException) {
            if (!server.isClosed) throw closed
        }
    }

    override fun close() {
        server.close()
        worker.join(5000)
    }
}
