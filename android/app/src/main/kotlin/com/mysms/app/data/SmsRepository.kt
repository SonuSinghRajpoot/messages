package com.mysms.app.data

import android.content.ContentValues
import android.content.Context
import android.database.ContentObserver
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.provider.ContactsContract
import android.provider.Telephony
import com.mysms.app.classify.Category
import com.mysms.app.classify.OtpParser
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.channels.awaitClose
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.callbackFlow
import kotlinx.coroutines.flow.conflate
import kotlinx.coroutines.withContext

/**
 * Reads and writes the system SMS database (Telephony provider), which stays the source of truth.
 * As the default SMS app, MySMS is responsible for writing incoming and outgoing messages there.
 */
class SmsRepository(
    private val context: Context,
    private val contacts: ContactResolver,
    private val categorize: (address: String, body: String) -> Category,
) {
    private val resolver = context.contentResolver

    /** Emits once immediately and again whenever SMS or contacts change. */
    fun changes(): Flow<Unit> = callbackFlow {
        val observer = object : ContentObserver(Handler(Looper.getMainLooper())) {
            override fun onChange(selfChange: Boolean) {
                trySend(Unit)
            }
        }
        val contactsObserver = object : ContentObserver(Handler(Looper.getMainLooper())) {
            override fun onChange(selfChange: Boolean) {
                contacts.invalidate()
                trySend(Unit)
            }
        }
        resolver.registerContentObserver(Telephony.Sms.CONTENT_URI, true, observer)
        resolver.registerContentObserver(Uri.parse("content://mms-sms/"), true, observer)
        if (contacts.hasPermission()) {
            resolver.registerContentObserver(ContactsContract.Contacts.CONTENT_URI, true, contactsObserver)
        }
        trySend(Unit)
        awaitClose {
            resolver.unregisterContentObserver(observer)
            resolver.unregisterContentObserver(contactsObserver)
        }
    }.conflate()

    /**
     * Conversations, newest first (pinned on top). With [limit], only the newest [limit] threads plus any
     * pinned ones are read, so the inbox can show its first screen before the rest is classified.
     */
    suspend fun loadConversations(pinned: Set<Long>, limit: Int? = null): List<Conversation> = withContext(Dispatchers.IO) {
        val addresses = com.mysms.app.Perf.time("canonical addresses") { loadCanonicalAddresses() }
        val out = LinkedHashMap<Long, Conversation>()
        var namesNs = 0L
        var classifyNs = 0L
        val t0 = System.nanoTime()

        fun read(selection: String?, sortOrder: String) = runCatching {
            resolver.query(
                THREADS_URI,
                arrayOf("_id", "date", "message_count", "recipient_ids", "snippet", "read"),
                selection, null, sortOrder,
            )?.use { c ->
                while (c.moveToNext()) {
                    if (c.getInt(2) <= 0) continue
                    val threadId = c.getLong(0)
                    if (threadId in out) continue
                    val address = c.getString(3).orEmpty().trim().split(" ")
                        .mapNotNull { it.toLongOrNull()?.let(addresses::get) }
                        .joinToString(", ")
                    val snippet = c.getString(4).orEmpty()
                    val first = address.substringBefore(", ")
                    var t = System.nanoTime()
                    val category = categorize(first, snippet)
                    classifyNs += System.nanoTime() - t
                    t = System.nanoTime()
                    val displayName = address.split(", ").joinToString(", ") { contacts.displayName(it) }
                    namesNs += System.nanoTime() - t
                    out[threadId] = Conversation(
                        threadId = threadId,
                        address = address,
                        displayName = displayName,
                        snippet = snippet,
                        date = c.getLong(1),
                        unread = c.getInt(5) == 0,
                        pinned = threadId in pinned,
                        category = category,
                        otp = if (category == Category.OTP) OtpParser.parse(snippet) else null,
                    )
                }
            }
        }

        read(null, if (limit != null) "date DESC LIMIT $limit" else "date DESC")
        val missingPins = pinned.filter { it !in out }
        if (limit != null && missingPins.isNotEmpty()) read("_id IN (${missingPins.joinToString(",")})", "date DESC")

        android.util.Log.i("MySmsPerf", "   threads ${out.size}${if (limit != null) " (first page)" else ""}: " +
            "total ${(System.nanoTime() - t0) / 1_000_000} ms, " +
            "contact names ${namesNs / 1_000_000} ms, classify ${classifyNs / 1_000_000} ms")
        out.values.sortedWith(compareByDescending<Conversation> { it.pinned }.thenByDescending { it.date })
    }

    private fun loadCanonicalAddresses(): Map<Long, String> {
        val map = HashMap<Long, String>()
        runCatching {
            resolver.query(CANONICAL_URI, arrayOf("_id", "address"), null, null, null)?.use { c ->
                while (c.moveToNext()) map[c.getLong(0)] = c.getString(1).orEmpty()
            }
        }
        return map
    }

    suspend fun loadMessages(threadId: Long): List<Message> = withContext(Dispatchers.IO) {
        val out = mutableListOf<Message>()
        resolver.query(
            Telephony.Sms.CONTENT_URI,
            MESSAGE_PROJECTION,
            "${Telephony.Sms.THREAD_ID} = ?",
            arrayOf(threadId.toString()),
            "${Telephony.Sms.DATE} ASC",
        )?.use { c -> while (c.moveToNext()) out += c.toMessage() }
        out
    }

    /** Dates of every message in the given threads (spam summary). */
    suspend fun messageDates(threadIds: Collection<Long>): List<Long> = withContext(Dispatchers.IO) {
        if (threadIds.isEmpty()) return@withContext emptyList()
        val out = mutableListOf<Long>()
        resolver.query(
            Telephony.Sms.CONTENT_URI, arrayOf(Telephony.Sms.DATE),
            "${Telephony.Sms.THREAD_ID} IN (${threadIds.joinToString(",")})", null, null,
        )?.use { c -> while (c.moveToNext()) out += c.getLong(0) }
        out
    }

    /** Thread and date of each SMS id, in one query (missing ids were deleted). */
    fun metaOf(ids: Collection<Long>): Map<Long, Pair<Long, Long>> {
        if (ids.isEmpty()) return emptyMap()
        val out = HashMap<Long, Pair<Long, Long>>(ids.size)
        // Chunks stay under SQLite's bound-argument limit.
        for (chunk in ids.distinct().chunked(500)) {
            resolver.query(
                Telephony.Sms.CONTENT_URI, arrayOf(Telephony.Sms._ID, Telephony.Sms.THREAD_ID, Telephony.Sms.DATE),
                "${Telephony.Sms._ID} IN (${chunk.joinToString(",") { "?" }})", chunk.map(Long::toString).toTypedArray(), null,
            )?.use { c -> while (c.moveToNext()) out[c.getLong(0)] = c.getLong(1) to c.getLong(2) }
        }
        return out
    }

    fun loadMessage(id: Long): Message? = loadMessage(Uri.withAppendedPath(Telephony.Sms.CONTENT_URI, id.toString()))

    fun markMessageRead(id: Long) {
        resolver.update(
            Uri.withAppendedPath(Telephony.Sms.CONTENT_URI, id.toString()),
            ContentValues().apply { put(Telephony.Sms.READ, 1); put(Telephony.Sms.SEEN, 1) }, null, null,
        )
    }

    fun loadMessage(uri: Uri): Message? =
        resolver.query(uri, MESSAGE_PROJECTION, null, null, null)?.use { c ->
            if (c.moveToFirst()) c.toMessage() else null
        }

    /** Unread incoming messages in a thread, oldest first (for notifications). */
    fun unreadIncoming(threadId: Long, limit: Int = 8): List<Message> {
        val out = mutableListOf<Message>()
        resolver.query(
            Telephony.Sms.CONTENT_URI,
            MESSAGE_PROJECTION,
            "${Telephony.Sms.THREAD_ID} = ? AND ${Telephony.Sms.READ} = 0 AND ${Telephony.Sms.TYPE} = ?",
            arrayOf(threadId.toString(), Telephony.Sms.MESSAGE_TYPE_INBOX.toString()),
            "${Telephony.Sms.DATE} DESC",
        )?.use { c -> while (c.moveToNext() && out.size < limit) out += c.toMessage() }
        return out.reversed()
    }

    fun lastMessage(threadId: Long): Message? =
        resolver.query(
            Telephony.Sms.CONTENT_URI, MESSAGE_PROJECTION,
            "${Telephony.Sms.THREAD_ID} = ?", arrayOf(threadId.toString()),
            "${Telephony.Sms.DATE} DESC LIMIT 1",
        )?.use { c -> if (c.moveToFirst()) c.toMessage() else null }

    fun threadIdFor(address: String): Long = Telephony.Threads.getOrCreateThreadId(context, address)

    fun addressForThread(threadId: Long): String? =
        resolver.query(
            Telephony.Sms.CONTENT_URI, arrayOf(Telephony.Sms.ADDRESS),
            "${Telephony.Sms.THREAD_ID} = ?", arrayOf(threadId.toString()),
            "${Telephony.Sms.DATE} DESC LIMIT 1",
        )?.use { c -> if (c.moveToFirst()) c.getString(0) else null }

    fun insertIncoming(address: String, body: String, dateSent: Long, subId: Int): Uri? {
        val values = ContentValues().apply {
            put(Telephony.Sms.ADDRESS, address)
            put(Telephony.Sms.BODY, body)
            put(Telephony.Sms.DATE, System.currentTimeMillis())
            put(Telephony.Sms.DATE_SENT, dateSent)
            put(Telephony.Sms.READ, 0)
            put(Telephony.Sms.SEEN, 0)
            put(Telephony.Sms.TYPE, Telephony.Sms.MESSAGE_TYPE_INBOX)
            put(Telephony.Sms.SUBSCRIPTION_ID, subId)
        }
        return resolver.insert(Telephony.Sms.Inbox.CONTENT_URI, values)
    }

    fun insertOutgoing(address: String, body: String, subId: Int, threadId: Long): Uri? {
        val values = ContentValues().apply {
            put(Telephony.Sms.ADDRESS, address)
            put(Telephony.Sms.BODY, body)
            put(Telephony.Sms.DATE, System.currentTimeMillis())
            put(Telephony.Sms.READ, 1)
            put(Telephony.Sms.SEEN, 1)
            put(Telephony.Sms.TYPE, Telephony.Sms.MESSAGE_TYPE_OUTBOX)
            put(Telephony.Sms.STATUS, Telephony.Sms.STATUS_PENDING)
            put(Telephony.Sms.THREAD_ID, threadId)
            put(Telephony.Sms.SUBSCRIPTION_ID, subId)
        }
        return resolver.insert(Telephony.Sms.CONTENT_URI, values)
    }

    fun updateType(uri: Uri, type: Int, onlyIfOutbox: Boolean = false) {
        val values = ContentValues().apply { put(Telephony.Sms.TYPE, type) }
        if (onlyIfOutbox) {
            resolver.update(uri, values, "${Telephony.Sms.TYPE} = ?", arrayOf(Telephony.Sms.MESSAGE_TYPE_OUTBOX.toString()))
        } else {
            resolver.update(uri, values, null, null)
        }
    }

    fun updateStatus(uri: Uri, status: Int) {
        resolver.update(uri, ContentValues().apply { put(Telephony.Sms.STATUS, status) }, null, null)
    }

    /** Used only to replace a failed message when it is retried. */
    fun deleteFailedMessage(id: Long) {
        resolver.delete(
            Uri.withAppendedPath(Telephony.Sms.CONTENT_URI, id.toString()),
            "${Telephony.Sms.TYPE} = ?", arrayOf(Telephony.Sms.MESSAGE_TYPE_FAILED.toString()),
        )
    }

    fun markThreadRead(threadId: Long) {
        val values = ContentValues().apply {
            put(Telephony.Sms.READ, 1)
            put(Telephony.Sms.SEEN, 1)
        }
        resolver.update(
            Telephony.Sms.CONTENT_URI, values,
            "${Telephony.Sms.THREAD_ID} = ? AND (${Telephony.Sms.READ} = 0 OR ${Telephony.Sms.SEEN} = 0)",
            arrayOf(threadId.toString()),
        )
    }

    fun markThreadsRead(threadIds: Collection<Long>) {
        if (threadIds.isEmpty()) return
        threadIds.chunked(500).forEach { chunk ->
            resolver.update(
                Telephony.Sms.CONTENT_URI,
                ContentValues().apply { put(Telephony.Sms.READ, 1); put(Telephony.Sms.SEEN, 1) },
                "${Telephony.Sms.THREAD_ID} IN (${chunk.joinToString(",")}) AND ${Telephony.Sms.READ} = 0",
                null,
            )
        }
    }

    fun markThreadUnread(threadId: Long) {
        val last = resolver.query(
            Telephony.Sms.CONTENT_URI, arrayOf(Telephony.Sms._ID),
            "${Telephony.Sms.THREAD_ID} = ? AND ${Telephony.Sms.TYPE} = ?",
            arrayOf(threadId.toString(), Telephony.Sms.MESSAGE_TYPE_INBOX.toString()),
            "${Telephony.Sms.DATE} DESC LIMIT 1",
        )?.use { c -> if (c.moveToFirst()) c.getLong(0) else null } ?: return
        resolver.update(
            Uri.withAppendedPath(Telephony.Sms.CONTENT_URI, last.toString()),
            ContentValues().apply { put(Telephony.Sms.READ, 0) }, null, null,
        )
    }

    private fun android.database.Cursor.toMessage() = Message(
        id = getLong(0),
        threadId = getLong(1),
        address = getString(2).orEmpty(),
        body = getString(3).orEmpty(),
        date = getLong(4),
        type = getInt(5),
        read = getInt(6) != 0,
        status = getInt(7),
        subId = getInt(8),
    )

    /** Every message with an id above [afterId], lowest id first (search index). */
    fun forEachMessageAfter(afterId: Long, block: (Message) -> Unit) {
        resolver.query(
            Telephony.Sms.CONTENT_URI, MESSAGE_PROJECTION,
            "${Telephony.Sms._ID} > ?", arrayOf(afterId.toString()), "${Telephony.Sms._ID} ASC",
        )?.use { c -> while (c.moveToNext()) block(c.toMessage()) }
    }

    /** Ids of every message still in the provider. */
    fun allIds(): HashSet<Long> {
        val out = HashSet<Long>()
        resolver.query(Telephony.Sms.CONTENT_URI, arrayOf(Telephony.Sms._ID), null, null, null)
            ?.use { c -> while (c.moveToNext()) out += c.getLong(0) }
        return out
    }

    /** Received messages dated in [from, until). */
    fun incomingBetween(from: Long, until: Long): List<Message> {
        val out = mutableListOf<Message>()
        resolver.query(
            Telephony.Sms.Inbox.CONTENT_URI, MESSAGE_PROJECTION,
            "${Telephony.Sms.DATE} >= ? AND ${Telephony.Sms.DATE} < ?", arrayOf(from.toString(), until.toString()), null,
        )?.use { c -> while (c.moveToNext()) out += c.toMessage() }
        return out
    }

    /** Incoming messages received before [until] whose text matches any of the LIKE [patterns]. */
    fun incomingMatching(patterns: List<String>, until: Long, since: Long = 0L): List<Message> {
        if (patterns.isEmpty()) return emptyList()
        val out = mutableListOf<Message>()
        val like = patterns.joinToString(" OR ") { "${Telephony.Sms.BODY} LIKE ?" }
        resolver.query(
            Telephony.Sms.Inbox.CONTENT_URI, MESSAGE_PROJECTION,
            "${Telephony.Sms.DATE} < ? AND ${Telephony.Sms.DATE} >= ? AND ($like)",
            arrayOf(until.toString(), since.toString()) + patterns, "${Telephony.Sms.DATE} DESC",
        )?.use { c -> while (c.moveToNext()) out += c.toMessage() }
        return out
    }

    /** Up to [max] incoming messages received before [before], newest first. */
    fun incomingBefore(before: Long, max: Int): List<Message> {
        val out = ArrayList<Message>(max)
        resolver.query(
            Telephony.Sms.Inbox.CONTENT_URI, MESSAGE_PROJECTION,
            "${Telephony.Sms.DATE} < ?", arrayOf(before.toString()), "${Telephony.Sms.DATE} DESC LIMIT $max",
        )?.use { c -> while (c.moveToNext()) out += c.toMessage() }
        return out
    }

    /** Permanent delete, bypassing the recycle bin. */
    fun deleteForever(ids: Collection<Long>) {
        ids.chunked(500).forEach { chunk ->
            resolver.delete(Telephony.Sms.CONTENT_URI, "${Telephony.Sms._ID} IN (${chunk.joinToString(",")})", null)
        }
    }

    private companion object {
        val THREADS_URI: Uri = Uri.parse("content://mms-sms/conversations?simple=true")
        val CANONICAL_URI: Uri = Uri.parse("content://mms-sms/canonical-addresses")
        val MESSAGE_PROJECTION = arrayOf(
            Telephony.Sms._ID,
            Telephony.Sms.THREAD_ID,
            Telephony.Sms.ADDRESS,
            Telephony.Sms.BODY,
            Telephony.Sms.DATE,
            Telephony.Sms.TYPE,
            Telephony.Sms.READ,
            Telephony.Sms.STATUS,
            Telephony.Sms.SUBSCRIPTION_ID,
        )
    }
}
