package com.hadithly.app.features.settings

import android.graphics.BitmapFactory
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Person
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.produceState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.clerk.api.Clerk
import com.hadithly.app.BuildConfig
import com.hadithly.app.core.theme.ChromeType
import com.hadithly.app.core.theme.LocalHadithlyColors
import java.io.IOException
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.OkHttpClient
import okhttp3.Request

@Composable
internal fun ProfileBadge(modifier: Modifier = Modifier) {
    val user by Clerk.userFlow.collectAsStateWithLifecycle()
    val colors = LocalHadithlyColors.current
    val url = user?.takeIf { !BuildConfig.AUTOMATION && it.hasImage == true }?.imageUrl
    val initial = sequenceOf(user?.firstName, user?.lastName, user?.username)
        .firstOrNull { !it.isNullOrBlank() }?.trim()?.firstOrNull()?.uppercase()
    Box(
        modifier.clip(CircleShape).background(colors.surfaceElevated).clearAndSetSemantics {},
        contentAlignment = Alignment.Center
    ) {
        key(user?.id, url) {
            val photo by produceState<ImageBitmap?>(null) {
                if (url != null) value = withContext(Dispatchers.IO) { profilePhoto(url) }
            }
            val image = photo
            when {
                image != null -> Image(
                    image,
                    null,
                    Modifier.matchParentSize(),
                    contentScale = ContentScale.Crop
                )
                initial != null -> Text(
                    initial,
                    style = ChromeType.section,
                    color = colors.textPrimary
                )
                else -> Icon(
                    Icons.Filled.Person,
                    null,
                    Modifier.size(22.dp),
                    tint = colors.textPrimary
                )
            }
        }
    }
}

private val portraitClient by lazy {
    OkHttpClient.Builder().followRedirects(false).callTimeout(4, TimeUnit.SECONDS).build()
}

private fun profilePhoto(source: String): ImageBitmap? {
    val url = source.toHttpUrlOrNull() ?: return null
    if (!url.isHttps || url.host !in setOf("img.clerk.com", "images.clerk.dev")) return null
    val request = Request.Builder().url(url).build()
    return try {
        portraitClient.newCall(request).execute().use { response ->
            if (!response.isSuccessful) return null
            val body = response.body.source()
            if (body.request(2_097_153L)) return null
            val bytes = body.readByteArray()
            val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
            val side = maxOf(options.outWidth, options.outHeight)
            if (side !in 1..8192) return null
            options.inJustDecodeBounds = false
            options.inSampleSize = 1
            while (side / options.inSampleSize > 320) options.inSampleSize *= 2
            BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)?.asImageBitmap()
        }
    } catch (_: IOException) {
        null
    }
}
