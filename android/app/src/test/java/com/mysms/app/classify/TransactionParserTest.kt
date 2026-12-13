package com.mysms.app.classify

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.LocalDate

/** Message shapes from real Indian bank / card / UPI SMS, with made-up numbers and names. */
class TransactionParserTest {
    private fun p(s: String) = TransactionParser.parse(s)!!

    @Test fun iciciUpiDebit() {
        val t = p("ICICI Bank Acct XX123 debited for Rs 85.00 on 12-Jun-26; RAKESH PATEL credited. UPI:634512789012. Call 18002662 for dispute. SMS BLOCK 123 to 9215676766.")
        assertEquals(85.0, t.amount, 0.0)
        assertEquals(TxnKind.DEBIT, t.kind)
        assertEquals(TxnStatus.SUCCESS, t.status)
        assertEquals(TxnRail.UPI, t.rail)
        assertEquals("Rakesh Patel", t.merchant)
        assertEquals("634512789012", t.utr)
        assertEquals("123", t.account)
    }

    @Test fun hdfcCardOnUpi() {
        val t = p("Rs 499.00 spent from HDFC Bank Credit Card no ****56 on 08-12-26 to VPA swiggy.payu@ybl (UPI Ref No. 634512789012). Not you? Call on 18002586161 to report")
        assertEquals(TxnRail.UPI, t.rail)
        assertEquals("swiggy.payu@ybl", t.vpa)
        assertEquals("56", t.account)
        assertTrue(t.isCard)
        assertEquals("634512789012", t.utr)
    }

    @Test fun hdfcCardSpendWithBalance() {
        val t = p("ALERT: You've spent Rs.1249.00  on CREDIT Card xx1234 at PAYTM123456 on 2026-12-08:10:20:31.Avl bal - Rs.84210.50, curr o/s - Rs.15789.50.Not you? Call 18002586161.")
        assertEquals(1249.0, t.amount, 0.0)
        assertEquals(TxnRail.CARD, t.rail)
        assertEquals("1234", t.account)
        assertEquals(84210.50, t.balance!!, 0.0)
        assertEquals("Paytm", t.merchant)
    }

    @Test fun cardPaymentReceivedIsCreditWithLimit() {
        val t = p("DEAR CARDMEMBER, PAYMENT OF Rs. 15000.00 RECEIVED TOWARDS YOUR CREDIT CARD ENDING 1234 THROUGH IMPS ON 5-12-2026.YOUR AVAILABLE LIMIT IS RS. 98000.00")
        assertEquals(TxnKind.CREDIT, t.kind)
        assertEquals(15000.0, t.amount, 0.0)
        assertEquals(98000.0, t.availableLimit!!, 0.0)
        assertEquals("1234", t.account)
    }

    @Test fun atmWithdrawal() {
        val t = p("Dear Customer, ICICI Bank Acct XX123 debited with INR 2,000.00 on 12-Feb-26. Info: ATM*S1CWA123*. The Available Balance is INR 23,410.55. Call 18002662 for dispute or SMS BLOCK 123 to 9215676766 .")
        assertEquals(TxnRail.ATM, t.rail)
        assertEquals(2000.0, t.amount, 0.0)
        assertEquals(23410.55, t.balance!!, 0.0)
    }

    @Test fun declined() {
        val t = p("Transaction of Rs.3499.00 Declined on HDFC Bank Credit Card 1234 Reason: Domestic Contactless usage limit lower than amount")
        assertEquals(TxnStatus.FAILED, t.status)
        assertEquals(3499.0, t.amount, 0.0)
        val usd = p("Trxn. of USD20.00 at APPSTORESUBS on 01-12-26 with your credit card ending 4821 was declined as International Online usage is not active on your card.")
        assertEquals(TxnStatus.FAILED, usd.status)
        assertEquals("USD", usd.currency)
        assertEquals(20.0, usd.amount, 0.0)
        assertEquals("Appstoresubs", usd.merchant)
    }

