package com.mysms.app.bills

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.ZoneId

private val IST: ZoneId = ZoneId.of("Asia/Kolkata")
private fun ms(y: Int, mo: Int, d: Int, h: Int = 12, mi: Int = 0) =
    LocalDateTime.of(y, mo, d, h, mi).atZone(IST).toInstant().toEpochMilli()

class BillParserTest {
    @Test fun maskedAmountAndPolicyNumber() {
        val b = BillParser.parseBill(
            "AX-LICIND-S",
            "Policy No.100234567, Premium due 09/2025Rs.****8462.40 pay on or before 19/09/2025. ClicknPay https://ebiz.licindia.in/spy. Plz ignore if already paid-LIC",
            ms(2025, 9, 17), IST,
        )!!
        assertEquals(BillKind.INSURANCE, b.kind)
        assertEquals(8462.40, b.totalDue!!, 0.001)
        assertEquals("••4567", b.accountRef)
        assertEquals(LocalDate.of(2025, 9, 19), b.dueDate)
    }

    @Test fun maskedAmountAfterOf() {
        val b = BillParser.parseBill(
            "AX-LICIND-S",
            "LIC Premium for Policy No. 100234567 of Rs. ****8462.40 is due on 19/09/2025. You can pay premium online at https://ebiz.licindia.in/D2CPM/#Login.",
            ms(2025, 9, 12), IST,
        )!!
        assertEquals(8462.40, b.totalDue!!, 0.001)
    }

    @Test fun premiumNoticeWithoutAmountKeepsPolicyRef() {
        val b = BillParser.parseBill(
            "JD-LICIND-S",
            "Your pol.no. 100234567 has been revived on 30/10/2026 with applicable terms and condition of revival.The next premium will fall due on 19/12/2026. - LIC",
            ms(2026, 10, 30), IST,
        )!!
        assertNull(b.totalDue)
        assertEquals("••4567", b.accountRef)
        assertEquals(LocalDate.of(2026, 12, 19), b.dueDate)
    }

    @Test fun creditCardStatement() {
        val b = BillParser.parseBill(
            "JD-HDFCBK-S",
            "Your HDFC Bank Credit Card XX1234 statement dt 25-Nov-26: Total Amt Due Rs 8,400.00, Min Amt Due Rs 420.00. Pay by 15-Dec-26.",
            ms(2026, 11, 26), IST,
        )!!
        assertEquals("HDFC Bank Credit Card", b.biller)
        assertEquals(BillKind.CREDIT_CARD, b.kind)
        assertEquals("••1234", b.accountRef)
        assertEquals(8400.0, b.totalDue!!, 0.001)
        assertEquals(420.0, b.minDue!!, 0.001)
        assertEquals(LocalDate.of(2026, 12, 15), b.dueDate)
    }

    @Test fun dueDateWithoutYear() {
        val b = BillParser.parseBill(
            "VM-AIRTEL-S",
            "Your Airtel postpaid bill of Rs 799 for mobile no 98xxxxxx10 is due on 5 Jan. Pay now on Airtel Thanks app.",
            ms(2026, 12, 20), IST,
        )!!
        assertEquals(BillKind.MOBILE, b.kind)
        assertEquals(799.0, b.totalDue!!, 0.001)
        assertEquals(LocalDate.of(2027, 1, 5), b.dueDate)
    }

    @Test fun emiNumericDate() {
        val b = BillParser.parseBill(
            "AX-ICICIB-S",
            "EMI of INR 12,500.00 for Loan A/c XX7788 is due on 07/01/2027. Please keep sufficient balance.",
            ms(2026, 12, 28), IST,
        )!!
        assertEquals(BillKind.LOAN, b.kind)
        assertEquals("ICICI Bank Loan EMI", b.biller)
        assertEquals(12500.0, b.totalDue!!, 0.001)
        assertEquals(LocalDate.of(2027, 1, 7), b.dueDate)
    }

