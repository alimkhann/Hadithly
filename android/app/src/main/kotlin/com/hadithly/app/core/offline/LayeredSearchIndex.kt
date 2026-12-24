package com.hadithly.app.core.offline

import android.database.sqlite.SQLiteDatabase
import java.io.File
import java.text.Normalizer
import java.util.Locale
import kotlin.coroutines.coroutineContext
import kotlinx.coroutines.ensureActive

/** A disposable index of one immutable installed layer. The installation owns its authorization. */
internal class LayeredSearchIndex(file: File, create: Boolean = false) : AutoCloseable {
    private val db = SQLiteDatabase.openDatabase(
        file.path,
        null,
        if (create) SQLiteDatabase.CREATE_IF_NECESSARY else SQLiteDatabase.OPEN_READONLY
    )

    data class Hit(
        val id: String,
        val shard: Int,
        val row: Int,
        val reference: String,
        val snippet: String
    )

    override fun close() = db.close()

    fun matches(manifestDigest: String): Boolean = db.version == INSTALLED_VERSION &&
        db.rawQuery("SELECT digest FROM indexed_layer", null).use {
            it.moveToFirst() && it.getString(0) == manifestDigest && !it.moveToNext()
        }

    suspend fun build(
        manifest: LayeredManifest,
        manifestDigest: String,
        read: (LayeredArtifact) -> ByteArray
    ) {
        db.pageSize = 4096
        db.maximumSize = 32L * 1024 * 1024
        db.execSQL(
            "CREATE TABLE passages (ordinal INTEGER PRIMARY KEY, id TEXT UNIQUE, shard INTEGER, " +
                "row INTEGER, reference TEXT, preview TEXT)"
        )
        db.execSQL(
            "CREATE TABLE aliases (printed INTEGER, label TEXT, ordinal INTEGER, " +
                "PRIMARY KEY(printed, label, ordinal)) WITHOUT ROWID"
        )
        db.execSQL("CREATE VIRTUAL TABLE lexical USING fts4(terms, content='', tokenize=unicode61)")
        db.beginTransaction()
        try {
            db.compileStatement("INSERT INTO passages VALUES (?, ?, ?, ?, ?, ?)").use { insert ->
                db.compileStatement("INSERT OR IGNORE INTO aliases VALUES (?, ?, ?)").use { alias ->
                    db.compileStatement(
                        "INSERT INTO lexical(docid, terms) VALUES (?, ?)"
                    ).use { lexical ->
                        var ordinal = 0L
                        for ((shardNumber, shard) in manifest.shards.withIndex()) {
                            coroutineContext.ensureActive()
                            val index = LayeredContent.index(read(shard.index), shard)
                            val pack = read(shard.pack)
                            for ((row, entry) in index.withIndex()) {
                                val passage = LayeredContent.passage(
                                    pack,
                                    entry,
                                    row == index.lastIndex,
                                    manifest.kind == "base"
                                )
                                ordinal++
                                insert.bindLong(1, ordinal)
                                insert.bindString(2, passage.canonicalId)
                                insert.bindLong(3, shardNumber.toLong())
                                insert.bindLong(4, row.toLong())
                                insert.bindString(5, passage.primaryPrintedNumber.orEmpty())
                                insert.bindString(
                                    6,
                                    passage.text.substring(
                                        0,
                                        passage.text.offsetByCodePoints(
                                            0,
                                            minOf(
                                                240,
                                                passage.text.codePointCount(0, passage.text.length)
                                            )
                                        )
                                    )
                                )
                                insert.executeInsert()
                                lexical.bindLong(1, ordinal)
                                lexical.bindString(2, terms(passage.text))
                                lexical.executeInsert()
                                for (number in passage.printedNumbers) {
                                    alias.bindLong(1, 1)
                                    alias.bindString(2, number.label)
                                    alias.bindLong(3, ordinal)
                                    alias.executeInsert()
                                    val labels = listOfNotNull(
                                        number.label,
                                        "${number.scheme}:${number.label}",
                                        passage.bookId?.let { "$it:${number.label}" }
                                    )
                                    for (label in labels) {
                                        alias.bindLong(1, 0)
                                        alias.bindString(2, key(label))
                                        alias.bindLong(3, ordinal)
                                        alias.executeInsert()
                                    }
                                }
                            }
                        }
                    }
                }
            }
            db.execSQL("CREATE TABLE indexed_layer (digest TEXT NOT NULL)")
            db.execSQL("INSERT INTO indexed_layer VALUES (?)", arrayOf(manifestDigest))
            db.version = INSTALLED_VERSION
            db.setTransactionSuccessful()
        } finally {
            db.endTransaction()
        }
    }

