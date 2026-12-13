package com.mysms.app.classify

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class ScamRulesTest {
    @Test fun upiCollectLure() {
        assertTrue(ScamDetector.shouldWarn("Congratulations! To receive cashback of Rs 5000 enter your UPI PIN on the request sent to you."))
    }

    @Test fun remoteAccessAndApk() {
        assertTrue(ScamDetector.shouldWarn("Your electricity will be cut tonight. Install AnyDesk and call 9876543210 to update."))
        assertTrue(ScamDetector.shouldWarn("Update KYC now: download sbi-kyc.apk"))
    }

    @Test fun digitalArrestAndTrai() {
        assertTrue(ScamDetector.shouldWarn("FedEx: a parcel in your name has been seized by customs with illegal drugs. Press 1 to speak to police."))
        assertTrue(ScamDetector.shouldWarn("TRAI notice: your mobile number will be disconnected in 2 hours. Press 9."))
    }

    @Test fun spoofedBankAlertFromPhoneNumber() {
        val body = "Rs 4,999.00 debited from A/c XX1234 on 12-12-26. Not you? Call 9876543210"
        assertTrue(ScamDetector.shouldWarn(body, "+919812345678"))
        assertFalse(ScamDetector.shouldWarn(body, "AX-HDFCBK-S"))
        assertFalse(ScamDetector.shouldWarn(body, "+919812345678", isContact = true))
    }

    @Test fun genuineAlertsDoNotWarn() {
        assertFalse(ScamDetector.shouldWarn("Sent Rs.250.00 From HDFC Bank A/C *1234 To SWIGGY On 12/12/26 Ref 634512345678"))
        assertFalse(ScamDetector.shouldWarn("Beware of fraudulent messages asking you to download any app to update your KYC. Jio never asks you to install AnyDesk."))
        assertFalse(ScamDetector.shouldWarn("Your Flipkart parcel has been delivered. Rate your courier experience."))
    }
}
