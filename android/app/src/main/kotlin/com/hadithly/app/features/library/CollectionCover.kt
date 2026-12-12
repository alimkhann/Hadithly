package com.hadithly.app.features.library

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.dp
import com.hadithly.app.R
import com.hadithly.app.core.theme.LocalHadithlyColors

@Composable
fun CollectionCover(
    position: Int,
    modifier: Modifier = Modifier,
    contentScale: ContentScale = ContentScale.Fit
) {
    val resource = collectionCoverResource(position)
    Box(modifier) {
        if (resource != null) {
            Image(
                painter = painterResource(resource),
                contentDescription = null,
                contentScale = contentScale,
                modifier = Modifier.fillMaxSize()
            )
        } else {
            Box(
                Modifier.fillMaxSize().background(
                    LocalHadithlyColors.current.surfaceElevated,
                    RoundedCornerShape(5.dp)
                )
            )
        }
    }
}

private fun collectionCoverResource(position: Int) = when (position) {
    1 -> R.drawable.cover_bukhari
    2 -> R.drawable.cover_muslim
    3 -> R.drawable.cover_sunan_nasai
    4 -> R.drawable.cover_abu_dawood
    5 -> R.drawable.cover_tirmidhi
    6 -> R.drawable.cover_ibn_majah
    7 -> R.drawable.cover_mishkat
    else -> null
}
