package com.mysms.app.classify

import java.time.LocalDate
import java.time.Month
import java.time.format.TextStyle
import java.util.Locale

enum class TxnStatus { SUCCESS, FAILED, PENDING }

/** Money out, money in, or money back for an earlier spend. */
enum class TxnKind { DEBIT, CREDIT, REFUND }

enum class TxnRail(val label: String) { UPI("UPI"), CARD("Card"), BANK_TRANSFER("Bank transfer"), ATM("ATM"), WALLET("Wallet") }

/** A bank / card transaction read from an SMS. */
data class Transaction(
    val amount: Double,
    /** ISO code: "INR", "USD"... */
    val currency: String,
    val status: TxnStatus,
    val kind: TxnKind,
    val rail: TxnRail?,
    /** Shop or person paid / paying ("Swiggy", "Rakesh Patel"). */
    val merchant: String?,
    val vpa: String?,
    /** UPI reference / UTR / RRN. */
    val utr: String?,
    /** Last digits of the card or account. */
    val account: String?,
    val isCard: Boolean,
    /** "Available balance" after this transaction. */
    val balance: Double?,
    /** Credit card "available limit" after this transaction. */
    val availableLimit: Double?,
)

/** An auto-debit the bank says is coming (UPI Autopay, e-mandate, NACH, SI). */
data class AutoDebit(
    val amount: Double,
    val currency: String,
    val merchant: String?,
    val date: LocalDate?,
    val account: String?,
    val isCard: Boolean,
)

/**
 * Reads transaction details from Indian bank, card and UPI SMS. Patterns come from real messages
 * (HDFC, ICICI, SBI Card, IDFC FIRST, Axis, Kotak, CRED, Flipkart, Zomato...), not guesses.
 */
object TransactionParser {

    private const val CUR = """(?:Rs\.?|INR|₹|USD|EUR|GBP|AED|SGD|AUD|CAD|JPY|\$|€|£)"""
    private val AMOUNT = Regex("""($CUR)\s*\.?\s*\**\s*([\d,]*\d(?:\.\d{1,2})?)""", RegexOption.IGNORE_CASE)

    /** An amount right after these words is a balance or limit, not the transaction. */
    private val NOT_TXN_AMOUNT = Regex(
        """(?:bal(?:ance)?|lmt|limit|o/s|outstanding|due|min\.?)\s*(?:amt\.?|amount)?\s*(?:is|of|:|-)?\s*$""",
        RegexOption.IGNORE_CASE,
    )

    private val FAILED = Regex("""\b(declined|failed|unsuccessful|could\s+not\s+be\s+processed|rejected)\b""", RegexOption.IGNORE_CASE)
    private val REFUND = Regex("""\b(refund(?:ed)?|revers(?:ed|al)|cancelled\s+and\s+refunded|credited\s*/\s*reversed)\b""", RegexOption.IGNORE_CASE)
    private val REFUND_PENDING = Regex("""\b(initiated|will\s+be\s+credited|will\s+reflect)\b""", RegexOption.IGNORE_CASE)

    /** Notices of something that hasn't happened yet, or isn't money moving. */
    private val UPCOMING = Regex(
        """\b(will\s+be\s+(?:auto-?)?debited|to\s+be\s+debited|is\s+due\s+on.{0,80}will\s+be\s+processed|will\s+be\s+processed\s+through|auto-?debited\s+from.{0,60}\bon\b)""",
        RegexOption.IGNORE_CASE,
    )
    private val NOT_MONEY = Regex(
        """\b(mandate\s+is\s+successfully\s+(?:created|revoked)|mandate\s+.{0,30}(?:created|revoked|registered|cancelled)|has\s+been\s+(?:un)?blocked\s+by\s+an\s+amount|opt-?out|e-?mandate\s+set\s+at|you\s+can\s+now|converted\s+(?:in)?to\s+emis?|is\s+due\b|min(?:imum)?\.?\s*(?:amt\.?|amount)?\s*due)""",
        RegexOption.IGNORE_CASE,
    )
    private val MONEY_VERB = Regex(
        """\b(debited|credited|spent|withdrawn|deposited|transferred|refund(?:ed)?|reversed|received|paid|sent|purchase|txn|trxn|transaction|declined|payment)\b""",
        RegexOption.IGNORE_CASE,
    )

