package com.mysms.app.bills

import android.Manifest
import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import com.mysms.app.MainActivity
import com.mysms.app.R
import com.mysms.app.classify.OtpParser
import com.mysms.app.notify.Notifier
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit
import java.util.Locale

/** One exact alarm for the earliest upcoming reminder, and the reminder notifications (SPEC.md §10.4). */
class ReminderScheduler(private val context: Context) {
    private val alarms = context.getSystemService(AlarmManager::class.java)
    private val notifications = NotificationManagerCompat.from(context)

    /** [cfgOf] gives each bill's rules, or null for a bill that shouldn't remind. */
    fun schedule(bills: List<Bill>, after: Long, cfgOf: (Bill) -> ReminderConfig?) {
        val next = bills.mapNotNull { b -> cfgOf(b)?.let { ReminderPlanner.next(b, after, it) } }.minOrNull()
        val pi = alarmIntent()
        if (next == null) {
            alarms.cancel(pi)
        } else if (alarms.canScheduleExactAlarms()) {
            alarms.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next, pi)
        } else {
            // Without the "Alarms & reminders" permission Android may deliver this a little late.
            alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, next, pi)
        }
    }

    /** [name]: the user's name for the card or account, shown in place of the biller. */
    fun notify(bill: Bill, name: String? = null) {
        if (context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return
        val n = NotificationCompat.Builder(context, Notifier.CH_BILLS)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle("${name?.takeIf { it.isNotBlank() } ?: bill.biller} · ${dueText(bill)}")
            .setContentText(amountText(bill) + " · Due " + bill.dueDate.format(DateTimeFormatter.ofPattern("d MMM", Locale.getDefault())))
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setGroup(GROUP)
            .setAutoCancel(true)
            .setContentIntent(openBills())
            // Mark as paid (primary) is the rightmost action.
            .addAction(0, "Snooze", action(ReminderReceiver.ACTION_SNOOZE, bill.id))
            .addAction(0, "Mark as paid", action(ReminderReceiver.ACTION_PAID, bill.id))
            .build()
        notifications.notify(notificationId(bill.id), n)
    }

    fun cancelNotification(billId: Long) = notifications.cancel(notificationId(billId))

    private fun notificationId(billId: Long) = 1_800_000_000 + billId.toInt()

    private fun alarmIntent() = PendingIntent.getBroadcast(
        context, 0,
        Intent(context, ReminderReceiver::class.java).setAction(ReminderReceiver.ACTION_ALARM),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    private fun action(action: String, billId: Long) = PendingIntent.getBroadcast(
        context, (billId * 4 + if (action == ReminderReceiver.ACTION_PAID) 1 else 2).toInt(),
        Intent(context, ReminderReceiver::class.java).setAction(action).putExtra(ReminderReceiver.EXTRA_BILL_ID, billId),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    private fun openBills() = PendingIntent.getActivity(
        context, 7,
        Intent(context, MainActivity::class.java).setAction(MainActivity.ACTION_OPEN_BILLS)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP),
        PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
    )

    companion object {
        private const val GROUP = "com.mysms.app.BILLS"

        fun daysUntil(bill: Bill, today: LocalDate = LocalDate.now()): Long = ChronoUnit.DAYS.between(today, bill.dueDate)

        fun dueText(bill: Bill, today: LocalDate = LocalDate.now()): String {
            val d = daysUntil(bill, today)
            return when {
                d > 1 -> "due in $d days"
                d == 1L -> "due tomorrow"
                d == 0L -> "due today"
                d == -1L -> "1 day overdue"
                else -> "${-d} days overdue"
            }
        }

        fun rupees(v: Double): String = OtpParser.formatRupees(v.toString()) ?: "₹$v"

        /** Credit cards show both Total and Min (SPEC.md §10.4). */
        fun amountText(bill: Bill): String {
            if (bill.amountFromEarlier && bill.totalDue != null && bill.paidAmount == 0.0) {
                val what = if (bill.kind == BillKind.INSURANCE) "premium" else "bill"
                return "Last $what ${rupees(bill.totalDue)}"
            }
            val parts = mutableListOf<String>()
            if (bill.paidAmount > 0 && bill.remaining != null) {
                parts += "${rupees(bill.remaining!!)} left"
            } else {
                bill.totalDue?.let { parts += if (bill.minDue != null) "Total ${rupees(it)}" else rupees(it) }
            }
            bill.minDue?.let { parts += "Min ${rupees(it)}" }
            return parts.joinToString(" · ").ifEmpty { "Amount not known" }
        }
    }
}
