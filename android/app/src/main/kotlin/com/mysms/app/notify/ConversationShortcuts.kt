package com.mysms.app.notify

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.RectF
import android.graphics.Shader
import android.graphics.Typeface
import androidx.core.app.Person
import androidx.core.content.LocusIdCompat
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.drawable.IconCompat
import com.mysms.app.MainActivity
import com.mysms.app.classify.Senders
import com.mysms.app.data.ContactResolver

/**
 * Chats with people as Android conversations: a long-lived shortcut per chat, linked from its
 * notification, so Android 16 lists it under Conversations, lets you make it a priority
 * conversation (which also passes Do Not Disturb), and offers per-chat notification settings.
 * Banks, OTPs and other business senders stay ordinary notifications: they aren't conversations.
 */
class ConversationShortcuts(private val context: Context, private val contacts: ContactResolver) {

    fun shortcutId(threadId: Long) = "thread_$threadId"

    /** The sender, with their picture and, for people, a tel: link Do Not Disturb can match to a contact. */
    fun person(address: String, name: String): Person {
        val business = Senders.isBusiness(address)
        return Person.Builder()
            .setName(name)
            .setKey(address)
            .setIcon(IconCompat.createWithBitmap(avatar(address, name, business)))
            .apply { if (!business) setUri("tel:$address") }
            .setImportant(!business && contacts.isContact(address))
            .build()
    }

    /**
     * Publishes (or refreshes) the chat's shortcut and returns its id; null for business
     * senders. Android keeps the most recent ones, so this never grows without limit.
     */
    fun publish(threadId: Long, address: String, person: Person): String? {
        if (Senders.isBusiness(address)) return null
        val id = shortcutId(threadId)
        val intent = Intent(context, MainActivity::class.java)
            .setAction(MainActivity.ACTION_OPEN_THREAD)
            .putExtra(MainActivity.EXTRA_THREAD_ID, threadId)
        val shortcut = ShortcutInfoCompat.Builder(context, id)
            .setShortLabel(person.name ?: address)
            .setLongLived(true)
            .setPerson(person)
            .setIcon(person.icon ?: IconCompat.createWithBitmap(avatar(address, person.name.toString(), false)))
            .setIntent(intent)
            .setLocusId(LocusIdCompat(id))
            .build()
        return runCatching { ShortcutManagerCompat.pushDynamicShortcut(context, shortcut); id }.getOrNull()
    }

    /** The contact photo, else initials on a colour (people, round) or the brand letter on grey (businesses, rounded square), as in the inbox. */
    private fun avatar(address: String, name: String, business: Boolean): Bitmap {
        val size = 192
        val out = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(out)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG)
        if (!business) {
            contacts.photoFor(address)?.let { photo ->
                val scaled = Bitmap.createScaledBitmap(photo, size, size, true)
                paint.shader = BitmapShader(scaled, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP)
                canvas.drawCircle(size / 2f, size / 2f, size / 2f, paint)
                return out
            }
        }
        val (bg, fg) = if (business) {
            Color.parseColor("#E2E8F0") to Color.parseColor("#56657A")
        } else {
            val key = (name.trim().ifEmpty { address }).lowercase()
            PALETTE[Math.floorMod(key.hashCode(), PALETTE.size)]
        }
        paint.color = bg
        if (business) {
            canvas.drawRoundRect(RectF(0f, 0f, size.toFloat(), size.toFloat()), size * 0.3f, size * 0.3f, paint)
        } else {
            canvas.drawCircle(size / 2f, size / 2f, size / 2f, paint)
        }
        val words = name.trim().split(Regex("\\s+")).filter { it.isNotEmpty() && it[0].isLetterOrDigit() }
        val text = when {
            business -> words.firstOrNull()?.take(1)?.uppercase().orEmpty()
            else -> words.take(2).joinToString("") { it.take(1) }.uppercase()
        }
        paint.shader = null
        paint.color = fg
        paint.textAlign = Paint.Align.CENTER
        paint.typeface = Typeface.create(Typeface.DEFAULT, Typeface.BOLD)
        paint.textSize = size * (if (text.length > 1) 0.36f else 0.42f)
        val y = size / 2f - (paint.descent() + paint.ascent()) / 2f
        canvas.drawText(text, size / 2f, y, paint)
        return out
    }

    companion object {
        /** Same pairs, in the same order, as the inbox's people avatars (light theme). */
        private val PALETTE = listOf(
            "#DBEAFE" to "#1E40AF", "#E0E7FF" to "#3730A3", "#D1FAE5" to "#065F46", "#FEF3C7" to "#92400E",
            "#FCE7F3" to "#9D174D", "#EDE9FE" to "#5B21B6", "#CFFAFE" to "#155E75",
        ).map { (b, f) -> Color.parseColor(b) to Color.parseColor(f) }
    }
}