    private val CHARGED = Regex("""\b(has\s+been\s+debited|debited\s+(?:to|from)|success(?:ful)?!|txn\s+amt)""", RegexOption.IGNORE_CASE)
    private val SUCCESS = Regex("""\b(success(?:ful|fully)?|txn\s+amt|charged)\b""", RegexOption.IGNORE_CASE)

    private val DEBIT_WORDS = Regex("""\b(debited|spent|withdrawn|paid|purchase|sent|deducted|dr)\b""", RegexOption.IGNORE_CASE)
    private val CREDIT_WORDS = Regex("""\b(credited|received|deposited|cr)\b""", RegexOption.IGNORE_CASE)

    private val ATM = Regex("""\b(atm|cash\s+withdrawal|withdrawn\s+at)\b""", RegexOption.IGNORE_CASE)
    private val UPI = Regex("""\b(upi|vpa|bhim)\b|[\w.-]+@(?:ok\w+|ybl|paytm|axl|ibl|apl|upi|icici|hdfcbank|sbi|axisbank|kotak|yesbank|ptyes|ptsbi|pthdfc|ptaxis|jupiteraxis|fam|slc|waaxis|freecharge|airtel|idfcbank)\b""", RegexOption.IGNORE_CASE)
    private val BANK_TRANSFER = Regex("""\b(neft|imps|rtgs|bbps|bharat\s+bill\s+pay(?:ment\s+system)?|electronic\s+bill\s+pay|nach|ecs)\b""", RegexOption.IGNORE_CASE)
    private val CARD = Regex("""\b(credit\s+card|debit\s+card|card\s*(?:no\.?|ending|xx)|cardmember|cardholder)\b""", RegexOption.IGNORE_CASE)
    private val WALLET = Regex("""\b(wallet|paytm\s+balance|amazon\s+pay\s+balance|upi\s+lite)\b""", RegexOption.IGNORE_CASE)

    private val VPA = Regex("""\b([a-zA-Z0-9][\w.-]{1,}@[a-zA-Z]{2,})\b(?![.\w])""")
    private val UTR = Regex(
        """(?:upi\s*ref(?:\.|erence)?\s*(?:no\.?|number)?|upi\s*[:\-]|info\s*:\s*upi[\-/]|rrn|utr(?:\s*no\.?)?|ref(?:erence)?\.?\s*(?:no\.?|number)|retrieval\s+ref\s+no\.?|transaction\s+(?:id|number))\s*[:.\-]?\s*([A-Z]{0,6}\d{9,22})""",
        RegexOption.IGNORE_CASE,
    )

    /** "card ending 1234", "Card XX1234", "Acct XX123", "A/cX1234", "AC XXXXX123456", "card no ****56". */
    private val ACCOUNT = Regex(
        """\b(card|a/c|acct|account|ac|acc)\b[^.\d]{0,30}?(?:ending\s*(?:with\s*)?|no\.?\s*|number\s*)?[xX*]*\s*(\d{2,6})(?!\d)""",
        RegexOption.IGNORE_CASE,
    )
    private val MASKED = Regex("""[xX*]{2,}(\d{2,6})(?!\d)""")

    private val BALANCE = Regex(
        """(?:avl\.?|avbl\.?|avb\.?|available|aval\.?)\s*(?:bal(?:ance)?|bal\.)\s*(?:is|:|-)?\s*(?:$CUR)\s*\.?\s*([\d,]*\d(?:\.\d{1,2})?)""",
        RegexOption.IGNORE_CASE,
    )
    private val LIMIT = Regex(
        """(?:avl\.?|avbl\.?|available|avail\.?)\s*(?:credit\s+)?(?:lmt|limit)\s*(?:is|:|-)?\s*(?:$CUR)\s*\.?\s*([\d,]*\d(?:\.\d{1,2})?)""",
        RegexOption.IGNORE_CASE,
    )

