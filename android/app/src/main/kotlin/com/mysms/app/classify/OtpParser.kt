package com.mysms.app.classify

import java.text.NumberFormat
import java.util.Locale

/** Parsed OTP message, SPEC.md §8.1. */
data class OtpInfo(
    val code: String,
    val merchant: String? = null,
    val amount: String? = null,
    val card: String? = null,
    val validityMinutes: Int? = null,
) {
    /** "482 913" — grouped for reading. */
    val displayCode: String
        get() = when (code.length) {
            6 -> code.substring(0, 3) + " " + code.substring(3)
            8 -> code.substring(0, 4) + " " + code.substring(4)
            else -> code
        }
}

object OtpParser {
    private val KEYWORD = Regex(
        """\b(otp|one[\s-]?time[\s-]?pass(?:word|code)?|verification code|verification pin|security code|auth(?:entication)? code|login code|passcode|confirmation code|access code|code is|is your code|your code)\b""",
        RegexOption.IGNORE_CASE,
    )
    private val CANDIDATE = Regex("""(?<![\d₹:/,.])\d{4,8}(?![\d%:/,]|\.\d)""")
    private val CURRENCY_BEFORE = Regex("""(?:rs\.?|inr|₹)\s*$""", RegexOption.IGNORE_CASE)
    private val MASK_BEFORE = Regex("""(?:[xX*]+|ending\s+(?:with\s+|in\s+)?|a/c\s*(?:no\.?\s*)?|card\s*(?:no\.?\s*)?)$""", RegexOption.IGNORE_CASE)

    private val VALIDITY = Regex(
        """valid(?:ity)?\s*(?:for|till|upto|up to|is|:)?\s*(\d{1,3})\s*(min(?:ute)?s?|mins?|m\b|hrs?|hours?|sec(?:ond)?s?)""",
        RegexOption.IGNORE_CASE,
    )
    private val EXPIRES = Regex("""expires?\s*in\s*(\d{1,3})\s*(min(?:ute)?s?|mins?|hrs?|hours?|sec(?:ond)?s?)""", RegexOption.IGNORE_CASE)
    private val AMOUNT = Regex("""(?:Rs\.?|INR|₹)\s*([\d,]+(?:\.\d{1,2})?)""", RegexOption.IGNORE_CASE)
    private val CARD = Regex("""(?:[xX*]{2,}|ending\s+(?:with\s+|in\s+)?)(\d{3,4})\b""", RegexOption.IGNORE_CASE)
    private val MERCHANT_AT = Regex(
        """\bat\s+([A-Za-z0-9][A-Za-z0-9&.'*_\- ]{1,30}?)(?=\s+(?:on|for|is|with|using|valid|via|from|card|dated|at)\b|[.,;:]|\s*$)""",
        RegexOption.IGNORE_CASE,
    )
    private val MERCHANT_LOGIN = Regex(
        """\b(?:log\s?in|sign\s?in|verify|register|registration|account)\s+(?:to|on|into|with|for|at)\s+(?:your\s+)?([A-Za-z0-9][A-Za-z0-9&.'_\- ]{1,24}?)(?=\s+(?:is|on|account|app|and|using|with)\b|[.,;:]|\s*$)""",
        RegexOption.IGNORE_CASE,
    )
    private val MERCHANT_BLOCKLIST = setOf("your", "the", "a", "an", "this", "card", "bank", "account", "mobile", "number", "you")

    fun parse(body: String): OtpInfo? {
        val keyword = KEYWORD.find(body) ?: return null
        val code = CANDIDATE.findAll(body)
            .filterNot { m ->
                val before = body.substring(maxOf(0, m.range.first - 16), m.range.first)
                CURRENCY_BEFORE.containsMatchIn(before) || MASK_BEFORE.containsMatchIn(before)
            }
            .minByOrNull { m ->
                val d = if (m.range.first > keyword.range.last) m.range.first - keyword.range.last
                else keyword.range.first - m.range.last
                d
            }?.value ?: return null

        val validity = (VALIDITY.find(body) ?: EXPIRES.find(body))?.let { m ->
            val n = m.groupValues[1].toIntOrNull() ?: return@let null
            val unit = m.groupValues[2].lowercase(Locale.ROOT)
            when {
                unit.startsWith("h") -> n * 60
                unit.startsWith("s") -> maxOf(1, (n + 59) / 60)
                else -> n
            }
        }

        val amount = AMOUNT.find(body)?.groupValues?.get(1)?.let(::formatRupees)
        val cardDigits = CARD.find(body)?.groupValues?.get(1)
        val card = cardDigits?.let {
            val label = if (Regex("""\bcard\b""", RegexOption.IGNORE_CASE).containsMatchIn(body)) "Card" else "A/c"
            "$label ••$it"
        }
        val merchant = (MERCHANT_AT.find(body) ?: MERCHANT_LOGIN.find(body))
            ?.groupValues?.get(1)?.trim()?.trimEnd('.', '-', '*')
            ?.takeIf { it.lowercase(Locale.ROOT) !in MERCHANT_BLOCKLIST && it.any(Char::isLetter) }
            ?.let(::tidyName)

        return OtpInfo(code, merchant, amount, card, validity)
    }

    /** "2,499.00" -> "₹2,499"; "1250.5" -> "₹1,250.50". */
    fun formatRupees(raw: String): String? {
        val value = raw.replace(",", "").toDoubleOrNull() ?: return null
        val nf = NumberFormat.getNumberInstance(Locale.Builder().setLanguage("en").setRegion("IN").build())
        nf.maximumFractionDigits = 2
        nf.minimumFractionDigits = if (value % 1.0 == 0.0) 0 else 2
        return "₹" + nf.format(value)
    }

    /** "AMAZON PAY" -> "Amazon Pay"; leaves mixed-case names alone. */
    private fun tidyName(name: String): String =
        if (name == name.uppercase(Locale.ROOT)) {
            name.lowercase(Locale.ROOT).split(' ').joinToString(" ") { w -> w.replaceFirstChar { it.titlecase(Locale.ROOT) } }
        } else name
}
