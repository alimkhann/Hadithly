package com.hadithly.app.core.offline

import com.hadithly.app.BuildConfig
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

internal object ReadingTopics {
    @Serializable
    internal class Catalog(
        val presentationEnabled: Boolean = false,
        val manifestSHA256: String,
        val labels: Map<String, Map<String, String>>,
        val entries: List<Entry>
    )

    @Serializable
    internal class Entry(val canonicalId: String, val topics: List<String>)

    private val catalog = if (BuildConfig.DEBUG) {
        runCatching {
            val stream = ReadingTopics::class.java.getResourceAsStream("/reading-topics.json")
            val raw = checkNotNull(stream).bufferedReader().use { it.readText() }
            decode(raw)
        }.getOrNull()
    } else {
        null
    }

    internal fun decode(raw: String): Catalog? = runCatching {
        Json { ignoreUnknownKeys = true }.decodeFromString<Catalog>(raw)
    }.getOrNull()

    fun matches(digest: String, text: String, candidate: Catalog? = catalog): List<String> {
        val data =
            candidate?.takeIf { it.presentationEnabled && it.manifestSHA256 == digest }
                ?: return emptyList()
        val query = LayeredSearchIndex.key(text)
        val topics = data.labels.values.flatMap { labels ->
            labels.filter { (id, label) ->
                id != "prefix" && LayeredSearchIndex.key(label) == query
            }.keys
        }.toSet()
        return data.entries.filter { it.topics.any(topics::contains) }.map { it.canonicalId }
    }

    fun captions(digest: String, id: String, candidate: Catalog? = catalog): Map<String, String> {
        val data =
            candidate?.takeIf { it.presentationEnabled && it.manifestSHA256 == digest }
                ?: return emptyMap()
        val topics = data.entries.singleOrNull { it.canonicalId == id }?.topics.orEmpty()
        if (topics.isEmpty()) return emptyMap()
        return data.labels.mapNotNull { (language, labels) ->
            val prefix = labels["prefix"] ?: return@mapNotNull null
            val names = topics.mapNotNull(labels::get)
            if (names.size != topics.size) return@mapNotNull null
            language to (listOf(prefix) + names).joinToString(" · ")
        }.toMap()
    }
}