    @Test fun electricity() {
        val b = BillParser.parseBill(
            "VK-TATAPW-S",
            "Dear Consumer, bill for CA No 600012345678 of Rs.2,145 is generated. Due date 22-12-2026. Pay online to avoid late fee.",
            ms(2026, 12, 8), IST,
        )!!
        assertEquals(BillKind.ELECTRICITY, b.kind)
        assertEquals("Tata Power", b.biller)
        assertEquals("••5678", b.accountRef)
        assertEquals(LocalDate.of(2026, 12, 22), b.dueDate)
    }

    @Test fun notABill() {
        assertNull(BillParser.parseBill("AX-HDFCBK-S", "Rs.1,250.00 debited from A/c XX4521 on 08-12-26 to VPA swiggy@icici.", ms(2026, 12, 8), IST))
        assertNull(BillParser.parseBill("JD-HDFCBK-S", "Payment of Rs 8,400.00 received towards your Credit Card XX1234. Thank you.", ms(2026, 12, 10), IST))
    }

    @Test fun payment() {
        val p = BillParser.parsePayment("JD-HDFCBK-S", "Payment of Rs 8,400.00 received towards your Credit Card XX1234 on 10-Dec-26. Thank you.")!!
        assertEquals(8400.0, p.amount, 0.001)
        assertEquals("••1234", p.accountRef)
        assertEquals("HDFCBK", p.senderKey)
        assertNull(BillParser.parsePayment("AX-HDFCBK-S", "Rs.1,250.00 debited from A/c XX4521 to VPA swiggy@icici."))
    }
}

class ReminderPlannerTest {
    private val cfg = ReminderConfig()
    private fun bill(due: LocalDate, snooze: Long? = null, paid: Long? = null) = Bill(
        id = 1, biller = "HDFC", kind = BillKind.CREDIT_CARD, senderKey = "HDFCBK", accountRef = null,
        totalDue = 100.0, minDue = null, dueEpochDay = due.toEpochDay(), snoozedUntil = snooze, paidAt = paid,
    )

    @Test fun sevenDaysBefore() {
        val b = bill(LocalDate.of(2026, 12, 15))
        assertEquals(ms(2026, 12, 8, 9), ReminderPlanner.next(b, ms(2026, 12, 1), cfg, IST))
    }

    @Test fun threeDaysBefore() {
        val b = bill(LocalDate.of(2026, 12, 15))
        assertEquals(ms(2026, 12, 12, 9), ReminderPlanner.next(b, ms(2026, 12, 8, 9, 30), cfg, IST))
    }

    @Test fun dueDayTimes() {
        val b = bill(LocalDate.of(2026, 12, 15))
        assertEquals(ms(2026, 12, 15, 9), ReminderPlanner.next(b, ms(2026, 12, 12, 10), cfg, IST))
        assertEquals(ms(2026, 12, 15, 14), ReminderPlanner.next(b, ms(2026, 12, 15, 9), cfg, IST))
        assertEquals(ms(2026, 12, 15, 21), ReminderPlanner.next(b, ms(2026, 12, 15, 15), cfg, IST))
    }

    @Test fun overdueThreeTimesADay() {
        val b = bill(LocalDate.of(2026, 12, 15))
        assertEquals(ms(2026, 12, 16, 9), ReminderPlanner.next(b, ms(2026, 12, 15, 22), cfg, IST))
        assertEquals(ms(2026, 12, 20, 14), ReminderPlanner.next(b, ms(2026, 12, 20, 9, 5), cfg, IST))
        assertEquals(ms(2026, 12, 21, 9), ReminderPlanner.next(b, ms(2026, 12, 20, 21, 5), cfg, IST))
    }

    @Test fun snoozeAndPaid() {
        val b = bill(LocalDate.of(2026, 12, 15), snooze = ms(2026, 12, 15, 10))
        assertEquals(ms(2026, 12, 15, 10), ReminderPlanner.next(b, ms(2026, 12, 15, 9, 1), cfg, IST))
        assertFalse(ReminderPlanner.dueIn(b, ms(2026, 12, 15, 9, 1), ms(2026, 12, 15, 9, 30), cfg, IST))
        assertTrue(ReminderPlanner.dueIn(b, ms(2026, 12, 15, 9, 1), ms(2026, 12, 15, 10, 0), cfg, IST))
        assertNull(ReminderPlanner.next(bill(LocalDate.of(2026, 12, 15), paid = 1L), 0, cfg, IST))
        assertNotNull(ReminderPlanner.next(bill(LocalDate.of(2026, 12, 15)), 0, cfg, IST))
    }
}

