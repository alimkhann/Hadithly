package com.hadithly.app.features.onboarding

import com.hadithly.app.HadithlyApplication
import com.hadithly.app.core.data.FirstReadingResult
import kotlinx.coroutines.flow.Flow

@Suppress("UNUSED_PARAMETER")
internal fun HadithlyApplication.automationFirstReading(
    locale: String,
    fixtures: Boolean,
): Flow<FirstReadingResult>? = null
