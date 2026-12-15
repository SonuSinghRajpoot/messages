package com.mysms.app.data

import android.content.Context
import androidx.core.content.edit
import com.mysms.app.bills.ReminderConfig
import com.mysms.app.classify.Category
import com.mysms.app.classify.SenderOverrides
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow

enum class ThemeMode { SYSTEM, LIGHT, DARK }
enum class ColorSource { APP, WALLPAPER }

/** Inbox chips, SPEC.md §6.2. ALL shows everything except Spam. */
enum class InboxChip(val label: String, val category: Category?) {
    ALL("All", null),
    PERSONAL("Personal", Category.PERSONAL),
    TRANSACTIONS("Transactions", Category.TRANSACTIONS),
    OTP("OTP", Category.OTP),
    BILLS("Bills", Category.BILLS),
    UPDATES("Updates", Category.UPDATES),
    OFFERS("Offers", Category.OFFERS),
    SPAM("Spam", Category.SPAM),
}

/** Recycle bin retention groups, SPEC.md §13. */
enum class BinGroup { PERSONAL, OTP, OTHER }

/** App settings, backed by SharedPreferences and exposed as StateFlows. */
class SettingsStore(private val context: Context) {
    private val prefs = context.getSharedPreferences("settings", Context.MODE_PRIVATE)

    private inline fun <reified E : Enum<E>> enumPref(key: String, default: E): MutableStateFlow<E> =
        MutableStateFlow(runCatching { enumValueOf<E>(prefs.getString(key, null)!!) }.getOrDefault(default))

    private fun stringSet(key: String) = MutableStateFlow(prefs.getStringSet(key, emptySet())!!.toSet())

    private val _themeMode = enumPref(KEY_THEME, ThemeMode.SYSTEM)
    val themeMode: StateFlow<ThemeMode> = _themeMode.asStateFlow()

    private val _colorSource = enumPref(KEY_COLORS, ColorSource.APP)
    val colorSource: StateFlow<ColorSource> = _colorSource.asStateFlow()

    private val _fontStep = MutableStateFlow(prefs.getInt(KEY_FONT_STEP, 0))
    /** Text size step: 0 is the default, -3..+3 smaller/larger. */
    val fontStep: StateFlow<Int> = _fontStep.asStateFlow()

    /** How the paid bills list is grouped: "MONTH" or "CARD". */
    val paidView: String get() = prefs.getString(KEY_PAID_VIEW, "MONTH") ?: "MONTH"

    /** How a custom chip's matching messages are grouped: "MONTH" or "SENDER". */
    val chipView: String get() = prefs.getString(KEY_CHIP_VIEW, "MONTH") ?: "MONTH"

    fun setChipView(view: String) {
        if (view == "MONTH" || view == "SENDER") prefs.edit { putString(KEY_CHIP_VIEW, view) }
    }

    /** Inside the Transactions chip: "CHATS" (conversations) or "LIST" (every transaction). */
    val txnView: String get() = prefs.getString(KEY_TXN_VIEW, "CHATS") ?: "CHATS"

    fun setTxnView(view: String) {
        if (view == "CHATS" || view == "LIST") prefs.edit { putString(KEY_TXN_VIEW, view) }
    }

    fun setPaidView(view: String) {
        if (view == "MONTH" || view == "CARD") prefs.edit { putString(KEY_PAID_VIEW, view) }
    }

    fun setFontStep(step: Int) {
        val v = step.coerceIn(-3, 3)
        prefs.edit { putInt(KEY_FONT_STEP, v) }
        _fontStep.value = v
    }

    private val _onboardingDone = MutableStateFlow(prefs.getBoolean(KEY_ONBOARDING, false))
    val onboardingDone: StateFlow<Boolean> = _onboardingDone.asStateFlow()

    private val _pinned = MutableStateFlow(
        prefs.getStringSet(KEY_PINNED, emptySet())!!.mapNotNull { it.toLongOrNull() }.toSet()
    )
    val pinnedThreads: StateFlow<Set<Long>> = _pinned.asStateFlow()

    private val _chipOrder = MutableStateFlow(readChipOrder())
    val chipOrder: StateFlow<List<InboxChip>> = _chipOrder.asStateFlow()

    private val _hideOtpOnLockScreen = MutableStateFlow(prefs.getBoolean(KEY_HIDE_OTP, true))
    val hideOtpOnLockScreen: StateFlow<Boolean> = _hideOtpOnLockScreen.asStateFlow()

    private val _scamWarnings = MutableStateFlow(prefs.getBoolean(KEY_SCAM, true))
    val scamWarnings: StateFlow<Boolean> = _scamWarnings.asStateFlow()

