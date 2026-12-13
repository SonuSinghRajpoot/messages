package com.mysms.app.classify

/** Phishing patterns common in India (SPEC.md §11): KYC/PAN expiry, prizes, short links, disconnection threats. */
object ScamDetector {
    private val STRONG = listOf(
        Regex("""\b(kyc|pan|aadhaa?r)\b.{0,50}\b(expir\w*|update|updation|suspend\w*|block\w*|deactivat\w*|verify)\b""", RegexOption.IGNORE_CASE),
        Regex("""\b(won|winner|lottery|lucky draw|prize|congratulations)\b.{0,80}\b(rs|₹|inr|cash|claim|reward)\b""", RegexOption.IGNORE_CASE),
        Regex("""\b(electricity|power|bijli)\b.{0,60}\b(disconnect\w*|cut)\b""", RegexOption.IGNORE_CASE),
        Regex("""\b(part[\s-]?time|work from home|earn)\b.{0,60}\b(daily|per day|rs|₹)\b""", RegexOption.IGNORE_CASE),
        Regex("""\b(account|card|sim)\b.{0,40}\b(will be )?(blocked|suspended|deactivated)\b.{0,60}\b(click|call|link|update)\b""", RegexOption.IGNORE_CASE),
    )

    /**
     * Lures that are risky on their own, link or not (UPI collect, remote-access apps, "digital
     * arrest", TRAI threats). They only raise the warning banner; they never move a message to Spam.
     */
    private val LURES = listOf(
        // UPI collect / QR lures: you never need your PIN or a QR scan to *receive* money.
        Regex("""\b(receive|get|claim|accept)\b.{0,50}\b(money|amount|cashback|refund|payment|rs|₹)\b.{0,60}\b(enter|with)\b.{0,15}\b(upi\s*)?pin\b""", RegexOption.IGNORE_CASE),
        Regex("""\bscan\b.{0,30}\bqr\b.{0,60}\b(receive|get|claim)\b""", RegexOption.IGNORE_CASE),
        // App-install / remote-access lures.
        Regex("""\.apk\b|\b(anydesk|teamviewer|quick\s?support|rustdesk|airdroid)\b""", RegexOption.IGNORE_CASE),
        Regex("""\b(download|install)\b.{0,30}\bapp\b.{0,50}\b(kyc|refund|electricity|bill|account|reward|pan)\b""", RegexOption.IGNORE_CASE),
        // "Digital arrest", courier / customs and TRAI disconnection threats.
        Regex("""\b(digital\s+arrest|cbi|narcotics|customs|fedex|dhl|parcel|courier)\b.{0,80}\b(seized|illegal|drugs|arrest\w*|police|case|fir)\b""", RegexOption.IGNORE_CASE),
        Regex("""\btrai\b.{0,60}\b(disconnect\w*|block\w*|suspend\w*|deactivat\w*)\b""", RegexOption.IGNORE_CASE),
    )

    /** Safety notices that name these tricks to warn about them ("never asks you to install AnyDesk"). */
    private val ADVISORY = Regex(
        """\b(beware|never\s+(asks?|calls?|requests?)|do\s+not|don'?t|fraudulent|be\s+alert)\b|न\s+करें""",
        RegexOption.IGNORE_CASE,
    )

    /** Bank-style debit / credit alert wording ("Rs 4,999 debited from A/c XX1234"). */
    private val BANK_ALERT = Regex(
        """(?:rs\.?|inr|₹)\s*[\d,]+.{0,60}\b(debited|credited)\b.{0,60}\b(a/c|acct|account|card)\b|\b(a/c|acct|account|card)\b.{0,40}\b(debited|credited)\b""",
        RegexOption.IGNORE_CASE,
    )
    private val SHORT_LINK = Regex(
        """\b(bit\.ly|tinyurl\.com|t\.co|goo\.gl|is\.gd|cutt\.ly|rb\.gy|shorturl\.at|tiny\.cc|ow\.ly|s\.id|t\.ly)/\S+""",
        RegexOption.IGNORE_CASE,
    )
    private val ANY_LINK = Regex("""(https?://|www\.)\S+""", RegexOption.IGNORE_CASE)
    private val URGENT = Regex("""\b(urgent|immediately|today|tonight|within 24 ?hrs?|last chance|act now)\b""", RegexOption.IGNORE_CASE)

    /** Strong enough to send a message from an unknown sender straight to Spam. */
    fun isScam(body: String): Boolean {
        val strong = STRONG.count { it.containsMatchIn(body) }
        val shortLink = SHORT_LINK.containsMatchIn(body)
        return strong >= 1 && (shortLink || ANY_LINK.containsMatchIn(body) || URGENT.containsMatchIn(body)) ||
            strong >= 2 || (shortLink && URGENT.containsMatchIn(body))
    }

    /** Show a warning banner and disable links (any sender). */
    fun shouldWarn(body: String): Boolean =
        isScam(body) || (LURES.any { it.containsMatchIn(body) } && !ADVISORY.containsMatchIn(body)) ||
            (STRONG.any { it.containsMatchIn(body) } && (SHORT_LINK.containsMatchIn(body) || ANY_LINK.containsMatchIn(body)))

    /**
     * Also warns on bank-style debit/credit alerts from a personal 10-digit number: banks send
     * those from sender IDs (like AX-HDFCBK), so one from a phone number is a spoof. Only a
     * warning, not Spam, since a friend may write "sent Rs 500 to your account".
     */
    fun shouldWarn(body: String, address: String, isContact: Boolean = false): Boolean =
        shouldWarn(body) || (!isContact && Senders.isPersonalNumber(address) && BANK_ALERT.containsMatchIn(body))
}