    fun exact(
        text: String,
        limit: Int,
        referencesOnly: Boolean = false,
        foldPrintedDigits: Boolean = false
    ): List<Hit> {
        if (text.toByteArray().size > MAX_QUERY_BYTES) return emptyList()
        val label = if (referencesOnly) text.trim() else key(text)
        fun lookup(label: String, printed: Boolean) = hits(
            "SELECT id, shard, row, reference, preview FROM aliases " +
                "JOIN passages USING (ordinal) WHERE printed = ? AND label = ? ORDER BY ordinal LIMIT ?",
            arrayOf(if (printed) "1" else "0", label, limit.toString())
        )
        val literal = lookup(label, printed = referencesOnly)
        return if (literal.isEmpty() && (referencesOnly || foldPrintedDigits)) {
            asciiPrintedLabel(text.trim())?.let { lookup(it, printed = true) } ?: literal
        } else {
            literal
        }
    }

    fun lexical(text: String, limit: Int): List<Hit> {
        if (text.toByteArray().size > MAX_QUERY_BYTES) return emptyList()
        val terms = terms(text)
        if (terms.isEmpty()) return emptyList()
        return hits(
            "SELECT id, shard, row, reference, preview FROM lexical " +
                "JOIN passages ON ordinal = docid WHERE lexical MATCH ? ORDER BY docid LIMIT ?",
            arrayOf("\"$terms\"", limit.toString())
        )
    }

    fun portableMatches(
        text: String,
        locale: String,
        limit: Int,
        referencesOnly: Boolean = false,
        foldPrintedDigits: Boolean = false,
        manifestDigest: String? = null
    ): List<Pair<String, String>> {
        val normalized = if (referencesOnly) {
            text.trim()
        } else {
            Normalizer.normalize(
                text,
                Normalizer.Form.NFKC
            ).trim()
        }
        if (normalized.isEmpty() || normalized.toByteArray().size > MAX_QUERY_BYTES ||
            normalized.codePointCount(0, normalized.length) > 256
        ) {
            return emptyList()
        }
        val fields = "id.canonicalId, id.ordinal"
        val explicit = if (referencesOnly) listOf(normalized) else normalized.split(':', limit = 2)
        val scoped = explicit.size == 2
        val label = if (scoped) explicit[1] else normalized
        fun lookup(label: String) = portableRows(
            "SELECT $fields FROM passages id JOIN aliases a USING(ordinal) WHERE a.label=? " +
                (if (scoped) "AND a.scheme=? " else "") +
                "GROUP BY id.ordinal ORDER BY id.ordinal LIMIT ?",
            if (scoped) {
                arrayOf(
                    label,
                    explicit[0],
                    limit.toString()
                )
            } else {
                arrayOf(label, limit.toString())
            }
        )
        val aliases = lookup(label)
        if (locale == "ar" && !scoped && aliases.isEmpty() &&
            (referencesOnly || foldPrintedDigits)
        ) {
            asciiPrintedLabel(text.trim())?.let { ascii ->
                val folded = lookup(ascii)
                if (referencesOnly || folded.isNotEmpty()) return folded
            }
        }
        if (referencesOnly || aliases.isNotEmpty()) return aliases
        val language = locale.substringBefore('-')
        val cjk = language == "ja" || language == "zh"
        val lowered = normalized.lowercase(Locale.ROOT)
        val base = if (language in setOf("ar", "fa", "ps", "ur")) key(lowered) else lowered
        val codePoints = base.codePoints().toArray()
        val singleCharacter = cjk && codePoints.size == 1 && portableCjk(codePoints.single())
        val column = if (singleCharacter) "characters" else "tokens"
        val expression = if (singleCharacter) base else portableTerms(codePoints, cjk)
        if (expression.isEmpty()) return emptyList()
        val hits = portableRows(
            "SELECT $fields FROM lexical JOIN passages id ON id.ordinal=lexical.docid " +
                "WHERE $column MATCH ? ORDER BY id.ordinal LIMIT ?",
            arrayOf("\"$expression\"", limit.toString())
        )
        if (hits.size >= limit || locale != "ar" || manifestDigest == null) return hits
        val ids = ReadingTopics.matches(manifestDigest, text)
        if (ids.isEmpty()) return hits
        val placeholders = ids.joinToString(",") { "?" }
        val matches = portableRows(
            "SELECT $fields FROM passages id WHERE id.canonicalId IN ($placeholders) " +
                "ORDER BY id.ordinal LIMIT ?",
            (ids + limit.toString()).toTypedArray()
        )
        return (hits + matches).distinctBy { it.first }.take(limit)
    }

