package com.mysms.app.notify

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.widget.RemoteViews
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.app.Person
import androidx.core.app.RemoteInput
import com.mysms.app.MainActivity
import com.mysms.app.R
import com.mysms.app.classify.Category
import com.mysms.app.classify.OtpInfo
import com.mysms.app.classify.Senders
import com.mysms.app.data.ContactResolver
import com.mysms.app.data.Message
import com.mysms.app.data.SettingsStore
import com.mysms.app.data.SmsRepository

/** Notification channels per SPEC.md §14, message notifications, and the OTP notification (§8.2). */
class Notifier(
    private val context: Context,
    private val repo: SmsRepository,
    private val contacts: ContactResolver,
    private val settings: SettingsStore,
    private val sims: com.mysms.app.data.SimManager,
    private val categorize: (address: String, body: String) -> Category,
) {
    private val manager = NotificationManagerCompat.from(context)
    private val conversations = ConversationShortcuts(context, contacts)

    fun createChannels() {
        val nm = context.getSystemService(NotificationManager::class.java)
        // Descriptions show under each category in Android's notification settings.
        fun channel(id: String, name: String, importance: Int, description: String) =
            NotificationChannel(id, name, importance).apply { this.description = description }
        nm.createNotificationChannels(
            listOf(
                channel(CH_PERSONAL, "Personal", NotificationManager.IMPORTANCE_HIGH, "Messages from people"),
                channel(
                    CH_TRANSACTIONS, "Transactions", NotificationManager.IMPORTANCE_HIGH,
                    "Payments, debits, credits and bill messages from banks and merchants",
                ),
                channel(CH_OTP, "OTP", NotificationManager.IMPORTANCE_HIGH, "One-time passwords, with a Copy button"),
                channel(CH_BILLS, "Bill reminders", NotificationManager.IMPORTANCE_HIGH, "Reminders before a bill is due"),
                channel(
                    CH_UPDATES, "Updates", NotificationManager.IMPORTANCE_DEFAULT,
                    "Deliveries, bookings, account and service alerts",
                ),
                channel(CH_OFFERS, "Offers", NotificationManager.IMPORTANCE_LOW, "Promotions and marketing messages"),
                channel(CH_SPAM, "Spam", NotificationManager.IMPORTANCE_LOW, "Messages that look like spam or scams"),
                channel(
                    CH_FAILED, "Failed to send", NotificationManager.IMPORTANCE_HIGH,
                    "When a message you sent didn't go through",
                ),
            )
        )
    }

    private fun channelFor(category: Category): String = when (category) {
        Category.PERSONAL -> CH_PERSONAL
        Category.TRANSACTIONS, Category.BILLS -> CH_TRANSACTIONS
        Category.OTP -> CH_OTP
        Category.UPDATES -> CH_UPDATES
        Category.OFFERS -> CH_OFFERS
        Category.SPAM -> CH_SPAM
    }

    /**
     * Chat notification. From people: the last few unread messages (up to [SHOWN_FROM_PEOPLE]),
     * as an Android conversation with the sender's picture. From businesses (banks, shops): only
     * the newest, each new one replacing it. "+N more" counts unread messages not shown. OTPs
     * have their own notification.
     */
    fun notifyThread(threadId: Long, silent: Boolean = false) {
        val messages = repo.unreadIncoming(threadId, limit = 100)
            .filter { categorize(it.address, it.body) != Category.OTP }
        if (messages.isEmpty()) {
            manager.cancel(threadId.toInt())
            return
        }
        val last = messages.last()
        val address = last.address
        val name = contacts.displayName(address)
        val sender = conversations.person(address, name)
        val business = Senders.isBusiness(address)
        val shown = messages.takeLast(if (business) 1 else SHOWN_FROM_PEOPLE)
        val style = NotificationCompat.MessagingStyle(Person.Builder().setName("You").build())
        for (m in shown) style.addMessage(m.body, m.date, sender)
        val earlier = messages.size - shown.size
        val category = categorize(address, last.body)
        // People chats become Android conversations (Conversations section, priority, per-chat settings).
        val shortcut = conversations.publish(threadId, address, sender)

        val builder = NotificationCompat.Builder(context, channelFor(category))
            .setSmallIcon(R.drawable.ic_notification)
            .setStyle(style)
            .setContentTitle(name)
            .setContentText(last.body)
            .setWhen(last.date)
            .setShowWhen(true)
            .setCategory(NotificationCompat.CATEGORY_MESSAGE)
            .setAutoCancel(true)
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setGroup(GROUP_MESSAGES)
            .setContentIntent(openThreadIntent(threadId))
            // A refresh after an action (e.g. Delete) updates quietly; new messages alert.
            .setSilent(silent)
            .apply {
                if (shortcut != null) {
                    setShortcutId(shortcut)
                    setLocusId(androidx.core.content.LocusIdCompat(shortcut))
                }
            }
            // Left to right: Delete, Mark read, Reply (the main action sits nearest the thumb).
            .addAction(deleteMessageAction(last))
            .addAction(markReadAction(threadId))
        if (earlier > 0) builder.setSubText(if (earlier >= 99) "99+ more" else "+$earlier more")

        if (Senders.canReply(address)) builder.addAction(replyAction(threadId))
        post(threadId.toInt(), builder.build())
    }

    /**
     * OTP notification, SPEC.md §8.2: OTP as the title, details below, actions [Delete] [Copy],
     * hidden on the lock screen by default, removed when the OTP expires.
     */
    fun notifyOtp(message: Message, otp: OtpInfo) {
        val sender = contacts.displayName(message.address)
        // Row 2: "₹1,249 from Amazon", the amount in medium weight; falls back to the card,
        // then a safety line.
        val details: CharSequence = when {
            otp.amount != null -> android.text.SpannableStringBuilder().apply {
                append(otp.amount, android.text.style.TypefaceSpan("sans-serif-medium"), 0)
                otp.merchant?.let { append(" from $it") }
            }
            otp.merchant != null -> "For ${otp.merchant}"
            otp.card != null -> otp.card
            else -> "Do not share this code"
        }
        // Row 3: "HDFC Bank · 12:34 am · Airtel" (the SIM's name; "SIM 1" if it has none).
        val time = android.text.format.DateFormat.getTimeFormat(context).format(java.util.Date(message.date))
        val sim = runCatching { sims.activeSims() }.getOrDefault(emptyList()).firstOrNull { it.subId == message.subId }
            ?.let { s -> s.name.ifBlank { s.label } }
        val info = listOfNotNull(sender, time, sim).joinToString(" · ")
        val timeoutMs = (otp.validityMinutes ?: DEFAULT_OTP_MINUTES) * 60_000L
        // Collapsed and heads-up: two rows (code; amount from merchant), which fit the collapsed
        // height. Expanded: all three rows, adding sender, time and SIM.
        val body = otpView(otp, details, info, expanded = false)
        val full = otpView(otp, details, info, expanded = true)

        val id = otpNotificationId(message.id)
        val builder = NotificationCompat.Builder(context, CH_OTP)
            .setSmallIcon(R.drawable.ic_notification)
            // Title and text stay set for the lock screen, Wear OS and accessibility; the visible
            // body is a custom view (Android still draws the icon and the buttons). Sender and time
            // live in the body's third row.
            .setContentTitle(otp.displayCode)
            .setContentText("$details · $sender")
            .setStyle(NotificationCompat.DecoratedCustomViewStyle())
            .setCustomContentView(body)
            .setCustomHeadsUpContentView(body)
            .setCustomBigContentView(full)
            // Header (when expanded): a live countdown to expiry. With a time in the header,
            // Samsung shows it instead of the app name; the send time is already in row 3.
            .setWhen(message.date + timeoutMs)
            .setUsesChronometer(true)
            .setChronometerCountDown(true)
            .setSubText("Do not share · Expires in")
            .setCategory(NotificationCompat.CATEGORY_MESSAGE)
            .setAutoCancel(true)
            .setTimeoutAfter(timeoutMs)
            .setContentIntent(openThreadIntent(message.threadId))
            // Order matters: Copy (primary) is the rightmost action.
            .addAction(otpAction(NotificationActionReceiver.ACTION_DELETE_OTP, "Delete", message, otp, 1))
            .addAction(otpAction(NotificationActionReceiver.ACTION_COPY_OTP, "Copy", message, otp, 2))

        if (settings.hideOtpOnLockScreen.value) {
            builder.setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
                .setPublicVersion(
                    NotificationCompat.Builder(context, CH_OTP)
                        .setSmallIcon(R.drawable.ic_notification)
                        .setContentTitle("OTP from $sender")
                        .setContentText("Unlock to see the code")
                        .build()
                )
        } else {
            builder.setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
        }
        post(id, builder.build())
    }

    private fun otpView(otp: OtpInfo, details: CharSequence, info: String, expanded: Boolean) =
        RemoteViews(context.packageName, R.layout.notification_otp).apply {
            setViewVisibility(R.id.otp_info, if (expanded) android.view.View.VISIBLE else android.view.View.GONE)
            setTextViewText(R.id.otp_code, otp.displayCode)
            setContentDescription(R.id.otp_code, "OTP ${otp.code.toCharArray().joinToString(" ")}")
            setTextViewText(R.id.otp_details, details)
            setTextViewText(R.id.otp_info, info)
        }

    fun cancelOtp(messageId: Long) = manager.cancel(otpNotificationId(messageId))

    fun notifySendFailed(message: Message) {
        val name = contacts.displayName(message.address)
        val n = NotificationCompat.Builder(context, CH_FAILED)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle("Message to $name not sent")
            .setContentText("Tap to open the chat and retry")
            .setAutoCancel(true)
            .setContentIntent(openThreadIntent(message.threadId))
            .build()
        post(FAILED_ID_OFFSET + message.threadId.toInt(), n)
    }

    fun cancel(threadId: Long) {
        manager.cancel(threadId.toInt())
        manager.cancel(FAILED_ID_OFFSET + threadId.toInt())
    }

    private fun post(id: Int, notification: Notification) {
        if (context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return
        manager.notify(id, notification)
    }

    private fun otpNotificationId(messageId: Long) = OTP_ID_OFFSET + (messageId % 100_000_000L).toInt()

    private fun openThreadIntent(threadId: Long): PendingIntent {
        val intent = Intent(context, MainActivity::class.java)
            .setAction(MainActivity.ACTION_OPEN_THREAD)
            .putExtra(MainActivity.EXTRA_THREAD_ID, threadId)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        return PendingIntent.getActivity(
            context, threadId.toInt(), intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
    }

    private fun otpAction(action: String, label: String, message: Message, otp: OtpInfo, slot: Int): NotificationCompat.Action {
        val intent = Intent(context, NotificationActionReceiver::class.java)
            .setAction(action)
            .putExtra(NotificationActionReceiver.EXTRA_MESSAGE_ID, message.id)
            .putExtra(NotificationActionReceiver.EXTRA_THREAD_ID, message.threadId)
            .putExtra(NotificationActionReceiver.EXTRA_CODE, otp.code)
        val pi = PendingIntent.getBroadcast(
            context, otpNotificationId(message.id) * 4 + slot, intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        return NotificationCompat.Action.Builder(0, label, pi).setShowsUserInterface(false).build()
    }

    /** Moves the message shown in the notification to the Recycle Bin. */
    private fun deleteMessageAction(message: Message): NotificationCompat.Action {
        val intent = Intent(context, NotificationActionReceiver::class.java)
            .setAction(NotificationActionReceiver.ACTION_DELETE_MESSAGE)
            .putExtra(NotificationActionReceiver.EXTRA_THREAD_ID, message.threadId)
            .putExtra(NotificationActionReceiver.EXTRA_MESSAGE_ID, message.id)
        val pi = PendingIntent.getBroadcast(
            context, message.threadId.toInt() * 4 + 3, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        return NotificationCompat.Action.Builder(0, "Delete", pi)
            .setSemanticAction(NotificationCompat.Action.SEMANTIC_ACTION_DELETE)
            .setShowsUserInterface(false)
            .build()
    }

    private fun markReadAction(threadId: Long): NotificationCompat.Action {
        val intent = Intent(context, NotificationActionReceiver::class.java)
            .setAction(NotificationActionReceiver.ACTION_MARK_READ)
            .putExtra(NotificationActionReceiver.EXTRA_THREAD_ID, threadId)
        val pi = PendingIntent.getBroadcast(
            context, threadId.toInt() * 4 + 1, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        return NotificationCompat.Action.Builder(0, "Mark read", pi)
            .setSemanticAction(NotificationCompat.Action.SEMANTIC_ACTION_MARK_AS_READ)
            .setShowsUserInterface(false)
            .build()
    }

    private fun replyAction(threadId: Long): NotificationCompat.Action {
        val intent = Intent(context, NotificationActionReceiver::class.java)
            .setAction(NotificationActionReceiver.ACTION_REPLY)
            .putExtra(NotificationActionReceiver.EXTRA_THREAD_ID, threadId)
        // Mutable so the system can attach the typed reply (RemoteInput); the intent is explicit.
        val pi = PendingIntent.getBroadcast(
            context, threadId.toInt() * 4 + 2, intent, PendingIntent.FLAG_MUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val input = RemoteInput.Builder(NotificationActionReceiver.KEY_REPLY).setLabel("Reply").build()
        return NotificationCompat.Action.Builder(0, "Reply", pi)
            .addRemoteInput(input)
            .setAllowGeneratedReplies(true)
            .setSemanticAction(NotificationCompat.Action.SEMANTIC_ACTION_REPLY)
            .setShowsUserInterface(false)
            .build()
    }

    companion object {
        const val CH_PERSONAL = "personal"
        const val CH_TRANSACTIONS = "transactions"
        const val CH_OTP = "otp"
        const val CH_BILLS = "bills"
        const val CH_OFFERS = "offers"
        const val CH_UPDATES = "updates"
        const val CH_SPAM = "spam"
        const val CH_FAILED = "failed"
        private const val GROUP_MESSAGES = "com.mysms.app.MESSAGES"
        private const val FAILED_ID_OFFSET = 1_000_000_000
        private const val OTP_ID_OFFSET = 1_500_000_000

        /** SPEC.md §8.2 [Assumption]: dismiss after 15 min when the SMS states no validity. */
        const val DEFAULT_OTP_MINUTES = 15

        /** Unread messages from a person shown in one notification; older ones count in "+N more". */
        private const val SHOWN_FROM_PEOPLE = 5
    }
}
