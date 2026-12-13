package com.mysms.app.data

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.telephony.SubscriptionManager

class SimManager(private val context: Context) {
    private val subs = context.getSystemService(SubscriptionManager::class.java)

    fun hasPermission(): Boolean =
        context.checkSelfPermission(Manifest.permission.READ_PHONE_STATE) == PackageManager.PERMISSION_GRANTED

    fun activeSims(): List<Sim> {
        if (!hasPermission()) return emptyList()
        return runCatching {
            subs.activeSubscriptionInfoList.orEmpty().map {
                Sim(
                    it.subscriptionId, it.simSlotIndex, it.carrierName?.toString().orEmpty(),
                    name = it.displayName?.toString().orEmpty().trim(),
                )
            }.sortedBy { it.slotIndex }
        }.getOrDefault(emptyList())
    }

    /** Spec §7.1: reply from the SIM the last message came from, else the system default. */
    fun preferredSubId(lastMessageSubId: Int?, sims: List<Sim> = activeSims()): Int {
        if (lastMessageSubId != null && sims.any { it.subId == lastMessageSubId }) return lastMessageSubId
        val def = SubscriptionManager.getDefaultSmsSubscriptionId()
        if (sims.any { it.subId == def }) return def
        return sims.firstOrNull()?.subId ?: SubscriptionManager.INVALID_SUBSCRIPTION_ID
    }
}
