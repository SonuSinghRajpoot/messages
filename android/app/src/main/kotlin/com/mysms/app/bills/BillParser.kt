package com.mysms.app.bills

import com.mysms.app.classify.Classifier
import com.mysms.app.classify.Senders
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.util.Locale

/** Finds bills, due dates and payments in Indian bank / biller SMS (SPEC.md §10.1). */
object BillParser {

    fun parseBill(address: String, body: String, messageDate: Long, zone: ZoneId = ZoneId.systemDefault()): ParsedBill? {
        if (!Classifier.isBill(body) || isAutomatic(body)) return null
        val sent = Instant.ofEpochMilli(messageDate).atZone(zone).toLocalDate()
        val due = dueDate(body, sent) ?: return null
        val kind = kind(body, address)
        val total = amountAfter(TOTAL_DUE, body)
        val min = amountAfter(MIN_DUE, body)
        val fallback = if (total == null && min == null) firstAmount(body) else null
        return ParsedBill(
            biller = billerName(address, kind),
            kind = kind,
            senderKey = Senders.key(address),
            accountRef = accountRef(body),
            totalDue = total ?: fallback,
            minDue = min,
            dueDate = due,
        )
    }

    /**
     * Charges that happen on their own (card standing instructions, e-mandates, auto-debit notices)
     * and receipts that only mention "payable" are not bills to remind about.
     */
    fun isAutomatic(body: String): Boolean = AUTOMATIC.containsMatchIn(body)

    /** "Revised total due Rs X, minimum due Rs Y" after a refund: new amounts, no new due date. */
    fun parseRevision(address: String, body: String): ParsedRevision? {
        if (!REVISED.containsMatchIn(body)) return null
        val total = amountAfter(TOTAL_DUE, body) ?: amountAfter(REVISED_TOTAL, body) ?: return null
        return ParsedRevision(Senders.key(address), accountRef(body), total, amountAfter(MIN_DUE, body) ?: amountAfter(REVISED_MIN, body))
    }

    fun parsePayment(address: String, body: String): ParsedPayment? {
        if (!PAYMENT.any { it.containsMatchIn(body) }) return null
        val amount = firstAmount(body) ?: return null
        return ParsedPayment(amount, Senders.key(address), accountRef(body), body)
    }

    fun kind(body: String, address: String = ""): BillKind {
        val b = body.lowercase(Locale.ROOT)
        val header = Senders.header(address)
        return when {
            header in ELECTRICITY_SENDERS -> BillKind.ELECTRICITY
            Regex("""credit\s*card|\bcard\b""").containsMatchIn(b) -> BillKind.CREDIT_CARD
            Regex("""\bemi\b|\bloan\b""").containsMatchIn(b) -> BillKind.LOAN
            Regex("""electricity|\bpower\b|bijli|\bkwh\b|\bunits\b|consumer\s*no|\bca\s*no\b|dear consumer""").containsMatchIn(b) -> BillKind.ELECTRICITY
            Regex("""broadband|fiber|fibre|wi-?fi|internet""").containsMatchIn(b) -> BillKind.BROADBAND
            Regex("""postpaid|mobile bill|\bmobile no""").containsMatchIn(b) -> BillKind.MOBILE
            Regex("""premium|policy|insurance""").containsMatchIn(b) -> BillKind.INSURANCE
            else -> BillKind.OTHER
        }
    }

    fun billerName(address: String, kind: BillKind): String {
        val name = Senders.friendlyName(address)
        return when (kind) {
            BillKind.CREDIT_CARD -> if (name.contains("card", true)) name else "$name Credit Card"
            BillKind.LOAN -> "$name Loan EMI"
            BillKind.INSURANCE -> if (name.contains("insurance", true) || name == "LIC") name else "$name Insurance"
            else -> name
        }
    }

    /** Every masked card/account number in [body] ("XX4821", "ending 4821"), as digits. */
    fun maskedDigits(body: String): List<String> = MASK.findAll(body).map { it.groupValues[1] }.toList()

    fun accountRef(body: String): String? =
        (MASK.find(body) ?: ACCOUNT_NO.find(body))?.groupValues?.get(1)?.takeLast(4)?.let { "••$it" }

    // ---- due dates ----

    private const val MONTHS = "jan|feb|mar|apr|may|jun|jul|aug|sep|sept|oct|nov|dec"
    private val D_MON_Y = Regex("""\b(\d{1,2})(?:st|nd|rd|th)?[\s\-/.]*($MONTHS)[a-z]*[\s\-/.,']*(\d{4}|\d{2}(?!\d))?""", RegexOption.IGNORE_CASE)
    private val MON_D_Y = Regex("""\b($MONTHS)[a-z]*\.?\s+(\d{1,2})(?:st|nd|rd|th)?(?:,?\s*(\d{4}))?""", RegexOption.IGNORE_CASE)
    private val D_M_Y = Regex("""\b(\d{1,2})[\-/.](\d{1,2})[\-/.](\d{4}|\d{2})\b""")
    private val ISO = Regex("""\b(\d{4})-(\d{2})-(\d{2})\b""")
    private val DUE_WORD = Regex("""\b(due(?:\s+date)?|payable\s+(?:by|on|before)|pay\s+by|on\s+or\s+before|before|by|last\s+date)\b""", RegexOption.IGNORE_CASE)

    private data class Found(val date: LocalDate, val start: Int)

