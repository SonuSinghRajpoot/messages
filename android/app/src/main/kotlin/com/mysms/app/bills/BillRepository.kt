package com.mysms.app.bills

import android.content.Context
import android.provider.Telephony
import androidx.core.content.edit
import com.mysms.app.classify.Senders
import com.mysms.app.data.Message
import com.mysms.app.data.SettingsStore
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import java.time.LocalDate
import java.time.ZoneId

/**
 * Bills and reminders, SPEC.md §10 and §16. Detected bills come from incoming SMS and the
 * first scan; payments mark them paid only when the full amount has been paid.
 */
class BillRepository(
    private val context: Context,
    private val settings: SettingsStore,
    private val scheduler: ReminderScheduler,
) {
    private val store = BillStore(context)
    private val state = context.getSharedPreferences("bills_state", Context.MODE_PRIVATE)
    private val lock = Any()

    private val _bills = MutableStateFlow(store.load())
    val bills: StateFlow<List<Bill>> = _bills.asStateFlow()

    private val accountStore = AccountStore(context)
    private val _accounts = MutableStateFlow(accountStore.load())

    /** Settings the user saved per card or account (name, auto-pay, reminders, stop tracking). */
    val accounts: StateFlow<Map<String, AccountSettings>> = _accounts.asStateFlow()

    fun accountFor(b: Bill): AccountSettings = AccountSettings.lookup(b, _accounts.value)?.second ?: AccountSettings()

    /** Saves [a] for the account [key]; an all-default entry is removed. */
    fun saveAccount(key: String, a: AccountSettings) {
        synchronized(lock) {
            val next = _accounts.value.toMutableMap().apply { if (a.isDefault) remove(key) else put(key, a) }
            accountStore.save(next)
            _accounts.value = next
        }
        // Bills no longer reminding lose any reminder already showing.
        _bills.value.filter { !it.isPaid && !accountFor(it).reminds }.forEach { scheduler.cancelNotification(it.id) }
        refreshReminders()
    }

    /** The reminder rules for [b], or null when its account has reminders off. */
    private fun reminderCfg(b: Bill, base: ReminderConfig): ReminderConfig? {
        val a = accountFor(b)
        if (!a.reminds) return null
        return a.reminder.daysBefore?.let { base.copy(daysBefore = it) } ?: base
    }

    /** 0..1 while the first scan runs, else null. */
    private val _scanProgress = MutableStateFlow<Float?>(null)
    val scanProgress: StateFlow<Float?> = _scanProgress.asStateFlow()

    private fun update(change: (List<Bill>) -> List<Bill>) = synchronized(lock) {
        val next = change(_bills.value)
        if (next != _bills.value) {
            store.save(next)
            _bills.value = next
        }
    }

    private fun nextId(list: List<Bill>) = nextBillId(list)

    // ---------- SMS ----------

    /** Called for each new incoming SMS. */
    fun onIncoming(message: Message) {
        process(message, earliestDue = null)
        refreshReminders()
    }

    /**
     * First scan (SPEC.md §16): every inbox message, oldest first. Reminders are created only for
     * bills due within the last 60 days or later; matching full payments mark them paid.
     */
    private val scanning = java.util.concurrent.atomic.AtomicBoolean(false)

    fun initialScan() {
        if (settings.billScanDone || !scanning.compareAndSet(false, true)) return
        try {
            scan()
        } finally {
            scanning.set(false)
            _scanProgress.value = null
        }
    }

    private fun scan() {
        val earliest = LocalDate.now().minusDays(60).toEpochDay()
        val cursor = context.contentResolver.query(
            Telephony.Sms.Inbox.CONTENT_URI,
            arrayOf(Telephony.Sms._ID, Telephony.Sms.THREAD_ID, Telephony.Sms.ADDRESS, Telephony.Sms.BODY, Telephony.Sms.DATE),
            null, null, "${Telephony.Sms.DATE} ASC",
        ) ?: return
        cursor.use { c ->
            val total = c.count.coerceAtLeast(1)
            var i = 0
            _scanProgress.value = 0f
            while (c.moveToNext()) {
                val m = Message(
                    id = c.getLong(0), threadId = c.getLong(1), address = c.getString(2).orEmpty(),
                    body = c.getString(3).orEmpty(), date = c.getLong(4),
                    type = Telephony.Sms.MESSAGE_TYPE_INBOX, read = true, status = 0, subId = -1,
                )
                process(m, earliest)
                if (++i % 200 == 0) _scanProgress.value = i.toFloat() / total
            }
        }
        _scanProgress.value = null
        settings.setBillScanDone()
        refreshReminders()
    }

    private fun process(m: Message, earliestDue: Long?) {
        if (!m.isIncoming || m.body.isBlank()) return
        BillParser.parseBill(m.address, m.body, m.date)?.let { parsed ->
            if (earliestDue == null || parsed.dueDate.toEpochDay() >= earliestDue) upsert(parsed, m)
            return
        }
        BillParser.parseRevision(m.address, m.body)?.let { applyRevision(it); return }
        BillParser.parsePayment(m.address, m.body)?.let { applyPayment(it, m) }
    }

    private fun upsert(p: ParsedBill, m: Message) = update { list ->
        if (list.any { it.smsId == m.id }) return@update list
        val due = p.dueDate.toEpochDay()
        // Same statement: same biller (banks send from several sender IDs), compatible card/account,
        // and a due date within 3 days.
        val same = list.indexOfFirst {
            !it.manual && (it.senderKey == p.senderKey || it.biller == p.biller) &&
                sameAccount(it.accountRef, p.accountRef) &&
                kotlin.math.abs(it.dueEpochDay - due) <= 3
        }
        if (same >= 0) {
            // A repeat of the same statement / reminder: refresh the amounts.
            list.toMutableList().also {
                val b = it[same]
                it[same] = b.copy(
                    totalDue = p.totalDue ?: b.totalDue, minDue = p.minDue ?: b.minDue,
                    amountFromEarlier = b.amountFromEarlier && p.totalDue == null && p.minDue == null,
                    accountRef = longerRef(b.accountRef, p.accountRef),
                    dueEpochDay = due, smsId = m.id, smsBody = m.body,
                )
            }
        } else {
            // No amount in this SMS (e.g. "next premium will fall due on ..."): use the last amount
            // the same sender gave for the same account, shown as "Last premium ₹…".
            val earlier = if (p.totalDue == null && p.minDue == null) lastKnownAmount(p.senderKey, p.accountRef, m.date) else null
            var out = list + Bill(
                id = nextId(list), biller = p.biller, kind = p.kind, senderKey = p.senderKey,
                accountRef = fullerRef(p.senderKey, p.accountRef), totalDue = p.totalDue ?: earlier?.first, minDue = p.minDue, dueEpochDay = due,
                smsId = m.id, smsBody = m.body, createdAt = m.date, amountFromEarlier = earlier != null,
                amountFromDate = earlier?.second,
            )
            // A payment can arrive before the statement SMS (paid early): apply it now.
            synchronized(unmatched) {
                val it = unmatched.iterator()
                while (it.hasNext()) {
                    val (pay, msg) = it.next()
                    payInto(out, pay, msg)?.let { updated -> out = updated; it.remove() }
                }
            }
            out
        }
    }

    /**
     * The most recent amount due that [senderKey] stated for [accountRef] before [before], read
     * from the inbox (bill messages only, same account). Null without an account to match on.
     */
    /** The last amount the sender gave for this account before [before], and that message's date. */
    private fun lastKnownAmount(senderKey: String?, accountRef: String?, before: Long): Pair<Double, Long>? {
        if (senderKey.isNullOrBlank() || accountRef == null) return null
        val cursor = runCatching {
            context.contentResolver.query(
                Telephony.Sms.Inbox.CONTENT_URI,
                arrayOf(Telephony.Sms.ADDRESS, Telephony.Sms.BODY, Telephony.Sms.DATE),
                "${Telephony.Sms.ADDRESS} LIKE ? AND ${Telephony.Sms.DATE} < ?",
                arrayOf("%$senderKey%", before.toString()),
                "${Telephony.Sms.DATE} DESC LIMIT 80",
            )
        }.getOrNull() ?: return null
        cursor.use { c ->
            while (c.moveToNext()) {
                val parsed = BillParser.parseBill(c.getString(0).orEmpty(), c.getString(1).orEmpty(), c.getLong(2)) ?: continue
                if (parsed.accountRef == null || !sameAccount(parsed.accountRef, accountRef)) continue
                (parsed.totalDue ?: parsed.minDue)?.let { return it to c.getLong(2) }
            }
        }
        return null
    }

    /**
     * Some banks print only 2 digits on the statement SMS ("SBI Credit Card ending XX21") but all
     * 4 on their payment and spend SMS ("credit card ending 4821"). Looks through the same
     * sender's messages for one 4-digit number ending in those digits and uses it; keeps the
     * short form when there is none or more than one (two cards ending in 06).
     */
    private fun fullerRef(senderKey: String?, ref: String?): String? {
        val short = ref?.filter(Char::isDigit) ?: return ref
        if (short.length >= 4 || short.isEmpty() || senderKey.isNullOrBlank()) return ref
        val cursor = runCatching {
            context.contentResolver.query(
                Telephony.Sms.Inbox.CONTENT_URI, arrayOf(Telephony.Sms.BODY),
                "${Telephony.Sms.ADDRESS} LIKE ?", arrayOf("%$senderKey%"),
                "${Telephony.Sms.DATE} DESC LIMIT 300",
            )
        }.getOrNull() ?: return ref
        val found = mutableSetOf<String>()
        cursor.use { c ->
            while (c.moveToNext()) {
                for (d in BillParser.maskedDigits(c.getString(0).orEmpty())) {
                    if (d.length >= 4 && d.endsWith(short)) found += d.takeLast(4)
                }
                if (found.size > 1) return ref
            }
        }
        return found.singleOrNull()?.let { "••$it" } ?: ref
    }

    /** The more specific of two refs to the same account ("••4821" over "••21"). */
    private fun longerRef(a: String?, b: String?): String? {
        if (a == null) return b
        if (b == null || !sameAccount(a, b)) return a
        return if (b.count(Char::isDigit) > a.count(Char::isDigit)) b else a
    }

    private val refTried = java.util.Collections.synchronizedSet(mutableSetOf<Long>())

    /** Widens open bills saved with a 2-digit card ref (see [fullerRef]). */
    fun backfillAccountRefs() {
        val found = bills.value.filter {
            !it.manual && !it.isPaid && (it.accountRef?.count(Char::isDigit) ?: 4) in 1..3 && refTried.add(it.id)
        }.mapNotNull { b -> fullerRef(b.senderKey, b.accountRef)?.takeIf { it != b.accountRef }?.let { b.id to it } }.toMap()
        if (found.isEmpty()) return
        update { list -> list.map { b -> found[b.id]?.let { b.copy(accountRef = it) } ?: b } }
    }

    /** Ids already tried by [backfillAmounts] this run, so each bill is looked up once. */
    private val backfillTried = java.util.Collections.synchronizedSet(mutableSetOf<Long>())

    /** Fills [lastKnownAmount] into open bills saved before that existed (or whose SMS had none). */
    fun backfillAmounts() {
        val todo = bills.value.filter {
            !it.manual && !it.isPaid && it.totalDue == null && it.minDue == null && it.smsBody != null && backfillTried.add(it.id)
        }
        if (todo.isEmpty()) return
        val found = todo.mapNotNull { b ->
            val ref = b.accountRef ?: BillParser.accountRef(b.smsBody!!)
            lastKnownAmount(b.senderKey, ref, b.createdAt.takeIf { it > 0 } ?: System.currentTimeMillis())
                ?.let { b.id to (ref to it) }
        }.toMap()
        if (found.isEmpty()) return
        update { list ->
            list.map { b ->
                val (ref, earlier) = found[b.id] ?: return@map b
                if (b.totalDue != null || b.minDue != null) b
                else b.copy(
                    accountRef = b.accountRef ?: ref, totalDue = earlier.first,
                    amountFromEarlier = true, amountFromDate = earlier.second,
                )
            }
        }
        refreshReminders()
    }

    /** Recent payments that matched no bill yet (kept in memory, newest 30). */
    private val unmatched = ArrayDeque<Pair<ParsedPayment, Message>>()

    private fun applyRevision(r: ParsedRevision) = update { list ->
        val target = list.filter {
            !it.isPaid && !it.manual && it.senderKey == r.senderKey &&
                sameAccount(it.accountRef, r.accountRef)
        }.maxByOrNull { it.dueEpochDay } ?: return@update list
        list.map { if (it.id == target.id) it.copy(totalDue = r.totalDue, minDue = r.minDue ?: it.minDue) else it }
    }

    private fun applyPayment(p: ParsedPayment, m: Message) = update { list ->
        payInto(list, p, m) ?: list.also {
            synchronized(unmatched) {
                unmatched.addLast(p to m)
                if (unmatched.size > 30) unmatched.removeFirst()
            }
        }
    }

    /** The list with the payment applied to its bill, or null when no bill matches. */
    private fun payInto(list: List<Bill>, p: ParsedPayment, m: Message): List<Bill>? {
        val payDay = java.time.Instant.ofEpochMilli(m.date).atZone(ZoneId.systemDefault()).toLocalDate().toEpochDay()
        val candidates = list.filter { b ->
            !b.isPaid && m.id !in b.paymentSmsIds &&
                b.dueEpochDay in (payDay - 40)..(payDay + 45) &&
                matches(b, p) &&
                // After the statement arrived, or an exact amount for an early payment.
                // Otherwise it belongs to the previous cycle.
                (m.date >= b.createdAt - 2 * 86_400_000L || amountMatches(b, p.amount))
        }
        val target = candidates.minByOrNull { kotlin.math.abs(it.dueEpochDay - payDay) } ?: return null
        val paid = target.paidAmount + p.amount
        val full = target.totalDue ?: target.minDue ?: 0.0
        val updated = target.copy(
            paidAmount = paid,
            paymentSmsIds = target.paymentSmsIds + m.id,
            // Only the full amount counts as paid (SPEC.md §10.1); 1% slack for rounding.
            paidAt = if (full > 0 && paid >= full * 0.99) m.date else null,
            snoozedUntil = null,
        )
        return list.map { if (it.id == target.id) updated else it }
    }

    private fun amountMatches(b: Bill, amount: Double): Boolean =
        listOfNotNull(b.totalDue, b.minDue).any { kotlin.math.abs(it - amount) <= maxOf(1.0, it * 0.01) }

    /** "••21" and "••4821" are the same card; an unknown reference matches anything. */
    private fun sameAccount(a: String?, b: String?): Boolean {
        val x = a?.filter(Char::isDigit) ?: return true
        val y = b?.filter(Char::isDigit) ?: return true
        return x.endsWith(y) || y.endsWith(x)
    }

    private fun matches(b: Bill, p: ParsedPayment): Boolean {
        if (b.accountRef != null && p.accountRef != null) return sameAccount(b.accountRef, p.accountRef)
        if (b.senderKey != null && b.senderKey == p.senderKey) return true
        // Same issuer, different sender ID (SBI Card statements come from MYSBIC, payments from SBICRD).
        val issuer = Senders.knownName(p.senderKey)
        if (issuer != null && b.biller.startsWith(issuer)) return true
        // Utility bills are often paid through another app: match by the biller's name.
        if (b.kind == BillKind.CREDIT_CARD || b.kind == BillKind.LOAN) return false
        val name = b.biller.substringBefore(" ").takeIf { it.length >= 3 } ?: return false
        return p.body.contains(name, ignoreCase = true) && p.amount >= (b.remaining ?: Double.MAX_VALUE) * 0.99
    }

    // ---------- user actions ----------

    fun markPaid(id: Long) {
        update { list -> applyMarkPaid(list, id) }
        scheduler.cancelNotification(id)
        refreshReminders()
    }

    fun markUnpaid(id: Long) {
        var removedId: Long? = null
        update { list ->
            val next = applyMarkUnpaid(list, id)
            removedId = list.firstOrNull { old -> next.none { it.id == old.id } }?.id
            next
        }
        removedId?.let { scheduler.cancelNotification(it) }
        refreshReminders()
    }

    fun snooze(id: Long) {
        val until = System.currentTimeMillis() + settings.snoozeMinutes.value * 60_000L
        update { list -> list.map { if (it.id == id) it.copy(snoozedUntil = until) else it } }
        scheduler.cancelNotification(id)
        refreshReminders()
    }

    fun delete(id: Long) {
        update { list -> list.filterNot { it.id == id } }
        scheduler.cancelNotification(id)
        refreshReminders()
    }

    /** Add (id = 0) or edit a bill by hand. */
    fun save(bill: Bill) {
        update { list ->
            if (bill.id == 0L) list + bill.copy(id = nextId(list), manual = true, createdAt = System.currentTimeMillis())
            else list.map { if (it.id == bill.id) bill else it }
        }
        refreshReminders()
    }

    // ---------- reminders ----------

    /** Posts reminders whose time has come since the last check, then sets the next alarm. */
    fun runReminders(now: Long = System.currentTimeMillis()) = synchronized(lock) {
        val last = state.getLong(KEY_LAST_CHECK, now)
        val cfg = settings.reminderConfig.value
        val due = _bills.value.filter { b -> reminderCfg(b, cfg)?.let { ReminderPlanner.dueIn(b, last, now + 30_000, it) } == true }
        due.forEach { scheduler.notify(it, accountFor(it).name) }
        // Fired snoozes are cleared so the regular schedule resumes.
        val fired = due.filter { (it.snoozedUntil ?: Long.MAX_VALUE) <= now + 30_000 }.map { it.id }.toSet()
        if (fired.isNotEmpty()) update { list -> list.map { if (it.id in fired) it.copy(snoozedUntil = null) else it } }
        state.edit { putLong(KEY_LAST_CHECK, now + 30_000) }
        purgeOldPaid(now)
        scheduler.schedule(_bills.value, now + 30_000) { reminderCfg(it, cfg) }
    }

    /** Re-plans the next alarm without posting anything (after edits, settings changes). */
    fun refreshReminders(now: Long = System.currentTimeMillis()) {
        if (!state.contains(KEY_LAST_CHECK)) state.edit { putLong(KEY_LAST_CHECK, now) }
        val cfg = settings.reminderConfig.value
        scheduler.schedule(_bills.value, maxOf(now, state.getLong(KEY_LAST_CHECK, now))) { reminderCfg(it, cfg) }
    }

    /**
     * Deletes bills paid longer ago than Settings → "Keep paid bills" (forever by default).
     * Unpaid bills are never deleted here.
     */
    fun purgeOldPaid(now: Long = System.currentTimeMillis()) {
        val months = settings.keepPaidMonths.value
        if (months <= 0) return
        val cutoff = java.time.Instant.ofEpochMilli(now).atZone(ZoneId.systemDefault()).minusMonths(months.toLong())
            .toInstant().toEpochMilli()
        update { list -> list.filterNot { (it.paidAt ?: Long.MAX_VALUE) < cutoff } }
    }

    companion object {
        private const val KEY_LAST_CHECK = "last_check"

        private fun nextBillId(list: List<Bill>) = (list.maxOfOrNull { it.id } ?: 0L) + 1

        internal fun applyMarkPaid(list: List<Bill>, id: Long, now: Long = System.currentTimeMillis()): List<Bill> {
            val b = list.firstOrNull { it.id == id } ?: return list
            val paid = list.map { if (it.id == id) it.copy(paidAt = now, snoozedUntil = null) else it }
            if (b.repeat == Repeat.NONE) return paid
            val nextDue = b.dueDate.plusMonths(b.repeat.months).toEpochDay()
            val exists = paid.any {
                !it.isPaid && it.biller == b.biller && it.accountRef == b.accountRef && it.dueEpochDay == nextDue
            }
            return if (exists) paid
            else paid + b.copy(
                id = nextBillId(paid),
                dueEpochDay = nextDue,
                paidAt = null,
                paidAmount = 0.0,
                snoozedUntil = null,
                paymentSmsIds = emptySet(),
                createdAt = now,
            )
        }

        /**
         * Reverses [applyMarkPaid] for [id], also removing an untouched next-cycle copy that
         * marking a repeating bill paid had spawned (so Undo doesn't leave a duplicate upcoming bill).
         */
        internal fun applyMarkUnpaid(list: List<Bill>, id: Long): List<Bill> {
            val b = list.firstOrNull { it.id == id } ?: return list
            val spawnedId = if (b.repeat != Repeat.NONE && b.paidAt != null) {
                val nextDue = b.dueDate.plusMonths(b.repeat.months).toEpochDay()
                list.firstOrNull {
                    it.id != b.id &&
                        !it.isPaid &&
                        it.paidAmount == 0.0 &&
                        it.paymentSmsIds.isEmpty() &&
                        it.biller == b.biller &&
                        it.kind == b.kind &&
                        it.accountRef == b.accountRef &&
                        it.repeat == b.repeat &&
                        it.dueEpochDay == nextDue &&
                        it.createdAt == b.paidAt
                }?.id
            } else null
            return list
                .filterNot { it.id == spawnedId }
                .map { if (it.id == id) it.copy(paidAt = null, paidAmount = 0.0) else it }
        }
    }
}