    private fun portableRows(sql: String, args: Array<String>): List<Pair<String, String>> {
        val matches = linkedMapOf<Long, String>()
        db.rawQuery(sql, args).use { rows ->
            while (rows.moveToNext()) matches[rows.getLong(1)] = rows.getString(0)
        }
        if (matches.isEmpty()) return emptyList()
        val numbers = mutableMapOf<Long, MutableList<LayeredPassage.PrintedNumber>>()
        val placeholders = matches.keys.joinToString(",") { "?" }
        db.rawQuery(
            "SELECT ordinal, scheme, label FROM aliases WHERE ordinal IN ($placeholders)",
            matches.keys.map { it.toString() }.toTypedArray()
        ).use { rows ->
            while (rows.moveToNext()) {
                numbers.getOrPut(rows.getLong(0)) { mutableListOf() }
                    .add(LayeredPassage.PrintedNumber(rows.getString(1), rows.getString(2)))
            }
        }
        return matches.map { (ordinal, id) ->
            id to numbers[ordinal].orEmpty().primaryPrintedNumber().orEmpty()
        }
    }

    private fun portableTerms(scalars: IntArray, cjk: Boolean): String = buildString {
        for ((index, code) in scalars.withIndex()) {
            if (cjk && portableCjk(code)) {
                val hasPrevious = index > 0 && portableCjk(scalars[index - 1])
                val hasNext = index + 1 < scalars.size && portableCjk(scalars[index + 1])
                if (!hasPrevious || hasNext) {
                    append(' ')
                    appendCodePoint(code)
                    if (hasNext) appendCodePoint(scalars[index + 1])
                    append(' ')
                }
            } else if (Character.isLetterOrDigit(code) || isMark(code)) {
                appendCodePoint(code)
            } else {
                append(' ')
            }
        }
    }.trim().replace(spaces, " ")

    fun location(id: String): Hit? = hits(
        "SELECT id, shard, row, reference, preview FROM passages WHERE id = ?",
        arrayOf(id)
    ).firstOrNull()

    private fun hits(sql: String, args: Array<String>): List<Hit> = db.rawQuery(sql, args).use {
        buildList {
            while (it.moveToNext()) {
                add(
                    Hit(
                        it.getString(0),
                        it.getInt(1),
                        it.getInt(2),
                        it.getString(3),
                        it.getString(4)
                    )
                )
            }
        }
    }

    companion object {
        private const val INSTALLED_VERSION = 4
        const val MAX_QUERY_BYTES = 1024
        private val spaces = Regex(" +")
        private val printedLabel = Regex("[0-9]+(?:\\.[0-9]+)*[A-Za-z]?")

        private fun asciiPrintedLabel(label: String): String? {
            val ascii = buildString(label.length) {
                for (char in label) {
                    append(
                        when (char) {
                            in '\u0660'..'\u0669' -> '0' + (char - '\u0660')
                            in '\u06F0'..'\u06F9' -> '0' + (char - '\u06F0')
                            else -> char
                        }
                    )
                }
            }
            return ascii.takeIf { it != label && printedLabel.matches(it) }
        }

        private fun portableCjk(code: Int): Boolean =
            code in 0x3041..0x30FF || code in 0x3400..0x9FFF || code in 0x20000..0x2FA1F

        private fun isMark(code: Int): Boolean = when (Character.getType(code)) {
            Character.NON_SPACING_MARK.toInt(), Character.COMBINING_SPACING_MARK.toInt(),
            Character.ENCLOSING_MARK.toInt() -> true
            else -> false
        }

        fun arabicTopic(query: String): String? = when (key(query)) {
            "النوايا", "niyyah", "intention", "intentions", "намерение", "намерения", "ниет" ->
                "الأعمال بالنيات"
            "ضبط الغضب", "la taghdab", "control your anger", "do not get angry",
            "не гневайся", "ашуланба" -> "لا تغضب"
            "purity is half of faith", "тазалық иманның жартысы" -> "الطهور شطر الإيمان"
            "la darar wa la dirar", "do no harm" -> "لا ضرر ولا ضرار"
            "five pillars of islam", "пять столпов ислама" -> "بني الإسلام على خمس"
            "speak good or remain silent", "говори благое или молчи" -> "فليقل خيرا أو ليصمت"
            "إكرام الجار", "honor your neighbor" -> "فليكرم جاره"
            else -> null
        }

        fun key(text: String): String = buildString {
            Normalizer.normalize(
                text,
                Normalizer.Form.NFKC
            ).lowercase(Locale.ROOT).codePoints().forEach { code ->
                if (code != 0x640 && !(code in 0x600..0x8FF && isMark(code))) appendCodePoint(code)
            }
        }.trim()

        private fun terms(text: String): String = buildString {
            key(text).codePoints().forEach { code ->
                when {
                    code in 0x3041..0x3096 || code in 0x309D..0x309F || code in 0x30A1..0x30FA ||
                        code in 0x30FC..0x30FF || code in 0x3400..0x9FFF ||
                        code in 0xF900..0xFAFF || code in 0x20000..0x323AF -> {
                        append(' ')
                        appendCodePoint(code)
                        append(' ')
                    }
                    Character.isLetterOrDigit(code) || isMark(code) -> appendCodePoint(code)
                    else -> append(' ')
                }
            }
        }.trim().replace(spaces, " ")
    }
}
