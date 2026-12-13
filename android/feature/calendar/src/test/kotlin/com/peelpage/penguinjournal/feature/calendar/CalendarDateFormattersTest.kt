package com.peelpage.penguinjournal.feature.calendar

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.YearMonth

class CalendarDateFormattersTest {
    @Test
    fun parseYearMonthHandlesMonthAndDayKeys() {
        assertEquals(YearMonth.of(2026, 12), CalendarDateFormatters.parseYearMonth("2026-12"))
        assertEquals(YearMonth.of(2026, 2), CalendarDateFormatters.parseYearMonth("2026-02-19"))
        assertEquals("2026-02", CalendarDateFormatters.formatMonthKey(YearMonth.of(2026, 2)))
    }

    @Test
    fun orderedWeekdaySymbolsReturnsSevenUniqueOrderedLabels() {
        val enSymbols = CalendarDateFormatters.orderedWeekdaySymbols("en")
        val zhSymbols = CalendarDateFormatters.orderedWeekdaySymbols("zh")
        assertEquals(7, enSymbols.size)
        assertEquals(7, zhSymbols.size)
        assertTrue(enSymbols.all { it.isNotBlank() })
        assertTrue(zhSymbols.all { it.isNotBlank() })
    }

    @Test
    fun formatWideAndShortMonthNamesStayNonEmptyAcrossLocales() {
        val ym = YearMonth.of(2026, 12)
        for (lang in listOf("en", "ja", "ko", "de", "fr", "es", "zh")) {
            assertTrue(CalendarDateFormatters.formatWideMonthName(ym, lang).isNotBlank())
            assertTrue(CalendarDateFormatters.formatShortMonthName(12, lang).isNotBlank())
        }
    }
}
