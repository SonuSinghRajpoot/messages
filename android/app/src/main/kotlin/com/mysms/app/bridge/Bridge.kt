package com.mysms.app.bridge

import android.Manifest
import android.app.AlarmManager
import android.app.Activity
import android.app.NotificationManager
import android.app.role.RoleManager
import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.PersistableBundle
import android.provider.Settings
import android.telecom.TelecomManager
import com.mysms.app.AppContainer
import com.mysms.app.bills.AccountReminder
import com.mysms.app.bills.AccountSettings
import com.mysms.app.bills.Bill
import com.mysms.app.bills.BillKind
import com.mysms.app.bills.ReminderScheduler
import com.mysms.app.bills.Repeat
import com.mysms.app.canReadSms
import com.mysms.app.classify.Category
import com.mysms.app.classify.OtpParser
import com.mysms.app.classify.ScamDetector
import com.mysms.app.classify.Senders
import com.mysms.app.data.BinGroup
import com.mysms.app.data.ColorSource
import com.mysms.app.data.Conversation
import com.mysms.app.data.InboxChip
import com.mysms.app.data.Message
import com.mysms.app.data.ThemeMode
import com.mysms.app.search.QueryParser
import com.mysms.app.search.SearchHit
import com.mysms.app.search.SearchQuery
import com.mysms.app.classify.TransactionParser
import com.mysms.app.classify.TxnKind
import com.mysms.app.classify.TxnRail
import com.mysms.app.classify.TxnStatus
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.FlowPreview
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.debounce
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import java.time.LocalDate
import java.time.ZoneId

/**
 * The bridge between the Kotlin engine and the Flutter UI.
 * - "mysms/engine" (method channel): requests from Flutter, answered off the main thread.
 * - "mysms/events" (event channel): pushes "sms", "bills", "settings", "scan" and "nav" events.
 */
