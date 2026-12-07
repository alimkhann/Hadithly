package com.hadithly.app.core.offline

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.coroutines.withContext
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL

class OfflineDownloadException(message: String) : IllegalStateException(message)

interface OfflineDownloadTransport {
    suspend fun downloadToFile(
        url: String,
        tmpFile: File,
        byteSize: Long,
        progress: (Double) -> Unit
    )
}

class HttpOfflineTransport : OfflineDownloadTransport {
    private val packName = Regex("pack-([0-9a-f]{64})\\.json")
    private val contentRange = Regex("bytes ([0-9]+)-([0-9]+)/([0-9]+)", RegexOption.IGNORE_CASE)

    override suspend fun downloadToFile(
        url: String,
        tmpFile: File,
        byteSize: Long,
        progress: (Double) -> Unit
    ) = downloadToFile(url, tmpFile, byteSize, authorization = null, progress)

    internal suspend fun downloadToFile(
        url: String,
        tmpFile: File,
        byteSize: Long,
        authorization: String?,
        progress: (Double) -> Unit
    ) = withContext(Dispatchers.IO) {
        val offset = tmpFile.length()
        if (offset == byteSize) return@withContext
        val target = URL(url)
        val digest = packName.matchEntire(target.path.substringAfterLast('/'))?.groupValues?.get(1)
        val etag = digest?.let { "\"$it\"" }
        val start = if (offset in 1 until byteSize) offset else 0L
        val connection = target.openConnection() as HttpURLConnection
        if (authorization != null) {
            require(etag != null)
            connection.setRequestProperty("Authorization", authorization)
        }
        suspendCancellableCoroutine { transfer ->
            transfer.invokeOnCancellation { connection.disconnect() }
            val result = runCatching {
                if (transfer.isActive) {
                    stream(connection, tmpFile, byteSize, start, etag, {
                        transfer.isActive
                    }, progress)
                }
            }
            connection.disconnect()
            transfer.resumeWith(result)
        }
    }

    private fun stream(
        connection: HttpURLConnection,
        file: File,
        byteSize: Long,
        offset: Long,
        etag: String?,
        isActive: () -> Boolean,
        progress: (Double) -> Unit
    ) {
        connection.connectTimeout = 30_000
        connection.readTimeout = 60_000
        connection.instanceFollowRedirects = etag == null
        if (etag != null || offset > 0) connection.setRequestProperty("Accept-Encoding", "identity")
        if (offset > 0) {
            connection.setRequestProperty("Range", "bytes=$offset-")
            if (etag != null) connection.setRequestProperty("If-Range", etag)
        }
        val status = connection.responseCode
        val encoding = connection.getHeaderField("Content-Encoding")
        val identity = encoding == null || encoding.equals("identity", ignoreCase = true)
        val append = status == HttpURLConnection.HTTP_PARTIAL
        if (status != HttpURLConnection.HTTP_OK && !append) {
            if (status == 416 && offset > 0) file.delete()
            throw OfflineDownloadException("Download failed (HTTP $status).")
        }
        if (append) {
            val range = connection.getHeaderField("Content-Range")?.let(contentRange::matchEntire)
            if (!identity || offset == 0L || range == null ||
                range.groupValues[1].toLongOrNull() != offset ||
                range.groupValues[2].toLongOrNull() != byteSize - 1 ||
                range.groupValues[3].toLongOrNull() != byteSize
            ) {
                file.delete()
                throw OfflineDownloadException("Invalid download range.")
            }
        } else if (!identity && etag != null) {
            throw OfflineDownloadException("Invalid download encoding.")
        }
        val responseTag = connection.getHeaderField("ETag")
        if (append && etag != null && responseTag != null && responseTag != etag) {
            file.delete()
            throw OfflineDownloadException("The download revision changed.")
        }
        var written = if (append) offset else 0L
        val contentLength = connection.getHeaderField("Content-Length")?.toLongOrNull()
        if (identity && contentLength != null && contentLength != byteSize - written) {
            throw OfflineDownloadException("Incorrect download length.")
        }
        if (!isActive()) return
        connection.inputStream.use { input ->
            FileOutputStream(file, append).use { output ->
                val buffer = ByteArray(64 * 1024)
                var reportedPercent = -1
                while (isActive()) {
                    val count = input.read(buffer)
                    if (count < 0) break
                    if (count >
                        byteSize - written
                    ) {
                        throw OfflineDownloadException("Download exceeds the manifest size.")
                    }
                    if (!isActive()) return
                    output.write(buffer, 0, count)
                    written += count
                    val fraction = written.toDouble() / byteSize
                    val percent = (fraction * 100).toInt()
                    if (percent > reportedPercent) {
                        progress(fraction)
                        reportedPercent = percent
                    }
                }
            }
        }
        if (written != byteSize) throw OfflineDownloadException("Incomplete download.")
    }
}
