package com.hadithly.app

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.os.Build
import java.io.File
import java.io.IOException
import java.nio.ByteBuffer

private const val MAX_PHOTO_SIDE = 2048
private const val MAX_PHOTO_BYTES = 20 * 1024 * 1024
internal const val ATTACHMENT_LIFETIME = 10 * 60 * 1000L

internal fun feedbackSampleSize(width: Int, height: Int): Int {
    require(width > 0 && height > 0 && width.toLong() * height <= 100_000_000)
    var sample = 1
    while (maxOf(width, height) > MAX_PHOTO_SIDE * sample) sample *= 2
    return sample
}

private fun feedbackFile(context: Context, suffix: String): File = File.createTempFile(
    "report-",
    suffix,
    File(context.cacheDir, "feedback").apply { mkdirs() }
)

// Re-encode every photo, including a window capture, stripping source metadata.
internal fun encodeFeedbackPhoto(context: Context, bitmap: Bitmap): FeedbackMedia? {
    var file: File? = null
    return try {
        val sample = feedbackSampleSize(bitmap.width, bitmap.height)
        val scaled = if (sample >
            1
        ) {
            Bitmap.createScaledBitmap(
                bitmap,
                bitmap.width / sample,
                bitmap.height / sample,
                true
            )
        } else {
            bitmap
        }
        try {
            val image = feedbackFile(context, ".jpg").also { file = it }
            for (quality in listOf(90, 75, 60, 40)) {
                val encoded = image.outputStream().use {
                    scaled.compress(Bitmap.CompressFormat.JPEG, quality, it)
                }
                if (encoded && image.length() in 1..FEEDBACK_IMAGE_LIMIT) {
                    val previewScale = maxOf(1, maxOf(scaled.width, scaled.height) / 480)
                    val preview = Bitmap.createScaledBitmap(
                        scaled,
                        maxOf(
                            1,
                            scaled.width / previewScale
                        ),
                        maxOf(1, scaled.height / previewScale),
                        true
                    )
                    // Never retain the source bitmap past the call.
                    val retained = if (preview ===
                        scaled
                    ) {
                        preview.copy(Bitmap.Config.ARGB_8888, false)
                    } else {
                        preview
                    }
                    return FeedbackMedia(
                        image,
                        FeedbackKind.Image,
                        "image/jpeg",
                        image.length(),
                        retained
                    ).also {
                        file =
                            null
                    }
                }
            }
            null
        } finally {
            if (scaled !== bitmap) scaled.recycle()
        }
    } catch (
        _: IOException
    ) {
        null
    } catch (_: IllegalArgumentException) {
        null
    } finally {
        file?.delete()
    }
}

private fun decodeFeedbackPhoto(context: Context, uri: Uri): Bitmap? {
    if (uri.scheme != "content") return null
    return try {
        val descriptor = context.contentResolver.openAssetFileDescriptor(uri, "r") ?: return null
        val bytes = descriptor.use {
            val length = it.length
            if (length == 0L || length > MAX_PHOTO_BYTES) return null
            val buffer = ByteBuffer.allocate(if (length > 0) length.toInt() else MAX_PHOTO_BYTES)
            it.createInputStream().use { input ->
                while (buffer.hasRemaining()) {
                    val read = input.read(buffer.array(), buffer.position(), buffer.remaining())
                    if (read <= 0) break
                    buffer.position(buffer.position() + read)
                }
                if (input.read() != -1) return null
            }
            buffer.flip()
            buffer
        }
        if (Build.VERSION.SDK_INT >= 28) {
            ImageDecoder.decodeBitmap(ImageDecoder.createSource(bytes)) { decoder, info, _ ->
                decoder.allocator = ImageDecoder.ALLOCATOR_SOFTWARE
                decoder.setTargetSampleSize(feedbackSampleSize(info.size.width, info.size.height))
            }
        } else {
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(bytes.array(), 0, bytes.limit(), bounds)
            val options = BitmapFactory.Options().apply {
                inSampleSize =
                    feedbackSampleSize(bounds.outWidth, bounds.outHeight)
            }
            BitmapFactory.decodeByteArray(bytes.array(), 0, bytes.limit(), options)
        }
    } catch (
        _: IOException
    ) {
        null
    } catch (_: SecurityException) {
        null
    } catch (_: IllegalArgumentException) {
        null
    }
}

internal fun videoContainerMime(header: ByteArray): String? {
    if (header.size < 12 || String(header, 4, 4, Charsets.US_ASCII) != "ftyp") return null
    return when (String(header, 8, 4, Charsets.US_ASCII)) {
        "qt  " -> "video/quicktime"
        "isom",
        "iso2",
        "iso3",
        "iso4",
        "iso5",
        "iso6",
        "mp41",
        "mp42",
        "avc1",
        "M4V ",
        "MSNV",
        "dash" -> "video/mp4"
        else -> null
    }
}

internal fun importFeedbackMedia(context: Context, uri: Uri, kind: FeedbackKind): FeedbackMedia? {
    if (uri.scheme != "content") return null
    if (kind == FeedbackKind.Image) {
        val bitmap = decodeFeedbackPhoto(context, uri) ?: return null
        return try {
            encodeFeedbackPhoto(context, bitmap)
        } finally {
            bitmap.recycle()
        }
    }
    var temp: File? = null
    return try {
        val resolver = context.contentResolver
        if (resolver.getType(uri) !in listOf("video/mp4", "video/quicktime")) return null
        val file = feedbackFile(context, ".video").also { temp = it }
        val input = resolver.openInputStream(uri) ?: return null
        var total = 0L
        input.use { source ->
            file.outputStream().use { target ->
                val buffer = ByteArray(64 * 1024)
                while (true) {
                    val count = source.read(buffer)
                    if (count < 0) break
                    if (count == 0) continue
                    total += count
                    if (total > FEEDBACK_VIDEO_LIMIT) return null
                    target.write(buffer, 0, count)
                }
            }
        }
        if (total <= 0) return null
        val header = ByteArray(12)
        file.inputStream().use { input ->
            var offset = 0
            while (offset < header.size) {
                val read = input.read(header, offset, header.size - offset)
                if (read <= 0) return null
                offset += read
            }
        }
        val mime = videoContainerMime(header) ?: return null
        val retriever = MediaMetadataRetriever()
        try {
            retriever.setDataSource(file.absolutePath)
            val duration =
                retriever.extractMetadata(
                    MediaMetadataRetriever.METADATA_KEY_DURATION
                )?.toLongOrNull()
                    ?: return null
            if (duration !in 1..FEEDBACK_VIDEO_DURATION_MS ||
                retriever.extractMetadata(MediaMetadataRetriever.METADATA_KEY_HAS_VIDEO) != "yes"
            ) {
                return null
            }
            // No full-frame decoding of untrusted 4K/video sources; the sheet uses a video tile.
            return FeedbackMedia(file, FeedbackKind.Video, mime, total).also { temp = null }
        } finally {
            retriever.release()
        }
    } catch (
        _: IOException
    ) {
        null
    } catch (
        _: SecurityException
    ) {
        null
    } catch (_: RuntimeException) {
        null
    } finally {
        temp?.delete()
    }
}
