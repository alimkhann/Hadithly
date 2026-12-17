package com.hadithly.app.features.today

import android.graphics.BitmapFactory
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Person
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.produceState
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.clerk.api.Clerk
import com.clerk.api.session.Session
import com.hadithly.app.R
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.wadiGlass
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.OkHttpClient
import okhttp3.Request

private const val MAX_AVATAR_BYTES = 512L * 1024
private const val MAX_AVATAR_EDGE = 4_096
private val AvatarHosts = setOf("img.clerk.com", "images.clerk.dev")
private val avatarClient by lazy {
    OkHttpClient.Builder().followRedirects(false).followSslRedirects(false)
        .callTimeout(5, TimeUnit.SECONDS).build()
}

@Composable
internal fun TodaySettingsButton(onClick: () -> Unit) {
    val session by Clerk.sessionFlow.collectAsStateWithLifecycle()
    val user = session?.takeIf { it.status == Session.SessionStatus.ACTIVE }?.user
    val imageUrl = user?.imageUrl
    val colors = LocalHadithlyColors.current
    val label = stringResource(R.string.app_settings)
    key(user?.id, imageUrl) {
        val avatar by produceState<ImageBitmap?>(null, imageUrl) {
            value = imageUrl?.let { withContext(Dispatchers.IO) { loadAvatar(it) } }
        }
        IconButton(
            onClick = onClick,
            modifier = Modifier.size(48.dp).wadiGlass(CircleShape, strength = .74f)
                .testTag("today.settings")
        ) {
            val photo = avatar
            if (photo == null) {
                Icon(
                    Icons.Filled.Person,
                    label,
                    tint = colors.textPrimary,
                    modifier = Modifier.size(24.dp)
                )
            } else {
                Image(
                    photo,
                    label,
                    modifier = Modifier.size(36.dp).clip(CircleShape),
                    contentScale = ContentScale.Crop
                )
            }
        }
    }
}

private fun loadAvatar(raw: String): ImageBitmap? {
    val url = raw.toHttpUrlOrNull()
        ?.takeIf {
            it.isHttps && it.host in AvatarHosts && it.username.isEmpty() &&
                it.password.isEmpty()
        }
        ?: return null
    return runCatching {
        avatarClient.newCall(Request.Builder().url(url).build()).execute().use { response ->
            if (!response.isSuccessful) return null
            val body = response.body
            if (body.contentLength() > MAX_AVATAR_BYTES ||
                body.contentType()?.type != "image"
            ) {
                return null
            }
            val source = body.source()
            if (source.request(MAX_AVATAR_BYTES + 1)) return null
            val data = source.readByteArray()
            val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(data, 0, data.size, options)
            if (options.outWidth !in 1..MAX_AVATAR_EDGE ||
                options.outHeight !in 1..MAX_AVATAR_EDGE
            ) {
                return null
            }
            options.inJustDecodeBounds = false
            options.inSampleSize = (maxOf(options.outWidth, options.outHeight) / 144)
                .coerceAtLeast(1).let(Integer::highestOneBit)
            BitmapFactory.decodeByteArray(data, 0, data.size, options)?.asImageBitmap()
        }
    }.getOrNull()
}
