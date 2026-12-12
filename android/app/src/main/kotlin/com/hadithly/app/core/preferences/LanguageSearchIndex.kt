package com.hadithly.app.core.preferences

import java.text.Normalizer
import java.util.Locale

internal class LanguageSearchIndex(
    private val ordered: List<Pair<String, String>>,
    displayLocale: Locale
) {
    private val searchable = ordered.associate { (tag, name) ->
        val language = Locale.forLanguageTag(tag)
        tag to normalize(
            listOf(
                tag,
                name,
                language.getDisplayName(displayLocale),
                language.getDisplayName(Locale.ENGLISH)
            )
                .joinToString(" ")
        )
    }

    fun matching(query: String): List<Pair<String, String>> {
        if (query.isBlank()) return ordered
        val term = normalize(query.trim())
        if (term.isBlank()) return emptyList()
        val exact = ordered.filter { (tag, _) ->
            tag.equals(term, ignoreCase = true) ||
                tag.substringBefore('-').equals(term, ignoreCase = true)
        }
        if (exact.isNotEmpty()) return exact
        return ordered.filter { (tag, _) -> searchable.getValue(tag).contains(term) }
    }

    private fun normalize(value: String): String =
        Normalizer.normalize(value.lowercase(Locale.ROOT), Normalizer.Form.NFD)
            .replace(diacritics, "")
            .replace('_', '-')

    private companion object {
        val diacritics = Regex("[\\p{M}ʻ’']")
    }
}
