package com.mysms.app.search

/** Debit or credit, for the search filter (SPEC.md §12). */
enum class TxnDirection(val label: String) {
    DEBIT("Debit"), CREDIT("Credit");

    companion object {
        private val DEBIT_WORDS = Regex("""(?i)\b(debited|spent|withdrawn|paid|purchase|sent\s+(?:rs|inr|₹)|transferred\s+to|dr\b)""")
        private val CREDIT_WORDS = Regex("""(?i)\b(credited|received|refund(?:ed)?|deposited|cashback|cr\b)""")

        /** Whichever word comes first decides ("debited ... credited to Y" is a debit). */
        fun of(body: String): TxnDirection? {
            val d = DEBIT_WORDS.find(body)?.range?.first
            val c = CREDIT_WORDS.find(body)?.range?.first
            return when {
                d == null && c == null -> null
                c == null -> DEBIT
                d == null -> CREDIT
                d <= c -> DEBIT
                else -> CREDIT
            }
        }
    }
}
