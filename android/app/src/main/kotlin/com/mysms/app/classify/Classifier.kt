package com.mysms.app.classify

import java.util.Locale

/** Inbox categories, SPEC.md §6.2. */
enum class Category(val label: String) {
    PERSONAL("Personal"),
    TRANSACTIONS("Transactions"),
    OTP("OTP"),
    BILLS("Bills"),
    /** Service messages that aren't about money: deliveries, travel, telecom, account notices. */
    UPDATES("Updates"),
    OFFERS("Offers"),
    SPAM("Spam"),
}

/** User decisions that override the rules ("Not spam", "Move to spam"). */
data class SenderOverrides(val spam: Set<String> = emptySet(), val notSpam: Set<String> = emptySet())

/**
 * On-device, rule-based classification (SPEC.md §9.1). Indian DLT sender IDs look like
 * "AX-HDFCBK-S": a 2-letter prefix, a 6-character header and an optional -S/-T/-P/-G suffix.
 */
object Classifier {

    fun classify(address: String, body: String, isContact: Boolean, overrides: SenderOverrides): Category {
        val key = Senders.key(address)
        if (key in overrides.spam) return Category.SPAM
        val notSpam = key in overrides.notSpam

        if (isContact) return Category.PERSONAL
        if (OtpParser.parse(body) != null) return Category.OTP

        if (Senders.isPersonalNumber(address)) {
            return if (!notSpam && ScamDetector.isScam(body)) Category.SPAM else Category.PERSONAL
        }

        // Business / short-code sender.
        if (Senders.isPromotional(address)) return Category.OFFERS
        if (isBill(body)) return Category.BILLS
        val promo = PROMO.containsMatchIn(body)
        val hasAccount = ACCOUNT_MASK.containsMatchIn(body)
        if (isTransaction(body) && (hasAccount || !promo)) return Category.TRANSACTIONS
        if (promo) return Category.OFFERS
        if (!notSpam && !Senders.isDlt(address) && ScamDetector.isScam(body)) return Category.SPAM
        // Other service messages: money-related ones (bank, card, broker, tax) stay in
        // Transactions; the rest (deliveries, travel, telecom...) are Updates.
        return if (hasAccount || FINANCIAL.containsMatchIn(body) || isFinancialSender(address)) Category.TRANSACTIONS
        else Category.UPDATES
    }

    /** A bank or card issuer by its known name ("HDFC Bank", "SBI Card"). */
    private fun isFinancialSender(address: String): Boolean =
        Senders.knownName(Senders.header(address))?.let { FINANCIAL_NAME.containsMatchIn(it) } == true

    private val FINANCIAL_NAME = Regex("""\b(bank|card|sbi|pnb)\b""", RegexOption.IGNORE_CASE)

    /** Words that make a service message about money (accounts, cards, investing, tax). */
    private val FINANCIAL = Regex(
        """\b(a/c|acct|bank(?:ing)?|card|balance|avl\.?\s?bal|upi|neft|imps|rtgs|ifsc|loan|emi|cheque|wallet|""" +
            """credit\s+limit|statement|net\s?banking|beneficiary|payee|fixed\s+deposit|nach|mandate|autopay|""" +
            """demat|mutual\s+funds?|sip|nav|folio|units|redemption|dividend|portfolio|securities|funds?|""" +
            """exchanges?|trades?|cdsl|nsdl|nse|bse|mcx|premium|policy|insurance|income\s+tax|itr|tds|kyc)\b""",
        RegexOption.IGNORE_CASE,
    )

    fun isTransaction(body: String) = AMOUNT.containsMatchIn(body) && TXN_VERB.containsMatchIn(body)

    fun isBill(body: String): Boolean {
        if (PAYMENT_DONE.containsMatchIn(body)) return false
        return BILL.any { it.containsMatchIn(body) }
    }

