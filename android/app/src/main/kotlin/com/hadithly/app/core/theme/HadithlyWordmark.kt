package com.hadithly.app.core.theme

import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ColorFilter
import androidx.compose.ui.res.painterResource
import com.hadithly.app.R

@Composable
internal fun HadithlyWordmark(
    color: Color,
    modifier: Modifier = Modifier,
    contentDescription: String? = "Hadithly",
) {
    Image(
        painterResource(R.drawable.wadi_wordmark),
        contentDescription,
        modifier.aspectRatio(420f / 55f),
        colorFilter = ColorFilter.tint(color),
    )
}