    private val MERCHANT_PATTERNS = listOf(
        // "towards Merchant Spotify to be debited", "for Audible ID:Yg1…"
        Regex("""\btowards\s+merchant\s+([A-Za-z][\w .&-]{1,30}?)\s+(?:to\s+be|will|is)\b""", RegexOption.IGNORE_CASE),
        Regex("""\bfor\s+([A-Z][\w .&-]{1,25}?)\s+(?:ID|SI|with)\b"""),
        // "for UPI-634512789012-ZOMATO", "Info NEFT-HDFCH0012345-CODETA"
        Regex("""\b(?:UPI|NEFT|IMPS|RTGS)[-/][A-Z0-9]{6,24}[-/]([A-Za-z][\w &]{1,30})""", RegexOption.IGNORE_CASE),
        // "on 12-Dec-26 on GOOGLECLOUD." (ICICI card)
        Regex("""\bon\s+\d{1,2}[-/ ][A-Za-z0-9]{2,3}[-/ ]\d{2,4}\s+on\s+([^.\n]{2,35})""", RegexOption.IGNORE_CASE),
        // "Merchant: GOOGLE", "For Audible Txn Amt"
        Regex("""\bmerchant\s*:?\s+([A-Za-z][\w .&-]{1,30}?)(?:\s*[,.]|\s+description|$)""", RegexOption.IGNORE_CASE),
        Regex("""\bfor\s+([A-Z][\w&-]{1,25})\s+txn\s+amt\b""", RegexOption.IGNORE_CASE),
        // "; SIDDESHWARA KIR credited" / "and swiggy@icici credited"
        Regex("""(?:;|\band)\s+([^;.\n]{2,40}?)\s+credited\b""", RegexOption.IGNORE_CASE),
        // "at AMAZONPAYINDIAPRIVATE on", "at SAMSUNG INDIA ELECTR on"
        Regex("""\bat\s+([A-Za-z0-9][^\n]{1,40}?)(?:\s+(?:on|dated|is|has|was|against|with)\b|\.\s)""", RegexOption.IGNORE_CASE),
        // "towards Disney Hotstar for", "towards NETFLIX,"
        Regex("""\btowards\s+(?:autopay\s+for\s+)?([A-Za-z][^,\n]{1,35}?)\s*(?:for\b|via\b|,|\.|$)""", RegexOption.IGNORE_CASE),
        // "reversed by www.myntra.com On", "credited/reversed by IRCTC123 on"
        Regex("""\b(?:reversed|refunded)\s+by\s+([A-Za-z0-9][\w .&-]{1,35}?)\s+on\b""", RegexOption.IGNORE_CASE),
        // "refund of INR 999 from FLIPKART has been"
        Regex("""\bfrom\s+([A-Z][\w .&-]{1,35}?)\s+has\s+been\b"""),
        // "credited with Rs 500 on 12-Dec-26 from ABHISHEK KUMAR."
        Regex("""\bfrom\s+([A-Za-z][A-Za-z .]{1,35}?)\s*(?:\.\s|\.$|,|\s+upi\b|\s+via\b)""", RegexOption.IGNORE_CASE),
        // "purchase @ Apollo Pharmacy.", "FASHNEAR TECHNOLOGIES P refund of Rs 99"
        Regex("""@\s+([A-Z][\w &]{2,30}?)\s*[.,]"""),
        Regex("""^([A-Z][A-Z .&]{2,30}?)\s+refund\s+of\b"""),
        // "for your Flipkart order", "for your Zomato order"
        Regex("""\bfor\s+your\s+([A-Za-z][\w&-]{1,20})\s+order\b""", RegexOption.IGNORE_CASE),
        // "Info: VIN*GOOGLE  T." / "Info:BIL*INFT*...*Family*"
        Regex("""\binfo\s*:?\s*(?:[A-Z]{3}\*)?([A-Za-z][A-Za-z &]{2,30})""", RegexOption.IGNORE_CASE),
    )

    /** Text that names the bank or a channel, never a merchant. */
    private val NOT_MERCHANT = Regex(
        """^(?:will|has|have|been|is|be|loan|flexi|policy|nfs|cms|ach|cash|your|the|you|ur|a/c|acct|account|upi|imps|neft|rtgs|atm|bil|inft|card|credit card|debit card|bank|hdfc bank|icici bank|merchant|pos)\b""",
        RegexOption.IGNORE_CASE,
    )

