package com.mysms.app.notify

import android.content.BroadcastReceiver
import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.os.PersistableBundle
import androidx.core.app.RemoteInput
import com.mysms.app.classify.Category
import com.mysms.app.container
import kotlinx.coroutines.launch

class NotificationActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val threadId = intent.getLongExtra(EXTRA_THREAD_ID, -1L)
        val messageId = intent.getLongExtra(EXTRA_MESSAGE_ID, -1L)
        val reply = RemoteInput.getResultsFromIntent(intent)?.getCharSequence(KEY_REPLY)?.toString()

        if (intent.action == ACTION_COPY_OTP) {
            // Clipboard first, on the main thread, so the copy is instant.
            copySensitive(context, intent.getStringExtra(EXTRA_CODE).orEmpty())
        }

        val pending = goAsync()
        val app = context.container
        app.appScope.launch {
            try {
                when (intent.action) {
                    ACTION_MARK_READ -> if (threadId >= 0) {
                        app.sms.markThreadRead(threadId)
                        app.notifier.cancel(threadId)
                    }
                    ACTION_REPLY -> if (threadId >= 0 && !reply.isNullOrBlank()) {
                        val last = app.sms.lastMessage(threadId)
                        val address = last?.address ?: app.sms.addressForThread(threadId)
                        if (address != null) app.sender.send(address, reply, app.sims.preferredSubId(last?.subId))
                        app.sms.markThreadRead(threadId)
                        app.notifier.cancel(threadId)
                    }
                    // Deletes the newest message; the notification then shows any other unread ones, quietly.
                    ACTION_DELETE_MESSAGE -> if (messageId >= 0) {
                        app.sms.loadMessage(messageId)?.let { m -> app.recycleBin.move(listOf(m)) { app.categorize(it) } }
                        if (threadId >= 0) app.notifier.notifyThread(threadId, silent = true)
                    }
                    // Copy keeps the notification until the OTP expires (SPEC.md §8.2).
                    ACTION_COPY_OTP -> if (messageId >= 0) app.sms.markMessageRead(messageId)
                    ACTION_DELETE_OTP -> if (messageId >= 0) {
                        app.sms.loadMessage(messageId)?.let { m -> app.recycleBin.move(listOf(m)) { Category.OTP } }
                        app.notifier.cancelOtp(messageId)
                    }
                }
            } finally {
                pending.finish()
            }
        }
    }

    private fun copySensitive(context: Context, code: String) {
        if (code.isEmpty()) return
        val clip = ClipData.newPlainText("OTP", code).apply {
            description.extras = PersistableBundle().apply { putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true) }
        }
        context.getSystemService(ClipboardManager::class.java).setPrimaryClip(clip)
    }

    companion object {
        const val ACTION_MARK_READ = "com.mysms.app.MARK_READ"
        const val ACTION_REPLY = "com.mysms.app.REPLY"
        const val ACTION_COPY_OTP = "com.mysms.app.COPY_OTP"
        const val ACTION_DELETE_OTP = "com.mysms.app.DELETE_OTP"
        const val ACTION_DELETE_MESSAGE = "com.mysms.app.DELETE_MESSAGE"
        const val EXTRA_THREAD_ID = "thread_id"
        const val EXTRA_MESSAGE_ID = "message_id"
        const val EXTRA_CODE = "code"
        const val KEY_REPLY = "reply"
    }
}