    private val _spamSenders = stringSet(KEY_SPAM)
    private val _notSpamSenders = stringSet(KEY_NOT_SPAM)
    private val _overrides = MutableStateFlow(SenderOverrides(_spamSenders.value, _notSpamSenders.value))
    val senderOverrides: StateFlow<SenderOverrides> = _overrides.asStateFlow()

    private val _binDays = MutableStateFlow(
        BinGroup.entries.associateWith { prefs.getInt(KEY_BIN_PREFIX + it.name, defaultBinDays(it)) }
    )
    val binRetentionDays: StateFlow<Map<BinGroup, Int>> = _binDays.asStateFlow()

    private val _reminderConfig = MutableStateFlow(
        ReminderConfig(
            daysBefore = prefs.getStringSet(KEY_REMIND_DAYS, null)?.mapNotNull { it.toIntOrNull() }?.toSet() ?: setOf(7, 3),
            times = prefs.getString(KEY_REMIND_TIMES, null)?.split(",")?.mapNotNull { it.toIntOrNull() }?.sorted()
                ?.ifEmpty { null } ?: listOf(9 * 60, 14 * 60, 21 * 60),
            overdueAllTimes = prefs.getBoolean(KEY_OVERDUE_ALL, true),
        )
    )
    val reminderConfig: StateFlow<ReminderConfig> = _reminderConfig.asStateFlow()

    private val _snoozeMinutes = MutableStateFlow(prefs.getInt(KEY_SNOOZE, 60))
    val snoozeMinutes: StateFlow<Int> = _snoozeMinutes.asStateFlow()

    val billScanDone: Boolean get() = prefs.getBoolean(KEY_BILL_SCAN, false)

    /**
     * Senders the user chose to never auto-delete from (Senders.key -> name shown in Settings).
     * Their messages are skipped by OTP auto-delete and missed-call alert clean-up.
     */
    private val _keepSenders = MutableStateFlow(readKeepSenders())
    val keepSenders: StateFlow<Map<String, String>> = _keepSenders.asStateFlow()

    fun setKeepSender(key: String, name: String, keep: Boolean) {
        val next = if (keep) _keepSenders.value + (key to name) else _keepSenders.value - key
        prefs.edit { putString(KEY_KEEP_SENDERS, org.json.JSONObject(next as Map<*, *>).toString()) }
        _keepSenders.value = next
    }

    private fun readKeepSenders(): Map<String, String> = runCatching {
        val o = org.json.JSONObject(prefs.getString(KEY_KEEP_SENDERS, null) ?: return emptyMap())
        o.keys().asSequence().associateWith { o.getString(it) }
    }.getOrDefault(emptyMap())

    // ---------- updates ----------

    /** Check GitHub for a newer version once a day (on by default). */
    private val _updateAutoCheck = MutableStateFlow(prefs.getBoolean(KEY_UPDATE_AUTO, true))
    val updateAutoCheck: StateFlow<Boolean> = _updateAutoCheck.asStateFlow()

    fun setUpdateAutoCheck(on: Boolean) {
        prefs.edit { putBoolean(KEY_UPDATE_AUTO, on) }
        _updateAutoCheck.value = on
    }

    /** When the last automatic check ran (ms). */
    var updateLastCheck: Long
        get() = prefs.getLong(KEY_UPDATE_LAST, 0L)
        set(v) = prefs.edit { putLong(KEY_UPDATE_LAST, v) }

    /** A version the user chose to skip: no prompt for it (Settings still offers it). */
    var updateSkipped: String?
        get() = prefs.getString(KEY_UPDATE_SKIP, null)
        set(v) = prefs.edit { putString(KEY_UPDATE_SKIP, v) }

    /** Months paid bills are kept after being paid; 0 = forever (the default). */
    private val _keepPaidMonths = MutableStateFlow(prefs.getInt(KEY_KEEP_PAID, 0))
    val keepPaidMonths: StateFlow<Int> = _keepPaidMonths.asStateFlow()

    fun setKeepPaidMonths(months: Int) {
        prefs.edit { putInt(KEY_KEEP_PAID, months) }
        _keepPaidMonths.value = months
    }

    /**
     * The inbox chip row as the app's UI keeps it (JSON: order, hidden chips, default chip and
     * the user's own chips). Null until first changed; [chipOrder] is its older, order-only form.
     */
    private val _chipPrefs = MutableStateFlow(prefs.getString(KEY_CHIP_PREFS, null))
    val chipPrefs: StateFlow<String?> = _chipPrefs.asStateFlow()

    fun setChipPrefs(json: String) {
        prefs.edit { putString(KEY_CHIP_PREFS, json) }
        _chipPrefs.value = json
    }

    fun setBillScanDone() = prefs.edit { putBoolean(KEY_BILL_SCAN, true) }