    internal val AMOUNT = Regex("""(?:Rs\.?|INR|₹|USD|EUR|GBP|AED|SGD|AUD|CAD|JPY|\$|€|£)\s*[\d,]*\d(?:\.\d{1,2})?""", RegexOption.IGNORE_CASE)
    internal val ACCOUNT_MASK = Regex("""(?:[xX*]{2,}\d{3,4}|ending\s+(?:with\s+|in\s+)?\d{4}|a/c\s*(?:no\.?\s*)?\S*\d{3,4})""", RegexOption.IGNORE_CASE)
    private val TXN_VERB = Regex(
        """\b(debited|credited|spent|withdrawn|deposited|transferred|refund(?:ed)?|received|paid|sent|purchase|txn|transaction|upi)\b""",
        RegexOption.IGNORE_CASE,
    )
    private val PAYMENT_DONE = Regex(
        """\b(payment|amount)\b.{0,40}\b(received|successful|successfully|credited)\b|\bthank(?:s| you) for (?:the |your )?payment\b""",
        RegexOption.IGNORE_CASE,
    )
    private val BILL = listOf(
        Regex("""\b(total|min(?:imum)?)\.?\s*(?:amt\.?|amount)?\s*due\b""", RegexOption.IGNORE_CASE),
        Regex("""\bdue\s+(?:on|by|date)\b""", RegexOption.IGNORE_CASE),
        Regex("""\b(bill|statement)\b.{0,60}\b(generated|is due|due|is ready)\b""", RegexOption.IGNORE_CASE),
        Regex("""\b(emi|premium|installment|instalment)\b.{0,50}\bdue\b""", RegexOption.IGNORE_CASE),
        Regex("""\bpay(?:able)?\s+(?:by|before)\b""", RegexOption.IGNORE_CASE),
    )
    private val PROMO = Regex(
        """\b(offer|offers|cashback|discount|sale|coupon|voucher|deal|deals|hurry|limited period|shop now|buy now|apply now|pre-?approved|exclusive|upto|use code)\b|\d+\s*%\s*off""",
        RegexOption.IGNORE_CASE,
    )
}

object Senders {
    /** Indian DLT sender IDs and other alphanumeric senders can't receive replies. */
    fun isBusiness(address: String): Boolean = address.any { it.isLetter() }

    fun canReply(address: String): Boolean = !isBusiness(address)

    fun isPromotional(address: String): Boolean = address.uppercase(Locale.ROOT).endsWith("-P")

    fun isDlt(address: String): Boolean = DLT.matches(address.uppercase(Locale.ROOT))

    /** Real phone numbers (10+ digits). Short codes behave like business senders. */
    fun isPersonalNumber(address: String): Boolean =
        !isBusiness(address) && address.count { it.isDigit() } >= 10

    /** Stable key for per-sender decisions: the DLT header, or the last 10 digits of a number. */
    fun key(address: String): String =
        if (isBusiness(address)) header(address) else address.filter { it.isDigit() }.takeLast(10)

    fun header(address: String): String {
        val parts = address.uppercase(Locale.ROOT).split('-')
        return parts.firstOrNull { it.length == 6 } ?: parts.maxByOrNull { it.length } ?: address
    }

    /** Friendly name for a business sender, e.g. "AX-HDFCBK-S" -> "HDFC Bank". */
    fun friendlyName(address: String): String {
        if (!isBusiness(address)) return address
        val h = header(address)
        return KNOWN[h] ?: h
    }

    /** Known name for a DLT header such as "SBICRD", or null. */
    fun knownName(header: String): String? = KNOWN[header]

    private val DLT = Regex("""^[A-Z]{2}-[A-Z0-9]{6}(?:-[STPG])?$""")

