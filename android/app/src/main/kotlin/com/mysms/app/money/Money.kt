package com.mysms.app.money

import com.mysms.app.classify.Category
import com.mysms.app.classify.Senders
import com.mysms.app.classify.TransactionParser
import com.mysms.app.data.Message
import com.mysms.app.data.SmsRepository
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId

/**
 * Money views built from messages on the phone (nothing leaves it): auto-debits coming up,
 * latest balance / card limit per account, and transactions in date order.
 */
class Money(private val sms: SmsRepository, private val categorize: (Message) -> Category) {
    private val zone: ZoneId get() = ZoneId.systemDefault()

    private fun day(ms: Long): LocalDate = Instant.ofEpochMilli(ms).atZone(zone).toLocalDate()

    /** Auto-debits banks announced for [today]..[today]+[days], soonest first, one per charge. */
    fun autoDebits(days: Int = 7, today: LocalDate = LocalDate.now()): List<Map<String, Any?>> {
        val now = System.currentTimeMillis()
        val since = now - 45L * 86_400_000L
        val seen = HashSet<String>()
        return sms.incomingMatching(UPCOMING_LIKE, now + 60_000, since).mapNotNull { m ->
            val a = TransactionParser.parseAutoDebit(m.body, day(m.date)) ?: return@mapNotNull null
            val date = a.date ?: return@mapNotNull null
            if (date.isBefore(today) || date.isAfter(today.plusDays(days.toLong()))) return@mapNotNull null
            val who = a.merchant ?: Senders.friendlyName(m.address)
            // Banks often send the same reminder twice; keep the newest (messages come newest first).
            if (!seen.add("$who|${a.amount}|$date")) return@mapNotNull null
            mapOf(
                "amount" to a.amount, "currency" to a.currency, "merchant" to who, "dateEpochDay" to date.toEpochDay(),
                "account" to a.account, "isCard" to a.isCard, "bank" to Senders.friendlyName(m.address),
                "smsId" to m.id, "threadId" to m.threadId,
            )
        }.sortedBy { it["dateEpochDay"] as Long }
    }

    /** Latest balance / available limit per bank account or card, from the last 120 days. */
    fun balances(): List<Map<String, Any?>> {
        val now = System.currentTimeMillis()
        val out = LinkedHashMap<String, Map<String, Any?>>()
        for (m in sms.incomingMatching(BALANCE_LIKE, now + 60_000, now - 120L * 86_400_000L)) {
            if (Senders.isPersonalNumber(m.address)) continue
            val s = TransactionParser.snapshot(m.body) ?: continue
            // By bank name, so HDFCBK and HDFCBN reporting the same account give one card.
            val key = Senders.friendlyName(m.address) + "|" + (s.account ?: "")
            if (key in out) continue // newest already kept
            out[key] = mapOf(
                "bank" to Senders.friendlyName(m.address), "account" to s.account, "isCard" to s.isCard,
                "balance" to s.balance, "availableLimit" to s.availableLimit, "date" to m.date,
                "threadId" to m.threadId, "smsId" to m.id,
            )
        }
        return out.values.toList()
    }

    /**
     * Transactions newest first, received before [before] (paging), at most [limit].
     * Scans in windows so a long history doesn't load all at once.
     */
    fun transactions(before: Long?, limit: Int = 60): Map<String, Any?> {
        var cursor = before ?: (System.currentTimeMillis() + 60_000)
        val out = ArrayList<Map<String, Any?>>(limit)
        var scanned = 0
        while (out.size < limit && scanned < 6000) {
            val batch = sms.incomingBefore(cursor, 400)
            if (batch.isEmpty()) { cursor = 0; break }
            for (m in batch) {
                cursor = m.date
                if (out.size >= limit) break
                if (categorize(m) != Category.TRANSACTIONS) continue
                val t = TransactionParser.parse(m.body) ?: continue
                out += mapOf(
                    "id" to m.id, "threadId" to m.threadId, "date" to m.date, "bank" to Senders.friendlyName(m.address),
                    "amount" to t.amount, "currency" to t.currency, "kind" to t.kind.name, "status" to t.status.name,
                    "rail" to t.rail?.name, "merchant" to t.merchant, "vpa" to t.vpa, "utr" to t.utr,
                    "account" to t.account, "isCard" to t.isCard, "balance" to t.balance, "availableLimit" to t.availableLimit,
                )
            }
            scanned += batch.size
        }
        return mapOf("items" to out, "next" to cursor.takeIf { it > 0 })
    }

    /** Transactions received on or after [since] as CSV text (newest first), and how many rows. */
    fun csv(since: Long): Pair<String, Int> {
        val sb = StringBuilder(CSV_HEADER).append("\r\n")
        var cursor = System.currentTimeMillis() + 60_000
        var rows = 0
        val dateFmt = java.time.format.DateTimeFormatter.ofPattern("yyyy-MM-dd")
        val timeFmt = java.time.format.DateTimeFormatter.ofPattern("HH:mm")
        outer@ while (true) {
            val batch = sms.incomingBefore(cursor, 500)
            if (batch.isEmpty()) break
            for (m in batch) {
                cursor = m.date
                if (m.date < since) break@outer
                if (categorize(m) != Category.TRANSACTIONS) continue
                val t = TransactionParser.parse(m.body) ?: continue
                val at = Instant.ofEpochMilli(m.date).atZone(zone)
                listOf(
                    dateFmt.format(at), timeFmt.format(at),
                    t.kind.name.lowercase().replaceFirstChar(Char::uppercase),
                    t.status.name.lowercase().replaceFirstChar(Char::uppercase),
                    "%.2f".format(java.util.Locale.ROOT, t.amount), t.currency,
                    t.merchant.orEmpty(), t.vpa.orEmpty(), t.rail?.label.orEmpty(),
                    Senders.friendlyName(m.address), t.account.orEmpty(), t.utr.orEmpty(),
                    t.balance?.let { "%.2f".format(java.util.Locale.ROOT, it) }.orEmpty(),
                ).joinTo(sb, ",") { cell(it) }
                sb.append("\r\n")
                rows++
            }
        }
        return sb.toString() to rows
    }

    companion object {
        private const val CSV_HEADER = "Date,Time,Type,Status,Amount,Currency,Merchant,UPI ID,Method,Bank,Account,UTR,Balance"

        /**
         * Quotes a CSV cell. Text from an SMS that starts with = + - @ is prefixed with ' so a
         * spreadsheet shows it as text instead of running it as a formula.
         */
        internal fun cell(v: String): String {
            val safe = if (v.isNotEmpty() && v[0] in "=+-@\t\r" && v.toDoubleOrNull() == null) "'$v" else v
            return if (safe.any { it == ',' || it == '"' || it == '\n' || it == '\r' }) "\"" + safe.replace("\"", "\"\"") + "\"" else safe
        }

        private val UPCOMING_LIKE = listOf("%will be debited%", "%will be auto-debited%", "%will be auto debited%", "%will be processed%", "%to be debited%")
        private val BALANCE_LIKE = listOf("%bal%", "%limit%", "%lmt%")
    }
}
