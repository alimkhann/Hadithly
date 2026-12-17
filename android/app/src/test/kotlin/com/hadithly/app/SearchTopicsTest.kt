package com.hadithly.app

import com.hadithly.app.core.offline.LayeredSearchIndex
import java.io.File
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Test

class SearchTopicsTest {
    @Test fun installedTopicsMatchBenchmark() {
        val fixture = generateSequence(File(".").canonicalFile) { it.parentFile }
            .map { it.resolve("testdata/search-topics.json") }
            .first { it.isFile }
        val topics = Json.decodeFromString<Map<String, List<String>>>(fixture.readText())
        for ((phrase, aliases) in topics) {
            for (alias in aliases) {
                assertEquals(phrase, LayeredSearchIndex.arabicTopic(" ${alias.uppercase()} "))
            }
        }
    }
}