    private val KNOWN = mapOf(
        "HDFCBK" to "HDFC Bank", "HDFCBN" to "HDFC Bank", "HDFCCC" to "HDFC Bank Card",
        "ICICIB" to "ICICI Bank", "ICICIT" to "ICICI Bank", "ICICIO" to "ICICI Bank",
        "SBIINB" to "SBI", "SBIUPI" to "SBI", "SBIPSG" to "SBI", "ATMSBI" to "SBI", "SBMSMS" to "SBI",
        "CBSSBI" to "SBI", "SBIOTP" to "SBI", "SBICRD" to "SBI Card", "SBICAR" to "SBI Card", "MYSBIC" to "SBI Card", "SBIPAY" to "SBI Card",
        "AXISBK" to "Axis Bank", "AXISMR" to "Axis Bank", "KOTAKB" to "Kotak Bank", "KOTAKM" to "Kotak Bank",
        "YESBNK" to "Yes Bank", "IDFCFB" to "IDFC FIRST Bank", "INDUSB" to "IndusInd Bank",
        "PNBSMS" to "PNB", "BOIIND" to "Bank of India", "BOBTXN" to "Bank of Baroda", "BOBSMS" to "Bank of Baroda",
        "CANBNK" to "Canara Bank", "UNIONB" to "Union Bank", "FEDBNK" to "Federal Bank", "AUBANK" to "AU Bank",
        "RBLBNK" to "RBL Bank", "IDBIBK" to "IDBI Bank", "PAYTMB" to "Paytm", "PHONPE" to "PhonePe",
        "GOOGLE" to "Google", "AMAZON" to "Amazon", "AMZNIN" to "Amazon", "FLPKRT" to "Flipkart",
        "SWIGGY" to "Swiggy", "ZOMATO" to "Zomato", "AIRTEL" to "Airtel", "JIOINF" to "Jio", "JIOPAY" to "Jio",
        "VICARE" to "Vi", "IRCTCI" to "IRCTC", "EPFOHO" to "EPFO", "UIDAIG" to "UIDAI", "CREDIN" to "CRED",
        "MYNTRA" to "Myntra", "OLACAB" to "Ola", "UBERIN" to "Uber", "BLINKT" to "Blinkit", "ZEPTON" to "Zepto",
        // Seen on real phones: investing, insurance, lending, delivery, travel, telecom, government.
        "NSESMS" to "NSE", "NSETRA" to "NSE", "NSEIPO" to "NSE", "BSELTD" to "BSE", "CDSLTX" to "CDSL", "CDSLEV" to "CDSL",
        "MCXINS" to "MCX", "QNTAMC" to "Quant Mutual Fund", "IPRUMF" to "ICICI Prudential MF", "HDFCMF" to "HDFC Mutual Fund",
        "GROWWO" to "Groww", "GROWWZ" to "Groww", "ICICIS" to "ICICI Securities", "ICIBNK" to "ICICI Bank", "SBIBNK" to "SBI",
        "ICICIP" to "ICICI Prudential", "HDFCLI" to "HDFC Life", "HDFCGI" to "HDFC ERGO",
        "BFLFIN" to "Bajaj Finance", "NAVIHQ" to "Navi", "NAVILN" to "Navi", "PAYZAP" to "PayZapp", "IPAYTM" to "Paytm",
        "CIBILP" to "CIBIL", "FEDSCP" to "Federal Bank", "INDANE" to "Indane", "EKARTL" to "Ekart", "BLUDRT" to "Blue Dart",
        "XPBEES" to "Xpressbees", "DLHVRY" to "Delhivery", "SFXDEL" to "Shadowfax", "INPOST" to "India Post",
        "CLRTRP" to "Cleartrip", "INDIGO" to "IndiGo", "VISTAR" to "Vistara", "SPICEJ" to "SpiceJet", "IRSMSA" to "IRCTC",
        "BSNLIN" to "BSNL", "JIOSVC" to "Jio", "JIOVOC" to "Jio", "JIONET" to "Jio", "JIOIMP" to "Jio", "AIRINF" to "Airtel",
        "AIROPT" to "Airtel", "IONEMG" to "Tata 1mg", "VONEMG" to "Tata 1mg", "BIGBKT" to "BigBasket", "AJIOIN" to "AJIO",
        "MEESHO" to "Meesho", "TRAIND" to "TRAI", "DOTGOI" to "DoT", "RBISAY" to "RBI", "ADHAAR" to "UIDAI",
        "LICIND" to "LIC", "HDFCLE" to "HDFC Life", "BAJAJF" to "Bajaj Finance", "ICICIL" to "ICICI Lombard", "BSESRJ" to "BSES", "TATAPW" to "Tata Power", "ADANIE" to "Adani Electricity",
    )
}
