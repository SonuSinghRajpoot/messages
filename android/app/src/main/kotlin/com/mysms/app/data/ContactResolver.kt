package com.mysms.app.data

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.ContactsContract
import com.mysms.app.classify.Senders
import java.util.concurrent.ConcurrentHashMap

/** Looks up contact names for phone numbers, with a cache. Works without permission (returns null). */
class ContactResolver(private val context: Context) {
    private val cache = ConcurrentHashMap<String, String>()
    private val misses = ConcurrentHashMap.newKeySet<String>()

    /** Every saved number (last 10 digits) to its contact name, read in one query. */
    @Volatile private var byNumber: Map<String, String>? = null

    private fun numberKey(address: String): String = address.filter { it.isDigit() }.takeLast(10)

    private fun allNames(): Map<String, String> = byNumber ?: synchronized(this) {
        byNumber ?: run {
            val map = HashMap<String, String>()
            runCatching {
                context.contentResolver.query(
                    ContactsContract.CommonDataKinds.Phone.CONTENT_URI,
                    arrayOf(
                        ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME,
                        ContactsContract.CommonDataKinds.Phone.NUMBER,
                    ),
                    null, null, null,
                )?.use { c ->
                    while (c.moveToNext()) {
                        val name = c.getString(0) ?: continue
                        val key = numberKey(c.getString(1) ?: continue)
                        if (key.length >= 6) map.putIfAbsent(key, name)
                    }
                }
            }
            map.also { byNumber = it }
        }
    }

    fun hasPermission(): Boolean =
        context.checkSelfPermission(Manifest.permission.READ_CONTACTS) == PackageManager.PERMISSION_GRANTED

    fun invalidate() {
        cache.clear()
        misses.clear()
        byNumber = null
    }

    fun nameFor(address: String): String? {
        if (address.isBlank() || Senders.isBusiness(address) || !hasPermission()) return null
        cache[address]?.let { return it }
        if (address in misses) return null
        // One bulk read of all contacts instead of a lookup query per number.
        val key = numberKey(address)
        val name = if (key.length >= 6) allNames()[key] else null
        if (name != null) cache[address] = name else misses.add(address)
        return name
    }

    fun displayName(address: String): String =
        if (Senders.isBusiness(address)) Senders.friendlyName(address) else nameFor(address) ?: address

    fun isContact(address: String): Boolean = nameFor(address) != null

    /** The contact's photo thumbnail for a phone number, or null (no permission, no contact or no photo). */
    fun photoFor(address: String): android.graphics.Bitmap? {
        if (address.isBlank() || Senders.isBusiness(address) || !hasPermission()) return null
        return runCatching {
            val uri = Uri.withAppendedPath(ContactsContract.PhoneLookup.CONTENT_FILTER_URI, Uri.encode(address))
            val photo = context.contentResolver.query(
                uri, arrayOf(ContactsContract.PhoneLookup.PHOTO_THUMBNAIL_URI), null, null, null,
            )?.use { c -> if (c.moveToFirst()) c.getString(0) else null } ?: return null
            context.contentResolver.openInputStream(Uri.parse(photo))?.use { android.graphics.BitmapFactory.decodeStream(it) }
        }.getOrNull()
    }

    fun allPhones(): List<ContactPhone> {
        if (!hasPermission()) return emptyList()
        val out = LinkedHashMap<String, ContactPhone>()
        context.contentResolver.query(
            ContactsContract.CommonDataKinds.Phone.CONTENT_URI,
            arrayOf(
                ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME,
                ContactsContract.CommonDataKinds.Phone.NUMBER,
            ),
            null, null,
            "${ContactsContract.CommonDataKinds.Phone.DISPLAY_NAME} COLLATE NOCASE ASC",
        )?.use { c ->
            while (c.moveToNext()) {
                val name = c.getString(0) ?: continue
                val number = c.getString(1) ?: continue
                val key = name + number.filter { it.isDigit() }.takeLast(10)
                out.putIfAbsent(key, ContactPhone(name, number))
            }
        }
        return out.values.toList()
    }
}
