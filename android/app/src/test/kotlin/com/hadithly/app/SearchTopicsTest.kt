package com.hadithly.app

import com.hadithly.app.core.offline.LayeredSearchIndex
import com.hadithly.app.core.offline.ReadingTopics
import java.io.File
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Test

class SearchTopicsTest {
    @Test fun topicsRequireTheClassifiedArabicRevisionAndExactPassage() {
        val fixture = generateSequence(File(".").canonicalFile) { it.parentFile }
            .map { it.resolve("testdata/reading-topics-fixture.json") }
            .first(File::isFile)
        val catalog = checkNotNull(ReadingTopics.decode(fixture.readText()))
        val digest = "1".repeat(64)
        val id = "fixture-canonical-topic-entry"
        val captions = ReadingTopics.captions(digest, id, catalog)
        assertEquals("AI topics · Anger", captions["en"])
        assertEquals("Темы от ИИ · Гнев", captions["ru"])
        assertEquals(listOf(id), ReadingTopics.matches(digest, " ANGER ", catalog))
        assertEquals(listOf(id), ReadingTopics.matches(digest, "الغَضَب", catalog))
        assertEquals(
            emptyList<String>(),
            ReadingTopics.matches(digest, "Anger management", catalog)
        )
        assertEquals(emptyList<String>(), ReadingTopics.matches("0".repeat(64), "Anger", catalog))
        assertEquals(
            emptyMap<String, String>(),
            ReadingTopics.captions("0".repeat(64), id, catalog)
        )
        assertEquals(emptyMap<String, String>(), ReadingTopics.captions(digest, "16", catalog))
        val held = checkNotNull(
            ReadingTopics.decode(
                fixture.readText().replace(
                    "\"presentationEnabled\": true",
                    "\"presentationEnabled\": false"
                )
            )
        )
        assertEquals(emptyList<String>(), ReadingTopics.matches(digest, "Anger", held))
        assertEquals(emptyMap<String, String>(), ReadingTopics.captions(digest, id, held))
    }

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
