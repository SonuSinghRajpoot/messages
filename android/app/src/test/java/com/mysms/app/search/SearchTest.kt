package com.mysms.app.search

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class QueryParserTest {
    @Test
    fun amountsNormaliseTheSameWay() {
        val body = "Rs 8,400.00 debited. Also INR 1,25,000 and ₹99.50 and 3,500"
        assertEquals(setOf("a8400", "a125000", "a99p5", "a3500"), QueryParser.amountTokens(body))
        for (q in listOf("8400", "8,400", "₹8400", "Rs 8400", "rs. 8,400", "INR 8400")) {
            val m = QueryParser.toMatch(q)!!
            assertTrue("$q -> $m", m.contains("amounts:a8400"))
        }
    }

    @Test
    fun wordsArePrefixesAndAnded() {
        assertEquals("hdfc* card*", QueryParser.toMatch("HDFC card"))
        assertNull(QueryParser.toMatch("   "))
    }

    @Test
    fun typoCorrectionsAreAlternatives() {
        val m = QueryParser.toMatch("hfdc") { if (it == "hfdc") listOf("hdfcbk") else emptyList() }
        assertEquals("hfdc* OR sender:hdfcbk", m)
    }

    @Test
    fun editDistance() {
        assertEquals(1, QueryParser.editDistance("icci", "icic"))
        assertEquals(1, QueryParser.editDistance("hfdc", "hdfc"))
        assertEquals(0, QueryParser.editDistance("sbi", "sbi"))
    }
}

class TxnDirectionTest {
    @Test
    fun firstWordDecides() {
        assertEquals(TxnDirection.DEBIT, TxnDirection.of("ICICI Bank Acct XX603 debited for Rs 420.00; SHOP credited. UPI"))
        assertEquals(TxnDirection.CREDIT, TxnDirection.of("Rs 500 credited to your a/c from X"))
        assertEquals(TxnDirection.CREDIT, TxnDirection.of("Payment of Rs 3,518.92 has been received on your card"))
        assertNull(TxnDirection.of("Your OTP is 123456"))
    }
}
