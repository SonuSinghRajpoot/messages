package com.mysms.app.classify

import com.mysms.app.bills.BillParser
import java.time.Instant
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.util.Locale

/**
 * The inbox's bold summary line for a message the app understands, like an email's subject:
 * "₹2,194.86 refund · Zepto", "OTP for ₹3,883 at Zepto", "Due 19 Dec · ₹8,462".
 * Null when the message isn't one of these, or the parsers aren't sure; the inbox then shows
 * the plain preview.
 */
object MessageSummary {
    private val DAY = DateTimeFormatter.ofPattern("d MMM", Locale.ENGLISH)

    fun of(category: Category, address: String, body: String, date: Long, zone: ZoneId = ZoneId.systemDefault()): String? =
        runCatching {
            when (category) {
                Category.OTP -> otp(body)
                Category.BILLS -> bill(address, body, date, zone) ?: txn(body, date, zone)
                Category.TRANSACTIONS -> txn(body, date, zone)
                else -> null
            }
        }.getOrNull()

    /** The code itself stays out: the inbox shows it on the copy button while it is valid. */
    private fun otp(body: String): String? {
        val o = OtpParser.parse(body) ?: return null
        val merchant = o.merchant?.let(::tidy)
        return when {
            o.amount != null && merchant != null -> "OTP for ${o.amount} at $merchant"
            o.amount != null -> "OTP for ${o.amount}"
            merchant != null -> "OTP for $merchant"
            else -> "One-time password"
        }
    }

    private fun bill(address: String, body: String, date: Long, zone: ZoneId): String? {
        val b = BillParser.parseBill(address, body, date, zone) ?: return null
        val amount = (b.totalDue ?: b.minDue)?.let { money("INR", it) }
        return listOfNotNull("Due ${b.dueDate.format(DAY)}", amount).joinToString(" · ")
    }

    private fun txn(body: String, date: Long, zone: ZoneId): String? {
        val sent = Instant.ofEpochMilli(date).atZone(zone).toLocalDate()
        TransactionParser.parseAutoDebit(body, sent)?.let { a ->
            val on = a.date?.let { " on ${it.format(DAY)}" }.orEmpty()
            return listOfNotNull("${money(a.currency, a.amount)} auto-debit$on", a.merchant?.let(::tidy)).joinToString(" · ")
        }
        val t = TransactionParser.parse(body) ?: return null
        val amount = money(t.currency, t.amount)
        val who = t.merchant?.let(::tidy)
        val what = when {
            t.status == TxnStatus.FAILED -> "$amount failed"
            t.kind == TxnKind.REFUND -> "$amount refund"
            t.kind == TxnKind.CREDIT -> "$amount received"
            else -> "$amount paid"
        }
        val link = when {
            who == null -> null
            t.kind == TxnKind.CREDIT && t.status != TxnStatus.FAILED -> "from $who"
            t.kind == TxnKind.REFUND -> who
            else -> "to $who"
        }
        return listOfNotNull(what, link).joinToString(" · ")
    }

    /** "₹2,194.86", "₹20", "USD 20". */
    fun money(currency: String, v: Double): String {
        val whole = v % 1.0 == 0.0
        if (currency == "INR") {
            // Indian grouping by hand ("1,00,000"), the same on every phone and in tests.
            val rounded = Math.round(v * 100)
            val digits = (rounded / 100).toString()
            val grouped = if (digits.length <= 3) digits else {
                val head = digits.dropLast(3)
                head.reversed().chunked(2).joinToString(",").reversed() + "," + digits.takeLast(3)
            }
            return "₹" + grouped + if (whole) "" else "." + (rounded % 100).toString().padStart(2, '0')
        }
        return "$currency " + if (whole) v.toLong().toString() else String.format(Locale.ENGLISH, "%.2f", v)
    }

    /** "ZEPTO MARKE" -> "Zepto Marke"; leaves mixed-case names alone. */
    private fun tidy(s: String): String {
        val t = s.trim().trimEnd('.', ',')
        if (t.isEmpty() || t.any(Char::isLowerCase)) return t
        return t.lowercase().split(' ').joinToString(" ") { w -> w.replaceFirstChar { it.titlecase(Locale.ENGLISH) } }
    }
}
