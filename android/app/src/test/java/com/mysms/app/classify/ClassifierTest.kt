package com.mysms.app.classify

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class OtpParserTest {
    @Test fun cardTransactionOtp() {
        val otp = OtpParser.parse(
            "OTP for txn of Rs 2,499.00 at AMAZON on HDFC Bank card ending 1234 is 482913. Valid for 10 mins. Do not share it with anyone."
        )!!
        assertEquals("482913", otp.code)
        assertEquals("482 913", otp.displayCode)
        assertEquals("₹2,499", otp.amount)
        assertEquals("Card ••1234", otp.card)
        assertEquals("Amazon", otp.merchant)
        assertEquals(10, otp.validityMinutes)
    }

    @Test fun codeFirst() {
        val otp = OtpParser.parse("482913 is your OTP for transaction of INR 1250.50 on ICICI Bank Credit Card XX4521 at Swiggy. Valid till 12:35. Do not share.")!!
        assertEquals("482913", otp.code)
        assertEquals("₹1,250.50", otp.amount)
        assertEquals("Card ••4521", otp.card)
        assertEquals("Swiggy", otp.merchant)
    }

    @Test fun loginOtp() {
        val otp = OtpParser.parse("Your OTP to login to Zomato is 7741. It expires in 5 minutes.")!!
        assertEquals("7741", otp.code)
        assertEquals(5, otp.validityMinutes)
    }

    @Test fun googleStyle() {
        assertEquals("123456", OtpParser.parse("G-123456 is your Google verification code.")!!.code)
    }

    @Test fun ignoresAmountsAndCards() {
        val otp = OtpParser.parse("Rs 5000 debited from A/c XX9876. OTP 3311 for reversal. Valid 3 mins")!!
        assertEquals("3311", otp.code)
    }

    @Test fun notOtp() {
        assertNull(OtpParser.parse("Rs 1250.00 debited from A/c XX4521 on 08-12-26 to VPA swiggy@icici. UPI Ref 634512789012."))
        assertNull(OtpParser.parse("Hey, are we meeting at 1830?"))
    }
}

class ClassifierTest {
    private val none = SenderOverrides()
    private fun c(address: String, body: String, contact: Boolean = false, o: SenderOverrides = none) =
        Classifier.classify(address, body, contact, o)

    @Test fun transaction() = assertEquals(
        Category.TRANSACTIONS,
        c("AX-HDFCBK-S", "Rs.1,250.00 debited from A/c XX4521 on 08-12-26 to VPA swiggy@icici. UPI Ref 634512789012. Avl Bal Rs.23,410.55"),
    )

    @Test fun otp() = assertEquals(Category.OTP, c("VM-HDFCBK-S", "482913 is OTP for txn of Rs 2499 at Amazon. Do not share."))

    @Test fun creditCardBill() = assertEquals(
        Category.BILLS,
        c("JD-HDFCBK-S", "Your HDFC Bank Credit Card XX1234 statement: Total Amt Due Rs 8,400.00, Min Amt Due Rs 420.00. Due by 15-Dec-26."),
    )

    @Test fun paymentReceivedIsNotBill() = assertEquals(
        Category.TRANSACTIONS,
        c("JD-HDFCBK-S", "Payment of Rs 8,400.00 received towards your Credit Card XX1234. Thank you."),
    )

    @Test fun promoSuffix() = assertEquals(Category.OFFERS, c("VK-MYNTRA-P", "Flat 60% off on top brands! Shop now"))

    @Test fun promoWithoutSuffix() = assertEquals(
        Category.OFFERS,
        c("AD-HDFCBK", "Pre-approved personal loan of Rs 5,00,000 credited instantly! Apply now. T&C apply"),
    )

    @Test fun personal() = assertEquals(Category.PERSONAL, c("+919876543210", "Call me when you're free"))

    @Test fun contactNeverSpam() = assertEquals(
        Category.PERSONAL,
        c("+919876543210", "Your KYC is expiring today, update at bit.ly/xyz", contact = true),
    )

    @Test fun scamFromUnknownNumber() = assertEquals(
        Category.SPAM,
        c("+919812345678", "Dear customer your electricity will be disconnected tonight at 9.30 pm. Call 98xxxxxx immediately"),
    )

    @Test fun kycScam() = assertEquals(Category.SPAM, c("+917000000000", "Your SBI KYC has expired. Update now bit.ly/sbi-kyc or account will be blocked"))

    @Test fun notSpamOverride() {
        val o = SenderOverrides(notSpam = setOf("9812345678"))
        assertEquals(Category.PERSONAL, c("+919812345678", "Your KYC has expired. Update at bit.ly/x urgent", o = o))
    }

    @Test fun deliveryIsUpdate() = assertEquals(
        Category.UPDATES,
        c("JD-BLUDRT-S", "ARRIVING: Blue Dart will deliver your shipment TODAY. Track https://klr.bz/BLUDRT/abc"),
    )

    @Test fun travelIsUpdate() = assertEquals(
        Category.UPDATES,
        c("AD-INDIGO-S", "Web check-in is open for your flight 6E 123 from HYD to DEL on 15 Dec. Boarding 06:40."),
    )

    @Test fun bankServiceStaysTransaction() {
        assertEquals(Category.TRANSACTIONS,
            c("AX-SBICRD-S", "Your SBI Credit Card E-statement for Nov-26 has been successfully delivered to your registered E-mail ID."))
        assertEquals(Category.TRANSACTIONS,
            c("VM-HDFCBK-S", "Email Update Alert: The email ID registered with us is invalid. Update it now."))
        assertEquals(Category.TRANSACTIONS,
            c("JM-ZERODH-S", "ZERODHA BROKING LIMITED on 12-12-26 reported your Fund bal Rs.0 & Securities bal 0."))
    }

    @Test fun spamOverride() =
        assertEquals(Category.SPAM, c("AX-MYSHOP-S", "Hello", o = SenderOverrides(spam = setOf("MYSHOP"))))
}

class SendersTest {
    @Test fun names() {
        assertEquals("HDFC Bank", Senders.friendlyName("AX-HDFCBK-S"))
        assertEquals("SBI", Senders.friendlyName("VM-SBIINB"))
        assertEquals("ABCDEF", Senders.friendlyName("XY-ABCDEF-T"))
        assertEquals("HDFCBK", Senders.key("JD-HDFCBK-S"))
        assertEquals("9876543210", Senders.key("+91 98765 43210"))
    }

    @Test fun kinds() {
        assertTrue(Senders.isDlt("AX-HDFCBK-S"))
        assertFalse(Senders.isDlt("+919876543210"))
        assertTrue(Senders.isPersonalNumber("+919876543210"))
        assertFalse(Senders.isPersonalNumber("57575"))
    }
}

class ScamDetectorTest {
    @Test fun warnsOnPhishing() {
        assertTrue(ScamDetector.shouldWarn("Congratulations! You won Rs 50,000 in lucky draw. Claim at http://win-now.xyz"))
        assertFalse(ScamDetector.shouldWarn("Rs.1,250.00 debited from A/c XX4521. Not you? Call 18002586161"))
        assertNotNull(Regex("x").find("x"))
    }
}
