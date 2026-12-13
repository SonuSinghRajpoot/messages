package com.mysms.app.classify

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class MissedCallAlertTest {
    @Test fun missedCallFrom() {
        assertTrue(MissedCallAlert.isAlert(
            "Dear Customer, You have a missed call from +919876543210 The last missed call was at 10:58 AM on 04-Dec-2026 Thankyou, Team Airtel"))
        assertTrue(MissedCallAlert.isAlert(
            "Dear Customer, You have a missed call from +919876543210 . The last missed call was at 07:47 PM on 02-Oct-2026 . Thankyou, Team Airtel"))
        assertTrue(MissedCallAlert.isAlert("You have 3 missed calls from 9876543210. Last call at 9:10 PM."))
    }

    @Test fun availableToTakeCalls() {
        assertTrue(MissedCallAlert.isAlert("Dear Customer, +919876543210 is now available to take calls."))
        assertTrue(MissedCallAlert.isAlert(
            "You can call back +919876543210. They are now available to take calls. Track details of all these calls on Airtel Thanks App i.airtel.in/RMCAAlert"))
    }

    @Test fun triedToCall() {
        assertTrue(MissedCallAlert.isAlert("+919876543210 tried to call you on 12-Dec at 10:05. Call back now."))
    }

    @Test fun ordinaryMessagesAreNot() {
        assertFalse(MissedCallAlert.isAlert("Sorry I missed your call, will call back in 10 min"))
        assertFalse(MissedCallAlert.isAlert(
            "Rs 1,249.00 spent on ICICI Bank Card XX1234 on 12-Nov-26 at CLEARTRIP. Avl Lmt: Rs 2,00,000.00. To dispute, give a missed call to 18001080"))
        assertFalse(MissedCallAlert.isAlert("Can you take calls now? I tried calling twice."))
    }
}
