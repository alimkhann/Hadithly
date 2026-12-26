package com.hadithly.app.features.library

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.util.LruCache
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import com.hadithly.app.R
import com.hadithly.app.core.data.Collections
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.SampledArtwork
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

internal const val LIBRARY_COVER_ASPECT = 0.66f
internal const val LIBRARY_BOARD_ASPECT = 720f / 1024f

internal object CatalogBookArtwork {
    data class Entry(val key: String, val generated: Boolean, val cloth: Int) {
        val coverPath get() = if (generated) "covers/$key.png" else null
        val texturePath get() = if (generated) "textures/$key.jpg" else null
    }

    @Volatile private var entries: Map<String, Entry>? = null

    internal fun parse(json: String): Map<String, Entry> {
        val root = Json.parseToJsonElement(json).jsonObject
        if (root["schemaVersion"]?.jsonPrimitive?.intOrNull != 1) return emptyMap()
        return buildMap {
            for ((section, generated) in listOf("existing" to false, "generated" to true)) {
                val rows = root[section]?.jsonArray ?: continue
                for (record in rows) {
                    val row = record.jsonObject
                    val key = row["key"]?.jsonPrimitive?.contentOrNull ?: continue
                    if (!key.matches(Regex("[a-z0-9-]+"))) continue
                    val cloth = row["clothHex"]?.jsonPrimitive?.contentOrNull
                        ?.takeIf { it.matches(Regex("#?[0-9A-Fa-f]{6}")) }
                        ?.removePrefix("#")?.toInt(16)?.or(0xff000000.toInt()) ?: 0
                    val entry = Entry(key, generated, cloth)
                    putIfAbsent(key, entry)
                    val aliases = row["aliases"]?.jsonArray ?: continue
                    for (alias in aliases) {
                        alias.jsonPrimitive.contentOrNull?.takeIf {
                            it.isNotBlank()
                        }?.let { putIfAbsent(it, entry) }
                    }
                }
            }
        }
    }

    fun entry(context: Context, slug: String): Entry? {
        val catalog = entries ?: synchronized(this) {
            entries ?: runCatching {
                context.assets.open("catalog.json").bufferedReader().use { parse(it.readText()) }
            }.getOrDefault(emptyMap()).also { entries = it }
        }
        return catalog[slug] ?: catalog[libraryWorkIdentity(slug)]
    }

    fun position(context: Context, slug: String): Int =
        libraryCoverPosition(entry(context, slug)?.key ?: slug)

    fun cloth(context: Context, slug: String): Int {
        val entry = entry(context, slug)
        if (entry?.generated == true) return entry.cloth
        return listOf(
            0xff29292a,
            0xffb9b9b6,
            0xff1b3059,
            0xff611821,
            0xff1b3a29,
            0xff492a39,
            0xff533425
        )
            .getOrNull(position(context, slug) - 1)?.toInt() ?: 0
    }
}

private val authoredCoverCache = object : LruCache<String, ImageBitmap>(20 * 1024 * 1024) {
    override fun sizeOf(key: String, value: ImageBitmap) = value.width * value.height * 4
}

private val thumbnailCoverCache = object : LruCache<String, ImageBitmap>(12 * 1024 * 1024) {
    override fun sizeOf(key: String, value: ImageBitmap) = value.width * value.height * 4
}

@Composable
fun CollectionCover(
    slug: String,
    modifier: Modifier = Modifier,
    contentScale: ContentScale = ContentScale.Fit,
    boardOnly: Boolean = false,
    thumbnail: Boolean = false
) {
    val context = LocalContext.current.applicationContext
    val entry = remember(context, slug) { CatalogBookArtwork.entry(context, slug) }
    val path = entry?.coverPath
    val resource = collectionCoverResource(CatalogBookArtwork.position(context, slug))
    val sample = if (thumbnail && !boardOnly) 4 else 1
    if (path == null && (!boardOnly || resource == null)) {
        CollectionCover(CatalogBookArtwork.position(context, slug), modifier, contentScale, sample)
        return
    }
    val artworkKey = "${path ?: resource}|$boardOnly|$sample"
    val cache = if (sample > 1) thumbnailCoverCache else authoredCoverCache
    key(artworkKey) {
        val current by produceState(cache.get(artworkKey), context, artworkKey) {
            value = cache.get(artworkKey) ?: withContext(Dispatchers.IO) {
                runCatching {
                    val options = BitmapFactory.Options().apply { inSampleSize = sample }
                    val bitmap = if (path !=
                        null
                    ) {
                        context.assets.open(path).use {
                            BitmapFactory.decodeStream(it, null, options)
                        }
                    } else {
                        BitmapFactory.decodeResource(
                            context.resources,
                            checkNotNull(resource),
                            options
                        )
                    }
                    bitmap?.let {
                        // The last 56 rows of every 720×1080 jacket contain the ribbon, not the board.
                        if (boardOnly) {
                            Bitmap.createBitmap(
                                it,
                                0,
                                0,
                                it.width,
                                kotlin.math.ceil(
                                    it.height * 1024.0 / 1080
                                ).toInt().coerceAtMost(it.height)
                            ).asImageBitmap()
                        } else {
                            it.asImageBitmap()
                        }
                    }
                }.getOrNull()?.also { cache.put(artworkKey, it) }
            }
        }
        Box(modifier) {
            current?.let { Image(it, null, Modifier.fillMaxSize(), contentScale = contentScale) }
                ?: NeutralBookCover()
        }
    }
}

@Composable
fun CollectionCover(
    position: Int,
    modifier: Modifier = Modifier,
    contentScale: ContentScale = ContentScale.Fit,
    sample: Int = 1
) {
    val resource = collectionCoverResource(position)
    Box(modifier) {
        if (resource != null) {
            SampledArtwork(resource, Modifier.fillMaxSize(), contentScale, sample = sample)
        } else {
            NeutralBookCover()
        }
    }
}

@Composable
private fun NeutralBookCover() = Box(
    Modifier.fillMaxSize().background(
        LocalHadithlyColors.current.surfaceElevated,
        RoundedCornerShape(5.dp)
    )
)

internal fun libraryCoverPosition(slug: String): Int =
    Collections.all.indexOfFirst { it.first == libraryWorkIdentity(slug) } + 1

internal fun collectionCoverResource(position: Int) = when (position) {
    1 -> R.drawable.cover_bukhari
    2 -> R.drawable.cover_muslim
    3 -> R.drawable.cover_sunan_nasai
    4 -> R.drawable.cover_abu_dawood
    5 -> R.drawable.cover_tirmidhi
    6 -> R.drawable.cover_ibn_majah
    7 -> R.drawable.cover_mishkat
    else -> null
}