    @Test fun refunds() {
        val r = p("Ur transaction on HDFC Bank CREDIT Card ending 1234 for Rs. 2349.00  has been credited/reversed by INDIANRA1234567 on 2026-11-02:10:11:12")
        assertEquals(TxnKind.REFUND, r.kind)
        assertEquals(TxnStatus.SUCCESS, r.status)
        val pending = p("Refund Processed: Refund of Rs. 349.0 for your Flipkart order of Swiss Beauty is successfully processed to HDFC CREDIT card ending with 1234 and will be credited by Apr 20, 2026.")
        assertEquals(TxnKind.REFUND, pending.kind)
        assertEquals(TxnStatus.PENDING, pending.status)
        assertEquals("Flipkart", pending.merchant)
        val reversal = p("Dear Customer, your ICICI Bank Account XXX123 has been credited with Rs 450.00 on 12-Sep-26 as reversal of transaction with UPI: 634512789012.")
        assertEquals(TxnKind.REFUND, reversal.kind)
    }

    @Test fun incomingCredit() {
        val t = p("Dear Customer, your ICICI Bank Account XX123 has been credited with INR 5,000.00 on 12-FEB-26. Info:BIL*INFT*001234567890*Family*. The Available Balance is INR 28,410.55.")
        assertEquals(TxnKind.CREDIT, t.kind)
        assertEquals(28410.55, t.balance!!, 0.0)
    }

    @Test fun notTransactions() {
        assertNull(TransactionParser.parse("482913 is OTP for txn of Rs 2499 at Amazon. Do not share."))
        assertNull(TransactionParser.parse("Dear Customer, your AutoPay mandate is successfully revoked towards NOV DIGITAL ENT for Rs 299.00, RRN 634512789012-ICICI Bank."))
        assertNull(TransactionParser.parse("Dear Customer, your account has been blocked by an amount of INR 25000.00, against the UPI one-time mandate-ICICI Bank."))
        assertNull(TransactionParser.parse("Your HDFC Bank Credit Card XX1234 statement: Total Amt Due Rs 8,400.00, Min Amt Due Rs 420.00. Due by 15-Dec-26."))
        assertNull(TransactionParser.parse("ICICI Bank SAVINGS Account XX123 will be debited for Rs 649.00 on 15-May-26 towards Autopay for NETFLIX, UPI Mandate"))
    }

    @Test fun autoDebitNotices() {
        val sent = LocalDate.of(2026, 5, 14)
        val a = TransactionParser.parseAutoDebit(
            "ICICI Bank SAVINGS Account XX123 will be debited for Rs 649.00 on 15-May-26 towards Autopay for NETFLIX, UPI Mandate, Unique Mandate Number abc@okaxis", sent)!!
        assertEquals(649.0, a.amount, 0.0)
        assertEquals(LocalDate.of(2026, 5, 15), a.date)
        assertEquals("Netflix", a.merchant)
        assertEquals("123", a.account)
        val card = TransactionParser.parseAutoDebit(
            "Dear Cardholder, your payment of USD 20.00 at Spotify is due on 16/12/2026 and will be processed through your credit card ending 4821 as per e-Mandate (SiHub ID: ABC) registered by you.", LocalDate.of(2026, 12, 13))!!
        assertEquals("USD", card.currency)
        assertEquals(LocalDate.of(2026, 12, 16), card.date)
        assertEquals("Spotify", card.merchant)
        assertTrue(card.isCard)
        val emi = TransactionParser.parseAutoDebit(
            "Your CRED Cash EMI of INR 4,567 towards Home Loan will be auto-debited from your ICICI Bank XXX1234 on 05 Feb, 27. Ensure sufficient balance.", LocalDate.of(2027, 2, 2))!!
        assertEquals(4567.0, emi.amount, 0.0)
        assertEquals(LocalDate.of(2027, 2, 5), emi.date)
        val si = TransactionParser.parseAutoDebit(
            "Payment of INR 1999.00 towards Merchant Spotify to be debited from ICICI Bank Credit Card 4321, as per Standing Instruction Yk1, is due by 11/12/2026.", LocalDate.of(2026, 12, 10))!!
        assertEquals("Spotify", si.merchant)
        assertEquals(LocalDate.of(2026, 12, 11), si.date)
        val hdfc = TransactionParser.parseAutoDebit(
            "Alert: INR.499.00 will be debited on 09/11/2026 from HDFC Bank Card 1234 for Audible ID:Ygp1 Act:https://x.hdfc.bank.in/a", LocalDate.of(2026, 11, 8))!!
        assertEquals("Audible", hdfc.merchant)
        assertEquals(LocalDate.of(2026, 11, 9), hdfc.date)
        assertNull(TransactionParser.parseAutoDebit("Your request to Opt-Out of Auto Debit of USD20.00 due on 16/12/2026 for Spotify has been processed.", sent))
    }
}