    fun setReminderConfig(cfg: ReminderConfig) {
        prefs.edit {
            putStringSet(KEY_REMIND_DAYS, cfg.daysBefore.map { it.toString() }.toSet())
            putString(KEY_REMIND_TIMES, cfg.times.sorted().joinToString(","))
            putBoolean(KEY_OVERDUE_ALL, cfg.overdueAllTimes)
        }
        _reminderConfig.value = cfg.copy(times = cfg.times.sorted())
    }

    fun setSnoozeMinutes(minutes: Int) {
        prefs.edit { putInt(KEY_SNOOZE, minutes) }
        _snoozeMinutes.value = minutes
    }

    // ---------- OTP auto-delete (SPEC.md §8.3) ----------

    /** Days after which OTP messages are deleted permanently; 0 = off. */
    private val _otpAutoDeleteDays = MutableStateFlow(prefs.getInt(KEY_OTP_DELETE, 7))
    val otpAutoDeleteDays: StateFlow<Int> = _otpAutoDeleteDays.asStateFlow()

    fun setOtpAutoDeleteDays(days: Int) {
        prefs.edit { putInt(KEY_OTP_DELETE, days) }
        _otpAutoDeleteDays.value = days
    }

    /**
     * OTPs received before this time are never auto-deleted. It starts when the feature first runs,
     * so older OTPs are only removed when the user asks ("Delete older OTPs now").
     */
    val otpAutoDeleteFrom: Long
        get() = prefs.getLong(KEY_OTP_FROM, 0L).takeIf { it > 0 }
            ?: System.currentTimeMillis().also { now -> prefs.edit { putLong(KEY_OTP_FROM, now) } }

    /** Auto-delete has checked every OTP received before this time. */
    var otpCheckedUntil: Long
        get() = prefs.getLong(KEY_OTP_CHECKED, 0L)
        set(v) = prefs.edit { putLong(KEY_OTP_CHECKED, v) }

    // ---------- Missed-call alert clean-up ----------

    /** Days after which carrier missed-call alerts move to the Recycle Bin; 0 = off. On (7) by default. */
    private val _missedCallDeleteDays = MutableStateFlow(prefs.getInt(KEY_MISSED_CALL_DELETE, 7))
    val missedCallDeleteDays: StateFlow<Int> = _missedCallDeleteDays.asStateFlow()

    fun setMissedCallDeleteDays(days: Int) {
        prefs.edit { putInt(KEY_MISSED_CALL_DELETE, days) }
        _missedCallDeleteDays.value = days
    }

    // ---------- App lock (SPEC.md §15) ----------

    private val _appLock = MutableStateFlow(prefs.getBoolean(KEY_APP_LOCK, false))
    val appLock: StateFlow<Boolean> = _appLock.asStateFlow()

    fun setAppLock(on: Boolean) {
        prefs.edit { putBoolean(KEY_APP_LOCK, on) }
        _appLock.value = on
    }

    // ---------- Recent searches (SPEC.md §12) ----------

    private val _recentSearches = MutableStateFlow(
        prefs.getString(KEY_RECENT, null)?.split('\u0001')?.filter { it.isNotBlank() } ?: emptyList()
    )
    val recentSearches: StateFlow<List<String>> = _recentSearches.asStateFlow()

    fun addRecentSearch(q: String) {
        val t = q.trim().takeIf { it.length >= 2 } ?: return
        val list = (listOf(t) + _recentSearches.value.filterNot { it.equals(t, ignoreCase = true) }).take(10)
        prefs.edit { putString(KEY_RECENT, list.joinToString("\u0001")) }
        _recentSearches.value = list
    }

    fun removeRecentSearch(q: String) {
        val list = _recentSearches.value - q
        prefs.edit { putString(KEY_RECENT, list.joinToString("\u0001")) }
        _recentSearches.value = list
    }

    fun clearRecentSearches() {
        prefs.edit { remove(KEY_RECENT) }
        _recentSearches.value = emptyList()
    }

    fun setThemeMode(mode: ThemeMode) {
        prefs.edit { putString(KEY_THEME, mode.name) }
        _themeMode.value = mode
        applyNightMode(mode)
    }

    fun setColorSource(source: ColorSource) {
        prefs.edit { putString(KEY_COLORS, source.name) }
        _colorSource.value = source
    }

    fun setOnboardingDone() {
        prefs.edit { putBoolean(KEY_ONBOARDING, true) }
        _onboardingDone.value = true
    }

    fun togglePinned(threadId: Long) {
        val next = _pinned.value.let { if (threadId in it) it - threadId else it + threadId }
        prefs.edit { putStringSet(KEY_PINNED, next.map { it.toString() }.toSet()) }
        _pinned.value = next
    }