    fun parse(body: String): Transaction? {
        if (OtpParser.parse(body) != null) return null
        if (UPCOMING.containsMatchIn(body)) return null
        // "Mandate registered" notices aren't money, unless this one says it was charged.
        if (NOT_MONEY.containsMatchIn(body) && !CHARGED.containsMatchIn(body)) return null
        if (!MONEY_VERB.containsMatchIn(body)) return null
        val (currency, amount) = mainAmount(body) ?: return null

        val failed = FAILED.containsMatchIn(body)
        val refund = !failed && REFUND.containsMatchIn(body)
        val kind = when {
            refund -> TxnKind.REFUND
            // "Recharge successful", "AutoPay Success! Txn Amt" are payments made.
            else -> direction(body) ?: if (failed || SUCCESS.containsMatchIn(body)) TxnKind.DEBIT else return null
        }
        val status = when {
            failed -> TxnStatus.FAILED
            refund && REFUND_PENDING.containsMatchIn(body) -> TxnStatus.PENDING
            else -> TxnStatus.SUCCESS
        }
        val (account, isCard) = account(body)
        val vpa = VPA.find(body)?.groupValues?.get(1)?.takeIf { '@' in it && !it.substringAfter('@').contains('.') }
        return Transaction(
            amount = amount,
            currency = currency,
            status = status,
            kind = kind,
            rail = rail(body, vpa),
            merchant = merchant(body) ?: vpa?.let(::vpaName),
            vpa = vpa,
            utr = UTR.find(body)?.groupValues?.get(1),
            account = account,
            isCard = isCard,
            balance = BALANCE.find(body)?.groupValues?.get(1)?.let(::num),
            availableLimit = LIMIT.find(body)?.groupValues?.get(1)?.let(::num),
        )
    }

    /** Balance or credit limit a message reports, with the account it is for. */
    data class Snapshot(val account: String?, val isCard: Boolean, val balance: Double?, val availableLimit: Double?)

    fun snapshot(body: String): Snapshot? {
        if (OtpParser.parse(body) != null) return null
        val balance = BALANCE.find(body)?.groupValues?.get(1)?.let(::num)
        val limit = LIMIT.find(body)?.groupValues?.get(1)?.let(::num)
        if (balance == null && limit == null) return null
        val (account, isCard) = account(body)
        return Snapshot(account, isCard || limit != null, balance, limit)
    }

    /** Coming auto-debits: "will be debited for Rs 649 on 15-Dec towards Autopay for NETFLIX". */
    fun parseAutoDebit(body: String, sent: LocalDate): AutoDebit? {
        if (!UPCOMING.containsMatchIn(body)) return null
        if (Regex("""\b(opt-?out|revoked|cancelled)\b""", RegexOption.IGNORE_CASE).containsMatchIn(body)) return null
        val (currency, amount) = mainAmount(body) ?: return null
        val (account, isCard) = account(body)
        return AutoDebit(amount, currency, merchant(body), date(body, sent), account, isCard)
    }

    private fun mainAmount(body: String): Pair<String, Double>? {
        for (m in AMOUNT.findAll(body)) {
            val before = body.substring(maxOf(0, m.range.first - 24), m.range.first)
            if (NOT_TXN_AMOUNT.containsMatchIn(before)) continue
            val v = num(m.groupValues[2]) ?: continue
            if (v <= 0.0 && !FAILED.containsMatchIn(body)) continue
            return currencyCode(m.groupValues[1]) to v
        }
        return null
    }

    private fun currencyCode(raw: String): String = when (raw.trimEnd('.').uppercase()) {
        "RS", "INR", "₹" -> "INR"
        "$" -> "USD"
        "€" -> "EUR"
        "£" -> "GBP"
        else -> raw.uppercase()
    }

    /** Whichever comes first decides: "Acct debited ...; X credited" is a debit. */
    private fun direction(body: String): TxnKind? {
        val d = DEBIT_WORDS.find(body)?.range?.first
        val c = CREDIT_WORDS.find(body)?.range?.first
        return when {
            d == null && c == null -> null
            c == null -> TxnKind.DEBIT
            d == null -> TxnKind.CREDIT
            d <= c -> TxnKind.DEBIT
            else -> TxnKind.CREDIT
        }
    }

    private fun rail(body: String, vpa: String?): TxnRail? = when {
        ATM.containsMatchIn(body) -> TxnRail.ATM
        WALLET.containsMatchIn(body) -> TxnRail.WALLET
        vpa != null || UPI.containsMatchIn(body) -> TxnRail.UPI
        BANK_TRANSFER.containsMatchIn(body) -> TxnRail.BANK_TRANSFER
        CARD.containsMatchIn(body) -> TxnRail.CARD
        else -> null
    }

    private fun account(body: String): Pair<String?, Boolean> {
        ACCOUNT.find(body)?.let { m ->
            val word = m.groupValues[1].lowercase()
            return m.groupValues[2] to (word == "card")
        }
        val masked = MASKED.find(body) ?: return null to false
        val before = body.substring(maxOf(0, masked.range.first - 30), masked.range.first)
        return masked.groupValues[1] to before.contains("card", ignoreCase = true)
    }