class BillParserAutomaticTest {
    @org.junit.Test
    fun standingInstructionAndRechargeAreNotBills() {
        val si = "Payment of INR 2399.00 towards Merchant X to be debited from ICICI Bank Credit Card 5003, as per Standing Instruction AB12, is due by 11/12/2026."
        org.junit.Assert.assertNull(BillParser.parseBill("JK-ICICIT-T", si, 0L, java.time.ZoneId.of("Asia/Kolkata")))
        val recharge = "Recharge done on 14-10-2026 18:16,MRP : INR 10.00,GST 18% payable by Company/Distributor/Retailer"
        org.junit.Assert.assertNull(BillParser.parseBill("AD-AIRTEL-S", recharge, 0L, java.time.ZoneId.of("Asia/Kolkata")))
    }

    @org.junit.Test
    fun revisedTotalIsARevisionNotABill() {
        val body = "Refund of Rs 148.00 credited to ICICI Bank Credit Card XX5003 on 31-OCT-26. Revised total due Rs 27,666.39, minimum due Rs 1,252.00"
        org.junit.Assert.assertNull(BillParser.parseBill("AD-ICICIT-S", body, 0L, java.time.ZoneId.of("Asia/Kolkata")))
        val r = BillParser.parseRevision("AD-ICICIT-S", body)!!
        org.junit.Assert.assertEquals(27666.39, r.totalDue, 0.001)
        org.junit.Assert.assertEquals(1252.0, r.minDue!!, 0.001)
        org.junit.Assert.assertEquals("••5003", r.accountRef)
    }
}

class BillRepeatUndoTest {
    private fun bill(
        id: Long = 1L,
        due: LocalDate = LocalDate.of(2026, 12, 15),
        repeat: Repeat = Repeat.MONTHLY,
        paidAt: Long? = null,
        createdAt: Long = 100L,
    ) = Bill(
        id = id,
        biller = "Rent",
        kind = BillKind.OTHER,
        senderKey = null,
        accountRef = null,
        totalDue = 15000.0,
        minDue = null,
        dueEpochDay = due.toEpochDay(),
        paidAt = paidAt,
        manual = true,
        repeat = repeat,
        createdAt = createdAt,
    )

    @Test fun undoRepeatingBillRemovesSpawnedNextCycle() {
        val start = listOf(bill())
        val afterPaid = BillRepository.applyMarkPaid(start, id = 1L, now = 5000L)
        assertEquals(2, afterPaid.size)
        assertTrue(afterPaid[0].isPaid)
        assertEquals(LocalDate.of(2027, 1, 15), afterPaid[1].dueDate)
        assertFalse(afterPaid[1].isPaid)

        val afterUndo = BillRepository.applyMarkUnpaid(afterPaid, id = 1L)
        assertEquals(1, afterUndo.size)
        assertEquals(1L, afterUndo[0].id)
        assertFalse(afterUndo[0].isPaid)
        assertEquals(0.0, afterUndo[0].paidAmount, 0.001)
    }

    @Test fun undoRepeatingBillKeepsEditedOrPaidNextCycle() {
        val start = listOf(bill())
        val afterPaid = BillRepository.applyMarkPaid(start, id = 1L, now = 5000L)
        val editedNext = afterPaid.map { if (it.id == 2L) it.copy(biller = "Rent (Edited)") else it }

        val afterUndo = BillRepository.applyMarkUnpaid(editedNext, id = 1L)
        assertEquals(2, afterUndo.size)
        assertFalse(afterUndo[0].isPaid)
        assertEquals("Rent (Edited)", afterUndo[1].biller)
    }
}
