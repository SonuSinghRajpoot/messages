package com.mysms.app.data

import android.provider.Telephony
import com.mysms.app.classify.Category
import com.mysms.app.classify.OtpInfo
import com.mysms.app.classify.Senders

data class Conversation(
    val threadId: Long,
    val address: String,
    val displayName: String,
    val snippet: String,
    val date: Long,
    val unread: Boolean,
    val pinned: Boolean,
    val category: Category,
    val otp: OtpInfo? = null,
) {
    val isBusiness: Boolean get() = Senders.isBusiness(address)
}

data class Message(
    val id: Long,
    val threadId: Long,
    val address: String,
    val body: String,
    val date: Long,
    val type: Int,
    val read: Boolean,
    val status: Int,
    val subId: Int,
) {
    val isIncoming: Boolean get() = type == Telephony.Sms.MESSAGE_TYPE_INBOX
    val isFailed: Boolean get() = type == Telephony.Sms.MESSAGE_TYPE_FAILED
    val isPending: Boolean
        get() = type == Telephony.Sms.MESSAGE_TYPE_OUTBOX || type == Telephony.Sms.MESSAGE_TYPE_QUEUED
    val isDelivered: Boolean get() = !isIncoming && status == Telephony.Sms.STATUS_COMPLETE
}

/** [name] is the SIM name set in Android settings (SIM manager), e.g. "Jio" or "Work". */
data class Sim(val subId: Int, val slotIndex: Int, val carrier: String, val name: String = "") {
    val label: String get() = "SIM ${slotIndex + 1}"
}

data class ContactPhone(val name: String, val number: String)
