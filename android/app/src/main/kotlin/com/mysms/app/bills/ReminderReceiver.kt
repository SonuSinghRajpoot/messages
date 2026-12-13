package com.mysms.app.bills

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import com.mysms.app.container
import kotlinx.coroutines.launch

/** Reminder alarm, the Snooze / Mark as paid buttons, and re-planning after boot or clock changes. */
class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val app = context.container
        val billId = intent.getLongExtra(EXTRA_BILL_ID, -1L)
        val pending = goAsync()
        app.appScope.launch {
            try {
                when (intent.action) {
                    ACTION_SNOOZE -> if (billId >= 0) app.bills.snooze(billId)
                    ACTION_PAID -> if (billId >= 0) app.bills.markPaid(billId)
                    // Alarm, boot, time/zone change, app update, exact-alarm permission change.
                    else -> app.bills.runReminders()
                }
            } finally {
                pending.finish()
            }
        }
    }

    companion object {
        const val ACTION_ALARM = "com.mysms.app.BILL_ALARM"
        const val ACTION_SNOOZE = "com.mysms.app.BILL_SNOOZE"
        const val ACTION_PAID = "com.mysms.app.BILL_PAID"
        const val EXTRA_BILL_ID = "bill_id"
    }
}
