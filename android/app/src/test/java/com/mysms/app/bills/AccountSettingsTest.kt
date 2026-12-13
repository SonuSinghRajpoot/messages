package com.mysms.app.bills

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class AccountSettingsTest {
    private fun bill(ref: String?, biller: String = "SBI Card Credit Card", manual: Boolean = false) =
        Bill(id = 1, biller = biller, kind = BillKind.CREDIT_CARD, senderKey = "SBICRD", accountRef = ref,
            totalDue = 100.0, minDue = null, dueEpochDay = 20000, manual = manual)

    @Test fun twoCardsOfOneBankGetTheirOwnSettings() {
        val saved = mapOf(
            "sbi card credit card|4821" to AccountSettings(name = "SBI Cashback"),
            "sbi card credit card|5310" to AccountSettings(name = "SBI Prime"),
        )
        assertEquals("SBI Cashback", AccountSettings.lookup(bill("••4821"), saved)?.second?.name)
        assertEquals("SBI Prime", AccountSettings.lookup(bill("••5310"), saved)?.second?.name)
    }

    @Test fun twoDigitRefFindsTheOnlyMatchingCard() {
        val saved = mapOf("sbi card credit card|4821" to AccountSettings(name = "SBI Cashback"))
        assertEquals("SBI Cashback", AccountSettings.lookup(bill("••21"), saved)?.second?.name)
    }

    @Test fun twoDigitRefIsNotGuessedWhenTwoCardsEndAlike() {
        val saved = mapOf(
            "sbi card credit card|4821" to AccountSettings(name = "A"),
            "sbi card credit card|1221" to AccountSettings(name = "B"),
        )
        assertNull(AccountSettings.lookup(bill("••21"), saved))
    }

    @Test fun manualBillsAreKeptApart() {
        val saved = mapOf("sbi card credit card|4821" to AccountSettings(name = "SBI Cashback"))
        assertNull(AccountSettings.lookup(bill("••4821", manual = true), saved))
    }

    @Test fun offAutoPayAndIgnoredStopReminders() {
        assertEquals(false, AccountSettings(autoPay = true).reminds)
        assertEquals(false, AccountSettings(ignored = true).reminds)
        assertEquals(false, AccountSettings(reminder = AccountReminder.OFF).reminds)
        assertEquals(true, AccountSettings(reminder = AccountReminder.DAY_1).reminds)
    }
}
