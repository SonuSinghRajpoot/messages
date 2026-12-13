package com.mysms.app.bills

import java.time.LocalDate
import java.time.ZoneId

/** Reminder rules, SPEC.md §10.3. */
data class ReminderConfig(
    val daysBefore: Set<Int> = setOf(7, 3),
    /** Minutes after midnight, e.g. 540 = 9:00 AM. */
    val times: List<Int> = listOf(9 * 60, 14 * 60, 21 * 60),
    /** Overdue bills remind at every time (true) or only the first time (false) each day. */
    val overdueAllTimes: Boolean = true,
)

object ReminderPlanner {

    /** The first reminder strictly after [after] (ms), or null when the bill needs none. */
    fun next(bill: Bill, after: Long, cfg: ReminderConfig, zone: ZoneId = ZoneId.systemDefault()): Long? {
        if (bill.isPaid) return null
        bill.snoozedUntil?.let { if (it > after) return it }
        val times = cfg.times.sorted().ifEmpty { listOf(9 * 60) }
        val due = bill.dueDate
        val candidates = mutableListOf<Long>()

        cfg.daysBefore.forEach { d -> candidates += at(due.minusDays(d.toLong()), times.first(), zone) }
        times.forEach { candidates += at(due, it, zone) }

        // Overdue: the next slot on or after the day of [after], starting the day after the due date.
        val afterDay = java.time.Instant.ofEpochMilli(after).atZone(zone).toLocalDate()
        var day = maxOf(due.plusDays(1), afterDay)
        val overdueTimes = if (cfg.overdueAllTimes) times else times.take(1)
        repeat(2) {
            overdueTimes.forEach { candidates += at(day, it, zone) }
            day = day.plusDays(1)
        }
        return candidates.filter { it > after }.minOrNull()
    }

    /** True if the bill has a reminder slot in (from, to]. Snoozed bills wait for their snooze. */
    fun dueIn(bill: Bill, from: Long, to: Long, cfg: ReminderConfig, zone: ZoneId = ZoneId.systemDefault()): Boolean {
        if (bill.isPaid) return false
        // A live snooze replaces the regular slots until it fires.
        bill.snoozedUntil?.let { s -> if (s > from) return s <= to }
        val n = next(bill, from, cfg, zone) ?: return false
        return n <= to
    }

    private fun at(date: LocalDate, minutes: Int, zone: ZoneId): Long =
        date.atStartOfDay(zone).plusMinutes(minutes.toLong()).toInstant().toEpochMilli()
}
