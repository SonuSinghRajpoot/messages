package com.mysms.app.bills

import android.content.Context
import org.json.JSONObject
import java.io.File

/** When a card or account's bills remind. DEFAULT follows the app's reminder settings. */
enum class AccountReminder(val label: String, val daysBefore: Set<Int>?) {
    DEFAULT("Default", null),
    DAYS_3("3 days before", setOf(3)),
    DAY_1("1 day before", setOf(1)),
    DUE_DAY("On the due day", emptySet()),
    OFF("Off", null),
}

/**
 * What the user set for one card or account, kept across its bills: every new statement from
 * the same biller and card digits picks these up.
 */
data class AccountSettings(
    val name: String? = null,
    /** Paid by auto-debit: no "Mark paid" nudge, no reminders, not in the inbox's due card. */
    val autoPay: Boolean = false,
    val reminder: AccountReminder = AccountReminder.DEFAULT,
    /** Stop tracking: its bills are hidden everywhere (still stored, so this can be undone). */
    val ignored: Boolean = false,
) {
    val isDefault get() = name.isNullOrBlank() && !autoPay && reminder == AccountReminder.DEFAULT && !ignored

    /** Whether this account's bills should remind at all. */
    val reminds get() = !ignored && !autoPay && reminder != AccountReminder.OFF

    companion object {
        /**
         * Identifies a card or account across its bills: biller plus the card's last 4 digits.
         * Bills added by hand are kept apart from detected ones with the same name.
         */
        fun keyOf(b: Bill): String =
            (if (b.manual) "m|" else "") + b.biller.trim().lowercase() + "|" + digitsOf(b.accountRef)

        fun digitsOf(ref: String?): String = ref?.filter(Char::isDigit)?.takeLast(4).orEmpty()

        /**
         * The settings for [b]: saved under its key, or, when the bill shows fewer than 4 digits,
         * the one saved account of the same biller whose digits end with them.
         */
        fun lookup(b: Bill, all: Map<String, AccountSettings>): Pair<String, AccountSettings>? {
            val key = keyOf(b)
            all[key]?.let { return key to it }
            val digits = digitsOf(b.accountRef)
            if (digits.isEmpty() || digits.length >= 4) return null
            val prefix = key.substringBeforeLast('|') + "|"
            return all.entries.filter { it.key.startsWith(prefix) && it.key.substringAfterLast('|').endsWith(digits) }
                .singleOrNull()?.let { it.key to it.value }
        }
    }
}

/** Account settings as a small JSON file, keyed by [AccountSettings.keyOf]. */
class AccountStore(context: Context) {
    private val file = File(context.filesDir, "accounts.json")

    fun load(): Map<String, AccountSettings> {
        if (!file.exists()) return emptyMap()
        return runCatching {
            val o = JSONObject(file.readText())
            o.keys().asSequence().associateWith { k ->
                val a = o.getJSONObject(k)
                AccountSettings(
                    name = if (a.has("name") && !a.isNull("name")) a.getString("name") else null,
                    autoPay = a.optBoolean("autoPay", false),
                    reminder = runCatching { AccountReminder.valueOf(a.getString("reminder")) }.getOrDefault(AccountReminder.DEFAULT),
                    ignored = a.optBoolean("ignored", false),
                )
            }
        }.getOrDefault(emptyMap())
    }

    fun save(all: Map<String, AccountSettings>) {
        val o = JSONObject()
        all.forEach { (k, a) ->
            o.put(k, JSONObject().apply {
                put("name", a.name ?: JSONObject.NULL); put("autoPay", a.autoPay)
                put("reminder", a.reminder.name); put("ignored", a.ignored)
            })
        }
        val tmp = File(file.parentFile, file.name + ".tmp")
        tmp.writeText(o.toString())
        tmp.renameTo(file)
    }
}
