package com.mysms.app.bills

import java.time.LocalDate

enum class BillKind(val label: String) {
    CREDIT_CARD("Credit card"),
    LOAN("Loan EMI"),
    ELECTRICITY("Electricity"),
    MOBILE("Mobile"),
    BROADBAND("Broadband"),
    INSURANCE("Insurance"),
    OTHER("Bill"),
}

enum class Repeat(val label: String, val months: Long) {
    NONE("Doesn't repeat", 0),
    MONTHLY("Monthly", 1),
    QUARTERLY("Quarterly", 3),
    YEARLY("Yearly", 12),
}

/** A bill instance, detected from SMS or added by hand (SPEC.md §10). */
data class Bill(
    val id: Long,
    val biller: String,
    val kind: BillKind,
    val senderKey: String?,
    val accountRef: String?,
    val totalDue: Double?,
    val minDue: Double?,
    val dueEpochDay: Long,
    val paidAmount: Double = 0.0,
    val paidAt: Long? = null,
    val manual: Boolean = false,
    val smsId: Long? = null,
    val smsBody: String? = null,
    val repeat: Repeat = Repeat.NONE,
    val snoozedUntil: Long? = null,
    val paymentSmsIds: Set<Long> = emptySet(),
    /** True when [totalDue] was taken from an earlier message for the same account (this SMS had none). */
    val amountFromEarlier: Boolean = false,
    /** When [amountFromEarlier]: the date of the message the amount came from ("Based on Nov bill"). */
    val amountFromDate: Long? = null,
    val createdAt: Long = System.currentTimeMillis(),
) {
    val isPaid: Boolean get() = paidAt != null
    val dueDate: LocalDate get() = LocalDate.ofEpochDay(dueEpochDay)

    /** What is still owed: total (or minimum) minus payments seen so far. */
    val remaining: Double?
        get() = (totalDue ?: minDue)?.let { (it - paidAmount).coerceAtLeast(0.0) }
}

/** A bill found in an SMS. */
data class ParsedBill(
    val biller: String,
    val kind: BillKind,
    val senderKey: String,
    val accountRef: String?,
    val totalDue: Double?,
    val minDue: Double?,
    val dueDate: LocalDate,
)

/** New amounts for an existing bill (after a refund). */
data class ParsedRevision(val senderKey: String, val accountRef: String?, val totalDue: Double, val minDue: Double?)

/** A payment confirmation found in an SMS. */
data class ParsedPayment(
    val amount: Double,
    val senderKey: String,
    val accountRef: String?,
    val body: String,
)
