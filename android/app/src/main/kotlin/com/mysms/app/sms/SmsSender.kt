package com.mysms.app.sms

import android.app.PendingIntent
import android.content.ContentUris
import android.content.Context
import android.content.Intent
import android.provider.Telephony
import android.telephony.SmsManager
import android.telephony.SubscriptionManager
import com.mysms.app.data.SmsRepository

class SmsSender(private val context: Context, private val repo: SmsRepository) {

    /** Writes the message to the outbox, then sends it. Call off the main thread. */
    fun send(address: String, body: String, subId: Int): Long? {
        val text = body.trim()
        if (address.isBlank() || text.isEmpty()) return null
        val threadId = repo.threadIdFor(address)
        val uri = repo.insertOutgoing(address, text, subId, threadId) ?: return null
        val id = ContentUris.parseId(uri)

        val manager = context.getSystemService(SmsManager::class.java).let {
            if (subId != SubscriptionManager.INVALID_SUBSCRIPTION_ID) it.createForSubscriptionId(subId) else it
        }
        try {
            val parts = manager.divideMessage(text)
            val sent = ArrayList<PendingIntent>(parts.size)
            val delivered = ArrayList<PendingIntent?>(parts.size)
            parts.indices.forEach { i ->
                sent += statusIntent(SmsStatusReceiver.ACTION_SENT, uri, i, parts.size, id)
                delivered += if (i == parts.lastIndex) {
                    statusIntent(SmsStatusReceiver.ACTION_DELIVERED, uri, i, parts.size, id)
                } else null
            }
            if (parts.size == 1) {
                manager.sendTextMessage(address, null, text, sent[0], delivered[0])
            } else {
                manager.sendMultipartTextMessage(address, null, parts, sent, delivered)
            }
        } catch (e: Exception) {
            repo.updateType(uri, Telephony.Sms.MESSAGE_TYPE_FAILED)
        }
        return threadId
    }

    private fun statusIntent(action: String, uri: android.net.Uri, part: Int, parts: Int, id: Long): PendingIntent {
        val intent = Intent(context, SmsStatusReceiver::class.java)
            .setAction(action)
            .setData(uri)
            .putExtra(SmsStatusReceiver.EXTRA_PART, part)
            .putExtra(SmsStatusReceiver.EXTRA_PARTS, parts)
        val requestCode = ((id * 32 + part) * 2 + if (action == SmsStatusReceiver.ACTION_SENT) 0 else 1).toInt()
        return PendingIntent.getBroadcast(
            context, requestCode, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
    }
}
