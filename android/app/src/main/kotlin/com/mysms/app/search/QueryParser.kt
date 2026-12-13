package com.mysms.app.search

/** Turns what the user typed into an FTS4 MATCH expression (SPEC.md §12). */
object QueryParser {
    // "₹8,400.50", "Rs. 8400", "INR 8400", "8,400" or plain "8400.00".
    private val AMOUNT_IN_TEXT = Regex("""(?i)(?:₹|rs\.?|inr|usd|eur|gbp|aed|sgd|aud|cad|jpy|\$|€|£)\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)|\b([0-9]{1,3}(?:,[0-9]{2,3})+(?:\.[0-9]{1,2})?|[0-9]+\.[0-9]{2})\b""")
    private val CURRENCY_QUERY = Regex("""(?i)^(?:₹|rs\.?|inr)?\s*([0-9][0-9,]*(?:\.[0-9]{1,2})?)$""")
    private val WORD = Regex("""[\p{L}\p{N}]+""")

    /** Normalised amount, e.g. "8,400.00" -> "a8400", "8,400.50" -> "a8400p50". */
    fun normalizeAmount(raw: String): String? {
        val clean = raw.replace(",", "")
        val whole = clean.substringBefore('.').trimStart('0').ifEmpty { "0" }
        if (whole.length > 12 || whole.any { !it.isDigit() }) return null
        val paise = clean.substringAfter('.', "").trimEnd('0')
        return if (paise.isEmpty()) "a$whole" else "a${whole}p$paise"
    }

    /** Amount tokens for the index. */
    fun amountTokens(body: String): Set<String> =
        AMOUNT_IN_TEXT.findAll(body).mapNotNull { m ->
            normalizeAmount(m.groups[1]?.value ?: m.groups[2]?.value ?: return@mapNotNull null)
        }.toSet()

    /**
     * MATCH expression: every word must match as a prefix (implicit AND); a number also matches the
     * same amount however it was written; [correct] adds near spellings for sender names.
     * Returns null when there is nothing to match.
     */
    fun toMatch(text: String, correct: (String) -> List<String> = { emptyList() }): String? {
        val parts = mutableListOf<String>()
        // Join "rs 8,400" / "₹ 8400" so the amount stays one piece.
        val joined = text.replace(Regex("""(?i)(₹|\brs\.?|\binr)\s+(?=[0-9])"""), "$1")
        for (chunk in joined.trim().split(Regex("""\s+"""))) {
            if (chunk.isEmpty()) continue
            val amount = CURRENCY_QUERY.find(chunk)?.groupValues?.get(1)
            if (amount != null && amount.any(Char::isDigit)) {
                val digits = amount.replace(",", "")
                val norm = normalizeAmount(digits)
                val plain = digits.substringBefore('.').ifEmpty { null }
                val alts = listOfNotNull(
                    norm?.let { if (digits.contains('.')) "amounts:$it" else "amounts:$it*" },
                    plain?.let { "$it*" },
                ).distinct()
                if (alts.isNotEmpty()) parts += alts.joinToString(" OR ")
                continue
            }
            val words = WORD.findAll(chunk.lowercase()).map { it.value }.toList()
            for (w in words) {
                val fixes = correct(w)
                parts += (listOf("$w*") + fixes.map { "sender:$it" }).joinToString(" OR ")
            }
        }
        return parts.takeIf { it.isNotEmpty() }?.joinToString(" ")
    }

    /** Edit distance where swapping two neighbouring letters counts as one edit ("hfdc" -> "hdfc"). */
    fun editDistance(a: String, b: String): Int {
        val d = Array(a.length + 1) { IntArray(b.length + 1) }
        for (i in 0..a.length) d[i][0] = i
        for (j in 0..b.length) d[0][j] = j
        for (i in 1..a.length) for (j in 1..b.length) {
            val cost = if (a[i - 1] == b[j - 1]) 0 else 1
            d[i][j] = minOf(d[i - 1][j] + 1, d[i][j - 1] + 1, d[i - 1][j - 1] + cost)
            if (i > 1 && j > 1 && a[i - 1] == b[j - 2] && a[i - 2] == b[j - 1]) d[i][j] = minOf(d[i][j], d[i - 2][j - 2] + 1)
        }
        return d[a.length][b.length]
    }
}