    fun dueDate(body: String, sent: LocalDate): LocalDate? {
        val found = mutableListOf<Found>()
        ISO.findAll(body).forEach { m ->
            date(m.groupValues[1].toInt(), m.groupValues[2].toInt(), m.groupValues[3].toInt())?.let { found += Found(it, m.range.first) }
        }
        D_MON_Y.findAll(body).forEach { m ->
            val month = month(m.groupValues[2])
            val day = m.groupValues[1].toInt()
            resolve(day, month, m.groupValues[3], sent)?.let { found += Found(it, m.range.first) }
        }
        MON_D_Y.findAll(body).forEach { m ->
            resolve(m.groupValues[2].toInt(), month(m.groupValues[1]), m.groupValues[3], sent)?.let { found += Found(it, m.range.first) }
        }
        D_M_Y.findAll(body).forEach { m ->
            resolve(m.groupValues[1].toInt(), m.groupValues[2].toInt(), m.groupValues[3], sent)?.let { found += Found(it, m.range.first) }
        }
        if (found.isEmpty()) return null
        val keywords = DUE_WORD.findAll(body).map { it.range.last }.toList()
        // Only a date that follows a due word counts ("due by 15-Dec-26", "payable by 31/10/2026").
        // Other dates are statement, refund or transaction dates.
        return found.mapNotNull { f ->
            keywords.filter { it < f.start && f.start - it <= 45 }.maxOrNull()?.let { f to (f.start - it) }
        }.minByOrNull { it.second }?.first?.date
    }

    private val MONTH_NAMES = listOf("jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec")

    private fun month(name: String): Int = MONTH_NAMES.indexOf(name.lowercase(Locale.ROOT).take(3)) + 1

    private fun date(y: Int, m: Int, d: Int): LocalDate? = runCatching { LocalDate.of(y, m, d) }.getOrNull()

    /** Two-digit years are 20xx; a missing year is the one that puts the date nearest after the SMS. */
    private fun resolve(day: Int, month: Int, year: String, sent: LocalDate): LocalDate? {
        if (month !in 1..12 || day !in 1..31) return null
        if (year.isNotEmpty()) {
            val y = year.toInt().let { if (it < 100) 2000 + it else it }
            return date(y, month, day)
        }
        val thisYear = date(sent.year, month, day) ?: return null
        return if (thisYear.isBefore(sent.minusDays(30))) date(sent.year + 1, month, day) else thisYear
    }

    // ---- amounts ----

    // Banks and LIC sometimes mask the leading digits' padding: "Rs.****8462.40".
    private const val AMT = """(?:Rs\.?|INR|₹)\s*\**\s*([\d,]+(?:\.\d{1,2})?)"""
    private val TOTAL_DUE = Regex(
        """(?:total|tot\.?)\s*(?:amt\.?|amount)?\s*(?:due|payable|outstanding)?\s*(?:is|of|:|-|=)?\s*$AMT""",
        RegexOption.IGNORE_CASE,
    )
    private val MIN_DUE = Regex(
        """min(?:imum)?\.?\s*(?:amt\.?|amount)?\s*(?:due|payable)\s*(?:is|of|:|-|=)?\s*$AMT""",
        RegexOption.IGNORE_CASE,
    )
    private val ANY_AMOUNT = Regex(AMT, RegexOption.IGNORE_CASE)

    private fun amountAfter(re: Regex, body: String): Double? =
        re.find(body)?.groupValues?.get(1)?.replace(",", "")?.toDoubleOrNull()

    fun firstAmount(body: String): Double? =
        ANY_AMOUNT.find(body)?.groupValues?.get(1)?.replace(",", "")?.toDoubleOrNull()

    // Not a mask right after a currency sign: "Rs.****8462.40" is a masked amount, not an account.
    private val MASK = Regex("""(?<!(?:Rs\.?|INR|₹)\s{0,2})(?<![xX*])(?:[xX*]{2,}|ending\s+(?:with\s+|in\s+)?(?:[xX*]+)?)(\d{2,6})\b""", RegexOption.IGNORE_CASE)
    private val ACCOUNT_NO = Regex(
        """\b(?:ca|consumer|account|a/c|acct|loan|policy|pol|k\s*no|bp)\.?\s*(?:no\.?|number|#)?\s*[:.\-]?\s*([0-9]{4,})""",
        RegexOption.IGNORE_CASE,
    )

    private val AUTOMATIC = Regex(
        """standing\s+instruction|e-?mandate|si\s*hub|auto-?debit|auto\s*pay|to\s+be\s+debited|will\s+be\s+debited|will\s+be\s+processed\s+through|\bnach\b|recharge\s+(?:done|successful)|payable\s+by\s+company""",
        RegexOption.IGNORE_CASE,
    )
    private val REVISED = Regex("""\brevised\s+(?:total|amount|outstanding)""", RegexOption.IGNORE_CASE)
    private val REVISED_TOTAL = Regex("""revised\s+total\s*(?:amount)?\s*due\s*(?:is|of|:|-)?\s*$AMT""", RegexOption.IGNORE_CASE)
    private val REVISED_MIN = Regex("""minimum\s+due\s*(?:is|of|:|-)?\s*$AMT""", RegexOption.IGNORE_CASE)

    private val ELECTRICITY_SENDERS = setOf("TATAPW", "BSESRJ", "BSESYM", "ADANIE", "MSEDCL", "TNEBLT", "BESCOM", "CESCLT", "TPDDLT", "UPPCLS", "PSPCLS")

    private val PAYMENT = listOf(
        Regex("""\bpayment\b.{0,60}\b(received|successful|successfully|credited|realised|realized|processed)\b""", RegexOption.IGNORE_CASE),
        Regex("""\b(received|thank(?:s| you) for)\b.{0,30}\bpayment\b""", RegexOption.IGNORE_CASE),
        Regex("""\bbill\s+payment\b.{0,60}\b(successful|success|done|completed)\b""", RegexOption.IGNORE_CASE),
        Regex("""\b(emi|premium)\b.{0,40}\b(received|paid|debited|collected)\b""", RegexOption.IGNORE_CASE),
    )
}
