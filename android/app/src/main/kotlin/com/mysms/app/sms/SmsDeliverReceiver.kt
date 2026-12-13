package com.mysms.app.sms

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony
import android.telephony.SubscriptionManager
import com.mysms.app.classify.Category
import com.mysms.app.classify.OtpParser
import com.mysms.app.container
import kotlinx.coroutines.launch

/** Receives incoming SMS (only delivered to the default SMS app) and stores them. */
class SmsDeliverReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_DELIVER_ACTION) return
        val parts = Telephony.Sms.Intents.getMessagesFromIntent(intent)?.filterNotNull().orEmpty()
        if (parts.isEmpty()) return
        val address = parts[0].displayOriginatingAddress ?: parts[0].originatingAddress ?: return
        val body = parts.joinToString("") { it.displayMessageBody.orEmpty() }
        val dateSent = parts[0].timestampMillis
        val subId = intent.getIntExtra(
            SubscriptionManager.EXTRA_SUBSCRIPTION_INDEX,
            intent.getIntExtra("subscription", SubscriptionManager.INVALID_SUBSCRIPTION_ID),
        )

        val pending = goAsync()
        val app = context.container
        app.appScope.launch {
            try {
                val uri = app.sms.insertIncoming(address, body, dateSent, subId)
                val message = uri?.let { app.sms.loadMessage(it) }
                if (message != null) {
                    runCatching { app.bills.onIncoming(message) }
                    runCatching { app.purgeOldOtps() }
                    runCatching { app.purgeMissedCallAlerts() }
                    val otp = if (app.categorize(message) == Category.OTP) OtpParser.parse(body) else null
                    when {
                        // OTPs always notify, even with the chat open: the code is what you need.
                        otp != null -> app.notifier.notifyOtp(message, otp)
                        app.activeThreadId.value == message.threadId -> app.sms.markThreadRead(message.threadId)
                        else -> app.notifier.notifyThread(message.threadId)
                    }
                }
            } finally {
                pending.finish()
            }
        }
    }
}
