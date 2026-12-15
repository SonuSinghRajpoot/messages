package com.mysms.app.search

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import com.mysms.app.classify.Senders
import com.mysms.app.data.ContactResolver
import com.mysms.app.data.Message
import com.mysms.app.data.SmsRepository
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

/** A message that matched a search. */
data class SearchHit(
    val id: Long,
    val threadId: Long,
    val address: String,
    val body: String,
    val date: Long,
    val type: Int,
    val subId: Int,
)

/** What to look for (SPEC.md §12). */
data class SearchQuery(
    val text: String = "",
    val from: Long? = null,
    val until: Long? = null,
    val subId: Int? = null,
    val limit: Int = 300,
)

/**
 * On-device full-text index (SQLite FTS4) over the SMS provider, so search stays instant on large
 * histories. The provider stays the source of truth: [sync] adds new messages and drops deleted ones.
 */
class SearchIndex(context: Context, private val sms: SmsRepository, private val contacts: ContactResolver) {
    private val helper = object : SQLiteOpenHelper(context, "search.db", null, 1) {
        override fun onCreate(db: SQLiteDatabase) {
            val tokenizer = if (supportsUnicode61(db)) ", tokenize=unicode61" else ""
            db.execSQL("CREATE VIRTUAL TABLE fts USING fts4(body, sender, amounts$tokenizer)")
            db.execSQL("CREATE VIRTUAL TABLE fts_terms USING fts4aux(fts)")
            db.execSQL(
                "CREATE TABLE meta(id INTEGER PRIMARY KEY, thread_id INTEGER, address TEXT, date INTEGER, " +
                    "type INTEGER, sub_id INTEGER)"
            )
            db.execSQL("CREATE INDEX meta_date ON meta(date)")
        }

        override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) = Unit
    }

    private val _indexing = MutableStateFlow(false)
    val indexing: StateFlow<Boolean> = _indexing.asStateFlow()

    @Volatile private var senderTerms: List<String>? = null

    /** Brings the index in line with the provider. Safe to call often. */
    @Synchronized
    fun sync() {
        val db = helper.writableDatabase
        val maxId = db.rawQuery("SELECT IFNULL(MAX(id), 0) FROM meta", null).use { it.moveToFirst(); it.getLong(0) }
        _indexing.value = maxId == 0L
        try {
            var batch = ArrayList<Message>(500)
            fun flush() {
                if (batch.isEmpty()) return
                db.beginTransaction()
                try {
                    batch.forEach { insert(db, it) }
                    db.setTransactionSuccessful()
                } finally {
                    db.endTransaction()
                }
                batch = ArrayList(500)
            }
            sms.forEachMessageAfter(maxId) { m ->
                batch += m
                if (batch.size >= 500) flush()
            }
            flush()

            // Drop messages deleted elsewhere (recycle bin, other apps, auto-delete).
            val live = sms.allIds()
            val gone = ArrayList<Long>()
            db.rawQuery("SELECT id FROM meta", null).use { c -> while (c.moveToNext()) if (c.getLong(0) !in live) gone += c.getLong(0) }
            if (gone.isNotEmpty()) {
                db.beginTransaction()
                try {
                    gone.chunked(500).forEach { chunk ->
                        val ids = chunk.joinToString(",")
                        db.execSQL("DELETE FROM meta WHERE id IN ($ids)")
                        db.execSQL("DELETE FROM fts WHERE rowid IN ($ids)")
                    }
                    db.setTransactionSuccessful()
                } finally {
                    db.endTransaction()
                }
            }
            senderTerms = null
        } finally {
            _indexing.value = false
        }
    }

    private fun insert(db: SQLiteDatabase, m: Message) {
        db.insertWithOnConflict("meta", null, ContentValues().apply {
            put("id", m.id); put("thread_id", m.threadId); put("address", m.address)
            put("date", m.date); put("type", m.type); put("sub_id", m.subId)
        }, SQLiteDatabase.CONFLICT_REPLACE)
        db.execSQL("DELETE FROM fts WHERE rowid = ${m.id}")
        db.insert("fts", null, ContentValues().apply {
            put("rowid", m.id)
            put("body", m.body)
            put("sender", senderText(m.address))
            put("amounts", QueryParser.amountTokens(m.body).joinToString(" "))
        })
    }

    /** Address, DLT header and friendly / contact name, so "hdfc" finds AX-HDFCBK-S. */
    private fun senderText(address: String): String {
        val parts = linkedSetOf(address)
        if (Senders.isBusiness(address)) {
            parts += Senders.header(address)
            parts += Senders.friendlyName(address)
        } else {
            parts += address.filter(Char::isDigit).takeLast(10)
            contacts.displayName(address).takeIf { it != address }?.let { parts += it }
        }
        return parts.joinToString(" ")
    }

    /**
     * Newest matches first, at most [SearchQuery.limit]. [accept] filters on things only known at
     * search time (category, debit/credit), and is applied while scanning, so a filter finds older
     * messages too instead of only checking the newest [SearchQuery.limit] messages.
     */
    /**
     * Conversations with any message containing one of [keywords] (as a word or phrase, in the
     * text or the sender's name), for the user's own inbox chips.
     */
    fun threadsMatching(keywords: List<String>): Set<Long> {
        val db = runCatching { helper.readableDatabase }.getOrNull() ?: return emptySet()
        val out = HashSet<Long>()
        for (k in keywords.map { it.replace("\"", " ").trim() }.filter { it.length >= 2 }.distinct()) {
            runCatching {
                db.rawQuery(
                    "SELECT DISTINCT m.thread_id FROM meta m JOIN fts ON fts.rowid = m.id WHERE fts MATCH ?",
                    arrayOf("\"$k\""),
                ).use { c -> while (c.moveToNext()) out += c.getLong(0) }
            }
        }
        return out
    }

    /**
     * Messages for a custom chip, newest first: any containing one of [keywords] (word or phrase),
     * plus everything from [senders]. [accept] filters while scanning (spam is left out by the caller).
     */
    fun messagesMatching(keywords: List<String>, senders: List<String>, limit: Int, accept: (SearchHit) -> Boolean): List<SearchHit> {
        val db = runCatching { helper.readableDatabase }.getOrNull() ?: return emptyList()
        val words = keywords.map { it.replace("\"", " ").trim() }.filter { it.length >= 2 }.distinct()
        val addrs = senders.map { it.lowercase() }.distinct()
        if (words.isEmpty() && addrs.isEmpty()) return emptyList()
        val where = mutableListOf<String>()
        val args = mutableListOf<String>()
        if (words.isNotEmpty()) {
            where += "m.id IN (SELECT rowid FROM fts WHERE fts MATCH ?)"
            args += words.joinToString(" OR ") { "\"$it\"" }
        }
        if (addrs.isNotEmpty()) {
            where += "lower(m.address) IN (${addrs.joinToString(",") { "?" }})"
            args += addrs
        }
        val sql = "SELECT m.id, m.thread_id, m.address, fts.body, m.date, m.type, m.sub_id " +
            "FROM meta m JOIN fts ON fts.rowid = m.id WHERE ${where.joinToString(" OR ")} ORDER BY m.date DESC"
        return runCatching {
            db.rawQuery(sql, args.toTypedArray()).use { c ->
                val out = ArrayList<SearchHit>()
                while (out.size < limit && c.moveToNext()) {
                    val h = SearchHit(c.getLong(0), c.getLong(1), c.getString(2).orEmpty(), c.getString(3).orEmpty(), c.getLong(4), c.getInt(5), c.getInt(6))
                    if (accept(h)) out += h
                }
                out
            }
        }.getOrDefault(emptyList())
    }

    fun search(q: SearchQuery, accept: ((SearchHit) -> Boolean)? = null): List<SearchHit> {
        val db = helper.readableDatabase
        val where = mutableListOf<String>()
        val args = mutableListOf<String>()
        val match = QueryParser.toMatch(q.text, ::correct)
        if (match != null) { where += "fts MATCH ?"; args += match }
        q.from?.let { where += "m.date >= ?"; args += it.toString() }
        q.until?.let { where += "m.date < ?"; args += it.toString() }
        q.subId?.let { where += "m.sub_id = ?"; args += it.toString() }
        if (where.isEmpty() && accept == null) return emptyList()
        val sql = "SELECT m.id, m.thread_id, m.address, fts.body, m.date, m.type, m.sub_id " +
            "FROM meta m JOIN fts ON fts.rowid = m.id" +
            (if (where.isEmpty()) "" else " WHERE ${where.joinToString(" AND ")}") +
            " ORDER BY m.date DESC" + (if (accept == null) " LIMIT ${q.limit}" else "")
        return runCatching {
            db.rawQuery(sql, args.toTypedArray()).use { c ->
                val out = ArrayList<SearchHit>()
                while (out.size < q.limit && c.moveToNext()) {
                    val h = SearchHit(c.getLong(0), c.getLong(1), c.getString(2).orEmpty(), c.getString(3).orEmpty(), c.getLong(4), c.getInt(5), c.getInt(6))
                    if (accept == null || accept(h)) out += h
                }
                out
            }
        }.getOrDefault(emptyList())
    }

    /** Close sender names for a word with a typo ("hfdc" -> "hdfcbk"); empty when it already matches. */
    private fun correct(word: String): List<String> {
        if (word.length < 4 || word.any(Char::isDigit)) return emptyList()
        val terms = senderTerms ?: loadSenderTerms().also { senderTerms = it }
        if (terms.any { it.startsWith(word) }) return emptyList()
        val maxDist = if (word.length >= 6) 2 else 1
        return terms.asSequence()
            .filter { kotlin.math.abs(it.length - word.length) <= maxDist + 3 }
            .filter { QueryParser.editDistance(word, it.take(word.length)) <= maxDist }
            .take(5).toList()
    }

    private fun loadSenderTerms(): List<String> = runCatching {
        helper.readableDatabase.rawQuery("SELECT term FROM fts_terms WHERE col = 1", null).use { c ->
            val out = ArrayList<String>()
            while (c.moveToNext()) c.getString(0)?.takeIf { it.length >= 3 && it.none(Char::isDigit) }?.let { out += it }
            out
        }
    }.getOrDefault(emptyList())

    private fun supportsUnicode61(db: SQLiteDatabase): Boolean = runCatching {
        db.execSQL("CREATE VIRTUAL TABLE temp.t61 USING fts4(x, tokenize=unicode61)")
        db.execSQL("DROP TABLE temp.t61")
        true
    }.getOrDefault(false)
}