class Bridge(private val activity: Activity, private val c: AppContainer, messenger: BinaryMessenger) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    private val methods = MethodChannel(messenger, "mysms/engine")
    private val events = EventChannel(messenger, "mysms/events")
    private var sink: EventChannel.EventSink? = null
    private var watchers: Job? = null

    private val updater = com.mysms.app.update.Updater(activity)
    @Volatile private var release: com.mysms.app.update.Updater.Release? = null

    /** Pending results for calls that wait on a system screen. */
    var pendingRole: MethodChannel.Result? = null
    var pendingPermission: MethodChannel.Result? = null

    /** A navigation request from the launch intent, read by Flutter once it starts. */
    var pendingNav: Map<String, Any?>? = null

    init {
        methods.setMethodCallHandler { call, result -> onCall(call, result) }
        events.setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                sink = events
                watch()
            }

            override fun onCancel(arguments: Any?) {
                sink = null
                watchers?.cancel()
            }
        })
    }

    fun dispose() {
        scope.cancel()
        methods.setMethodCallHandler(null)
        events.setStreamHandler(null)
    }

    fun emit(type: String, data: Any? = null) {
        scope.launch { sink?.success(mapOf("type" to type, "data" to data)) }
    }

    fun navigate(request: Map<String, Any?>) {
        if (sink != null) emit("nav", request) else pendingNav = request
    }

    @OptIn(FlowPreview::class)
    private fun watch() {
        watchers?.cancel()
        watchers = scope.launch {
            // changes() emits once on start; skip it, Flutter already loads the inbox itself.
            launch { c.sms.changes().drop(1).debounce(250).collect { emit("sms") } }
            launch {
                combine(c.settings.pinnedThreads, c.settings.senderOverrides) { _, _ -> Unit }.drop(1).collect { emit("sms") }
            }
            launch { combine(c.bills.bills, c.bills.accounts) { _, _ -> Unit }.drop(1).collect { emit("bills") } }
            launch { c.bills.scanProgress.collect { emit("scan", it?.toDouble()) } }
            launch { c.search.indexing.collect { emit("indexing", it) } }
            launch {
                combine(
                    c.settings.themeMode, c.settings.colorSource, c.settings.chipOrder, c.settings.appLock,
                    c.settings.recentSearches,
                ) { _, _, _, _, _ -> Unit }.drop(1).collect { emit("settings") }
            }
        }
    }

    private fun onCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "requestDefaultSms" -> {
                if (activity.isDefaultSmsApp()) { result.success(true); return }
                pendingRole = result
                activity.startActivityForResult(
                    activity.getSystemService(RoleManager::class.java).createRequestRoleIntent(RoleManager.ROLE_SMS), REQ_ROLE,
                )
                return
            }
            "requestPermission" -> {
                val perm = when (call.argument<String>("name")) {
                    "notifications" -> Manifest.permission.POST_NOTIFICATIONS
                    "contacts" -> Manifest.permission.READ_CONTACTS
                    "phone" -> Manifest.permission.READ_PHONE_STATE
                    "sms" -> Manifest.permission.READ_SMS
                    else -> null
                }
                if (perm == null || activity.checkSelfPermission(perm) == PackageManager.PERMISSION_GRANTED) {
                    result.success(perm != null); return
                }
                pendingPermission = result
                activity.requestPermissions(arrayOf(perm), REQ_PERMISSION)
                return
            }
            // View work: must run here on the main thread.
            "applyInsets" -> {
                result.success((activity as? com.mysms.app.MainActivity)?.applyRealInsets() ?: false)
                return
            }
            "showKeyboard" -> {
                (activity as? com.mysms.app.MainActivity)?.showKeyboard()
                result.success(null)
                return
            }
            "authenticate" -> {
                activity.authenticate(call.argument<String>("title") ?: "Unlock Messages") { ok -> result.success(ok) }
                return
            }
        }
        scope.launch {
            try {
                val started = android.os.SystemClock.elapsedRealtime()
                val value = withContext(Dispatchers.IO) { handle(call) }
                if (call.method in PERF_METHODS) {
                    com.mysms.app.Perf.mark("call ${call.method} done in ${android.os.SystemClock.elapsedRealtime() - started} ms")
                }
                result.success(value)
            } catch (e: Throwable) {
                result.error("engine", e.message ?: e.javaClass.simpleName, null)
            }
        }
    }

    private fun arg(call: MethodCall, name: String): Long? = (call.argument<Any>(name) as? Number)?.toLong()

    @Suppress("UNCHECKED_CAST")
    /** Writes the CSV to the cache and opens the share sheet; returns the row count. */
    private fun exportCsv(since: Long): Int {
        val (csv, rows) = c.money.csv(since)
        if (rows == 0) return 0
        // Shared from the app's cache through a FileProvider: only the app the user picks can read it.
        val dir = java.io.File(activity.cacheDir, "exports").apply { mkdirs(); listFiles()?.forEach { it.delete() } }
        val file = java.io.File(dir, "mysms-transactions-${java.time.LocalDate.now()}.csv")
        file.writeText("\uFEFF" + csv) // BOM so Excel reads ₹ and names correctly
        val uri = androidx.core.content.FileProvider.getUriForFile(activity, activity.packageName + ".exports", file)
        val send = android.content.Intent(android.content.Intent.ACTION_SEND)
            .setType("text/csv")
            .putExtra(android.content.Intent.EXTRA_STREAM, uri)
            .putExtra(android.content.Intent.EXTRA_SUBJECT, "Transactions")
            .addFlags(android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION)
        activity.runOnUiThread { activity.startActivity(android.content.Intent.createChooser(send, "Export transactions")) }
        return rows
    }

    private fun handle(call: MethodCall): Any? = when (call.method) {
        // ---------- app state ----------
        "state" -> mapOf(
            "isDefault" to activity.isDefaultSmsApp(),
            "notifications" to granted(Manifest.permission.POST_NOTIFICATIONS),
            "contacts" to granted(Manifest.permission.READ_CONTACTS),
            "phone" to granted(Manifest.permission.READ_PHONE_STATE),
            "sms" to granted(Manifest.permission.READ_SMS),
            "exactAlarm" to activity.getSystemService(AlarmManager::class.java).canScheduleExactAlarms(),
            "canUseAppLock" to activity.canUseAppLock(),
            "version" to runCatching { activity.packageManager.getPackageInfo(activity.packageName, 0).versionName }.getOrNull(),
            "channels" to channelStatus(),
            "wallpaperSeed" to runCatching { activity.getColor(android.R.color.system_accent1_500) }.getOrNull(),
            // The exact colour roles Android's own UI uses (Android 14+), for wallpaper colours. They
            // follow the style picked in Wallpaper & style and the Colour contrast setting.
            "systemColors" to systemColors(),
            // Samsung's Colour palette switched off: Android then hands every app Samsung's stock blue
            // instead of wallpaper colours, so the app reads the wallpaper's main colour itself.
            "paletteOff" to paletteOff(),
            "wallpaperColor" to wallpaperColor(),
            // Settings › Accessibility › Colour contrast: 0 standard, 0.5 medium, 1 high.
            "contrast" to runCatching {
                activity.getSystemService(android.app.UiModeManager::class.java).contrast.toDouble()
            }.getOrDefault(0.0),
        )
        "perf" -> { com.mysms.app.Perf.mark("dart: " + call.argument<String>("name")); true }
        "settings" -> settingsMap()
        "setSetting" -> { setSetting(call.argument<String>("key")!!, call.argument<Any>("value")); settingsMap() }
        "consumeNav" -> pendingNav.also { pendingNav = null }
        "openAppSettings" -> start(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:${activity.packageName}")))
        // Android's "Default apps" page, to change the SMS app.
        "openDefaultApps" -> start(Intent(Settings.ACTION_MANAGE_DEFAULT_APPS_SETTINGS))
        // This app's notification settings.
        "openNotificationSettings" -> start(
            Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName),
        )
        "openChannel" -> start(
            Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
                .putExtra(Settings.EXTRA_CHANNEL_ID, call.argument<String>("id")),
        )
        "openExactAlarm" -> start(Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM, Uri.parse("package:${activity.packageName}")))
        "openBlocked" -> start(activity.getSystemService(TelecomManager::class.java).createManageBlockedNumbersIntent())
        "openUrl" -> start(Intent(Intent.ACTION_VIEW, Uri.parse(call.argument<String>("url"))))
        "dial" -> start(Intent(Intent.ACTION_DIAL, Uri.parse("tel:" + call.argument<String>("number"))))
        "copy" -> {
            val clip = ClipData.newPlainText("text", call.argument<String>("text"))
            if (call.argument<Boolean>("sensitive") == true) {
                clip.description.extras = PersistableBundle().apply { putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true) }
            }
            activity.getSystemService(ClipboardManager::class.java).setPrimaryClip(clip)
            true
        }
        "setSecure" -> { activity.runOnUiThread { activity.setRecentsScreenshotEnabled(call.argument<Boolean>("on") != true) }; true }

        // ---------- inbox ----------
        "conversations" -> c.sms.let { sms ->
            val limit = (call.argument<Any>("limit") as? Number)?.toInt()
            kotlinx.coroutines.runBlocking { sms.loadConversations(c.settings.pinnedThreads.value, limit) }
        }.map(::conversationMap)
        // Last inbox shown, saved by Flutter, so the next launch can draw it before any SMS query.
        "snapshot" -> snapshotFile().takeIf { it.exists() }?.let { f -> runCatching { f.readText() }.getOrNull() }
        "saveSnapshot" -> { runCatching { snapshotFile().writeText(call.argument<String>("json").orEmpty()) }; true }
        "clearSnapshot" -> { snapshotFile().delete(); true }
        "spamSummary" -> spamSummary()
        "togglePin" -> { c.settings.togglePinned(arg(call, "threadId")!!); true }
        "setSpam" -> {
            c.settings.setSenderSpam(Senders.key(call.argument<String>("address")!!.substringBefore(", ")), call.argument<Boolean>("spam") == true)
            true
        }
        "markThreadRead" -> { val t = arg(call, "threadId")!!; c.sms.markThreadRead(t); c.notifier.cancel(t); true }
        "markThreadUnread" -> { c.sms.markThreadUnread(arg(call, "threadId")!!); true }
        "markAllRead" -> {
            val ids = (call.argument<List<Number>>("threadIds") ?: emptyList()).map { it.toLong() }
            c.sms.markThreadsRead(ids); ids.forEach { c.notifier.cancel(it) }; true
        }
        "deleteThread" -> {
            val t = arg(call, "threadId")!!
            val messages = kotlinx.coroutines.runBlocking { c.sms.loadMessages(t) }
            c.notifier.cancel(t)
            c.recycleBin.move(messages) { c.categorize(it) }
        }

        // ---------- chat ----------
        "thread" -> threadInfo(arg(call, "threadId") ?: -1L, call.argument<String>("address").orEmpty())
        "messages" -> messages(arg(call, "threadId")!!)
        "setActiveThread" -> {
            val t = arg(call, "threadId")
            c.activeThreadId.value = t
            if (t != null) c.notifier.cancel(t)
            true
        }
        "send" -> c.sender.send(call.argument<String>("address")!!, call.argument<String>("body")!!, (call.argument<Number>("subId"))!!.toInt())
        "retry" -> {
            val m = c.sms.loadMessage(arg(call, "id")!!) ?: return null
            c.sms.deleteFailedMessage(m.id)
            c.sender.send(m.address, m.body, (call.argument<Number>("subId"))?.toInt() ?: m.subId)
        }
        "deleteMessages" -> {
            val ids = (call.argument<List<Number>>("ids") ?: emptyList()).map { it.toLong() }
            val messages = ids.mapNotNull { c.sms.loadMessage(it) }
            messages.forEach { c.notifier.cancelOtp(it.id) }
            c.recycleBin.move(messages) { c.categorize(it) }
        }
        "restore" -> { c.recycleBin.restore((call.argument<List<Number>>("ids") ?: emptyList()).map { it.toLong() }); true }
        "contacts" -> c.contacts.allPhones().map { mapOf("name" to it.name, "number" to it.number) }

        // ---------- recycle bin ----------
        "bin" -> c.recycleBin.entries().map { e ->
            mapOf(
                "id" to e.id, "address" to e.address, "name" to c.contacts.displayName(e.address), "body" to e.body,
                "date" to e.date, "deletedAt" to e.deletedAt, "expiresAt" to c.recycleBin.expiresAt(e).takeIf { it != Long.MAX_VALUE }, "group" to e.group.name,
            )
        }
        "binRestore" -> { c.recycleBin.restore((call.argument<List<Number>>("ids") ?: emptyList()).map { it.toLong() }); true }
        "binDelete" -> { c.recycleBin.deleteForever((call.argument<List<Number>>("ids") ?: emptyList()).map { it.toLong() }); true }

        // ---------- bills ----------
        // Bills of accounts the user stopped tracking stay stored but are not shown.
        "bills" -> billMaps(c.bills.bills.value.filterNot { c.bills.accountFor(it).ignored })
        "accounts" -> accountMaps()

        // ---------- updates (GitHub Releases) ----------
        "appVersion" -> updater.currentVersion
        // {auto: true}: the daily check, skipped when off, already done today, or the version was skipped.
        "updateCheck" -> updateCheck(call.argument<Boolean>("auto") == true)
        "updateSkip" -> { c.settings.updateSkipped = call.argument<String>("version"); true }
        "updateDownload" -> {
            val r = release ?: updater.latest() ?: throw IllegalStateException("No release found")
            updater.download(r) { p -> emit("updateProgress", p) }
            true
        }
        // "started" (installer opened), "permission" (sent to Install unknown apps) or "missing".
        "updateInstall" -> {
            val apk = release?.let { updater.downloaded(it.version) }
            when {
                apk == null -> "missing"
                !updater.canInstall() -> {
                    start(Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${activity.packageName}")))
                    "permission"
                }
                else -> { start(updater.installIntent(apk)); "started" }
            }
        }
        // "Never auto-delete" for a chat's sender ({address, name, keep}) or a saved key ({key, keep: false}).
        "setKeep" -> {
            val key = call.argument<String>("key") ?: Senders.key(call.argument<String>("address")!!)
            c.settings.setKeepSender(key, call.argument<String>("name").orEmpty().ifBlank { key }, call.argument<Boolean>("keep") == true)
            settingsMap()
        }
        // Conversations matching a custom chip's keywords (its senders are matched in the UI).
        "chipThreads" -> if (activity.canReadSms()) {
            c.search.threadsMatching(call.argument<List<String>>("keywords").orEmpty()).toList()
        } else emptyList<Long>()
        // A custom chip's matching messages (not conversations), newest first, spam left out.
        "chipMessages" -> if (activity.canReadSms()) chipMessages(call) else emptyList<Any>()
        "accountSave" -> {
            c.bills.saveAccount(
                call.argument<String>("key")!!,
                AccountSettings(
                    name = call.argument<String>("name")?.trim()?.takeIf { it.isNotEmpty() },
                    autoPay = call.argument<Boolean>("autoPay") == true,
                    reminder = runCatching { AccountReminder.valueOf(call.argument<String>("reminder")!!) }.getOrDefault(AccountReminder.DEFAULT),
                    ignored = call.argument<Boolean>("ignored") == true,
                ),
            ); true
        }
        "autoDebits" -> if (activity.canReadSms()) c.money.autoDebits() else emptyList()
        "balances" -> if (activity.canReadSms()) c.money.balances() else emptyList()
        "exportTransactions" -> if (!activity.canReadSms()) 0 else exportCsv(call.argument<Number>("since")?.toLong() ?: 0L)
        "transactions" -> if (activity.canReadSms()) c.money.transactions(call.argument<Number>("before")?.toLong()) else mapOf("items" to emptyList<Any>())
        "billMarkPaid" -> { c.bills.markPaid(arg(call, "id")!!); true }
        "billMarkUnpaid" -> { c.bills.markUnpaid(arg(call, "id")!!); true }
        "billSnooze" -> { c.bills.snooze(arg(call, "id")!!); true }
        "billDelete" -> { c.bills.delete(arg(call, "id")!!); true }
        "billSave" -> { c.bills.save(billFrom(call.argument<Map<String, Any?>>("bill")!!)); true }
        "scanState" -> c.bills.scanProgress.value?.toDouble()
        "startScan" -> { if (activity.isDefaultSmsApp()) c.appScope.launch { runCatching { c.bills.initialScan() } }; true }

        // ---------- search ----------
        "search" -> search(call)
        "syncSearch" -> { if (activity.canReadSms()) runCatching { c.search.sync() }; true }
        "addRecentSearch" -> { c.settings.addRecentSearch(call.argument<String>("q").orEmpty()); true }
        "removeRecentSearch" -> { c.settings.removeRecentSearch(call.argument<String>("q").orEmpty()); true }
        "clearRecentSearches" -> { c.settings.clearRecentSearches(); true }

        // ---------- OTP ----------
        "oldOtps" -> c.oldOtps()
        "deleteOldOtps" -> { c.deleteOldOtps((call.argument<List<Number>>("ids") ?: emptyList()).map { it.toLong() }); true }
        "purgeOtps" -> { c.purgeOldOtps(); true }

        "sims" -> c.sims.activeSims().map { mapOf("subId" to it.subId, "label" to it.label, "carrier" to it.carrier, "name" to it.name) }
        else -> throw IllegalArgumentException("Unknown method ${call.method}")
    }

    private fun granted(p: String) = activity.checkSelfPermission(p) == PackageManager.PERMISSION_GRANTED

    private fun start(intent: Intent): Boolean = runCatching { activity.startActivity(intent) }.isSuccess

    private fun channelStatus(): Map<String, String> {
        val nm = activity.getSystemService(NotificationManager::class.java)
        val ids = listOf("personal", "transactions", "otp", "bills", "updates", "offers", "spam")
        return ids.associateWith { id ->
            val ch = nm.getNotificationChannel(id)
            when {
                !nm.areNotificationsEnabled() -> "Off"
                ch == null -> "Sound & pop-up"
                ch.importance == NotificationManager.IMPORTANCE_NONE -> "Off"
                ch.importance >= NotificationManager.IMPORTANCE_HIGH -> "Sound & pop-up"
                ch.importance == NotificationManager.IMPORTANCE_DEFAULT -> "Sound"
                else -> "Silent"
            }
        }
    }

    // ---------- settings ----------

    private fun settingsMap(): Map<String, Any?> {
        val s = c.settings
        val r = s.reminderConfig.value
        return mapOf(
            "themeMode" to s.themeMode.value.name,
            "colorSource" to s.colorSource.value.name,
            "fontStep" to s.fontStep.value,
            "paidView" to s.paidView,
            "chipView" to s.chipView,
            "txnView" to s.txnView,
            "onboardingDone" to s.onboardingDone.value,
            "chipOrder" to s.chipOrder.value.map { it.name },
            "hideOtpOnLockScreen" to s.hideOtpOnLockScreen.value,
            "scamWarnings" to s.scamWarnings.value,
            "binDays" to s.binRetentionDays.value.mapKeys { it.key.name },
            "remindDaysBefore" to r.daysBefore.sortedDescending(),
            "remindTimes" to r.times,
            "overdueAllTimes" to r.overdueAllTimes,
            "snoozeMinutes" to s.snoozeMinutes.value,
            "otpAutoDeleteDays" to s.otpAutoDeleteDays.value,
            "missedCallDeleteDays" to s.missedCallDeleteDays.value,
            "appLock" to s.appLock.value,
            "recentSearches" to s.recentSearches.value,
            "billScanDone" to s.billScanDone,
            "keepPaidMonths" to s.keepPaidMonths.value,
            "chipPrefs" to s.chipPrefs.value,
            "updateAutoCheck" to s.updateAutoCheck.value,
            "keepSenders" to s.keepSenders.value.map { (k, n) -> mapOf("key" to k, "name" to n) }.sortedBy { (it["name"] as String).lowercase() },
        )
    }

    @Suppress("UNCHECKED_CAST")
    private fun setSetting(key: String, v: Any?) {
        val s = c.settings
        when (key) {
            "themeMode" -> s.setThemeMode(ThemeMode.valueOf(v as String))
            "colorSource" -> s.setColorSource(ColorSource.valueOf(v as String))
            "fontStep" -> s.setFontStep((v as Number).toInt())
            "paidView" -> s.setPaidView(v as String)
            "chipView" -> s.setChipView(v as String)
            "txnView" -> s.setTxnView(v as String)
            "onboardingDone" -> s.setOnboardingDone()
            "chipOrder" -> s.setChipOrder((v as List<String>).map { InboxChip.valueOf(it) })
            "hideOtpOnLockScreen" -> s.setHideOtpOnLockScreen(v as Boolean)
            "scamWarnings" -> s.setScamWarnings(v as Boolean)
            "binDays" -> (v as Map<String, Number>).forEach { (g, d) -> s.setBinRetention(BinGroup.valueOf(g), d.toInt()) }
            "remindDaysBefore" -> { s.setReminderConfig(s.reminderConfig.value.copy(daysBefore = (v as List<Number>).map { it.toInt() }.toSet())); c.bills.refreshReminders() }
            "remindTimes" -> { s.setReminderConfig(s.reminderConfig.value.copy(times = (v as List<Number>).map { it.toInt() })); c.bills.refreshReminders() }
            "overdueAllTimes" -> { s.setReminderConfig(s.reminderConfig.value.copy(overdueAllTimes = v as Boolean)); c.bills.refreshReminders() }
            "snoozeMinutes" -> s.setSnoozeMinutes((v as Number).toInt())
            "otpAutoDeleteDays" -> { s.setOtpAutoDeleteDays((v as Number).toInt()); c.purgeOldOtps() }
            "missedCallDeleteDays" -> { s.setMissedCallDeleteDays((v as Number).toInt()); c.purgeMissedCallAlerts() }
            "appLock" -> s.setAppLock(v as Boolean)
            "keepPaidMonths" -> { s.setKeepPaidMonths((v as Number).toInt()); c.bills.purgeOldPaid() }
            "chipPrefs" -> s.setChipPrefs(v as String)
            "updateAutoCheck" -> s.setUpdateAutoCheck(v as Boolean)
            else -> throw IllegalArgumentException("Unknown setting $key")
        }
    }

    // ---------- mapping ----------

    private fun conversationMap(cv: Conversation) = mapOf(
        "threadId" to cv.threadId, "address" to cv.address, "name" to cv.displayName, "snippet" to cv.snippet,
        "date" to cv.date, "unread" to cv.unread, "pinned" to cv.pinned, "category" to cv.category.name,
        "business" to cv.isBusiness,
        "otpDisplay" to cv.otp?.displayCode, "otpMerchant" to cv.otp?.merchant,
        "otpValidMin" to cv.otp?.validityMinutes,
        "summary" to summaryOf(cv),
    )

    /** Summary lines by thread and latest message, so a reload only parses what changed. */
    private val summaries = java.util.concurrent.ConcurrentHashMap<Long, Pair<Long, String?>>()

    private fun summaryOf(cv: Conversation): String? {
        summaries[cv.threadId]?.let { (date, s) -> if (date == cv.date) return s }
        val s = com.mysms.app.classify.MessageSummary.of(cv.category, cv.address, cv.snippet, cv.date)
        summaries[cv.threadId] = cv.date to s
        return s
    }

    private fun snapshotFile() = java.io.File(activity.noBackupFilesDir, "inbox_snapshot.json")

    private fun spamSummary(): Map<String, Any>? {
        val list = kotlinx.coroutines.runBlocking { c.sms.loadConversations(c.settings.pinnedThreads.value) }
        val spam = list.filter { it.category == Category.SPAM }
        if (spam.isEmpty()) return null
        val dates = kotlinx.coroutines.runBlocking { c.sms.messageDates(spam.map { it.threadId }) }
        if (dates.isEmpty()) return null
        val weekAgo = System.currentTimeMillis() - 7 * 86_400_000L
        return mapOf(
            "total" to dates.size, "since" to dates.min(), "thisWeek" to dates.count { it >= weekAgo },
            "senders" to spam.map { Senders.key(it.address) }.distinct().size,
        )
    }

    private fun threadInfo(threadArg: Long, addressArg: String): Map<String, Any?> {
        val tid = if (threadArg >= 0) threadArg else c.sms.threadIdFor(addressArg)
        val address = addressArg.ifBlank { c.sms.lastMessage(tid)?.address ?: c.sms.addressForThread(tid).orEmpty() }
        val name = address.split(",").map { it.trim() }.filter { it.isNotEmpty() }.joinToString(", ") { c.contacts.displayName(it) }
        val isGroup = address.contains(",")
        val key = Senders.key(address)
        val sims = c.sims.activeSims()
        return mapOf(
            "threadId" to tid, "address" to address, "name" to name.ifBlank { address },
            "isGroup" to isGroup, "canReply" to (address.isNotBlank() && !isGroup && Senders.canReply(address)),
            "business" to Senders.isBusiness(address),
            "pinned" to (tid in c.settings.pinnedThreads.value),
            "kept" to (!isGroup && key in c.settings.keepSenders.value),
            "unpaidBills" to c.bills.bills.value.count { !it.isPaid && it.senderKey == key && !c.bills.accountFor(it).ignored },
            "sims" to sims.map { mapOf("subId" to it.subId, "label" to it.label, "carrier" to it.carrier, "name" to it.name) },
            "preferredSubId" to c.sims.preferredSubId(c.sms.lastMessage(tid)?.subId, sims),
        )
    }

    private fun messages(threadId: Long): List<Map<String, Any?>> {
        val raw = kotlinx.coroutines.runBlocking { c.sms.loadMessages(threadId) }
        val warn = c.settings.scamWarnings.value
        return raw.map { m -> messageMap(m, warn) }
    }

    private fun messageMap(m: Message, warn: Boolean): Map<String, Any?> {
        val cat = if (m.isIncoming) c.categorize(m) else null
        val otp = if (cat == Category.OTP) OtpParser.parse(m.body) else null
        val txn = if (cat == Category.TRANSACTIONS) TransactionParser.parse(m.body) else null
        return mapOf(
            "id" to m.id, "threadId" to m.threadId, "address" to m.address, "body" to m.body, "date" to m.date,
            "incoming" to m.isIncoming, "failed" to m.isFailed, "pending" to m.isPending, "delivered" to m.isDelivered,
            "read" to m.read, "subId" to m.subId,
            "otpCode" to otp?.code, "otpDisplay" to otp?.displayCode,
            "utr" to txn?.utr, "txnStatus" to txn?.status?.name, "txnKind" to txn?.kind?.name,
            "scam" to (warn && m.isIncoming && ScamDetector.shouldWarn(m.body, m.address, c.contacts.isContact(m.address))),
        )
    }

    /** Bills for Dart, with each bill's chat looked up in one query rather than one per bill. */
    /**
     * Every card or account the bills came from, one entry each (also those no longer tracked),
     * with its saved settings, latest amount and next due date.
     */
    private fun accountMaps(): List<Map<String, Any?>> {
        val saved = c.bills.accounts.value
        return c.bills.bills.value
            .groupBy { AccountSettings.lookup(it, saved)?.first ?: AccountSettings.keyOf(it) }
            .map { (key, bills) ->
                val a = saved[key] ?: AccountSettings()
                val latest = bills.maxBy { it.dueEpochDay }
                val next = bills.filter { !it.isPaid }.minByOrNull { it.dueEpochDay }
                mapOf(
                    "key" to key, "biller" to latest.biller, "kind" to latest.kind.name, "manual" to latest.manual,
                    "accountRef" to bills.mapNotNull { it.accountRef }.maxByOrNull { r -> r.count(Char::isDigit) },
                    "lastAmount" to (latest.totalDue ?: latest.minDue), "nextDueEpochDay" to next?.dueEpochDay,
                    "bills" to bills.size,
                    "name" to a.name, "autoPay" to a.autoPay, "reminder" to a.reminder.name, "ignored" to a.ignored,
                )
            }
            .sortedWith(compareBy({ it["ignored"] == true }, { (it["name"] as String? ?: it["biller"] as String).lowercase() }))
    }

    private fun updateCheck(auto: Boolean): Map<String, Any?>? {
        val s = c.settings
        val now = System.currentTimeMillis()
        if (auto && (!s.updateAutoCheck.value || now - s.updateLastCheck < 20 * 3_600_000L)) return null
        val current = updater.currentVersion
        val r = updater.latest()
        s.updateLastCheck = now
        release = r
        val newer = r != null && com.mysms.app.update.Updater.isNewer(r.version, current)
        if (auto && (!newer || r?.version == s.updateSkipped)) return null
        return mapOf(
            "current" to current, "latest" to r?.version, "newer" to newer, "notes" to r?.notes,
            "pageUrl" to r?.pageUrl, "hasApk" to (r?.apkUrl != null), "size" to r?.apkSize,
            "publishedAt" to r?.publishedAt, "downloaded" to (r != null && updater.downloaded(r.version) != null),
        )
    }

    private fun billMaps(bills: List<Bill>): List<Map<String, Any?>> {
        val ids = bills.flatMap { listOfNotNull(it.smsId) + it.paymentSmsIds }
        val meta = runCatching { c.sms.metaOf(ids) }.getOrDefault(emptyMap())
        return bills.map { billMap(it, meta) }
    }

    private fun billMap(b: Bill, meta: Map<Long, Pair<Long, Long>>): Map<String, Any?> {
        // The newest payment SMS matched to this bill that still exists ("Payment found 12 Dec").
        val payment = b.paymentSmsIds.mapNotNull { id -> meta[id]?.let { id to it } }.maxByOrNull { it.second.second }
        val acct = AccountSettings.lookup(b, c.bills.accounts.value)
        val settings = acct?.second ?: AccountSettings()
        return mapOf(
        "accountKey" to (acct?.first ?: AccountSettings.keyOf(b)), "nickname" to settings.name,
        "autoPaySet" to settings.autoPay, "reminder" to settings.reminder.name,
        "id" to b.id, "biller" to b.biller, "kind" to b.kind.name, "senderKey" to b.senderKey, "accountRef" to b.accountRef,
        "totalDue" to b.totalDue, "minDue" to b.minDue, "dueEpochDay" to b.dueEpochDay, "paidAmount" to b.paidAmount,
        "paidAt" to b.paidAt, "manual" to b.manual, "smsBody" to b.smsBody, "repeat" to b.repeat.name,
        "remaining" to b.remaining, "amountText" to ReminderScheduler.amountText(b),
        "dueText" to ReminderScheduler.dueText(b), "daysUntil" to ReminderScheduler.daysUntil(b),
        "amountFromEarlier" to b.amountFromEarlier, "smsId" to b.smsId,
        // The chat holding the bill's SMS, for "Open in chat" (null once that SMS is deleted).
        "threadId" to b.smsId?.let { meta[it]?.first },
        "amountFromDate" to b.amountFromDate,
        "paymentSmsId" to payment?.first, "paymentThreadId" to payment?.second?.first, "paymentDate" to payment?.second?.second,
        )
    }

    private fun billFrom(m: Map<String, Any?>): Bill {
        val id = (m["id"] as? Number)?.toLong() ?: 0L
        val existing = c.bills.bills.value.firstOrNull { it.id == id }
        val base = existing ?: Bill(
            id = 0, biller = "", kind = BillKind.OTHER, senderKey = null, accountRef = null,
            totalDue = null, minDue = null, dueEpochDay = 0, manual = true,
        )
        return base.copy(
            biller = (m["biller"] as String).trim(),
            totalDue = (m["totalDue"] as? Number)?.toDouble(),
            minDue = (m["minDue"] as? Number)?.toDouble(),
            dueEpochDay = (m["dueEpochDay"] as Number).toLong(),
            repeat = Repeat.valueOf(m["repeat"] as? String ?: "NONE"),
            snoozedUntil = null,
        ).let { it.copy(amountFromEarlier = base.amountFromEarlier && it.totalDue == base.totalDue) }
    }

    // ---------- search (SPEC.md §12) ----------

    private fun chipMessages(call: MethodCall): List<Map<String, Any?>> {
        val names = HashMap<String, String>()
        val exclude = (call.argument<List<Number>>("exclude") ?: emptyList()).map { it.toLong() }.toHashSet()
        val hits = c.search.messagesMatching(
            call.argument<List<String>>("keywords").orEmpty(),
            call.argument<List<String>>("senders").orEmpty(),
            limit = (call.argument<Number>("limit"))?.toInt() ?: 300,
        ) { h -> h.id !in exclude && c.categorize(Message(h.id, h.threadId, h.address, h.body, h.date, h.type, true, -1, h.subId)) != Category.SPAM }
        return hits.map { h ->
            mapOf(
                "id" to h.id, "threadId" to h.threadId, "address" to h.address, "body" to h.body, "date" to h.date,
                "name" to names.getOrPut(h.address) { c.contacts.displayName(h.address) },
                "business" to Senders.isBusiness(h.address),
                // The card or account the message is about ("4821"), for grouping by card.
                "card" to com.mysms.app.bills.BillParser.maskedDigits(h.body).lastOrNull { it.length >= 4 }?.takeLast(4),
            )
        }
    }

    private fun search(call: MethodCall): Map<String, Any?> {
        val text = call.argument<String>("text").orEmpty().trim().let { if (it.length >= 2) it else "" }
        val category = call.argument<String>("category")?.let { Category.valueOf(it) }
        val subId = (call.argument<Number>("subId"))?.toInt()
        // Type: DEBIT, CREDIT, REFUND or FAILED; method: a TxnRail name.
        val direction = call.argument<String>("direction")
        val rail = call.argument<String>("rail")?.let { runCatching { TxnRail.valueOf(it) }.getOrNull() }
        val zone = ZoneId.systemDefault()
        var from = (call.argument<Number>("from"))?.toLong()
        var until = (call.argument<Number>("until"))?.toLong()
        call.argument<Number>("fromDay")?.let { from = LocalDate.ofEpochDay(it.toLong()).atStartOfDay(zone).toInstant().toEpochMilli() }
        call.argument<Number>("toDay")?.let { until = LocalDate.ofEpochDay(it.toLong() + 1).atStartOfDay(zone).toInstant().toEpochMilli() }

        // Category and debit/credit are checked while the index is scanned (newest first), so a
        // filter reaches older messages rather than only the newest 300.
        val cats = HashMap<Long, Category>()
        fun catOf(h: SearchHit) = cats.getOrPut(h.id) {
            c.categorize(Message(h.id, h.threadId, h.address, h.body, h.date, h.type, true, -1, h.subId))
        }
        val hits = c.search.search(SearchQuery(text, from, until, subId)) { h ->
            val cat = catOf(h)
            when {
                category == null && cat == Category.SPAM -> false
                category != null && cat != category -> false
                direction != null || rail != null -> {
                    val t = if (cat == Category.TRANSACTIONS || cat == Category.BILLS) TransactionParser.parse(h.body) else null
                    t != null && (rail == null || t.rail == rail) && when (direction) {
                        null -> true
                        "FAILED" -> t.status == TxnStatus.FAILED
                        "REFUND" -> t.kind == TxnKind.REFUND
                        "CREDIT" -> t.kind == TxnKind.CREDIT && t.status != TxnStatus.FAILED
                        else -> t.kind == TxnKind.DEBIT && t.status != TxnStatus.FAILED
                    }
                }
                else -> true
            }
        }
        val names = HashMap<String, String>()
        val all = hits.map { h ->
            val cat = catOf(h)
            mapOf(
                "id" to h.id, "threadId" to h.threadId, "address" to h.address, "body" to h.body, "date" to h.date,
                "name" to names.getOrPut(h.address) { c.contacts.displayName(h.address) }, "category" to cat.name,
                "business" to Senders.isBusiness(h.address),
            )
        }
        val (txns, msgs) = if (category == null) all.partition { it["category"] == Category.TRANSACTIONS.name } else emptyList<Map<String, Any?>>() to all
        val simple = from == null && until == null && subId == null && direction == null && rail == null
        val contacts = if (text.isNotEmpty() && simple && (category == null || category == Category.PERSONAL)) {
            val digits = text.filter(Char::isDigit)
            c.contacts.allPhones().filter {
                it.name.contains(text, ignoreCase = true) ||
                    (digits.length >= 3 && digits.length == text.replace(" ", "").length && it.number.filter(Char::isDigit).contains(digits))
            }.take(5).map { mapOf("name" to it.name, "number" to it.number) }
        } else emptyList()
        val bills = if (text.isNotEmpty() && subId == null && direction == null && rail == null && (category == null || category == Category.BILLS)) {
            val amount = QueryParser.normalizeAmount(text.replace(Regex("""(?i)₹|rs\.?|inr|\s"""), ""))
            val digits = text.filter(Char::isDigit)
            c.bills.bills.value.filter { b ->
                b.biller.contains(text, ignoreCase = true) ||
                    // Card / account number: "1234", "••1234", "xx1234".
                    (digits.length >= 3 && digits.length >= text.count { it.isLetterOrDigit() } - 2 &&
                        b.accountRef?.filter(Char::isDigit)?.endsWith(digits) == true) ||
                    (amount != null && listOfNotNull(b.totalDue, b.minDue).any { QueryParser.normalizeAmount(it.toString()) == amount })
            }.sortedByDescending { it.dueEpochDay }.take(5).let(::billMaps)
        } else emptyList()
        return mapOf("contacts" to contacts, "bills" to bills, "transactions" to txns, "messages" to msgs)
    }

    fun onRoleResult() {
        pendingRole?.success(activity.isDefaultSmsApp())
        pendingRole = null
    }

    fun onPermissionResult(granted: Boolean) {
        pendingPermission?.success(granted)
        pendingPermission = null
    }

    companion object {
        private val PERF_METHODS = setOf("state", "settings", "conversations", "bills", "syncSearch", "snapshot")
        const val REQ_ROLE = 4101
        const val REQ_PERMISSION = 4102
    }

    /** Android's colour roles for light and dark ("primary", "surfaceContainer", ...); missing ones are left out. */
    private fun systemColors(): Map<String, Map<String, Int>> {
        val roles = mapOf(
            "primary" to "primary", "onPrimary" to "on_primary",
            "primaryContainer" to "primary_container", "onPrimaryContainer" to "on_primary_container",
            "secondary" to "secondary", "onSecondary" to "on_secondary",
            "secondaryContainer" to "secondary_container", "onSecondaryContainer" to "on_secondary_container",
            "tertiary" to "tertiary", "onTertiary" to "on_tertiary",
            "tertiaryContainer" to "tertiary_container", "onTertiaryContainer" to "on_tertiary_container",
            "error" to "error", "onError" to "on_error",
            "errorContainer" to "error_container", "onErrorContainer" to "on_error_container",
            "surface" to "surface", "onSurface" to "on_surface", "onSurfaceVariant" to "on_surface_variant",
            "surfaceDim" to "surface_dim", "surfaceBright" to "surface_bright",
            "surfaceContainerLowest" to "surface_container_lowest", "surfaceContainerLow" to "surface_container_low",
            "surfaceContainer" to "surface_container", "surfaceContainerHigh" to "surface_container_high",
            "surfaceContainerHighest" to "surface_container_highest",
            "outline" to "outline", "outlineVariant" to "outline_variant",
        )
        val res = activity.resources
        return listOf("light", "dark").associateWith { mode ->
            buildMap {
                for ((role, name) in roles) {
                    @Suppress("DiscouragedApi")
                    val id = res.getIdentifier("system_${name}_$mode", "color", "android")
                    if (id != 0) runCatching { activity.getColor(id) }.getOrNull()?.let { put(role, it) }
                }
            }
        }
    }

    /**
     * True when the phone's own palette is off (Samsung One UI: Wallpaper and style › Colour
     * palette). False when on, on phones without the setting, or when it can't be read.
     */
    private fun paletteOff(): Boolean = runCatching {
        android.provider.Settings.System.getString(activity.contentResolver, "wallpapertheme_state") == "0"
    }.getOrDefault(false)

    /**
     * The home-screen wallpaper's main colour (no permission needed), or null. Photo wallpapers
     * report it; Samsung's layered live wallpapers don't, and Samsung keeps its own value private.
     */
    private fun wallpaperColor(): Int? = runCatching {
        android.app.WallpaperManager.getInstance(activity)
            .getWallpaperColors(android.app.WallpaperManager.FLAG_SYSTEM)?.primaryColor?.toArgb()
    }.getOrNull()
}
