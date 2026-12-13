package com.mysms.app.sms

import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony
import android.telephony.SmsMessage
import com.mysms.app.container
import kotlinx.coroutines.launch

/** Updates a sent message's state: sent / failed / delivered. */
class SmsStatusReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val uri = intent.data ?: return
        val code = resultCode
        val pending = goAsync()
        val app = context.container
        app.appScope.launch {
            try {
                when (intent.action) {
                    ACTION_SENT -> {
                        val part = intent.getIntExtra(EXTRA_PART, 0)
                        val parts = intent.getIntExtra(EXTRA_PARTS, 1)
                        if (code != Activity.RESULT_OK) {
                            app.sms.updateType(uri, Telephony.Sms.MESSAGE_TYPE_FAILED)
                            app.sms.loadMessage(uri)?.let { app.notifier.notifySendFailed(it) }
                        } else if (part == parts - 1) {
                            app.sms.updateType(uri, Telephony.Sms.MESSAGE_TYPE_SENT, onlyIfOutbox = true)
                        }
                    }
                    ACTION_DELIVERED -> {
                        val pdu = intent.getByteArrayExtra("pdu")
                        val format = intent.getStringExtra("format")
                        val status = pdu?.let { SmsMessage.createFromPdu(it, format)?.status }
                        // GSM TP-Status: 0x00-0x1F = delivered, 0x20-0x3F = still trying, >= 0x40 = failed
                        val value = when {
                            status == null -> Telephony.Sms.STATUS_COMPLETE
                            status < 0x20 -> Telephony.Sms.STATUS_COMPLETE
                            status < 0x40 -> Telephony.Sms.STATUS_PENDING
                            else -> Telephony.Sms.STATUS_FAILED
                        }
                        app.sms.updateStatus(uri, value)
                    }
                }
            } finally {
                pending.finish()
            }
        }
    }

    companion object {
        const val ACTION_SENT = "com.mysms.app.SMS_SENT"
        const val ACTION_DELIVERED = "com.mysms.app.SMS_DELIVERED"
        const val EXTRA_PART = "part"
        const val EXTRA_PARTS = "parts"
    }
}
