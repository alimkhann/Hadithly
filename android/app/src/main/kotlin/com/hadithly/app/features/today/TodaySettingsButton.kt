package com.hadithly.app.features.today

import android.graphics.BitmapFactory
import android.view.HapticFeedbackConstants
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
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import com.clerk.api.Clerk
import com.clerk.api.session.Session
import com.hadithly.app.R
import com.hadithly.app.core.settings.performAppHapticFeedback
import com.hadithly.app.core.theme.LocalHadithlyColors
import com.hadithly.app.core.theme.wadiGlass
import com.hadithly.app.features.reader.ReaderEntryOrigin
import com.hadithly.app.features.reader.rememberReaderCardOrigin
import com.hadithly.app.features.settings.ProfileAvatarContent
import com.hadithly.app.features.settings.ProfileAvatarStyle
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
internal fun TodaySettingsButton(
    onClick: () -> Unit,
    onOrigin: ((ReaderEntryOrigin?) -> Unit)? = null,
    onReturnOrigin: ((ReaderEntryOrigin?) -> Unit)? = null
) {
    val hapticView = LocalView.current
    val avatarOrigin = rememberReaderCardOrigin(24.dp)
    val session by Clerk.sessionFlow.collectAsStateWithLifecycle()
    val user = session?.takeIf { it.status == Session.SessionStatus.ACTIVE }?.user
    val owner = com.hadithly.app.core.session.currentLibrarySession()
    val verified = user?.takeIf { owner?.subject == it.id && owner?.id == session?.id }
    val label = stringResource(R.string.settings_profile)
    IconButton(
        onClick = {
            hapticView.performAppHapticFeedback(HapticFeedbackConstants.CLOCK_TICK)
            onOrigin?.invoke(avatarOrigin.capture())
            onClick()
        },
        modifier = Modifier.size(48.dp).then(avatarOrigin.modifier)
            .onGloballyPositioned { coordinates ->
                onReturnOrigin?.invoke(
                    coordinates.boundsInRoot().takeUnless {
                        it.isEmpty
                    }?.let { ReaderEntryOrigin(it, 24.dp) }
                )
            }.wadiGlass(CircleShape, strength = .74f)
            .testTag("today.settings").semantics { contentDescription = label }
    ) {
        ProfileAvatarContent(verified, ProfileAvatarStyle.current(verified), 36.dp)
    }
}

internal fun loadAvatar(raw: String, allowGoogle: Boolean = false): ImageBitmap? {
    val url = raw.toHttpUrlOrNull()
        ?.takeIf {
            it.isHttps &&
                (it.host in AvatarHosts || allowGoogle && it.host == "lh3.googleusercontent.com") &&
                it.username.isEmpty() &&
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
