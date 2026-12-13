package com.mysms.app.classify

/**
 * Carrier missed-call alerts: "Dear Customer, You have a missed call from +91… The last missed
 * call was at…" and the follow-up "Dear Customer, +91… is now available to take calls.", plus the
 * "<number> tried to call you" form. They often arrive from the caller's own number, so they are
 * matched by text, not sender.
 */
object MissedCallAlert {
    private val PATTERNS = listOf(
        Regex("""\byou\s+have\s+(?:a\s+|\d+\s+)?missed\s+calls?\s+from\b""", RegexOption.IGNORE_CASE),
        Regex("""\b(?:is|are)\s+now\s+available\s+to\s+take\s+calls?\b""", RegexOption.IGNORE_CASE),
        Regex("""\btried\s+to\s+call\s+you\b""", RegexOption.IGNORE_CASE),
    )

    /** Real alerts are short; a long message that quotes the phrase is something else. */
    private const val MAX_LENGTH = 320

    /** SQL LIKE filters that find every candidate (then checked with [isAlert]). */
    val LIKE_FILTERS = listOf("%missed call%", "%available to take call%", "%tried to call you%")

    fun isAlert(body: String): Boolean = body.length <= MAX_LENGTH && PATTERNS.any { it.containsMatchIn(body) }
}
