package com.mysms.app.classify

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.time.ZoneId

class MessageSummaryTest {
    private val zone = ZoneId.of("Asia/Kolkata")
    private val dec15 = java.time.LocalDate.of(2026, 12, 15).atStartOfDay(zone).toInstant().toEpochMilli()

    private fun s(cat: Category, body: String, address: String = "AX-BANKIN") = MessageSummary.of(cat, address, body, dec15, zone)

    @Test fun upiDebit() {
        assertEquals(
            "₹85 paid · to Rakesh Patel",
            s(Category.TRANSACTIONS, "ICICI Bank Acct XX123 debited for Rs 85.00 on 12-Jun-26; RAKESH PATEL credited. UPI:634512789012. Call 18002662 for dispute."),
        )
    }

    @Test fun refundKeepsPaise() {
        val r = s(Category.TRANSACTIONS, "Dear user, Refund of Rs 2,194.86 has been processed for your Zepto order ABC123 to your original payment method.")
        assertEquals(true, r?.startsWith("₹2,194.86 refund"))
    }

    @Test fun otpLeavesTheCodeOut() {
        val r = s(Category.OTP, "467774 is One-Time Password for INR 3883.00 transaction towards ZEPTO using ICICI Bank Card XX4821. Valid for 10 mins.")!!
        assertEquals(false, r.contains("467774"))
        assertEquals(true, r.startsWith("OTP for ₹3,883"))
    }

    @Test fun personalMessagesHaveNone() {
        assertNull(s(Category.PERSONAL, "Paid you Rs 500 for dinner", "+919876543210"))
    }

    @Test fun money() {
        assertEquals("₹1,00,000", MessageSummary.money("INR", 100000.0))
        assertEquals("USD 20", MessageSummary.money("USD", 20.0))
    }
}
