package com.mysms.app.money

import org.junit.Assert.assertEquals
import org.junit.Test

class CsvCellTest {
    @Test fun plainTextUnchanged() = assertEquals("Swiggy", Money.cell("Swiggy"))

    @Test fun quotesCommasAndQuotes() = assertEquals("\"A, \"\"B\"\"\"", Money.cell("A, \"B\""))

    @Test fun formulaTextIsDefused() {
        assertEquals("'=HYPERLINK(1)", Money.cell("=HYPERLINK(1)"))
        assertEquals("'@cmd", Money.cell("@cmd"))
        assertEquals("-12.50", Money.cell("-12.50")) // numbers stay numbers
    }
}
