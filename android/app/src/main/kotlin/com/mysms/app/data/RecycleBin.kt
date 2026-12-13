package com.mysms.app.data

import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.provider.Telephony
import com.mysms.app.classify.Category
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

data class BinEntry(
    val id: Long,
    val address: String,
    val body: String,
    val date: Long,
    val type: Int,
    val read: Boolean,
    val subId: Int,
    val group: BinGroup,
    val deletedAt: Long,
)

/**
 * Recycle bin, SPEC.md §13. Deleted messages leave the system SMS database and are kept here
 * until their retention ends; Restore writes them back.
 */
class RecycleBin(context: Context, private val settings: SettingsStore) {
    private val resolver = context.contentResolver
    private val file = File(context.filesDir, "recycle_bin.json")
    private val lock = Any()

    fun entries(): List<BinEntry> = synchronized(lock) { read() }.sortedByDescending { it.deletedAt }

    /** Moves messages to the bin. Returns the new entry ids (for Undo). */
    fun move(messages: List<Message>, categoryOf: (Message) -> Category): List<Long> = synchronized(lock) {
        val now = System.currentTimeMillis()
        val current = read().toMutableList()
        var nextId = (current.maxOfOrNull { it.id } ?: 0L) + 1
        val added = messages.map { m ->
            val group = when (categoryOf(m)) {
                Category.PERSONAL -> BinGroup.PERSONAL
                Category.OTP -> BinGroup.OTP
                else -> BinGroup.OTHER
            }
            BinEntry(nextId++, m.address, m.body, m.date, m.type, m.read, m.subId, group, now)
        }
        current += added
        write(current)
        messages.forEach { m ->
            resolver.delete(Uri.withAppendedPath(Telephony.Sms.CONTENT_URI, m.id.toString()), null, null)
        }
        added.map { it.id }
    }

    fun restore(ids: Collection<Long>) = synchronized(lock) {
        val all = read()
        val (back, keep) = all.partition { it.id in ids }
        back.forEach { e ->
            val type = if (e.type == Telephony.Sms.MESSAGE_TYPE_OUTBOX || e.type == Telephony.Sms.MESSAGE_TYPE_QUEUED) {
                Telephony.Sms.MESSAGE_TYPE_FAILED
            } else e.type
            resolver.insert(Telephony.Sms.CONTENT_URI, ContentValues().apply {
                put(Telephony.Sms.ADDRESS, e.address)
                put(Telephony.Sms.BODY, e.body)
                put(Telephony.Sms.DATE, e.date)
                put(Telephony.Sms.TYPE, type)
                put(Telephony.Sms.READ, if (e.read) 1 else 0)
                put(Telephony.Sms.SEEN, 1)
                put(Telephony.Sms.SUBSCRIPTION_ID, e.subId)
            })
        }
        write(keep)
    }

    fun deleteForever(ids: Collection<Long>) = synchronized(lock) { write(read().filterNot { it.id in ids }) }

    fun purgeExpired(now: Long = System.currentTimeMillis()) = synchronized(lock) {
        val days = settings.binRetentionDays.value
        val all = read()
        val keep = all.filter { now < expiresAt(it, days) }
        if (keep.size != all.size) write(keep)
    }

    /** When [e] is deleted for good; Long.MAX_VALUE when its group is set to Never. */
    fun expiresAt(e: BinEntry, days: Map<BinGroup, Int> = settings.binRetentionDays.value): Long {
        val d = days[e.group] ?: 7
        return if (d <= 0) Long.MAX_VALUE else e.deletedAt + d * 86_400_000L
    }

    private fun read(): List<BinEntry> {
        if (!file.exists()) return emptyList()
        return runCatching {
            val arr = JSONArray(file.readText())
            (0 until arr.length()).map { i ->
                val o = arr.getJSONObject(i)
                BinEntry(
                    id = o.getLong("id"),
                    address = o.getString("address"),
                    body = o.getString("body"),
                    date = o.getLong("date"),
                    type = o.getInt("type"),
                    read = o.getBoolean("read"),
                    subId = o.optInt("subId", -1),
                    group = runCatching { BinGroup.valueOf(o.getString("group")) }.getOrDefault(BinGroup.OTHER),
                    deletedAt = o.getLong("deletedAt"),
                )
            }
        }.getOrDefault(emptyList())
    }

    private fun write(list: List<BinEntry>) {
        val arr = JSONArray()
        list.forEach { e ->
            arr.put(JSONObject().apply {
                put("id", e.id); put("address", e.address); put("body", e.body); put("date", e.date)
                put("type", e.type); put("read", e.read); put("subId", e.subId)
                put("group", e.group.name); put("deletedAt", e.deletedAt)
            })
        }
        val tmp = File(file.parentFile, file.name + ".tmp")
        tmp.writeText(arr.toString())
        tmp.renameTo(file)
    }
}
