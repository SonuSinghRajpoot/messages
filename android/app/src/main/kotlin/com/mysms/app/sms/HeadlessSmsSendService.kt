package com.mysms.app.sms

import android.app.Service
import android.content.Intent
import android.os.IBinder
import android.telephony.SubscriptionManager
import android.telephony.TelephonyManager
import com.mysms.app.container
import kotlinx.coroutines.launch

/** Sends quick replies chosen on the incoming-call screen ("Can't talk now", ...). */
class HeadlessSmsSendService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action != TelephonyManager.ACTION_RESPOND_VIA_MESSAGE) {
            stopSelf(startId)
            return START_NOT_STICKY
        }
        val text = intent.getStringExtra(Intent.EXTRA_TEXT).orEmpty()
        val recipients = intent.data?.schemeSpecificPart.orEmpty()
            .substringBefore('?').split(',', ';').map { it.trim() }.filter { it.isNotEmpty() }
        val subId = intent.getIntExtra(
            SubscriptionManager.EXTRA_SUBSCRIPTION_INDEX, SubscriptionManager.getDefaultSmsSubscriptionId(),
        )
        val app = container
        app.appScope.launch {
            try {
                if (text.isNotBlank()) recipients.forEach { app.sender.send(it, text, subId) }
            } finally {
                stopSelf(startId)
            }
        }
        return START_NOT_STICKY
    }
}
