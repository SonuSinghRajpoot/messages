package com.mysms.app.bills

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.io.File

/** Bills persisted as a small JSON file (a few hundred entries at most). */
class BillStore(context: Context) {
    private val file = File(context.filesDir, "bills.json")

    fun load(): List<Bill> {
        if (!file.exists()) return emptyList()
        return runCatching {
            val arr = JSONArray(file.readText())
            (0 until arr.length()).map { i -> arr.getJSONObject(i).toBill() }
        }.getOrDefault(emptyList())
    }

    fun save(bills: List<Bill>) {
        val arr = JSONArray()
        bills.forEach { arr.put(it.toJson()) }
        val tmp = File(file.parentFile, file.name + ".tmp")
        tmp.writeText(arr.toString())
        tmp.renameTo(file)
    }

    private fun JSONObject.optLongOrNull(k: String) = if (has(k) && !isNull(k)) getLong(k) else null
    private fun JSONObject.optDoubleOrNull(k: String) = if (has(k) && !isNull(k)) getDouble(k) else null
    private fun JSONObject.optStringOrNull(k: String) = if (has(k) && !isNull(k)) getString(k) else null

    private fun JSONObject.toBill() = Bill(
        id = getLong("id"),
        biller = getString("biller"),
        kind = runCatching { BillKind.valueOf(getString("kind")) }.getOrDefault(BillKind.OTHER),
        senderKey = optStringOrNull("senderKey"),
        accountRef = optStringOrNull("accountRef"),
        totalDue = optDoubleOrNull("totalDue"),
        minDue = optDoubleOrNull("minDue"),
        dueEpochDay = getLong("dueEpochDay"),
        paidAmount = optDouble("paidAmount", 0.0),
        paidAt = optLongOrNull("paidAt"),
        manual = optBoolean("manual", false),
        smsId = optLongOrNull("smsId"),
        smsBody = optStringOrNull("smsBody"),
        repeat = runCatching { Repeat.valueOf(getString("repeat")) }.getOrDefault(Repeat.NONE),
        snoozedUntil = optLongOrNull("snoozedUntil"),
        paymentSmsIds = optJSONArray("paymentSmsIds")?.let { a -> (0 until a.length()).map { a.getLong(it) }.toSet() }.orEmpty(),
        createdAt = optLong("createdAt", 0L),
        amountFromEarlier = optBoolean("amountFromEarlier", false),
        amountFromDate = optLongOrNull("amountFromDate"),
    )

    private fun Bill.toJson() = JSONObject().apply {
        put("id", id); put("biller", biller); put("kind", kind.name)
        put("senderKey", senderKey ?: JSONObject.NULL); put("accountRef", accountRef ?: JSONObject.NULL)
        put("totalDue", totalDue ?: JSONObject.NULL); put("minDue", minDue ?: JSONObject.NULL)
        put("dueEpochDay", dueEpochDay); put("paidAmount", paidAmount); put("paidAt", paidAt ?: JSONObject.NULL)
        put("manual", manual); put("smsId", smsId ?: JSONObject.NULL); put("smsBody", smsBody ?: JSONObject.NULL)
        put("repeat", repeat.name); put("snoozedUntil", snoozedUntil ?: JSONObject.NULL)
        put("paymentSmsIds", JSONArray(paymentSmsIds.toList())); put("createdAt", createdAt)
        put("amountFromEarlier", amountFromEarlier)
        put("amountFromDate", amountFromDate ?: JSONObject.NULL)
    }
}
