package com.mysms.app.sms

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent

/**
 * Android only lets an app become the default SMS app if it declares an MMS receiver.
 * MySMS does not support MMS (see SPEC.md §1), so incoming MMS is ignored.
 */
class MmsReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = Unit
}