    private fun merchant(body: String): String? {
        for (p in MERCHANT_PATTERNS) {
            val raw = p.find(body)?.groupValues?.get(1) ?: continue
            val clean = cleanName(raw) ?: continue
            if (NOT_MERCHANT.containsMatchIn(clean) || '@' in clean && clean.substringAfter('@').contains('.').not()) {
                if ('@' in clean) return vpaName(clean)
                continue
            }
            return clean
        }
        return null
    }

    /** "SAMSUNG INDIA ELECTR" -> "Samsung India Electr"; drops store codes and trailing ids. */
    private fun cleanName(raw: String): String? {
        var s = raw.replace(Regex("""\s+"""), " ").trim().trim('*', '-', '.', ',', ':')
        s = s.replace(Regex("""^(?:www\.)""", RegexOption.IGNORE_CASE), "")
        s = s.replace(Regex("""\s+(?:IN|IND|INDIA)$"""), "").trim()
        s = s.replace(Regex("""(?:\d+|\*+)\s*$"""), "").trim().trim('*', '-', '.', ',', ':', '(', ')')
        if (s.count(Char::isLetter) < 2) return null
        // Store codes and ids ("Paytmqr2810…", "aael24660o", "64Kbps"), not names.
        if (s.split(' ').any { w -> w.count(Char::isDigit) >= 2 && w.any(Char::isLetter) }) return null
        if (s.length > 32) s = s.take(32).trimEnd()
        val letters = s.filter(Char::isLetter)
        return if (letters.isNotEmpty() && letters.all(Char::isUpperCase)) {
            s.lowercase().split(' ').joinToString(" ") { w -> w.replaceFirstChar(Char::titlecase) }
        } else s
    }

    /** "swiggy.payu@icici" -> "Swiggy". */
    private fun vpaName(vpa: String): String? {
        val handle = vpa.substringBefore('@').substringBefore('.').trim('-', '_')
        // Generated handles ("q123456789", "paytmqr2810…", "gpay-1234") aren't names.
        if (handle.count(Char::isDigit) >= 2 || handle.length < 3 || Regex("""(?i)^(?:q|gpay|paytmqr|bharatpe|upi)\b""").containsMatchIn(handle)) return null
        return cleanName(handle)?.replaceFirstChar(Char::titlecase)
    }

    private fun num(raw: String): Double? = raw.replace(",", "").toDoubleOrNull()

    private val DATE_DMY = Regex("""\b(\d{1,2})[-/ ]([A-Za-z]{3,9}|\d{1,2})[-/ ,]+(\d{2,4})\b""")
    private val DATE_DM = Regex("""\b(\d{1,2})[-/ ]([A-Za-z]{3,9})\b""")

    /** The first date in the text, read as day-month(-year); a missing year is the next one ahead. */
    private val DATE_ISO = Regex("""\b(20\d{2})-(\d{2})-(\d{2})\b""")

    private fun date(body: String, sent: LocalDate): LocalDate? {
        DATE_ISO.find(body)?.let { m ->
            return runCatching { LocalDate.of(m.groupValues[1].toInt(), m.groupValues[2].toInt(), m.groupValues[3].toInt()) }.getOrNull()
        }
        DATE_DMY.find(body)?.let { m ->
            val month = month(m.groupValues[2]) ?: return@let
            var year = m.groupValues[3].toInt()
            if (year < 100) year += 2000
            return runCatching { LocalDate.of(year, month, m.groupValues[1].toInt()) }.getOrNull()
        }
        DATE_DM.find(body)?.let { m ->
            val month = month(m.groupValues[2]) ?: return@let
            val d = runCatching { LocalDate.of(sent.year, month, m.groupValues[1].toInt()) }.getOrNull() ?: return@let
            return if (d.isBefore(sent.minusDays(7))) d.plusYears(1) else d
        }
        return null
    }

    private fun month(raw: String): Int? {
        raw.toIntOrNull()?.let { return it.takeIf { m -> m in 1..12 } }
        val key = raw.take(3).lowercase()
        return Month.entries.firstOrNull { it.getDisplayName(TextStyle.SHORT, Locale.ENGLISH).lowercase() == key }?.value
    }
}
