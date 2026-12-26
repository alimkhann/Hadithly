package com.hadithly.app.features.onboarding

import com.hadithly.app.HadithlyApplication
import com.hadithly.app.core.data.FirstReadingResult
import com.hadithly.app.core.data.FirstReadingTextKind
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import kotlinx.coroutines.flow.flowOn
import kotlinx.serialization.json.Json

internal fun HadithlyApplication.automationFirstReading(
    locale: String,
    fixtures: Boolean
): Flow<FirstReadingResult>? {
    if (!fixtures) return null
    return flow {
        if (locale == "en" || locale == "ar") {
            val data = assets.open("first-reading/wadi-en.json").bufferedReader().use {
                it.readText()
            }
            val result = Json.decodeFromString<FirstReadingResult>(data) as FirstReadingResult.Ready
            if (locale == "en") {
                emit(result)
            } else {
                emit(
                    result.copy(
                        locale = locale,
                        reading = result.reading.copy(
                            text = result.reading.text.copy(
                                kind = FirstReadingTextKind.ORIGINAL,
                                language = locale,
                                text = result.reading.arabicText
                            )
                        )
                    )
                )
            }
        } else {
            emit(FirstReadingResult.Unavailable(locale, "not_prepared", null))
        }
    }.flowOn(Dispatchers.IO)
}
