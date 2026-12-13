package com.mysms.app

import android.content.Context
import com.mysms.app.bills.BillRepository
import com.mysms.app.bills.ReminderScheduler
import com.mysms.app.classify.Category
import com.mysms.app.classify.MissedCallAlert
import com.mysms.app.classify.OtpParser
import com.mysms.app.search.SearchIndex
import com.mysms.app.classify.Classifier
import com.mysms.app.classify.Senders
import com.mysms.app.data.ContactResolver
import com.mysms.app.data.Message
import com.mysms.app.data.RecycleBin
import com.mysms.app.data.SettingsStore
import com.mysms.app.data.SimManager
import com.mysms.app.data.SmsRepository
import com.mysms.app.notify.Notifier
import com.mysms.app.sms.SmsSender
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow

/** Manual dependency container (kept simple instead of Hilt). */
class AppContainer(context: Context) {
    val appScope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
    val settings = SettingsStore(context)
    val contacts = ContactResolver(context)
    val sims = SimManager(context)
    val sms = SmsRepository(context, contacts, ::categorize)
    val recycleBin = RecycleBin(context, settings)
    val notifier = Notifier(context, sms, contacts, settings, sims, ::categorize)
    val sender = SmsSender(context, sms)
    val bills = BillRepository(context, settings, ReminderScheduler(context))
    val search = SearchIndex(context, sms, contacts)
    val money = com.mysms.app.money.Money(sms, ::categorize)


    /** Thread currently open on screen; its incoming messages don't raise notifications. */
    val activeThreadId = MutableStateFlow<Long?>(null)

    private fun isOtp(m: Message) = OtpParser.parse(m.body) != null && categorize(m) == Category.OTP

    /**
     * OTP auto-delete (SPEC.md §8.3): permanently deletes OTPs older than the configured days.
     * Only OTPs received after the feature started are touched; older ones need [deleteOldOtps].
     */
    @Synchronized
    fun purgeOldOtps() {
        val days = settings.otpAutoDeleteDays.value
        if (days <= 0) return
        val cutoff = System.currentTimeMillis() - days * 86_400_000L
        val from = maxOf(settings.otpAutoDeleteFrom, settings.otpCheckedUntil)
        if (cutoff <= from) return
        val ids = sms.incomingBetween(from, cutoff).filter { isOtp(it) && !isKept(it.address) }.map { it.id }
        if (ids.isNotEmpty()) sms.deleteForever(ids)
        settings.otpCheckedUntil = cutoff
    }

    /**
     * Moves carrier missed-call alerts older than the configured days to the Recycle Bin (only
     * those messages; the chats and other messages stay). Off when the setting is 0.
     */
    @Synchronized
    fun purgeMissedCallAlerts() {
        val days = settings.missedCallDeleteDays.value
        if (days <= 0) return
        val cutoff = System.currentTimeMillis() - days * 86_400_000L
        val alerts = sms.incomingMatching(MissedCallAlert.LIKE_FILTERS, cutoff)
            .filter { MissedCallAlert.isAlert(it.body) && !isKept(it.address) }
        if (alerts.isNotEmpty()) recycleBin.move(alerts) { categorize(it) }
    }

    /** OTPs received before auto-delete started, which it leaves alone. */
    fun oldOtps(): List<Long> {
        val days = settings.otpAutoDeleteDays.value.coerceAtLeast(1)
        val until = minOf(settings.otpAutoDeleteFrom, System.currentTimeMillis() - days * 86_400_000L)
        return sms.incomingBetween(0L, until).filter { isOtp(it) && !isKept(it.address) }.map { it.id }
    }

    /** "Never auto-delete" was set for this sender: it wins over every auto-delete rule. */
    fun isKept(address: String): Boolean = Senders.key(address) in settings.keepSenders.value

    fun deleteOldOtps(ids: List<Long>) = sms.deleteForever(ids)

    fun categorize(address: String, body: String): Category =
        Classifier.classify(address, body, contacts.isContact(address), settings.senderOverrides.value)

    fun categorize(message: Message): Category =
        if (message.isIncoming) categorize(message.address, message.body)
        else if (Senders.isPersonalNumber(message.address)) Category.PERSONAL
        else categorize(message.address, message.body)
}