    fun setChipOrder(order: List<InboxChip>) {
        prefs.edit { putString(KEY_CHIPS, order.joinToString(",") { it.name }) }
        _chipOrder.value = order
    }

    fun setHideOtpOnLockScreen(hide: Boolean) {
        prefs.edit { putBoolean(KEY_HIDE_OTP, hide) }
        _hideOtpOnLockScreen.value = hide
    }

    fun setScamWarnings(on: Boolean) {
        prefs.edit { putBoolean(KEY_SCAM, on) }
        _scamWarnings.value = on
    }

    /** "Move to spam" (spam = true) or "Not spam" (spam = false) for a sender key. */
    fun setSenderSpam(senderKey: String, spam: Boolean) {
        val s = if (spam) _spamSenders.value + senderKey else _spamSenders.value - senderKey
        val n = if (spam) _notSpamSenders.value - senderKey else _notSpamSenders.value + senderKey
        prefs.edit {
            putStringSet(KEY_SPAM, s)
            putStringSet(KEY_NOT_SPAM, n)
        }
        _spamSenders.value = s
        _notSpamSenders.value = n
        _overrides.value = SenderOverrides(s, n)
    }

    fun setBinRetention(group: BinGroup, days: Int) {
        prefs.edit { putInt(KEY_BIN_PREFIX + group.name, days) }
        _binDays.value = _binDays.value + (group to days)
    }

    private fun readChipOrder(): List<InboxChip> {
        val saved = prefs.getString(KEY_CHIPS, null)?.split(",")
            ?.mapNotNull { runCatching { InboxChip.valueOf(it) }.getOrNull() }.orEmpty()
        if (saved.isEmpty()) return InboxChip.entries
        // A chip added in an update goes where it sits by default (before the next default chip
        // that is in the saved order), not at the very end.
        val out = saved.distinct().toMutableList()
        InboxChip.entries.forEachIndexed { i, chip ->
            if (chip in out) return@forEachIndexed
            val next = InboxChip.entries.drop(i + 1).firstOrNull { it in out }
            if (next == null) out += chip else out.add(out.indexOf(next), chip)
        }
        return out
    }

    private fun defaultBinDays(group: BinGroup) = if (group == BinGroup.OTP) 1 else 7

    /**
     * Tells Android the app's own light/dark choice. The system then draws the launch screen in the
     * app's theme (not the phone's) and keeps it across launches.
     */
    fun applyNightMode(mode: ThemeMode = themeMode.value) {
        runCatching {
            context.getSystemService(android.app.UiModeManager::class.java).setApplicationNightMode(
                when (mode) {
                    ThemeMode.LIGHT -> android.app.UiModeManager.MODE_NIGHT_NO
                    ThemeMode.DARK -> android.app.UiModeManager.MODE_NIGHT_YES
                    else -> android.app.UiModeManager.MODE_NIGHT_AUTO
                }
            )
        }
    }

    private companion object {
        const val KEY_THEME = "theme_mode"
        const val KEY_COLORS = "color_source"
        const val KEY_FONT_STEP = "font_step"
        const val KEY_PAID_VIEW = "paid_view"
        const val KEY_CHIP_VIEW = "chip_view"
        const val KEY_TXN_VIEW = "txn_view"
        const val KEY_ONBOARDING = "onboarding_done"
        const val KEY_PINNED = "pinned_threads"
        const val KEY_CHIPS = "chip_order"
        const val KEY_CHIP_PREFS = "chip_prefs"
        const val KEY_KEEP_SENDERS = "keep_senders"
        const val KEY_UPDATE_AUTO = "update_auto_check"
        const val KEY_UPDATE_LAST = "update_last_check"
        const val KEY_UPDATE_SKIP = "update_skipped"
        const val KEY_KEEP_PAID = "keep_paid_months"
        const val KEY_HIDE_OTP = "hide_otp_lock_screen"
        const val KEY_SCAM = "scam_warnings"
        const val KEY_SPAM = "spam_senders"
        const val KEY_NOT_SPAM = "not_spam_senders"
        const val KEY_BIN_PREFIX = "bin_days_"
        const val KEY_REMIND_DAYS = "remind_days_before"
        const val KEY_REMIND_TIMES = "remind_times"
        const val KEY_OVERDUE_ALL = "overdue_all_times"
        const val KEY_SNOOZE = "snooze_minutes"
        const val KEY_BILL_SCAN = "bill_scan_done"
        const val KEY_OTP_DELETE = "otp_auto_delete_days"
        const val KEY_MISSED_CALL_DELETE = "missed_call_delete_days"
        const val KEY_OTP_FROM = "otp_auto_delete_from"
        const val KEY_APP_LOCK = "app_lock"
        const val KEY_OTP_CHECKED = "otp_checked_until"
        const val KEY_RECENT = "recent_searches"
    }
}
